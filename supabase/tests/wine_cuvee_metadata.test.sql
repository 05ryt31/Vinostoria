begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;

select plan(16);

insert into auth.users (id, email)
values
    ('af310000-0000-4000-8000-000000000001', 'cuvee-owner@example.invalid'),
    ('af310000-0000-4000-8000-000000000002', 'cuvee-other@example.invalid');

insert into public.countries (code, name, name_ja)
values ('XY', 'Profile Country', '銘柄国'), ('XZ', 'Edition Country', '年別国');

insert into public.regions (id, country_code, slug, name, name_ja)
values
    ('af310000-0000-4000-8000-000000000011', 'XY', 'confirmed-region', 'Confirmed Region', '共通産地'),
    ('af310000-0000-4000-8000-000000000012', 'XZ', 'edition-region', 'Edition Region', '年別産地');

insert into public.sources (id, url, title, publisher)
values ('af310000-0000-4000-8000-000000000015', 'https://example.invalid/confirmed-profile',
    'Confirmed cuvée profile', 'Profile Producer');

insert into public.producers (id, slug, name, name_ja)
values ('af310000-0000-4000-8000-000000000021', 'profile-producer', 'Profile Producer', '造り手');

insert into public.grape_varieties (id, slug, name, name_ja)
values
    ('af310000-0000-4000-8000-000000000022', 'profile-grape', 'Profile Grape', '共通品種'),
    ('af310000-0000-4000-8000-000000000023', 'edition-grape', 'Edition Grape', '年別品種');

insert into public.wine_cuvees (id, producer_id, slug, name, name_ja, region_id, style, profile_source_id)
values
    ('af310000-0000-4000-8000-000000000031', 'af310000-0000-4000-8000-000000000021',
        'profile-cuvee', 'Profile Cuvée', '共通銘柄', 'af310000-0000-4000-8000-000000000011', 'white',
        'af310000-0000-4000-8000-000000000015'),
    ('af310000-0000-4000-8000-000000000032', 'af310000-0000-4000-8000-000000000021',
        'profile-previous', 'Previous Cuvée', '前の銘柄', null, null, null),
    ('af310000-0000-4000-8000-000000000033', 'af310000-0000-4000-8000-000000000021',
        'profile-missing', 'Unverified Cuvée', '共通情報のない銘柄', null, null, null);

insert into public.wine_cuvee_grapes (cuvee_id, grape_id)
values
    ('af310000-0000-4000-8000-000000000031', 'af310000-0000-4000-8000-000000000022'),
    ('af310000-0000-4000-8000-000000000033', 'af310000-0000-4000-8000-000000000023');

insert into public.wines (id, cuvee_id, producer_id, region_id, slug, name, vintage, is_non_vintage, style)
select
    edition.id::uuid, cuvee.id, cuvee.producer_id, 'af310000-0000-4000-8000-000000000012',
    cuvee.slug, cuvee.name, edition.vintage, edition.is_non_vintage, edition.style
from (values
    ('af310000-0000-4000-8000-000000000041', 'profile-cuvee', 2021, false, 'red'),
    ('af310000-0000-4000-8000-000000000042', 'profile-cuvee', null, true, 'rose'),
    ('af310000-0000-4000-8000-000000000043', 'profile-cuvee', null, false, 'red'),
    ('af310000-0000-4000-8000-000000000044', 'profile-previous', 2020, false, 'white'),
    ('af310000-0000-4000-8000-000000000045', 'profile-missing', 2021, false, 'red')
) as edition(id, slug, vintage, is_non_vintage, style)
join public.wine_cuvees as cuvee on cuvee.slug = edition.slug;

insert into public.wine_grapes (wine_id, grape_id)
values
    ('af310000-0000-4000-8000-000000000041', 'af310000-0000-4000-8000-000000000023'),
    ('af310000-0000-4000-8000-000000000042', 'af310000-0000-4000-8000-000000000023'),
    ('af310000-0000-4000-8000-000000000043', 'af310000-0000-4000-8000-000000000023'),
    ('af310000-0000-4000-8000-000000000044', 'af310000-0000-4000-8000-000000000022'),
    ('af310000-0000-4000-8000-000000000045', 'af310000-0000-4000-8000-000000000023');

insert into public.wine_records (
    id, user_id, cuvee_id, wine_id, harvest_year, is_non_vintage, manual_wine_name, manual_producer_name,
    photo_path, stars, tasted_on, created_at
)
select ('af310000-0000-4000-8000-00000000006' || saved.number)::uuid, owner.id, cuvee.id,
    ('af310000-0000-4000-8000-00000000004' || saved.edition)::uuid, saved.harvest_year, saved.is_non_vintage,
    case when cuvee.id is null then '共通銘柄' end,
    case when cuvee.id is null then '造り手' end,
    owner.id::text || '/bottle-' || saved.number || '.jpg',
    4, date '2026-05-01' + saved.number, timestamptz '2026-05-01' + saved.number * interval '1 day'
from (values
    (1, 1, 'profile-previous', 4, 2020, false),
    (2, 1, 'profile-cuvee', null, null, false),
    (3, 1, 'profile-cuvee', null, 2022, false),
    (4, 1, 'profile-cuvee', 2, null, true),
    (5, 1, 'profile-cuvee', 1, 2021, false),
    (6, 1, 'profile-cuvee', 3, null, false),
    (7, 1, 'profile-missing', null, null, false),
    (8, 1, null, null, null, false),
    (9, 2, 'profile-cuvee', null, null, false)
) as saved(number, owner_suffix, slug, edition, harvest_year, is_non_vintage)
join auth.users as owner on owner.id = ('af310000-0000-4000-8000-00000000000' || saved.owner_suffix)::uuid
left join public.wine_cuvees as cuvee on cuvee.slug = saved.slug;

set local role anon;
select throws_ok($$select * from public.wine_cuvee_grapes$$, '42501', null,
    'only authenticated users can read catalog grape associations');

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"af310000-0000-4000-8000-000000000001","role":"authenticated"}';

select ok(not has_table_privilege('public.wine_cuvee_grapes', 'INSERT,UPDATE,DELETE'),
    'clients cannot write verified catalog metadata');

select results_eq(
    $$select harvest_year, is_non_vintage, region_name, style, grapes
      from public.wine_record_details
      where id between 'af310000-0000-4000-8000-000000000062' and 'af310000-0000-4000-8000-000000000066'
      order by id$$,
    $$values
        (null::smallint, false, '共通産地'::text, 'white'::text, array['共通品種']),
        (2022::smallint, false, '共通産地'::text, 'white'::text, array['共通品種']),
        (null::smallint, true, '年別産地'::text, 'rose'::text, array['年別品種']),
        (2021::smallint, false, '年別産地'::text, 'red'::text, array['年別品種']),
        (null::smallint, false, '共通産地'::text, 'white'::text, array['共通品種'])$$,
    'details use sourced cuvée facts for unknown, unlisted and legacy unspecified years, plus exact facts for NV and a cataloged year');

select results_eq(
    $$select region_name, style, grapes from public.wine_record_details
      where id in ('af310000-0000-4000-8000-000000000067', 'af310000-0000-4000-8000-000000000068')
      order by id$$,
    $$values (null::text, null::text, '{}'::text[]), (null::text, null::text, '{}'::text[])$$,
    'details do not infer from a representative year, unverified grape or manually matched name');

select ok(public.wine_record_discovery('af310000-0000-4000-8000-000000000062') @>
    '{
        "connection":{"record_id":"af310000-0000-4000-8000-000000000061","kind":"sameGrape","common_name":"共通品種"},
        "new_country":{"code":"XY"},"new_region":{"name":"共通産地"}
    }',
    'discovery connects confirmed grapes across cuvées and colors the sourced country and region with unknown year');

select ok(public.wine_record_discovery('af310000-0000-4000-8000-000000000063') @>
    '{
        "connection":{"record_id":"af310000-0000-4000-8000-000000000062","kind":"sameCuvee","difference":null},
        "new_country":null,"new_region":null
    }',
    'an unlisted year retains its cuvée and does not infer a vintage difference from an earlier unknown year');

select ok(public.wine_record_discovery('af310000-0000-4000-8000-000000000065') @>
    '{
        "connection":{"record_id":"af310000-0000-4000-8000-000000000064","kind":"sameCuvee","difference":null}
    }',
    'explicit NV is not treated as a numeric harvest year in the discovery comparison');

select ok(public.wine_map_progress() @>
    '[{"code":"XY","record_count":3,"regions":[{"name":"共通産地","record_count":3}]},
      {"code":"XZ","record_count":3,"regions":[{"name":"年別産地","record_count":3}]}]',
    'the map includes only the owner’s sourced and exact-region records');

select results_eq(
    $$select id from public.wine_record_details
      where principal_region_id = 'af310000-0000-4000-8000-000000000011' order by id$$,
    $$values ('af310000-0000-4000-8000-000000000062'::uuid),
             ('af310000-0000-4000-8000-000000000063'::uuid),
             ('af310000-0000-4000-8000-000000000066'::uuid)$$,
    'the map’s region drill-down lists those same scoped records');

select ok(public.wine_collection_filters() @>
    '{"regions":[{"name":"共通産地"},{"name":"年別産地"}],"grapes":["共通品種","年別品種"]}',
    'collection filter options include sourced cuvée attributes');

select is((select count(*) from public.wine_collection_records(
    region_id => 'af310000-0000-4000-8000-000000000011', grape_name => '共通品種')),
    3::bigint, 'collection filters find records through sourced region and grape');

select is((select count(*) from public.wine_collection_records(search_text => 'Profile Grape')),
    4::bigint, 'search matches the original-language name of both exact and sourced grapes');

select is((select count(*) from public.wine_collection_records(search_text => 'Edition Grape')),
    2::bigint, 'search does not match a grape from an unverified or legacy unknown edition');

select is(public.wine_record_discovery('af310000-0000-4000-8000-000000000069'), null::jsonb,
    'discovery does not expose another owner’s record');
select is((select count(*) from vinostoria_private.wine_record_metadata), 8::bigint,
    'the private metadata view is also scoped to the caller');
select is((select count(*) from public.wine_record_details where id = 'af310000-0000-4000-8000-000000000069'),
    0::bigint, 'record details do not expose another owner’s record');

select * from finish();
rollback;
