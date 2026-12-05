update public.badge_definitions as badge
set name_ja = label.name_ja || 'の物語',
    description_ja = label.name_ja || 'のワインを初めて記録する',
    geography_name_ja = label.name_ja
from (values
    ('region-napa-valley', 'ナパ・ヴァレー'),
    ('region-willamette-valley', 'ウィラメット・ヴァレー')
) as label(slug, name_ja)
where badge.slug = label.slug;
