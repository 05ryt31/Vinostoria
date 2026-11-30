create table public.wine_cuvees (
    id uuid primary key default gen_random_uuid(),
    producer_id uuid not null references public.producers (id),
    slug text not null,
    name text not null check (name ~ U&'[^[:space:]\3000]'),
    name_ja text check (name_ja ~ U&'[^[:space:]\3000]'),
    unique (producer_id, slug),
    unique (id, producer_id, slug)
);

alter table public.wine_cuvees enable row level security;
revoke all on table public.wine_cuvees from public, anon, authenticated, service_role;
grant select on table public.wine_cuvees to authenticated;
grant select, insert, update, delete on table public.wine_cuvees to service_role;
create policy authenticated_catalog_read on public.wine_cuvees for select to authenticated using (true);

insert into public.wine_cuvees (id, producer_id, slug, name, name_ja)
select distinct on (producer_id, slug) id, producer_id, slug, name, name_ja
from public.wines
order by producer_id, slug, vintage desc nulls last, id;

alter table public.wines
    add column cuvee_id uuid,
    add column is_non_vintage boolean not null default false,
    add constraint wines_non_vintage_has_no_year check (not is_non_vintage or vintage is null),
    add column vintage_key smallint generated always as (coalesce(vintage, case when is_non_vintage then 0 else -1 end)) stored;

update public.wines as wine
set cuvee_id = cuvee.id
from public.wine_cuvees as cuvee
where (wine.producer_id, wine.slug) = (cuvee.producer_id, cuvee.slug);

alter table public.wines
    alter column cuvee_id set not null,
    drop constraint wines_producer_id_slug_vintage_key,
    add constraint wines_cuvee_identity
        foreign key (cuvee_id, producer_id, slug) references public.wine_cuvees (id, producer_id, slug),
    add constraint wines_cuvee_vintage unique (cuvee_id, vintage_key),
    add constraint wines_record_vintage_reference unique (id, cuvee_id, vintage_key);

alter table public.wine_records
    drop constraint wine_records_bottle_identity;

alter table public.wine_records rename column manual_vintage to harvest_year;
alter table public.wine_records rename constraint wine_records_manual_vintage_check to wine_records_harvest_year_check;

alter table public.wine_records
    add column cuvee_id uuid references public.wine_cuvees (id),
    add column is_non_vintage boolean not null default false,
    add column vintage_key smallint generated always as (coalesce(harvest_year, case when is_non_vintage then 0 else -1 end)) stored,
    add constraint wine_records_non_vintage_has_no_year check (not is_non_vintage or harvest_year is null);

update public.wine_records as record
set cuvee_id = wine.cuvee_id, harvest_year = wine.vintage
from public.wines as wine
where record.wine_id = wine.id;

alter table public.wine_records
    drop constraint wine_records_wine_id_fkey,
    add constraint wine_records_catalog_vintage
        foreign key (wine_id, cuvee_id, vintage_key) references public.wines (id, cuvee_id, vintage_key),
    add constraint wine_records_bottle_identity check (
        (
            cuvee_id is null
            and wine_id is null
            and coalesce(manual_wine_name ~ U&'[^[:space:]\3000]', false)
            and coalesce(manual_producer_name ~ U&'[^[:space:]\3000]', false)
        ) or (
            cuvee_id is not null
            and manual_wine_name is null
            and manual_producer_name is null
        )
    );

create index wine_records_cuvee_idx on public.wine_records (cuvee_id);

create function public.match_wine_label_v2(label_lines text[], label_vintage smallint default null)
returns table (
    id uuid,
    producer text,
    wine_name text,
    vintage smallint,
    region text,
    is_exact boolean,
    cuvee_id uuid,
    is_non_vintage boolean,
    available_vintages jsonb
)
language sql
stable
security invoker
set search_path = ''
rows 3
as $$
    with candidates as materialized (
        select matched.*, wine.cuvee_id, wine.is_non_vintage
        from public.match_wine_label(label_lines, label_vintage) with ordinality as matched
        join public.wines as wine on wine.id = matched.id
    ), variants as (
        select wine.cuvee_id, jsonb_agg(jsonb_build_object(
            'id', wine.id,
            'vintage', wine.vintage,
            'is_non_vintage', wine.is_non_vintage,
            'region', coalesce(region.name_ja, region.name)
        ) order by wine.vintage_key desc) as available_vintages
        from (select distinct cuvee_id from candidates) as selected
        join public.wines as wine on wine.cuvee_id = selected.cuvee_id
        join public.regions as region on region.id = wine.region_id
        where wine.vintage is not null or wine.is_non_vintage
        group by wine.cuvee_id
    )
    select candidate.id, candidate.producer, candidate.wine_name, candidate.vintage, candidate.region,
        candidate.is_exact, candidate.cuvee_id, candidate.is_non_vintage,
        coalesce(variants.available_vintages, '[]'::jsonb)
    from candidates as candidate
    left join variants on variants.cuvee_id = candidate.cuvee_id
    order by candidate.ordinality;
$$;

revoke all on function public.match_wine_label_v2(text[], smallint)
    from public, anon, authenticated, service_role;
grant execute on function public.match_wine_label_v2(text[], smallint) to authenticated;
