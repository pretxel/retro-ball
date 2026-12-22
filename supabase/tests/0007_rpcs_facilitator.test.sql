begin;
select plan(7);

do $$
declare a uuid; at text; b uuid; bt text; rid uuid;
begin
  select participant_id, participant_token, room_id into a, at, rid from public.rb_create_room('Alice');
  select participant_id, participant_token into b, bt from public.rb_join_room((select code from public.rb_rooms limit 1), 'Bob');
  perform set_config('test.alice', a::text, false);
  perform set_config('test.alice_token', at, false);
  perform set_config('test.bob',   b::text, false);
  perform set_config('test.bob_token', bt, false);
  perform set_config('test.room',  rid::text, false);
end$$;

-- non-facilitator denied
select throws_ok(
  $$ select public.rb_set_anonymous_mode(current_setting('test.bob')::uuid, current_setting('test.bob_token'), true) $$,
  'P0001',
  'not_facilitator',
  'non-facilitator denied'
);

-- facilitator turns on anon
do $$ begin perform public.rb_set_anonymous_mode(current_setting('test.alice')::uuid, current_setting('test.alice_token'), true); end$$;
select is(
  (select anonymous_mode from public.rb_rooms where id = current_setting('test.room')::uuid),
  true,
  'anon on'
);
select is(
  (select authors_revealed from public.rb_rooms where id = current_setting('test.room')::uuid),
  false,
  'reveal reset to false when turning anon on'
);

-- reveal_authors
do $$ begin perform public.rb_reveal_authors(current_setting('test.alice')::uuid, current_setting('test.alice_token')); end$$;
select is(
  (select authors_revealed from public.rb_rooms where id = current_setting('test.room')::uuid),
  true,
  'authors revealed'
);

-- set_votes_per_user validates range
select throws_ok(
  $$ select public.rb_set_votes_per_user(current_setting('test.alice')::uuid, current_setting('test.alice_token'), 100) $$,
  'P0001',
  'invalid_votes_per_user',
  'votes_per_user out of range'
);

-- set_votes_per_user works
do $$ begin perform public.rb_set_votes_per_user(current_setting('test.alice')::uuid, current_setting('test.alice_token'), 3); end$$;
select is(
  (select votes_per_user from public.rb_rooms where id = current_setting('test.room')::uuid),
  3,
  'votes_per_user updated'
);

-- end_room
do $$ begin perform public.rb_end_room(current_setting('test.alice')::uuid, current_setting('test.alice_token')); end$$;
select isnt(
  (select ended_at from public.rb_rooms where id = current_setting('test.room')::uuid),
  null,
  'room ended'
);

select * from finish();
rollback;
