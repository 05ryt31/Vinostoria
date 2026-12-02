begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;
select plan(14);

insert into auth.users (id) values
    ('ac180000-0000-4000-8000-000000000001'), ('ac180000-0000-4000-8000-000000000002'),
    ('ac180000-0000-4000-8000-000000000003');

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

insert into public.wine_cuvees (id, producer_id, slug, name, name_ja)
select format('ac180000-0000-4000-8000-%s', lpad((200 + n)::text, 12, '0'))::uuid,
    producer.id, 'story-test-' || n, 'Story test ' || n, '読了テスト ' || n
from public.producers as producer cross join generate_series(1, 9) as sample(n)
where producer.slug = 'louis-jadot';

insert into public.wine_stories (id, cuvee_id)
select format('ac180000-0000-4000-8000-%s', lpad((100 + n)::text, 12, '0'))::uuid, cuvee.id
from public.wine_cuvees as cuvee join generate_series(1, 9) as sample(n) on cuvee.slug = 'story-test-' || n;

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
where story.id in ('ac180000-0000-4000-8000-000000000011', 'ac180000-0000-4000-8000-000000000012')
    or story.cuvee_id in (select id from public.wine_cuvees where slug like 'story-test-%');

update public.wine_stories set published_at = now()
where id in ('ac180000-0000-4000-8000-000000000011', 'ac180000-0000-4000-8000-000000000012')
    or cuvee_id in (select id from public.wine_cuvees where slug like 'story-test-%');

insert into vinostoria_private.user_story_reads (user_id, cuvee_id, vintage_key, story_id, request_id)
select 'ac180000-0000-4000-8000-000000000003', story.cuvee_id, year, story.id,
    format('ac180000-0000-4000-8000-00000000%s', year)::uuid
from public.wine_stories as story cross join generate_series(2017, 2021) as vintage(year)
where story.id = 'ac180000-0000-4000-8000-000000000012';

select ok(not has_function_privilege('anon', 'public.complete_wine_story(uuid, smallint, uuid)', 'execute'),
    'the public cannot send story completion events without an auth owner');

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"ac180000-0000-4000-8000-000000000001","role":"authenticated","is_anonymous":true}';

select results_eq(
    $$select display_order, name_ja, description_ja, tier
      from public.complete_wine_story('ac180000-0000-4000-8000-000000000011', 2021::smallint,
        'ac180000-0000-4000-8000-000000000021')$$,
    $$values (2::smallint, '物語のはじまり'::text, '初めてワインの4つのストーリーをすべて読み終える'::text, 'standard'::text)$$,
    'story completion returns the first badge and tier along with its existing fields'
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

select is_empty(
    $$select earned.display_order
      from generate_series(2012, 2020) as vintage(year)
      cross join lateral public.complete_wine_story('ac180000-0000-4000-8000-000000000012', vintage.year::smallint,
        format('ac180000-0000-4000-8000-00000000%s', vintage.year)::uuid) as earned$$,
    'different vintage selections for the same cuvee do not unlock multi-wine badges'
);

select results_eq(
    $$select earned.display_order
      from generate_series(1, 4) as sample(n)
      cross join lateral public.complete_wine_story(
        format('ac180000-0000-4000-8000-%s', lpad((100 + n)::text, 12, '0'))::uuid, (-1)::smallint,
        format('ac180000-0000-4000-8000-%s', lpad((300 + n)::text, 12, '0'))::uuid) as earned$$,
    $$values (16::smallint)$$, 'five distinct cuvees qualify, including shared editions without a vintage'
);

select results_eq(
    $$select earned.display_order, earned.tier
      from generate_series(5, 9) as sample(n)
      cross join lateral public.complete_wine_story(
        format('ac180000-0000-4000-8000-%s', lpad((100 + n)::text, 12, '0'))::uuid, 2023::smallint,
        format('ac180000-0000-4000-8000-%s', lpad((300 + n)::text, 12, '0'))::uuid) as earned$$,
    $$values (18::smallint, 'advanced'::text)$$, 'the tenth distinct cuvee earns the final story badge with its tier'
);

select throws_ok(
    $$select * from vinostoria_private.user_story_reads$$,
    '42501', null, 'clients cannot read or write the event storage'
);

set local "request.jwt.claims" = '{"sub":"ac180000-0000-4000-8000-000000000002","role":"authenticated"}';
select is((select count(*) from public.user_badges), 0::bigint, 'other users cannot read the reader’s badges');

select results_eq(
    $$select display_order from public.complete_wine_story('ac180000-0000-4000-8000-000000000011', 2021::smallint,
        'ac180000-0000-4000-8000-000000000021')$$,
    $$values (2::smallint)$$, 'a confirmed destination account can record the same completion independently'
);

set local "request.jwt.claims" = '{"sub":"ac180000-0000-4000-8000-000000000003","role":"authenticated"}';
select is_empty(
    $$select display_order from public.complete_wine_story('ac180000-0000-4000-8000-000000000101', 2021::smallint,
        'ac180000-0000-4000-8000-000000000301') where display_order in (16, 18)$$,
    'historical rows for multiple vintage selections still count as one cuvee'
);

select * from finish();
rollback;
