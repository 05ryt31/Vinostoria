-- Local Debug fixture: one row per cuvée. Keep user tables out of this export.
select coalesce(jsonb_agg(entry order by producer_slug, cuvee_slug), '[]'::jsonb)
from (
    select producer.slug as producer_slug, cuvee.slug as cuvee_slug,
        jsonb_build_object(
            'id', cuvee.id,
            'name', coalesce(nullif(cuvee.name_ja, ''), cuvee.name),
            'nameOriginal', cuvee.name,
            'producer', coalesce(nullif(producer.name_ja, ''), producer.name),
            'producerOriginal', producer.name,
            'country', coalesce(nullif(country.name_ja, ''), country.name, '不明'),
            'region', coalesce(nullif(region.name_ja, ''), region.name),
            'grapes', array(
                select coalesce(nullif(grape.name_ja, ''), grape.name)
                from public.wine_cuvee_grapes as link
                join public.grape_varieties as grape on grape.id = link.grape_id
                where link.cuvee_id = cuvee.id
                order by grape.slug
            ),
            'style', case when to_jsonb(cuvee)->>'is_sparkling' = 'true'
                then concat_ws('・', 'スパークリング', style.label)
                else coalesce(style.label, '不明') end,
            'vintages', array(
                select case when wine.is_non_vintage then 'ノンヴィンテージ' else wine.vintage::text end
                from public.wines as wine
                where wine.cuvee_id = cuvee.id and wine.vintage_key >= 0
                order by wine.vintage_key desc
            )
        ) as entry
    from public.wine_cuvees as cuvee
    join public.producers as producer on producer.id = cuvee.producer_id
    left join public.regions as region on region.id = cuvee.region_id
    left join public.countries as country on country.code = region.country_code
    left join (values ('red', '赤'), ('white', '白'), ('rose', 'ロゼ'), ('orange', 'オレンジ'))
        as style(key, label) on style.key = cuvee.style
) as preview;
