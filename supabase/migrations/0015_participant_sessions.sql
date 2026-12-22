-- Participant ids are public identifiers: they appear in cards, votes and the
-- participant list. Acting as a participant now requires a secret session token,
-- issued once by rb_create_room / rb_join_room and stored only as a hash.
--
-- Table reads move behind the same check. Clients no longer SELECT the tables or
-- receive row payloads over Realtime: each mutation broadcasts a content-free
-- "changed" signal and clients re-read rb_get_room_state with their token.

-- Fail the migration, rather than every later write, if broadcast is unavailable.
do $$
begin
  if to_regprocedure('realtime.send(jsonb, text, text, boolean)') is null then
    raise exception 'realtime.send(jsonb, text, text, boolean) is required';
  end if;
end$$;

-- ---------------------------------------------------------------------------
-- Session secrets
-- ---------------------------------------------------------------------------

create table public.rb_participant_secrets (
  participant_id uuid primary key references public.rb_participants(id) on delete cascade,
  token_hash     bytea not null
);
alter table public.rb_participant_secrets enable row level security;
revoke all on table public.rb_participant_secrets from public, anon, authenticated;

-- 244 random bits, so a plain SHA-256 is enough at rest.
create function public._rb_issue_token(p_participant_id uuid)
returns text language plpgsql set search_path = '' as $$
declare
  v_token text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
begin
  insert into public.rb_participant_secrets (participant_id, token_hash)
    values (p_participant_id, sha256(convert_to(v_token, 'UTF8')));
  return v_token;
end;
$$;

-- Returns the participant's room id, or raises. An unknown id and a wrong token
-- are indistinguishable to the caller.
create function public._rb_authenticate(p_participant_id uuid, p_token text)
returns uuid language plpgsql stable set search_path = '' as $$
declare
  v_room_id uuid;
begin
  select p.room_id into v_room_id
    from public.rb_participants p
    join public.rb_participant_secrets s on s.participant_id = p.id
    where p.id = p_participant_id
      and s.token_hash = sha256(convert_to(p_token, 'UTF8'));
  if v_room_id is null then
    raise exception 'not_in_room' using errcode = 'P0001';
  end if;
  return v_room_id;
end;
$$;

create function public._rb_authenticate_facilitator(p_participant_id uuid, p_token text)
returns uuid language plpgsql stable set search_path = '' as $$
declare
  v_room_id uuid := public._rb_authenticate(p_participant_id, p_token);
begin
  if not public._rb_is_facilitator(p_participant_id) then
    raise exception 'not_facilitator' using errcode = 'P0001';
  end if;
  return v_room_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Change signal. Every mutating RPC ends with _rb_bump_activity.
-- ---------------------------------------------------------------------------

create or replace function public._rb_bump_activity(p_room_id uuid)
returns void language sql as $$
  update public.rb_rooms set last_activity_at = clock_timestamp() where id = p_room_id;
  -- Public topic, so the payload must stay empty.
  select realtime.send('{}'::jsonb, 'changed', 'room:' || p_room_id::text, false);
$$;

-- ---------------------------------------------------------------------------
-- Drop every signature that identified the caller by id alone
-- ---------------------------------------------------------------------------

drop function public.rb_get_room_state(uuid, uuid);
drop function public.rb_cards_visible(uuid);
drop function public.rb_create_room(text);
drop function public.rb_join_room(text, text);
drop function public.rb_add_card(uuid, text, text);
drop function public.rb_edit_card(uuid, uuid, text);
drop function public.rb_delete_card(uuid, uuid);
drop function public.rb_cast_vote(uuid, uuid);
drop function public.rb_revoke_vote(uuid, uuid);
drop function public.rb_start_timer(uuid, int);
drop function public.rb_stop_timer(uuid);
drop function public.rb_set_anonymous_mode(uuid, boolean);
drop function public.rb_reveal_authors(uuid);
drop function public.rb_set_votes_per_user(uuid, int);
drop function public.rb_end_room(uuid);
-- Superseded by _rb_authenticate.
drop function public._rb_room_for_participant(uuid);
drop function public._rb_participant_in_room(uuid, uuid);

-- ---------------------------------------------------------------------------
-- Rooms
-- ---------------------------------------------------------------------------

create function public.rb_create_room(p_display_name text)
returns table(room_id uuid, code text, participant_id uuid, participant_token text)
language plpgsql security definer set search_path = public as $$
declare
  v_room_id uuid;
  v_code text;
  v_participant_id uuid;
begin
  v_code := public._rb_generate_room_code();
  insert into public.rb_rooms (code) values (v_code) returning id into v_room_id;
  insert into public.rb_participants (room_id, display_name, is_facilitator)
    values (v_room_id, p_display_name, true)
    returning id into v_participant_id;
  update public.rb_rooms set facilitator_id = v_participant_id where id = v_room_id;
  return query select v_room_id, v_code, v_participant_id, public._rb_issue_token(v_participant_id);
end;
$$;

create function public.rb_join_room(p_code text, p_display_name text)
returns table(room_id uuid, participant_id uuid, participant_token text)
language plpgsql security definer set search_path = public as $$
declare
  v_room_id uuid;
  v_participant_id uuid;
begin
  select id into v_room_id from public.rb_rooms where code = p_code and ended_at is null;
  if v_room_id is null then
    raise exception 'room_not_found' using errcode = 'P0001';
  end if;
  insert into public.rb_participants (room_id, display_name)
    values (v_room_id, p_display_name)
    returning id into v_participant_id;
  perform public._rb_bump_activity(v_room_id);
  return query select v_room_id, v_participant_id, public._rb_issue_token(v_participant_id);
end;
$$;

-- Resolves a room code for the holder of a session in that room.
create function public.rb_resolve_room(p_code text, p_participant_id uuid, p_token text)
returns uuid
language plpgsql stable security definer set search_path = public as $$
declare
  v_room_id uuid;
begin
  select id into v_room_id from public.rb_rooms where code = p_code;
  if v_room_id is null then
    raise exception 'room_not_found' using errcode = 'P0001';
  end if;
  if public._rb_authenticate(p_participant_id, p_token) <> v_room_id then
    raise exception 'not_in_room' using errcode = 'P0001';
  end if;
  return v_room_id;
end;
$$;

-- Cards in the caller's room, with other authors redacted under anonymous mode.
create function public.rb_cards_visible(p_participant_id uuid, p_token text)
returns table(
  id uuid,
  room_id uuid,
  column_key text,
  author_id uuid,
  body text,
  created_at timestamptz,
  updated_at timestamptz
)
language plpgsql stable security definer set search_path = public as $$
declare
  v_room_id uuid := public._rb_authenticate(p_participant_id, p_token);
begin
  return query
    select
      c.id,
      c.room_id,
      c.column_key,
      case
        when r.anonymous_mode and not r.authors_revealed and c.author_id <> p_participant_id then null
        else c.author_id
      end,
      c.body,
      c.created_at,
      c.updated_at
    from public.rb_cards c
    join public.rb_rooms r on r.id = c.room_id
    where c.room_id = v_room_id;
end;
$$;

create function public.rb_get_room_state(p_participant_id uuid, p_token text)
returns table(
  room jsonb,
  participants jsonb,
  cards jsonb,
  votes jsonb
)
language plpgsql stable security definer set search_path = public as $$
declare
  v_room_id uuid := public._rb_authenticate(p_participant_id, p_token);
begin
  return query select
    (select to_jsonb(r) from public.rb_rooms r where r.id = v_room_id),
    (select coalesce(jsonb_agg(p order by p.joined_at, p.id), '[]'::jsonb) from public.rb_participants p where p.room_id = v_room_id),
    (select coalesce(jsonb_agg(cv), '[]'::jsonb) from public.rb_cards_visible(p_participant_id, p_token) cv),
    (select coalesce(jsonb_agg(v), '[]'::jsonb) from public.rb_votes v where v.room_id = v_room_id);
end;
$$;

-- ---------------------------------------------------------------------------
-- Cards
-- ---------------------------------------------------------------------------

create function public.rb_add_card(
  p_participant_id uuid,
  p_token text,
  p_column_key text,
  p_body text
) returns public.rb_cards
language plpgsql security definer set search_path = public as $$
declare
  v_room_id uuid := public._rb_authenticate(p_participant_id, p_token);
  v_card public.rb_cards;
begin
  perform public._rb_rate_limit_check(p_participant_id, 'add_card', 30);
  if not public._rb_room_active(v_room_id) then raise exception 'room_ended' using errcode = 'P0001'; end if;
  insert into public.rb_cards (room_id, column_key, author_id, body)
    values (v_room_id, p_column_key, p_participant_id, p_body)
    returning * into v_card;
  perform public._rb_bump_activity(v_room_id);
  return v_card;
end;
$$;

create function public.rb_edit_card(
  p_participant_id uuid,
  p_token text,
  p_card_id uuid,
  p_body text
) returns public.rb_cards
language plpgsql security definer set search_path = public as $$
declare
  v_room_id uuid := public._rb_authenticate(p_participant_id, p_token);
  v_card public.rb_cards;
begin
  select * into v_card from public.rb_cards where id = p_card_id and room_id = v_room_id;
  if v_card.id is null then
    raise exception 'card_not_found' using errcode = 'P0001';
  end if;
  if v_card.author_id <> p_participant_id then
    raise exception 'not_card_owner' using errcode = 'P0001';
  end if;
  if not public._rb_room_active(v_room_id) then
    raise exception 'room_ended' using errcode = 'P0001';
  end if;
  update public.rb_cards set body = p_body, updated_at = now() where id = p_card_id returning * into v_card;
  perform public._rb_bump_activity(v_room_id);
  return v_card;
end;
$$;

create function public.rb_delete_card(
  p_participant_id uuid,
  p_token text,
  p_card_id uuid
) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_room_id uuid := public._rb_authenticate(p_participant_id, p_token);
  v_card public.rb_cards;
begin
  -- Scoped to the caller's room: facilitators only moderate their own.
  select * into v_card from public.rb_cards where id = p_card_id and room_id = v_room_id;
  if v_card.id is null then
    raise exception 'card_not_found' using errcode = 'P0001';
  end if;
  if v_card.author_id <> p_participant_id and not public._rb_is_facilitator(p_participant_id) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;
  if not public._rb_room_active(v_room_id) then
    raise exception 'room_ended' using errcode = 'P0001';
  end if;
  delete from public.rb_cards where id = p_card_id;
  perform public._rb_bump_activity(v_room_id);
end;
$$;

-- ---------------------------------------------------------------------------
-- Votes
-- ---------------------------------------------------------------------------

create function public.rb_cast_vote(
  p_participant_id uuid,
  p_token text,
  p_card_id uuid
) returns public.rb_votes
language plpgsql security definer set search_path = public as $$
declare
  v_room_id uuid := public._rb_authenticate(p_participant_id, p_token);
  v_limit int;
  v_count int;
  v_vote public.rb_votes;
begin
  perform public._rb_rate_limit_check(p_participant_id, 'cast_vote', 60);
  if not exists (select 1 from public.rb_cards where id = p_card_id and room_id = v_room_id) then
    raise exception 'card_not_found' using errcode = 'P0001';
  end if;
  if not public._rb_room_active(v_room_id) then raise exception 'room_ended' using errcode = 'P0001'; end if;
  select votes_per_user into v_limit from public.rb_rooms where id = v_room_id;
  select count(*) into v_count from public.rb_votes where voter_id = p_participant_id and room_id = v_room_id;
  if v_count >= v_limit then raise exception 'vote_limit_reached' using errcode = 'P0001'; end if;
  insert into public.rb_votes (room_id, card_id, voter_id)
    values (v_room_id, p_card_id, p_participant_id)
    returning * into v_vote;
  perform public._rb_bump_activity(v_room_id);
  return v_vote;
end;
$$;

create function public.rb_revoke_vote(
  p_participant_id uuid,
  p_token text,
  p_card_id uuid
) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_room_id uuid := public._rb_authenticate(p_participant_id, p_token);
  v_id uuid;
begin
  select id into v_id
    from public.rb_votes
    where voter_id = p_participant_id and card_id = p_card_id
    order by created_at desc
    limit 1;
  if v_id is null then
    return;  -- no-op
  end if;
  if not public._rb_room_active(v_room_id) then
    raise exception 'room_ended' using errcode = 'P0001';
  end if;
  delete from public.rb_votes where id = v_id;
  perform public._rb_bump_activity(v_room_id);
end;
$$;

-- ---------------------------------------------------------------------------
-- Facilitator controls
-- ---------------------------------------------------------------------------

create function public.rb_start_timer(p_participant_id uuid, p_token text, p_seconds int)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_room_id uuid := public._rb_authenticate_facilitator(p_participant_id, p_token);
begin
  if p_seconds < 30 or p_seconds > 3600 then
    raise exception 'invalid_seconds' using errcode = 'P0001';
  end if;
  update public.rb_rooms
    set timer_started_at = now(), timer_seconds = p_seconds
    where id = v_room_id;
  perform public._rb_bump_activity(v_room_id);
end;
$$;

create function public.rb_stop_timer(p_participant_id uuid, p_token text)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_room_id uuid := public._rb_authenticate_facilitator(p_participant_id, p_token);
begin
  update public.rb_rooms
    set timer_started_at = null, timer_seconds = null
    where id = v_room_id;
  perform public._rb_bump_activity(v_room_id);
end;
$$;

create function public.rb_set_anonymous_mode(p_participant_id uuid, p_token text, p_on boolean)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_room_id uuid := public._rb_authenticate_facilitator(p_participant_id, p_token);
begin
  update public.rb_rooms
    set anonymous_mode = p_on,
        authors_revealed = case when p_on then false else authors_revealed end
    where id = v_room_id;
  perform public._rb_bump_activity(v_room_id);
end;
$$;

create function public.rb_reveal_authors(p_participant_id uuid, p_token text)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_room_id uuid := public._rb_authenticate_facilitator(p_participant_id, p_token);
begin
  update public.rb_rooms set authors_revealed = true where id = v_room_id;
  perform public._rb_bump_activity(v_room_id);
end;
$$;

create function public.rb_set_votes_per_user(p_participant_id uuid, p_token text, p_n int)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_room_id uuid := public._rb_authenticate_facilitator(p_participant_id, p_token);
begin
  if p_n < 1 or p_n > 20 then
    raise exception 'invalid_votes_per_user' using errcode = 'P0001';
  end if;
  update public.rb_rooms set votes_per_user = p_n where id = v_room_id;
  perform public._rb_bump_activity(v_room_id);
end;
$$;

create function public.rb_end_room(p_participant_id uuid, p_token text)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_room_id uuid := public._rb_authenticate_facilitator(p_participant_id, p_token);
begin
  update public.rb_rooms set ended_at = now() where id = v_room_id;
  perform public._rb_bump_activity(v_room_id);
end;
$$;

-- ---------------------------------------------------------------------------
-- Privileges
-- ---------------------------------------------------------------------------

-- Functions are executable by PUBLIC by default, and Supabase's default
-- privileges may add anon/authenticated. Start from nothing, then allow only the
-- client-facing RPCs. pg_cron runs rb_purge_stale_rooms as its owner.
do $$
declare
  f record;
begin
  for f in
    select p.oid::regprocedure as sig, p.proname
    from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and (starts_with(p.proname, 'rb_') or starts_with(p.proname, '_rb_'))
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if starts_with(f.proname, 'rb_') and f.proname <> 'rb_purge_stale_rooms' then
      execute format('grant execute on function %s to anon, authenticated', f.sig);
    end if;
  end loop;
end$$;

-- Reads go through rb_get_room_state, so clients need no table access at all.
drop policy rooms_select        on public.rb_rooms;
drop policy participants_select on public.rb_participants;
drop policy cards_select        on public.rb_cards;
drop policy votes_select        on public.rb_votes;

revoke all on table
  public.rb_rooms,
  public.rb_participants,
  public.rb_cards,
  public.rb_votes
from public, anon, authenticated;

alter publication supabase_realtime drop table
  public.rb_rooms,
  public.rb_participants,
  public.rb_cards,
  public.rb_votes;
