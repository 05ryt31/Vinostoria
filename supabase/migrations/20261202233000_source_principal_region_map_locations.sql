alter table public.regions
    add column map_latitude double precision,
    add column map_longitude double precision,
    add column map_source_id uuid references public.sources (id),
    add constraint regions_map_location_complete check (
        (map_latitude is null and map_longitude is null and map_source_id is null)
        or (map_latitude is not null and map_latitude between -90 and 90
            and map_longitude is not null and map_longitude between -180 and 180
            and map_source_id is not null)
    );

-- Provision the same canonical countries and regions as the catalog on a fresh database.
insert into public.countries (code, name, name_ja)
values ('FR', 'France', 'フランス'), ('US', 'United States', 'アメリカ')
on conflict (code) do nothing;

insert into public.sources (url, title, publisher)
values
    ('https://bourgogne-maps.fr/', 'Bourgogne Maps', 'Bureau Interprofessionnel des Vins de Bourgogne'),
    ('https://www.ttb.gov/regulated-commodities/beverage-alcohol/wine/ava-map-explorer',
        'AVA Map Explorer', 'Alcohol and Tobacco Tax and Trade Bureau')
on conflict (url) do nothing;

insert into public.regions (country_code, slug, name, name_ja, map_latitude, map_longitude, map_source_id)
select point.country_code, point.slug, point.name, point.name_ja, point.latitude, point.longitude, source.id
from (values
    ('FR', 'bourgogne', 'Bourgogne', 'ブルゴーニュ', 47.02, 4.84, 'https://bourgogne-maps.fr/'),
    ('US', 'california', 'California', 'カリフォルニア', 38.30, -122.29,
        'https://www.ttb.gov/regulated-commodities/beverage-alcohol/wine/ava-map-explorer')
) as point(country_code, slug, name, name_ja, latitude, longitude, source_url)
join public.sources as source on source.url = point.source_url
on conflict (country_code, parent_region_id, slug) do update
set map_latitude = excluded.map_latitude,
    map_longitude = excluded.map_longitude,
    map_source_id = excluded.map_source_id;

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
                || case when source.id is not null then jsonb_build_object('map_location', jsonb_build_object(
                    'latitude', master.map_latitude, 'longitude', master.map_longitude, 'source_url', source.url
                )) else '{}'::jsonb end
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
        join public.regions as master on master.id = region.id
        left join public.sources as source on source.id = master.map_source_id
        group by country.code
    )
    select coalesce(jsonb_agg(
        jsonb_build_object(
            'code', code, 'name', name, 'record_count', record_count, 'regions', regions, 'subregions', subregions
        ) order by name, code
    ), '[]'::jsonb)
    from visited_countries;
$$;
