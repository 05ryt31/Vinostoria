alter table public.badge_definitions
    add column display_order smallint unique check (display_order > 0);

insert into public.badge_definitions (display_order, slug, name_ja, description_ja)
values
    (1, 'first-bottle', '最初の一本', '初めてワインを1本記録する'),
    (2, 'first-story', '物語のはじまり', '初めてワインの4つのストーリーをすべて読み終える'),
    (3, 'three-wines', '三つの出会い', '異なるワインを3種類記録する'),
    (4, 'ten-wines', 'ワインの書架', '異なるワインを10種類記録する'),
    (5, 'thirty-wines', '記憶のセラー', '異なるワインを30種類記録する'),
    (6, 'first-region', '最初の産地', '初めてワインの産地を世界地図に登録する'),
    (7, 'three-regions', '三つの風景', '異なる産地を3か所記録する（国単位）'),
    (8, 'five-regions', '土地をめぐる旅', '異なる産地を5か所記録する（国単位）'),
    (9, 'three-countries', '国境を越えて', '異なる3か国のワインを記録する'),
    (10, 'five-countries', '世界を彩る旅人', '異なる5か国のワインを記録する'),
    (11, 'first-grape', '葡萄との出会い', '初めてぶどう品種を図鑑に登録する'),
    (12, 'three-grapes', '三つの個性', '異なるぶどう品種を3種類記録する'),
    (13, 'five-grapes', '品種の探求者', '異なるぶどう品種を5種類記録する'),
    (14, 'three-colors', '三色の表情', '赤・白・ロゼのワインをそれぞれ1種類以上記録する'),
    (15, 'first-note', '一口の余韻', '初めてワインの味わいについてメモを残す'),
    (16, 'five-stories', '物語をたどって', '異なるワイン5本分のストーリーをすべて読み終える'),
    (17, 'three-vintages', '時を味わう', '異なる3つのヴィンテージ（収穫年）のワインを記録する'),
    (18, 'ten-stories', '物語の収集家', '異なるワイン10本分のストーリーをすべて読み終える'),
    (19, 'country-fr', 'フランスへの旅', 'フランス産ワインを初めて記録する'),
    (20, 'country-it', 'イタリアへの旅', 'イタリア産ワインを初めて記録する'),
    (21, 'country-es', 'スペインへの旅', 'スペイン産ワインを初めて記録する'),
    (22, 'country-cl', 'チリへの旅', 'チリ産ワインを初めて記録する'),
    (23, 'country-us', 'アメリカへの旅', 'アメリカ産ワインを初めて記録する'),
    (24, 'country-de', 'ドイツへの旅', 'ドイツ産ワインを初めて記録する'),
    (25, 'country-au', 'オーストラリアへの旅', 'オーストラリア産ワインを初めて記録する'),
    (26, 'country-ar', 'アルゼンチンへの旅', 'アルゼンチン産ワインを初めて記録する')
on conflict (slug) do update
set display_order = excluded.display_order, name_ja = excluded.name_ja, description_ja = excluded.description_ja;

grant select on public.badge_definitions to anon;
create policy public_achievement_read on public.badge_definitions
    for select to anon using (display_order is not null);

alter table public.user_badges
    add column earned_record_id uuid references public.wine_records (id) on delete set null;

create index user_badges_earned_record_idx on public.user_badges (earned_record_id)
    where earned_record_id is not null;

-- Invoker reads still use wine_records RLS. The award trigger supplies its owner explicitly.
create or replace view vinostoria_private.wine_record_metadata
with (security_invoker = true)
as
select
    record.id, record.user_id, record.wine_id, record.manual_wine_name, record.manual_producer_name,
    record.harvest_year, record.photo_path, record.stars, record.body_weight, record.mouthfeel,
    record.acidity, record.note, record.tasted_on, record.created_at, record.cuvee_id,
    record.is_non_vintage, record.vintage_key, record.story_id,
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
    and profile.profile_source_id is not null;

create function vinostoria_private.normalize_achievement_name(label text)
returns text
language sql
immutable
strict
set search_path = ''
return lower(btrim(regexp_replace(normalize(label, NFKC), '[[:space:]]+', ' ', 'g')));

create function vinostoria_private.award_record_achievements(owner_id uuid, record_id uuid)
returns void
language plpgsql
set search_path = ''
as $$
begin
    perform pg_advisory_xact_lock(hashtextextended('vinostoria.achievements:' || owner_id::text, 0));

    insert into public.user_grape_discoveries (user_id, grape_id, discovered_at)
    select owner_id, variety.id, min(record.created_at)
    from vinostoria_private.wine_record_metadata as record
    cross join lateral unnest(record.resolved_grape_ids) as variety(id)
    where record.user_id = owner_id
    group by variety.id
    on conflict do nothing;

    with owner_records as materialized (
        select cuvee_id, vintage_key, manual_wine_name, manual_producer_name
        from public.wine_records
        where user_id = owner_id
    ), manual_wines as (
        select distinct vintage_key,
            vinostoria_private.normalize_achievement_name(manual_producer_name) as producer_name,
            vinostoria_private.normalize_achievement_name(manual_wine_name) as wine_name
        from owner_records
        where cuvee_id is null and vintage_key > 0
    ), distinct_wines as (
        select cuvee_id, vintage_key, null::text as producer_name, null::text as wine_name
        from owner_records
        where cuvee_id is not null and vintage_key >= 0

        union

        select catalog.cuvee_id, manual.vintage_key,
            case when catalog.cuvee_id is null then manual.producer_name end,
            case when catalog.cuvee_id is null then manual.wine_name end
        from manual_wines as manual
        left join lateral (
            select (array_agg(cuvee.id))[1] as cuvee_id
            from public.wine_cuvees as cuvee
            join public.producers as producer on producer.id = cuvee.producer_id
            where manual.producer_name in (vinostoria_private.normalize_achievement_name(producer.name),
                vinostoria_private.normalize_achievement_name(producer.name_ja))
                and manual.wine_name in (vinostoria_private.normalize_achievement_name(cuvee.name),
                    vinostoria_private.normalize_achievement_name(cuvee.name_ja))
            having count(*) = 1
        ) as catalog on true
    ), totals as (
        select count(*) as bottles,
            (select count(*) from distinct_wines) as wines,
            count(distinct record.harvest_year) as years,
            count(distinct record.resolved_style)
                filter (where record.resolved_style in ('red', 'white', 'rose')) as colors,
            count(distinct region.country_code) as countries,
            array_agg(distinct region.country_code) filter (where region.country_code is not null) as country_codes,
            bool_or(record.note ~ U&'[^[:space:]\3000]') as has_note
        from vinostoria_private.wine_record_metadata as record
        left join public.regions as region on region.id = record.resolved_region_id
        where record.user_id = owner_id
    ), grapes as (
        select count(*) as total
        from public.user_grape_discoveries as discovery
        where discovery.user_id = owner_id
    ), qualified as (
        select rule.slug
        from totals cross join grapes
        cross join lateral (values
            ('first-bottle', totals.bottles >= 1),
            ('three-wines', totals.wines >= 3),
            ('ten-wines', totals.wines >= 10),
            ('thirty-wines', totals.wines >= 30),
            ('first-region', totals.countries >= 1),
            ('three-regions', totals.countries >= 3),
            ('five-regions', totals.countries >= 5),
            ('three-countries', totals.countries >= 3),
            ('five-countries', totals.countries >= 5),
            ('first-grape', grapes.total >= 1),
            ('three-grapes', grapes.total >= 3),
            ('five-grapes', grapes.total >= 5),
            ('three-colors', totals.colors = 3),
            ('first-note', totals.has_note),
            ('three-vintages', totals.years >= 3)
        ) as rule(slug, reached)
        where rule.reached

        union all

        select 'country-' || lower(code)
        from totals cross join lateral unnest(totals.country_codes) as country(code)
    )
    insert into public.user_badges (user_id, badge_id, earned_record_id)
    select owner_id, badge.id, record_id
    from qualified
    join public.badge_definitions as badge on badge.slug = qualified.slug and badge.display_order is not null
    on conflict do nothing;
end;
$$;

create function vinostoria_private.award_achievements_after_record_save()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if tg_op = 'UPDATE' and
        row(old.user_id, old.cuvee_id, old.wine_id, old.vintage_key, old.manual_wine_name, old.manual_producer_name, old.note)
        is not distinct from row(new.user_id, new.cuvee_id, new.wine_id, new.vintage_key,
            new.manual_wine_name, new.manual_producer_name, new.note)
    then
        return null;
    end if;

    perform vinostoria_private.award_record_achievements(new.user_id, new.id);
    return null;
end;
$$;

revoke all on function vinostoria_private.normalize_achievement_name(text),
    vinostoria_private.award_record_achievements(uuid, uuid),
    vinostoria_private.award_achievements_after_record_save()
from public, anon, authenticated, service_role;

create trigger award_achievements_after_record_save
    after insert or update of user_id, cuvee_id, wine_id, harvest_year, is_non_vintage,
        manual_wine_name, manual_producer_name, note
    on public.wine_records
    for each row execute function vinostoria_private.award_achievements_after_record_save();

do $$
declare
    owner_id uuid;
begin
    for owner_id in select distinct user_id from public.wine_records loop
        perform vinostoria_private.award_record_achievements(owner_id, null);
    end loop;
end;
$$;
