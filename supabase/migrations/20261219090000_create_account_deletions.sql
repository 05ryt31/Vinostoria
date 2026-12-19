-- Account deletion (concept.md §5.1, Issue #55).
-- A row is written before any data is removed and outlives the auth user, so
-- sessions issued earlier cannot upload new bottle photos during or after deletion.
create table vinostoria_private.account_deletions (
    user_id uuid primary key,
    apple_revocation text not null
        check (apple_revocation in ('not_linked', 'revoked', 'skipped')),
    started_at timestamptz not null default now(),
    completed_at timestamptz
);

alter table vinostoria_private.account_deletions enable row level security;
revoke all on table vinostoria_private.account_deletions
    from public, anon, authenticated, service_role;

create function vinostoria_private.is_account_deleting(owner_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
return exists (
    select 1 from vinostoria_private.account_deletions as deletion
    where deletion.user_id = owner_id
);

revoke all on function vinostoria_private.is_account_deleting(uuid)
    from public, anon, authenticated, service_role;
grant execute on function vinostoria_private.is_account_deleting(uuid)
    to authenticated, service_role;

alter policy own_bottle_photos on storage.objects
    using (
        bucket_id = 'bottle-photos'
        and vinostoria_private.is_owned_bottle_photo_path((select auth.uid()), name)
        and not vinostoria_private.is_account_deleting((select auth.uid()))
    )
    with check (
        bucket_id = 'bottle-photos'
        and vinostoria_private.is_owned_bottle_photo_path((select auth.uid()), name)
        and not vinostoria_private.is_account_deleting((select auth.uid()))
    );

-- A retry keeps an earlier successful Apple revocation on record.
create function public.begin_account_deletion(p_user_id uuid, p_apple_revocation text)
returns void
language sql
security definer
set search_path = ''
begin atomic
    insert into vinostoria_private.account_deletions (user_id, apple_revocation)
    values (p_user_id, p_apple_revocation)
    on conflict (user_id) do update
    set apple_revocation = case
            when account_deletions.apple_revocation = 'revoked' then 'revoked'
            else excluded.apple_revocation
        end,
        completed_at = null;
end;

create function public.complete_account_deletion(p_user_id uuid)
returns void
language sql
security definer
set search_path = ''
begin atomic
    update vinostoria_private.account_deletions
    set completed_at = now()
    where user_id = p_user_id;
end;

revoke all on function public.begin_account_deletion(uuid, text)
    from public, anon, authenticated, service_role;
revoke all on function public.complete_account_deletion(uuid)
    from public, anon, authenticated, service_role;
grant execute on function public.begin_account_deletion(uuid, text) to service_role;
grant execute on function public.complete_account_deletion(uuid) to service_role;
