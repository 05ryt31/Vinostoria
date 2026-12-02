create or replace function public.wine_map_progress()
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
    with recursive
    recorded_regions as (
        select resolved_region_id as id, count(*) as record_count
        from vinostoria_private.wine_record_metadata
        where user_id = (select auth.uid()) and resolved_region_id is not null
        group by resolved_region_id
    ),
    visited_ancestors as (
        select region.id, region.parent_region_id, region.country_code, region.slug,
            coalesce(region.name_ja, region.name) as name, recorded.record_count
        from recorded_regions as recorded
        join public.regions as region on region.id = recorded.id
        union all
        select parent.id, parent.parent_region_id, parent.country_code, parent.slug,
            coalesce(parent.name_ja, parent.name), child.record_count
        from visited_ancestors as child
        join public.regions as parent on parent.id = child.parent_region_id
    ),
    visited_regions as (
        select id, parent_region_id, country_code, slug, name, sum(record_count) as record_count
        from visited_ancestors
        group by id, parent_region_id, country_code, slug, name
    ),
    visited_countries as (
        select country.code, coalesce(country.name_ja, country.name) as name,
            sum(region.record_count) filter (where region.parent_region_id is null) as record_count,
            jsonb_agg(
                jsonb_build_object('id', region.id, 'slug', region.slug, 'name', region.name, 'record_count', region.record_count)
                order by region.name, region.id
            ) filter (where region.parent_region_id is null) as regions,
            coalesce(jsonb_agg(
                jsonb_build_object(
                    'id', region.id, 'slug', region.slug, 'name', region.name, 'record_count', region.record_count,
                    'parent_region_id', region.parent_region_id
                ) order by region.name, region.id
            ) filter (where region.parent_region_id is not null), '[]'::jsonb) as subregions
        from visited_regions as region
        join public.countries as country on country.code = region.country_code
        group by country.code
    )
    select coalesce(jsonb_agg(
        jsonb_build_object(
            'code', code, 'name', name, 'record_count', record_count, 'regions', regions, 'subregions', subregions
        ) order by name, code
    ), '[]'::jsonb)
    from visited_countries;
$$;
