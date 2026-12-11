-- Only an Owner changes a product's commission settings: its type and No commission for affiliates
-- (553; the Owner, 3 Dec 2026).
--
-- Every call is made as the Products page makes it: a signed-in login (the authenticated role, its
-- JWT) calling save_product. The logins: an Owner, a Manager, an Inventory Manager, an Admin, Staff;
-- also the secret key (service role) and a direct table write.
--
--   M  The matrix, each role on its own products: an existing product's type changed; the switch put
--      on; the switch put off; an edit that leaves both as they are (keys left out, and keys sent as
--      they are); a new product with a type; a new product with the switch on (and off). An Owner may
--      do all; a Manager and an Inventory Manager all but the type change and the switch (42501, the
--      new words), the new product with its type included; an Admin and Staff nothing (as before).
--      A refused save changes nothing and writes no audit entry; an allowed one writes one, as before.
--   C  551's rule stays: the Owner making a switched product a No-commission one clears the switch;
--      a Manager is refused it. The secret key is refused a type change (535's Owner check).
--   D  Direct writes to products by an API role change no row.
--   Y  Byte for byte: the saves allowed before and after 553 (a Manager's edits, the Owner's type and
--      switch changes, a new product by an Inventory Manager) leave the same rows and the same audit
--      entries with 553 as without it (scripts/products/undo-553.sql in a savepoint).
--   R  save_product's grants as before; 553's AFTER md5; the fingerprint.
--   B0 (install mode) 553 refuses on functions other than production's after 552.
--   U  (install mode) the undo refuses a save_product not 553's, puts it back (fingerprint
--      24d8db00.../1489); a second undo refuses; 553 again makes the same.
--   X  (install mode) 553 a second time refuses.
--
-- Disposable local database only; everything is rolled back. Every name is invented ("Testing
-- 553 ..."), emails @example.invalid. Run it on a copy of production after 552 (it applies 553); with
-- -v skip_install=1 where 553 is in.
--   psql -X -v ON_ERROR_STOP=1 -f scripts/products/tests/commission-settings-owner-only-553.sql
\set ON_ERROR_STOP on
begin;
-- 555 (a repeated registration gets no VIP link): where it is in, its UNDO goes first of all, before
-- 554's (it changes event_web_register, and an older UNDO may check the function fingerprint).
select coalesce((select pg_get_functiondef(p.oid) like '%-- 555 (L24; the owner, 4 Dec 2026)%' from pg_proc p
                  where p.oid = to_regprocedure('public.event_web_register(uuid,jsonb)')), false) as t555_in \gset
\if :t555_in
\ir ../../event-website/undo-555.sql
\endif
-- 554 ("Already registered? Get VIP"): where it is in, its UNDO goes first of all, before 553's
-- (it adds a function, and this file pins the function fingerprint).
select to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)') is not null as t554_in \gset
\if :t554_in
\ir ../../event-website/undo-554.sql
\endif
set local lock_timeout = '10s';
set local statement_timeout = '300s';
create temp table failed(n serial, msg text);
create function pg_temp.check(ok boolean, msg text) returns void language plpgsql as
$$begin
  if ok is distinct from true then insert into failed(msg) values (msg); raise notice 'FAIL  %', msg;
  else raise notice 'PASS  %', msg; end if;
end$$;
create function pg_temp.fp() returns text language sql as
$$ select md5(string_agg(md5(pg_get_functiondef(p.oid)), '' order by p.oid::regprocedure::text)) || '/' || count(*)
     from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' $$;
create temp table fp0 as select pg_temp.fp() as f;
select md5(pg_get_functiondef('public.save_product(uuid,jsonb,uuid[],uuid[])'::regprocedure)) = 'aea7a7664a18830f93f3fad99ec1c949'
    or pg_get_functiondef('public.save_product(uuid,jsonb,uuid[],uuid[])'::regprocedure) like '%-- 553 (the Owner, 3 Dec 2026)%' as had553 \gset
\if :{?skip_install}
\if :had553
\else
\echo 553 is not in: run without -v skip_install
select 1/0;
\endif
\set mode skip
\elif :had553
\echo 553 is already in: run with -v skip_install=1
select 1/0;
\else
\set mode install
\endif
select :'mode' = 'install' as by_us \gset

\if :by_us
-- ═════ B0 553 refuses on other functions ═════
savepoint b0;
create function public.t553_stray() returns int language sql as 'select 1';
\set ON_ERROR_STOP off
\ir ../../../supabase/553_only_an_owner_changes_a_products_commission_settings.sql
\set ON_ERROR_STOP on
rollback to savepoint b0;
select pg_temp.check(:'LAST_ERROR_MESSAGE' like '553: the functions are not production''s after 552%'
                     and md5(pg_get_functiondef('public.save_product(uuid,jsonb,uuid[],uuid[])'::regprocedure)) = 'c825a8c75679ad3234de21914b04c29f',
  'B0 553 refuses on functions other than production''s after 552 and changes nothing: ' || :'LAST_ERROR_MESSAGE');
select pg_temp.check((select f from fp0) = '24d8db00a528b9e363869f348366f946/1489',
  'B1 installed on production''s functions after 552 (24d8db00.../1489): ' || (select f from fp0));
\ir ../../../supabase/553_only_an_owner_changes_a_products_commission_settings.sql
\endif
set local search_path = public;

-- ═════ Helpers and fixtures (invented) ═════
create temp table fx(k text primary key, v uuid);
create function pg_temp.fx(key text) returns uuid language sql as $$ select v from fx where k = key $$;
create function pg_temp.put(key text, val uuid) returns uuid language sql as
$$ insert into fx values (key, val) on conflict (k) do update set v = excluded.v returning v $$;
create temp table sfx as select lower(substr(md5(gen_random_uuid()::text), 1, 6)) as s;
create function pg_temp.sfx() returns text language sql as $$ select s from sfx $$;
create function pg_temp.as_(who text, q text) returns text language plpgsql as $f$
declare v text; s text; m text;
begin
  begin
    if who = 'anon' then
      perform set_config('request.jwt.claim.sub', '', true);
      perform set_config('request.jwt.claim.role', 'anon', true);
      perform set_config('request.jwt.claims', '{"role":"anon"}', true);
      execute 'set local role anon';
    elsif who = 'service' then
      perform set_config('request.jwt.claim.sub', '', true);
      perform set_config('request.jwt.claim.role', 'service_role', true);
      perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
      execute 'set local role service_role';
    elsif who like 'pg:%' then
      perform set_config('request.jwt.claim.sub', pg_temp.fx(substr(who, 4))::text, true);
      perform set_config('request.jwt.claim.role', 'authenticated', true);
      perform set_config('request.jwt.claims', json_build_object('sub', pg_temp.fx(substr(who, 4)), 'role', 'authenticated')::text, true);
    else
      perform set_config('request.jwt.claim.sub', pg_temp.fx(who)::text, true);
      perform set_config('request.jwt.claim.role', 'authenticated', true);
      perform set_config('request.jwt.claims', json_build_object('sub', pg_temp.fx(who), 'role', 'authenticated')::text, true);
      execute 'set local role authenticated';
    end if;
    execute q into v;
    execute 'reset role';
    return 'ok:' || coalesce(v, '');
  exception when others then
    get stacked diagnostics s = returned_sqlstate, m = message_text;
    execute 'reset role';
    return 'ERR ' || s || ' ' || m;
  end;
end $f$;
create function pg_temp.must(who text, q text) returns text language plpgsql as $f$
declare t text := pg_temp.as_(who, q);
begin
  if t not like 'ok:%' then raise exception 'FIXTURE (%): % -> %', who, q, t; end if;
  return substr(t, 4);
end $f$;


create function pg_temp.save(who text, item text, fields jsonb) returns text language sql as $$
  select pg_temp.as_(who, format('select public.save_product(%L, %L::jsonb, null, null)::text', pg_temp.fx(item), fields)) $$;
create function pg_temp.add(who text, fields jsonb) returns text language sql as $$
  select pg_temp.as_(who, format('select public.save_product(null, %L::jsonb, null, null)::text', fields)) $$;
create function pg_temp.state(item text) returns text language sql as $$
  select p.product_type::text || '/' || p.no_affiliate_commission || '/' || p.name from public.products p where p.id = pg_temp.fx(item) $$;
create function pg_temp.audits(item text) returns int language sql as $$
  select count(*)::int from public.audit_logs a where a.table_name = 'products' and a.record_id = pg_temp.fx(item) $$;
create function pg_temp.mk(key text, ty text, sw boolean) returns uuid language plpgsql as $$
declare u uuid;
begin
  insert into public.products(name, sku, product_type, no_affiliate_commission)
  values ('Testing 553 ' || key, 'T553-' || key || '-' || pg_temp.sfx(), ty::public.product_type, sw) returning id into u;
  return pg_temp.put(key, u);
end $$;
do $fx$
declare r record; u uuid; s text := pg_temp.sfx();
begin
  for r in select * from (values ('own', 'owner'), ('mgr', 'manager'), ('invm', 'inventory_manager'), ('adm', 'admin'), ('stf', 'staff')) t(k, role) loop
    insert into auth.users(id, email, email_confirmed_at) values (gen_random_uuid(), 't553-' || r.k || '-' || s || '@example.invalid', now()) returning id into u;
    insert into public.profiles(id, full_name, email, role, is_active) values (u, 'Testing 553 ' || r.k, 't553-' || r.k || '-' || s || '@example.invalid', r.role::public.user_role, true);
    perform pg_temp.put(r.k, u);
    -- each role's own products: an own one (its type changed), a third-party one (switched on), a
    -- switched third-party one (switched off), an own one (edited, settings as they are)
    perform pg_temp.mk('ty:' || r.k, 'own', false), pg_temp.mk('on:' || r.k, 'third_party', false),
            pg_temp.mk('off:' || r.k, 'third_party', true), pg_temp.mk('ed:' || r.k, 'own', false),
            pg_temp.mk('svc:' || r.k, 'third_party', true);
  end loop;
end $fx$;

-- ═════ Y Byte for byte: what was allowed before is the same ═════
create function pg_temp.ysaves() returns text language plpgsql as $$
declare t text := '';
begin
  t := t || pg_temp.save('mgr', 'ed:mgr', '{"name": "Testing 553 ed:mgr renamed", "description": "Made up"}') || E'\n';
  t := t || pg_temp.save('mgr', 'ed:mgr', jsonb_build_object('name', 'Testing 553 ed:mgr again', 'product_type', 'own', 'no_affiliate_commission', false)) || E'\n';
  t := t || pg_temp.save('invm', 'ed:invm', '{"uom": "box", "barcode": "553000"}') || E'\n';
  t := t || pg_temp.save('own', 'ty:own', '{"product_type": "third_party"}') || E'\n';
  t := t || pg_temp.save('own', 'on:own', '{"no_affiliate_commission": true}') || E'\n';
  t := t || regexp_replace(pg_temp.add('invm', jsonb_build_object('name', 'Testing 553 new by invm', 'sku', 'T553-newy-' || pg_temp.sfx(), 'product_type', 'third_party')),
                           '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}', 'ID', 'g') || E'\n';
  t := t || (select string_agg(p.name || '|' || p.product_type || '|' || p.no_affiliate_commission || '|' || coalesce(p.uom, '') || '|' || coalesce(p.barcode, '')
                               || '|' || coalesce(p.description, '') || '|' || p.updated_at, E'\n' order by p.name)
               from public.products p where p.name like 'Testing 553 %') || E'\n';
  t := t || (select string_agg(a.action || '|' || coalesce(a.changed_by::text, '') || '|' || coalesce(a.actor_role, '') || '|'
                               || coalesce((a.old_data - 'id')::text, '') || '|' || ((a.new_data - 'id')::text), E'\n'
                               order by a.new_data ->> 'name', a.action)
               from public.audit_logs a join public.products p on p.id = a.record_id where a.table_name = 'products' and p.name like 'Testing 553 %');
  return t;
end $$;
\set y_undone false
savepoint y0;
\set ON_ERROR_STOP off
\ir ../undo-553.sql
select true as y_undone \gset
\set ON_ERROR_STOP on
\if :y_undone
select pg_temp.ysaves() as y_before \gset
\else
\set y_before 'the undo refused'
\endif
rollback to savepoint y0;
select pg_temp.ysaves() as y_after \gset
select pg_temp.check(:'y_before' <> 'the undo refused', 'Y0 553''s undo runs here (save_product is 553''s)');
select pg_temp.check(:'y_before' = 'the undo refused' or (:'y_before' = :'y_after' and :'y_after' not like '%ERR%'),
  'Y1 the saves allowed before 553 (a Manager''s edits, one with the keys sent as they are, an Inventory Manager''s, the Owner''s type and switch, a new product by an Inventory Manager) leave the same rows and audit entries with 553 as without it');
\if :{?verbose}
\echo :y_before
\echo =====
\echo :y_after
\endif

-- ═════ M The matrix ═════
create temp table m_res(who text, c text, got text, ok boolean);
do $M$
declare r record; c record; a0 int; a1 int; s0 text; res text; v_sku text; v_ok boolean;
  c_new constant text := 'ERR 42501 Only an Owner can change a product''s commission settings (type or No commission for affiliates).';
  c_old constant text := 'ERR 42501 Only an Owner, Manager or Inventory Manager can add or change products.';
begin
  for r in select * from (values ('own', 'owner'), ('mgr', 'editor'), ('invm', 'editor'), ('adm', 'none'), ('stf', 'none')) t(who, kind) loop
    for c in select * from (values
        ('type', 'ty', '{"product_type": "third_party"}'::jsonb, 'third_party/false'),
        ('switch on', 'on', '{"no_affiliate_commission": true}'::jsonb, 'third_party/true'),
        ('switch off', 'off', '{"no_affiliate_commission": false}'::jsonb, 'third_party/false'),
        ('edit, keys left out', 'ed', '{"description": "Testing 553 edited"}'::jsonb, 'own/false'),
        ('edit, keys as they are', 'ed', '{"description": "Testing 553 edited again", "product_type": "own", "no_affiliate_commission": false}'::jsonb, 'own/false')) t(c, k, f, want) loop
      s0 := pg_temp.state(c.k || ':' || r.who); a0 := pg_temp.audits(c.k || ':' || r.who);
      res := pg_temp.save(r.who, c.k || ':' || r.who, c.f);
      a1 := pg_temp.audits(c.k || ':' || r.who);
      if r.kind = 'owner' or (r.kind = 'editor' and c.c like 'edit%') then
        v_ok := res like 'ok:%' and pg_temp.state(c.k || ':' || r.who) like c.want || '/%' and a1 = a0 + 1;
      elsif r.kind = 'editor' then
        v_ok := res = c_new and pg_temp.state(c.k || ':' || r.who) = s0 and a1 = a0;
      else
        v_ok := res = c_old and pg_temp.state(c.k || ':' || r.who) = s0 and a1 = a0;
      end if;
      insert into m_res values (r.who, c.c, res, v_ok);
    end loop;
    -- new products
    v_sku := 'T553-new-' || r.who || '-' || pg_temp.sfx();
    res := pg_temp.add(r.who, jsonb_build_object('name', 'Testing 553 new ' || r.who, 'sku', v_sku, 'product_type', 'third_party'));
    v_ok := case when r.kind = 'none' then res = c_old and not exists (select 1 from public.products where products.sku = v_sku)
                 else res like 'ok:%' and exists (select 1 from public.products p where p.sku = v_sku and p.product_type = 'third_party' and not p.no_affiliate_commission)
                      and (select count(*) from public.audit_logs a join public.products p on p.id = a.record_id where p.sku = v_sku and a.action = 'product_created') = 1 end;
    insert into m_res values (r.who, 'new with a type', res, v_ok);
    v_sku := 'T553-newsw-' || r.who || '-' || pg_temp.sfx();
    res := pg_temp.add(r.who, jsonb_build_object('name', 'Testing 553 new switched ' || r.who, 'sku', v_sku, 'product_type', 'own', 'no_affiliate_commission', true));
    v_ok := case when r.kind = 'owner' then res like 'ok:%' and exists (select 1 from public.products p where p.sku = v_sku and p.no_affiliate_commission)
                 when r.kind = 'editor' then res = c_new and not exists (select 1 from public.products p where p.sku = v_sku)
                 else res = c_old and not exists (select 1 from public.products p where p.sku = v_sku) end;
    insert into m_res values (r.who, 'new with the switch on', res, v_ok);
    v_sku := 'T553-newoff-' || r.who || '-' || pg_temp.sfx();
    res := pg_temp.add(r.who, jsonb_build_object('name', 'Testing 553 new off ' || r.who, 'sku', v_sku, 'product_type', 'own', 'no_affiliate_commission', false));
    v_ok := case when r.kind = 'none' then res = c_old else res like 'ok:%' and exists (select 1 from public.products p where p.sku = v_sku and not p.no_affiliate_commission) end;
    insert into m_res values (r.who, 'new with the switch off', res, v_ok);
  end loop;
end $M$;
select pg_temp.check(m.ok, 'M ' || m.who || ' / ' || m.c || ': ' || left(m.got, 110)) from m_res m order by m.who, m.c;
select pg_temp.check((select count(*) from m_res) = 40, 'M0 every role and case ran (40): ' || (select count(*) from m_res));

-- ═════ C 551's clearing rule, the secret key ═════
select pg_temp.save('mgr', 'svc:mgr', '{"product_type": "no_commission"}') as c_mgr, pg_temp.save('own', 'svc:own', '{"product_type": "no_commission"}') as c_own \gset
select pg_temp.check(:'c_mgr' = 'ERR 42501 Only an Owner can change a product''s commission settings (type or No commission for affiliates).'
                     and pg_temp.state('svc:mgr') like 'third_party/true/%'
                     and :'c_own' like 'ok:%' and pg_temp.state('svc:own') like 'no_commission/false/%'
                     and (select a.old_data ->> 'no_affiliate_commission' || '>' || (a.new_data ->> 'no_affiliate_commission') from public.audit_logs a
                           where a.table_name = 'products' and a.record_id = pg_temp.fx('svc:own') and a.new_data ->> 'product_type' = 'no_commission') = 'true>false',
  'C1 the Owner makes a switched product a No-commission one: the switch is cleared (in its audit entry); a Manager is refused: ' || :'c_mgr');
select pg_temp.as_('service', format('select public.save_product(%L, %L::jsonb, null, null)::text', pg_temp.fx('ty:mgr'), '{"product_type": "no_commission"}')) as c_svc \gset
select pg_temp.check(:'c_svc' = 'ERR 42501 Only an Owner can change a product''s commission settings (type or No commission for affiliates).'
                     and pg_temp.state('ty:mgr') like 'own/false/%',
  'C2 the secret key is refused a type change (535''s Owner check): ' || :'c_svc');
select pg_temp.as_('service', format('select public.save_product(%L, %L::jsonb, null, null)::text', pg_temp.fx('ed:stf'), '{"description": "Testing 553 by the server"}')) as c_svc2 \gset
select pg_temp.check(:'c_svc2' like 'ok:%', 'C3 the secret key still saves other fields, as before: ' || left(:'c_svc2', 60));

-- ═════ D Direct writes ═════
select pg_temp.as_('mgr', format('with u as (update public.products set product_type = %L, no_affiliate_commission = true where id = %L returning 1) select count(*)::text from u',
                                 'no_commission', pg_temp.fx('ed:mgr'))) as d_mgr,
       pg_temp.as_('own', format('with u as (update public.products set no_affiliate_commission = true where id = %L returning 1) select count(*)::text from u',
                                 pg_temp.fx('ed:own'))) as d_own,
       pg_temp.as_('anon', format('with u as (update public.products set product_type = %L where id = %L returning 1) select count(*)::text from u',
                                  'third_party', pg_temp.fx('ed:invm'))) as d_anon \gset
select pg_temp.check((:'d_mgr' = 'ok:0' or :'d_mgr' like 'ERR 42501%') and (:'d_own' = 'ok:0' or :'d_own' like 'ERR 42501%')
                     and (:'d_anon' = 'ok:0' or :'d_anon' like 'ERR 42501%')
                     and pg_temp.state('ed:mgr') like 'own/false/%' and pg_temp.state('ed:own') like 'own/false/%' and pg_temp.state('ed:invm') like 'own/false/%',
  'D1 direct writes to products by a Manager, an Owner and anon change no row: ' || :'d_mgr' || ' ' || :'d_own' || ' ' || :'d_anon');

-- ═════ R Rights and pins ═════
select pg_temp.check(md5(pg_get_functiondef('public.save_product(uuid,jsonb,uuid[],uuid[])'::regprocedure)) = 'aea7a7664a18830f93f3fad99ec1c949'
                     and (select coalesce(string_agg(x::text, ',' order by x::text), '') from pg_proc p, unnest(p.proacl) x
                           where p.oid = 'public.save_product(uuid,jsonb,uuid[],uuid[])'::regprocedure) = 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
  'R1 save_product: 553''s AFTER md5, its grants as before');
select pg_temp.check((select f from fp0) = case when :'mode' = 'install' then '24d8db00a528b9e363869f348366f946/1489' else '80ed54181bf73ddaf2b1d3c11cb2a0cf/1489' end,
  'R2 the function fingerprint where this ran: ' || (select f from fp0));
select pg_temp.check(pg_temp.fp() = '80ed54181bf73ddaf2b1d3c11cb2a0cf/1489', 'R3 the function fingerprint with 553: ' || pg_temp.fp());

\if :by_us
-- ═════ U The undo ═════
savepoint u0;
create or replace function public.save_product(p_id uuid, p_fields jsonb, p_category_ids uuid[] default null, p_supplier_ids uuid[] default null)
  returns jsonb language plpgsql security definer set search_path = public, pg_temp as $f$ begin return '{}'::jsonb; end $f$;
\set ON_ERROR_STOP off
\ir ../undo-553.sql
\set ON_ERROR_STOP on
rollback to savepoint u0;
select pg_temp.check(:'LAST_ERROR_MESSAGE' like 'undo 553: 553 is not in on this database%', 'U0 the undo refuses a save_product that is not 553''s: ' || :'LAST_ERROR_MESSAGE');
savepoint u1;
\ir ../undo-553.sql
select pg_temp.check(pg_temp.fp() = '24d8db00a528b9e363869f348366f946/1489', 'U1 the undo puts save_product back (fingerprint 24d8db00.../1489): ' || pg_temp.fp());
savepoint u2;
\set ON_ERROR_STOP off
\ir ../undo-553.sql
\set ON_ERROR_STOP on
rollback to savepoint u2;
select pg_temp.check(:'LAST_ERROR_MESSAGE' like 'undo 553: 553 is not in on this database%', 'U2 a second undo refuses: ' || :'LAST_ERROR_MESSAGE');
\ir ../../../supabase/553_only_an_owner_changes_a_products_commission_settings.sql
select pg_temp.check(pg_temp.fp() = '80ed54181bf73ddaf2b1d3c11cb2a0cf/1489', 'U3 553 after the undo makes the same again');
rollback to savepoint u1;
savepoint x1;
\set ON_ERROR_STOP off
\ir ../../../supabase/553_only_an_owner_changes_a_products_commission_settings.sql
\set ON_ERROR_STOP on
rollback to savepoint x1;
select pg_temp.check(:'LAST_ERROR_MESSAGE' like '553 is already in on this database%', 'X1 553 a second time refuses: ' || :'LAST_ERROR_MESSAGE');
\else
\echo NOTE  B0, B1, U and X are skipped (553 was not installed by this file)
\endif

do $$ declare v_failed bigint; v_rows bigint; begin
  select case when is_called then last_value else 0 end into v_failed from pg_temp.failed_n_seq;
  select count(*) into v_rows from failed;
  if v_failed > 0 then raise exception '% check(s) failed. Still recorded: %. %', v_failed, coalesce((select string_agg(msg, E'\n' order by n) from failed), '(none)'), case when v_failed > v_rows then format('%s failure(s) were undone by a rollback to savepoint; see the FAIL lines printed above.', v_failed - v_rows) else '' end; end if;
  raise notice 'All 553 checks passed.';
end $$;
rollback;
