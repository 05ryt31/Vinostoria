\set ON_ERROR_STOP on
begin read only;

\if :{?inactive_before}
\else
select current_timestamp - interval '90 days' as inactive_before \gset
\endif

with inactive_guests as (
    select guest.id
    from auth.users as guest
    where guest.is_anonymous is true
        and greatest(guest.created_at, guest.last_sign_in_at) <= :'inactive_before'::timestamptz
), activity as (
    select
        guest.id,
        exists (
            select from auth.identities as identity
            where identity.user_id = guest.id and identity.provider <> 'anonymous'
        ) as has_identity,
        exists (
            select from public.wine_records as record where record.user_id = guest.id
        ) as has_record,
        exists (
            select from storage.objects as photo
            where photo.owner_id = guest.id::text
                or (
                    photo.bucket_id = 'bottle-photos'
                    and split_part(photo.name, '/', 1) = guest.id::text
                )
        ) as has_object,
        exists (
            select from public.scan_attempts as attempt where attempt.user_id = guest.id
        ) as has_scan_attempt
    from inactive_guests as guest
)
select
    count(*) as inactive_anonymous_accounts,
    count(*) filter (where has_identity) as accounts_with_linked_identity,
    count(*) filter (where has_record) as accounts_with_records,
    count(*) filter (where has_object) as accounts_with_storage_objects,
    count(*) filter (where has_scan_attempt) as accounts_with_scan_attempts,
    count(*) filter (
        where not (has_identity or has_record or has_object or has_scan_attempt)
    ) as accounts_without_saved_activity
from activity;

rollback;
