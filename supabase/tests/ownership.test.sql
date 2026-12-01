begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;

select plan(35);

insert into auth.users (id)
values ('a0000000-0000-4000-8000-000000000001'), ('b0000000-0000-4000-8000-000000000002');

set local role service_role;

select lives_ok(
    $$insert into public.badge_definitions (slug, name_ja, description_ja) values ('test-badge', 'テスト', '確認用')$$,
    'trusted service can write catalog definitions'
);

insert into public.user_badges (user_id, badge_id)
select guest.id, badge.id
from (values ('a0000000-0000-4000-8000-000000000001'::uuid), ('b0000000-0000-4000-8000-000000000002'::uuid)) as guest(id)
join public.badge_definitions as badge on badge.slug = 'test-badge';

insert into public.user_grape_discoveries (user_id, grape_id)
select guest.id, grape.id
from (values ('a0000000-0000-4000-8000-000000000001'::uuid), ('b0000000-0000-4000-8000-000000000002'::uuid)) as guest(id)
join public.grape_varieties as grape on grape.slug = 'pinot-noir';

reset role;
set local role authenticated;
set local "request.jwt.claims" = '{"sub":"a0000000-0000-4000-8000-000000000001","role":"authenticated","is_anonymous":true}';

select is((select count(*)::integer from public.wines), 2, 'an authenticated guest can read the seeded wine catalog');

select results_eq(
    $$select user_id from public.user_grape_discoveries$$,
    $$values ('a0000000-0000-4000-8000-000000000001'::uuid)$$,
    'only the current user can see their grape discoveries'
);

select results_eq(
    $$select user_id from public.user_badges$$,
    $$values ('a0000000-0000-4000-8000-000000000001'::uuid)$$,
    'only the current user can see their earned badges'
);

select throws_ok(
    $$insert into public.producers (slug, name, name_ja) values ('client-write', 'Test', 'テスト')$$,
    '42501', null,
    'authenticated clients cannot write master data'
);

select throws_ok(
    $$delete from public.user_badges where user_id = auth.uid()$$,
    '42501', null,
    'authenticated clients cannot change their own badge awards'
);

select throws_ok(
    $$delete from public.user_grape_discoveries where user_id = auth.uid()$$,
    '42501', null,
    'authenticated clients cannot change their own grape discoveries'
);

select lives_ok(
    $$
        insert into public.wine_records (cuvee_id, wine_id, harvest_year, photo_path, stars, tasted_on)
        select cuvee_id, id, vintage, 'a0000000-0000-4000-8000-000000000001/catalog.jpg', 5, date '2026-11-28'
        from public.wines where slug = 'bourgogne-couvent-des-jacobins-rouge'
    $$,
    'an authenticated guest can save their own identified wine with a star rating and no optional inputs'
);

select ok(
    (select user_id = auth.uid() and body_weight is null and mouthfeel is null and acidity is null and note is null
        from public.wine_records where photo_path = 'a0000000-0000-4000-8000-000000000001/catalog.jpg'),
    'ownership defaults to the current user and omitted tasting inputs remain null'
);

select lives_ok(
    $$
        insert into public.wine_records (manual_wine_name, manual_producer_name, photo_path, stars, tasted_on)
        values ('Bottle from the scan', 'Test producer', 'a0000000-0000-4000-8000-000000000001/manual.jpg', 4, date '2026-11-28')
    $$,
    'a manually identified wine can be recorded without a vintage or master row'
);

select throws_ok(
    $$
        insert into public.wine_records (manual_wine_name, manual_producer_name, photo_path, stars, tasted_on)
        values (chr(9) || chr(12288), 'Test producer', 'a0000000-0000-4000-8000-000000000001/no-name.jpg', 3, date '2026-11-28')
    $$,
    '23514', null,
    'a manual wine name cannot consist of tabs and full-width spaces'
);

select throws_ok(
    $$
        insert into public.wine_records (manual_wine_name, manual_producer_name, photo_path, stars)
        values ('Bottle from the scan', 'Test producer', 'a0000000-0000-4000-8000-000000000001/no-date.jpg', 4)
    $$,
    '23502', null,
    'the client must send the local drinking date'
);

select throws_ok(
    $$update public.wine_records set manual_wine_name = 'Extra name' where wine_id is not null$$,
    '23514', null,
    'an identified wine cannot mix catalog and manual identity'
);

select throws_ok(
    $$update public.wine_records set stars = null where wine_id is not null$$,
    '23502', null,
    'star rating is required'
);

select throws_ok(
    $$update public.wine_records set stars = 6 where wine_id is not null$$,
    '23514', null,
    'star rating is restricted to one through five'
);

select throws_ok(
    $$update public.wine_records set body_weight = 1.1 where wine_id is not null$$,
    '23514', null,
    'optional slider values must be between zero and one'
);

select throws_ok(
    $$update public.wine_records set note = 'first line' || chr(10) || 'second line' where wine_id is not null$$,
    '23514', null,
    'optional notes fit on one line'
);

select throws_ok(
    $$update public.wine_records set note = 'first line' || chr(8232) || 'second line' where wine_id is not null$$,
    '23514', null,
    'optional notes reject Unicode line separators'
);

select lives_ok(
    $$update public.wine_records set note = repeat('あ', 140) where wine_id is not null$$,
    'an optional note accepts 140 Japanese characters'
);

select throws_ok(
    $$update public.wine_records set note = repeat('あ', 141) where wine_id is not null$$,
    '23514', null,
    'an optional note cannot exceed 140 characters'
);

select throws_ok(
    $$update public.wine_records set photo_path = 'b0000000-0000-4000-8000-000000000002/other.jpg' where wine_id is not null$$,
    '23514', null,
    'a record cannot reference another user’s photo namespace'
);

select throws_ok(
    $$
        insert into public.wine_records (user_id, manual_wine_name, manual_producer_name, photo_path, stars, tasted_on)
        values ('b0000000-0000-4000-8000-000000000002', 'New bottle', 'Test producer',
            'b0000000-0000-4000-8000-000000000002/other.jpg', 3, date '2026-11-28')
    $$,
    '42501', null,
    'a client cannot insert a record for another owner'
);

select throws_ok(
    $$update public.wine_records set user_id = 'b0000000-0000-4000-8000-000000000002',
        photo_path = 'b0000000-0000-4000-8000-000000000002/other.jpg' where wine_id is not null$$,
    '42501', null,
    'a client cannot give their record to another owner'
);

select lives_ok(
    $$insert into storage.objects (bucket_id, name) values ('bottle-photos', 'a0000000-0000-4000-8000-000000000001/catalog.jpg')$$,
    'an authenticated user can create their own bottle photo'
);

select is((select count(*)::integer from storage.objects where bucket_id = 'bottle-photos'), 1, 'the owner can read their bottle photo');

select throws_ok(
    $$insert into storage.objects (bucket_id, name) values ('bottle-photos', 'b0000000-0000-4000-8000-000000000002/other.jpg')$$,
    '42501', null,
    'the storage policy rejects uploads into another user’s namespace'
);

select throws_ok(
    $$update storage.objects set name = 'b0000000-0000-4000-8000-000000000002/other.jpg' where bucket_id = 'bottle-photos'$$,
    '42501', null,
    'the storage policy rejects moves into another user’s namespace'
);

reset role;
set local role anon;
set local "request.jwt.claims" = '{"role":"anon"}';

select throws_ok(
    $$select id from public.wine_records$$,
    '42501', null,
    'unauthenticated visitors cannot read records'
);

reset role;
set local role authenticated;
set local "request.jwt.claims" = '{"sub":"b0000000-0000-4000-8000-000000000002","role":"authenticated","is_anonymous":false}';

select is((select count(*)::integer from public.wine_records), 0, 'a different user cannot see the first user’s records');
select is((select count(*)::integer from storage.objects where bucket_id = 'bottle-photos'), 0, 'a different user cannot see the first user’s bottle photos');

update public.wine_records set stars = 1;
delete from public.wine_records;
delete from storage.objects where bucket_id = 'bottle-photos';

set local "request.jwt.claims" = '{"sub":"a0000000-0000-4000-8000-000000000001","role":"authenticated","is_anonymous":true}';

select is((select stars from public.wine_records where wine_id is not null), 5::smallint, 'a different user cannot change or delete the first user’s record');
select is((select count(*)::integer from storage.objects where bucket_id = 'bottle-photos'), 1, 'a different user cannot delete the first user’s bottle photo');

update public.wine_records set stars = 4, body_weight = 0.25 where wine_id is not null;

select is((select stars from public.wine_records where wine_id is not null), 4::smallint, 'the owner can update their record');

delete from public.wine_records where wine_id is not null;
delete from storage.objects where bucket_id = 'bottle-photos';

select is((select count(*)::integer from public.wine_records where wine_id is not null), 0, 'the owner can delete their record');
select is((select count(*)::integer from storage.objects where bucket_id = 'bottle-photos'), 0, 'the owner can delete their bottle photo');

reset role;
select * from finish();
rollback;
