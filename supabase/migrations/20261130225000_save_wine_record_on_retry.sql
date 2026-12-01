-- Retry the same record without rewriting its captured bottle, story, or tasting date.
alter table public.wine_records
    add column save_attempt integer not null default 0 check (save_attempt >= 0);

create function public.save_wine_record(record_input jsonb, attempt_number integer)
returns setof public.wine_records
language sql
security invoker
set search_path = ''
as $$
    insert into public.wine_records as saved (
        id, user_id, photo_path, cuvee_id, wine_id, story_id,
        manual_wine_name, manual_producer_name, harvest_year, is_non_vintage,
        stars, body_weight, mouthfeel, acidity, note, tasted_on, save_attempt
    )
    select
        input.id, input.user_id, input.photo_path, input.cuvee_id, input.wine_id, input.story_id,
        input.manual_wine_name, input.manual_producer_name, input.harvest_year, coalesce(input.is_non_vintage, false),
        input.stars, input.body_weight, input.mouthfeel, input.acidity, input.note, input.tasted_on, attempt_number
    from jsonb_populate_record(null::public.wine_records, record_input) as input
    where input.user_id = (select auth.uid()) and attempt_number > 0
    on conflict (id) do update set
        stars = excluded.stars,
        body_weight = excluded.body_weight,
        mouthfeel = excluded.mouthfeel,
        acidity = excluded.acidity,
        note = excluded.note,
        save_attempt = excluded.save_attempt
    where saved.user_id = excluded.user_id
      and saved.save_attempt < excluded.save_attempt
      and row(
          saved.photo_path, saved.cuvee_id, saved.wine_id, saved.story_id,
          saved.manual_wine_name, saved.manual_producer_name, saved.harvest_year, saved.is_non_vintage
      ) is not distinct from row(
          excluded.photo_path, excluded.cuvee_id, excluded.wine_id, excluded.story_id,
          excluded.manual_wine_name, excluded.manual_producer_name, excluded.harvest_year, excluded.is_non_vintage
      )
    returning saved.*;
$$;

revoke execute on function public.save_wine_record(jsonb, integer) from public, anon, authenticated, service_role;
grant execute on function public.save_wine_record(jsonb, integer) to authenticated;
