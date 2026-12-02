-- UNDO of 550 (with the user's go-ahead): the affiliate leaderboards are gone from the portal and
-- from the Owners' and Managers' page.
--
-- It drops the seven functions 550 made (affiliate_portal_leaderboard, affiliate_leaderboard_staff,
-- set_affiliate_leaderboard_hidden and the four internal ones) and then the table
-- public.affiliate_leaderboard_hidden, with every hide recorded in it (gone for good; the audit
-- entries of each hide and show stay). Nothing else.
--
-- It refuses, with nothing changed, unless every function is exactly 550's (md5, grants, search
-- path, SECURITY DEFINER), no other function shares their names, and the table is as 550 made it
-- (its columns, constraints, indexes, grants, row level security on and no policy, and nothing else
-- depending on it); a second undo refuses (550 is not in). Run it BEFORE any older UNDO. Afterwards
-- the function fingerprint is the one before 550 (production after 548:
-- 96989a5a4588db9a5b1e17d7d828c61f/1481, if nothing else changed since). Pages: they get "function not
-- found" and should show no leaderboard; revert the page commit too if wanted. One transaction;
-- waits at most 5 seconds for a lock. The 550 row in supabase_migrations.schema_migrations stays;
-- with the user's OK, remove that one row or record this UNDO beside it.
do $undo$
declare
  c_sigs constant text[] := array[
    'affiliate_leaderboard_short_name(text,text,text)',
    'affiliate_leaderboard_months()',
    'affiliate_leaderboard_friend_facts()',
    'affiliate_leaderboard_rows(text,uuid)',
    'affiliate_portal_leaderboard(text)',
    'affiliate_leaderboard_staff(text)',
    'set_affiliate_leaderboard_hidden(uuid,boolean,text)'];
  c_md5s constant text[] := array[
    '69ad1c336ec83a8f984abb0a31e9ec8f',
    '597859f241204496fb751101e28d4c13',
    'fed3efc944d1b013188e21f97ec6e47a',
    'c6de9492dce9b68f532e95cbcd06f143',
    '26d56b39f94ad1a79fc29514b88725ab',
    'df195045f17858ab820861e58453d809',
    'e37df87e6532d2e11f11d259abe66fdc'];
  c_acl constant text[] := array[
    'postgres=X/postgres,service_role=X/postgres',
    'postgres=X/postgres,service_role=X/postgres',
    'postgres=X/postgres,service_role=X/postgres',
    'postgres=X/postgres,service_role=X/postgres',
    'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
    'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
    'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres'];
  c_names constant text[] := array[
    'affiliate_leaderboard_friend_facts',
    'affiliate_leaderboard_months',
    'affiliate_leaderboard_rows',
    'affiliate_leaderboard_short_name',
    'affiliate_leaderboard_staff',
    'affiliate_portal_leaderboard',
    'set_affiliate_leaderboard_hidden'];
  c_cols constant text := 'customer_id uuid NO -,hidden_at timestamp with time zone NO now(),hidden_by uuid YES -,reason text YES -';
  c_con constant text := 'affiliate_leaderboard_hidden_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES customers(id) ON DELETE CASCADE,affiliate_leaderboard_hidden_hidden_by_fkey FOREIGN KEY (hidden_by) REFERENCES profiles(id) ON DELETE SET NULL,affiliate_leaderboard_hidden_pkey PRIMARY KEY (customer_id),affiliate_leaderboard_hidden_reason_check CHECK (((reason IS NULL) OR ((char_length(reason) >= 1) AND (char_length(reason) <= 500))))';
  c_idx constant text := 'CREATE UNIQUE INDEX affiliate_leaderboard_hidden_pkey ON public.affiliate_leaderboard_hidden USING btree (customer_id)';
  c_tab_acl constant text := '{postgres=arwdDxtm/postgres}';
  v_path text := current_setting('search_path');
  v_lock text := current_setting('lock_timeout');
  v_fn regprocedure; v_tab regclass; v_n int; i int;
begin
  perform set_config('search_path', 'public', true);
  perform set_config('lock_timeout', '5s', true);
  v_tab := to_regclass('public.affiliate_leaderboard_hidden');
  select count(*) into v_n from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any (c_names);
  if v_tab is null and v_n = 0 then
    raise exception 'undo 550: 550 is not in on this database (no leaderboard functions, no affiliate_leaderboard_hidden); nothing was changed.'; end if;
  if v_tab is null or v_n <> cardinality(c_sigs) then
    raise exception 'undo 550: only part of 550 is there, or more (table %, % functions of its names); re-read them first. Nothing was changed.',
      coalesce(v_tab::text, 'missing'), v_n; end if;
  for i in 1 .. cardinality(c_sigs) loop
    v_fn := to_regprocedure('public.' || c_sigs[i]);
    if v_fn is null or md5(pg_get_functiondef(v_fn)) <> c_md5s[i]
       or (select coalesce(string_agg(x::text, ',' order by x::text), '') from pg_proc p, unnest(p.proacl) x where p.oid = v_fn) is distinct from c_acl[i]
       or (select p.proconfig from pg_proc p where p.oid = v_fn) is distinct from array['search_path=public, pg_temp']
       or not (select p.prosecdef from pg_proc p where p.oid = v_fn) then
      raise exception 'undo 550: public.% is not 550''s (md5 %); a later change must be undone first. Nothing was changed.',
        c_sigs[i], coalesce(md5(pg_get_functiondef(v_fn)), 'missing'); end if;
  end loop;
  if (select string_agg(column_name || ' ' || data_type || ' ' || is_nullable || ' ' || coalesce(column_default, '-'), ',' order by ordinal_position)
        from information_schema.columns where table_schema = 'public' and table_name = 'affiliate_leaderboard_hidden') is distinct from c_cols
     or (select string_agg(conname || ' ' || pg_get_constraintdef(oid), ',' order by conname) from pg_constraint where conrelid = v_tab) is distinct from c_con
     or (select string_agg(pg_get_indexdef(indexrelid), ',' order by pg_get_indexdef(indexrelid)) from pg_index where indrelid = v_tab) is distinct from c_idx
     or (select c.relacl::text from pg_class c where c.oid = v_tab) is distinct from c_tab_acl
     or not (select c.relrowsecurity from pg_class c where c.oid = v_tab)
     or exists (select 1 from pg_policy p where p.polrelid = v_tab)
     or exists (select 1 from pg_trigger t where t.tgrelid = v_tab and not t.tgisinternal)
     or exists (select 1 from pg_constraint k where k.confrelid = v_tab)
     or exists (select 1 from pg_depend d join pg_rewrite w on w.oid = d.objid where d.refobjid = v_tab and w.ev_class <> v_tab) then
    raise exception 'undo 550: public.affiliate_leaderboard_hidden is not as 550 made it (or something depends on it); re-read it first. Nothing was changed.'; end if;

  -- The callers first, then what they call, then the table.
  for i in reverse cardinality(c_sigs) .. 1 loop
    execute format('drop function public.%s', c_sigs[i]);
  end loop;
  drop table public.affiliate_leaderboard_hidden;

  if to_regclass('public.affiliate_leaderboard_hidden') is not null
     or exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any (c_names)) then
    raise exception 'undo 550: something of 550 is still there after dropping it'; end if;
  perform set_config('lock_timeout', v_lock, true);
  perform set_config('search_path', v_path, true);
  perform pg_notify('pgrst', 'reload schema');
end $undo$;
