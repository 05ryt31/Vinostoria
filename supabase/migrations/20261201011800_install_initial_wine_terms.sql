create function public.install_initial_wine_terms()
returns bigint
language sql
security invoker
set search_path = ''
as $$
    insert into public.sources (url, title, publisher)
    values
        ('https://www.oiv.int/index.php/node/3362',
            'Definition of vitivinicultural terroir', 'International Organisation of Vine and Wine'),
        ('https://www.bourgogne-wines.com/food-and-wine-combinations/choosing-and-serving-wine/when-to-drink-my-wine/the-vintage,2449,11806.html',
            'The vintage', 'Bureau Interprofessionnel des Vins de Bourgogne')
    on conflict (url) do nothing;

    with terms (slug, term, definition, source_url) as (
        values
            ('terroir', 'テロワール',
                '土地の気候や土、地形、ぶどうの育て方が合わさって、ワインにその土地らしさが生まれます。',
                'https://www.oiv.int/index.php/node/3362'),
            ('vintage', 'ヴィンテージ', 'ワインに使ったぶどうを収穫した年のことです。',
                'https://www.bourgogne-wines.com/food-and-wine-combinations/choosing-and-serving-wine/when-to-drink-my-wine/the-vintage,2449,11806.html')
    ), installed as (
        insert into public.wine_terms as current_term (slug, term, definition, source_id)
        select terms.slug, terms.term, terms.definition, sources.id
        from terms
        join public.sources on sources.url = terms.source_url
        on conflict (slug) do update set source_id = excluded.source_id
        where current_term.source_id is null
            and (current_term.term, current_term.definition) = (excluded.term, excluded.definition)
        returning 1
    )
    select count(*) from installed;
$$;

revoke all on function public.install_initial_wine_terms() from public, anon, authenticated, service_role;
grant execute on function public.install_initial_wine_terms() to service_role;
