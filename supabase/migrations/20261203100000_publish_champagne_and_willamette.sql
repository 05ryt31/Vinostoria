insert into public.regions (country_code, slug, name, name_ja)
values ('FR', 'champagne', 'Champagne', 'シャンパーニュ'), ('US', 'oregon', 'Oregon', 'オレゴン')
on conflict (country_code, parent_region_id, slug) do nothing;

insert into public.regions (country_code, parent_region_id, depth, slug, name, name_ja)
select country_code, id, depth + 1, 'willamette-valley', 'Willamette Valley', 'ウィラメット・ヴァレー'
from public.regions
where country_code = 'US' and depth = 1 and slug = 'oregon'
on conflict (country_code, parent_region_id, slug) do nothing;

create or replace function public.install_expanded_wine_catalog(reference_data jsonb, entries jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    published_count integer;
begin
    if jsonb_typeof(entries) is distinct from 'array' then
        raise exception 'The catalog requires country, region, grape, and entry arrays' using errcode = '22023';
    end if;

    if exists (
        select 1 from jsonb_array_elements(entries) as input(entry)
        where entry ? 'isSparkling'
            and (jsonb_typeof(entry->'isSparkling') is distinct from 'boolean' or not (entry ? 'cuveeProfile'))
    ) then
        raise exception 'Sparkling classification requires a boolean and a sourced cuvée profile' using errcode = '22023';
    end if;

    select vinostoria_private.install_expanded_wine_catalog(
        reference_data, coalesce(jsonb_agg(entry - 'isSparkling' order by position), '[]'::jsonb)
    )
    into published_count
    from jsonb_array_elements(entries) with ordinality as input(entry, position);

    update public.wine_cuvees as cuvee
    set is_sparkling = (entry->>'isSparkling')::boolean
    from jsonb_array_elements(entries) as input(entry), public.producers as producer
    where entry ? 'isSparkling'
        and producer.slug = entry->>'producerSlug'
        and cuvee.producer_id = producer.id and cuvee.slug = entry->>'slug'
        and cuvee.is_sparkling is null;

    if exists (
        select 1 from jsonb_array_elements(entries) as input(entry)
        join public.producers as producer on producer.slug = entry->>'producerSlug'
        join public.wine_cuvees as cuvee on cuvee.producer_id = producer.id and cuvee.slug = entry->>'slug'
        where entry ? 'isSparkling' and cuvee.is_sparkling is distinct from (entry->>'isSparkling')::boolean
    ) then
        raise exception 'Sparkling classification conflicts with the sourced cuvée' using errcode = '22023';
    end if;

    update public.badge_definitions as badge
    set display_order = release.position
    from (values ('FR', 'champagne', 45), ('US', 'willamette-valley', 56))
        as release(country_code, region_slug, position)
    where badge.geography_country_code = release.country_code
        and badge.geography_region_slug = release.region_slug
        and badge.display_order is null
        and 1 = (select count(*) from public.regions as candidate
                 where candidate.country_code = release.country_code and candidate.slug = release.region_slug)
        and exists (
            select 1
            from public.wine_cuvees as cuvee
            join public.regions as region on region.id = cuvee.region_id
            where region.country_code = release.country_code and region.slug = release.region_slug
                and cuvee.profile_source_id is not null
        );

    return published_count;
end;
$$;
