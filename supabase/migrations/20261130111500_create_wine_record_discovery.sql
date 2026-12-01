create index wine_records_owner_saved_order_idx on public.wine_records (user_id, created_at desc, id desc);

create function public.wine_record_discovery(record_id uuid)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
    with recursive
    target as (
        select record.id, record.user_id, record.created_at, record.cuvee_id, record.wine_id,
            record.harvest_year, wine.region_id
        from public.wine_records as record
        left join public.wines as wine on wine.id = record.wine_id
        where record.id = $1 and record.user_id = (select auth.uid())
    ),
    previous_records as (
        select record.id, record.cuvee_id, record.wine_id, record.harvest_year,
            record.photo_path, record.tasted_on, record.created_at, wine.region_id
        from target
        join public.wine_records as record on record.user_id = target.user_id
            and (record.created_at, record.id) < (target.created_at, target.id)
        left join public.wines as wine on wine.id = record.wine_id
    ),
    visited_region_ids as (
        select region_id from target where region_id is not null
        union
        select region_id from previous_records where region_id is not null
    ),
    ancestors(source_id, id, parent_region_id, country_code, name) as (
        select region.id, region.id, region.parent_region_id, region.country_code, region.name_ja
        from visited_region_ids
        join public.regions as region on region.id = visited_region_ids.region_id
        union all
        select ancestors.source_id, parent.id, parent.parent_region_id, parent.country_code, parent.name_ja
        from ancestors
        join public.regions as parent on parent.id = ancestors.parent_region_id
    ),
    principal_regions as (
        select source_id, id, country_code, name
        from ancestors
        where parent_region_id is null
    ),
    current_bottle as (
        select target.*, region.id as principal_id, region.name as principal_name, region.country_code
        from target
        left join principal_regions as region on region.source_id = target.region_id
    ),
    prior_bottles as (
        select previous_records.*, region.id as principal_id, region.name as principal_name, region.country_code
        from previous_records
        left join principal_regions as region on region.source_id = previous_records.region_id
    ),
    connection as (
        select prior.id, prior.photo_path, prior.tasted_on, producer.name_ja as producer,
            coalesce(cuvee.name_ja, cuvee.name) as wine_name, prior.harvest_year,
            case
                when prior.cuvee_id = current_bottle.cuvee_id then 'sameCuvee'
                when grape.name is not null then 'sameGrape'
                else 'sameRegion'
            end as kind,
            case
                when prior.cuvee_id = current_bottle.cuvee_id then null
                else coalesce(grape.name, prior.principal_name)
            end as common_name,
            case
                when prior.cuvee_id = current_bottle.cuvee_id
                    and prior.harvest_year <> current_bottle.harvest_year then
                    jsonb_build_object('kind', 'vintage', 'previous', prior.harvest_year::text,
                        'current', current_bottle.harvest_year::text)
                when prior.principal_id <> current_bottle.principal_id then
                    jsonb_build_object('kind', 'region', 'previous', prior.principal_name,
                        'current', current_bottle.principal_name)
            end as difference
        from current_bottle
        cross join prior_bottles as prior
        join public.wine_cuvees as cuvee on cuvee.id = prior.cuvee_id
        join public.producers as producer on producer.id = cuvee.producer_id
        left join lateral (
            select variety.name_ja as name
            from public.wine_grapes as current_grape
            join public.wine_grapes as previous_grape on previous_grape.grape_id = current_grape.grape_id
            join public.grape_varieties as variety on variety.id = current_grape.grape_id
            where current_grape.wine_id = current_bottle.wine_id and previous_grape.wine_id = prior.wine_id
            order by variety.slug
            limit 1
        ) as grape on true
        where prior.cuvee_id = current_bottle.cuvee_id
            or grape.name is not null
            or prior.principal_id = current_bottle.principal_id
        order by prior.created_at desc, prior.id desc
        limit 1
    )
    select jsonb_build_object(
        'is_first_record', not exists (select from previous_records),
        'connection', (select jsonb_build_object(
            'record_id', id, 'photo_path', photo_path, 'tasted_on', tasted_on,
            'producer', producer, 'wine_name', wine_name, 'harvest_year', harvest_year,
            'kind', kind, 'common_name', common_name, 'difference', difference
        ) from connection),
        'new_country', case
            when country.code is not null and not exists (
                select from prior_bottles where prior_bottles.country_code = country.code
            ) then jsonb_build_object('code', country.code, 'name', country.name_ja)
        end,
        'new_region', case
            when current_bottle.principal_id is not null and not exists (
                select from prior_bottles where prior_bottles.principal_id = current_bottle.principal_id
            ) then jsonb_build_object(
                'id', current_bottle.principal_id, 'country_code', current_bottle.country_code,
                'name', current_bottle.principal_name
            )
        end
    )
    from current_bottle
    left join public.countries as country on country.code = current_bottle.country_code;
$$;

revoke all on function public.wine_record_discovery(uuid) from public, anon, authenticated, service_role;
grant execute on function public.wine_record_discovery(uuid) to authenticated;
