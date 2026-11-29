create table public.scan_attempts (
    user_id uuid not null references auth.users (id) on delete cascade,
    attempt_id uuid not null,
    created_at timestamptz not null default now(),
    primary key (user_id, attempt_id)
);

alter table public.scan_attempts enable row level security;

revoke all on table public.scan_attempts from public, anon, authenticated, service_role;

grant select on table public.scan_attempts to service_role;
grant insert (user_id, attempt_id) on table public.scan_attempts to service_role;
