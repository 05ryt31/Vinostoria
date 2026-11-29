create table public.countries (
    code text primary key check (code ~ '^[A-Z]{2}$'),
    name text not null,
    name_ja text not null
);

create table public.regions (
    id uuid primary key default gen_random_uuid(),
    country_code text not null references public.countries (code),
    parent_region_id uuid,
    depth smallint not null default 1 check (depth >= 1),
    parent_depth smallint generated always as (depth - 1) stored,
    slug text not null,
    name text not null,
    name_ja text not null,
    constraint regions_root_depth check ((parent_region_id is null) = (depth = 1)),
    unique nulls not distinct (country_code, parent_region_id, slug),
    unique (country_code, id, depth),
    foreign key (country_code, parent_region_id, parent_depth)
        references public.regions (country_code, id, depth)
);

create table public.grape_varieties (
    id uuid primary key default gen_random_uuid(),
    slug text not null unique,
    name text not null,
    name_ja text not null
);

create table public.producers (
    id uuid primary key default gen_random_uuid(),
    slug text not null unique,
    name text not null,
    name_ja text not null
);

create table public.wines (
    id uuid primary key default gen_random_uuid(),
    producer_id uuid not null references public.producers (id),
    region_id uuid not null references public.regions (id),
    slug text not null,
    name text not null,
    name_ja text not null,
    vintage smallint check (vintage between 1 and 9999),
    unique nulls not distinct (producer_id, slug, vintage)
);

create index wines_region_idx on public.wines (region_id);

create table public.wine_grapes (
    wine_id uuid not null references public.wines (id) on delete cascade,
    grape_id uuid not null references public.grape_varieties (id),
    primary key (wine_id, grape_id)
);

create index wine_grapes_grape_idx on public.wine_grapes (grape_id);

create table public.sources (
    id uuid primary key default gen_random_uuid(),
    url text not null unique,
    title text not null,
    publisher text not null
);

create table public.wine_sources (
    wine_id uuid not null references public.wines (id) on delete cascade,
    source_id uuid not null references public.sources (id),
    primary key (wine_id, source_id)
);

create table public.wine_terms (
    id uuid primary key default gen_random_uuid(),
    slug text not null unique,
    term text not null,
    definition text not null,
    source_id uuid references public.sources (id)
);

create index wine_terms_source_idx on public.wine_terms (source_id);

create table public.badge_definitions (
    id uuid primary key default gen_random_uuid(),
    slug text not null unique,
    name_ja text not null,
    description_ja text not null
);

create table public.wine_records (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
    wine_id uuid references public.wines (id),
    manual_wine_name text,
    manual_producer_name text,
    manual_vintage smallint check (manual_vintage between 1 and 9999),
    photo_path text not null unique,
    stars smallint not null check (stars between 1 and 5),
    body_weight double precision check (body_weight between 0 and 1),
    mouthfeel double precision check (mouthfeel between 0 and 1),
    acidity double precision check (acidity between 0 and 1),
    note text check (strpos(note, chr(10)) = 0 and strpos(note, chr(13)) = 0),
    tasted_on date not null default current_date,
    created_at timestamptz not null default now(),
    constraint wine_records_bottle_identity check (
        (
            wine_id is null
            and coalesce(manual_wine_name ~ U&'[^[:space:]\3000]', false)
            and coalesce(manual_producer_name ~ U&'[^[:space:]\3000]', false)
        ) or (
            wine_id is not null
            and manual_wine_name is null
            and manual_producer_name is null
            and manual_vintage is null
        )
    ),
    constraint wine_records_owned_photo check (
        photo_path ~ ('^' || user_id::text || '/[A-Za-z0-9_-][A-Za-z0-9._-]*$')
    )
);

create index wine_records_collection_idx on public.wine_records (user_id, tasted_on desc, created_at desc);

create index wine_records_wine_idx on public.wine_records (wine_id);

create table public.user_grape_discoveries (
    user_id uuid not null references auth.users (id) on delete cascade,
    grape_id uuid not null references public.grape_varieties (id),
    discovered_at timestamptz not null default now(),
    primary key (user_id, grape_id)
);

create table public.user_badges (
    user_id uuid not null references auth.users (id) on delete cascade,
    badge_id uuid not null references public.badge_definitions (id),
    earned_at timestamptz not null default now(),
    primary key (user_id, badge_id)
);

alter table public.countries enable row level security;
alter table public.regions enable row level security;
alter table public.grape_varieties enable row level security;
alter table public.producers enable row level security;
alter table public.wines enable row level security;
alter table public.wine_grapes enable row level security;
alter table public.sources enable row level security;
alter table public.wine_sources enable row level security;
alter table public.wine_terms enable row level security;
alter table public.badge_definitions enable row level security;
alter table public.wine_records enable row level security;
alter table public.user_grape_discoveries enable row level security;
alter table public.user_badges enable row level security;

revoke all on table
    public.countries, public.regions, public.grape_varieties, public.producers,
    public.wines, public.wine_grapes, public.sources, public.wine_sources,
    public.wine_terms, public.badge_definitions, public.wine_records,
    public.user_grape_discoveries, public.user_badges
from public, anon, authenticated, service_role;

grant select on table public.wine_terms, public.sources to anon;

grant select on table
    public.countries, public.regions, public.grape_varieties, public.producers,
    public.wines, public.wine_grapes, public.sources, public.wine_sources,
    public.wine_terms, public.badge_definitions, public.wine_records,
    public.user_grape_discoveries, public.user_badges
to authenticated;

grant insert, update, delete on table public.wine_records to authenticated;

grant select, insert, update, delete on table
    public.countries, public.regions, public.grape_varieties, public.producers,
    public.wines, public.wine_grapes, public.sources, public.wine_sources,
    public.wine_terms, public.badge_definitions, public.wine_records,
    public.user_grape_discoveries, public.user_badges
to service_role;

create policy authenticated_catalog_read on public.countries for select to authenticated using (true);
create policy authenticated_catalog_read on public.regions for select to authenticated using (true);
create policy authenticated_catalog_read on public.grape_varieties for select to authenticated using (true);
create policy authenticated_catalog_read on public.producers for select to authenticated using (true);
create policy authenticated_catalog_read on public.wines for select to authenticated using (true);
create policy authenticated_catalog_read on public.wine_grapes for select to authenticated using (true);
create policy authenticated_catalog_read on public.sources for select to authenticated using (true);
create policy authenticated_catalog_read on public.wine_sources for select to authenticated using (true);
create policy authenticated_catalog_read on public.badge_definitions for select to authenticated using (true);

create policy public_guide_read on public.wine_terms for select to anon, authenticated using (true);

create policy public_guide_source_read on public.sources
    for select to anon
    using (exists (select 1 from public.wine_terms where wine_terms.source_id = sources.id));

create policy own_wine_records on public.wine_records
    for all to authenticated
    using (user_id = (select auth.uid()))
    with check (user_id = (select auth.uid()));

create policy own_grape_discoveries on public.user_grape_discoveries
    for select to authenticated using (user_id = (select auth.uid()));

create policy own_badges on public.user_badges
    for select to authenticated using (user_id = (select auth.uid()));

insert into storage.buckets (id, name, public, allowed_mime_types)
values (
    'bottle-photos', 'bottle-photos', false,
    array['image/jpeg', 'image/png', 'image/heic', 'image/heif', 'image/webp', 'image/tiff', 'image/gif']
);

create policy own_bottle_photos on storage.objects
    for all to authenticated
    using (
        bucket_id = 'bottle-photos'
        and name ~ ('^' || (select auth.uid())::text || '/[A-Za-z0-9_-][A-Za-z0-9._-]*$')
    )
    with check (
        bucket_id = 'bottle-photos'
        and name ~ ('^' || (select auth.uid())::text || '/[A-Za-z0-9_-][A-Za-z0-9._-]*$')
    );
