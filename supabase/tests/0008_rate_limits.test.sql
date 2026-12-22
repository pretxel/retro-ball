begin;
select plan(2);

do $$
declare a uuid; at text;
begin
  select participant_id, participant_token into a, at from public.rb_create_room('Alice');
  perform set_config('test.alice', a::text, false);
  perform set_config('test.alice_token', at, false);
end$$;

-- 30 cards in <1 min should be ok
do $$
declare i int;
begin
  for i in 1..30 loop
    perform public.rb_add_card(current_setting('test.alice')::uuid, current_setting('test.alice_token'), 'mad', 'card '||i);
  end loop;
end$$;
select is((select count(*)::int from public.rb_cards), 30, '30 cards inserted');

-- 31st rejected
select throws_ok(
  $$ select public.rb_add_card(current_setting('test.alice')::uuid, current_setting('test.alice_token'), 'mad', 'overflow') $$,
  'P0001',
  'rate_limited',
  '31st card in same minute rejected'
);

select * from finish();
rollback;
