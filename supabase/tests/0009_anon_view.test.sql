begin;
select plan(2);

do $$
declare a uuid; at text; b uuid; bt text; cid uuid;
begin
  select participant_id, participant_token into a, at from public.rb_create_room('Alice');
  select participant_id, participant_token into b, bt from public.rb_join_room((select code from public.rb_rooms limit 1), 'Bob');
  cid := (public.rb_add_card(a, at, 'mad', 'secret')).id;
  perform public.rb_set_anonymous_mode(a, at, true);
  perform set_config('test.alice', a::text, false);
  perform set_config('test.alice_token', at, false);
  perform set_config('test.bob',   b::text, false);
  perform set_config('test.bob_token', bt, false);
end$$;

-- view: alice sees own author_id
select is(
  (select author_id from public.rb_cards_visible(current_setting('test.alice')::uuid, current_setting('test.alice_token'))),
  current_setting('test.alice')::uuid,
  'author sees own id'
);

-- view: bob sees null author_id when anon and not revealed
select is(
  (select author_id from public.rb_cards_visible(current_setting('test.bob')::uuid, current_setting('test.bob_token'))),
  null,
  'non-author sees null author_id'
);

select * from finish();
rollback;
