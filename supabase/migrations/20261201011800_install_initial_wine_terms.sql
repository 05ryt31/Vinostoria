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
            'The vintage', 'Bureau Interprofessionnel des Vins de Bourgogne'),
        ('https://www.bourgogne-wines.com/wine-and-terroir/our-grape-varietals-our-colors/pinot-noir-and-chardonnay-the-bourgogne-region-s-two-noble-grape-varietals,2475,9265.html',
            'Grape varietals and colors of the Bourgogne winegrowing region', 'Bureau Interprofessionnel des Vins de Bourgogne'),
        ('https://www.champagne.fr/en/champagne-tasting/type-of-champagne/non-vintage-brut',
            'Non-vintage Champagne Brut', 'Comité Champagne'),
        ('https://www.wsetglobal.com/news-insights/insight-opinion/understanding-acidity-in-wine/',
            'Understanding acidity in wine', 'Wine & Spirit Education Trust'),
        ('https://www.wsetglobal.com/news-insights/insight-opinion/what-is-wine/',
            'What is wine?', 'Wine & Spirit Education Trust'),
        ('https://www.wsetglobal.com/news-insights/insight-opinion/how-to-train-your-palate/',
            'How to train your palate', 'Wine & Spirit Education Trust'),
        ('https://www.wsetglobal.com/news-insights/insight-opinion/how-to-go-from-wine-tasting-to-beer-tasting/',
            'How to go from wine tasting to beer tasting', 'Wine & Spirit Education Trust')
    on conflict (url) do nothing;

    with terms (slug, term, definition, source_url) as (
        values
            ('terroir', 'テロワール',
                '土地の気候や土、地形、ぶどうの育て方が合わさって、ワインにその土地らしさが生まれます。',
                'https://www.oiv.int/index.php/node/3362'),
            ('vintage', 'ヴィンテージ', 'ワインに使ったぶどうを収穫した年のことです。',
                'https://www.bourgogne-wines.com/food-and-wine-combinations/choosing-and-serving-wine/when-to-drink-my-wine/the-vintage,2449,11806.html'),
            ('grape-variety', '品種', 'ワインに使うぶどうの種類です。ピノ・ノワールやシャルドネなどがあり、品種によって香りや味わいに違いが出ます。',
                'https://www.bourgogne-wines.com/wine-and-terroir/our-grape-varietals-our-colors/pinot-noir-and-chardonnay-the-bourgogne-region-s-two-noble-grape-varietals,2475,9265.html'),
            ('non-vintage', 'ノンヴィンテージ', '収穫年を表示せずに販売されるワインです。シャンパーニュでは、異なる年のワインを混ぜて造ることがあります。',
                'https://www.champagne.fr/en/champagne-tasting/type-of-champagne/non-vintage-brut'),
            ('acidity', '酸味', '口に含んだときに感じるすっぱさです。酸味が強いと、口の中に唾液が出やすくなります。',
                'https://www.wsetglobal.com/news-insights/insight-opinion/understanding-acidity-in-wine/'),
            ('tannin', 'タンニン', 'ぶどうの皮や種などに含まれる成分です。ワインを飲んだときに口が少し乾くような渋みを感じることがあります。',
                'https://www.wsetglobal.com/news-insights/insight-opinion/what-is-wine/'),
            ('body', 'ボディ', 'ワインを口に含んだときの重さや厚みです。さらっと軽く感じるものも、どっしりと感じるものもあります。',
                'https://www.wsetglobal.com/news-insights/insight-opinion/how-to-train-your-palate/'),
            ('finish', '余韻', 'ワインを飲み込んだあとに残る香りや味わいです。すぐに消えることも、しばらく続くこともあります。',
                'https://www.wsetglobal.com/news-insights/insight-opinion/how-to-go-from-wine-tasting-to-beer-tasting/')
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
