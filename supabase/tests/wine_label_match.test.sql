begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;

select plan(19);

insert into public.countries (code, name) values ('ZZ', 'Label fixture country');
insert into public.regions (id, country_code, slug, name)
values ('b1050000-0000-4000-8000-000000000001', 'ZZ', 'label-match-fixture', 'Label fixture region');
insert into public.producers (id, slug, name, name_ja)
values ('b1050000-0000-4000-8000-000000000002', 'label-match-fixture', 'Domaine des Amandières', 'ドメーヌ・デ・ザマンディエール');

with fixture (id, slug, name, name_ja, vintage) as (
    values
        ('b1050000-0000-4000-8000-000000000010', 'amandes', 'Cuvée des Amandes', 'キュヴェ・デ・ザマンド', 2021),
        ('b1050000-0000-4000-8000-000000000011', 'amandes', 'Cuvée des Amandes', null, 2020),
        ('b1050000-0000-4000-8000-000000000012', 'orme', 'Clos d''Orme', null, 2022),
        ('b1050000-0000-4000-8000-000000000013', 'rives', 'Les Rives', null, 2023),
        ('b1050000-0000-4000-8000-000000000014', 'terrasses', 'Les Terrasses', null, null)
), cuvees as (
    insert into public.wine_cuvees (producer_id, slug, name, name_ja)
    select distinct on (slug) 'b1050000-0000-4000-8000-000000000002', slug, name, name_ja
    from fixture order by slug, vintage desc nulls last
    returning id, producer_id, slug
)
insert into public.wines (id, cuvee_id, producer_id, region_id, slug, name, name_ja, vintage)
select fixture.id::uuid, cuvees.id, cuvees.producer_id, 'b1050000-0000-4000-8000-000000000001',
    fixture.slug, fixture.name, fixture.name_ja, fixture.vintage
from fixture join cuvees using (slug);

select ok(
    (select not prosecdef from pg_catalog.pg_proc where oid = 'public.match_wine_label(text[],smallint)'::regprocedure),
    'matching reads the catalogue using the caller role and its RLS policies'
);

set local role anon;
set local "request.jwt.claims" = '{"role":"anon"}';
select throws_ok(
    $$select * from public.match_wine_label(array['Domaine des Amandieres'], 2021::smallint)$$,
    '42501', null,
    'visitors without a session cannot execute matching'
);

reset role;
set local role authenticated;
set local "request.jwt.claims" = '{"sub":"b1050000-0000-4000-8000-000000000020","role":"authenticated","is_anonymous":true}';

select results_eq(
    $$select producer, wine_name, vintage, region, is_exact
        from public.match_wine_label(array['ＤＯＭＡＩＮＥ DES', 'AMANDIERES', 'CUVÉE DES', 'AMANDES!'], 2021::smallint)
        limit 1$$,
    $$values ('ドメーヌ・デ・ザマンディエール', 'キュヴェ・デ・ザマンド', 2021::smallint, 'Label fixture region', true)$$,
    'an authenticated guest gets a unique full match across OCR lines with punctuation, accent, width and case variation'
);

select is(
    (select count(*) from public.match_wine_label(array['ﾄﾞﾒｰﾇ･ﾃﾞ･ｻﾞﾏﾝﾃﾞｨｴｰﾙ', 'キュヴェ デ ザマンド'], 2021::smallint) where is_exact),
    1::bigint,
    'Japanese catalogue names match after width and punctuation normalization'
);

select results_eq(
    $$select wine_name, vintage, is_exact
        from public.match_wine_label(array['Domaine des Amandières', 'Cuvée des Amandes']) limit 2$$,
    $$values ('キュヴェ・デ・ザマンド', 2021::smallint, false), ('Cuvée des Amandes', 2020::smallint, false)$$,
    'missing vintage gives ranked name matches and falls back to the original name when translation is missing'
);

select is(
    (select count(*) from public.match_wine_label(array['Domaine des Amandières', 'Cuvée des Amandes'], 2099::smallint) where is_exact),
    0::bigint,
    'a differing vintage cannot be an exact match'
);

select is(
    (select count(*) from public.match_wine_label(array['Domaine des Amandières'], 2021::smallint) where is_exact),
    0::bigint,
    'a producer and vintage alone cannot be an exact match'
);

select results_eq(
    $$select vintage from public.match_wine_label(array['Domaine des Amandières'], 2021::smallint)$$,
    $$values (2021::smallint), (2023::smallint), (2022::smallint)$$,
    'producer candidates prioritize the observed vintage and are capped at three with a stable order'
);

select is(
    (select count(*) from public.match_wine_label(array['Cuvée des Amandes'], 2021::smallint) where not is_exact),
    2::bigint,
    'a title without its producer yields candidates only'
);

select is_empty(
    $$select * from public.match_wine_label(array['Domaine des Amandièress', 'Cuvée des AmandesExtra'], 2021::smallint)$$,
    'name fragments inside longer tokens do not match'
);

select results_eq(
    $$select id, is_exact from public.match_wine_label(array['Domaine des Amandières', 'Cuvée des Amandes Réserve'], 2021::smallint)
        where vintage = 2021$$,
    $$values ('b1050000-0000-4000-8000-000000000010'::uuid, false)$$,
    'a title with an unregistered suffix on the same OCR line yields the base candidate without auto-selecting it'
);

select results_eq(
    $$select id, is_exact from public.match_wine_label(array['Domaine des Amandières Sélection', 'Cuvée des Amandes'], 2021::smallint)
        where vintage = 2021$$,
    $$values ('b1050000-0000-4000-8000-000000000010'::uuid, false)$$,
    'a producer with an unregistered suffix on the same OCR line yields the base candidate without auto-selecting it'
);

select is_empty(
    $$select * from public.match_wine_label(array['別のボトル', '750 ml', '12.5%'], 2021::smallint)$$,
    'unrelated OCR produces no catalogue candidates'
);

select is_empty(
    $$select * from public.match_wine_label(array[null, '　 ', '...'])
        union all select * from public.match_wine_label(array[]::text[])
        union all select * from public.match_wine_label(null)$$,
    'blank, empty and missing input return no catalogue candidates'
);

select is_empty(
    $$select * from public.match_wine_label(array_fill('Domaine des Amandières'::text, array[33]))
        union all select * from public.match_wine_label(array[['Domaine des Amandières'], ['Cuvée des Amandes']])$$,
    'oversized and multidimensional line arrays are rejected'
);

select is_empty(
    $$select * from public.match_wine_label(array['Domaine des Amandières', repeat('a', 161)])
        union all select * from public.match_wine_label(array['Domaine des Amandières', repeat('🍇', 121)])$$,
    'individual lines must fit both the character and byte bounds'
);

select is_empty(
    $$select * from public.match_wine_label(array['Domaine des Amandières'], 1799::smallint)
        union all select * from public.match_wine_label(array['Domaine des Amandières'], 2100::smallint)$$,
    'vintages outside the OCR contract are rejected'
);

reset role;

with cuvee as (
    insert into public.wine_cuvees (producer_id, slug, name)
    values ('b1050000-0000-4000-8000-000000000002', 'amandes-reserve', 'Cuvée des Amandes Réserve')
    returning id, producer_id, slug, name
)
insert into public.wines (cuvee_id, producer_id, region_id, slug, name, vintage)
select id, producer_id, 'b1050000-0000-4000-8000-000000000001', slug, name, 2021
from cuvee;

set local role authenticated;

select results_eq(
    $$select vintage, is_exact from public.match_wine_label(array['Domaine des Amandières', 'Cuvée des Amandes Réserve'], 2021::smallint)$$,
    $$values (2021::smallint, false), (2021::smallint, false), (2020::smallint, false)$$,
    'multiple whole catalogue name phrases for one vintage are never auto-selected'
);

reset role;

select ok(
    not has_function_privilege('service_role', 'public.match_wine_label(text[],smallint)', 'execute'),
    'RPC execution is limited to the intended authenticated client role'
);

select * from finish();
rollback;
