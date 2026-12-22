begin;
select plan(4);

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

-- non-facilitator cannot start
select throws_ok(
  $$ select public.rb_start_timer(current_setting('test.bob')::uuid, current_setting('test.bob_token'), 300) $$,
  'P0001',
  'not_facilitator',
  'non-facilitator cannot start timer'
);

-- facilitator can start
do $$
begin
  perform public.rb_start_timer(current_setting('test.alice')::uuid, current_setting('test.alice_token'), 300);
end$$;
select isnt(
  (select timer_started_at from public.rb_rooms where id = current_setting('test.room')::uuid),
  null,
  'timer started'
);
select is(
  (select timer_seconds from public.rb_rooms where id = current_setting('test.room')::uuid),
  300,
  'timer seconds set'
);

-- stop clears
do $$
begin
  perform public.rb_stop_timer(current_setting('test.alice')::uuid, current_setting('test.alice_token'));
end$$;
select is(
  (select timer_started_at from public.rb_rooms where id = current_setting('test.room')::uuid),
  null,
  'timer cleared'
);

select * from finish();
rollback;
