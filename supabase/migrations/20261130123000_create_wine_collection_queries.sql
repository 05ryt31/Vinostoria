create function public.wine_collection_records(
    search_text text default '',
    region_id uuid default null,
    grape_name text default null,
    cursor_created_at timestamptz default null,
    cursor_record_id uuid default null,
    page_size integer default 25
)
returns setof public.wine_record_details
language sql
stable
security invoker
set search_path = ''
as $$
    with query as (
        select case
            when char_length($1) <= 160 or $1 is null then
                lower(btrim(normalize(coalesce($1, ''), NFKC)))
        end as term
    )
    select record.*
    from public.wine_record_details as record
    cross join query
    left join public.wine_cuvees as cuvee on cuvee.id = record.cuvee_id
    left join public.producers as producer on producer.id = cuvee.producer_id
    left join public.regions as region on region.id = record.region_id
    left join public.regions as principal on principal.id = record.principal_region_id
    left join public.countries as country on country.code = record.country_code
    where
        (($4 is null and $5 is null)
            or ($4 is not null and $5 is not null and (record.created_at, record.id) < ($4, $5)))
        and ($2 is null or record.principal_region_id = $2)
        and ($3 is null or $3 = any(record.grapes))
        and (
            query.term = ''
            or exists (
                select 1
                from unnest(array[
                    record.wine_name, record.producer, record.harvest_year::text,
                    record.region_name, record.principal_region_name, record.country_name,
                    cuvee.name, producer.name, region.name, principal.name, country.name
                ]) as field(value)
                where strpos(lower(normalize(field.value, NFKC)), query.term) > 0
            )
            or exists (
                select 1
                from public.wine_grapes as grape
                join public.grape_varieties as variety on variety.id = grape.grape_id
                where grape.wine_id = record.wine_id
                    and (strpos(lower(normalize(variety.name, NFKC)), query.term) > 0
                        or strpos(lower(normalize(variety.name_ja, NFKC)), query.term) > 0)
            )
        )
    order by record.created_at desc, record.id desc
    limit least(greatest(coalesce($6, 25), 1), 51);
$$;

create function public.wine_collection_filters()
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
    with records as (
        select distinct principal_region_id, principal_region_name, grapes
        from public.wine_record_details
    ),
    regions as (
        select distinct principal_region_id as id, principal_region_name as name
        from records
        where principal_region_id is not null
    ),
    grape_names as (
        select distinct name
        from records
        cross join lateral unnest(records.grapes) as grape(name)
    )
    select jsonb_build_object(
        'regions', coalesce(
            (select jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name, id) from regions),
            '[]'::jsonb
        ),
        'grapes', coalesce(
            (select jsonb_agg(name order by name) from grape_names),
            '[]'::jsonb
        )
    );
$$;

revoke all on function public.wine_collection_records(text, uuid, text, timestamptz, uuid, integer),
    public.wine_collection_filters() from public, anon, authenticated, service_role;
grant execute on function public.wine_collection_records(text, uuid, text, timestamptz, uuid, integer),
    public.wine_collection_filters() to authenticated;
