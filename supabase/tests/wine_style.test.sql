begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;

select plan(5);

insert into auth.users (id, email)
values ('fe270000-0000-4000-8000-000000000001', 'record-style-owner@example.invalid');

insert into public.countries (code, name, name_ja)
values ('XS', 'Style Country', '産地テスト');

insert into public.regions (id, country_code, slug, name, name_ja)
values ('fe270000-0000-4000-8000-000000000011', 'XS', 'style-region', 'Style Region', '主要産地');

insert into public.producers (id, slug, name, name_ja)
values ('fe270000-0000-4000-8000-000000000021', 'style-producer', 'Style Producer', '造り手');

insert into public.wine_cuvees (id, producer_id, slug, name, name_ja)
values ('fe270000-0000-4000-8000-000000000031', 'fe270000-0000-4000-8000-000000000021', 'style-cuvee',
    'Style Cuvee', '銘柄');

insert into public.wines (id, cuvee_id, producer_id, region_id, slug, name, name_ja, vintage, style)
values
    ('fe270000-0000-4000-8000-000000000041', 'fe270000-0000-4000-8000-000000000031',
        'fe270000-0000-4000-8000-000000000021', 'fe270000-0000-4000-8000-000000000011',
        'style-cuvee', 'Style Cuvee', '銘柄', 2021, 'rose'),
    ('fe270000-0000-4000-8000-000000000042', 'fe270000-0000-4000-8000-000000000031',
        'fe270000-0000-4000-8000-000000000021', 'fe270000-0000-4000-8000-000000000011',
        'style-cuvee', 'Style Cuvee', '銘柄', 2022, null);

select throws_ok($$update public.wines set style = 'unverified' where id = 'fe270000-0000-4000-8000-000000000041'$$,
    '23514', null, 'the catalog rejects unsupported style codes');

insert into public.wine_records (
    id, user_id, cuvee_id, wine_id, harvest_year, manual_wine_name, manual_producer_name,
    photo_path, stars, tasted_on
)
values
    ('fe270000-0000-4000-8000-000000000061', 'fe270000-0000-4000-8000-000000000001',
        'fe270000-0000-4000-8000-000000000031', 'fe270000-0000-4000-8000-000000000041',
        2021, null, null, 'fe270000-0000-4000-8000-000000000001/confirmed.jpg', 5, '2026-05-01'),
    ('fe270000-0000-4000-8000-000000000062', 'fe270000-0000-4000-8000-000000000001',
        'fe270000-0000-4000-8000-000000000031', 'fe270000-0000-4000-8000-000000000042',
        2022, null, null, 'fe270000-0000-4000-8000-000000000001/unconfirmed.jpg', 5, '2026-05-01'),
    ('fe270000-0000-4000-8000-000000000063', 'fe270000-0000-4000-8000-000000000001',
        'fe270000-0000-4000-8000-000000000031', null,
        2023, null, null, 'fe270000-0000-4000-8000-000000000001/unknown.jpg', 4, '2026-05-02'),
    ('fe270000-0000-4000-8000-000000000064', 'fe270000-0000-4000-8000-000000000001',
        null, null, 2023, '手入力の銘柄', '手入力の造り手',
        'fe270000-0000-4000-8000-000000000001/manual.jpg', 3, '2026-05-03');

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"fe270000-0000-4000-8000-000000000001","role":"authenticated"}';

select is((select style from public.wine_record_details where id = 'fe270000-0000-4000-8000-000000000061'),
    'rose', 'detail reads the exact vintage style');
select results_eq(
    $$select style, wine_name from public.wine_record_details where id = 'fe270000-0000-4000-8000-000000000062'$$,
    $$values (null::text, '銘柄'::text)$$, 'a catalog vintage without verified style remains readable');
select results_eq(
    $$select style, wine_name from public.wine_record_details where id = 'fe270000-0000-4000-8000-000000000063'$$,
    $$values (null::text, '銘柄'::text)$$, 'detail does not borrow style from another vintage');
select results_eq(
    $$select style, wine_name from public.wine_record_details where id = 'fe270000-0000-4000-8000-000000000064'$$,
    $$values (null::text, '手入力の銘柄'::text)$$, 'a manual record is readable without style');

select * from finish();
rollback;
