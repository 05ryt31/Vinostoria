create table public.wine_stories (
    id uuid primary key default gen_random_uuid(),
    cuvee_id uuid not null references public.wine_cuvees (id),
    wine_id uuid,
    wine_vintage_key smallint,
    created_at timestamptz not null default now(),
    draft_updated_at timestamptz not null default now(),
    published_at timestamptz,
    published_by uuid,
    retired_at timestamptz,
    superseded_by uuid references public.wine_stories (id),
    foreign key (wine_id, cuvee_id, wine_vintage_key) references public.wines (id, cuvee_id, vintage_key),
    check ((wine_id is null) = (wine_vintage_key is null)),
    check (published_at is not null or (published_by is null and retired_at is null)),
    check (retired_at is not null or superseded_by is null)
);

create table public.wine_story_cards (
    story_id uuid not null references public.wine_stories (id) on delete cascade,
    theme text not null check (theme in ('grape', 'land', 'maker', 'glass')),
    body text not null check (body ~ U&'[^[:space:]\3000]' and char_length(body) <= 200),
    plain_wording text check (plain_wording ~ U&'[^[:space:]\3000]' and char_length(plain_wording) <= 80),
    discovery_number smallint check (discovery_number between 1 and 3),
    discovery_text text check (discovery_text ~ U&'[^[:space:]\3000]' and char_length(discovery_text) <= 80),
    tasting_focus text check (tasting_focus ~ U&'[^[:space:]\3000]' and char_length(tasting_focus) <= 80),
    source_id uuid not null references public.sources (id),
    primary key (story_id, theme),
    unique (story_id, discovery_number),
    check ((discovery_number is null) = (discovery_text is null)),
    check ((theme = 'glass') = (tasting_focus is not null)),
    check (theme <> 'glass' or discovery_number is null)
);

create index wine_stories_published_idx on public.wine_stories (cuvee_id, wine_id, published_at desc)
    where published_at is not null and retired_at is null;
create index wine_story_cards_source_idx on public.wine_story_cards (source_id);

alter table public.wine_stories enable row level security;
alter table public.wine_story_cards enable row level security;

revoke all on table public.wine_stories, public.wine_story_cards from public, anon, authenticated, service_role;
grant select (id, cuvee_id, wine_id, wine_vintage_key, created_at, draft_updated_at, published_at, retired_at)
    on table public.wine_stories to authenticated;
grant select on table public.wine_story_cards to authenticated;
grant select, insert, update, delete on table public.wine_stories, public.wine_story_cards to service_role;

create policy authenticated_published_stories on public.wine_stories
    for select to authenticated using (published_at is not null and retired_at is null);
create policy authenticated_published_story_cards on public.wine_story_cards
    for select to authenticated using (
        exists (
            select 1 from public.wine_stories as story
            where story.id = story_id and story.published_at is not null and story.retired_at is null
        )
    );

create function vinostoria_private.guard_wine_story_revision()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
    card_count bigint;
    discovery_count bigint;
    last_discovery smallint;
begin
    if tg_op = 'DELETE' then
        if old.published_at is not null then
            raise exception 'Published wine stories cannot be deleted' using errcode = '23514';
        end if;
        return old;
    end if;
    if tg_op = 'UPDATE' and old.published_at is not null then
        if new.retired_at is null
            or (to_jsonb(new) - array['retired_at', 'superseded_by'])
                is distinct from (to_jsonb(old) - array['retired_at', 'superseded_by'])
            or (old.retired_at is not null and new.retired_at is distinct from old.retired_at)
            or (old.superseded_by is not null and new.superseded_by is distinct from old.superseded_by)
        then
            raise exception 'Published content and retirement history are immutable' using errcode = '23514';
        end if;

        if new.superseded_by is distinct from old.superseded_by then
            perform 1 from public.wine_stories as replacement
            where replacement.id = new.superseded_by
                and replacement.cuvee_id = old.cuvee_id
                and replacement.wine_id is not distinct from old.wine_id
                and replacement.published_at > old.published_at
                and replacement.retired_at is null
            for share;
            if not found then
                raise exception 'The replacement must be a later active edition of the same scope' using errcode = '23514';
            end if;
        end if;
        if old.retired_at is null then
            new.retired_at := clock_timestamp();
        end if;
        return new;
    end if;
    if new.retired_at is not null or new.superseded_by is not null then
        raise exception 'Publish a wine story before withdrawing it' using errcode = '23514';
    end if;
    if new.wine_id is null then
        new.wine_vintage_key := null;
    else
        select wine.vintage_key into new.wine_vintage_key
        from public.wines as wine
        where wine.id = new.wine_id and wine.cuvee_id = new.cuvee_id;
        if not found then
            raise exception 'The exact vintage and cuvée must agree' using errcode = '23514';
        end if;
    end if;
    if new.published_at is not null then
        select count(*), count(card.discovery_number), max(card.discovery_number)
        into card_count, discovery_count, last_discovery
        from public.wine_story_cards as card
        where card.story_id = new.id;
        if tg_op = 'INSERT' or card_count <> 4 then
            raise exception 'Publish a story only after adding all four themed cards' using errcode = '23514';
        end if;
        if discovery_count = 0 or last_discovery <> discovery_count then
            raise exception 'Publish a story with one to three consecutive discoveries starting at one' using errcode = '23514';
        end if;
        new.published_at := statement_timestamp();
    end if;
    return new;
end;
$$;

create function vinostoria_private.guard_wine_story_card_edit()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
    target_story_id uuid;
begin
    if tg_op = 'UPDATE' and new.story_id <> old.story_id then
        raise exception 'A card cannot be moved to another wine story' using errcode = '23514';
    end if;
    target_story_id := case when tg_op = 'DELETE' then old.story_id else new.story_id end;
    update public.wine_stories
    set draft_updated_at = statement_timestamp()
    where id = target_story_id and published_at is null;
    if not found and exists (
        select 1 from public.wine_stories where id = target_story_id
    ) then
        raise exception 'Published wine story cards are immutable' using errcode = '23514';
    end if;
    return case when tg_op = 'DELETE' then old else new end;
end;
$$;

create trigger guard_wine_story_revision
    before insert or update or delete on public.wine_stories
    for each row execute function vinostoria_private.guard_wine_story_revision();
create trigger guard_wine_story_card_edit
    before insert or update or delete on public.wine_story_cards
    for each row execute function vinostoria_private.guard_wine_story_card_edit();

alter table public.wine_records add column story_id uuid references public.wine_stories (id);
create index wine_records_story_idx on public.wine_records (story_id) where story_id is not null;

create function vinostoria_private.validate_record_story()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.story_id is not null and not exists (
        select 1 from public.wine_stories as story
        where story.id = new.story_id and story.published_at is not null
          and story.cuvee_id = new.cuvee_id and (story.wine_id is null or story.wine_id = new.wine_id)
    ) then
        raise exception 'A record can only link a published story that matches its wine' using errcode = '23514';
    end if;
    return new;
end;
$$;

create trigger validate_record_story
    before insert or update of story_id, cuvee_id, wine_id on public.wine_records
    for each row execute function vinostoria_private.validate_record_story();

create function public.current_wine_story(p_cuvee_id uuid, p_wine_id uuid default null)
returns uuid
language sql
stable
security invoker
set search_path = ''
as $$
    select story.id
    from public.wine_stories as story
    where story.cuvee_id = p_cuvee_id
        and (story.wine_id = p_wine_id or story.wine_id is null)
        and story.published_at is not null and story.retired_at is null
        and (p_wine_id is null or exists (
            select 1 from public.wines as wine
            where wine.id = p_wine_id and wine.cuvee_id = p_cuvee_id
        ))
    order by (story.wine_id is not null) desc, story.published_at desc, story.id
    limit 1;
$$;

create function public.saved_wine_story(p_record_id uuid)
returns table (edition_id uuid, status text)
language sql
stable
security definer
set search_path = ''
as $$
    with recursive lineage as (
        select story.id, story.retired_at, story.superseded_by, false as replaced
        from public.wine_records as record
        join public.wine_stories as story on story.id = record.story_id
        where record.id = p_record_id and record.user_id = (select auth.uid())
            and story.published_at is not null

        union all

        select replacement.id, replacement.retired_at, replacement.superseded_by, true
        from lineage
        join public.wine_stories as replacement on replacement.id = lineage.superseded_by
        where lineage.retired_at is not null
    )
    select case when retired_at is null then id end,
        case
            when retired_at is not null then 'withdrawn'
            when replaced then 'updated'
            else 'original'
        end
    from lineage
    where retired_at is null or superseded_by is null;
$$;

revoke all on function vinostoria_private.guard_wine_story_revision(),
    vinostoria_private.guard_wine_story_card_edit(), vinostoria_private.validate_record_story()
    from public, anon, authenticated, service_role;
revoke all on function public.current_wine_story(uuid, uuid), public.saved_wine_story(uuid)
    from public, anon, authenticated, service_role;
grant execute on function public.current_wine_story(uuid, uuid), public.saved_wine_story(uuid) to authenticated;
