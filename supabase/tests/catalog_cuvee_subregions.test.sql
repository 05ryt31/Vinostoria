begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;
select plan(17);

select set_config('test.region_reference', '{"countries":[],"regions":[],"grapes":[]}', true);
select set_config('test.region_entry', '{
  "country":"US","region":"california","grape":"chardonnay","style":"white",
  "producerSlug":"region-fixture","producer":"Region Fixture","producerJa":"産地試験用",
  "slug":"region-fixture-white","name":"Region Fixture White","nameJa":"産地試験ワイン",
  "cuveeProfile":{"country":"US","region":"california","grapes":["chardonnay"],"style":"white",
    "source":{"url":"https://example.com/region-fixture","title":"Wine specification","publisher":"Region Fixture"}}
}', true);

set local role service_role;
select is(public.install_expanded_wine_catalog(current_setting('test.region_reference')::jsonb,
    jsonb_build_array(current_setting('test.region_entry')::jsonb)), 0, 'legacy primary-region payload imports');
select is(
    (select region.slug from public.wine_cuvees as c join public.regions as region on region.id = c.region_id
     where c.slug = 'region-fixture-white'), 'california', 'the initial profile keeps the parent region'
);
select set_config('test.region_fixture_id',
    (select id::text from public.wine_cuvees where slug = 'region-fixture-white'), true);

select is(public.install_expanded_wine_catalog(current_setting('test.region_reference')::jsonb,
    jsonb_build_array(current_setting('test.region_entry')::jsonb || '{"cuveeSubregion":"napa-valley"}')), 0,
    'a sourced existing cuvée can acquire a child region');
select is(
    (select id::text from public.wine_cuvees where slug = 'region-fixture-white'),
    current_setting('test.region_fixture_id'), 'the original cuvée ID is preserved'
);
select results_eq(
    $$select leaf.country_code, parent.slug, leaf.slug, edition.region_id = leaf.id
      from public.wine_cuvees as c
      join public.wines as edition on edition.cuvee_id = c.id
      join public.regions as leaf on leaf.id = c.region_id
      join public.regions as parent on parent.id = leaf.parent_region_id
      where c.id::text = current_setting('test.region_fixture_id')$$,
    $$values ('US'::text,'california'::text,'napa-valley'::text,true)$$,
    'both the profile and its representative row use the confirmed path'
);
select is(public.install_expanded_wine_catalog(current_setting('test.region_reference')::jsonb,
    jsonb_build_array(current_setting('test.region_entry')::jsonb || '{"cuveeSubregion":"napa-valley"}')), 0,
    'the same child region can be reimported');
select is(public.install_expanded_wine_catalog(current_setting('test.region_reference')::jsonb,
    jsonb_build_array(current_setting('test.region_entry')::jsonb)), 0,
    'the previous payload still imports after the refinement');
select is(
    (select region.slug from public.wine_cuvees as c join public.regions as region on region.id = c.region_id
     where c.slug = 'region-fixture-white'), 'napa-valley', 'a parent-only import preserves the sourced child'
);

select throws_ok(
    $$select public.install_expanded_wine_catalog(current_setting('test.region_reference')::jsonb,
        jsonb_build_array(current_setting('test.region_entry')::jsonb || '{"cuveeSubregion":"sonoma"}'))$$,
    '22023', 'The catalog profile conflicts with the confirmed profile for the cuvée',
    'an unrelated sibling cannot replace the sourced child region'
);
select throws_ok(
    $$select public.install_expanded_wine_catalog(current_setting('test.region_reference')::jsonb,
        jsonb_build_array(current_setting('test.region_entry')::jsonb || '{"cuveeSubregion":"chablis"}'))$$,
    '22023', 'The cuvée subregion must belong to the entry country and parent region',
    'a subregion from another path is rejected'
);
select throws_ok(
    $$select public.install_expanded_wine_catalog(current_setting('test.region_reference')::jsonb,
        jsonb_build_array((current_setting('test.region_entry')::jsonb - 'cuveeProfile') || '{"cuveeSubregion":"napa-valley"}'))$$,
    '22023', 'A cuvée subregion requires a slug and a sourced cuvée profile',
    'a child region must be supported by a sourced profile'
);
reset role;

select is((select display_order::integer from public.badge_definitions where slug = 'region-napa-valley'),
    54, 'the Napa badge becomes available once a sourced cuvée is imported');

insert into auth.users (id) values ('1a110000-0000-4000-8000-000000000001');
set local role authenticated;
set local "request.jwt.claims" = '{"sub":"1a110000-0000-4000-8000-000000000001","role":"authenticated"}';
select is(
    (select vintage_key from public.save_wine_record(jsonb_build_object(
        'id', '1a110000-0000-4000-8000-000000000002', 'user_id', auth.uid(),
        'cuvee_id', current_setting('test.region_fixture_id')::uuid,
        'photo_path', auth.uid() || '/test.jpg', 'stars', 4, 'tasted_on', current_date), 1)),
    -1::smallint, 'a sourced Napa wine can be recorded without a known vintage'
);
select results_eq(
    $$select country_code, region_name, principal_region_name from public.wine_record_details
      where id = '1a110000-0000-4000-8000-000000000002'$$,
    $$values ('US'::text,'ナパ・ヴァレー'::text,'カリフォルニア'::text)$$,
    'record detail shows the precise region and retains the map parent'
);
select is(
    public.wine_map_progress()#>>'{0,regions,0,slug}', 'california',
    'the country map groups the entry under California'
);
select is(
    public.wine_map_progress()#>>'{0,subregions,0,slug}', 'napa-valley',
    'the grouped record is also visible as a Napa subregion'
);
select results_eq(
    $$select badge.slug from public.user_badges as award
      join public.badge_definitions as badge on badge.id = award.badge_id
      where badge.geography_country_code is not null order by badge.slug$$,
    $$values ('country-us'::text), ('region-napa-valley')$$,
    'the same save earns the country and Napa badges'
);

select * from finish();
rollback;
