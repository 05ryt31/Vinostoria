begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;

select plan(6);

select ok(
    (select not public and allowed_mime_types = array['image/png']
     from storage.buckets where id = 'catalog-images'),
    'catalog images have a private PNG-only bucket'
);

insert into storage.objects (bucket_id, name)
values ('catalog-images', 'de100000-0000-4000-8000-000000000031.png'),
       ('catalog-images', 'unpublished/preview.png');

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

select * from finish();
rollback;
