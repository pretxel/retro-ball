begin;
select plan(4);

-- Clients read through rb_get_room_state only; no table is reachable directly.
select is_empty(
  $$ select r.role, t.tablename, p.priv
     from pg_tables t
     cross join (values ('anon'), ('authenticated')) r(role)
     cross join (values ('select'), ('insert'), ('update'), ('delete'), ('truncate')) p(priv)
     where t.schemaname = 'public' and t.tablename like 'rb\_%'
       and has_table_privilege(r.role, format('public.%I', t.tablename), p.priv) $$,
  'clients hold no privilege on any rb_ table'
);

select is_empty(
  $$ select tablename from pg_publication_tables
     where pubname = 'supabase_realtime' and schemaname = 'public' and tablename like 'rb\_%' $$,
  'no rb_ table is published to realtime'
);

select set_eq(
  $$ select p.proname::text
     from pg_proc p
     where p.pronamespace = 'public'::regnamespace
       and (p.proname like 'rb\_%' or p.proname like '\_rb\_%')
       and has_function_privilege('anon', p.oid, 'execute') $$,
  array[
    'rb_create_room', 'rb_join_room', 'rb_resolve_room', 'rb_get_room_state', 'rb_cards_visible',
    'rb_add_card', 'rb_edit_card', 'rb_delete_card', 'rb_cast_vote', 'rb_revoke_vote',
    'rb_start_timer', 'rb_stop_timer', 'rb_set_anonymous_mode', 'rb_reveal_authors',
    'rb_set_votes_per_user', 'rb_end_room'
  ],
  'anon can execute exactly the client-facing RPCs'
);

-- Covers leftover overloads: anything taking a participant id must take a token.
select is_empty(
  $$ select p.oid::regprocedure::text
     from pg_proc p
     where p.pronamespace = 'public'::regnamespace
       and p.proname like 'rb\_%'
       and p.proargnames && array['p_participant_id', 'p_viewer_id']
       and not ('p_token' = any (p.proargnames)) $$,
  'every RPC that takes a participant id also takes a token'
);

select * from finish();
rollback;
