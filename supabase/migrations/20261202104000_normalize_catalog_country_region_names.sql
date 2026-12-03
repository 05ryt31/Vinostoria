update public.regions as region
set name_ja = country.name_ja
from public.countries as country
where region.country_code = country.code
    and region.parent_region_id is null
    and (region.country_code, region.slug) in (
        ('CL', 'chile'),
        ('NZ', 'new-zealand'),
        ('ZA', 'south-africa')
    )
    and region.name_ja = country.name_ja || '（国表記）';
