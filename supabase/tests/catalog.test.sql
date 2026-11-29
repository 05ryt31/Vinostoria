begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;

select plan(13);

select results_eq(
    $$
        select producer.slug, wine.vintage, region.country_code, region.slug, grape.slug, source.publisher
        from public.wines as wine
        join public.producers as producer on producer.id = wine.producer_id
        join public.regions as region on region.id = wine.region_id
        join public.wine_grapes as wine_grape on wine_grape.wine_id = wine.id
        join public.grape_varieties as grape on grape.id = wine_grape.grape_id
        join public.wine_sources as wine_source on wine_source.wine_id = wine.id
        join public.sources as source on source.id = wine_source.source_id
        order by producer.slug
    $$,
    $$
        values
            ('au-bon-climat'::text, 2022::smallint, 'US'::text, 'santa-barbara-county'::text, 'pinot-noir'::text, 'Au Bon Climat'::text),
            ('louis-jadot'::text, 2021::smallint, 'FR'::text, 'bourgogne'::text, 'pinot-noir'::text, 'Louis Jadot'::text)
    $$,
    'the development wines join to their producers, vintages, regions, grapes, and official sources'
);

select is(
    (select parent.slug from public.regions as child join public.regions as parent on parent.id = child.parent_region_id
        where child.slug = 'santa-barbara-county'),
    'california',
    'Santa Barbara County is a child of California'
);

select is(
    (select count(*)::integer from pg_tables where schemaname = 'public' and rowsecurity
        and tablename in (
            'countries', 'regions', 'grape_varieties', 'producers', 'wines', 'wine_grapes', 'sources',
            'wine_sources', 'wine_terms', 'badge_definitions', 'wine_records', 'user_grape_discoveries', 'user_badges'
        )),
    13,
    'RLS applies to every Vinostoria table'
);

select ok(
    (select not public from storage.buckets where id = 'bottle-photos'),
    'the bottle photos bucket is private'
);

select ok(
    (select rowsecurity from pg_tables where schemaname = 'storage' and tablename = 'objects'),
    'RLS applies to the Supabase-managed objects table'
);

select lives_ok(
    $$
        insert into public.regions (country_code, parent_region_id, depth, slug, name, name_ja)
        select 'US', id, 3, 'test-child', 'Test child', 'テスト地域'
        from public.regions where slug = 'santa-barbara-county'
    $$,
    'the hierarchy accepts a region below a subregion'
);

select throws_ok(
    $$
        insert into public.regions (country_code, parent_region_id, depth, slug, name, name_ja)
        select 'FR', id, 2, 'test-cross-country', 'Test cross country', 'テスト地域'
        from public.regions where slug = 'california'
    $$,
    '23503', null,
    'a region cannot have a parent in another country'
);

select throws_ok(
    $$
        insert into public.regions (country_code, parent_region_id, depth, slug, name, name_ja)
        select 'US', id, 4, 'test-skipped-level', 'Test skipped level', 'テスト地域'
        from public.regions where slug = 'santa-barbara-county'
    $$,
    '23503', null,
    'a child depth must follow its parent depth'
);

select throws_ok(
    $$
        update public.regions set depth = 3,
            parent_region_id = (select id from public.regions where slug = 'santa-barbara-county')
        where slug = 'california'
    $$,
    '23503', null,
    'a region cannot become a descendant of its child'
);

with glossary_source as (
    insert into public.sources (url, title, publisher)
    values ('https://example.invalid/glossary', 'Glossary fixture', 'Test')
    returning id
)
update public.wine_terms set source_id = (select id from glossary_source) where slug = 'vintage';

set local role anon;

select is(
    (select term from public.wine_terms where slug = 'vintage'),
    'ヴィンテージ',
    'the prewritten guide is accessible before sign-in'
);

select results_eq(
    $$select url from public.sources order by url$$,
    $$values ('https://example.invalid/glossary'::text)$$,
    'visitors can only see sources attached to the guide'
);

select throws_ok(
    $$select id from public.wines$$,
    '42501', null,
    'visitors cannot use the wine catalog role'
);

select throws_ok(
    $$insert into public.wine_terms (slug, term, definition) values ('test-write', 'Test', 'Test')$$,
    '42501', null,
    'visitors cannot change guide entries'
);

reset role;
select * from finish();
rollback;
