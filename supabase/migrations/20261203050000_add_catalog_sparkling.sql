alter table public.wine_cuvees add column is_sparkling boolean;
comment on column public.wine_cuvees.is_sparkling is
    'Sourced sparkling classification. NULL means the classification has not been recorded.';

alter function public.install_expanded_wine_catalog(jsonb, jsonb) set schema vinostoria_private;
revoke all on function vinostoria_private.install_expanded_wine_catalog(jsonb, jsonb)
    from public, anon, authenticated, service_role;

create function public.install_expanded_wine_catalog(reference_data jsonb, entries jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    published_count integer;
begin
    if jsonb_typeof(entries) is distinct from 'array' then
        raise exception 'The catalog requires country, region, grape, and entry arrays' using errcode = '22023';
    end if;

    if exists (
        select 1 from jsonb_array_elements(entries) as input(entry)
        where entry ? 'isSparkling'
            and (jsonb_typeof(entry->'isSparkling') is distinct from 'boolean' or not (entry ? 'cuveeProfile'))
    ) then
        raise exception 'Sparkling classification requires a boolean and a sourced cuvée profile' using errcode = '22023';
    end if;

    select vinostoria_private.install_expanded_wine_catalog(
        reference_data, coalesce(jsonb_agg(entry - 'isSparkling' order by position), '[]'::jsonb)
    )
    into published_count
    from jsonb_array_elements(entries) with ordinality as input(entry, position);

    update public.wine_cuvees as cuvee
    set is_sparkling = (entry->>'isSparkling')::boolean
    from jsonb_array_elements(entries) as input(entry), public.producers as producer
    where entry ? 'isSparkling'
        and producer.slug = entry->>'producerSlug'
        and cuvee.producer_id = producer.id and cuvee.slug = entry->>'slug'
        and cuvee.is_sparkling is null;

    if exists (
        select 1 from jsonb_array_elements(entries) as input(entry)
        join public.producers as producer on producer.slug = entry->>'producerSlug'
        join public.wine_cuvees as cuvee on cuvee.producer_id = producer.id and cuvee.slug = entry->>'slug'
        where entry ? 'isSparkling' and cuvee.is_sparkling is distinct from (entry->>'isSparkling')::boolean
    ) then
        raise exception 'Sparkling classification conflicts with the sourced cuvée' using errcode = '22023';
    end if;

    return published_count;
end;
$$;

revoke all on function public.install_expanded_wine_catalog(jsonb, jsonb) from public, anon, authenticated, service_role;
grant execute on function public.install_expanded_wine_catalog(jsonb, jsonb) to service_role;
