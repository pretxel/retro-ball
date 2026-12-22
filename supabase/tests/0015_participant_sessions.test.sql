begin;
select plan(68);

do $$
declare a record; b record; o record; v_card uuid;
begin
  select * into a from public.rb_create_room('Alice');
  select * into b from public.rb_join_room(a.code, 'Bob');
  select * into o from public.rb_create_room('Olga');
  v_card := (public.rb_add_card(a.participant_id, a.participant_token, 'mad', 'original')).id;
  perform public.rb_cast_vote(a.participant_id, a.participant_token, v_card);
  perform set_config('test.code',        a.code, false);
  perform set_config('test.room',        a.room_id::text, false);
  perform set_config('test.alice',       a.participant_id::text, false);
  perform set_config('test.alice_token', a.participant_token, false);
  perform set_config('test.bob',         b.participant_id::text, false);
  perform set_config('test.bob_token',   b.participant_token, false);
  perform set_config('test.olga',        o.participant_id::text, false);
  perform set_config('test.olga_token',  o.participant_token, false);
  perform set_config('test.card',        v_card::text, false);
end$$;

-- Issuing and storage
select matches(current_setting('test.alice_token'), '^[0-9a-f]{64}$', 'create_room issues a 64-hex token');
select matches(current_setting('test.bob_token'),   '^[0-9a-f]{64}$', 'join_room issues a 64-hex token');
select isnt(current_setting('test.alice_token'), current_setting('test.bob_token'), 'tokens differ');
select is(
  (select token_hash from public.rb_participant_secrets where participant_id = current_setting('test.alice')::uuid),
  sha256(convert_to(current_setting('test.alice_token'), 'UTF8')),
  'only the hash is stored'
);

-- Everything below runs as the role browsers use.
set local role anon;

select throws_ok('select * from public.rb_participant_secrets', '42501', null, 'anon cannot select the secrets table');
select throws_ok('select * from public.rb_participants',        '42501', null, 'anon cannot select participants');
select throws_ok('select * from public.rb_cards',               '42501', null, 'anon cannot select cards');
select throws_ok('select * from public.rb_votes',               '42501', null, 'anon cannot select votes');
select throws_ok('select * from public.rb_rooms',               '42501', null, 'anon cannot select rooms');

-- Every session RPC rejects Alice's id when it comes with anything but her token.
create function pg_temp.session_calls() returns table(name text, args text) language sql as $$
  values
    ('rb_get_room_state',     ''),
    ('rb_cards_visible',      ''),
    ('rb_add_card',           format(', %L, %L', 'mad', 'x')),
    ('rb_edit_card',          format(', %L, %L', current_setting('test.card'), 'x')),
    ('rb_delete_card',        format(', %L', current_setting('test.card'))),
    ('rb_cast_vote',          format(', %L', current_setting('test.card'))),
    ('rb_revoke_vote',        format(', %L', current_setting('test.card'))),
    ('rb_start_timer',        ', 300'),
    ('rb_stop_timer',         ''),
    ('rb_set_anonymous_mode', ', true'),
    ('rb_reveal_authors',     ''),
    ('rb_set_votes_per_user', ', 3'),
    ('rb_end_room',           '')
$$;

-- 13 RPCs x 4 bad credentials
select throws_ok(
  format('select public.%I(%L::uuid, %L%s)', c.name, current_setting('test.alice'), t.token, c.args),
  'P0001', 'not_in_room', c.name || ' rejects ' || t.label
)
from pg_temp.session_calls() c
cross join (values
  ('a missing token',               null),
  ('a wrong token',                 repeat('0', 64)),
  ('another participant''s token',  current_setting('test.bob_token')),
  ('another room''s token',         current_setting('test.olga_token'))
) t(label, token);

select throws_ok(
  format('select public.rb_resolve_room(%L, %L, %L)', current_setting('test.code'), current_setting('test.alice'), current_setting('test.bob_token')),
  'P0001', 'not_in_room', 'resolve_room rejects another participant''s token'
);
select throws_ok(
  format('select public.rb_resolve_room(%L, %L, %L)', current_setting('test.code'), current_setting('test.olga'), current_setting('test.olga_token')),
  'P0001', 'not_in_room', 'resolve_room rejects a valid session from another room'
);
select is(
  public.rb_resolve_room(current_setting('test.code'), current_setting('test.alice')::uuid, current_setting('test.alice_token')),
  current_setting('test.room')::uuid,
  'resolve_room returns the room to its participant'
);

-- A facilitator's authority stops at their own room.
select throws_ok(
  format('select public.rb_delete_card(%L, %L, %L)', current_setting('test.olga'), current_setting('test.olga_token'), current_setting('test.card')),
  'P0001', 'card_not_found', 'facilitator of another room cannot delete the card'
);
select throws_ok(
  format('select public.rb_cast_vote(%L, %L, %L)', current_setting('test.olga'), current_setting('test.olga_token'), current_setting('test.card')),
  'P0001', 'card_not_found', 'participant of another room cannot vote on the card'
);

-- None of the rejected calls had an effect, and the real owner still can act.
select is(
  (select jsonb_build_array(cards->0->>'body', jsonb_array_length(cards), jsonb_array_length(votes),
                            room->'ended_at', room->'timer_started_at', room->'anonymous_mode')
   from public.rb_get_room_state(current_setting('test.alice')::uuid, current_setting('test.alice_token'))),
  '["original", 1, 1, null, null, false]'::jsonb,
  'rejected calls changed nothing'
);
select lives_ok(
  format('select public.rb_edit_card(%L, %L, %L, %L)', current_setting('test.alice'), current_setting('test.alice_token'), current_setting('test.card'), 'edited'),
  'the author can edit with their own token'
);

select * from finish();
rollback;
