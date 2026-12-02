begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;
select plan(8);

set local role anon;
select results_eq(
    $$select count(*) filter (where geography_country_code is null),
        count(*) filter (where geography_country_code is not null and geography_region_slug is null),
        count(*) filter (where geography_region_slug is not null)
      from public.badge_definitions where display_order is not null$$,
    $$values (18::bigint, 25::bigint, 20::bigint)$$,
    'anonymous clients can browse all three groups of achievement definitions'
);
reset role;

insert into auth.users (id)
values ('ac630000-0000-4000-8000-000000000001'), ('ac630000-0000-4000-8000-000000000002');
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
insert into public.wine_records (id, user_id, cuvee_id, photo_path, stars, tasted_on)
select 'ac630000-0000-4000-8000-000000000010', auth.uid(), id, auth.uid() || '/first.jpg', 4, current_date
from public.wine_cuvees where slug = 'geo-test-achievement-test-appellation';

select results_eq(
    $$select badge.slug from public.user_badges as award
        join public.badge_definitions as badge on badge.id = award.badge_id
        where badge.geography_country_code is not null order by badge.slug$$,
    $$values ('country-jp'::text), ('region-yamanashi')$$,
    'a child appellation unlocks both its country and the named ancestor region'
);
select is(
    (select count(*) from public.user_badges as award
        join public.badge_definitions as badge on badge.id = award.badge_id
        where badge.geography_country_code is not null
            and award.earned_record_id = 'ac630000-0000-4000-8000-000000000010'
            and award.earned_at is not null),
    2::bigint, 'both awards are attributed to the same saved record and have an earned date'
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

select * from finish();
rollback;
