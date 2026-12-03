begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;
select plan(23);

select set_config('test.expanded_reference', '{
    "countries":[{"code":"NZ","name":"New Zealand","name_ja":"ニュージーランド"}],
    "regions":[{"country_code":"NZ","slug":"marlborough","name":"Marlborough","name_ja":"マールボロ"}],
    "grapes":[{"slug":"sauvignon-blanc","name":"Sauvignon Blanc","name_ja":"ソーヴィニヨン・ブラン"}]
}', true);
select set_config('test.expanded_entries', '[{
    "country":"NZ","region":"marlborough","grape":"sauvignon-blanc","style":"white",
    "producerSlug":"expanded-producer","producer":"Original Estate","producerJa":"オリジナル・エステート",
    "slug":"expanded-cuvee","name":"Harbour Block White","nameJa":"ハーバー・ブロック",
    "cuveeProfile":{"country":"NZ","region":"marlborough","grapes":["sauvignon-blanc"],"style":"white",
        "source":{"url":"https://example.com/expanded","title":"Product specification","publisher":"Original Estate"}},
    "labelAliases":[{"fragments":["Export Estate","Selected Hills","Sauvignon Blanc"],"excludedFragments":["Reserve"]}]
}]', true);

select set_config('test.sparkling_entries', jsonb_build_array(
    current_setting('test.expanded_entries')::jsonb->0
        || '{"slug":"expanded-sparkling","name":"Harbour Block Brut","nameJa":"ハーバー・ブロック ブリュット","isSparkling":true,"isNonVintage":true,
             "labelAliases":[{"fragments":["Export Estate","Harbour Block","Brut"]}]}'::jsonb
)::text, true);

select ok(not has_function_privilege('service_role', 'vinostoria_private.install_expanded_wine_catalog(jsonb, jsonb)', 'EXECUTE'),
    'service role uses the public importer with sparkling validation');

select ok(not has_function_privilege('authenticated', 'public.install_expanded_wine_catalog(jsonb, jsonb)', 'EXECUTE'),
    'authenticated users cannot import the expanded catalog');
set local role service_role;
select is(public.install_expanded_wine_catalog(current_setting('test.expanded_reference')::jsonb,
    current_setting('test.expanded_entries')::jsonb), 0, 'a sourced cuvée can be imported without an edition or a story');
select is(public.install_expanded_wine_catalog(current_setting('test.expanded_reference')::jsonb,
    current_setting('test.expanded_entries')::jsonb), 0, 'the same payload can be imported again');
select is((select count(*) from public.wines where slug = 'expanded-cuvee'), 1::bigint,
    'reimport does not duplicate vintages');
select is((select count(*) from public.wine_label_aliases), 1::bigint, 'reimport does not duplicate aliases');
select is((select is_sparkling from public.wine_cuvees where slug = 'expanded-cuvee'), null::boolean,
    'a legacy payload does not infer whether a wine is sparkling');
select is(public.install_expanded_wine_catalog(current_setting('test.expanded_reference')::jsonb,
    current_setting('test.sparkling_entries')::jsonb), 0, 'a sourced NV sparkling cuvée imports');
select is(public.install_expanded_wine_catalog(current_setting('test.expanded_reference')::jsonb,
    current_setting('test.sparkling_entries')::jsonb), 0, 'a sparkling cuvée can be imported again');
select results_eq(
    $$select c.style, c.is_sparkling, w.is_non_vintage, w.vintage_key
      from public.wine_cuvees c join public.wines w on w.cuvee_id = c.id
      where c.slug = 'expanded-sparkling'$$,
    $$values ('white'::text, true, true, 0::smallint)$$,
    'sparkling, white, and non-vintage are independent properties');
select throws_ok(
    $$select public.install_expanded_wine_catalog(current_setting('test.expanded_reference')::jsonb,
        jsonb_set(current_setting('test.sparkling_entries')::jsonb, '{0,isSparkling}', '"true"'))$$,
    '22023', 'Sparkling classification requires a boolean and a sourced cuvée profile',
    'a string does not stand in for a verified boolean');
select throws_ok(
    $$select public.install_expanded_wine_catalog(current_setting('test.expanded_reference')::jsonb,
        jsonb_set(current_setting('test.sparkling_entries')::jsonb, '{0,isSparkling}', 'false'))$$,
    '22023', 'Sparkling classification conflicts with the sourced cuvée',
    'reimport does not overwrite a conflicting sourced classification');
select is(public.install_expanded_wine_catalog(current_setting('test.expanded_reference')::jsonb,
    jsonb_set(current_setting('test.expanded_entries')::jsonb, '{0,isSparkling}', 'false')), 0,
    'a sourced still wine can explicitly record false');
reset role;

insert into auth.users (id) values ('c7800000-0000-4000-8000-000000000001');
set local role authenticated;
set local "request.jwt.claims" = '{"sub":"c7800000-0000-4000-8000-000000000001","role":"authenticated"}';

select results_eq(
    $$select cuvee.slug, match.is_exact, match.available_vintages
      from public.match_wine_label_v2(array['EXPORT ESTATE', 'Sauvignon Blanc', '2025', 'Selected', 'Hills'], 2025::smallint)
      with ordinality as match join public.wine_cuvees as cuvee on cuvee.id = match.cuvee_id
      where match.ordinality = 1$$,
    $$values ('expanded-cuvee'::text, false, '[]'::jsonb)$$,
    'the two label fragments produce a first candidate without inventing a known vintage');
select results_eq(
    $$select cuvee.slug, match.is_exact, match.is_non_vintage
      from public.match_wine_label_v2(array['Export Estate','Harbour Block','Brut'])
      with ordinality as match join public.wine_cuvees as cuvee on cuvee.id = match.cuvee_id
      where match.ordinality = 1$$,
    $$values ('expanded-sparkling'::text, false, true)$$,
    'NV matches through the label alias and remains a candidate');
select is_empty(
    $$select * from public.match_wine_label_v2(array['Export Estate', '2025'], 2025::smallint)$$,
    'the alias does not match the brand alone');
select is_empty(
    $$select * from public.match_wine_label_v2(array['Selected Hills', 'Sauvignon Blanc', '2025'], 2025::smallint)$$,
    'the alias does not match the cuvée fragment alone');

select is_empty(
    $$select * from public.match_wine_label_v2(array['Export Estate', 'Selected Hills', 'Reserve', 'Sauvignon Blanc'])$$,
    'a different edition with an excluded phrase is not suggested via the alias');
select is_empty(
    $$select * from public.match_wine_label_v2(array['Export Estate', 'Selected Hills', '2025'], 2025::smallint)$$,
    'the brand and series alone do not identify a cuvée with a required grape label');

select lives_ok($$select id from public.save_wine_record(jsonb_build_object(
    'id', 'c7800000-0000-4000-8000-000000000002', 'user_id', auth.uid(),
    'photo_path', auth.uid() || '/bottle.jpg', 'stars', 4, 'tasted_on', current_date,
    'cuvee_id', (select id from public.wine_cuvees where slug = 'expanded-cuvee'),
    'harvest_year', 2025
), 1)$$, 'a new cuvée saves with an independently entered vintage and no story');
select results_eq(
    $$select country_code, grapes, harvest_year from public.wine_record_details
      where id = 'c7800000-0000-4000-8000-000000000002'$$,
    $$values ('NZ'::text, array['ソーヴィニヨン・ブラン'], 2025::smallint)$$,
    'the record uses sourced country and grape metadata and retains the confirmed year');
select is_empty($$select * from public.user_grape_discoveries$$, 'a variety outside the grape guide is not discovered');
select is_empty(
    $$select badge.id from public.user_badges owned join public.badge_definitions badge on badge.id = owned.badge_id
      where badge.slug in ('first-grape', 'three-grapes', 'five-grapes')$$,
    'the new variety does not award a grape badge');
select * from finish();
rollback;
