begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;
select plan(16);

select set_config('test.lwin_references', '{
    "countries":[{"code":"NZ","name":"New Zealand","name_ja":"ニュージーランド"}],
    "regions":[{"country_code":"NZ","slug":"marlborough","name":"Marlborough","name_ja":"マールボロ"}],
    "grapes":[{"slug":"sauvignon-blanc","name":"Sauvignon Blanc","name_ja":"ソーヴィニヨン・ブラン"}]
}', true);
select set_config('test.lwin_entry', '{
    "country":"NZ","region":"marlborough","grape":"sauvignon-blanc","style":"white",
    "producerSlug":"lwin-estate","producer":"Example Estate","slug":"harbour-block","name":"Harbour Block",
    "cuveeProfile":{"country":"NZ","region":"marlborough","grapes":["sauvignon-blanc"],"style":"white",
        "source":{"url":"https://example.com/harbour","title":"Harbour Block","publisher":"Example Estate"}},
    "lwin":{"id":"1234567","snapshotDate":"2026-12-02"}
}', true);

select has_table('vinostoria_private', 'wine_cuvee_lwin_links', 'LWIN links are stored against cuvées');
select ok(not has_function_privilege('authenticated', 'public.install_expanded_wine_catalog(jsonb, jsonb)', 'EXECUTE'),
    'authenticated users cannot write through the importer');
select ok(not has_table_privilege('authenticated', 'vinostoria_private.wine_cuvee_lwin_links', 'SELECT'),
    'LWIN links cannot be read by signed-in app clients');

set local role service_role;

select is(public.install_expanded_wine_catalog(
    current_setting('test.lwin_references')::jsonb, jsonb_build_array(current_setting('test.lwin_entry')::jsonb)
), 0, 'service role can install a sourced cuvée and its LWIN link together');
select is(public.install_expanded_wine_catalog(
    current_setting('test.lwin_references')::jsonb, jsonb_build_array(current_setting('test.lwin_entry')::jsonb)
), 0, 'retrying the same import is safe');
select is(public.install_expanded_wine_catalog(
    current_setting('test.lwin_references')::jsonb, jsonb_build_array(current_setting('test.lwin_entry')::jsonb - 'lwin')
), 0, 'older payloads without LWIN still import');

select throws_ok(
    $$select public.install_expanded_wine_catalog(current_setting('test.lwin_references')::jsonb,
        jsonb_build_array(jsonb_set(current_setting('test.lwin_entry')::jsonb, '{lwin,id}', '"12345672026"')))$$,
    '22023', 'LWIN requires a seven-digit identifier and ISO snapshot date',
    'a vintage-level identifier is rejected');
select throws_ok(
    $$select public.install_expanded_wine_catalog(current_setting('test.lwin_references')::jsonb,
        jsonb_build_array(current_setting('test.lwin_entry')::jsonb || '{"lwin":null}'))$$,
    '22023', 'LWIN requires a seven-digit identifier and ISO snapshot date',
    'an explicit null LWIN is rejected');
select throws_ok(
    $$select public.install_expanded_wine_catalog(current_setting('test.lwin_references')::jsonb,
        jsonb_build_array(current_setting('test.lwin_entry')::jsonb || '{"slug":"other-block","name":"Other Block"}'))$$,
    '23505', 'LWIN identifier is already linked to a different cuvée',
    'one LWIN cannot belong to two distinct cuvées');
select throws_ok(
    $$select public.install_expanded_wine_catalog(current_setting('test.lwin_references')::jsonb,
        jsonb_build_array(jsonb_set(current_setting('test.lwin_entry')::jsonb, '{lwin,id}', '"2345678"')))$$,
    '23505', 'LWIN link conflicts with the previously verified cuvée',
    'an import cannot replace a previously verified cuvée link');
select throws_ok(
    $$select public.install_expanded_wine_catalog(current_setting('test.lwin_references')::jsonb,
        jsonb_build_array(
            current_setting('test.lwin_entry')::jsonb || '{"slug":"invalid-batch","vintage":2023}',
            jsonb_set(current_setting('test.lwin_entry')::jsonb || '{"slug":"invalid-batch","vintage":2024}',
                '{lwin,id}', '"2345678"')
        ))$$,
    '23505', 'LWIN batch assigns multiple identifiers to one cuvée',
    'conflicting identifiers for separate vintages of a new cuvée fail with a stable error');
select throws_ok(
    $$select public.install_expanded_wine_catalog(current_setting('test.lwin_references')::jsonb,
        jsonb_build_array(
            jsonb_set(current_setting('test.lwin_entry')::jsonb || '{"vintage":2023}', '{lwin,id}', '"2345678"'),
            current_setting('test.lwin_entry')::jsonb || '{"vintage":2024}'
        ))$$,
    '23505', 'LWIN batch assigns multiple identifiers to one cuvée',
    'reversing the identifiers on a linked cuvée yields the same batch error');
select is(public.install_expanded_wine_catalog(
    current_setting('test.lwin_references')::jsonb,
    jsonb_build_array(
        current_setting('test.lwin_entry')::jsonb || '{"vintage":2024}',
        jsonb_set(current_setting('test.lwin_entry')::jsonb || '{"vintage":2025}', '{lwin,snapshotDate}', '"2026-12-03"')
    )
), 0, 'two vintage entries can share their cuvée link and update its snapshot');

reset role;

select results_eq(
    $$select c.slug, l.lwin7, l.snapshot_date
      from vinostoria_private.wine_cuvee_lwin_links l join public.wine_cuvees c on c.id = l.wine_cuvee_id$$,
    $$values ('harbour-block'::text, '1234567'::text, date '2026-12-03')$$,
    'exactly one link remains attached to the cuvée after reimports and conflicts');
select is_empty($$select 1 from public.wine_cuvees where slug = 'other-block'$$,
    'a conflicting import rolls back its new catalogue entry');

select is_empty(
    $$select 1 from public.wine_cuvees where slug = 'invalid-batch'$$,
    'a conflicting batch does not create its cuvée');

select * from finish();
rollback;
