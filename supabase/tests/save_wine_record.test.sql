begin;

create extension if not exists pgtap with schema extensions;
set local search_path to public, extensions;
select plan(6);

insert into auth.users (id)
values ('af080000-0000-4000-8000-000000000001'), ('af080000-0000-4000-8000-000000000002');

select ok(
    not has_function_privilege('anon', 'public.save_wine_record(jsonb, integer)', 'execute'),
    'unauthenticated requests cannot save records'
);

set local role authenticated;
set local "request.jwt.claims" = '{"sub":"af080000-0000-4000-8000-000000000001","role":"authenticated"}';

select results_eq(
    $query$
        select stars, note, tasted_on, is_non_vintage
        from public.save_wine_record('{
            "id": "af080000-0000-4000-8000-000000000003",
            "user_id": "af080000-0000-4000-8000-000000000001",
            "photo_path": "af080000-0000-4000-8000-000000000001/af080000-0000-4000-8000-000000000003.jpg",
            "manual_wine_name": "First bottle", "manual_producer_name": "Maker",
            "stars": 4, "note": "initial", "body_weight": 0.25, "tasted_on": "2026-11-30"
        }', 1)
    $query$,
    $expected$ values (4::smallint, 'initial'::text, date '2026-11-30', false) $expected$,
    'first save defaults an omitted NV flag to false'
);

select results_eq(
    $query$
        select stars, note, body_weight, tasted_on
        from public.save_wine_record('{
            "id": "af080000-0000-4000-8000-000000000003",
            "user_id": "af080000-0000-4000-8000-000000000001",
            "photo_path": "af080000-0000-4000-8000-000000000001/af080000-0000-4000-8000-000000000003.jpg",
            "manual_wine_name": "First bottle", "manual_producer_name": "Maker", "is_non_vintage": false,
            "stars": 5, "tasted_on": "2026-12-01"
        }', 2)
    $query$,
    $expected$ values (5::smallint, null::text, null::double precision, date '2026-11-30') $expected$,
    'retry updates stars and clears optional values while retaining the original date'
);

select is_empty(
    $query$
        select id from public.save_wine_record('{
            "id": "af080000-0000-4000-8000-000000000003",
            "user_id": "af080000-0000-4000-8000-000000000001",
            "photo_path": "af080000-0000-4000-8000-000000000001/af080000-0000-4000-8000-000000000003.jpg",
            "manual_wine_name": "Another bottle", "manual_producer_name": "Maker", "is_non_vintage": false,
            "stars": 1, "tasted_on": "2026-12-01"
        }', 3)
    $query$,
    'a conflicting bottle cannot reuse the same save identifier'
);

select is_empty(
    $query$
        select id from public.save_wine_record('{
            "id": "af080000-0000-4000-8000-000000000003",
            "user_id": "af080000-0000-4000-8000-000000000001",
            "photo_path": "af080000-0000-4000-8000-000000000001/af080000-0000-4000-8000-000000000003.jpg",
            "manual_wine_name": "First bottle", "manual_producer_name": "Maker", "is_non_vintage": false,
            "stars": 4, "note": "first attempt arrived late", "tasted_on": "2026-11-30"
        }', 1)
    $query$,
    'a delayed first attempt cannot overwrite the latest tasting'
);

set local "request.jwt.claims" = '{"sub":"af080000-0000-4000-8000-000000000002","role":"authenticated"}';

select is_empty(
    $query$
        select id from public.save_wine_record('{
            "id": "af080000-0000-4000-8000-000000000003",
            "user_id": "af080000-0000-4000-8000-000000000002",
            "photo_path": "af080000-0000-4000-8000-000000000002/af080000-0000-4000-8000-000000000003.jpg",
            "manual_wine_name": "First bottle", "manual_producer_name": "Maker", "is_non_vintage": false,
            "stars": 1, "tasted_on": "2026-12-01"
        }', 1)
    $query$,
    'a different owner cannot write or receive an existing record on conflict'
);

select * from finish();
rollback;
