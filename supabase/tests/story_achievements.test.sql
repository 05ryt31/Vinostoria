begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;
select plan(11);

insert into auth.users (id) values
    ('ac180000-0000-4000-8000-000000000001'), ('ac180000-0000-4000-8000-000000000002');

insert into public.wine_stories (id, cuvee_id, wine_id)
select 'ac180000-0000-4000-8000-000000000011', wine.cuvee_id, wine.id
from public.wines as wine
where wine.slug = 'bourgogne-couvent-des-jacobins-rouge' and wine.vintage = 2021;

insert into public.wine_stories (id, cuvee_id)
select draft.id, cuvee.id
from public.wine_cuvees as cuvee
cross join (values
    ('ac180000-0000-4000-8000-000000000012'::uuid),
    ('ac180000-0000-4000-8000-000000000013'::uuid)
) as draft(id)
where cuvee.slug = 'bourgogne-couvent-des-jacobins-rouge';

insert into public.wine_story_cards (story_id, theme, body, discovery_number, discovery_text, tasting_focus, source_id)
select story.id, card.theme, '本文', card.number, card.discovery, card.focus,
    (select id from public.sources order by id limit 1)
from public.wine_stories as story
cross join (values
    ('grape', 1, '発見', null),
    ('land', null, null, null),
    ('maker', null, null, null),
    ('glass', null, null, '最初の一口に注目します。')
) as card(theme, number, discovery, focus)
where story.id in ('ac180000-0000-4000-8000-000000000011', 'ac180000-0000-4000-8000-000000000012');

update public.wine_stories set published_at = now()
where id in ('ac180000-0000-4000-8000-000000000011', 'ac180000-0000-4000-8000-000000000012');

select ok(not has_function_privilege('anon', 'public.complete_wine_story(uuid, smallint, uuid)', 'execute'),
    'the public cannot send story completion events without an auth owner');

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"ac180000-0000-4000-8000-000000000001","role":"authenticated","is_anonymous":true}';

select results_eq(
    $$select display_order from public.complete_wine_story('ac180000-0000-4000-8000-000000000011', 2021::smallint,
        'ac180000-0000-4000-8000-000000000021')$$,
    $$values (2::smallint)$$, 'completing a story can grant the first badge before recording a wine'
);

select results_eq(
    $$select display_order from public.complete_wine_story('ac180000-0000-4000-8000-000000000011', 2021::smallint,
        'ac180000-0000-4000-8000-000000000021')$$,
    $$values (2::smallint)$$, 'retrying the same request recovers the original awarded badge'
);

select is_empty(
    $$select display_order from public.complete_wine_story('ac180000-0000-4000-8000-000000000012', 2021::smallint,
        'ac180000-0000-4000-8000-000000000022')$$,
    'reading a different edition for the same cuvee and year does not award twice'
);

select throws_ok(
    $$select * from public.complete_wine_story('ac180000-0000-4000-8000-000000000011', 2020::smallint,
        'ac180000-0000-4000-8000-000000000022')$$,
    '22023', null, 'a vintage-specific edition cannot be counted as another year'
);

select throws_ok(
    $$select * from public.complete_wine_story('ac180000-0000-4000-8000-000000000013', 2023::smallint,
        'ac180000-0000-4000-8000-000000000022')$$,
    '22023', null, 'a draft is ineligible'
);

select is_empty(
    $$select display_order from public.complete_wine_story('ac180000-0000-4000-8000-000000000012', (-1)::smallint,
        'ac180000-0000-4000-8000-000000000022')$$, 'an unknown year does not qualify for another award'
);

select results_eq(
    $$select earned.display_order
      from generate_series(2017, 2020) as vintage(year)
      cross join lateral public.complete_wine_story('ac180000-0000-4000-8000-000000000012', vintage.year::smallint,
        format('ac180000-0000-4000-8000-00000000%s', vintage.year)::uuid) as earned$$,
    $$values (16::smallint)$$, 'confirmed separate vintages of the same cuvee count toward five'
);

select results_eq(
    $$select earned.display_order
      from generate_series(2012, 2016) as vintage(year)
      cross join lateral public.complete_wine_story('ac180000-0000-4000-8000-000000000012', vintage.year::smallint,
        format('ac180000-0000-4000-8000-00000000%s', vintage.year)::uuid) as earned$$,
    $$values (18::smallint)$$, 'the tenth distinct reading earns the final story badge'
);

select throws_ok(
    $$select * from vinostoria_private.user_story_reads$$,
    '42501', null, 'clients cannot read or write the event storage'
);

set local "request.jwt.claims" = '{"sub":"ac180000-0000-4000-8000-000000000002","role":"authenticated"}';
select is((select count(*) from public.user_badges), 0::bigint, 'other users cannot read the reader’s badges');

select * from finish();
rollback;
