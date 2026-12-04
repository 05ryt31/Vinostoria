do $$
declare
    target record;
begin
    perform pg_advisory_xact_lock(hashtext('vinostoria'), hashtext('install_mvp_catalog'));

    for target in
        select cuvee.id as cuvee_id, wine.id as wine_id,
            previous.id as previous_grape_id, replacement.id as replacement_grape_id
        from (values
            ('santero', 'pinot-rose', 'pinot-blanc', 'https://www.mottox.co.jp/catalog/wine/640341'),
            ('vina-valdivieso', 'brut-rose', 'chardonnay', 'https://www.mottox.co.jp/catalog/wine/643193')
        ) as correction(producer_slug, cuvee_slug, previous_grape_slug, source_url)
        join public.producers as producer on producer.slug = correction.producer_slug
        join public.wine_cuvees as cuvee on cuvee.producer_id = producer.id and cuvee.slug = correction.cuvee_slug
        join public.sources as source on source.id = cuvee.profile_source_id and source.url = correction.source_url
        join public.grape_varieties as previous on previous.slug = correction.previous_grape_slug
        join public.grape_varieties as replacement on replacement.slug = 'pinot-noir'
        left join public.wines as wine on wine.cuvee_id = cuvee.id and wine.is_non_vintage
    loop
        insert into public.wine_cuvee_grapes (cuvee_id, grape_id)
        select cuvee_id, target.replacement_grape_id from public.wine_cuvee_grapes
        where cuvee_id = target.cuvee_id and grape_id = target.previous_grape_id
        on conflict (cuvee_id, grape_id) do nothing;

        delete from public.wine_cuvee_grapes
        where cuvee_id = target.cuvee_id and grape_id = target.previous_grape_id;

        insert into public.wine_grapes (wine_id, grape_id)
        select wine_id, target.replacement_grape_id from public.wine_grapes
        where wine_id = target.wine_id and grape_id = target.previous_grape_id
        on conflict (wine_id, grape_id) do nothing;

        delete from public.wine_grapes
        where wine_id = target.wine_id and grape_id = target.previous_grape_id;
    end loop;
end;
$$;
