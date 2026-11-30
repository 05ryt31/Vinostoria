insert into public.countries (code, name, name_ja)
values ('FR', 'France', 'フランス'), ('US', 'United States', 'アメリカ')
on conflict (code) do nothing;

insert into public.regions (country_code, slug, name, name_ja)
values
    ('FR', 'bourgogne', 'Bourgogne', 'ブルゴーニュ'),
    ('US', 'california', 'California', 'カリフォルニア')
on conflict (country_code, parent_region_id, slug) do nothing;

insert into public.regions (country_code, parent_region_id, depth, slug, name, name_ja)
select country_code, id, 2, 'santa-barbara-county', 'Santa Barbara County', 'サンタ・バーバラ・カウンティ'
from public.regions
where country_code = 'US' and depth = 1 and slug = 'california'
on conflict (country_code, parent_region_id, slug) do nothing;

insert into public.producers (slug, name, name_ja)
values
    ('louis-jadot', 'Louis Jadot', 'ルイ・ジャド'),
    ('au-bon-climat', 'Au Bon Climat', 'オー・ボン・クリマ')
on conflict (slug) do nothing;

insert into public.grape_varieties (slug, name, name_ja)
values ('pinot-noir', 'Pinot Noir', 'ピノ・ノワール')
on conflict (slug) do nothing;

insert into public.wine_cuvees (producer_id, slug, name, name_ja)
select producer.id, cuvee.slug, cuvee.name, cuvee.name_ja
from (values
    ('louis-jadot', 'bourgogne-couvent-des-jacobins-rouge',
        'Bourgogne Couvent des Jacobins Rouge', 'ブルゴーニュ クーヴァン・デ・ジャコバン ルージュ'),
    ('au-bon-climat', 'santa-barbara-county-pinot-noir',
        'Santa Barbara County Pinot Noir', 'サンタ・バーバラ・カウンティ ピノ・ノワール')
) as cuvee(producer_slug, slug, name, name_ja)
join public.producers as producer on producer.slug = cuvee.producer_slug
on conflict (producer_id, slug) do nothing;

insert into public.wines (cuvee_id, producer_id, region_id, slug, name, name_ja, vintage, style)
select cuvee.id, cuvee.producer_id, region.id, cuvee.slug, cuvee.name, cuvee.name_ja, 2021, 'red'
from public.wine_cuvees as cuvee
join public.regions as region on region.country_code = 'FR' and region.depth = 1 and region.slug = 'bourgogne'
join public.producers as producer on producer.id = cuvee.producer_id and producer.slug = 'louis-jadot'
where cuvee.slug = 'bourgogne-couvent-des-jacobins-rouge'
on conflict (cuvee_id, vintage_key) do nothing;

insert into public.wines (cuvee_id, producer_id, region_id, slug, name, name_ja, vintage)
select cuvee.id, cuvee.producer_id, region.id, cuvee.slug, cuvee.name, cuvee.name_ja, 2022
from public.wine_cuvees as cuvee
join public.regions as root on root.country_code = 'US' and root.depth = 1 and root.slug = 'california'
join public.regions as region on region.parent_region_id = root.id and region.slug = 'santa-barbara-county'
join public.producers as producer on producer.id = cuvee.producer_id and producer.slug = 'au-bon-climat'
where cuvee.slug = 'santa-barbara-county-pinot-noir'
on conflict (cuvee_id, vintage_key) do nothing;

insert into public.wine_grapes (wine_id, grape_id)
select wine.id, grape.id
from public.wines as wine
join public.producers as producer on producer.id = wine.producer_id
join public.grape_varieties as grape on grape.slug = 'pinot-noir'
where (producer.slug, wine.slug, wine.vintage) in (
    ('louis-jadot', 'bourgogne-couvent-des-jacobins-rouge', 2021),
    ('au-bon-climat', 'santa-barbara-county-pinot-noir', 2022)
)
on conflict (wine_id, grape_id) do nothing;

with sample_sources (producer_slug, wine_slug, vintage, url, title, publisher) as (
    values
        ('louis-jadot', 'bourgogne-couvent-des-jacobins-rouge', 2021,
            'https://www.louisjadot.com/bo/wp-content/pdf/vins/vin-1313-bourgogne-couvent-des-jacobins-rouge.pdf',
            'Bourgogne Couvent des Jacobins Rouge: product sheet', 'Louis Jadot'),
        ('au-bon-climat', 'santa-barbara-county-pinot-noir', 2022,
            'https://media.aubonclimat.com/content/uploads/2023/08/31175504/AuBonClimat-PNO22D-2022-PinotNoir-SBCounty.pdf',
            '2022 Pinot Noir, Santa Barbara County: technical sheet', 'Au Bon Climat')
), source_rows as (
    insert into public.sources (url, title, publisher)
    select url, title, publisher from sample_sources
    on conflict (url) do update set title = excluded.title, publisher = excluded.publisher
    returning id, url
)
insert into public.wine_sources (wine_id, source_id)
select wine.id, source.id
from sample_sources as sample
join source_rows as source on source.url = sample.url
join public.producers as producer on producer.slug = sample.producer_slug
join public.wines as wine on wine.producer_id = producer.id and wine.slug = sample.wine_slug and wine.vintage = sample.vintage
on conflict (wine_id, source_id) do nothing;

insert into public.wine_terms (slug, term, definition)
values ('vintage', 'ヴィンテージ', 'ワインに使ったぶどうを収穫した年のことです。')
on conflict (slug) do nothing;
