alter table public.wines add column style text
    constraint wines_style check (style in ('red', 'white', 'rose', 'orange'));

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
    region.name_ja as region_name,
    principal.id as principal_region_id,
    principal.name_ja as principal_region_name,
    country.code as country_code,
    country.name_ja as country_name,
    array(
        select variety.name_ja
        from public.wine_grapes as grape
        join public.grape_varieties as variety on variety.id = grape.grape_id
        where grape.wine_id = wine.id
        order by variety.slug
    ) as grapes,
    wine.style
from public.wine_records as record
left join public.wine_cuvees as cuvee on cuvee.id = record.cuvee_id
left join public.producers as producer on producer.id = cuvee.producer_id
left join public.wines as wine on wine.id = record.wine_id
left join public.regions as region on region.id = wine.region_id
left join public.countries as country on country.code = region.country_code
left join lateral (
    with recursive ancestors (id, parent_region_id, name_ja) as (
        select region.id, region.parent_region_id, region.name_ja
        where region.id is not null
        union all
        select parent.id, parent.parent_region_id, parent.name_ja
        from ancestors
        join public.regions as parent on parent.id = ancestors.parent_region_id
    )
    select id, name_ja
    from ancestors
    where parent_region_id is null
) as principal on true
where record.user_id = (select auth.uid());
