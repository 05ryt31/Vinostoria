begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;

select plan(15);

insert into auth.users (id, email)
values
    ('de090000-0000-4000-8000-000000000001', 'discovery-owner@example.invalid'),
    ('de090000-0000-4000-8000-000000000002', 'discovery-other@example.invalid');

insert into public.countries (code, name, name_ja)
values ('XA', 'Country A', '国A'), ('XB', 'Country B', '国B');

insert into public.regions (country_code, slug, name, name_ja)
values
    ('XA', 'discovery-north', 'North', '北部'),
    ('XA', 'discovery-south', 'South', '南部'),
    ('XB', 'discovery-island', 'Island', '島部');

insert into public.regions (country_code, parent_region_id, depth, slug, name, name_ja)
select country_code, id, 2, district.slug, district.name, district.name_ja
from public.regions
cross join (values ('discovery-east', 'East', '東地区'), ('discovery-west', 'West', '西地区'))
    as district(slug, name, name_ja)
where public.regions.slug = 'discovery-north';

insert into public.producers (slug, name, name_ja)
values ('discovery-producer', 'Discovery Producer', '発見の造り手');

insert into public.wine_cuvees (producer_id, slug, name, name_ja)
select producer.id, candidate.slug, candidate.name, candidate.name_ja
from public.producers as producer
cross join (values
    ('discovery-east-red', 'East Red', '東の赤'),
    ('discovery-west-white', 'West White', '西の白'),
    ('discovery-south-red', 'South Red', '南の赤'),
    ('discovery-island-white', 'Island White', '島の白'),
    ('discovery-island-red', 'Island Red', '島の赤')
) as candidate(slug, name, name_ja)
where producer.slug = 'discovery-producer';

insert into public.wines (cuvee_id, producer_id, region_id, slug, name, name_ja, vintage)
select cuvee.id, cuvee.producer_id, region.id, cuvee.slug, cuvee.name, cuvee.name_ja, editions.vintage
from (values
    ('discovery-east-red', 'discovery-east', 2020),
    ('discovery-west-white', 'discovery-west', 2019),
    ('discovery-south-red', 'discovery-south', 2022),
    ('discovery-island-white', 'discovery-island', 2021),
    ('discovery-island-red', 'discovery-island', 2024)
) as editions(cuvee_slug, region_slug, vintage)
join public.wine_cuvees as cuvee on cuvee.slug = editions.cuvee_slug
join public.regions as region on region.slug = editions.region_slug;

insert into public.grape_varieties (slug, name, name_ja)
values ('discovery-grape-r', 'Grape R', '赤ぶどうR'), ('discovery-grape-w', 'Grape W', '白ぶどうW');

insert into public.wine_grapes (wine_id, grape_id)
select wine.id, grape.id
from (values
    ('discovery-east-red', 'discovery-grape-r'),
    ('discovery-south-red', 'discovery-grape-r'),
    ('discovery-west-white', 'discovery-grape-w'),
    ('discovery-island-red', 'discovery-grape-r')
) as varieties(wine_slug, grape_slug)
join public.wines as wine on wine.slug = varieties.wine_slug
join public.grape_varieties as grape on grape.slug = varieties.grape_slug;

insert into public.wine_records (
    id, user_id, cuvee_id, wine_id, harvest_year, manual_wine_name, manual_producer_name, photo_path,
    stars, tasted_on, created_at
)
select
    ('dd090000-0000-4000-8000-0000000000' || lpad(saved.number::text, 2, '0'))::uuid,
    owner.id, cuvee.id, wine.id, saved.vintage,
    case when cuvee.id is null then '手入力のワイン' end,
    case when cuvee.id is null then '手入力の造り手' end,
    owner.id::text || '/bottle-' || saved.number || '.jpg', 4, saved.tasted_on, saved.created_at
from (values
    (1, 1, null, null, date '2026-01-02', timestamptz '2026-01-02T00:00:00Z'),
    (2, 1, 'discovery-east-red', 2020, '2026-01-03', '2026-01-03T00:00:00Z'),
    (3, 1, 'discovery-east-red', 2021, '2026-01-04', '2026-01-04T00:00:00Z'),
    (4, 1, 'discovery-south-red', 2022, '2026-01-05', '2026-01-05T00:00:00Z'),
    (5, 1, 'discovery-island-white', 2021, '2026-01-06', '2026-01-06T00:00:00Z'),
    (6, 1, 'discovery-west-white', 2019, '2026-01-07', '2026-01-07T00:00:00Z'),
    (7, 1, 'discovery-south-red', 2022, '2026-01-04', '2026-01-07T00:00:00Z'),
    (8, 1, 'discovery-island-red', 2024, '2026-01-08', '2026-01-07T00:00:00Z'),
    (9, 2, 'discovery-east-red', 2020, '2026-01-01', '2026-01-01T00:00:00Z')
) as saved(number, owner_suffix, slug, vintage, tasted_on, created_at)
join auth.users as owner on owner.id = ('de090000-0000-4000-8000-00000000000' || saved.owner_suffix)::uuid
left join public.wine_cuvees as cuvee on cuvee.slug = saved.slug
left join public.wines as wine on wine.cuvee_id = cuvee.id and wine.vintage = saved.vintage;

select ok(
    not (select prosecdef from pg_proc where oid = 'public.wine_record_discovery(uuid)'::regprocedure),
    'discovery executes with the caller permissions'
);

set local role anon;
select throws_ok(
    $$select public.wine_record_discovery('dd090000-0000-4000-8000-000000000001')$$,
    '42501', null, 'anonymous role cannot read record discovery'
);

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"de090000-0000-4000-8000-000000000001","role":"authenticated"}';

select is(public.wine_record_discovery('dd090000-0000-4000-8000-000000000009'), null::jsonb,
    'another account record looks like a missing record');
select is(public.wine_record_discovery('dd090000-0000-4000-8000-000000000099'), null::jsonb,
    'a missing record does not get a discovery result');

select ok(public.wine_record_discovery('dd090000-0000-4000-8000-000000000001') @>
    '{"is_first_record":true,"connection":null,"new_country":null,"new_region":null}',
    'first manual save is first without inventing any geographic facts');

select ok(public.wine_record_discovery('dd090000-0000-4000-8000-000000000002') @>
    '{"is_first_record":false,"connection":null,
      "new_country":{"code":"XA","name":"国A"},"new_region":{"name":"北部","country_code":"XA"}}',
    'a prior manual record counts, but a second account and future records do not suppress first place colors');

select is(
    public.wine_record_discovery('dd090000-0000-4000-8000-000000000002') #>> '{new_region,id}',
    (select id::text from public.regions where slug = 'discovery-north'),
    'a wine in a district colors its principal region');

select ok(public.wine_record_discovery('dd090000-0000-4000-8000-000000000003') @>
    '{
        "is_first_record":false,"new_country":null,"new_region":null,
        "connection":{
            "record_id":"dd090000-0000-4000-8000-000000000002",
            "photo_path":"de090000-0000-4000-8000-000000000001/bottle-2.jpg",
            "tasted_on":"2026-01-03","producer":"発見の造り手","wine_name":"東の赤","harvest_year":2020,
            "kind":"sameCuvee","common_name":null,
            "difference":{"kind":"vintage","previous":"2020","current":"2021"}
        }
    }',
    'a cuvee without exact vintage metadata can show its known identity and different label year');

select ok(public.wine_record_discovery('dd090000-0000-4000-8000-000000000004') @>
    '{
        "new_country":null,"new_region":{"name":"南部","country_code":"XA"},
        "connection":{
            "record_id":"dd090000-0000-4000-8000-000000000002","kind":"sameGrape","common_name":"赤ぶどうR",
            "difference":{"kind":"region","previous":"北部","current":"南部"}
        }
    }',
    'a second region in a known country colors only the region and connects verified shared grapes');

select is(
    public.wine_record_discovery('dd090000-0000-4000-8000-000000000004') #>> '{connection,cuvee_id}',
    (select id::text from public.wine_cuvees where slug = 'discovery-east-red'),
    'connection carries the previous cuvee ID when the current cuvee differs'
);

select ok(public.wine_record_discovery('dd090000-0000-4000-8000-000000000005') @>
    '{"is_first_record":false,"connection":null,
      "new_country":{"code":"XB","name":"国B"},"new_region":{"name":"島部","country_code":"XB"}}',
    'no genuine connection is distinct from a first save and does not prevent a newly colored place');

select ok(public.wine_record_discovery('dd090000-0000-4000-8000-000000000006') @>
    '{"new_country":null,"new_region":null,
      "connection":{"record_id":"dd090000-0000-4000-8000-000000000002","kind":"sameRegion","common_name":"北部"}}',
    'two districts under the same principal region connect without coloring that principal region twice');

select ok(public.wine_record_discovery('dd090000-0000-4000-8000-000000000008') @>
    '{"new_country":null,"new_region":null,
      "connection":{"record_id":"dd090000-0000-4000-8000-000000000007","kind":"sameGrape","common_name":"赤ぶどうR"}}',
    'the most recent saved match wins even on tied timestamps or an earlier tasting date');

select ok(public.wine_record_discovery('dd090000-0000-4000-8000-000000000007') @>
    '{"new_country":null,"new_region":null,
      "connection":{"record_id":"dd090000-0000-4000-8000-000000000004","kind":"sameCuvee","difference":null}}',
    'same wine and vintage is a valid connection with no inferred difference');

set local "request.jwt.claims" = '{"sub":"de090000-0000-4000-8000-000000000002","role":"authenticated"}';
select ok(public.wine_record_discovery('dd090000-0000-4000-8000-000000000009') @>
    '{"is_first_record":true,"connection":null,"new_country":{"code":"XA"},"new_region":{"name":"北部"}}',
    'first save and map colors are computed independently per account');

select * from finish();
rollback;
