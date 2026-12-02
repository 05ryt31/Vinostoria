begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;
select plan(18);

insert into auth.users (id)
values ('ac280000-0000-4000-8000-000000000001'), ('ac280000-0000-4000-8000-000000000002');

insert into public.countries (code, name, name_ja)
values ('IT', 'Italy', 'イタリア'), ('ES', 'Spain', 'スペイン'), ('DE', 'Germany', 'ドイツ')
on conflict do nothing;

insert into public.regions (country_code, slug, name, name_ja)
select code, 'achievement-test', name, name_ja
from public.countries where code in ('IT', 'ES', 'DE', 'FR', 'US');

insert into public.wine_cuvees (producer_id, slug, name, name_ja, region_id, profile_source_id, style)
select producer.id, 'achievement-' || lower(region.country_code), 'Wine ' || region.country_code,
    'ワイン ' || region.country_code, region.id,
    (select id from public.sources order by id limit 1),
    case region.country_code when 'IT' then 'rose' when 'ES' then 'white' else 'red' end
from public.regions as region cross join public.producers as producer
where producer.slug = 'louis-jadot' and region.slug = 'achievement-test';

insert into public.wine_cuvee_grapes (cuvee_id, grape_id)
select cuvee.id, variety.id
from public.wine_cuvees as cuvee cross join public.grape_varieties as variety
where cuvee.slug = 'achievement-fr' and variety.slug = 'pinot-noir';

set local role anon;
select is((select count(*) from public.badge_definitions), 63::bigint, 'visitor can read all 63 published conditions');
select results_eq(
    $$select tier, count(*) from public.badge_definitions group by tier order by tier$$,
    $$values ('advanced'::text, 6::bigint), ('special', 2), ('standard', 55)$$,
    'the public catalog exposes the 63 badges with their expected difficulty counts'
);
select results_eq(
    $$select slug, tier from public.badge_definitions where tier <> 'standard' order by slug$$,
    $$values ('five-countries'::text, 'special'::text), ('five-grapes', 'advanced'),
        ('five-regions', 'advanced'), ('ten-stories', 'advanced'), ('ten-wines', 'advanced'),
        ('thirty-wines', 'special'), ('three-colors', 'advanced'), ('three-countries', 'advanced')$$,
    'each nonstandard tier belongs to its badge slug'
);

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"ac280000-0000-4000-8000-000000000001","role":"authenticated"}';

select lives_ok($query$
    select id from public.save_wine_record(jsonb_build_object(
        'id', 'ac280000-0000-4000-8000-000000000003',
        'photo_path', auth.uid() || '/first.jpg',
        'user_id', auth.uid(), 'stars', 4, 'tasted_on', current_date,
        'cuvee_id', (select id from public.wine_cuvees where slug = 'achievement-fr'),
        'harvest_year', 2023, 'note', U&'\3000'
    ), 1)
$query$, 'saving a recognized grape with a sourced common profile succeeds');

select is((select count(*) from public.user_grape_discoveries), 1::bigint, 'the save awards the sourced grape');
select results_eq(
    $$select badge.slug from public.user_badges as owned
        join public.badge_definitions as badge on badge.id = owned.badge_id
        where owned.earned_record_id = 'ac280000-0000-4000-8000-000000000003' order by slug$$,
    $$values ('country-fr'::text), ('first-bottle'), ('first-grape'), ('first-region')$$,
    'only satisfied rules are attached to the triggering bottle'
);

select lives_ok($query$
    select id from public.save_wine_record(jsonb_build_object(
        'id', 'ac280000-0000-4000-8000-000000000003',
        'photo_path', auth.uid() || '/first.jpg',
        'user_id', auth.uid(), 'stars', 4, 'tasted_on', current_date,
        'cuvee_id', (select id from public.wine_cuvees where slug = 'achievement-fr'),
        'harvest_year', 2023, 'note', '赤い果実'
    ), 2)
$query$, 'a retry may add a tasting note');
select is((select count(*) from public.user_badges), 5::bigint, 'retry adds only the newly qualifying note badge');
select is((select count(*) from public.user_grape_discoveries), 1::bigint, 'retry does not duplicate discovery');

insert into public.wine_records (user_id, cuvee_id, harvest_year, photo_path, stars, tasted_on)
select auth.uid(), cuvee.id, bottle.year, auth.uid() || '/' || bottle.photo, 4, current_date
from (values ('achievement-fr', 2023, 'second.jpg'), ('achievement-fr', 2022, 'third.jpg'),
    ('achievement-fr', null, 'unspecified.jpg')) as bottle(slug, year, photo)
join public.wine_cuvees as cuvee on cuvee.slug = bottle.slug;

select is_empty(
    $$select owned.badge_id from public.user_badges as owned join public.badge_definitions as badge
        on badge.id = owned.badge_id where badge.slug in ('three-wines', 'three-vintages')$$,
    'duplicate and unspecified vintages do not satisfy the known wine or harvest-year thresholds'
);

insert into public.wine_records (user_id, cuvee_id, harvest_year, photo_path, stars, tasted_on)
select auth.uid(), id, 2024, auth.uid() || '/' || slug || '.jpg', 4, current_date
from public.wine_cuvees where slug in ('achievement-it', 'achievement-us');

select results_eq(
    $$select badge.slug from public.user_badges as owned join public.badge_definitions as badge
        on badge.id = owned.badge_id where badge.slug in ('three-countries', 'three-regions', 'three-vintages', 'three-wines')
        order by slug$$,
    $$values ('three-countries'::text), ('three-regions'), ('three-vintages'), ('three-wines')$$,
    'distinct year and wine rules qualify and three-country rules both qualify'
);

select is(
    (select count(distinct owned.earned_record_id) from public.user_badges as owned
     join public.badge_definitions as badge on badge.id = owned.badge_id
     where badge.slug in ('three-countries', 'three-regions')),
    1::bigint, 'the three-country pair is attributed to the same record'
);

insert into public.wine_records (user_id, cuvee_id, harvest_year, photo_path, stars, tasted_on)
select auth.uid(), id, 2024, auth.uid() || '/' || slug || '.jpg', 4, current_date
from public.wine_cuvees where slug in ('achievement-es', 'achievement-de');

select results_eq(
    $$select badge.slug from public.user_badges as owned join public.badge_definitions as badge
        on badge.id = owned.badge_id where badge.slug in ('five-countries', 'five-regions', 'three-colors') order by slug$$,
    $$values ('five-countries'::text), ('five-regions'), ('three-colors')$$,
    'five-country rules both qualify and three documented colors qualify'
);

select throws_ok(
    $$insert into public.user_badges (user_id, badge_id)
        select auth.uid(), id from public.badge_definitions where slug = 'thirty-wines'$$,
    '42501', null, 'clients cannot grant themselves an award'
);
select ok(
    not has_function_privilege('authenticated', 'vinostoria_private.award_record_achievements(uuid, uuid)', 'execute'),
    'only the database runs the evaluation'
);

set local "request.jwt.claims" = '{"sub":"ac280000-0000-4000-8000-000000000002","role":"authenticated"}';
select is((select count(*) from public.user_badges), 0::bigint, 'awards stay private to the owner');

insert into public.wine_records (
    user_id, manual_producer_name, manual_wine_name, harvest_year, is_non_vintage, photo_path, stars, tasted_on
)
select auth.uid(), bottle.producer, bottle.name, bottle.year, bottle.is_nv, auth.uid() || '/' || bottle.photo, 4, current_date
from (values
    ('ルイ・ジャド', 'ワイン FR', 2023, false, 'manual-first.jpg'),
    (' Louis  Jadot ', ' wine fr ', 2023, false, 'manual-duplicate.jpg'),
    ('Maker', 'Another wine', 2022, false, 'manual-other.jpg'),
    ('Maker', 'Another wine', null, false, 'manual-unknown.jpg'),
    ('Maker', 'NV wine', null, true, 'manual-nv.jpg')
) as bottle(producer, name, year, is_nv, photo);

insert into public.wine_records (user_id, cuvee_id, harvest_year, photo_path, stars, tasted_on)
select auth.uid(), id, 2023, auth.uid() || '/catalog-same.jpg', 4, current_date
from public.wine_cuvees where slug = 'achievement-fr';

select is_empty(
    $$select owned.badge_id from public.user_badges as owned join public.badge_definitions as badge
        on badge.id = owned.badge_id where badge.slug = 'three-wines'$$,
    'manual duplicates and the same catalog vintage count once; manual unknown and NV do not count'
);

insert into public.wine_records (id, user_id, manual_producer_name, manual_wine_name, harvest_year, photo_path, stars, tasted_on)
values ('ac280000-0000-4000-8000-000000000004', auth.uid(), 'Maker', 'Another wine', 2024,
    auth.uid() || '/manual-new-vintage.jpg', 4, current_date);

select is(
    (select owned.earned_record_id from public.user_badges as owned join public.badge_definitions as badge
        on badge.id = owned.badge_id where badge.slug = 'three-wines'),
    'ac280000-0000-4000-8000-000000000004'::uuid,
    'a distinct manual vintage awards the three-wine badge'
);

select * from finish();
rollback;
