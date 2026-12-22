begin;
select plan(9);

-- setup: room + 2 participants
do $$
declare a uuid; at text; b uuid; bt text; r uuid;
begin
  select participant_id, participant_token into a, at from public.rb_create_room('Alice');
  select id into r from public.rb_rooms limit 1;
  select participant_id, participant_token into b, bt from public.rb_join_room((select code from public.rb_rooms limit 1), 'Bob');
  perform set_config('test.alice', a::text, false);
  perform set_config('test.alice_token', at, false);
  perform set_config('test.bob',   b::text, false);
  perform set_config('test.bob_token', bt, false);
  perform set_config('test.room',  r::text, false);
end$$;

-- add_card by Alice
select isnt(
  (select (public.rb_add_card(current_setting('test.alice')::uuid, current_setting('test.alice_token'), 'mad', 'broken build')).id),
  null,
  'add_card returns id'
);

-- card visible
select is(
  (select count(*)::int from public.rb_cards),
  1,
  'one card exists'
);

-- empty body rejected
select throws_ok(
  $$ select public.rb_add_card(current_setting('test.alice')::uuid, current_setting('test.alice_token'), 'mad', '') $$,
  '23514',
  null,
  'empty body rejected'
);

-- bad column rejected
select throws_ok(
  $$ select public.rb_add_card(current_setting('test.alice')::uuid, current_setting('test.alice_token'), 'bogus', 'x') $$,
  '23514',
  null,
  'invalid column_key rejected'
);

-- edit_card by author succeeds
do $$
declare cid uuid;
begin
  select id into cid from public.rb_cards limit 1;
  perform public.rb_edit_card(current_setting('test.alice')::uuid, current_setting('test.alice_token'), cid, 'CI broken');
end$$;
select is(
  (select body from public.rb_cards limit 1),
  'CI broken',
  'edit_card updated body'
);

-- edit_card by non-author rejected
select throws_ok(
  $$ select public.rb_edit_card(current_setting('test.bob')::uuid, current_setting('test.bob_token'), (select id from public.rb_cards limit 1), 'hax') $$,
  'P0001',
  'not_card_owner',
  'non-author cannot edit'
);

-- delete_card by non-author non-facilitator rejected
select throws_ok(
  $$ select public.rb_delete_card(current_setting('test.bob')::uuid, current_setting('test.bob_token'), (select id from public.rb_cards limit 1)) $$,
  'P0001',
  'not_authorized',
  'non-owner non-facilitator cannot delete'
);

-- delete_card by facilitator (Alice) succeeds
do $$
begin
  perform public.rb_delete_card(current_setting('test.alice')::uuid, current_setting('test.alice_token'), (select id from public.rb_cards limit 1));
end$$;
select is(
  (select count(*)::int from public.rb_cards),
  0,
  'card deleted by facilitator'
);

-- last_activity_at bumped
select ok(
  (select last_activity_at > created_at from public.rb_rooms limit 1),
  'activity bumped'
);

select * from finish();
rollback;
