begin;

set local search_path = public, extensions;
select plan(10);

set local role anon;

select results_eq(
    $$select slug from public.wine_terms where slug in ('terroir', 'vintage') order by slug$$,
    $$values ('terroir'::text), ('vintage'::text)$$,
    'Signed-out visitors read all starter terms'
);
select ok(
    (select definition like '%ぶどうの育て方%' from public.wine_terms where slug = 'terroir'),
    'The glossary explains terroir in plain language'
);
select is(
    (select sources.publisher from public.wine_terms join public.sources
        on sources.id = wine_terms.source_id where wine_terms.slug = 'vintage'),
    'Bureau Interprofessionnel des Vins de Bourgogne',
    'A user without a session can read the glossary source'
);
select throws_ok(
    $$select public.install_initial_wine_terms()$$,
    '42501',
    'permission denied for function install_initial_wine_terms',
    'A user without a session cannot invoke the installer'
);

set local role authenticated;

select throws_ok(
    $$select public.install_initial_wine_terms()$$,
    '42501',
    'permission denied for function install_initial_wine_terms',
    'A user with a session cannot invoke the installer'
);

set local role service_role;

delete from public.wine_terms where slug in ('terroir', 'vintage');
select is(public.install_initial_wine_terms(), 2::bigint, 'The installer publishes two starter terms');
select is(public.install_initial_wine_terms(), 0::bigint, 'Reinstalling does not create duplicates');

update public.wine_terms set source_id = null where slug = 'vintage';
select is(public.install_initial_wine_terms(), 1::bigint, 'The installer cites the matching Phase 1 term');
select ok((select source_id is not null from public.wine_terms where slug = 'vintage'),
    'The existing definition gains its source');

update public.wine_terms set definition = '編集済みの説明', source_id = null where slug = 'vintage';
select public.install_initial_wine_terms();
select is(
    (select definition from public.wine_terms where slug = 'vintage'),
    '編集済みの説明',
    'Reinstalling preserves an edited definition'
);

reset role;
select * from finish();
rollback;
