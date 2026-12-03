-- UNDO of 554 (with the user's go-ahead): the event websites' "Already registered? Get VIP" box gets
-- nothing from the app any more: the event-website function's call of event_web_vip_link_request fails
-- (503 retry; the website answers its visitor the same as before, and no email goes out).
--
-- It drops the function public.event_web_vip_link_request(text,uuid,jsonb) and then the tables public.event_vip_link_requests (every
-- recorded try) and public.event_vip_link_salt (the salt): both gone for good. The Audit Log rows
-- (event_web_vip_link_emailed) and the delivery rows (auth_email_deliveries, action vip_link) stay.
-- Nothing else.
--
-- It refuses, with nothing changed, unless the function is exactly 554's (md5, grants, search path,
-- SECURITY DEFINER, owner), no other function shares its name, and both tables are as 554 made them
-- (their columns, constraints, indexes, grants, row level security on and no policy, nothing else
-- depending on them); a second undo refuses (554 is not in). Run it BEFORE any older UNDO.
-- Afterwards the function fingerprint is the one before 554 (production after 553:
-- 80ed54181bf73ddaf2b1d3c11cb2a0cf/1489, if nothing else changed since; a NOTICE says when it is not). Redeploy the
-- previous event-website function too, or leave it (its other messages are unchanged). One
-- transaction; waits at most 5 seconds for a lock. The 554 row in supabase_migrations.schema_migrations
-- stays; with the user's OK, remove that one row or record this UNDO beside it.
do $undo$
declare
  c_fp_before constant text := '80ed54181bf73ddaf2b1d3c11cb2a0cf/1489';
  c_md5 constant text := '673e56356ebc96c2b2377b24076627c9';
  c_acl constant text := 'postgres=X/postgres,service_role=X/postgres';
  v_path text := current_setting('search_path');
  v_lock text := current_setting('lock_timeout');
  v_n int; v_fp text;
begin
  perform set_config('search_path', 'public', true);
  perform set_config('lock_timeout', '5s', true);
  select count(*) into v_n from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'event_web_vip_link_request';
  if v_n = 0 and to_regclass('public.event_vip_link_requests') is null and to_regclass('public.event_vip_link_salt') is null then
    raise exception 'undo 554: 554 is not in on this database (no event_web_vip_link_request, no event_vip_link_requests, no event_vip_link_salt); nothing was changed.'; end if;
  if v_n <> 1 or to_regclass('public.event_vip_link_requests') is null or to_regclass('public.event_vip_link_salt') is null then
    raise exception 'undo 554: only part of 554 is there, or more (% functions of its name); re-read them first. Nothing was changed.', v_n; end if;
  if not (to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)') is not null
         and md5(pg_get_functiondef(to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)'))) = c_md5
         and (select coalesce(string_agg(x::text, ',' order by x::text), '') from pg_proc p, unnest(p.proacl) x
               where p.oid = to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)')) is not distinct from c_acl
         and (select p.proconfig from pg_proc p where p.oid = to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)')) is not distinct from array['search_path=public, pg_temp']
         and (select p.prosecdef from pg_proc p where p.oid = to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)'))
         and (select pg_get_userbyid(p.proowner) from pg_proc p where p.oid = to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)')) = 'postgres') then
    raise exception 'undo 554: public.event_web_vip_link_request(text,uuid,jsonb) is not 554''s (md5 %); a later change must be undone first. Nothing was changed.',
      coalesce(md5(pg_get_functiondef(to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)'))), 'missing'); end if;
  if not ((select string_agg(column_name || ' ' || data_type || ' ' || is_nullable || ' ' || coalesce(column_default, '-'), ',' order by ordinal_position)
            from information_schema.columns where table_schema = 'public' and table_name = 'event_vip_link_salt') is not distinct from 'id boolean NO true,salt text NO -,created_at timestamp with time zone NO now()'
         and (select string_agg(conname || ' ' || pg_get_constraintdef(oid), ',' order by conname)
                from pg_constraint where conrelid = to_regclass('public.event_vip_link_salt')) is not distinct from 'event_vip_link_salt_is_hex CHECK ((salt ~ ''^[0-9a-f]{64}$''::text)),event_vip_link_salt_one_row CHECK (id),event_vip_link_salt_pkey PRIMARY KEY (id)'
         and (select string_agg(pg_get_indexdef(indexrelid), ',' order by pg_get_indexdef(indexrelid))
                from pg_index where indrelid = to_regclass('public.event_vip_link_salt')) is not distinct from 'CREATE UNIQUE INDEX event_vip_link_salt_pkey ON public.event_vip_link_salt USING btree (id)'
         and (select c.relacl::text from pg_class c where c.oid = to_regclass('public.event_vip_link_salt')) is not distinct from '{postgres=arwdDxtm/postgres}'
         and coalesce((select c.relrowsecurity from pg_class c where c.oid = to_regclass('public.event_vip_link_salt')), false)
         and not exists (select 1 from pg_policy p where p.polrelid = to_regclass('public.event_vip_link_salt'))
         and (select pg_get_userbyid(c.relowner) from pg_class c where c.oid = to_regclass('public.event_vip_link_salt')) is not distinct from 'postgres') then
    raise exception 'undo 554: public.event_vip_link_salt is not as 554 made it; re-read it first. Nothing was changed.'; end if;
  if not ((select string_agg(column_name || ' ' || data_type || ' ' || is_nullable || ' ' || coalesce(column_default, '-'), ',' order by ordinal_position)
            from information_schema.columns where table_schema = 'public' and table_name = 'event_vip_link_requests') is not distinct from 'id uuid NO gen_random_uuid(),event_id uuid NO -,key_id uuid NO -,request_id uuid NO -,is_test boolean NO -,phone_key text NO -,email_key text NO -,outcome text NO -,person_ids ARRAY NO ''{}''::uuid[],created_at timestamp with time zone NO now()'
         and (select string_agg(conname || ' ' || pg_get_constraintdef(oid), ',' order by conname)
                from pg_constraint where conrelid = to_regclass('public.event_vip_link_requests')) is not distinct from 'event_vip_link_requests_email_key_is_a_hash CHECK ((email_key ~ ''^[0-9a-f]{64}$''::text)),event_vip_link_requests_event_id_fkey FOREIGN KEY (event_id) REFERENCES events(id),event_vip_link_requests_key_id_fkey FOREIGN KEY (key_id) REFERENCES event_web_keys(id) ON DELETE CASCADE,event_vip_link_requests_key_request_key UNIQUE (key_id, request_id),event_vip_link_requests_outcome_check CHECK ((outcome = ANY (ARRAY[''queued''::text, ''no_match''::text, ''not_available''::text, ''phone_limit''::text, ''email_limit''::text, ''day_limit''::text, ''no_site''::text]))),event_vip_link_requests_people_check CHECK (((cardinality(person_ids) <= 10) AND (array_position(person_ids, NULL::uuid) IS NULL) AND ((outcome = ''queued''::text) = (cardinality(person_ids) >= 1)))),event_vip_link_requests_phone_key_is_a_hash CHECK ((phone_key ~ ''^[0-9a-f]{64}$''::text)),event_vip_link_requests_pkey PRIMARY KEY (id)'
         and (select string_agg(pg_get_indexdef(indexrelid), ',' order by pg_get_indexdef(indexrelid))
                from pg_index where indrelid = to_regclass('public.event_vip_link_requests')) is not distinct from 'CREATE INDEX event_vip_link_requests_email_idx ON public.event_vip_link_requests USING btree (event_id, email_key, created_at DESC),CREATE INDEX event_vip_link_requests_key_time_idx ON public.event_vip_link_requests USING btree (key_id, created_at DESC),CREATE INDEX event_vip_link_requests_phone_idx ON public.event_vip_link_requests USING btree (event_id, phone_key, created_at DESC),CREATE INDEX event_vip_link_requests_time_idx ON public.event_vip_link_requests USING btree (created_at),CREATE UNIQUE INDEX event_vip_link_requests_key_request_key ON public.event_vip_link_requests USING btree (key_id, request_id),CREATE UNIQUE INDEX event_vip_link_requests_pkey ON public.event_vip_link_requests USING btree (id)'
         and (select c.relacl::text from pg_class c where c.oid = to_regclass('public.event_vip_link_requests')) is not distinct from '{postgres=arwdDxtm/postgres}'
         and coalesce((select c.relrowsecurity from pg_class c where c.oid = to_regclass('public.event_vip_link_requests')), false)
         and not exists (select 1 from pg_policy p where p.polrelid = to_regclass('public.event_vip_link_requests'))
         and (select pg_get_userbyid(c.relowner) from pg_class c where c.oid = to_regclass('public.event_vip_link_requests')) is not distinct from 'postgres') then
    raise exception 'undo 554: public.event_vip_link_requests is not as 554 made it; re-read it first. Nothing was changed.'; end if;
  -- Nothing else may depend on them: a view, a foreign key, a function taking or returning their row type.
  if exists (select 1 from pg_depend d
              where d.refobjid in ('public.event_vip_link_requests'::regclass, 'public.event_vip_link_salt'::regclass)
                and d.classid = 'pg_rewrite'::regclass)
     or exists (select 1 from pg_constraint c
                 where c.confrelid in ('public.event_vip_link_requests'::regclass, 'public.event_vip_link_salt'::regclass))
     or exists (select 1 from pg_depend d join pg_class c on d.refobjid = c.reltype
                 where c.oid in ('public.event_vip_link_requests'::regclass, 'public.event_vip_link_salt'::regclass)
                   and d.deptype = 'n') then
    raise exception 'undo 554: something else depends on the two tables; re-read them first. Nothing was changed.'; end if;

  drop function public.event_web_vip_link_request(text,uuid,jsonb);
  drop table public.event_vip_link_requests;
  drop table public.event_vip_link_salt;

  if exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'event_web_vip_link_request')
     or to_regclass('public.event_vip_link_requests') is not null or to_regclass('public.event_vip_link_salt') is not null then
    raise exception 'undo 554: something of 554 is left'; end if;
  select md5(string_agg(md5(pg_get_functiondef(p.oid)), '' order by p.oid::regprocedure::text)) || '/' || count(*) into v_fp
    from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f';
  if v_fp is distinct from c_fp_before then
    raise notice 'undo 554: the function fingerprint is now % (before 554 it was %): something else changed since 554.', v_fp, c_fp_before; end if;
  perform set_config('lock_timeout', v_lock, true);
  perform set_config('search_path', v_path, true);
  perform pg_notify('pgrst', 'reload schema');
end $undo$;
