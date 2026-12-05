insert into public.sources (url, title, publisher)
values (
    'https://www.orca-international.com/client/orca/ckfinder/files/ScenicRoot/Forager_PinotNoirWillamateValley_2021.pdf',
    'フォリジャー ピノ・ノワール ウィラメット・ヴァレー 2021',
    'オルカ・インターナショナル株式会社'
)
on conflict (url) do nothing;

-- The importer requires the incoming citation to equal the stored profile citation.
update public.wine_cuvees as cuvee
set profile_source_id = official_source.id
from public.producers as producer, public.sources as old_source, public.sources as official_source
where cuvee.producer_id = producer.id
    and producer.slug = 'forager-wines'
    and cuvee.slug = 'forager-willamette-valley-pinot-noir'
    and cuvee.profile_source_id = old_source.id
    and old_source.url = 'https://cocos.co.jp/c/area/61009881_r'
    and official_source.url = 'https://www.orca-international.com/client/orca/ckfinder/files/ScenicRoot/Forager_PinotNoirWillamateValley_2021.pdf';
