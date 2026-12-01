begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;

select plan(9);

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
reset role;

select * from finish();
rollback;
