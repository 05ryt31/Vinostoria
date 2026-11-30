begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;

select plan(13);

insert into auth.users (id)
values ('a1000000-0000-4000-8000-000000000001'), ('b1000000-0000-4000-8000-000000000002');

set local role anon;
set local "request.jwt.claims" = '{"role":"anon"}';

select throws_ok(
    $$select count(*) from public.scan_attempts$$,
    '42501', null,
    'unauthenticated visitors cannot read scan attempts'
);

select throws_ok(
    $$
        insert into public.scan_attempts (user_id, attempt_id)
        values ('a1000000-0000-4000-8000-000000000001', 'c0000000-0000-4000-8000-000000000001')
    $$,
    '42501', null,
    'unauthenticated visitors cannot record scan attempts'
);

reset role;
set local role authenticated;
set local "request.jwt.claims" = '{"sub":"a1000000-0000-4000-8000-000000000001","role":"authenticated","is_anonymous":true}';

select throws_ok(
    $$select count(*) from public.scan_attempts where user_id = auth.uid()$$,
    '42501', null,
    'an authenticated guest cannot read even their own scan attempts'
);

select throws_ok(
    $$
        insert into public.scan_attempts (user_id, attempt_id)
        values (auth.uid(), 'c0000000-0000-4000-8000-000000000001')
    $$,
    '42501', null,
    'an authenticated guest cannot record their own scan attempts'
);

reset role;
set local role service_role;

select lives_ok(
    $$
        insert into public.scan_attempts (user_id, attempt_id)
        values ('a1000000-0000-4000-8000-000000000001', 'c0000000-0000-4000-8000-000000000001'),
            ('b1000000-0000-4000-8000-000000000002', 'c0000000-0000-4000-8000-000000000001')
        on conflict (user_id, attempt_id) do nothing
    $$,
    'trusted service records accepted scans for verified users'
);

select lives_ok(
    $$
        insert into public.scan_attempts (user_id, attempt_id)
        values ('a1000000-0000-4000-8000-000000000001', 'c0000000-0000-4000-8000-000000000001')
        on conflict (user_id, attempt_id) do nothing
    $$,
    'retrying the same attempt for the same user succeeds'
);

select results_eq(
    $$
        select user_id, count(*) from public.scan_attempts
        where user_id in ('a1000000-0000-4000-8000-000000000001', 'b1000000-0000-4000-8000-000000000002')
        group by user_id order by user_id
    $$,
    $$
        values ('a1000000-0000-4000-8000-000000000001'::uuid, 1::bigint),
            ('b1000000-0000-4000-8000-000000000002'::uuid, 1::bigint)
    $$,
    'attempt IDs deduplicate per user and keep counts separate'
);

select is(
    (select created_at from public.scan_attempts where user_id = 'a1000000-0000-4000-8000-000000000001'),
    transaction_timestamp(),
    'the database assigns the scan timestamp'
);

select throws_ok(
    $$
        insert into public.scan_attempts (user_id, attempt_id, created_at)
        values ('a1000000-0000-4000-8000-000000000001', 'c0000000-0000-4000-8000-000000000002', now())
    $$,
    '42501', null,
    'trusted service cannot supply its own scan timestamp'
);

select throws_ok(
    $$
        insert into public.scan_attempts (user_id, attempt_id)
        values ('f0000000-0000-4000-8000-000000000001', 'c0000000-0000-4000-8000-000000000002')
    $$,
    '23503', null,
    'an accepted attempt must belong to an existing auth user'
);

select throws_ok(
    $$update public.scan_attempts set created_at = now()$$,
    '42501', null,
    'trusted service cannot edit recorded attempts'
);

select throws_ok(
    $$delete from public.scan_attempts$$,
    '42501', null,
    'trusted service cannot delete recorded attempts'
);

reset role;
delete from auth.users where id = 'a1000000-0000-4000-8000-000000000001';

select results_eq(
    $$
        select user_id from public.scan_attempts
        where user_id in ('a1000000-0000-4000-8000-000000000001', 'b1000000-0000-4000-8000-000000000002')
        order by user_id
    $$,
    $$values ('b1000000-0000-4000-8000-000000000002'::uuid)$$,
    'deleting an auth user removes only that user’s attempts'
);

select * from finish();
rollback;
