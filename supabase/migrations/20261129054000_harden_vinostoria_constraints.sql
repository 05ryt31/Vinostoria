alter table public.countries
    alter column name_ja drop not null,
    add constraint countries_name_nonblank check (name ~ U&'[^[:space:]\3000]'),
    add constraint countries_name_ja_nonblank check (name_ja ~ U&'[^[:space:]\3000]');

alter table public.regions
    alter column name_ja drop not null,
    add constraint regions_name_nonblank check (name ~ U&'[^[:space:]\3000]'),
    add constraint regions_name_ja_nonblank check (name_ja ~ U&'[^[:space:]\3000]');

alter table public.grape_varieties
    alter column name_ja drop not null,
    add constraint grape_varieties_name_nonblank check (name ~ U&'[^[:space:]\3000]'),
    add constraint grape_varieties_name_ja_nonblank check (name_ja ~ U&'[^[:space:]\3000]');

alter table public.producers
    alter column name_ja drop not null,
    add constraint producers_name_nonblank check (name ~ U&'[^[:space:]\3000]'),
    add constraint producers_name_ja_nonblank check (name_ja ~ U&'[^[:space:]\3000]');

alter table public.wines
    alter column name_ja drop not null,
    add constraint wines_name_nonblank check (name ~ U&'[^[:space:]\3000]'),
    add constraint wines_name_ja_nonblank check (name_ja ~ U&'[^[:space:]\3000]');

alter table public.badge_definitions
    add constraint badge_definitions_name_ja_nonblank check (name_ja ~ U&'[^[:space:]\3000]');

alter table public.wine_terms
    add constraint wine_terms_term_nonblank check (term ~ U&'[^[:space:]\3000]'),
    add constraint wine_terms_definition_nonblank check (definition ~ U&'[^[:space:]\3000]');

alter table public.sources
    alter column url drop not null,
    add constraint sources_url_nonblank check (url ~ U&'[^[:space:]\3000]');

create schema vinostoria_private;

create function vinostoria_private.is_owned_bottle_photo_path(owner_id uuid, object_name text)
returns boolean
language sql
immutable
strict
set search_path = ''
return object_name ~ ('^' || owner_id::text || '/[A-Za-z0-9_-][A-Za-z0-9._-]*$');

revoke all on schema vinostoria_private from public, anon, authenticated, service_role;
revoke all on function vinostoria_private.is_owned_bottle_photo_path(uuid, text)
    from public, anon, authenticated, service_role;

grant usage on schema vinostoria_private to authenticated, service_role;
grant execute on function vinostoria_private.is_owned_bottle_photo_path(uuid, text)
    to authenticated, service_role;

alter table public.wine_records
    alter column tasted_on drop default,
    drop constraint wine_records_note_check,
    add constraint wine_records_note_oneline
        check (note !~ U&'[\000A\000B\000C\000D\0085\2028\2029]'),
    add constraint wine_records_note_length check (char_length(note) <= 140),
    drop constraint wine_records_owned_photo,
    add constraint wine_records_owned_photo
        check (vinostoria_private.is_owned_bottle_photo_path(user_id, photo_path));

update storage.buckets
set file_size_limit = 20 * 1024 * 1024,
    allowed_mime_types = array['image/jpeg', 'image/png', 'image/heic', 'image/heif', 'image/webp']
where id = 'bottle-photos';

alter policy own_bottle_photos on storage.objects
    using (
        bucket_id = 'bottle-photos'
        and vinostoria_private.is_owned_bottle_photo_path((select auth.uid()), name)
    )
    with check (
        bucket_id = 'bottle-photos'
        and vinostoria_private.is_owned_bottle_photo_path((select auth.uid()), name)
    );
