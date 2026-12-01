begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;
select plan(24);

set local role authenticated;
set local "request.jwt.claims" = '{"role":"authenticated","is_anonymous":true}';

select is_empty(
    $$select * from public.match_wine_label(array['LOUIS JAD0T'], 2021::smallint)$$,
    'the original RPC still uses strict matching'
);

select results_eq(
    $$select id, is_exact from public.match_wine_label_v2(array['LOUIS JAD0T'], 2021::smallint)$$,
    $$select id, false from public.wines where slug = 'bourgogne-couvent-des-jacobins-rouge' and vintage = 2021$$,
    'a one-character producer OCR error yields only a candidate'
);

select results_eq(
    $$select id, is_exact from public.match_wine_label_v2(array['JAD0T'], 2021::smallint)$$,
    $$select id, false from public.wines where slug = 'bourgogne-couvent-des-jacobins-rouge' and vintage = 2021$$,
    'an optical error in a unique bare producer token yields a candidate'
);

select results_eq(
    $$select id, is_exact from public.match_wine_label_v2(array['ルイ ジャト'], 2021::smallint)$$,
    $$select id, false from public.wines where slug = 'bourgogne-couvent-des-jacobins-rouge' and vintage = 2021$$,
    'a one-character Japanese producer OCR error yields only a candidate'
);


select results_eq(
    $$select id, is_exact from public.match_wine_label_v2(array['ルイ ジヤド'], 2021::smallint)$$,
    $$select id, false from public.wines where slug = 'bourgogne-couvent-des-jacobins-rouge' and vintage = 2021$$,
    'full-size kana in a complete Japanese producer name yields only a candidate'
);

select is_empty(
    $$select * from public.match_wine_label_v2(array['ジヤド', '750 ml'], 2021::smallint)$$,
    'the kana fallback does not match a short producer fragment'
);

select results_eq(
    $$select id, is_exact from public.match_wine_label_v2(array['Bourgogne Couvent des Jac0bins Rouge'], 2021::smallint)$$,
    $$select id, false from public.wines where slug = 'bourgogne-couvent-des-jacobins-rouge' and vintage = 2021$$,
    'a typo in a complete vintage name also yields only a candidate'
);

select is_empty(
    $$select * from public.match_wine_label_v2(array['Bourgogne', 'Rouge', 'Pinot Noir', '750 ml', '2021'])$$,
    'generic or unrelated label fragments are insufficient'
);

select results_eq(
    $$select wine_name, vintage, is_exact
      from public.match_wine_label_v2(array['Au Bon Climat', 'LOUIS JAD0T']) with ordinality order by ordinality$$,
    $$values ('サンタ・バーバラ・カウンティ ピノ・ノワール'::text, 2022::smallint, false),
             ('ブルゴーニュ クーヴァン・デ・ジャコバン ルージュ'::text, 2021::smallint, false)$$,
    'a fuzzy match follows any strict candidates'
);

select results_eq(
    $$select id, producer, wine_name, vintage, region, is_exact
      from public.match_wine_label_v2(array['Louis Jadot', 'Bourgogne Couvent des Jacobins Rouge', 'Au Bon Clim4t'], 2021::smallint)
      with ordinality order by ordinality$$,
    $$select id, producer, wine_name, vintage, region, is_exact
      from public.match_wine_label(array['Louis Jadot', 'Bourgogne Couvent des Jacobins Rouge', 'Au Bon Clim4t'], 2021::smallint)
      with ordinality as match order by ordinality$$,
    'an exact name and harvest year keep the original candidates'
);

select ok(
    (select cuvee_id is not null and jsonb_array_length(available_vintages) = 1
        and available_vintages @> jsonb_build_array(jsonb_build_object('id', id, 'vintage', vintage))
     from public.match_wine_label_v2(array['LOUIS JAD0T'], 2021::smallint)),
    'a fuzzy candidate keeps its actual cuvee and vintage data'
);

select is_empty(
    $$select * from public.match_wine_label_v2(array['JAD0T'] || array_fill('label'::text, array[32]))
      union all select * from public.match_wine_label_v2(array[['JAD0T'], ['2021']])
      union all select * from public.match_wine_label_v2(array['JAD0T', repeat('a', 161)])
      union all select * from public.match_wine_label_v2(array['JAD0T', repeat('🍇', 121)])
      union all select * from public.match_wine_label_v2(array['JAD0T'], 2100::smallint)$$,
    'the candidate fallback uses the existing input bounds'
);

reset role;
set local role service_role;

insert into public.wine_cuvees (producer_id, slug, name, name_ja)
select producer.id, 'ocr-fallback-fixture-' || n, 'Cuvée Test ' || n, 'テスト キュヴェ ' || n
from public.producers as producer
cross join generate_series(1, 4) as fixtures(n)
where producer.slug = 'louis-jadot';

insert into public.wines (cuvee_id, producer_id, region_id, slug, name, name_ja, vintage)
select cuvee.id, cuvee.producer_id, region.id, cuvee.slug, cuvee.name, cuvee.name_ja, 2016 + right(cuvee.slug, 1)::integer
from public.wine_cuvees as cuvee
cross join public.regions as region
where cuvee.slug like 'ocr-fallback-fixture-%' and region.slug = 'bourgogne';

reset role;
set local role authenticated;

select results_eq(
    $$select vintage, is_exact from public.match_wine_label_v2(array['LOUIS JAD0T'], 2019::smallint)
      with ordinality order by ordinality$$,
    $$values (2019::smallint, false), (2021::smallint, false), (2020::smallint, false)$$,
    'even across many cuvees the candidate fallback respects the vintage and caps results at three'
);

select results_eq(
    $$select id, is_exact
      from public.match_wine_label_v2(array['LOUIS JAD0T', 'Bourgogne Couvent des Jacobins Rouge'], 2021::smallint)
      with ordinality order by ordinality$$,
    $$select id, false from public.wines where slug = 'bourgogne-couvent-des-jacobins-rouge' and vintage = 2021$$,
    'a literal cuvee name keeps fuzzy producer guesses for other cuvees out'
);

reset role;
set local role service_role;

insert into public.producers (slug, name)
values ('ocr-fallback-ambiguous-producer', 'Maison Jadot'), ('ocr-fallback-short-producer', 'Domaine X');

insert into public.wine_cuvees (producer_id, slug, name)
select id, 'ocr-fallback-short-cuvee', 'Bourgogne Rouge'
from public.producers where slug = 'ocr-fallback-short-producer';

insert into public.wines (cuvee_id, producer_id, region_id, slug, name, vintage, is_non_vintage)
select cuvee.id, cuvee.producer_id, region.id, cuvee.slug, cuvee.name, null, true
from public.wine_cuvees as cuvee
cross join public.regions as region
where cuvee.slug = 'ocr-fallback-short-cuvee' and region.slug = 'bourgogne';

insert into public.wines (cuvee_id, producer_id, region_id, slug, name, name_ja, vintage, is_non_vintage)
select cuvee_id, producer_id, region_id, slug, name, name_ja, 2018, false
from public.wines where slug = 'bourgogne-couvent-des-jacobins-rouge' and vintage = 2021;

insert into public.countries (code, name, name_ja)
values ('PT', 'Portugal', 'ポルトガル');

insert into public.grape_varieties (slug, name, name_ja)
values ('torrontes', 'Torrontés', 'トロンテス');

insert into public.producers (slug, name)
values
    ('ocr-fallback-words-domaines', 'Domaines Barons de Rothschild'),
    ('ocr-fallback-words-maisons', 'Barons Maisons'),
    ('ocr-fallback-words-bordeaux', 'Bordeaux Families'),
    ('ocr-fallback-words-bourgogne', 'Laurent Bourgogne'),
    ('ocr-fallback-words-portugal', 'Antonio Portugal'),
    ('ocr-fallback-words-torrontes', 'Miguel Torrontes');

insert into public.wine_cuvees (producer_id, slug, name)
select id, 'ocr-fallback-name-test-cuvee', 'Réserve Millésime'
from public.producers where slug like 'ocr-fallback-words-%';

insert into public.wines (cuvee_id, producer_id, region_id, slug, name, vintage)
select cuvee.id, cuvee.producer_id, region.id, cuvee.slug, cuvee.name, 2021
from public.wine_cuvees as cuvee
cross join public.regions as region
where cuvee.slug = 'ocr-fallback-name-test-cuvee' and region.slug = 'bourgogne';

reset role;
set local role authenticated;

select is_empty(
    $$select * from public.match_wine_label_v2(array['JAD0T'], 2021::smallint)$$,
    'a bare corrected token shared by two producers is insufficient'
);

select is_empty(
    $$select * from public.match_wine_label_v2(array['Bourgogne', 'Domaine', 'D0maine'])$$,
    'even very similar generic fragments do not match short catalog names'
);

select is_empty(
    $$select * from public.match_wine_label_v2(array['D0MAINES', '2021'], 2021::smallint)
      union all select * from public.match_wine_label_v2(array['MAIS0NS', '2021'], 2021::smallint)$$,
    'the corrected token cannot be a generic plural'
);

select is_empty(
    $$select * from public.match_wine_label_v2(array['B0RDEAUX', '2021'], 2021::smallint)$$,
    'a corrected leading producer token is insufficient even if the region is absent from the catalog'
);

select is_empty(
    $$select * from public.match_wine_label_v2(array['BOURG0GNE', '2021'], 2021::smallint)$$,
    'the corrected token cannot be a cataloged region'
);

select is_empty(
    $$select * from public.match_wine_label_v2(array['P0RTUGAL', '2021'], 2021::smallint)$$,
    'the corrected token cannot be a cataloged country'
);

select is_empty(
    $$select * from public.match_wine_label_v2(array['T0RRONTES', '2021'], 2021::smallint)$$,
    'the corrected token cannot be a cataloged grape variety'
);

select results_eq(
    $$select (variant.value ->> 'vintage')::smallint, variant.value ->> 'region',
        (variant.value ->> 'is_non_vintage')::boolean
      from public.match_wine_label_v2(array['Bourgogne Couvent des Jac0bins Rouge'], 2021::smallint) as match
      cross join lateral jsonb_array_elements(match.available_vintages) with ordinality as variant
      order by variant.ordinality$$,
    $$values (2021::smallint, 'ブルゴーニュ'::text, false), (2018::smallint, 'ブルゴーニュ'::text, false)$$,
    'a fuzzy candidate returns all cataloged vintages with their original metadata'
);

reset role;
set local role service_role;

update public.wine_cuvees
set name = 'Réserve des Pionniers', name_ja = 'ピオニエール'
where slug = 'bourgogne-couvent-des-jacobins-rouge';

reset role;
set local role authenticated;

select results_eq(
    $$select wine_name, vintage, is_exact
      from public.match_wine_label_v2(array['Reserve des Pionn1ers'], 2021::smallint)$$,
    $$values ('ピオニエール'::text, 2021::smallint, false)$$,
    'OCR fallback searches and displays the updated cuvee name'
);

reset role;
set local role anon;

select throws_ok(
    $$select * from public.match_wine_label_v2(array['JAD0T'], 2021::smallint)$$,
    '42501', null, 'the fallback does not change anonymous catalog permissions'
);

reset role;
select * from finish();
rollback;
