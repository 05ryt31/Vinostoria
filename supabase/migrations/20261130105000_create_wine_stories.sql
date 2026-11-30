create table public.wine_stories (
    id uuid primary key default gen_random_uuid(),
    cuvee_id uuid not null references public.wine_cuvees (id),
    wine_id uuid,
    wine_vintage_key smallint,
    created_at timestamptz not null default now(),
    draft_updated_at timestamptz not null default now(),
    published_at timestamptz,
    foreign key (wine_id, cuvee_id, wine_vintage_key) references public.wines (id, cuvee_id, vintage_key),
    check ((wine_id is null) = (wine_vintage_key is null))
);

create table public.wine_story_cards (
    story_id uuid not null references public.wine_stories (id) on delete cascade,
    theme text not null check (theme in ('grape', 'land', 'maker', 'glass')),
    body text not null check (body ~ U&'[^[:space:]\3000]'),
    plain_wording text check (plain_wording ~ U&'[^[:space:]\3000]'),
    discovery_number smallint check (discovery_number between 1 and 3),
    discovery_text text check (discovery_text ~ U&'[^[:space:]\3000]'),
    tasting_focus text check (tasting_focus ~ U&'[^[:space:]\3000]'),
    source_id uuid not null references public.sources (id),
    primary key (story_id, theme),
    unique (story_id, discovery_number),
    check ((discovery_number is null) = (discovery_text is null)),
    check ((theme = 'glass') = (tasting_focus is not null)),
    check (theme <> 'glass' or discovery_number is null)
);

create index wine_stories_published_idx on public.wine_stories (cuvee_id, wine_id, published_at desc)
    where published_at is not null;
create index wine_story_cards_source_idx on public.wine_story_cards (source_id);

alter table public.wine_stories enable row level security;
alter table public.wine_story_cards enable row level security;

revoke all on table public.wine_stories, public.wine_story_cards from public, anon, authenticated, service_role;
grant select on table public.wine_stories, public.wine_story_cards to authenticated;
grant select, insert, update, delete on table public.wine_stories, public.wine_story_cards to service_role;

create policy authenticated_published_stories on public.wine_stories
    for select to authenticated using (published_at is not null);
create policy authenticated_published_story_cards on public.wine_story_cards
    for select to authenticated using (
        exists (
            select 1 from public.wine_stories as story
            where story.id = story_id and story.published_at is not null
        )
    );

create function vinostoria_private.guard_wine_story_revision()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if tg_op <> 'INSERT' and old.published_at is not null then
        raise exception 'Published wine stories are immutable' using errcode = '23514';
    end if;
    if tg_op = 'DELETE' then
        return old;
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
        if tg_op = 'INSERT' or (
            select count(*) from public.wine_story_cards as card where card.story_id = new.id
        ) <> 4 then
            raise exception 'Publish a story only after adding all four themed cards' using errcode = '23514';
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

revoke all on function vinostoria_private.guard_wine_story_revision(),
    vinostoria_private.guard_wine_story_card_edit(), vinostoria_private.validate_record_story()
    from public, anon, authenticated, service_role;
