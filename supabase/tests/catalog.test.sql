begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;

select plan(25);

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
            ('au-bon-climat'::text, 2022::smallint, 'US'::text, 'california'::text, 'pinot-noir'::text, 'Au Bon Climat'::text),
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

select is_empty(
    $$
        select c.relname
        from pg_catalog.pg_class as c
        join pg_catalog.pg_namespace as n on n.oid = c.relnamespace
        where n.nspname = 'public' and c.relkind in ('r', 'p') and not c.relrowsecurity
    $$,
    'every public table has RLS enabled'
);

select is_empty(
    $$
        select format('%s has %s on %I', client.role_name, permission.privilege, c.relname)
        from pg_catalog.pg_class as c
        join pg_catalog.pg_namespace as n on n.oid = c.relnamespace
        cross join (values ('anon'::name), ('authenticated'::name)) as client(role_name)
        cross join unnest(array['INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN'])
            as permission(privilege)
        where n.nspname = 'public' and c.relkind in ('r', 'p')
            and not (
                c.relname = 'wine_records' and client.role_name = 'authenticated'
                and permission.privilege in ('INSERT', 'UPDATE', 'DELETE')
            )
            and (
                has_table_privilege(client.role_name, c.oid, permission.privilege)
                or case
                    when permission.privilege in ('INSERT', 'UPDATE', 'REFERENCES')
                        then has_any_column_privilege(client.role_name, c.oid, permission.privilege)
                    else false
                end
            )
    $$,
    'only authenticated users may write wine_records and no client may write other public tables'
);

select ok(
    (select not public from storage.buckets where id = 'bottle-photos'),
    'the bottle photos bucket is private'
);

select is(
    (select file_size_limit from storage.buckets where id = 'bottle-photos'),
    (20 * 1024 * 1024)::bigint,
    'each bottle photo is limited to 20 MiB'
);

select set_eq(
    $$select unnest(allowed_mime_types) from storage.buckets where id = 'bottle-photos'$$,
    $$values ('image/jpeg'::text), ('image/png'), ('image/heic'), ('image/heif'), ('image/webp')$$,
    'the bucket accepts still camera and library formats'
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

select lives_ok(
    $$
        with country as (
            insert into public.countries (code, name) values ('ZZ', 'Fixture country') returning code
        ), region as (
            insert into public.regions (country_code, slug, name)
            select code, 'fixture-region', 'Fixture region' from country returning id
        ), producer as (
            insert into public.producers (slug, name) values ('fixture-producer', 'Fixture producer') returning id
        ), cuvee as (
            insert into public.wine_cuvees (producer_id, slug, name)
            select id, 'fixture-wine', 'Fixture wine' from producer
            returning id, producer_id, slug, name
        ), grape as (
            insert into public.grape_varieties (slug, name) values ('fixture-grape', 'Fixture grape')
        )
        insert into public.wines (cuvee_id, producer_id, region_id, slug, name)
        select cuvee.id, cuvee.producer_id, region.id, cuvee.slug, cuvee.name from cuvee cross join region
    $$,
    'a catalog can store an original name before a Japanese translation is available'
);

select throws_ok(
    $$insert into public.producers (slug, name, name_ja) values ('blank-name', chr(9) || chr(12288), '生産者')$$,
    '23514', null,
    'an original name cannot consist of tabs and full-width spaces'
);

select throws_ok(
    $$insert into public.producers (slug, name, name_ja) values ('blank-translation', 'Producer', '')$$,
    '23514', null,
    'a supplied Japanese translation cannot be empty'
);

select throws_ok(
    $$insert into public.badge_definitions (slug, name_ja, description_ja) values ('blank-badge', ' ', 'バッジ')$$,
    '23514', null,
    'a Japanese-only badge must have a display name'
);

select throws_ok(
    $$insert into public.wine_terms (slug, term, definition) values ('blank-term', '', '定義')$$,
    '23514', null,
    'a guide term cannot be empty'
);

select throws_ok(
    $$insert into public.wine_terms (slug, term, definition) values ('blank-definition', '用語', chr(12288))$$,
    '23514', null,
    'a guide definition cannot consist of full-width spaces'
);

select lives_ok(
    $$insert into public.sources (title, publisher) values ('Book one', 'Publisher'), ('Book two', 'Publisher')$$,
    'more than one offline source can have no URL'
);

select throws_ok(
    $$insert into public.sources (url, title, publisher) values (' ', 'Book', 'Publisher')$$,
    '23514', null,
    'a supplied source URL cannot be blank'
);

select throws_ok(
    $$
        insert into public.sources (url, title, publisher)
        values ('https://example.invalid/duplicate', 'One', 'Publisher'),
            ('https://example.invalid/duplicate', 'Two', 'Publisher')
    $$,
    '23505', null,
    'known source URLs remain unique'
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
    $$select url from public.sources
        where url = 'https://example.invalid/glossary'
           or publisher in ('Louis Jadot', 'Au Bon Climat')
        order by url$$,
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
