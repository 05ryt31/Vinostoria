alter table public.wine_cuvees
    add column region_id uuid references public.regions (id),
    add column style text constraint wine_cuvees_style check (style in ('red', 'white', 'rose', 'orange')),
    add column profile_source_id uuid references public.sources (id),
    add constraint wine_cuvees_profile_source_required
        check (profile_source_id is not null or (region_id is null and style is null));

create table public.wine_cuvee_grapes (
    cuvee_id uuid not null references public.wine_cuvees (id) on delete cascade,
    grape_id uuid not null references public.grape_varieties (id),
    primary key (cuvee_id, grape_id)
);

create index wine_cuvee_grapes_grape_idx on public.wine_cuvee_grapes (grape_id);

alter table public.wine_cuvee_grapes enable row level security;
revoke all on table public.wine_cuvee_grapes from public, anon, authenticated, service_role;
grant select on table public.wine_cuvee_grapes to authenticated;
grant select, insert, update, delete on table public.wine_cuvee_grapes to service_role;
create policy authenticated_catalog_read on public.wine_cuvee_grapes for select to authenticated using (true);

-- A legacy unspecified edition (vintage_key = -1) is not exact evidence for an unknown year.
-- Common facts come only from a sourced cuvée profile, regardless of installed vintages.
create view vinostoria_private.wine_record_metadata
with (security_invoker = true)
as
select
    record.*,
    coalesce(wine.region_id, profile.region_id) as resolved_region_id,
    case when wine.id is not null then wine.style else profile.style end as resolved_style,
    array(
        select grapes.grape_id
        from public.wine_grapes as grapes
        where grapes.wine_id = wine.id
        union all
        select grapes.grape_id
        from public.wine_cuvee_grapes as grapes
        where wine.id is null and grapes.cuvee_id = profile.id
    ) as resolved_grape_ids
from public.wine_records as record
left join public.wines as wine on wine.id = record.wine_id and wine.vintage_key <> -1
left join public.wine_cuvees as profile on profile.id = record.cuvee_id
    and profile.profile_source_id is not null
where record.user_id = (select auth.uid());

revoke all on vinostoria_private.wine_record_metadata from public, anon, authenticated, service_role;
grant select on vinostoria_private.wine_record_metadata to authenticated;

create or replace view public.wine_record_details
with (security_invoker = true)
as
select
    record.id,
    record.user_id,
    record.photo_path,
    record.cuvee_id,
    record.wine_id,
    record.story_id,
    record.manual_wine_name,
    record.manual_producer_name,
    record.harvest_year,
    record.is_non_vintage,
    record.stars,
    record.body_weight,
    record.mouthfeel,
    record.acidity,
    record.note,
    record.tasted_on,
    record.created_at,
    coalesce(cuvee.name_ja, cuvee.name, record.manual_wine_name) as wine_name,
    coalesce(producer.name_ja, producer.name, record.manual_producer_name) as producer,
    region.id as region_id,
    coalesce(region.name_ja, region.name) as region_name,
    principal.id as principal_region_id,
    principal.name_ja as principal_region_name,
    country.code as country_code,
    coalesce(country.name_ja, country.name) as country_name,
    array(
        select coalesce(variety.name_ja, variety.name)
        from public.grape_varieties as variety
        where variety.id = any(record.resolved_grape_ids)
        order by variety.slug
    ) as grapes,
    record.resolved_style as style
from vinostoria_private.wine_record_metadata as record
left join public.wine_cuvees as cuvee on cuvee.id = record.cuvee_id
left join public.producers as producer on producer.id = cuvee.producer_id
left join public.regions as region on region.id = record.resolved_region_id
left join public.countries as country on country.code = region.country_code
left join lateral (
    with recursive ancestors (id, parent_region_id, name_ja) as (
        select region.id, region.parent_region_id, coalesce(region.name_ja, region.name)
        where region.id is not null
        union all
        select parent.id, parent.parent_region_id, coalesce(parent.name_ja, parent.name)
        from ancestors
        join public.regions as parent on parent.id = ancestors.parent_region_id
    )
    select id, name_ja
    from ancestors
    where parent_region_id is null
) as principal on true;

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
        select prior.id, prior.photo_path, prior.tasted_on,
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
            'record_id', id, 'photo_path', photo_path, 'tasted_on', tasted_on,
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

create or replace function public.wine_collection_records(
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
                from vinostoria_private.wine_record_metadata as metadata
                join public.grape_varieties as variety on variety.id = any(metadata.resolved_grape_ids)
                where metadata.id = record.id
                    and (strpos(lower(normalize(variety.name, NFKC)), query.term) > 0
                        or strpos(lower(normalize(variety.name_ja, NFKC)), query.term) > 0)
            )
        )
    order by record.created_at desc, record.id desc
    limit least(greatest(coalesce($6, 25), 1), 51);
$$;
