begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;
select plan(18);

set local role anon;
select results_eq(
    $$select count(*) filter (where geography_country_code is null),
        count(*) filter (where geography_country_code is not null and geography_region_slug is null),
        count(*) filter (where geography_region_slug is not null)
      from public.badge_definitions where display_order is not null
        and slug not in ('region-champagne', 'region-napa-valley', 'region-sonoma', 'region-willamette-valley')$$,
    $$values (18::bigint, 12::bigint, 16::bigint)$$,
    'anonymous clients can browse all three groups of achievement definitions'
);
select set_eq(
    $$select geography_country_code || '/' || coalesce(geography_region_slug, '')
      from public.badge_definitions where display_order is not null and geography_country_code is not null
        and slug not in ('region-champagne', 'region-napa-valley', 'region-sonoma', 'region-willamette-valley')$$,
    $$values ('AR/'), ('AU/'), ('CL/'), ('DE/'), ('ES/'), ('FR/'), ('IT/'), ('JP/'), ('NZ/'), ('PT/'), ('US/'), ('ZA/'),
        ('AR/mendoza'), ('ES/rioja'), ('FR/alsace'), ('FR/bordeaux'), ('FR/bourgogne'), ('FR/loire'), ('FR/rhone-valley'),
        ('IT/piedmont'), ('IT/sicily'), ('IT/tuscany'), ('IT/veneto'),
        ('JP/hokkaido'), ('JP/nagano'), ('JP/yamanashi'), ('NZ/marlborough'), ('PT/douro')$$,
    'published targets match the curated countries and region slugs supported by the catalog'
);
reset role;
select is(
    (select count(*) from public.badge_definitions
     where geography_country_code is not null and display_order is null
        and slug not in ('region-champagne', 'region-napa-valley', 'region-sonoma', 'region-willamette-valley')),
    13::bigint, 'unpublished definitions are retained for later catalog additions'
);

-- The default seed supplies only part of the catalog. CI also runs this test after the expanded catalog import.
select exists (select 1 from public.wine_cuvees offset 12) as expanded_catalog \gset
\if :expanded_catalog
select results_eq(
    $$select slug, display_order::integer from public.badge_definitions
      where slug in ('region-champagne', 'region-napa-valley', 'region-sonoma', 'region-willamette-valley') order by display_order$$,
    $$values ('region-champagne'::text, 45), ('region-napa-valley', 54),
              ('region-sonoma', 55), ('region-willamette-valley', 56)$$,
    'the sourced catalog makes all four newly covered regional achievements available'
);
select is_empty(
    $$with recursive catalog_origins (region_id) as (
        select region_id from public.wine_cuvees where profile_source_id is not null and region_id is not null
        union
        select region_id from public.wines where vintage_key <> -1 and region_id is not null
    ), recordable_regions (id, country_code, slug, parent_region_id) as (
        select region.id, region.country_code, region.slug, region.parent_region_id
        from catalog_origins join public.regions as region on region.id = catalog_origins.region_id
        union
        select parent.id, parent.country_code, parent.slug, parent.parent_region_id
        from recordable_regions as region join public.regions as parent on parent.id = region.parent_region_id
    )
    select badge.slug
    from public.badge_definitions as badge
    where badge.display_order is not null and badge.geography_country_code is not null
        and not exists (
            select 1 from recordable_regions as region
            where region.country_code = badge.geography_country_code
                and (badge.geography_region_slug is null or (
                    badge.geography_region_slug = region.slug
                    and (select count(*) from public.regions as candidate
                         where candidate.country_code = region.country_code and candidate.slug = region.slug) = 1
                ))
        )
    order by badge.slug$$,
    'every published geography has an unambiguous path from a confirmed catalog wine'
);
\else
select is_empty(
    $$select slug from public.badge_definitions
      where slug in ('region-champagne', 'region-napa-valley', 'region-sonoma', 'region-willamette-valley') and display_order is not null$$,
    'regional achievements are withheld when their wines are not imported'
);
select skip('requires the expanded catalog import');
\endif

insert into auth.users (id)
values ('ac630000-0000-4000-8000-000000000001'), ('ac630000-0000-4000-8000-000000000002'),
    ('ac630000-0000-4000-8000-000000000003');
insert into public.countries (code, name, name_ja) values ('JP', 'Japan', '日本') on conflict do nothing;
insert into public.regions (country_code, slug, name, name_ja) values
    ('JP', 'yamanashi', 'Yamanashi', '山梨'),
    ('JP', 'japan', 'Japan', '日本'),
    ('JP', 'achievement-test-unrelated', 'Unrelated', '別産地')
on conflict (country_code, parent_region_id, slug) do nothing;

insert into public.regions (country_code, slug, name, name_ja, parent_region_id, depth)
select country_code, 'achievement-test-subregion', 'Test subregion', '検証用下位産地', id, depth + 1
from public.regions where country_code = 'JP' and slug = 'yamanashi';

insert into public.regions (country_code, slug, name, name_ja, parent_region_id, depth)
select country_code, 'achievement-test-appellation', 'Test appellation', '検証用呼称', id, depth + 1
from public.regions where country_code = 'JP' and slug = 'achievement-test-subregion';

insert into public.wine_cuvees (producer_id, slug, name, name_ja, region_id, profile_source_id, style)
select producer.id, 'geo-test-' || region.slug, 'Test wine', '検証ワイン', region.id,
    (select id from public.sources order by id limit 1), 'white'
from public.regions as region cross join public.producers as producer
where producer.slug = 'louis-jadot' and region.country_code = 'JP'
    and region.slug in ('achievement-test-appellation', 'japan');

insert into public.grape_varieties (slug, name, name_ja)
values ('achievement-only-fixture', 'Other grape', '検証用の品種');
insert into public.wine_cuvee_grapes (cuvee_id, grape_id)
select cuvee.id, grape.id
from public.wine_cuvees as cuvee cross join public.grape_varieties as grape
where cuvee.slug = 'geo-test-achievement-test-appellation' and grape.slug = 'achievement-only-fixture';

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"ac630000-0000-4000-8000-000000000001","role":"authenticated"}';
select is_empty(
    $$select slug from public.badge_definitions where display_order is null$$,
    'signed-in clients can also read only published definitions'
);

select is(
    (select vintage_key from public.save_wine_record(jsonb_build_object(
        'id', 'ac630000-0000-4000-8000-000000000010', 'user_id', auth.uid(),
        'cuvee_id', (select id from public.wine_cuvees where slug = 'geo-test-achievement-test-appellation'),
        'photo_path', auth.uid() || '/ac630000-0000-4000-8000-000000000010.jpg',
        'stars', 4, 'tasted_on', current_date), 1)),
    -1::smallint, 'a confirmed cuvée can be recorded with an unknown vintage'
);

select results_eq(
    $$select badge.slug from public.user_badges as award
        join public.badge_definitions as badge on badge.id = award.badge_id
        where badge.geography_country_code is not null order by badge.slug$$,
    $$values ('country-jp'::text), ('region-yamanashi')$$,
    'an unknown vintage at a child appellation unlocks the country and named ancestor region'
);
select is(
    (select count(*) from public.user_badges as award
        join public.badge_definitions as badge on badge.id = award.badge_id
        where badge.geography_country_code is not null
            and award.earned_record_id = 'ac630000-0000-4000-8000-000000000010'
            and award.earned_at is not null),
    2::bigint, 'both awards are attributed to the same saved record and have an earned date'
);

select is(
    (select stars from public.save_wine_record(jsonb_build_object(
        'id', 'ac630000-0000-4000-8000-000000000010', 'user_id', auth.uid(),
        'cuvee_id', (select id from public.wine_cuvees where slug = 'geo-test-achievement-test-appellation'),
        'photo_path', auth.uid() || '/ac630000-0000-4000-8000-000000000010.jpg',
        'stars', 5, 'tasted_on', current_date), 2)),
    5::smallint, 'a save retry updates the original record'
);
select is(
    (select count(*) from public.user_badges as award
        join public.badge_definitions as badge on badge.id = award.badge_id
        where badge.geography_country_code is not null
            and award.earned_record_id = 'ac630000-0000-4000-8000-000000000010'),
    2::bigint, 'a save retry attributes each geographic award to the original record exactly once'
);

insert into public.wine_records (user_id, cuvee_id, photo_path, stars, tasted_on)
select auth.uid(), id, auth.uid() || '/second.jpg', 4, current_date
from public.wine_cuvees where slug = 'geo-test-achievement-test-appellation';

select is(
    (select count(*) from public.user_badges as award
        join public.badge_definitions as badge on badge.id = award.badge_id
        where badge.geography_country_code is not null),
    2::bigint, 'another record does not duplicate the two geographic awards'
);
select is(
    (select count(*) from public.user_badges as award
        join public.badge_definitions as badge on badge.id = award.badge_id
        where badge.geography_country_code is not null
            and award.earned_record_id = 'ac630000-0000-4000-8000-000000000010'),
    2::bigint, 'the repeat recording does not replace the original award record'
);

select is_empty($$select * from public.user_grape_discoveries$$,
    'a variety absent from the encyclopedia does not count toward a grape achievement');

set local "request.jwt.claims" = '{"sub":"ac630000-0000-4000-8000-000000000002","role":"authenticated"}';
select is_empty($$select * from public.user_badges$$, 'another account does not see the first account awards');

insert into public.wine_records (user_id, cuvee_id, photo_path, stars, tasted_on)
select auth.uid(), id, auth.uid() || '/country.jpg', 3, current_date
from public.wine_cuvees where slug = 'geo-test-japan';
select results_eq(
    $$select badge.slug from public.user_badges as award
        join public.badge_definitions as badge on badge.id = award.badge_id
        where badge.geography_country_code is not null$$,
    $$values ('country-jp'::text)$$,
    'a catalog match with only a country-level placeholder does not unlock a regional badge'
);

reset role;
insert into public.regions (country_code, slug, name, name_ja, parent_region_id, depth)
select country_code, 'yamanashi', 'Ambiguous Yamanashi', '同名の産地', id, depth + 1
from public.regions where country_code = 'JP' and slug = 'achievement-test-unrelated';
set local role authenticated;
set local "request.jwt.claims" = '{"sub":"ac630000-0000-4000-8000-000000000003","role":"authenticated"}';

insert into public.wine_records (user_id, manual_wine_name, manual_producer_name, harvest_year, photo_path, stars, tasted_on)
values (auth.uid(), '検証ワイン', 'ルイ・ジャド', 2022, auth.uid() || '/manual.jpg', 3, current_date);
select is_empty(
    $$select badge.slug from public.user_badges as award
        join public.badge_definitions as badge on badge.id = award.badge_id
        where badge.geography_country_code is not null$$,
    'a matching manual name does not award geography without a confirmed cuvée'
);

insert into public.wine_records (user_id, cuvee_id, photo_path, stars, tasted_on)
select auth.uid(), id, auth.uid() || '/ambiguous.jpg', 4, current_date
from public.wine_cuvees where slug = 'geo-test-achievement-test-appellation';
select results_eq(
    $$select badge.slug from public.user_badges as award
        join public.badge_definitions as badge on badge.id = award.badge_id
        where badge.geography_country_code is not null$$,
    $$values ('country-jp'::text)$$,
    'duplicate slugs under different parents in the same country cannot award an ambiguous region'
);

select * from finish();
rollback;
