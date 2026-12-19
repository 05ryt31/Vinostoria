begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;

select plan(9);

insert into auth.users (id)
values ('ad000000-0000-4000-8000-000000000001'), ('ad000000-0000-4000-8000-000000000002');

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"ad000000-0000-4000-8000-000000000001","role":"authenticated","is_anonymous":false}';

select lives_ok(
    $$insert into storage.objects (bucket_id, name, owner_id)
      values ('bottle-photos', 'ad000000-0000-4000-8000-000000000001/before.jpg', auth.uid()::text)$$,
    'an owner can upload a bottle photo before deletion starts'
);

select throws_ok(
    $$select public.begin_account_deletion(auth.uid(), 'skipped')$$,
    '42501', null,
    'clients cannot start a deletion directly'
);

reset role;
set local role service_role;
select lives_ok(
    $$select public.begin_account_deletion('ad000000-0000-4000-8000-000000000001', 'revoked')$$,
    'the deletion service records the start of a deletion'
);
select public.begin_account_deletion('ad000000-0000-4000-8000-000000000001', 'skipped');

reset role;
select is(
    (select apple_revocation from vinostoria_private.account_deletions
     where user_id = 'ad000000-0000-4000-8000-000000000001'),
    'revoked',
    'a retry keeps the earlier successful Apple revocation'
);

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"ad000000-0000-4000-8000-000000000001","role":"authenticated","is_anonymous":false}';
select throws_ok(
    $$insert into storage.objects (bucket_id, name, owner_id)
      values ('bottle-photos', 'ad000000-0000-4000-8000-000000000001/after.jpg', auth.uid()::text)$$,
    '42501', null,
    'an earlier session cannot upload photos once deletion has started'
);
select is_empty(
    $$select name from storage.objects where bucket_id = 'bottle-photos'$$,
    'an earlier session cannot read photos once deletion has started'
);

set local "request.jwt.claims" = '{"sub":"ad000000-0000-4000-8000-000000000002","role":"authenticated","is_anonymous":false}';
select lives_ok(
    $$insert into storage.objects (bucket_id, name, owner_id)
      values ('bottle-photos', 'ad000000-0000-4000-8000-000000000002/other.jpg', auth.uid()::text)$$,
    'another user can still upload photos'
);

reset role;
delete from storage.objects where bucket_id = 'bottle-photos';
delete from auth.users where id = 'ad000000-0000-4000-8000-000000000001';
set local role service_role;
select public.complete_account_deletion('ad000000-0000-4000-8000-000000000001');
reset role;

select ok(
    (select completed_at is not null from vinostoria_private.account_deletions
     where user_id = 'ad000000-0000-4000-8000-000000000001'),
    'the deletion record outlives the auth user and marks completion'
);

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"ad000000-0000-4000-8000-000000000001","role":"authenticated","is_anonymous":false}';
select throws_ok(
    $$insert into storage.objects (bucket_id, name, owner_id)
      values ('bottle-photos', 'ad000000-0000-4000-8000-000000000001/late.jpg', auth.uid()::text)$$,
    '42501', null,
    'a session issued before deletion cannot upload photos afterwards'
);

select * from finish();
rollback;
