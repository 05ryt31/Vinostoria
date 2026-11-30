begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;
select plan(17);

insert into auth.users (id)
values ('c2600000-0000-4000-8000-000000000001'), ('c2600000-0000-4000-8000-000000000002');

create temporary table story_fixture as
select wine.id as wine_id, wine.cuvee_id, wine.vintage, source.source_id
from public.wines as wine
join public.wine_sources as source on source.wine_id = wine.id
where wine.slug = 'bourgogne-couvent-des-jacobins-rouge' and wine.vintage = 2021;
grant select on story_fixture to service_role, authenticated;

set local role service_role;

select lives_ok(
    $$insert into public.wine_stories (id, cuvee_id, wine_id)
      select 'c2600000-0000-4000-8000-000000000003', cuvee_id, wine_id from story_fixture$$,
    'the catalog writer can create a draft for the exact vintage'
);

select throws_ok(
    $$insert into public.wine_stories (cuvee_id, wine_id)
      select fixture.cuvee_id, other.id from story_fixture as fixture
      cross join public.wines as other where other.slug = 'santa-barbara-county-pinot-noir'$$,
    '23514', null, 'a story cannot attach an exact vintage from another cuvee'
);

select throws_ok(
    $$update public.wine_stories set published_at = now() where id = 'c2600000-0000-4000-8000-000000000003'$$,
    '23514', null, 'a story cannot be published without all four themes'
);

select throws_ok(
    $$insert into public.wine_story_cards (story_id, theme, body, source_id)
      select 'c2600000-0000-4000-8000-000000000003', 'glass', '本文', source_id from story_fixture$$,
    '23514', null, 'the glass theme requires a tasting focus'
);

insert into public.wine_story_cards (story_id, theme, body, discovery_number, discovery_text, tasting_focus, source_id)
select 'c2600000-0000-4000-8000-000000000003', card.theme, '本文', card.number, card.discovery, card.focus, source_id
from story_fixture
cross join (values
    ('grape', 1, '発見の例', null),
    ('land', 2, '発見の例', null),
    ('maker', 3, '発見の例', null),
    ('glass', null, null, '最初の一口に注目します。')
) as card(theme, number, discovery, focus);

select throws_ok(
    $$update public.wine_story_cards set discovery_number = 2
      where story_id = 'c2600000-0000-4000-8000-000000000003' and theme = 'grape'$$,
    '23505', null, 'two themes cannot share the same discovery number'
);

reset role;
set local role authenticated;
set local "request.jwt.claims" = '{"sub":"c2600000-0000-4000-8000-000000000001","role":"authenticated","is_anonymous":true}';

select is_empty(
    $$select id from public.wine_stories where id = 'c2600000-0000-4000-8000-000000000003'$$,
    'the signed-in guest cannot read the unpublished story'
);

select is_empty(
    $$select theme from public.wine_story_cards where story_id = 'c2600000-0000-4000-8000-000000000003'$$,
    'the signed-in guest cannot see cards from an unpublished story'
);

select throws_ok(
    $$update public.wine_story_cards set body = 'クライアントの変更'$$,
    '42501', null, 'the signed-in guest cannot author story cards'
);

reset role;
set local role service_role;

select lives_ok(
    $$update public.wine_stories set published_at = now() where id = 'c2600000-0000-4000-8000-000000000003'$$,
    'a four-card edition can be published'
);

select throws_ok(
    $$delete from public.wine_story_cards where story_id = 'c2600000-0000-4000-8000-000000000003'$$,
    '23514', null, 'published cards stay available for rereading'
);

select throws_ok(
    $$update public.wine_stories set published_at = null where id = 'c2600000-0000-4000-8000-000000000003'$$,
    '23514', null, 'published revisions cannot be unpublished in place'
);

select throws_ok(
    $$update public.wines set vintage = 2022 where id in (select wine_id from story_fixture)$$,
    '23503', null, 'an exact story keeps its vintage even before the first record links it'
);

reset role;
set local role anon;

select throws_ok(
    $$select * from public.wine_stories$$,
    '42501', null, 'an unauthenticated client cannot read the catalog stories'
);

reset role;
set local role authenticated;

select is(
    (select count(*)::integer
     from public.wine_story_cards as card
     join public.sources as source on source.id = card.source_id
     where card.story_id = 'c2600000-0000-4000-8000-000000000003' and source.publisher = 'Louis Jadot'),
    4, 'the authenticated guest sees all four cards with their sources'
);

select lives_ok(
    $$insert into public.wine_records (wine_id, cuvee_id, harvest_year, story_id, photo_path, stars, tasted_on)
      select wine_id, cuvee_id, vintage, 'c2600000-0000-4000-8000-000000000003',
          'c2600000-0000-4000-8000-000000000001/story.jpg', 4, date '2026-11-30'
      from story_fixture$$,
    'the owner can keep the published edition with the matching vintage'
);

select throws_ok(
    $$insert into public.wine_records (cuvee_id, harvest_year, story_id, photo_path, stars, tasted_on)
      select cuvee_id, 2022, 'c2600000-0000-4000-8000-000000000003',
          'c2600000-0000-4000-8000-000000000001/wrong-year.jpg', 4, date '2026-11-30'
      from story_fixture$$,
    '23514', null, 'a saved story for one vintage cannot be attached to a different year'
);

set local "request.jwt.claims" = '{"sub":"c2600000-0000-4000-8000-000000000002","role":"authenticated","is_anonymous":true}';

select is_empty(
    $$select story_id from public.wine_records where photo_path = 'c2600000-0000-4000-8000-000000000001/story.jpg'$$,
    'another guest cannot see the association through someone else’s record'
);

reset role;
select * from finish();
rollback;
