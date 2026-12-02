-- Keep definitions and artwork for catalog additions without publishing them ahead of a confirmed cuvée.
alter table public.badge_definitions
    add column geography_country_code text,
    add column geography_name_ja text,
    add column geography_region_slug text,
    add constraint badge_geography_shape check (
        (geography_country_code is null and geography_name_ja is null and geography_region_slug is null)
        or (geography_country_code is not null and geography_country_code ~ '^[A-Z]{2}$'
            and geography_name_ja is not null)
    );

create unique index badge_geography_target_idx
    on public.badge_definitions (geography_country_code, geography_region_slug) nulls not distinct
    where geography_country_code is not null;

alter policy authenticated_catalog_read on public.badge_definitions
    using (display_order is not null);

-- Unpublished artwork slots: countries 31–43, Champagne 45, and US regions 54–56.
insert into public.badge_definitions (
    display_order, slug, name_ja, description_ja, geography_country_code, geography_name_ja, geography_region_slug
)
values
    (19, 'country-fr', 'フランスへの旅', 'フランス産のワインを初めて記録する', 'FR', 'フランス', null),
    (20, 'country-it', 'イタリアへの旅', 'イタリア産のワインを初めて記録する', 'IT', 'イタリア', null),
    (21, 'country-es', 'スペインへの旅', 'スペイン産のワインを初めて記録する', 'ES', 'スペイン', null),
    (22, 'country-cl', 'チリへの旅', 'チリ産のワインを初めて記録する', 'CL', 'チリ', null),
    (23, 'country-us', 'アメリカへの旅', 'アメリカ産のワインを初めて記録する', 'US', 'アメリカ', null),
    (24, 'country-de', 'ドイツへの旅', 'ドイツ産のワインを初めて記録する', 'DE', 'ドイツ', null),
    (25, 'country-au', 'オーストラリアへの旅', 'オーストラリア産のワインを初めて記録する', 'AU', 'オーストラリア', null),
    (26, 'country-ar', 'アルゼンチンへの旅', 'アルゼンチン産のワインを初めて記録する', 'AR', 'アルゼンチン', null),
    (27, 'country-jp', '日本への旅', '日本産のワインを初めて記録する', 'JP', '日本', null),
    (28, 'country-nz', 'ニュージーランドへの旅', 'ニュージーランド産のワインを初めて記録する', 'NZ', 'ニュージーランド', null),
    (29, 'country-pt', 'ポルトガルへの旅', 'ポルトガル産のワインを初めて記録する', 'PT', 'ポルトガル', null),
    (30, 'country-za', '南アフリカへの旅', '南アフリカ産のワインを初めて記録する', 'ZA', '南アフリカ', null),
    (null, 'country-at', 'オーストリアへの旅', 'オーストリア産のワインを初めて記録する', 'AT', 'オーストリア', null),
    (null, 'country-gr', 'ギリシャへの旅', 'ギリシャ産のワインを初めて記録する', 'GR', 'ギリシャ', null),
    (null, 'country-ge', 'ジョージアへの旅', 'ジョージア産のワインを初めて記録する', 'GE', 'ジョージア', null),
    (null, 'country-hu', 'ハンガリーへの旅', 'ハンガリー産のワインを初めて記録する', 'HU', 'ハンガリー', null),
    (null, 'country-ca', 'カナダへの旅', 'カナダ産のワインを初めて記録する', 'CA', 'カナダ', null),
    (null, 'country-cn', '中国への旅', '中国産のワインを初めて記録する', 'CN', '中国', null),
    (null, 'country-uy', 'ウルグアイへの旅', 'ウルグアイ産のワインを初めて記録する', 'UY', 'ウルグアイ', null),
    (null, 'country-ch', 'スイスへの旅', 'スイス産のワインを初めて記録する', 'CH', 'スイス', null),
    (null, 'country-hr', 'クロアチアへの旅', 'クロアチア産のワインを初めて記録する', 'HR', 'クロアチア', null),
    (null, 'country-ro', 'ルーマニアへの旅', 'ルーマニア産のワインを初めて記録する', 'RO', 'ルーマニア', null),
    (null, 'country-md', 'モルドバへの旅', 'モルドバ産のワインを初めて記録する', 'MD', 'モルドバ', null),
    (null, 'country-bg', 'ブルガリアへの旅', 'ブルガリア産のワインを初めて記録する', 'BG', 'ブルガリア', null),
    (null, 'country-br', 'ブラジルへの旅', 'ブラジル産のワインを初めて記録する', 'BR', 'ブラジル', null),
    (44, 'region-bourgogne', 'ブルゴーニュの物語', 'ブルゴーニュのワインを初めて記録する', 'FR', 'ブルゴーニュ', 'bourgogne'),
    (null, 'region-champagne', 'シャンパーニュの物語', 'シャンパーニュのワインを初めて記録する', 'FR', 'シャンパーニュ', 'champagne'),
    (46, 'region-bordeaux', 'ボルドーの物語', 'ボルドーのワインを初めて記録する', 'FR', 'ボルドー', 'bordeaux'),
    (47, 'region-alsace', 'アルザスの物語', 'アルザスのワインを初めて記録する', 'FR', 'アルザス', 'alsace'),
    (48, 'region-loire', 'ロワールの物語', 'ロワールのワインを初めて記録する', 'FR', 'ロワール', 'loire'),
    (49, 'region-rhone', 'ローヌの物語', 'ローヌのワインを初めて記録する', 'FR', 'ローヌ', 'rhone-valley'),
    (50, 'region-toscana', 'トスカーナの物語', 'トスカーナのワインを初めて記録する', 'IT', 'トスカーナ', 'tuscany'),
    (51, 'region-piemonte', 'ピエモンテの物語', 'ピエモンテのワインを初めて記録する', 'IT', 'ピエモンテ', 'piedmont'),
    (52, 'region-veneto', 'ヴェネトの物語', 'ヴェネトのワインを初めて記録する', 'IT', 'ヴェネト', 'veneto'),
    (53, 'region-sicilia', 'シチリアの物語', 'シチリアのワインを初めて記録する', 'IT', 'シチリア', 'sicily'),
    (null, 'region-napa-valley', 'ナパ・バレーの物語', 'ナパ・バレーのワインを初めて記録する', 'US', 'ナパ・バレー', 'napa-valley'),
    (null, 'region-sonoma', 'ソノマの物語', 'ソノマのワインを初めて記録する', 'US', 'ソノマ', 'sonoma'),
    (null, 'region-willamette-valley', 'ウィラメット・バレーの物語', 'ウィラメット・バレーのワインを初めて記録する', 'US', 'ウィラメット・バレー', 'willamette-valley'),
    (57, 'region-yamanashi', '山梨の物語', '山梨のワインを初めて記録する', 'JP', '山梨', 'yamanashi'),
    (58, 'region-nagano', '長野の物語', '長野のワインを初めて記録する', 'JP', '長野', 'nagano'),
    (59, 'region-hokkaido', '北海道の物語', '北海道のワインを初めて記録する', 'JP', '北海道', 'hokkaido'),
    (60, 'region-rioja', 'リオハの物語', 'リオハのワインを初めて記録する', 'ES', 'リオハ', 'rioja'),
    (61, 'region-douro', 'ドウロの物語', 'ドウロのワインを初めて記録する', 'PT', 'ドウロ', 'douro'),
    (62, 'region-mendoza', 'メンドーサの物語', 'メンドーサのワインを初めて記録する', 'AR', 'メンドーサ', 'mendoza'),
    (63, 'region-marlborough', 'マールボロの物語', 'マールボロのワインを初めて記録する', 'NZ', 'マールボロ', 'marlborough')
on conflict (slug) do update
set display_order = excluded.display_order,
    description_ja = excluded.description_ja,
    geography_country_code = excluded.geography_country_code,
    geography_name_ja = excluded.geography_name_ja,
    geography_region_slug = excluded.geography_region_slug;

create or replace function vinostoria_private.award_record_achievements(owner_id uuid, record_id uuid)
returns void
language plpgsql
set search_path = ''
as $$
begin
    perform pg_advisory_xact_lock(hashtextextended('vinostoria.achievements:' || owner_id::text, 0));

    insert into public.user_grape_discoveries (user_id, grape_id, discovered_at)
    select owner_id, grape.id, min(record.created_at)
    from vinostoria_private.wine_record_metadata as record
    cross join lateral unnest(record.resolved_grape_ids) as variety(id)
    join public.grape_varieties as grape on grape.id = variety.id
    where record.user_id = owner_id and grape.slug in ('pinot-noir', 'chardonnay')
    group by grape.id
    on conflict do nothing;

    with recursive saved_region_chain as (
        select region.id, region.parent_region_id, region.country_code, region.slug
        from vinostoria_private.wine_record_metadata as record
        join public.regions as region on region.id = record.resolved_region_id
        where record.id = record_id and record.user_id = owner_id

        union all

        select parent.id, parent.parent_region_id, parent.country_code, parent.slug
        from saved_region_chain as child
        join public.regions as parent on parent.id = child.parent_region_id
    ), owner_records as materialized (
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
            bool_or(record.note ~ U&'[^[:space:]\3000]') as has_note
        from vinostoria_private.wine_record_metadata as record
        left join public.regions as region on region.id = record.resolved_region_id
        where record.user_id = owner_id
    ), grapes as (
        select count(*) as total
        from public.user_grape_discoveries as discovery
        join public.grape_varieties as grape on grape.id = discovery.grape_id
        where discovery.user_id = owner_id and grape.slug in ('pinot-noir', 'chardonnay')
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

        select badge.slug
        from public.badge_definitions as badge
        where badge.geography_country_code is not null
            and exists (
                select 1 from saved_region_chain as region
                where region.country_code = badge.geography_country_code
                    and (badge.geography_region_slug is null or (
                        region.slug = badge.geography_region_slug
                        -- Slugs are unique within a parent. Require an unambiguous target anywhere in the country.
                        and not exists (
                            select 1 from public.regions as other
                            where other.country_code = region.country_code and other.slug = region.slug
                                and other.id <> region.id
                        )
                    ))
            )
    )
    insert into public.user_badges (user_id, badge_id, earned_record_id)
    select owner_id, badge.id, record_id
    from qualified
    join public.badge_definitions as badge on badge.slug = qualified.slug and badge.display_order is not null
    on conflict do nothing;
end;
$$;
