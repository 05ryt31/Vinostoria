insert into public.regions (country_code, parent_region_id, depth, slug, name, name_ja)
select parent.country_code, parent.id, parent.depth + 1, child.slug, child.name, child.name_ja
from public.regions as parent
cross join (values
    ('napa-valley', 'Napa Valley', 'ナパ・ヴァレー'),
    ('sonoma', 'Sonoma County', 'ソノマ')
) as child(slug, name, name_ja)
where parent.country_code = 'US' and parent.depth = 1 and parent.slug = 'california'
on conflict (country_code, parent_region_id, slug) do nothing;

create or replace function vinostoria_private.install_mvp_catalog(entries jsonb)
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare
    entry jsonb;
    country text;
    region uuid;
    grape uuid;
    producer uuid;
    cuvee uuid;
    harvest_year smallint;
    non_vintage boolean;
    wine_key smallint;
    wine uuid;
    profile jsonb;
    profile_parent uuid;
    profile_region uuid;
    stored_region uuid;
    profile_grapes uuid[];
    profile_citation uuid;
    story_data jsonb;
    story_wine uuid;
    source_data jsonb;
    citation uuid;
    citations uuid[];
    edition uuid;
    inserted_edition uuid;
    new_editions integer := 0;
begin
    if jsonb_typeof(entries) is distinct from 'array' then
        raise exception 'The MVP catalog must be an array' using errcode = '22023';
    end if;
    if exists (
        select 1 from jsonb_array_elements(entries) as item(entry_data)
        where jsonb_typeof(entry_data) is distinct from 'object'
            or (entry_data ? 'isNonVintage' and jsonb_typeof(entry_data->'isNonVintage') <> 'boolean')
            or (entry_data->>'vintage' is not null and jsonb_typeof(entry_data->'vintage') <> 'number')
    ) then
        raise exception 'Catalog entries require an object with a numeric vintage or an explicit NV flag'
            using errcode = '22023';
    end if;
    if exists (
        select 1 from jsonb_array_elements(entries) as item(entry_data)
        where entry_data ? 'cuveeSubregion' and (
            jsonb_typeof(entry_data->'cuveeSubregion') is distinct from 'string'
            or coalesce(entry_data->>'cuveeSubregion', '') !~ '^[a-z0-9]+(-[a-z0-9]+)*$'
            or jsonb_typeof(entry_data->'cuveeProfile') is distinct from 'object'
        )
    ) then
        raise exception 'A cuvée subregion requires a slug and a sourced cuvée profile' using errcode = '22023';
    end if;
    if exists (
        select 1 from jsonb_array_elements(entries) as item(entry_data)
        where entry_data ? 'cuveeStory'
        group by entry_data->>'producerSlug', entry_data->>'slug'
        having count(distinct entry_data->'cuveeStory') > 1
    ) then
        raise exception 'A batch cannot publish conflicting generic stories for the same cuvée' using errcode = '22023';
    end if;
    if exists (
        select 1 from jsonb_array_elements(entries) as item(entry_data)
        group by entry_data->>'producerSlug', entry_data->>'slug',
            case when (entry_data->>'isNonVintage')::boolean then 0 else coalesce((entry_data->>'vintage')::smallint, -1) end
        having count(*) > 1
    ) then
        raise exception 'A batch cannot repeat the same cuvée and vintage' using errcode = '22023';
    end if;

    perform pg_advisory_xact_lock(hashtext('vinostoria'), hashtext('install_mvp_catalog'));

    insert into public.countries (code, name, name_ja)
    values ('FR', 'France', 'フランス'), ('US', 'United States', 'アメリカ')
    on conflict (code) do nothing;

    insert into public.regions (country_code, slug, name, name_ja)
    values ('FR', 'bourgogne', 'Bourgogne', 'ブルゴーニュ'), ('US', 'california', 'California', 'カリフォルニア')
    on conflict (country_code, parent_region_id, slug) do nothing;

    insert into public.grape_varieties (slug, name, name_ja)
    values ('pinot-noir', 'Pinot Noir', 'ピノ・ノワール'), ('chardonnay', 'Chardonnay', 'シャルドネ')
    on conflict (slug) do nothing;

    for entry in select jsonb_array_elements(entries) loop
        country := entry->>'country';
        harvest_year := (entry->>'vintage')::smallint;
        non_vintage := coalesce((entry->>'isNonVintage')::boolean, false);
        if non_vintage and harvest_year is not null then
            raise exception 'An NV catalog entry cannot specify a harvest year' using errcode = '22023';
        end if;
        wine_key := case when non_vintage then 0 else coalesce(harvest_year, -1) end;
        if not non_vintage then
            entry := entry - 'isNonVintage';
        end if;
        if harvest_year is null then
            entry := entry - 'vintage';
        end if;
        if wine_key = -1 and (entry ? 'cards' or entry ? 'sources') then
            raise exception 'Use cuveeStory with independent sources to publish without a known vintage'
                using errcode = '22023';
        end if;

        select id into strict region from public.regions
        where country_code = country and depth = 1 and slug = entry->>'region';
        select id into strict grape from public.grape_varieties where slug = entry->>'grape';

        insert into public.producers (slug, name, name_ja)
        values (entry->>'producerSlug', entry->>'producer', entry->>'producerJa')
        on conflict (slug) do nothing;
        select id into strict producer from public.producers where slug = entry->>'producerSlug';

        insert into public.wine_cuvees (producer_id, slug, name, name_ja)
        values (producer, entry->>'slug', entry->>'name', entry->>'nameJa')
        on conflict (producer_id, slug) do nothing;
        select id into strict cuvee from public.wine_cuvees
        where producer_id = producer and slug = entry->>'slug'
        for update;

        insert into public.wines (cuvee_id, producer_id, region_id, slug, name, name_ja, vintage, is_non_vintage, style)
        values (cuvee, producer, region, entry->>'slug', entry->>'name', entry->>'nameJa', harvest_year, non_vintage, entry->>'style')
        on conflict (cuvee_id, vintage_key) do nothing;
        select id into strict wine from public.wines where cuvee_id = cuvee and vintage_key = wine_key;
        update public.wines set style = entry->>'style' where id = wine and style is null;

        insert into public.wine_grapes (wine_id, grape_id) values (wine, grape)
        on conflict (wine_id, grape_id) do nothing;

        profile := entry->'cuveeProfile';
        if profile is not null then
            source_data := profile->'source';
            if jsonb_typeof(profile) is distinct from 'object'
                or jsonb_typeof(profile->'grapes') is distinct from 'array'
                or coalesce(profile->>'style' not in ('red', 'white', 'rose', 'orange'), true)
                or coalesce(source_data->>'url', '') !~ '^https://[^[:space:]]+$'
                or coalesce(source_data->>'title', '') !~ U&'[^[:space:]\3000]'
                or coalesce(source_data->>'publisher', '') !~ U&'[^[:space:]\3000]'
            then
                raise exception 'A cuvée profile requires region, style, grapes, and a primary citation' using errcode = '22023';
            end if;
            select id into strict profile_parent from public.regions
            where country_code = profile->>'country' and depth = 1 and slug = profile->>'region';

            profile_region := profile_parent;
            if entry ? 'cuveeSubregion' then
                select child.id into profile_region
                from public.regions as child
                where child.parent_region_id = profile_parent and child.slug = entry->>'cuveeSubregion';
                if profile_region is null or region <> profile_parent then
                    raise exception 'The cuvée subregion must belong to the entry country and parent region'
                        using errcode = '22023';
                end if;
            end if;
            select array_agg(distinct variety.id order by variety.id) into profile_grapes
            from jsonb_array_elements_text(profile->'grapes') as grapes(slug)
            join public.grape_varieties as variety using (slug);
            if profile_grapes is null or cardinality(profile_grapes) <> jsonb_array_length(profile->'grapes') then
                raise exception 'A cuvée profile requires a distinct list of registered grapes' using errcode = '22023';
            end if;

            insert into public.sources (url, title, publisher)
            values (source_data->>'url', source_data->>'title', source_data->>'publisher')
            on conflict (url) do nothing;
            select id into strict profile_citation from public.sources where url = source_data->>'url';

            update public.wine_cuvees as target
            set region_id = profile_region, style = profile->>'style', profile_source_id = profile_citation
            where target.id = cuvee and target.profile_source_id is null;
            if found then
                insert into public.wine_cuvee_grapes (cuvee_id, grape_id)
                select cuvee, grape_id from unnest(profile_grapes) as variety(grape_id)
                on conflict (cuvee_id, grape_id) do nothing;
            elsif profile_region <> profile_parent then
                update public.wine_cuvees as target
                set region_id = profile_region
                where target.id = cuvee and target.region_id = profile_parent;
            end if;

            select target.region_id into strict stored_region
            from public.wine_cuvees as target
            where target.id = cuvee;

            if not exists (
                select 1 from public.wine_cuvees as target
                where target.id = cuvee
                    and (
                        stored_region = profile_region
                        or (not (entry ? 'cuveeSubregion') and exists (
                            select 1 from public.regions as child
                            where child.id = stored_region and child.parent_region_id = profile_parent
                        ))
                    )
                    and target.style = profile->>'style' and target.profile_source_id = profile_citation
                    and profile_grapes = array(
                        select variety.grape_id from public.wine_cuvee_grapes as variety
                        where variety.cuvee_id = cuvee order by variety.grape_id
                    )
            ) then
                raise exception 'The catalog profile conflicts with the confirmed profile for the cuvée'
                    using errcode = '22023';
            end if;

            if stored_region <> profile_parent then
                update public.wines as edition_wine
                set region_id = stored_region
                where edition_wine.id = wine and edition_wine.region_id = profile_parent;
            end if;
        end if;

        for story_data, story_wine, edition in
            select entry, wine,
                md5('vinostoria-mvp-catalog:' || (entry - array['imageUrl', 'cuveeStory', 'cuveeProfile', 'cuveeSubregion'])::text)::uuid
            where entry ? 'cards' or entry ? 'sources'
            union all
            select entry->'cuveeStory', null::uuid,
                md5('vinostoria-mvp-catalog:cuvee:' || cuvee::text || ':' || (entry->'cuveeStory')::text)::uuid
            where entry ? 'cuveeStory'
        loop
            if jsonb_typeof(story_data->'sources') is distinct from 'array'
                or jsonb_typeof(story_data->'cards') is distinct from 'array'
            then
                raise exception 'Each catalog story requires its own sources and cards' using errcode = '22023';
            end if;

            insert into public.wine_stories (id, cuvee_id, wine_id)
            values (edition, cuvee, story_wine)
            on conflict (id) do nothing
            returning id into inserted_edition;
            if inserted_edition is null then
                continue;
            end if;

            citations := array[]::uuid[];
            for source_data in select jsonb_array_elements(story_data->'sources') loop
                insert into public.sources (url, title, publisher)
                values (source_data->>'url', source_data->>'title', source_data->>'publisher')
                on conflict (url) do nothing;
                select id into strict citation from public.sources where url = source_data->>'url';
                if story_wine is not null then
                    insert into public.wine_sources (wine_id, source_id) values (wine, citation)
                    on conflict (wine_id, source_id) do nothing;
                end if;
                citations := array_append(citations, citation);
            end loop;

            insert into public.wine_story_cards (
                story_id, theme, body, plain_wording, discovery_number, discovery_text, tasting_focus, source_id
            )
            select edition, card->>'theme', card->>'body', card->>'plainWording',
                case when card ? 'discovery' then row_number() over (
                    partition by card ? 'discovery'
                    order by array_position(array['grape', 'land', 'maker', 'glass'], card->>'theme')
                )::smallint end,
                card->>'discovery', card->>'focus', citations[(card->>'sourceIndex')::integer + 1]
            from jsonb_array_elements(story_data->'cards') as cards(card);

            update public.wine_stories set published_at = now() where id = edition;

            update public.wine_stories as prior
            set retired_at = clock_timestamp(), superseded_by = edition
            where prior.cuvee_id = cuvee and prior.wine_id is not distinct from story_wine
                and prior.id <> edition and prior.published_at is not null and prior.retired_at is null;
            new_editions := new_editions + 1;
        end loop;
    end loop;

    update public.badge_definitions as badge
    set display_order = publication.position
    from (values ('napa-valley', 54), ('sonoma', 55)) as publication(region_slug, position)
    where badge.geography_country_code = 'US' and badge.geography_region_slug = publication.region_slug
        and badge.display_order is null
        and 1 = (select count(*) from public.regions as candidate
                 where candidate.country_code = 'US' and candidate.slug = publication.region_slug)
        and exists (
            select 1
            from public.wine_cuvees as target
            join public.regions as child on child.id = target.region_id
            join public.regions as parent on parent.id = child.parent_region_id
            where child.country_code = 'US' and child.slug = publication.region_slug
                and parent.slug = 'california' and parent.depth = 1
                and target.profile_source_id is not null
        );

    return new_editions;
end;
$$;
