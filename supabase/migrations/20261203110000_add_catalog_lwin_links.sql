create table vinostoria_private.wine_cuvee_lwin_links (
    wine_cuvee_id uuid primary key references public.wine_cuvees(id) on delete cascade,
    lwin7 text not null unique check (lwin7 ~ '^[0-9]{7}$'),
    snapshot_date date not null
);

comment on table vinostoria_private.wine_cuvee_lwin_links is
    'Verified cuvée identifiers from the Liv-ex LWIN database, licensed CC BY 4.0. https://www.liv-ex.com/lwin-creative-commons-licence/';

alter table vinostoria_private.wine_cuvee_lwin_links enable row level security;
revoke all on table vinostoria_private.wine_cuvee_lwin_links from public, anon, authenticated, service_role;

alter function public.install_expanded_wine_catalog(jsonb, jsonb) rename to install_catalog_with_sparkling;
alter function public.install_catalog_with_sparkling(jsonb, jsonb) set schema vinostoria_private;
revoke all on function vinostoria_private.install_catalog_with_sparkling(jsonb, jsonb)
    from public, anon, authenticated, service_role;

create function public.install_expanded_wine_catalog(reference_data jsonb, entries jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    published_count integer;
    requested_count integer;
    linked_count integer;
    conflict_constraint text;
begin
    if jsonb_typeof(entries) is distinct from 'array' then
        raise exception 'The catalog requires country, region, grape, and entry arrays' using errcode = '22023';
    end if;

    if exists (
        select 1 from jsonb_array_elements(entries) as input(entry)
        where entry ? 'lwin' and (
            jsonb_typeof(entry->'lwin') is distinct from 'object'
            or jsonb_typeof(entry->'lwin'->'id') is distinct from 'string'
            or (entry->'lwin'->>'id') !~ '^[0-9]{7}$'
            or jsonb_typeof(entry->'lwin'->'snapshotDate') is distinct from 'string'
            or (entry->'lwin'->>'snapshotDate') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
            or not (entry ? 'cuveeProfile')
        )
    ) then
        raise exception 'LWIN requires a seven-digit identifier and ISO snapshot date' using errcode = '22023';
    end if;

    if exists (
        select 1
        from jsonb_array_elements(entries) as input(entry)
        where entry ? 'lwin'
        group by entry->>'producerSlug', entry->>'slug'
        having count(distinct entry->'lwin'->>'id') > 1
    ) then
        raise exception 'LWIN batch assigns multiple identifiers to one cuvée' using errcode = '23505';
    end if;

    select vinostoria_private.install_catalog_with_sparkling(
        reference_data, coalesce(jsonb_agg(entry - 'lwin' order by position), '[]'::jsonb)
    )
    into published_count
    from jsonb_array_elements(entries) with ordinality as input(entry, position);

    select count(*) into requested_count
    from (
        select distinct entry->>'producerSlug', entry->>'slug', entry->'lwin'->>'id'
        from jsonb_array_elements(entries) as input(entry)
        where entry ? 'lwin'
    ) as requested;

    begin
        insert into vinostoria_private.wine_cuvee_lwin_links as existing (wine_cuvee_id, lwin7, snapshot_date)
        select cuvee.id, entry->'lwin'->>'id', max((entry->'lwin'->>'snapshotDate')::date)
        from jsonb_array_elements(entries) as input(entry)
        join public.producers as producer on producer.slug = entry->>'producerSlug'
        join public.wine_cuvees as cuvee on cuvee.producer_id = producer.id and cuvee.slug = entry->>'slug'
        where entry ? 'lwin'
        group by cuvee.id, entry->'lwin'->>'id'
        on conflict (wine_cuvee_id) do update
            set snapshot_date = greatest(existing.snapshot_date, excluded.snapshot_date)
            where existing.lwin7 = excluded.lwin7;

        get diagnostics linked_count = row_count;
    exception when unique_violation then
        get stacked diagnostics conflict_constraint = constraint_name;
        if conflict_constraint = 'wine_cuvee_lwin_links_lwin7_key' then
            raise exception 'LWIN identifier is already linked to a different cuvée' using errcode = '23505';
        end if;
        raise;
    end;

    if linked_count <> requested_count then
        raise exception 'LWIN link conflicts with the previously verified cuvée' using errcode = '23505';
    end if;

    return published_count;
end;
$$;

revoke all on function public.install_expanded_wine_catalog(jsonb, jsonb) from public, anon, authenticated, service_role;
grant execute on function public.install_expanded_wine_catalog(jsonb, jsonb) to service_role;
