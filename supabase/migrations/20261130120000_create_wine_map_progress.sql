create function public.wine_map_progress()
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
    with visited_regions as (
        select principal_region_id as id, principal_region_name as name,
            country_code, country_name, count(*) as record_count
        from public.wine_record_details
        where user_id = (select auth.uid()) and principal_region_id is not null
        group by principal_region_id, principal_region_name, country_code, country_name
    ),
    visited_countries as (
        select country_code as code, country_name as name, sum(record_count) as record_count,
            jsonb_agg(
                jsonb_build_object('id', id, 'name', name, 'record_count', record_count) order by name, id
            ) as regions
        from visited_regions
        group by country_code, country_name
    )
    select coalesce(jsonb_agg(
        jsonb_build_object('code', code, 'name', name, 'record_count', record_count, 'regions', regions)
        order by name, code
    ), '[]'::jsonb)
    from visited_countries;
$$;

revoke all on function public.wine_map_progress() from public, anon, authenticated, service_role;
grant execute on function public.wine_map_progress() to authenticated;
