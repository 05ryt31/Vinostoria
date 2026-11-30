create function vinostoria_private.normalize_wine_label(label_part text)
returns text
language sql
immutable
strict
set search_path = ''
return btrim(regexp_replace(
    lower(normalize(regexp_replace(normalize(label_part, NFKD), U&'[\0300-\036F]', '', 'g'), NFC)),
    U&'[^[:alnum:]\3041-\3096\309D-\309F\30A1-\30FA\30FC-\30FF\3400-\9FFF]+', ' ', 'g'
));

revoke all on function vinostoria_private.normalize_wine_label(text)
    from public, anon, authenticated, service_role;
grant execute on function vinostoria_private.normalize_wine_label(text) to authenticated;

create function public.match_wine_label(label_lines text[], label_vintage smallint default null)
returns table (
    id uuid,
    producer text,
    wine_name text,
    vintage smallint,
    region text,
    is_exact boolean
)
language plpgsql
stable
security invoker
set search_path = ''
rows 3
as $$
declare
    label_phrase text;
    label_line_sequence text;
begin
    if label_lines is null or cardinality(label_lines) not between 1 and 32
        or array_ndims(label_lines) <> 1
        or (label_vintage is not null and label_vintage not between 1800 and 2099) then
        return;
    end if;

    if exists (
        select 1 from unnest(label_lines) as lines(line)
        where octet_length(lines.line) > 480 or char_length(lines.line) > 160
    ) then
        return;
    end if;

    with normalized_lines as materialized (
        select vinostoria_private.normalize_wine_label(lines.line) as line, lines.position
        from unnest(label_lines) with ordinality as lines(line, position)
    )
    select string_agg(lines.line, ' ' order by lines.position), string_agg(lines.line, '|' order by lines.position)
    into label_phrase, label_line_sequence
    from normalized_lines as lines
    where lines.line <> '';

    if label_phrase is null then
        return;
    end if;
    label_phrase := ' ' || label_phrase || ' ';
    label_line_sequence := '|' || label_line_sequence || '|';

    return query
    with producer_evidence as materialized (
        select p.id, coalesce(p.name_ja, p.name) as display_name, array[p.name, p.name_ja] as names, exists (
            select 1 from unnest(array[p.name, p.name_ja]) as names(name)
            where strpos(label_phrase, ' ' || vinostoria_private.normalize_wine_label(names.name) || ' ') > 0
        ) as producer_matches
        from public.producers as p
    ), evidence as materialized (
        select w.id,
            p.display_name as producer,
            coalesce(w.name_ja, w.name) as wine_name,
            w.vintage,
            coalesce(r.name_ja, r.name) as region,
            p.names as producer_names,
            array[w.name, w.name_ja] as wine_names,
            p.producer_matches,
            exists (
                select 1 from unnest(array[w.name, w.name_ja]) as names(name)
                where strpos(label_phrase, ' ' || vinostoria_private.normalize_wine_label(names.name) || ' ') > 0
            ) as wine_matches,
            coalesce(w.vintage = label_vintage, false) as vintage_matches
        from public.wines as w
        join producer_evidence as p on p.id = w.producer_id
        join public.regions as r on r.id = w.region_id
    ), matches as (
        select e.*, e.producer_matches and e.wine_matches and e.vintage_matches as same_vintage_phrase_match
        from evidence as e
        where e.producer_matches or e.wine_matches
    ), ranked as (
        select m.*, count(*) filter (where m.same_vintage_phrase_match) over () = 1 as unique_vintage_phrase_match
        from matches as m
    )
    select ranked.id, ranked.producer, ranked.wine_name, ranked.vintage, ranked.region,
        case when ranked.same_vintage_phrase_match and ranked.unique_vintage_phrase_match then
            exists (
                select 1 from unnest(ranked.producer_names) as names(name)
                where label_line_sequence ~ ('[|]' || replace(vinostoria_private.normalize_wine_label(names.name), ' ', '[ |]') || '[|]')
            ) and exists (
                select 1 from unnest(ranked.wine_names) as names(name)
                where label_line_sequence ~ ('[|]' || replace(vinostoria_private.normalize_wine_label(names.name), ' ', '[ |]') || '[|]')
            )
        else false end
    from ranked
    order by ranked.same_vintage_phrase_match desc,
        (ranked.producer_matches::int + ranked.wine_matches::int) desc,
        ranked.vintage_matches desc,
        ranked.vintage desc nulls last,
        ranked.id
    limit 3;
end;
$$;

revoke all on function public.match_wine_label(text[], smallint)
    from public, anon, authenticated, service_role;
grant execute on function public.match_wine_label(text[], smallint) to authenticated;
