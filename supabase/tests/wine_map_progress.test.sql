begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;

select plan(13);

insert into auth.users (id, email)
values
    ('ab110000-0000-4000-8000-000000000001', 'map-owner@example.invalid'),
    ('ab110000-0000-4000-8000-000000000002', 'map-other@example.invalid'),
    ('ab110000-0000-4000-8000-000000000003', 'map-empty@example.invalid');

insert into public.countries (code, name, name_ja)
values ('QY', 'Test Country A', '試験国A'), ('QZ', 'Test Country B', '試験国B');

insert into public.regions (id, country_code, parent_region_id, depth, slug, name, name_ja)
values
    ('ab110000-0000-4000-8000-000000000011', 'QY', null, 1, 'map-root-a', 'Root A', '主要産地A'),
    ('ab110000-0000-4000-8000-000000000012', 'QY', 'ab110000-0000-4000-8000-000000000011', 2,
        'map-child-a', 'Child A', '細かい産地A'),
    ('ab110000-0000-4000-8000-000000000013', 'QY', null, 1, 'map-root-b', 'Root B', '主要産地B'),
    ('ab110000-0000-4000-8000-000000000014', 'QZ', null, 1, 'map-root-c', 'Root C', '主要産地C'),
    ('ab110000-0000-4000-8000-000000000015', 'QY', 'ab110000-0000-4000-8000-000000000012', 3,
        'map-child-a-village', 'Village A', '村A');

insert into public.sources (url, title, publisher)
values ('https://map.example.invalid', 'Test map', 'Test publisher');

update public.regions
set map_latitude = 34.1, map_longitude = 135.5,
    map_source_id = (select id from public.sources where url = 'https://map.example.invalid')
where slug = 'map-root-a';

select is(
    (select count(*) from public.regions
        where slug in ('bourgogne', 'california') and parent_region_id is null and map_source_id is not null),
    2::bigint, 'the initial world map representative points have source records'
);

insert into public.producers (id, slug, name, name_ja)
values ('ab110000-0000-4000-8000-000000000021', 'map-producer', 'Map Producer', '試験の造り手');

insert into public.wine_cuvees (id, producer_id, slug, name, name_ja)
values
    ('ab110000-0000-4000-8000-000000000031', 'ab110000-0000-4000-8000-000000000021',
        'map-cuvee-a', 'Map Wine A', '銘柄A'),
    ('ab110000-0000-4000-8000-000000000032', 'ab110000-0000-4000-8000-000000000021',
        'map-cuvee-b', 'Map Wine B', '銘柄B'),
    ('ab110000-0000-4000-8000-000000000033', 'ab110000-0000-4000-8000-000000000021',
        'map-cuvee-c', 'Map Wine C', '銘柄C');

insert into public.wines (id, cuvee_id, producer_id, region_id, slug, name, name_ja, vintage)
values
    ('ab110000-0000-4000-8000-000000000041', 'ab110000-0000-4000-8000-000000000031',
        'ab110000-0000-4000-8000-000000000021', 'ab110000-0000-4000-8000-000000000015',
        'map-cuvee-a', 'Map Wine A', '銘柄A', 2021),
    ('ab110000-0000-4000-8000-000000000042', 'ab110000-0000-4000-8000-000000000032',
        'ab110000-0000-4000-8000-000000000021', 'ab110000-0000-4000-8000-000000000013',
        'map-cuvee-b', 'Map Wine B', '銘柄B', 2021),
    ('ab110000-0000-4000-8000-000000000043', 'ab110000-0000-4000-8000-000000000033',
        'ab110000-0000-4000-8000-000000000021', 'ab110000-0000-4000-8000-000000000014',
        'map-cuvee-c', 'Map Wine C', '銘柄C', 2021),
    ('ab110000-0000-4000-8000-000000000044', 'ab110000-0000-4000-8000-000000000031',
        'ab110000-0000-4000-8000-000000000021', 'ab110000-0000-4000-8000-000000000011',
        'map-cuvee-a', 'Map Wine A', '銘柄A', 2020);

insert into public.wine_records (
    id, user_id, cuvee_id, wine_id, harvest_year, manual_wine_name, manual_producer_name, photo_path, stars, tasted_on
)
values
    ('ab110000-0000-4000-8000-000000000051', 'ab110000-0000-4000-8000-000000000001',
        'ab110000-0000-4000-8000-000000000031', 'ab110000-0000-4000-8000-000000000041',
        2021, null, null, 'ab110000-0000-4000-8000-000000000001/first.jpg', 4, '2026-05-01'),
    ('ab110000-0000-4000-8000-000000000052', 'ab110000-0000-4000-8000-000000000001',
        'ab110000-0000-4000-8000-000000000031', 'ab110000-0000-4000-8000-000000000041',
        2021, null, null, 'ab110000-0000-4000-8000-000000000001/second.jpg', 5, '2026-05-02'),
    ('ab110000-0000-4000-8000-000000000053', 'ab110000-0000-4000-8000-000000000001',
        'ab110000-0000-4000-8000-000000000032', 'ab110000-0000-4000-8000-000000000042',
        2021, null, null, 'ab110000-0000-4000-8000-000000000001/third.jpg', 4, '2026-05-03'),
    ('ab110000-0000-4000-8000-000000000054', 'ab110000-0000-4000-8000-000000000001',
        'ab110000-0000-4000-8000-000000000033', null,
        2022, null, null, 'ab110000-0000-4000-8000-000000000001/unverified.jpg', 3, '2026-05-04'),
    ('ab110000-0000-4000-8000-000000000055', 'ab110000-0000-4000-8000-000000000001',
        null, null, null, '手入力の銘柄', '手入力の造り手', 'ab110000-0000-4000-8000-000000000001/manual.jpg',
        4, '2026-05-05'),
    ('ab110000-0000-4000-8000-000000000056', 'ab110000-0000-4000-8000-000000000002',
        'ab110000-0000-4000-8000-000000000033', 'ab110000-0000-4000-8000-000000000043',
        2021, null, null, 'ab110000-0000-4000-8000-000000000002/other.jpg', 5, '2026-05-06'),
    ('ab110000-0000-4000-8000-000000000058', 'ab110000-0000-4000-8000-000000000001',
        'ab110000-0000-4000-8000-000000000031', 'ab110000-0000-4000-8000-000000000044',
        2020, null, null, 'ab110000-0000-4000-8000-000000000001/principal-only.jpg', 4, '2026-05-01');

select ok(
    not (select prosecdef from pg_proc where oid = 'public.wine_map_progress()'::regprocedure),
    'map progress evaluates record protections as the caller'
);

set local role anon;
select throws_ok($$select public.wine_map_progress()$$, '42501', null,
    'unauthenticated roles cannot get map progress');
select throws_ok(
    $$select * from public.wine_map_region_records('ab110000-0000-4000-8000-000000000012')$$,
    '42501', null, 'unauthenticated roles cannot read subregion records'
);

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"ab110000-0000-4000-8000-000000000001","role":"authenticated"}';

select is(
    public.wine_map_progress(),
    '[{"code":"QY","name":"試験国A","record_count":4,"regions":[
        {"id":"ab110000-0000-4000-8000-000000000011","slug":"map-root-a","name":"主要産地A","record_count":3,
            "map_location":{"latitude":34.1,"longitude":135.5,"source_url":"https://map.example.invalid"}},
        {"id":"ab110000-0000-4000-8000-000000000013","slug":"map-root-b","name":"主要産地B","record_count":1}
    ],"subregions":[
        {"id":"ab110000-0000-4000-8000-000000000015","slug":"map-child-a-village","parent_region_id":"ab110000-0000-4000-8000-000000000012","name":"村A","record_count":2},
        {"id":"ab110000-0000-4000-8000-000000000012","slug":"map-child-a","parent_region_id":"ab110000-0000-4000-8000-000000000011","name":"細かい産地A","record_count":2}
    ]}]'::jsonb,
    'only the owner verified records color the map, and descendants roll up to their principal region'
);

select results_eq(
    $$select id from public.wine_record_details
        where principal_region_id = 'ab110000-0000-4000-8000-000000000011'
        order by tasted_on desc, created_at desc, id desc$$,
    $$values ('ab110000-0000-4000-8000-000000000052'::uuid), ('ab110000-0000-4000-8000-000000000058'::uuid),
        ('ab110000-0000-4000-8000-000000000051'::uuid)$$,
    'the principal region includes bottles classified only at the root and deeper bottles'
);

select results_eq(
    $$select id from public.wine_map_region_records('ab110000-0000-4000-8000-000000000012')
        order by tasted_on desc, created_at desc, id desc$$,
    $$values ('ab110000-0000-4000-8000-000000000052'::uuid), ('ab110000-0000-4000-8000-000000000051'::uuid)$$,
    'a subregion only returns bottles in its own branch, including nested villages'
);

select results_eq(
    $$select id from public.wine_map_region_records('ab110000-0000-4000-8000-000000000015')
        order by tasted_on desc, created_at desc, id desc offset 1 limit 1$$,
    $$values ('ab110000-0000-4000-8000-000000000051'::uuid)$$,
    'a leaf returns its matching record page'
);

select is(
    (select count(*) from public.wine_map_region_records('ab110000-0000-4000-8000-000000000014')),
    0::bigint,
    'asking for another owner''s region reveals no records'
);

select is(
    (select count(*) from public.wine_record_details where principal_region_id = 'ab110000-0000-4000-8000-000000000013'),
    1::bigint,
    'a principal region with no subregions still opens the matching records'
);

set local "request.jwt.claims" = '{"sub":"ab110000-0000-4000-8000-000000000002","role":"authenticated"}';
select is(
    public.wine_map_progress(),
    '[{"code":"QZ","name":"試験国B","record_count":1,"regions":[
        {"id":"ab110000-0000-4000-8000-000000000014","slug":"map-root-c","name":"主要産地C","record_count":1}
    ],"subregions":[]}]'::jsonb,
    'the other owner only sees their own country and cannot inherit another visit'
);

set local "request.jwt.claims" = '{"sub":"ab110000-0000-4000-8000-000000000003","role":"authenticated"}';
select is(public.wine_map_progress(), '[]'::jsonb, 'an account without records has an empty map');

set local "request.jwt.claims" = '{"sub":"ab110000-0000-4000-8000-000000000001","role":"authenticated"}';
insert into public.wine_records (id, user_id, cuvee_id, wine_id, harvest_year, photo_path, stars, tasted_on)
values ('ab110000-0000-4000-8000-000000000057', 'ab110000-0000-4000-8000-000000000001',
    'ab110000-0000-4000-8000-000000000033', 'ab110000-0000-4000-8000-000000000043',
    2021, 'ab110000-0000-4000-8000-000000000001/new-country.jpg', 5, '2026-05-07');

select is(
    public.wine_map_progress() -> 1,
    '{"code":"QZ","name":"試験国B","record_count":1,"regions":[
        {"id":"ab110000-0000-4000-8000-000000000014","slug":"map-root-c","name":"主要産地C","record_count":1}
    ],"subregions":[]}'::jsonb,
    'saving a verified bottle adds its country and principal region on the next read'
);

select * from finish();
rollback;
