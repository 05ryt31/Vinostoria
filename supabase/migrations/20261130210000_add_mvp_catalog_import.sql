create function public.install_mvp_catalog(entries jsonb)
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare
    entry jsonb;
    source_data jsonb;
    card jsonb;
    country text;
    region uuid;
    grape uuid;
    producer uuid;
    cuvee uuid;
    harvest_year smallint;
    wine uuid;
    citation uuid;
    citations uuid[];
    edition uuid;
    inserted_edition uuid;
    new_editions integer := 0;
begin
    insert into public.countries (code, name, name_ja)
    values ('FR', 'France', 'フランス'), ('US', 'United States', 'アメリカ')
    on conflict (code) do nothing;

    insert into public.regions (country_code, slug, name, name_ja)
    values ('FR', 'bourgogne', 'Bourgogne', 'ブルゴーニュ'), ('US', 'california', 'California', 'カリフォルニア')
    on conflict (country_code, parent_region_id, slug) do nothing;

    insert into public.grape_varieties (slug, name, name_ja)
    values ('pinot-noir', 'Pinot Noir', 'ピノ・ノワール'), ('chardonnay', 'Chardonnay', 'シャルドネ')
    on conflict (slug) do nothing;

    for entry in select jsonb_array_elements(entries) loop
        country := entry->>'country';
        harvest_year := (entry->>'vintage')::smallint;
        select id into strict region from public.regions
        where country_code = country and depth = 1 and slug = entry->>'region';
        select id into strict grape from public.grape_varieties where slug = entry->>'grape';

        insert into public.producers (slug, name, name_ja)
        values (entry->>'producerSlug', entry->>'producer', entry->>'producerJa')
        on conflict (slug) do nothing;
        select id into strict producer from public.producers where slug = entry->>'producerSlug';

        insert into public.wine_cuvees (producer_id, slug, name, name_ja)
        values (producer, entry->>'slug', entry->>'name', entry->>'nameJa')
        on conflict (producer_id, slug) do nothing;
        select id into strict cuvee from public.wine_cuvees
        where producer_id = producer and slug = entry->>'slug';

        insert into public.wines (cuvee_id, producer_id, region_id, slug, name, name_ja, vintage, style)
        values (cuvee, producer, region, entry->>'slug', entry->>'name', entry->>'nameJa', harvest_year, entry->>'style')
        on conflict (cuvee_id, vintage_key) do nothing;
        select id into strict wine from public.wines where cuvee_id = cuvee and vintage_key = coalesce(harvest_year, -1);
        update public.wines set style = entry->>'style' where id = wine and style is null;

        insert into public.wine_grapes (wine_id, grape_id) values (wine, grape)
        on conflict (wine_id, grape_id) do nothing;

        citations := array[]::uuid[];
        for source_data in select jsonb_array_elements(entry->'sources') loop
            insert into public.sources (url, title, publisher)
            values (source_data->>'url', source_data->>'title', source_data->>'publisher')
            on conflict (url) do nothing;
            select id into strict citation from public.sources where url = source_data->>'url';
            insert into public.wine_sources (wine_id, source_id) values (wine, citation)
            on conflict (wine_id, source_id) do nothing;
            citations := array_append(citations, citation);
        end loop;

        edition := md5('vinostoria-mvp-catalog:' || (entry - 'imageUrl')::text)::uuid;
        insert into public.wine_stories (id, cuvee_id, wine_id)
        values (edition, cuvee, case when harvest_year is not null then wine end)
        on conflict (id) do nothing
        returning id into inserted_edition;

        if inserted_edition is not null then
            for card in select jsonb_array_elements(entry->'cards') loop
                insert into public.wine_story_cards (
                    story_id, theme, body, plain_wording, discovery_number, discovery_text, tasting_focus, source_id
                )
                values (
                    edition, card->>'theme', card->>'body', card->>'plainWording',
                    case when card ? 'discovery' then case card->>'theme'
                        when 'grape' then 1 when 'land' then 2 when 'maker' then 3 end end,
                    card->>'discovery', card->>'focus', citations[(card->>'sourceIndex')::integer + 1]
                );
            end loop;
            update public.wine_stories set published_at = now() where id = edition;
            new_editions := new_editions + 1;
        end if;
    end loop;

    return new_editions;
end;
$$;

revoke all on function public.install_mvp_catalog(jsonb) from public, anon, authenticated, service_role;
grant execute on function public.install_mvp_catalog(jsonb) to service_role;
