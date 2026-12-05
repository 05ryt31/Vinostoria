begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;

select plan(13);

select ok(
    (select not public and allowed_mime_types = array['image/png']
     from storage.buckets where id = 'catalog-images'),
    'catalog images have a private PNG-only bucket'
);

insert into storage.objects (bucket_id, name)
values ('catalog-images', 'de100000-0000-4000-8000-000000000031.png'),
       ('catalog-images', 'unpublished/preview.png'),
       ('catalog-images', 'unpublished/replaced/de100000-0000-4000-8000-000000000031/' || repeat('a', 64) || '.png');

set local role anon;
select is((select count(*) from storage.objects where bucket_id = 'catalog-images'), 0::bigint,
    'unauthenticated clients cannot read catalog objects');

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"de100000-0000-4000-8000-000000000001","role":"authenticated","is_anonymous":true}';
select results_eq(
    $$select name from storage.objects where bucket_id = 'catalog-images'$$,
    $$values ('de100000-0000-4000-8000-000000000031.png'::text)$$,
    'authenticated guests can retrieve the published cuvee object only'
);
select throws_ok(
    $$insert into storage.objects (bucket_id, name)
      values ('catalog-images', 'de100000-0000-4000-8000-000000000032.png')$$,
    '42501', null, 'an authenticated client cannot upload catalog images'
);
select is_empty(
    $$update storage.objects set metadata = '{}' where bucket_id = 'catalog-images' returning name$$,
    'an authenticated client cannot replace catalog image metadata'
);
select is_empty(
    $$delete from storage.objects where bucket_id = 'catalog-images' returning name$$,
    'an authenticated client cannot delete catalog objects'
);

reset role;
select ok(
    (select relrowsecurity from pg_class
     where oid = 'vinostoria_private.catalog_image_replacement_locks'::regclass),
    'replacement locks have row-level security'
);
select ok(
    not has_function_privilege('anon', 'public.acquire_catalog_image_replacement_lock(uuid, uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public.acquire_catalog_image_replacement_lock(uuid, uuid)', 'execute')
    and not has_function_privilege('anon', 'public.release_catalog_image_replacement_lock(uuid, uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public.release_catalog_image_replacement_lock(uuid, uuid)', 'execute'),
    'only an operator can acquire or release a replacement lock'
);

set local role service_role;
select ok(
    public.acquire_catalog_image_replacement_lock(
        (select id from public.wine_cuvees order by id limit 1), 'de100000-0000-4000-8000-000000000041'
    ),
    'a service role can acquire a replacement lock'
);
select ok(
    not public.acquire_catalog_image_replacement_lock(
        (select id from public.wine_cuvees order by id limit 1), 'de100000-0000-4000-8000-000000000042'
    ),
    'a second operator cannot acquire the same lock'
);
select ok(
    not public.release_catalog_image_replacement_lock(
        (select id from public.wine_cuvees order by id limit 1), 'de100000-0000-4000-8000-000000000042'
    ),
    'an unrelated operation cannot release the lock'
);
select ok(
    public.release_catalog_image_replacement_lock(
        (select id from public.wine_cuvees order by id limit 1), 'de100000-0000-4000-8000-000000000041'
    ),
    'the operation that acquired the lock can release it'
);
select ok(
    public.acquire_catalog_image_replacement_lock(
        (select id from public.wine_cuvees order by id limit 1), 'de100000-0000-4000-8000-000000000042'
    ),
    'another operation can acquire the released lock'
);

reset role;
select * from finish();
rollback;
