update public.badge_definitions
set description_ja = case slug
    when 'three-regions' then '異なる産地を3か所記録する'
    when 'five-regions' then '異なる産地を5か所記録する'
end || E'\n\n産地は国単位で数えます。'
where slug in ('three-regions', 'five-regions');
