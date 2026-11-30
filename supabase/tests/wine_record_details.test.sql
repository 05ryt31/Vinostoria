begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;

select plan(10);

insert into auth.users (id, email)
values
    ('de100000-0000-4000-8000-000000000001', 'record-detail-owner@example.invalid'),
    ('de100000-0000-4000-8000-000000000002', 'record-detail-other@example.invalid');

insert into public.countries (code, name, name_ja)
values ('XC', 'Country C', '国C');

insert into public.regions (id, country_code, parent_region_id, depth, slug, name, name_ja)
values
    ('de100000-0000-4000-8000-000000000011', 'XC', null, 1, 'detail-region', 'Principal', '主要産地'),
    ('de100000-0000-4000-8000-000000000012', 'XC', 'de100000-0000-4000-8000-000000000011',
        2, 'detail-subregion', 'Subregion', '地区'),
    ('de100000-0000-4000-8000-000000000013', 'XC', 'de100000-0000-4000-8000-000000000012',
        3, 'detail-village', 'Village', '村');

insert into public.producers (id, slug, name, name_ja)
values ('de100000-0000-4000-8000-000000000021', 'detail-producer', 'Detail Producer', '造り手');

insert into public.wine_cuvees (id, producer_id, slug, name, name_ja)
values ('de100000-0000-4000-8000-000000000031', 'de100000-0000-4000-8000-000000000021', 'detail-cuvee',
    'Detail Cuvee', '銘柄');

insert into public.wines (id, cuvee_id, producer_id, region_id, slug, name, name_ja, vintage)
values ('de100000-0000-4000-8000-000000000041', 'de100000-0000-4000-8000-000000000031',
    'de100000-0000-4000-8000-000000000021', 'de100000-0000-4000-8000-000000000013',
    'detail-cuvee', 'Detail Cuvee', '銘柄', 2021);

insert into public.grape_varieties (id, slug, name, name_ja)
values
    ('de100000-0000-4000-8000-000000000051', 'detail-grape-a', 'Grape A', 'ぶどうA'),
    ('de100000-0000-4000-8000-000000000052', 'detail-grape-b', 'Grape B', 'ぶどうB');
insert into public.wine_grapes (wine_id, grape_id)
values
    ('de100000-0000-4000-8000-000000000041', 'de100000-0000-4000-8000-000000000052'),
    ('de100000-0000-4000-8000-000000000041', 'de100000-0000-4000-8000-000000000051');

insert into public.wine_records (
    id, user_id, cuvee_id, wine_id, harvest_year, manual_wine_name, manual_producer_name,
    photo_path, stars, body_weight, mouthfeel, acidity, note, tasted_on
)
values
    ('de100000-0000-4000-8000-000000000061', 'de100000-0000-4000-8000-000000000001',
        'de100000-0000-4000-8000-000000000031', 'de100000-0000-4000-8000-000000000041',
        2021, null, null, 'de100000-0000-4000-8000-000000000001/exact.jpg',
        5, 0.3, null, 0.7, '軽やかだった', '2026-05-01'),
    ('de100000-0000-4000-8000-000000000062', 'de100000-0000-4000-8000-000000000001',
        'de100000-0000-4000-8000-000000000031', null,
        null, null, null, 'de100000-0000-4000-8000-000000000001/unknown.jpg',
        4, null, null, null, null, '2026-05-02'),
    ('de100000-0000-4000-8000-000000000063', 'de100000-0000-4000-8000-000000000001',
        null, null, 2023, '自分の銘柄', '自分の造り手', 'de100000-0000-4000-8000-000000000001/manual.jpg',
        3, null, null, null, null, '2026-05-03'),
    ('de100000-0000-4000-8000-000000000064', 'de100000-0000-4000-8000-000000000002',
        'de100000-0000-4000-8000-000000000031', 'de100000-0000-4000-8000-000000000041',
        2021, null, null, 'de100000-0000-4000-8000-000000000002/other.jpg',
        5, null, null, null, null, '2026-05-04');

select ok(
    (select 'security_invoker=true' = any(reloptions)
        from pg_class where oid = 'public.wine_record_details'::regclass),
    'the detail view evaluates the underlying record RLS for the caller'
);

set local role anon;
select throws_ok(
    $$select id from public.wine_record_details$$,
    '42501', null, 'unauthenticated roles cannot access the detail view'
);

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"de100000-0000-4000-8000-000000000001","role":"authenticated"}';

select ok(
    not has_table_privilege('public.wine_record_details', 'INSERT,UPDATE,DELETE'),
    'authenticated sessions have read-only access through the view'
);
select is((select count(*) from public.wine_record_details), 3::bigint,
    'the detail view includes only the caller records');
select is((select count(*) from public.wine_record_details where id = 'de100000-0000-4000-8000-000000000064'),
    0::bigint, 'an exact foreign record ID stays invisible');

select ok(
    (select to_jsonb(detail) @> '{
        "wine_name":"銘柄", "producer":"造り手", "harvest_year":2021, "stars":5,
        "body_weight":0.3, "mouthfeel":null, "acidity":0.7, "note":"軽やかだった",
        "tasted_on":"2026-05-01", "photo_path":"de100000-0000-4000-8000-000000000001/exact.jpg",
        "region_id":"de100000-0000-4000-8000-000000000013", "region_name":"村",
        "principal_region_id":"de100000-0000-4000-8000-000000000011", "principal_region_name":"主要産地",
        "country_code":"XC", "country_name":"国C", "grapes":["ぶどうA","ぶどうB"]
    }' from public.wine_record_details as detail where id = 'de100000-0000-4000-8000-000000000061'),
    'a linked record includes the saved tasting and the exact vintage and principal region metadata'
);
select results_eq(
    $$select id from public.wine_record_details
        where principal_region_id = 'de100000-0000-4000-8000-000000000011' and country_code = 'XC'$$,
    $$values ('de100000-0000-4000-8000-000000000061'::uuid)$$,
    'principal-region and country filters select only the owner linked record'
);
select ok(
    (select to_jsonb(detail) @> '{
        "wine_name":"銘柄", "producer":"造り手", "harvest_year":null,
        "region_id":null, "region_name":null, "principal_region_id":null, "principal_region_name":null,
        "country_code":null, "country_name":null, "grapes":[]
    }' from public.wine_record_details as detail where id = 'de100000-0000-4000-8000-000000000062'),
    'a known cuvee with an unknown year does not borrow a different vintage metadata'
);
select ok(
    (select to_jsonb(detail) @> '{
        "wine_name":"自分の銘柄", "producer":"自分の造り手", "harvest_year":2023,
        "region_id":null, "region_name":null, "country_code":null, "grapes":[]
    }' from public.wine_record_details as detail where id = 'de100000-0000-4000-8000-000000000063'),
    'a manual record keeps the entered names and harvest year without claiming unverified facts'
);

set local "request.jwt.claims" = '{"sub":"de100000-0000-4000-8000-000000000002","role":"authenticated"}';
select results_eq(
    $$select id from public.wine_record_details$$,
    $$values ('de100000-0000-4000-8000-000000000064'::uuid)$$,
    'the second authenticated owner sees only their own record'
);

select * from finish();
rollback;
