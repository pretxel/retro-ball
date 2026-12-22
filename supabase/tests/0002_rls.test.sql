begin;
select plan(5);
select policies_are('public', 'rb_rooms', array[]::text[], 'rooms has no client policies');
select policies_are('public', 'rb_cards', array[]::text[], 'cards has no client policies');
select policies_are('public', 'rb_votes', array[]::text[], 'votes has no client policies');
select policies_are('public', 'rb_participants', array[]::text[], 'participants has no client policies');
select is(
  (select count(*)::int from pg_tables where schemaname = 'public' and tablename like 'rb\_%' and not rowsecurity),
  0,
  'rls enabled on every rb_ table'
);
select * from finish();
rollback;
