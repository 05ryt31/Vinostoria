create or replace function public.wine_record_discovery(record_id uuid)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
    with recursive
    target as (
        select record.id, record.user_id, record.created_at, record.cuvee_id, record.harvest_year,
            record.resolved_region_id as region_id, record.resolved_grape_ids as grape_ids
        from vinostoria_private.wine_record_metadata as record
        where record.id = $1
    ),
    previous_records as (
        select record.id, record.cuvee_id, record.harvest_year, record.photo_path, record.tasted_on,
            record.created_at, record.resolved_region_id as region_id, record.resolved_grape_ids as grape_ids
        from target
        join vinostoria_private.wine_record_metadata as record on record.user_id = target.user_id
            and (record.created_at, record.id) < (target.created_at, target.id)
    ),
    visited_region_ids as (
        select region_id from target where region_id is not null
        union
        select region_id from previous_records where region_id is not null
    ),
    ancestors(source_id, id, parent_region_id, country_code, name) as (
        select region.id, region.id, region.parent_region_id, region.country_code,
            coalesce(region.name_ja, region.name)
        from visited_region_ids
        join public.regions as region on region.id = visited_region_ids.region_id
        union all
        select ancestors.source_id, parent.id, parent.parent_region_id, parent.country_code,
            coalesce(parent.name_ja, parent.name)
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
        select prior.id, prior.cuvee_id, prior.photo_path, prior.tasted_on,
            coalesce(producer.name_ja, producer.name) as producer,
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
            select coalesce(variety.name_ja, variety.name) as name
            from public.grape_varieties as variety
            where variety.id = any(current_bottle.grape_ids) and variety.id = any(prior.grape_ids)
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
            'record_id', id, 'cuvee_id', cuvee_id, 'photo_path', photo_path, 'tasted_on', tasted_on,
            'producer', producer, 'wine_name', wine_name, 'harvest_year', harvest_year,
            'kind', kind, 'common_name', common_name, 'difference', difference
        ) from connection),
        'new_country', case
            when country.code is not null and not exists (
                select from prior_bottles where prior_bottles.country_code = country.code
            ) then jsonb_build_object('code', country.code, 'name', coalesce(country.name_ja, country.name))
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
