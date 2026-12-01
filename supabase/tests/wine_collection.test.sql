begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;
select plan(15);

insert into auth.users (id, email)
values
    ('de120000-0000-4000-8000-000000000001', 'collection-owner@example.invalid'),
    ('de120000-0000-4000-8000-000000000002', 'collection-other@example.invalid'),
    ('de120000-0000-4000-8000-000000000003', 'collection-empty@example.invalid');

insert into public.wine_records (
    id, user_id, cuvee_id, wine_id, harvest_year, manual_wine_name, manual_producer_name,
    photo_path, stars, tasted_on, created_at
)
select fixture.id::uuid, fixture.owner_id::uuid, cuvee.id,
    case when fixture.harvest_year = wine.vintage then wine.id end,
    fixture.harvest_year, fixture.wine_name, fixture.producer,
    fixture.owner_id || '/' || fixture.id || '.jpg', 4, fixture.tasted_on, fixture.created_at
from (values
    ('de120000-0000-4000-8000-000000000061', 'de120000-0000-4000-8000-000000000001',
        'bourgogne-couvent-des-jacobins-rouge', date '2026-06-05', timestamptz '2026-07-03 12:34:56.123456+00',
        2021, null, null),
    ('de120000-0000-4000-8000-000000000062', 'de120000-0000-4000-8000-000000000001',
        null, date '2026-06-03', timestamptz '2026-07-03 12:34:56.123456+00', 2023, '記念のワイン%_', '手入力の造り手'),
    ('de120000-0000-4000-8000-000000000063', 'de120000-0000-4000-8000-000000000001',
        'bourgogne-couvent-des-jacobins-rouge', date '2026-06-06', timestamptz '2026-07-03 11:00:00+00',
        null, null, null),
    ('de120000-0000-4000-8000-000000000064', 'de120000-0000-4000-8000-000000000002',
        'santa-barbara-county-pinot-noir', date '2026-06-07', timestamptz '2026-07-03 13:00:00+00',
        2022, null, null)
) as fixture(id, owner_id, slug, tasted_on, created_at, harvest_year, wine_name, producer)
left join public.wine_cuvees as cuvee on cuvee.slug = fixture.slug
left join public.wines as wine on wine.cuvee_id = cuvee.id
    and wine.vintage = coalesce(fixture.harvest_year, 2021);

set local role anon;
select throws_ok($$select * from public.wine_collection_records()$$, '42501', null,
    'unauthenticated callers cannot read the collection');
select throws_ok($$select public.wine_collection_filters()$$, '42501', null,
    'unauthenticated callers cannot read collection filters');

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"de120000-0000-4000-8000-000000000001","role":"authenticated"}';
select results_eq(
    $$select id from public.wine_collection_records()$$,
    $$values
        ('de120000-0000-4000-8000-000000000062'::uuid),
        ('de120000-0000-4000-8000-000000000061'::uuid),
        ('de120000-0000-4000-8000-000000000063'::uuid)$$,
    'no query returns only the owner records in saved order, even if tasted dates differ'
);

select results_eq(
    $$select id from public.wine_collection_records(search_text => '　ﾙｲ･ｼﾞｬﾄﾞ　')$$,
    $$values ('de120000-0000-4000-8000-000000000061'::uuid), ('de120000-0000-4000-8000-000000000063'::uuid)$$,
    'Japanese text matches across width and surrounding spaces'
);

select results_eq(
    $$select id from public.wine_collection_records(search_text => 'lOuIs JaDoT')$$,
    $$values ('de120000-0000-4000-8000-000000000061'::uuid), ('de120000-0000-4000-8000-000000000063'::uuid)$$,
    'the verified Latin producer name matches case-insensitively'
);

select results_eq(
    $$select id from public.wine_collection_records(search_text => '％＿')$$,
    $$values ('de120000-0000-4000-8000-000000000062'::uuid)$$,
    'wildcard characters are treated as literal label text'
);

select results_eq(
    $$select id from public.wine_collection_records(search_text => '２０２３')$$,
    $$values ('de120000-0000-4000-8000-000000000062'::uuid)$$,
    'a saved manual vintage is searchable'
);

select results_eq(
    $$select id from public.wine_collection_records(search_text => 'pinot noir')$$,
    $$values ('de120000-0000-4000-8000-000000000061'::uuid)$$,
    'a grape search uses the verified vintage without importing varieties into an unknown-year record'
);

select results_eq(
    $$select id from public.wine_collection_records(
        region_id => (select id from public.regions where slug = 'bourgogne'),
        grape_name => 'ピノ・ノワール'
    )$$,
    $$values ('de120000-0000-4000-8000-000000000061'::uuid)$$,
    'region and exact grape filters combine within the owner records'
);

select is((select count(*) from public.wine_collection_records(grape_name => 'ピノ')), 0::bigint,
    'a partial grape name is not an exact filter');

select is((select count(*) from public.wine_collection_records(search_text => 'Santa Barbara')), 0::bigint,
    'master data and other owners never show as independent search results');

select is(public.wine_collection_filters(), jsonb_build_object(
    'regions', jsonb_build_array(jsonb_build_object(
        'id', (select id from public.regions where slug = 'bourgogne'), 'name', 'ブルゴーニュ'
    )),
    'grapes', jsonb_build_array('ピノ・ノワール')
), 'available filters come only from the owner saved records');

select results_eq(
    $$select id from public.wine_collection_records(
        cursor_created_at => '2026-07-03 12:34:56.123456+00',
        cursor_record_id => 'de120000-0000-4000-8000-000000000062',
        page_size => 1
    )$$,
    $$values ('de120000-0000-4000-8000-000000000061'::uuid)$$,
    'a cursor leaves no gap across saves sharing the same timestamp'
);

select is(
    (select count(*) from public.wine_collection_records(cursor_created_at => '2026-07-03 12:34:56.123456+00')),
    0::bigint, 'a cursor requires both the timestamp and record ID'
);

set local "request.jwt.claims" = '{"sub":"de120000-0000-4000-8000-000000000003","role":"authenticated"}';
select is(public.wine_collection_filters(), '{"regions":[],"grapes":[]}'::jsonb,
    'an empty collection returns empty filter choices');

select * from finish();
rollback;
