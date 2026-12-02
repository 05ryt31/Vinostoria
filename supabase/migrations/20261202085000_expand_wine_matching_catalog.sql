create table public.wine_label_aliases (
    cuvee_id uuid not null references public.wine_cuvees (id) on delete cascade,
    label_fragments text[] not null check (cardinality(label_fragments) between 2 and 5),
    excluded_fragments text[] not null default '{}' check (cardinality(excluded_fragments) <= 8),
    source_id uuid not null references public.sources (id),
    primary key (cuvee_id, label_fragments),
    check (array_position(label_fragments, null) is null and array_position(excluded_fragments, null) is null),
    check (not ('' = any(label_fragments) or '' = any(excluded_fragments)))
);

alter table public.wine_label_aliases enable row level security;
revoke all on public.wine_label_aliases from public, anon, authenticated, service_role;
grant select on public.wine_label_aliases to authenticated, service_role;
create policy catalog_read on public.wine_label_aliases for select to authenticated using (true);

create function public.install_expanded_wine_catalog(reference_data jsonb, entries jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    published_count integer;
begin
    if jsonb_typeof(reference_data->'countries') is distinct from 'array'
        or jsonb_typeof(reference_data->'regions') is distinct from 'array'
        or jsonb_typeof(reference_data->'grapes') is distinct from 'array'
        or jsonb_typeof(entries) is distinct from 'array'
    then
        raise exception 'The catalog requires country, region, grape, and entry arrays' using errcode = '22023';
    end if;

    if exists (
        select 1 from jsonb_array_elements(entries) as input(entry)
        where entry ? 'labelAliases'
            and (jsonb_typeof(entry->'labelAliases') is distinct from 'array' or not (entry ? 'cuveeProfile'))
    ) then
        raise exception 'Label aliases require an array and a sourced cuvée profile' using errcode = '22023';
    end if;

    perform pg_advisory_xact_lock(hashtext('vinostoria'), hashtext('install_mvp_catalog'));

    insert into public.countries (code, name, name_ja)
    select code, name, name_ja from jsonb_to_recordset(reference_data->'countries') as item(code text, name text, name_ja text)
    on conflict (code) do nothing;

    insert into public.regions (country_code, slug, name, name_ja)
    select country_code, slug, name, name_ja
    from jsonb_to_recordset(reference_data->'regions') as item(country_code text, slug text, name text, name_ja text)
    on conflict (country_code, parent_region_id, slug) do nothing;

    insert into public.grape_varieties (slug, name, name_ja)
    select slug, name, name_ja from jsonb_to_recordset(reference_data->'grapes') as item(slug text, name text, name_ja text)
    on conflict (slug) do nothing;

    select public.install_mvp_catalog(coalesce(jsonb_agg(entry - 'labelAliases' order by position), '[]'::jsonb))
    into published_count
    from jsonb_array_elements(entries) with ordinality as input(entry, position);

    delete from public.wine_label_aliases as alias
    using jsonb_array_elements(entries) as input(entry), public.producers as producer, public.wine_cuvees as cuvee
    where entry ? 'labelAliases'
        and producer.slug = entry->>'producerSlug'
        and cuvee.producer_id = producer.id and cuvee.slug = entry->>'slug'
        and alias.cuvee_id = cuvee.id;

    insert into public.wine_label_aliases (cuvee_id, label_fragments, excluded_fragments, source_id)
    select distinct cuvee.id,
        array(select distinct vinostoria_private.normalize_wine_label(fragment)
            from unnest(alias.fragments) as fragments(fragment) order by 1),
        array(select distinct vinostoria_private.normalize_wine_label(fragment)
            from unnest(alias."excludedFragments") as fragments(fragment) order by 1),
        cuvee.profile_source_id
    from jsonb_array_elements(entries) as input(entry)
    join public.producers as producer on producer.slug = entry->>'producerSlug'
    join public.wine_cuvees as cuvee on cuvee.producer_id = producer.id and cuvee.slug = entry->>'slug'
    cross join lateral jsonb_to_recordset(entry->'labelAliases') as alias(fragments text[], "excludedFragments" text[]);

    return published_count;
end;
$$;

revoke all on function public.install_expanded_wine_catalog(jsonb, jsonb) from public, anon, authenticated, service_role;
grant execute on function public.install_expanded_wine_catalog(jsonb, jsonb) to service_role;

create or replace function vinostoria_private.match_strict_wine_cuvees(label_lines text[], label_vintage smallint)
returns table (id uuid, is_exact boolean)
language plpgsql
stable
security invoker
set search_path = ''
rows 3
as $$
declare
    label_phrase text;
    label_line_sequence text;
begin
    select ' ' || string_agg(lines.line, ' ' order by lines.line_number) || ' ',
        '|' || string_agg(lines.line, '|' order by lines.line_number) || '|'
    into label_phrase, label_line_sequence
    from vinostoria_private.normalized_wine_label_lines(label_lines, label_vintage) as lines;

    if label_phrase is null then
        return;
    end if;

    return query
    with producer_evidence as materialized (
        select producer.id, normalized.names, exists (
            select 1 from unnest(normalized.names) as names(name)
            where strpos(label_phrase, ' ' || names.name || ' ') > 0
        ) as producer_matches
        from public.producers as producer
        cross join lateral (values (array[
            vinostoria_private.normalize_wine_label(producer.name),
            vinostoria_private.normalize_wine_label(producer.name_ja)
        ])) as normalized(names)
    ), label_aliases as materialized (
        select distinct alias.cuvee_id
        from public.wine_label_aliases as alias
        where not exists (
            select 1 from unnest(alias.label_fragments) as required(fragment)
            where strpos(label_phrase, ' ' || required.fragment || ' ') = 0
        ) and not exists (
            select 1 from unnest(alias.excluded_fragments) as excluded(fragment)
            where strpos(label_phrase, ' ' || excluded.fragment || ' ') > 0
        )
    ), cuvee_evidence as materialized (
        select cuvee.id, producer.names as producer_names, normalized.names as wine_names, producer.producer_matches,
            exists (
                select 1 from unnest(normalized.names) as names(name)
                where strpos(label_phrase, ' ' || names.name || ' ') > 0
            ) as wine_matches, alias.cuvee_id is not null as alias_matches
        from public.wine_cuvees as cuvee
        join producer_evidence as producer on producer.id = cuvee.producer_id
        left join label_aliases as alias on alias.cuvee_id = cuvee.id
        cross join lateral (values (array[
            vinostoria_private.normalize_wine_label(cuvee.name),
            vinostoria_private.normalize_wine_label(cuvee.name_ja)
        ])) as normalized(names)
    ), matches as (
        select representative.id, representative.vintage, representative.vintage_matches,
            evidence.producer_names, evidence.wine_names, evidence.producer_matches, evidence.wine_matches, evidence.alias_matches,
            evidence.producer_matches and evidence.wine_matches and representative.vintage_matches
                as same_vintage_phrase_match
        from cuvee_evidence as evidence
        cross join lateral (
            select wine.id, wine.vintage, coalesce(wine.vintage = label_vintage, false) as vintage_matches
            from public.wines as wine
            where wine.cuvee_id = evidence.id
            order by vintage_matches desc, wine.vintage desc nulls last, wine.id
            limit 1
        ) as representative
        where evidence.producer_matches or evidence.wine_matches or evidence.alias_matches
    ), ranked as (
        select matches.*, count(*) filter (where matches.same_vintage_phrase_match or matches.alias_matches) over () = 1
            as unique_vintage_phrase_match
        from matches
    )
    select ranked.id,
        case when ranked.same_vintage_phrase_match and ranked.unique_vintage_phrase_match then
            exists (
                select 1 from unnest(ranked.producer_names) as names(name)
                where label_line_sequence ~ ('[|]' || replace(names.name, ' ', '[ |]') || '[|]')
            ) and exists (
                select 1 from unnest(ranked.wine_names) as names(name)
                where label_line_sequence ~ ('[|]' || replace(names.name, ' ', '[ |]') || '[|]')
            )
        else false end
    from ranked
    order by ranked.same_vintage_phrase_match desc,
        (ranked.alias_matches or (ranked.producer_matches and ranked.wine_matches)) desc,
        (ranked.producer_matches::int + ranked.wine_matches::int) desc,
        ranked.vintage_matches desc,
        ranked.vintage desc nulls last,
        ranked.id
    limit 3;
end;
$$;

-- Keep discovery and badges in sync with the varieties shown by GrapeGuideEntry.catalog.
create or replace function vinostoria_private.award_record_achievements(owner_id uuid, record_id uuid)
returns void
language plpgsql
set search_path = ''
as $$
begin
    perform pg_advisory_xact_lock(hashtextextended('vinostoria.achievements:' || owner_id::text, 0));

    insert into public.user_grape_discoveries (user_id, grape_id, discovered_at)
    select owner_id, grape.id, min(record.created_at)
    from vinostoria_private.wine_record_metadata as record
    cross join lateral unnest(record.resolved_grape_ids) as variety(id)
    join public.grape_varieties as grape on grape.id = variety.id
    where record.user_id = owner_id and grape.slug in ('pinot-noir', 'chardonnay')
    group by grape.id
    on conflict do nothing;

    with owner_records as materialized (
        select cuvee_id, vintage_key, manual_wine_name, manual_producer_name
        from public.wine_records
        where user_id = owner_id
    ), manual_wines as (
        select distinct vintage_key,
            vinostoria_private.normalize_achievement_name(manual_producer_name) as producer_name,
            vinostoria_private.normalize_achievement_name(manual_wine_name) as wine_name
        from owner_records
        where cuvee_id is null and vintage_key > 0
    ), distinct_wines as (
        select cuvee_id, vintage_key, null::text as producer_name, null::text as wine_name
        from owner_records
        where cuvee_id is not null and vintage_key >= 0

        union

        select catalog.cuvee_id, manual.vintage_key,
            case when catalog.cuvee_id is null then manual.producer_name end,
            case when catalog.cuvee_id is null then manual.wine_name end
        from manual_wines as manual
        left join lateral (
            select (array_agg(cuvee.id))[1] as cuvee_id
            from public.wine_cuvees as cuvee
            join public.producers as producer on producer.id = cuvee.producer_id
            where manual.producer_name in (vinostoria_private.normalize_achievement_name(producer.name),
                vinostoria_private.normalize_achievement_name(producer.name_ja))
                and manual.wine_name in (vinostoria_private.normalize_achievement_name(cuvee.name),
                    vinostoria_private.normalize_achievement_name(cuvee.name_ja))
            having count(*) = 1
        ) as catalog on true
    ), totals as (
        select count(*) as bottles,
            (select count(*) from distinct_wines) as wines,
            count(distinct record.harvest_year) as years,
            count(distinct record.resolved_style)
                filter (where record.resolved_style in ('red', 'white', 'rose')) as colors,
            count(distinct region.country_code) as countries,
            array_agg(distinct region.country_code) filter (where region.country_code is not null) as country_codes,
            bool_or(record.note ~ U&'[^[:space:]\3000]') as has_note
        from vinostoria_private.wine_record_metadata as record
        left join public.regions as region on region.id = record.resolved_region_id
        where record.user_id = owner_id
    ), grapes as (
        select count(*) as total
        from public.user_grape_discoveries as discovery
        join public.grape_varieties as grape on grape.id = discovery.grape_id
        where discovery.user_id = owner_id and grape.slug in ('pinot-noir', 'chardonnay')
    ), qualified as (
        select rule.slug
        from totals cross join grapes
        cross join lateral (values
            ('first-bottle', totals.bottles >= 1),
            ('three-wines', totals.wines >= 3),
            ('ten-wines', totals.wines >= 10),
            ('thirty-wines', totals.wines >= 30),
            ('first-region', totals.countries >= 1),
            ('three-regions', totals.countries >= 3),
            ('five-regions', totals.countries >= 5),
            ('three-countries', totals.countries >= 3),
            ('five-countries', totals.countries >= 5),
            ('first-grape', grapes.total >= 1),
            ('three-grapes', grapes.total >= 3),
            ('five-grapes', grapes.total >= 5),
            ('three-colors', totals.colors = 3),
            ('first-note', totals.has_note),
            ('three-vintages', totals.years >= 3)
        ) as rule(slug, reached)
        where rule.reached

        union all

        select 'country-' || lower(code)
        from totals cross join lateral unnest(totals.country_codes) as country(code)
    )
    insert into public.user_badges (user_id, badge_id, earned_record_id)
    select owner_id, badge.id, record_id
    from qualified
    join public.badge_definitions as badge on badge.slug = qualified.slug and badge.display_order is not null
    on conflict do nothing;
end;
$$;
