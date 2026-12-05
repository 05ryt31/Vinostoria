create table vinostoria_private.catalog_image_replacement_locks (
    cuvee_id uuid primary key references public.wine_cuvees (id) on delete cascade,
    operation_id uuid not null,
    acquired_at timestamptz not null default now()
);

alter table vinostoria_private.catalog_image_replacement_locks enable row level security;
revoke all on vinostoria_private.catalog_image_replacement_locks from public, anon, authenticated, service_role;

create function public.acquire_catalog_image_replacement_lock(
    p_cuvee_id uuid, p_operation_id uuid
) returns boolean
language sql
security definer
set search_path = ''
as $$
    with lock_taken as (
        insert into vinostoria_private.catalog_image_replacement_locks (cuvee_id, operation_id)
        values (p_cuvee_id, p_operation_id)
        on conflict (cuvee_id) do nothing
        returning cuvee_id
    )
    select exists (select 1 from lock_taken);
$$;

create function public.release_catalog_image_replacement_lock(
    p_cuvee_id uuid, p_operation_id uuid
) returns boolean
language sql
security definer
set search_path = ''
as $$
    with lock_released as (
        delete from vinostoria_private.catalog_image_replacement_locks
        where cuvee_id = p_cuvee_id and operation_id = p_operation_id
        returning cuvee_id
    )
    select exists (select 1 from lock_released);
$$;

revoke all on function public.acquire_catalog_image_replacement_lock(uuid, uuid) from public, anon, authenticated;
revoke all on function public.release_catalog_image_replacement_lock(uuid, uuid) from public, anon, authenticated;
grant execute on function public.acquire_catalog_image_replacement_lock(uuid, uuid) to service_role;
grant execute on function public.release_catalog_image_replacement_lock(uuid, uuid) to service_role;
