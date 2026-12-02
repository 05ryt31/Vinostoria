create table vinostoria_private.user_story_reads (
    user_id uuid not null references auth.users (id) on delete cascade,
    cuvee_id uuid not null references public.wine_cuvees (id),
    vintage_key smallint not null check (vintage_key between -1 and 9999),
    story_id uuid not null references public.wine_stories (id),
    request_id uuid not null,
    primary key (user_id, cuvee_id, vintage_key),
    unique (user_id, request_id)
);

alter table vinostoria_private.user_story_reads enable row level security;
revoke all on vinostoria_private.user_story_reads from public, anon, authenticated, service_role;

alter table public.user_badges add column earned_story_request_id uuid;

create function public.complete_wine_story(p_story_id uuid, p_vintage_key smallint, p_request_id uuid)
returns table (display_order smallint, name_ja text, description_ja text)
language plpgsql
security definer
set search_path = ''
as $$
declare
    owner_id uuid := auth.uid();
    edition public.wine_stories%rowtype;
    prior_read vinostoria_private.user_story_reads%rowtype;
    known_reads bigint;
begin
    if owner_id is null then
        raise exception 'Sign-in required' using errcode = '42501';
    end if;
    if p_story_id is null or p_request_id is null or p_vintage_key is null or p_vintage_key not between -1 and 9999 then
        raise exception 'Invalid story completion' using errcode = '22023';
    end if;

    perform pg_advisory_xact_lock(hashtextextended('vinostoria.achievements:' || owner_id::text, 0));

    select * into prior_read
    from vinostoria_private.user_story_reads as read
    where read.user_id = owner_id and read.request_id = p_request_id;

    if found then
        if prior_read.story_id <> p_story_id or prior_read.vintage_key <> p_vintage_key then
            raise exception 'Story completion does not match the original request' using errcode = '22023';
        end if;
    else
        select * into edition
        from public.wine_stories as story
        where story.id = p_story_id and story.published_at is not null and story.retired_at is null;

        if not found or (edition.wine_id is not null and edition.wine_vintage_key <> p_vintage_key) then
            raise exception 'No published story matches this wine' using errcode = '22023';
        end if;

        insert into vinostoria_private.user_story_reads (user_id, cuvee_id, vintage_key, story_id, request_id)
        values (owner_id, edition.cuvee_id, p_vintage_key, p_story_id, p_request_id)
        on conflict (user_id, cuvee_id, vintage_key) do nothing;

        if not found then return; end if;

        select count(*) into known_reads
        from vinostoria_private.user_story_reads as read
        where read.user_id = owner_id and read.vintage_key >= 0;

        insert into public.user_badges (user_id, badge_id, earned_story_request_id)
        select owner_id, badge.id, p_request_id
        from (values ('first-story', true), ('five-stories', known_reads >= 5), ('ten-stories', known_reads >= 10))
            as rule(slug, reached)
        join public.badge_definitions as badge on badge.slug = rule.slug and badge.display_order is not null
        where rule.reached
        on conflict do nothing;
    end if;

    return query
        select badge.display_order, badge.name_ja, badge.description_ja
        from public.user_badges as owned
        join public.badge_definitions as badge on badge.id = owned.badge_id
        where owned.user_id = owner_id and owned.earned_story_request_id = p_request_id
        order by badge.display_order;
end;
$$;

revoke all on function public.complete_wine_story(uuid, smallint, uuid) from public, anon, authenticated, service_role;
grant execute on function public.complete_wine_story(uuid, smallint, uuid) to authenticated;
