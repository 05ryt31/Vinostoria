create extension if not exists pg_trgm with schema extensions;

grant execute on function vinostoria_private.normalize_wine_label(text) to service_role;

alter table public.producers
    add column normalized_name text generated always as (vinostoria_private.normalize_wine_label(name)) stored,
    add column normalized_name_ja text generated always as (vinostoria_private.normalize_wine_label(name_ja)) stored;

alter table public.wines
    add column normalized_name text generated always as (vinostoria_private.normalize_wine_label(name)) stored,
    add column normalized_name_ja text generated always as (vinostoria_private.normalize_wine_label(name_ja)) stored;

alter table public.wine_cuvees
    add column normalized_name text generated always as (vinostoria_private.normalize_wine_label(name)) stored,
    add column normalized_name_ja text generated always as (vinostoria_private.normalize_wine_label(name_ja)) stored;

create index producers_normalized_name_trgm_idx on public.producers using gin (normalized_name extensions.gin_trgm_ops)
    where char_length(normalized_name) >= 5;
create index producers_normalized_name_ja_trgm_idx on public.producers using gin (normalized_name_ja extensions.gin_trgm_ops)
    where char_length(normalized_name_ja) >= 5;
create index wine_cuvees_normalized_name_trgm_idx on public.wine_cuvees using gin (normalized_name extensions.gin_trgm_ops)
    where char_length(normalized_name) >= 5;
create index wine_cuvees_normalized_name_ja_trgm_idx on public.wine_cuvees using gin (normalized_name_ja extensions.gin_trgm_ops)
    where char_length(normalized_name_ja) >= 5;

create function vinostoria_private.normalized_wine_label_lines(label_lines text[], label_vintage smallint)
returns table (line text, line_number bigint)
language plpgsql
immutable
security invoker
set search_path = ''
as $$
begin
    if label_lines is null or cardinality(label_lines) not between 1 and 32
        or array_ndims(label_lines) <> 1
        or (label_vintage is not null and label_vintage not between 1800 and 2099) then
        return;
    end if;

    if exists (
        select 1 from unnest(label_lines) as lines(value)
        where octet_length(lines.value) > 480 or char_length(lines.value) > 160
    ) then
        return;
    end if;

    return query
    with normalized as materialized (
        select vinostoria_private.normalize_wine_label(lines.value) as line, lines.position
        from unnest(label_lines) with ordinality as lines(value, position)
    )
    select normalized.line, normalized.position
    from normalized
    where normalized.line <> '';
end;
$$;

revoke all on function vinostoria_private.normalized_wine_label_lines(text[], smallint)
    from public, anon, authenticated, service_role;
grant execute on function vinostoria_private.normalized_wine_label_lines(text[], smallint) to authenticated;

create or replace function public.match_wine_label(label_lines text[], label_vintage smallint default null)
returns table (
    id uuid,
    producer text,
    wine_name text,
    vintage smallint,
    region text,
    is_exact boolean
)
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
    select string_agg(lines.line, ' ' order by lines.line_number), string_agg(lines.line, '|' order by lines.line_number)
    into label_phrase, label_line_sequence
    from vinostoria_private.normalized_wine_label_lines(label_lines, label_vintage) as lines;

    if label_phrase is null then
        return;
    end if;
    label_phrase := ' ' || label_phrase || ' ';
    label_line_sequence := '|' || label_line_sequence || '|';

    return query
    with producer_evidence as materialized (
        select p.id, coalesce(p.name_ja, p.name) as display_name,
            array[p.normalized_name, p.normalized_name_ja] as names,
            strpos(label_phrase, ' ' || p.normalized_name || ' ') > 0
                or coalesce(strpos(label_phrase, ' ' || p.normalized_name_ja || ' ') > 0, false) as producer_matches
        from public.producers as p
    ), evidence as materialized (
        select w.id,
            p.display_name as producer,
            coalesce(w.name_ja, w.name) as wine_name,
            w.vintage,
            coalesce(r.name_ja, r.name) as region,
            p.names as producer_names,
            array[w.normalized_name, w.normalized_name_ja] as wine_names,
            p.producer_matches,
            strpos(label_phrase, ' ' || w.normalized_name || ' ') > 0
                or coalesce(strpos(label_phrase, ' ' || w.normalized_name_ja || ' ') > 0, false) as wine_matches,
            coalesce(w.vintage = label_vintage, false) as vintage_matches
        from public.wines as w
        join producer_evidence as p on p.id = w.producer_id
        join public.regions as r on r.id = w.region_id
    ), matches as (
        select e.*, e.producer_matches and e.wine_matches and e.vintage_matches as same_vintage_phrase_match
        from evidence as e
        where e.producer_matches or e.wine_matches
    ), ranked as (
        select m.*, count(*) filter (where m.same_vintage_phrase_match) over () = 1 as unique_vintage_phrase_match
        from matches as m
    )
    select ranked.id, ranked.producer, ranked.wine_name, ranked.vintage, ranked.region,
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
        (ranked.producer_matches::int + ranked.wine_matches::int) desc,
        ranked.vintage_matches desc,
        ranked.vintage desc nulls last,
        ranked.id
    limit 3;
end;
$$;

create function vinostoria_private.match_fuzzy_wine_label(
    label_lines text[], label_vintage smallint, excluded_cuvees uuid[], candidate_limit integer
)
returns table (id uuid)
language sql
stable
security invoker
set search_path = ''
set pg_trgm.similarity_threshold = '0.55'
rows 3
as $$
    with probe_lines as materialized (
        select distinct lines.line
        from vinostoria_private.normalized_wine_label_lines(label_lines, label_vintage) as lines
        where char_length(lines.line) >= 5 and lines.line ~ '[[:alpha:]]'
    ), corrected_tokens as (
        select replace(line, '0', 'o') as token
        from probe_lines
        where line ~ '^[a-z]+0[a-z]+$'
    ), unique_suffix_matches as (
        select token, array_agg(producer.id) as producer_ids
        from corrected_tokens
        join public.producers as producer on
            token = any(string_to_array(producer.normalized_name, ' '))
            or token = any(string_to_array(producer.normalized_name_ja, ' '))
        where token !~ '^(bottles?|chateaux?|clos|cotes?|domaines?|estates?|maisons?|rouges?|wines?|winer(y|ies))$'
        group by token
        having count(*) = 1
            and bool_or(right(producer.normalized_name, char_length(token) + 1) = ' ' || token
                or right(producer.normalized_name_ja, char_length(token) + 1) = ' ' || token)
    ), optical_evidence as (
        select matches.producer_ids[1] as id
        from unique_suffix_matches as matches
        where not exists (
            select 1
            from (
                select name, name_ja, null::text as slug from public.countries
                union all select name, name_ja, slug from public.regions
                union all select name, name_ja, slug from public.grape_varieties
            ) as vocabulary
            where matches.token = any(string_to_array(vinostoria_private.normalize_wine_label(vocabulary.name), ' '))
                or matches.token = any(string_to_array(vinostoria_private.normalize_wine_label(vocabulary.name_ja), ' '))
                or matches.token = any(string_to_array(vinostoria_private.normalize_wine_label(vocabulary.slug), ' '))
        )
    ), katakana_probes as (
        -- Compare the entire Japanese producer name even when OCR misreads small kana.
        select line, translate(line, 'ァィゥェォッャュョヮ', 'アイウエオツヤユヨワ') as folded
        from probe_lines
        where line collate "C" ~ '^[ァ-ヺー]+( [ァ-ヺー]+)*$'
    ), katakana_producer_evidence as (
        select producer.id
        from katakana_probes as probe
        join public.producers as producer
          on producer.normalized_name_ja <> probe.line
         and translate(producer.normalized_name_ja, 'ァィゥェォッャュョヮ', 'アイウエオツヤユヨワ') = probe.folded
    ), producer_evidence as (
        select producer.id, greatest(
            extensions.similarity(producer.normalized_name, probe.line),
            extensions.similarity(producer.normalized_name_ja, probe.line)
        ) as score
        from probe_lines as probe
        join public.producers as producer on
            (char_length(producer.normalized_name) >= 5 and producer.normalized_name operator(extensions.%) probe.line
                and strpos(' ' || producer.normalized_name || ' ', ' ' || probe.line || ' ') = 0)
            or (char_length(producer.normalized_name_ja) >= 5 and producer.normalized_name_ja operator(extensions.%) probe.line
                and strpos(' ' || producer.normalized_name_ja || ' ', ' ' || probe.line || ' ') = 0)
        union all
        select id, 0.55::real from optical_evidence
        union all
        select id, 0.55::real from katakana_producer_evidence
    ), producer_scores as (
        select id, max(score) as score
        from producer_evidence
        group by id
    ), cuvee_scores as (
        select cuvee.id, max(greatest(
            extensions.similarity(cuvee.normalized_name, probe.line),
            extensions.similarity(cuvee.normalized_name_ja, probe.line)
        )) as score
        from probe_lines as probe
        join public.wine_cuvees as cuvee on
            (char_length(cuvee.normalized_name) >= 5 and cuvee.normalized_name operator(extensions.%) probe.line
                and strpos(' ' || cuvee.normalized_name || ' ', ' ' || probe.line || ' ') = 0)
            or (char_length(cuvee.normalized_name_ja) >= 5 and cuvee.normalized_name_ja operator(extensions.%) probe.line
                and strpos(' ' || cuvee.normalized_name_ja || ' ', ' ' || probe.line || ' ') = 0)
        group by cuvee.id
    )
    select vintage.id
    from public.wine_cuvees as cuvee
    left join producer_scores as producer on producer.id = cuvee.producer_id
    left join cuvee_scores as name on name.id = cuvee.id
    cross join lateral (
        select wine.id, wine.vintage_key, coalesce(wine.vintage = label_vintage, false) as has_requested_year
        from public.wines as wine
        where wine.cuvee_id = cuvee.id
        order by has_requested_year desc, wine.vintage_key desc
        limit 1
    ) as vintage
    where (producer.score is not null or name.score is not null)
        and not (cuvee.id = any(excluded_cuvees))
    order by ((producer.score is not null)::integer + (name.score is not null)::integer) desc,
        greatest(producer.score, name.score) desc,
        vintage.has_requested_year desc, vintage.vintage_key desc, vintage.id
    limit least(greatest(candidate_limit, 0), 3);
$$;

revoke all on function vinostoria_private.match_fuzzy_wine_label(text[], smallint, uuid[], integer)
    from public, anon, authenticated, service_role;
grant execute on function vinostoria_private.match_fuzzy_wine_label(text[], smallint, uuid[], integer) to authenticated;

create or replace function public.match_wine_label_v2(label_lines text[], label_vintage smallint default null)
returns table (
    id uuid,
    producer text,
    wine_name text,
    vintage smallint,
    region text,
    is_exact boolean,
    cuvee_id uuid,
    is_non_vintage boolean,
    available_vintages jsonb
)
language sql
stable
security invoker
set search_path = ''
rows 3
as $$
    with strict_matches as materialized (
        select matched.id, matched.is_exact, matched.ordinality, wine.cuvee_id,
            cuvee.normalized_name, cuvee.normalized_name_ja
        from vinostoria_private.match_strict_wine_cuvees(label_lines, label_vintage) with ordinality as matched
        join public.wines as wine on wine.id = matched.id
        join public.wine_cuvees as cuvee on cuvee.id = wine.cuvee_id
    ), fallback as (
        select count(*) as strict_count,
            case
                when bool_or(is_exact) then 0
                when count(*) between 1 and 2 and exists (
                    select 1
                    from strict_matches as strict
                    cross join (
                        select ' ' || string_agg(lines.line, ' ' order by lines.line_number) || ' ' as phrase
                        from vinostoria_private.normalized_wine_label_lines(label_lines, label_vintage) as lines
                    ) as label
                    where strpos(label.phrase, ' ' || strict.normalized_name || ' ') > 0
                        or strpos(label.phrase, ' ' || strict.normalized_name_ja || ' ') > 0
                ) then 0
                else 3 - count(*)::integer
            end as slots,
            coalesce(array_agg(cuvee_id), '{}'::uuid[]) as excluded_cuvees
        from strict_matches
    ), candidates as materialized (
        select id, is_exact, ordinality from strict_matches
        union all
        select fuzzy.id, false, fallback.strict_count + fuzzy.ordinality
        from fallback
        cross join lateral vinostoria_private.match_fuzzy_wine_label(
            label_lines, label_vintage, excluded_cuvees, slots
        ) with ordinality as fuzzy
        where fallback.slots > 0
    ), variants as (
        select wine.cuvee_id, jsonb_agg(jsonb_build_object(
            'id', wine.id,
            'vintage', wine.vintage,
            'is_non_vintage', wine.is_non_vintage,
            'region', coalesce(region.name_ja, region.name)
        ) order by wine.vintage_key desc) as available_vintages
        from (
            select distinct wine.cuvee_id
            from candidates
            join public.wines as wine on wine.id = candidates.id
        ) as selected
        join public.wines as wine on wine.cuvee_id = selected.cuvee_id
        join public.regions as region on region.id = wine.region_id
        where wine.vintage is not null or wine.is_non_vintage
        group by wine.cuvee_id
    )
    select wine.id, coalesce(producer.name_ja, producer.name), coalesce(cuvee.name_ja, cuvee.name),
        wine.vintage, coalesce(region.name_ja, region.name), candidate.is_exact, wine.cuvee_id,
        wine.is_non_vintage, coalesce(variants.available_vintages, '[]'::jsonb)
    from candidates as candidate
    join public.wines as wine on wine.id = candidate.id
    join public.wine_cuvees as cuvee on cuvee.id = wine.cuvee_id
    join public.producers as producer on producer.id = cuvee.producer_id
    join public.regions as region on region.id = wine.region_id
    left join variants on variants.cuvee_id = wine.cuvee_id
    order by candidate.ordinality;
$$;
