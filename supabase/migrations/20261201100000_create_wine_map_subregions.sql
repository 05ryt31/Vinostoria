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
        select region.id, region.parent_region_id, region.country_code,
            coalesce(region.name_ja, region.name) as name, recorded.record_count
        from recorded_regions as recorded
        join public.regions as region on region.id = recorded.id
        union all
        select parent.id, parent.parent_region_id, parent.country_code,
            coalesce(parent.name_ja, parent.name), child.record_count
        from visited_ancestors as child
        join public.regions as parent on parent.id = child.parent_region_id
    ),
    visited_regions as (
        select id, parent_region_id, country_code, name, sum(record_count) as record_count
        from visited_ancestors
        group by id, parent_region_id, country_code, name
    ),
    visited_countries as (
        select country.code, coalesce(country.name_ja, country.name) as name,
            sum(region.record_count) filter (where region.parent_region_id is null) as record_count,
            jsonb_agg(
                jsonb_build_object('id', region.id, 'name', region.name, 'record_count', region.record_count)
                order by region.name, region.id
            ) filter (where region.parent_region_id is null) as regions,
            coalesce(jsonb_agg(
                jsonb_build_object(
                    'id', region.id, 'name', region.name, 'record_count', region.record_count,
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

create function public.wine_map_region_records(region_id uuid)
returns setof public.wine_record_details
language sql
stable
security invoker
set search_path = ''
as $$
    with recursive branch as (
        select id, country_code
        from public.regions
        where id = $1
        union all
        select child.id, child.country_code
        from branch
        join public.regions as child on child.country_code = branch.country_code
            and child.parent_region_id = branch.id
    )
    select record.*
    from public.wine_record_details as record
    join branch on branch.id = record.region_id
    where record.user_id = (select auth.uid());
$$;

revoke all on function public.wine_map_region_records(uuid) from public, anon, authenticated, service_role;
grant execute on function public.wine_map_region_records(uuid) to authenticated;
