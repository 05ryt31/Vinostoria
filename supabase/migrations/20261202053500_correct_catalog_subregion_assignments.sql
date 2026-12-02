create or replace function public.install_mvp_catalog(entries jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    entry jsonb;
    refinement jsonb;
    story_entries jsonb;
    published_count integer;
    region_parent public.regions%rowtype;
    region_child_id uuid;
    edition_key smallint;
    source_index numeric;
begin
    if jsonb_typeof(entries) is distinct from 'array' then
        return vinostoria_private.install_mvp_catalog(entries);
    end if;

    select coalesce(jsonb_agg(
        case when jsonb_typeof(item) = 'object' then item - 'subregion' else item end order by position
    ), '[]'::jsonb)
    into story_entries
    from jsonb_array_elements(entries) with ordinality as input(item, position);

    published_count := vinostoria_private.install_mvp_catalog(story_entries);

    for entry in select item from jsonb_array_elements(entries) as input(item) where item ? 'subregion' loop
        refinement := entry->'subregion';
        edition_key := case
            when (entry->>'isNonVintage')::boolean then 0
            else (entry->>'vintage')::smallint
        end;
        if jsonb_typeof(refinement) is distinct from 'object'
            or edition_key is null
            or jsonb_typeof(entry->'sources') is distinct from 'array'
            or jsonb_array_length(entry->'sources') = 0
        then
            raise exception 'A subregion requires a sourced vintage or NV edition' using errcode = '22023';
        end if;

        -- Older deployed catalog payloads list entry sources without an explicit subregion index.
        if refinement ? 'sourceIndex' then
            source_index := case when jsonb_typeof(refinement->'sourceIndex') = 'number'
                then (refinement->>'sourceIndex')::numeric end;
            if source_index is null or source_index <> trunc(source_index)
                or source_index < 0 or source_index >= jsonb_array_length(entry->'sources')
            then
                raise exception 'A subregion source index must refer to an entry source' using errcode = '22023';
            end if;
        end if;

        select * into strict region_parent from public.regions
        where country_code = entry->>'country' and depth = 1 and slug = entry->>'region';

        insert into public.regions (country_code, parent_region_id, depth, slug, name, name_ja)
        values (region_parent.country_code, region_parent.id, 2, refinement->>'slug', refinement->>'name', refinement->>'nameJa')
        on conflict (country_code, parent_region_id, slug) do nothing;

        select id into strict region_child_id from public.regions
        where country_code = region_parent.country_code
            and parent_region_id = region_parent.id and slug = refinement->>'slug';

        with recursive eligible_regions(id) as (
            select region_parent.id
            union all
            select child.id
            from public.regions as child
            join eligible_regions as parent on parent.id = child.parent_region_id
            where child.country_code = region_parent.country_code
        )
        update public.wines as wine
        set region_id = region_child_id
        from public.wine_cuvees as cuvee
        join public.producers as producer on producer.id = cuvee.producer_id
        where wine.cuvee_id = cuvee.id and wine.vintage_key = edition_key
            and producer.slug = entry->>'producerSlug' and cuvee.slug = entry->>'slug'
            and wine.region_id in (select id from eligible_regions)
            and wine.region_id is distinct from region_child_id;
    end loop;

    return published_count;
end;
$$;

revoke all on function public.install_mvp_catalog(jsonb) from public, anon, authenticated, service_role;
grant execute on function public.install_mvp_catalog(jsonb) to service_role;

-- The public entry point runs as its owner so the service role cannot skip region validation.
revoke all on function vinostoria_private.install_mvp_catalog(jsonb) from public, anon, authenticated, service_role;
