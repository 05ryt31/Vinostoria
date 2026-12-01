begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;

select plan(19);

insert into auth.users (id, email)
values ('b1250000-0000-4000-8000-000000000001', 'cuvee-test@example.invalid');

insert into public.wines (cuvee_id, producer_id, region_id, slug, name, vintage, is_non_vintage)
select wine.cuvee_id, wine.producer_id, wine.region_id, wine.slug, wine.name,
    variants.vintage, variants.is_non_vintage
from public.wines as wine
cross join (values (2020::smallint, false), (2022, false), (2023, false), (null, false), (null, true))
    as variants(vintage, is_non_vintage)
where wine.slug = 'bourgogne-couvent-des-jacobins-rouge' and wine.vintage = 2021;

with alternatives as (
    insert into public.wine_cuvees (producer_id, slug, name)
    select producer.id, alternative.slug, alternative.name
    from public.producers as producer
    cross join (values
        ('cuvee-test-reserve', 'Réserve du Clos'),
        ('cuvee-test-terrasses', 'Les Terrasses'),
        ('cuvee-test-rives', 'Les Rives')
    ) as alternative(slug, name)
    where producer.slug = 'louis-jadot'
    returning id, producer_id, slug, name
)
insert into public.wines (cuvee_id, producer_id, region_id, slug, name, vintage)
select alternatives.id, alternatives.producer_id, region.id, alternatives.slug, alternatives.name,
    case alternatives.slug when 'cuvee-test-reserve' then 2022 when 'cuvee-test-terrasses' then 2021 else 2019 end
from alternatives
join public.regions as region on region.country_code = 'FR' and region.depth = 1 and region.slug = 'bourgogne';

select is(
    (select count(distinct cuvee_id) from public.wines where slug = 'bourgogne-couvent-des-jacobins-rouge'),
    1::bigint,
    'vintage rows of the same wine share one cuvee'
);

select results_eq(
    $$select is_non_vintage from public.wines
      where slug = 'bourgogne-couvent-des-jacobins-rouge' and vintage is null order by is_non_vintage$$,
    $$values (false), (true)$$,
    'explicit NV can coexist with a catalog variant whose year is unknown'
);

select throws_ok(
    $$insert into public.wines (cuvee_id, producer_id, region_id, slug, name, vintage)
      select cuvee_id, producer_id, region_id, 'wrong-wine', name, 2024
      from public.wines where slug = 'bourgogne-couvent-des-jacobins-rouge' and vintage = 2021$$,
    '23503', null,
    'a variant cannot refer to the parent of a different producer or slug'
);

set local role anon;
select throws_ok($$select * from public.wine_cuvees$$, '42501', null, 'cuvees require an authenticated session');
select throws_ok(
    $$select * from public.match_wine_label_v2(array['Louis Jadot'], 2021::smallint)$$,
    '42501', null,
    'v2 matching requires an authenticated session'
);

reset role;
set local role authenticated;
set local "request.jwt.claims" = '{"sub":"b1250000-0000-4000-8000-000000000001","role":"authenticated","is_anonymous":true}';

select results_eq(
    $$select id, producer, wine_name, vintage, region, is_exact
      from public.match_wine_label_v2(array['Louis Jadot', 'Bourgogne Couvent des Jacobins Rouge'], 2021::smallint)
      limit 1$$,
    $$select * from public.match_wine_label(array['Louis Jadot', 'Bourgogne Couvent des Jacobins Rouge'], 2021::smallint)
      limit 1$$,
    'v2 preserves the highest ranked exact vintage and legacy field values'
);

select results_eq(
    $$select m.cuvee_id, m.is_non_vintage
      from public.match_wine_label_v2(array['Louis Jadot', 'Bourgogne Couvent des Jacobins Rouge'], 2021::smallint) m
      where m.vintage = 2021 and m.is_exact$$,
    $$select cuvee_id, false from public.wines where slug = 'bourgogne-couvent-des-jacobins-rouge' and vintage = 2021$$,
    'v2 returns the parent cuvee of each identified vintage'
);

select results_eq(
    $$select cuvee.slug, m.vintage, m.is_exact
      from public.match_wine_label_v2(array['Louis Jadot', 'Bourgogne Couvent des Jacobins Rouge']) with ordinality m
      join public.wine_cuvees as cuvee on cuvee.id = m.cuvee_id
      order by m.ordinality$$,
    $$values ('bourgogne-couvent-des-jacobins-rouge', 2023::smallint, false),
        ('cuvee-test-reserve', 2022::smallint, false), ('cuvee-test-terrasses', 2021::smallint, false)$$,
    'without a year, v2 admits the next best distinct cuvees before filling all three slots'
);

select ok((
    select m.available_vintages @> jsonb_build_array(jsonb_build_object(
        'id', (select id from public.wines where cuvee_id = m.cuvee_id and vintage = 2020),
        'vintage', 2020, 'is_non_vintage', false, 'region', 'ブルゴーニュ'
    ), jsonb_build_object('vintage', null, 'is_non_vintage', true))
    from public.match_wine_label_v2(array['Bourgogne Couvent des Jacobins Rouge']) m
    where m.vintage = 2023
), 'the selected cuvee carries an older vintage and NV for confirmation');

reset role;
update public.wine_cuvees set name = 'Nouvelle Cuvée du Clos', name_ja = '新しいキュヴェ'
where slug = 'cuvee-test-reserve';

set local role authenticated;
select results_eq(
    $$select m.wine_name, m.vintage, m.is_exact
      from public.match_wine_label_v2(array['Louis Jadot', 'Nouvelle Cuvée du Clos'], 2022::smallint) m
      where m.is_exact$$,
    $$values ('新しいキュヴェ', 2022::smallint, true)$$,
    'v2 matches and displays the renamed canonical cuvee without rewriting legacy variant names'
);

select is_empty(
    $$select m.id from public.match_wine_label_v2(array['Réserve du Clos']) m$$,
    'an outdated compatibility wine name no longer independently matches a cuvee'
);

select is(
    (select count(*) from public.match_wine_label_v2(
        array['Louis Jadot', 'Bourgogne Couvent des Jacobins Rouge', 'Les Terrasses'], 2021::smallint
    ) where is_exact),
    0::bigint,
    'two cuvees with matching producer, name, and year suppress auto-selection'
);

select lives_ok(
    $$insert into public.wine_records (cuvee_id, harvest_year, photo_path, stars, tasted_on)
      select id, 2019, auth.uid()::text || '/unregistered-year.jpg', 4, date '2026-11-30'
      from public.wine_cuvees where slug = 'bourgogne-couvent-des-jacobins-rouge'$$,
    'a chosen cuvee accepts a real year without an exact catalog row'
);

select lives_ok(
    $$insert into public.wine_records (cuvee_id, is_non_vintage, photo_path, stars, tasted_on)
      select id, marked, auth.uid()::text || '/' || marked::text || '.jpg', 4, date '2026-11-30'
      from public.wine_cuvees cross join (values (true), (false)) as flag(marked)
      where slug = 'bourgogne-couvent-des-jacobins-rouge'$$,
    'records distinguish explicit NV from an unknown harvest year'
);

select throws_ok(
    $$insert into public.wine_records (cuvee_id, wine_id, harvest_year, photo_path, stars, tasted_on)
      select cuvee_id, id, 2020, auth.uid()::text || '/wrong-year.jpg', 4, date '2026-11-30'
      from public.wines where slug = 'bourgogne-couvent-des-jacobins-rouge' and vintage = 2021$$,
    '23503', null,
    'a record cannot attach the sources of another year'
);

select throws_ok(
    $$insert into public.wine_records (cuvee_id, wine_id, harvest_year, photo_path, stars, tasted_on)
      select cuvee.id, wine.id, wine.vintage, auth.uid()::text || '/wrong-wine.jpg', 4, date '2026-11-30'
      from public.wine_cuvees cuvee cross join public.wines wine
      where cuvee.slug = 'santa-barbara-county-pinot-noir'
        and wine.slug = 'bourgogne-couvent-des-jacobins-rouge' and wine.vintage = 2021$$,
    '23503', null,
    'a record cannot attach a vintage row owned by a different cuvee'
);

select throws_ok(
    $$insert into public.wine_records (cuvee_id, is_non_vintage, harvest_year, photo_path, stars, tasted_on)
      select id, true, 2020, auth.uid()::text || '/year-and-nv.jpg', 4, date '2026-11-30'
      from public.wine_cuvees where slug = 'bourgogne-couvent-des-jacobins-rouge'$$,
    '23514', null,
    'a harvest year and explicit NV cannot both be true'
);

select throws_ok(
    $$insert into public.wine_records (cuvee_id, wine_id, photo_path, stars, tasted_on)
      select cuvee_id, id, auth.uid()::text || '/nv-as-unknown.jpg', 4, date '2026-11-30'
      from public.wines where slug = 'bourgogne-couvent-des-jacobins-rouge' and is_non_vintage$$,
    '23503', null,
    'an unknown year cannot be linked to an NV catalog row'
);

select lives_ok(
    $$insert into public.wine_records (cuvee_id, wine_id, is_non_vintage, photo_path, stars, tasted_on)
      select cuvee_id, id, true, auth.uid()::text || '/matching-nv.jpg', 4, date '2026-11-30'
      from public.wines where slug = 'bourgogne-couvent-des-jacobins-rouge' and is_non_vintage$$,
    'an explicitly confirmed NV record can reference its matching catalog row'
);

reset role;
select * from finish();
rollback;
