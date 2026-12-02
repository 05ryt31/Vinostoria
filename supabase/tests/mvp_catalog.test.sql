begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;

select plan(36);

insert into auth.users (id) values ('c2700000-0000-4000-8000-000000000001');

select ok(
    not has_function_privilege('anon', 'public.install_mvp_catalog(jsonb)', 'EXECUTE'),
    'anon cannot import the catalog'
);
select ok(
    not has_function_privilege('authenticated', 'public.install_mvp_catalog(jsonb)', 'EXECUTE'),
    'signed-in users cannot import the catalog'
);
select ok(
    has_function_privilege('service_role', 'public.install_mvp_catalog(jsonb)', 'EXECUTE'),
    'the service role can import the catalog'
);
select ok(
    not has_function_privilege('service_role', 'vinostoria_private.install_mvp_catalog(jsonb)', 'EXECUTE'),
    'the service role cannot bypass the catalog importer by calling its internal helper'
);

do $fixture$
begin
    perform set_config('test.catalog_fixture', '[
        {
            "country":"FR", "region":"bourgogne", "grape":"chardonnay", "style":"white", "vintage":2022,
            "producerSlug":"catalog-test-producer", "producer":"Catalog Test", "producerJa":"検証用生産者",
            "slug":"catalog-test-cuvee", "name":"Catalog Test White", "nameJa":"検証用の白",
            "sources":[{"url":"https://example.com/catalog-test","title":"検証用資料","publisher":"Catalog Test"}],
            "cards":[
                {"theme":"maker","body":"造り手の本文","sourceIndex":0,"discovery":"造り手の発見"},
                {"theme":"grape","body":"ぶどうの本文","sourceIndex":0},
                {"theme":"land","body":"土地の本文","sourceIndex":0,"discovery":"土地の発見"},
                {"theme":"glass","body":"グラスの本文","sourceIndex":0,"focus":"香りに注目"}
            ]
        }
    ]', true);
end;
$fixture$;

set local role service_role;
select is(public.install_mvp_catalog(current_setting('test.catalog_fixture')::jsonb), 1,
    'operator publishes one edition');
select is(public.install_mvp_catalog(current_setting('test.catalog_fixture')::jsonb), 0,
    'repeating the import does not duplicate stories');

select is(public.install_mvp_catalog(jsonb_set(current_setting('test.catalog_fixture')::jsonb,
    '{0,subregion}', '{"slug":"catalog-test-child", "name":"Test Child", "nameJa":"検証用サブ地域"}')), 0,
    'adding a sourced subregion does not replace the published story');

select results_eq(
    $$select child.slug, parent.slug from public.wines as wine
      join public.regions as child on child.id = wine.region_id
      join public.regions as parent on parent.id = child.parent_region_id
      where wine.slug = 'catalog-test-cuvee' and wine.vintage = 2022$$,
    $$values ('catalog-test-child'::text, 'bourgogne'::text)$$,
    'the already-installed exact vintage joins its sourced child, without changing its major region'
);

select is(public.install_mvp_catalog(jsonb_set(current_setting('test.catalog_fixture')::jsonb,
    '{0,subregion}', '{"slug":"catalog-test-corrected-child", "name":"Corrected Child", "nameJa":"訂正後の産地", "sourceIndex":0}')), 0,
    'correcting the subregion leaves the published story intact');

select results_eq(
    $$select child.slug, parent.slug from public.wines as wine
      join public.regions as child on child.id = wine.region_id
      join public.regions as parent on parent.id = child.parent_region_id
      where wine.slug = 'catalog-test-cuvee' and wine.vintage = 2022$$,
    $$values ('catalog-test-corrected-child'::text, 'bourgogne'::text)$$,
    'reimport moves an exact vintage from one subregion to another under the same major region'
);

select throws_ok(
    $$select public.install_mvp_catalog(jsonb_set(current_setting('test.catalog_fixture')::jsonb,
        '{0,subregion}', '{"slug":"bad-catalog-source", "name":"Invalid source", "nameJa":"無効な出典", "sourceIndex":1}'))$$,
    '22023', null, 'a subregion source index must refer to the entry sources'
);

select is((select count(*) from public.regions where slug = 'bad-catalog-source'), 0::bigint,
    'a rejected refinement does not leave an unsourced subregion behind');

select throws_ok(
    $$select public.install_mvp_catalog(jsonb_build_array(
        ((current_setting('test.catalog_fixture')::jsonb->0) - array['vintage', 'cards', 'sources'])
            || '{"subregion":{"slug":"unsourced-child","name":"Unsourced","nameJa":"未確認"}}'
    ))$$, '22023', null,
    'no subregion can be attached to an edition without a confirmed vintage or NV and a source'
);

select is((
    select count(*)
    from public.wine_stories as story
    join public.wines as wine on wine.id = story.wine_id
    join public.wine_story_cards as card on card.story_id = story.id
    join public.sources as source on source.id = card.source_id
    where wine.slug = 'catalog-test-cuvee' and wine.vintage = 2022
        and story.published_at is not null and source.url = 'https://example.com/catalog-test'
), 4::bigint, 'the exact vintage has four published and sourced cards');

select results_eq(
    $$select card.theme, card.discovery_number
      from public.wine_story_cards as card
      join public.wine_stories as story on story.id = card.story_id
      join public.wines as wine on wine.id = story.wine_id
      where wine.slug = 'catalog-test-cuvee' and card.discovery_number is not null
      order by card.discovery_number$$,
    $$values ('land'::text, 1::smallint), ('maker'::text, 2::smallint)$$,
    'sparse discoveries are numbered consecutively in story order regardless of input order'
);

select throws_ok(
    $$select public.install_mvp_catalog(jsonb_set(
        jsonb_set(current_setting('test.catalog_fixture')::jsonb, '{0,slug}', '"broken-catalog-test-cuvee"'),
        '{0,cards,0,sourceIndex}', '4'
    ))$$,
    '23502', null,
    'a bad source index prevents publication'
);
select is((select count(*) from public.wine_cuvees where slug = 'broken-catalog-test-cuvee'), 0::bigint,
    'a failed import also rolls back the catalog rows');

do $fixture$
declare
    exact_entry jsonb := current_setting('test.catalog_fixture')::jsonb->0;
    independent_source jsonb := '{"url":"https://example.com/catalog-generic","title":"銘柄全体の資料","publisher":"Catalog Test"}';
begin
    perform set_config('test.catalog_shared_entry', (exact_entry || jsonb_build_object(
        'cuveeStory', jsonb_build_object(
            'sources', jsonb_build_array(independent_source),
            'cards', jsonb_set(exact_entry->'cards', '{0,body}', '"年に依存しない造り手の本文"')
        ),
        'cuveeProfile', jsonb_build_object(
            'country', 'FR', 'region', 'bourgogne', 'style', 'white',
            'grapes', jsonb_build_array('chardonnay'), 'source', independent_source
        )
    ))::text, true);
    perform set_config('test.catalog_correction', jsonb_set(
        current_setting('test.catalog_fixture')::jsonb, '{0,cards,0,body}', '"訂正された造り手の本文"'
    )::text, true);
end;
$fixture$;

select is(public.install_mvp_catalog(jsonb_build_array(
    current_setting('test.catalog_shared_entry')::jsonb,
    (current_setting('test.catalog_shared_entry')::jsonb - array['cards', 'sources']) || '{"vintage":2021}'::jsonb
)), 1, 'two vintages may share one identical generic edition without republishing the existing exact edition');

select results_eq(
    $$select region.slug, cuvee.style, variety.slug, source.url from public.wine_cuvees as cuvee
      join public.regions as region on region.id = cuvee.region_id
      join public.wine_cuvee_grapes as grape on grape.cuvee_id = cuvee.id
      join public.grape_varieties as variety on variety.id = grape.grape_id
      join public.sources as source on source.id = cuvee.profile_source_id
      where cuvee.slug = 'catalog-test-cuvee'$$,
    $$values ('bourgogne'::text, 'white'::text, 'chardonnay'::text, 'https://example.com/catalog-generic'::text)$$,
    'shared metadata and its independent citation are persisted together'
);

reset role;
set local role authenticated;
set local "request.jwt.claims" = '{"sub":"c2700000-0000-4000-8000-000000000001","role":"authenticated"}';

select lives_ok(
    $$insert into public.wine_records (id, cuvee_id, wine_id, harvest_year, story_id, photo_path, stars, tasted_on)
      select 'c2700000-0000-4000-8000-000000000002', wine.cuvee_id, wine.id, 2022, story.id,
        'c2700000-0000-4000-8000-000000000001/c2700000-0000-4000-8000-000000000002.jpg', 4, date '2026-11-30'
      from public.wines as wine join public.wine_stories as story on story.wine_id = wine.id
      where wine.slug = 'catalog-test-cuvee' and wine.vintage_key = 2022$$,
    'a saved record retains the earlier exact story edition'
);
select is((
    select public.current_wine_story(wine.cuvee_id, wine.id)
    from public.wines as wine where wine.slug = 'catalog-test-cuvee' and wine.vintage_key = 2022
),(
    select story_id from public.wine_records where id = 'c2700000-0000-4000-8000-000000000002'
), 'an active exact edition takes precedence over the generic lookup');
select set_eq(
    $$select source.url from public.wines as wine
      join public.wine_story_cards as card on card.story_id = public.current_wine_story(wine.cuvee_id, wine.id)
      join public.sources as source on source.id = card.source_id
      where wine.slug = 'catalog-test-cuvee' and wine.vintage_key = 2021$$,
    $$values ('https://example.com/catalog-generic'::text)$$,
    'a different vintage falls back only to independently cited generic cards'
);

reset role;
set local role service_role;
select is(public.install_mvp_catalog(current_setting('test.catalog_correction')::jsonb), 1,
    'a correction publishes one later exact edition');
select results_eq(
    $$select prior.retired_at is not null, replacement.retired_at is null, card.body
      from public.wine_stories as prior join public.wine_stories as replacement on replacement.id = prior.superseded_by
      join public.wine_story_cards as card on card.story_id = replacement.id and card.theme = 'maker'
      where prior.id = md5('vinostoria-mvp-catalog:' || (current_setting('test.catalog_fixture')::jsonb->0)::text)::uuid$$,
    $$values (true, true, '訂正された造り手の本文'::text)$$,
    'the correction atomically retires the prior exact edition and links its replacement'
);
select is(public.install_mvp_catalog(current_setting('test.catalog_fixture')::jsonb), 0,
    'reimporting the previously retired content cannot reopen it');
select is(public.install_mvp_catalog(current_setting('test.catalog_correction')::jsonb), 0,
    'the corrected payload is itself idempotent');
select is((
    select count(*) from public.wine_stories as story join public.wine_cuvees as cuvee on cuvee.id = story.cuvee_id
    where cuvee.slug = 'catalog-test-cuvee' and story.wine_id is null and story.retired_at is null
), 1::bigint, 'correcting an exact edition leaves its generic edition active');

reset role;
set local role authenticated;
select results_eq(
    $$select resolution.status, card.body
      from public.saved_wine_story('c2700000-0000-4000-8000-000000000002') as resolution
      join public.wine_story_cards as card on card.story_id = resolution.edition_id and card.theme = 'maker'$$,
    $$values ('updated'::text, '訂正された造り手の本文'::text)$$,
    'rereading a saved record reports the linked correction'
);

reset role;
set local role service_role;
select is(public.install_mvp_catalog(jsonb_build_array(
    (current_setting('test.catalog_fixture')::jsonb->0) - array['vintage', 'cards', 'sources']
)), 0, 'an unspecified harvest year does not silently publish an exact or generic story');
select is(public.install_mvp_catalog(jsonb_build_array(
    ((current_setting('test.catalog_fixture')::jsonb->0) - 'vintage') || '{"isNonVintage":true}'::jsonb
)), 1, 'a declared non-vintage bottle may publish a separate exact edition');
select set_eq(
    $$select wine.vintage_key, wine.is_non_vintage, story.id is not null
      from public.wines as wine left join public.wine_stories as story on story.wine_id = wine.id
      where wine.slug = 'catalog-test-cuvee' and wine.vintage is null$$,
    $$values (-1::smallint, false, false), (0::smallint, true, true)$$,
    'unknown and non-vintage row keys and story scopes remain separate'
);

reset role;
set local role authenticated;
select is((
    select public.current_wine_story(wine.cuvee_id, wine.id) from public.wines as wine
    where wine.slug = 'catalog-test-cuvee' and wine.vintage_key = -1
), (
    select story.id from public.wine_stories as story join public.wine_cuvees as cuvee on cuvee.id = story.cuvee_id
    where cuvee.slug = 'catalog-test-cuvee' and story.wine_id is null
), 'an unknown harvest year selects the generic story instead of the NV story');
select is((
    select story.wine_vintage_key from public.wines as wine
    join public.wine_stories as story on story.id = public.current_wine_story(wine.cuvee_id, wine.id)
    where wine.slug = 'catalog-test-cuvee' and wine.vintage_key = 0
), 0::smallint, 'a declared NV bottle may retrieve the NV story');

reset role;
set local role service_role;
select throws_ok(
    $$select public.install_mvp_catalog(jsonb_build_array(
        (current_setting('test.catalog_fixture')::jsonb->0) || '{"isNonVintage":true}'::jsonb
    ))$$,
    '22023', 'An NV catalog entry cannot specify a harvest year',
    'the importer does not conflate an explicit NV label with a dated one'
);
select throws_ok(
    $$select public.install_mvp_catalog(jsonb_build_array(
        current_setting('test.catalog_shared_entry')::jsonb,
        jsonb_set(current_setting('test.catalog_shared_entry')::jsonb, '{cuveeStory,cards,0,body}', '"矛盾する本文"')
            || '{"vintage":2021}'::jsonb
    ))$$,
    '22023', 'A batch cannot publish conflicting generic stories for the same cuvée',
    'the importer rejects contradictory generic editions in one batch'
);
select throws_ok(
    $$select public.install_mvp_catalog(jsonb_build_array(
        jsonb_set(current_setting('test.catalog_shared_entry')::jsonb, '{cuveeProfile,grapes}', '["pinot-noir"]')
    ))$$,
    '22023', 'The catalog profile conflicts with the confirmed profile for the cuvée',
    'the importer cannot silently replace independently confirmed profile facts'
);
reset role;

select * from finish();
rollback;
