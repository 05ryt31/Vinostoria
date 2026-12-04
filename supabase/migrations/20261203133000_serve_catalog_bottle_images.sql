insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('catalog-images', 'catalog-images', false, 4000000, array['image/png'])
on conflict (id) do nothing;

drop policy if exists read_catalog_bottle_images on storage.objects;
create policy read_catalog_bottle_images on storage.objects
    for select to authenticated
    using (
        bucket_id = 'catalog-images'
        and name ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.png$'
    );
