-- 576: tell the invoices apart (FOC, unpaid, partially paid, paid, redeemed with credit), and "Wallet — X" becomes
-- "Redeem Products — X" (the Owner, 31 Dec 2026).
--
--   A  The label table, every row: each invented invoice's credit_paid and money_paid in the list and on the customer page, and
--      which buttons (old and new values of p_status) list it, as the table says.
--   B  A correction that moves a payment from money to credit and back: the figures and the buttons follow, the credit lot is
--      spent and given back.
--   C  Every old answer: invoice_list_page and invoice_list_view for every login (Owner, Admin, Manager of one store, Staff of
--      the other, Inventory Manager, nobody signed in), every old p_status (and two unknown ones), all stores and each store,
--      sorts and searches: exactly as before 576 once credit_paid and money_paid are left out (the view: also the method names
--      put back); the refusals as before. customer_purchase_timeline the same. Each new filter value: its count.
--   D  The names: the nine renamed, nothing else; ids, flags, categories, sources as before; the lock still refuses a rename, a
--      reconfiguration and a delete, signed in or not; the rights of every function and of the table as before; the new function
--      is no endpoint.
--   E  Undo: the functions exactly as before (fingerprint), the names back, every answer as before.
--
-- Every name is invented; emails are @example.com and phones are ACMA's fictional mobile range. Disposable local database only;
-- everything is rolled back. 576 is installed by the suite. It needs the nine system wallet methods "Wallet — ..." (production's).
--   psql -X -f scripts/invoices/tests/invoice-labels-576.sql      (-v mig=<file>: install that file instead, for deliberate breaks)
\set ON_ERROR_STOP on
select current_database() = 'postgres' as on_hosted \gset
\if :on_hosted
do $$ begin raise exception 'not run: a database named postgres may be a hosted project''s'; end $$;
\endif
\o /dev/null
begin;
set local statement_timeout = '300s';
set local lock_timeout = '10s';
select to_regprocedure('public.invoice_credit_money(uuid[])') is not null as has_576 \gset
\if :has_576
do $$ begin raise exception 'not run: 576 is in already; this suite installs it itself'; end $$;
\endif

-- A failure is counted by a sequence, which no rollback undoes.
create temp sequence checks;
create temp sequence failed_n;
create function pg_temp.check(ok boolean, msg text) returns void language plpgsql as
$$begin perform nextval('pg_temp.checks'); if ok is distinct from true then perform nextval('pg_temp.failed_n'); raise notice 'FAIL  %', msg; else raise notice 'PASS  %', msg; end if; end$$;
create temp table fx(k text primary key, v uuid);
create function pg_temp.fx(key text) returns uuid language sql as $$ select v from fx where k = key $$;
create function pg_temp.putx(key text, val uuid) returns uuid language sql as $$ insert into fx values (key, val) on conflict (k) do update set v = excluded.v returning v $$;
create function pg_temp.as_user(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', case when p is null then '' else json_build_object('sub', p, 'role', 'authenticated')::text end, true);
  perform set_config('request.jwt.claim.sub', coalesce(p::text, ''), true);
  perform set_config('request.jwt.claim.role', case when p is null then 'anon' else 'authenticated' end, true);
end $$;
create function pg_temp.fp() returns text language sql as $$
  select md5(string_agg(md5(pg_get_functiondef(p.oid)), '' order by p.oid::regprocedure::text)) || '/' || count(*) from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' $$;
-- credit_paid and money_paid left out, at any depth; the new names read as the old ones
create function pg_temp.old_shape(j jsonb) returns jsonb language plpgsql immutable as $$
begin
  if jsonb_typeof(j) = 'object' then
    return (select coalesce(jsonb_object_agg(k, pg_temp.old_shape(v)), '{}') from jsonb_each(j - 'credit_paid' - 'money_paid') e(k, v));
  elsif jsonb_typeof(j) = 'array' then
    return (select coalesce(jsonb_agg(pg_temp.old_shape(v) order by n), '[]') from jsonb_array_elements(j) with ordinality a(v, n));
  elsif jsonb_typeof(j) = 'string' then
    return to_jsonb(replace(j #>> '{}', 'Redeem Products — ', 'Wallet — '));
  end if;
  return j;
end $$;
-- one question as a login (null: nobody signed in); the answer, or the refusal
create function pg_temp.ask(p_user uuid, q text) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform pg_temp.as_user(p_user);
  if p_user is null then set local role anon; else set local role authenticated; end if;
  begin execute q into r;
  exception when others then r := jsonb_build_object('refused', sqlstate, 'message', sqlerrm); end;
  reset role;
  perform pg_temp.as_user(pg_temp.fx('own'));
  return r;
end $$;
create function pg_temp.list(p_user uuid, p_status text, p_store uuid default null, p_search text default null, p_sort text default 'created_at',
                             p_dir text default 'desc', p_limit int default 200, p_offset int default 0) returns jsonb language sql as $$
  select pg_temp.ask(p_user, format('select public.invoice_list_page(%L, %L, %L, null, null, %L, %L, %L, %s, %s)',
                                    p_search, p_status, 'all', p_store, p_sort, p_dir, p_limit, p_offset)) $$;
create function pg_temp.ids(j jsonb) returns uuid[] language sql as
$$ select coalesce(array_agg((r->>'id')::uuid order by (r->>'id')), '{}') from jsonb_array_elements(j->'rows') r $$;
create function pg_temp.row_of(j jsonb, inv uuid) returns jsonb language sql as
$$ select r from jsonb_array_elements(j->'rows') r where (r->>'id')::uuid = inv $$;
-- the questions of C: every login x status x store, a few sorts and searches, the view, the customer page
create function pg_temp.questions() returns table(n int, who text, q text) language sql as $$
  with who(k) as (values ('own'), ('adm'), ('man'), ('s1'), ('s2'), ('im'), ('nobody')),
       st(s) as (values (null::text), (''), ('draft'), ('unpaid'), ('partially_paid'), ('paid'), ('cancellation_requested'), ('cancelled'),
                        ('refund_requested'), ('refunded'), ('completed_foc'), ('Paid'), ('nonsense')),
       so(k) as (values (null::text), ('st'), ('st2'))
  select (row_number() over ())::int, w.k, q from (
    select w.k as wk, format('select public.invoice_list_page(null, %L, ''all'', null, null, %L, ''created_at'', ''desc'', 200, 0)', st.s, pg_temp.fx(so.k)) as q
      from who w, st, so
    union all
    select w.k, format('select public.invoice_list_page(%L, %L, %L, %L, %L, %L, %L, %L, %s, %s)', a.q, a.s, a.m, a.f, a.t, pg_temp.fx(a.so), a.sort, a.dir, a.l, a.o)
      from who w, (values (null, null, 'all', null, null, null, 'customer', 'asc', 3, 2), (null, 'paid', 'all', null, null, 'st', 'total', 'desc', 2, 1),
                          ('X576', null, 'all', null, null, null, 'outstanding', 'asc', 50, 0), ('X576 Lumen', null, 'all', null, null, null, 'status', 'asc', 50, 0),
                          ('+6149157', null, 'all', null, null, null, 'invoice_no', 'desc', 50, 0), (null, null, 'confirmed', '2026-01-01', '2027-12-31', null, 'business_date', 'asc', 50, 0),
                          (null, null, 'pending', null, null, null, 'created_at', 'desc', 50, 0), (null, null, 'all', '2027-02-01', '2027-01-01', null, 'created_at', 'desc', 5, 0),
                          (null, null, 'all', null, null, null, 'nonsense', 'desc', 5, 0))
             a(q, s, m, f, t, so, sort, dir, l, o)
    union all
    select w.k, format('select to_jsonb(public.invoice_list_view(null, %L, ''all'', null, null, %L, ''created_at'', ''desc'', 200, 0))', st.s, pg_temp.fx(so.k))
      from who w, (values (null::text), ('paid'), ('partially_paid'), ('completed_foc')) st(s), so
    union all
    select w.k, format('select public.customer_purchase_timeline(%L)', pg_temp.fx(c.k))
      from who w, (values ('c1'), ('c2')) c(k)
  ) x(wk, q) join who w on w.k = x.wk $$;

-- ── An invented shop ──────────────────────────────────────────────────────────────────────────────────────────────
do $$
declare u uuid; v uuid; x record; st uuid; st2 uuid;
begin
  insert into app_settings default values on conflict do nothing;
  for x in select * from (values ('own', 'X576 Owner', 'owner'), ('adm', 'X576 Admin', 'admin'), ('man', 'X576 Manager', 'manager'),
                                 ('im', 'X576 Stock Keeper', 'inventory_manager'), ('s1', 'X576 Staff One', 'staff'), ('s2', 'X576 Staff Two', 'staff')) y(k, n, r) loop
    insert into auth.users(id, email) values (gen_random_uuid(), 'x576-' || x.k || '@example.com') returning id into u;
    insert into profiles(id, full_name, email, role) values (u, x.n, 'x576-' || x.k || '@example.com', x.r::user_role);
    perform pg_temp.putx(x.k, u);
  end loop;
  perform pg_temp.as_user(pg_temp.fx('own'));
  insert into stores(name, code, country_code) values ('X576 Centre', 'X576C', 'SG') returning id into st; perform pg_temp.putx('st', st);
  insert into stores(name, code, country_code) values ('X576 Kiosk', 'X576K', 'SG') returning id into st2; perform pg_temp.putx('st2', st2);
  -- the Manager and Staff One at the Centre only, Staff Two at the Kiosk only, the Stock Keeper at both
  insert into user_store_assignments(user_id, store_id) values (pg_temp.fx('man'), st), (pg_temp.fx('s1'), st), (pg_temp.fx('s2'), st2),
                                                               (pg_temp.fx('im'), st), (pg_temp.fx('im'), st2);
  insert into payment_methods(name, is_active) values ('X576 Cash', true) returning id into v; perform pg_temp.putx('cash', v);
  -- production's "Wallet — Paid Credit" (82), found by what it is, not by its name
  perform pg_temp.putx('credit', (select id from payment_methods where is_system and is_wallet_credit and wallet_category = 'paid' and wallet_source is null));
  insert into customers(full_name, phone) values ('X576 Lumen Customer', '+61491570152') returning id into v; perform pg_temp.putx('c1', v);
  insert into customers(full_name, phone) values ('X576 Other Customer', '+61491570153') returning id into v; perform pg_temp.putx('c2', v);
  insert into products(name, sku, product_type) values ('X576 Lamp', 'X576-L', 'own') returning id into v; perform pg_temp.putx('L', v);
  insert into store_inventory(store_id, product_id, current_qty) values (st, v, 1000), (st2, v, 1000);
  perform set_product_prices(s, v, 100, 100, 'available') from unnest(array[st, st2]) s;
  -- credit for the customer: 1000 of paid credit, an opening balance
  perform grant_customer_credit(pg_temp.fx('c1'), 'paid', 1000, 'opening_balance', null, st, sg_today(), null, 'X576 test', null, null, pg_temp.fx('own'), null);
end $$;
select pg_temp.check(pg_temp.fx('credit') is not null and (select count(*) from payment_methods where left(name, 9) = 'Wallet — ') = 9,
  'setup: the nine system wallet methods are there, one of them the plain paid credit');

-- one invoice of one Lamp (100) for c1 at a store; payments: list of (method key, amount)
create function pg_temp.sell(p_key text, p_store text, p_pays jsonb, p_customer text default 'c1') returns uuid language plpgsql as $$
declare inv uuid; x jsonb;
begin
  inv := create_invoice_with_details(pg_temp.fx(p_store), pg_temp.fx(p_customer),
           jsonb_build_array(jsonb_build_object('kind', 'product', 'product_id', pg_temp.fx('L'), 'quantity', 1)),
           jsonb_build_object('business_date', sg_today()::text, 'service_staff', jsonb_build_array(pg_temp.fx('s1')::text)));
  for x in select * from jsonb_array_elements(p_pays) loop
    perform record_invoice_payment(inv, jsonb_build_array(jsonb_build_object('payment_method_id', pg_temp.fx(x->>0), 'amount', (x->>1)::numeric)), gen_random_uuid());
  end loop;
  perform pg_temp.putx(p_key, inv);
  return inv;
end $$;

-- ── A: one invoice for each row of the label table ─────────────────────────────────────────────────────────────────
-- (status, credit, money, the labels the pages put on, as the brief's table says)
create temp table lab(k text primary key, status text, credit numeric, money numeric, labels text[]);
do $$
begin
  perform pg_temp.sell('UNP', 'st', '[]');                                             -- unpaid
  perform pg_temp.sell('PPM', 'st', '[["cash", 40]]');                                 -- part paid with money
  perform pg_temp.sell('PPC', 'st', '[["credit", 40]]');                               -- part paid with credit
  perform pg_temp.sell('PPB', 'st2', '[["credit", 30], ["cash", 20]]');                -- part paid with both
  perform pg_temp.sell('RC',  'st', '[["credit", 100]]');                              -- paid with credit alone
  perform pg_temp.sell('MIX', 'st2', '[["credit", 60], ["cash", 40]]');                -- paid with both
  perform pg_temp.sell('PM',  'st', '[["cash", 100]]');                                -- paid with money
  perform pg_temp.sell('PM2', 'st2', '[["cash", 100]]', 'c2');                         -- paid with money, another customer and store
  perform pg_temp.sell('EX0', 'st', '[]');  update invoices set status = 'paid', total_amount = 0, subtotal = 0 where id = pg_temp.fx('EX0');  -- an exchange of S$0
  perform pg_temp.sell('FOC', 'st', '[]');  update invoices set status = 'completed_foc' where id = pg_temp.fx('FOC');
  perform pg_temp.sell('CAN', 'st', '[]');  update invoices set status = 'cancelled' where id = pg_temp.fx('CAN');
  perform pg_temp.sell('REF', 'st2', '[]'); update invoices set status = 'refunded' where id = pg_temp.fx('REF');
  perform pg_temp.sell('DRA', 'st', '[]');  update invoices set status = 'draft' where id = pg_temp.fx('DRA');
  perform pg_temp.sell('CRQ', 'st', '[]');  update invoices set status = 'cancellation_requested' where id = pg_temp.fx('CRQ');
  perform pg_temp.sell('RRQ', 'st', '[["credit", 100]]'); update invoices set status = 'refund_requested' where id = pg_temp.fx('RRQ');
end $$;
insert into lab values
  ('UNP', 'unpaid', 0, 0, '{Unpaid}'),
  ('PPM', 'partially_paid', 0, 40, '{Partially Paid}'),
  ('PPC', 'partially_paid', 40, 0, '{Partially Paid,Redeem Products}'),
  ('PPB', 'partially_paid', 30, 20, '{Partially Paid,Redeem Products}'),
  ('RC',  'paid', 100, 0, '{Redeem Products}'),
  ('MIX', 'paid', 60, 40, '{Paid,Redeem Products}'),
  ('PM',  'paid', 0, 100, '{Paid}'),
  ('PM2', 'paid', 0, 100, '{Paid}'),
  ('EX0', 'paid', 0, 0, '{Paid}'),
  ('FOC', 'completed_foc', 0, 0, '{FOC}'),
  ('CAN', 'cancelled', 0, 0, '{Cancelled}'),
  ('REF', 'refunded', 0, 0, '{Refunded}'),
  ('DRA', 'draft', 0, 0, '{Draft}'),
  ('CRQ', 'cancellation_requested', 0, 0, '{Cancellation Requested}'),
  ('RRQ', 'refund_requested', 100, 0, '{Refund Requested}');
-- the button of each label (the brief's order), and its p_status
create temp table btn(label text, status text);
insert into btn values ('Unpaid', 'unpaid'), ('Partially Paid', 'partially_paid'), ('Paid', 'paid_money'), ('Redeem Products', 'redeem_products'),
                       ('FOC', 'completed_foc'), ('Cancelled', 'cancelled'), ('Refunded', 'refunded');
select pg_temp.check((select count(*) from lab l join invoices i on i.id = pg_temp.fx(l.k) where i.status::text = l.status) = 15,
  'A0 the fifteen invented invoices have the statuses of the table');

-- ── C (before 576): every answer ───────────────────────────────────────────────────────────────────────────────────
create temp table before_q as select n, who, q, pg_temp.ask(pg_temp.fx(who), q) as a from pg_temp.questions();
create temp table before_fp as select pg_temp.fp() as fp;
create temp table before_acl as
  select p.oid::regprocedure::text as sig, p.proacl::text as acl, p.prosecdef, p.proowner from pg_proc p where p.pronamespace = 'public'::regnamespace
  union all select 'table ' || c.relname, c.relacl::text, c.relrowsecurity, c.relowner from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'v', 'm')
  union all select 'policy ' || tablename || ' ' || policyname, roles::text || coalesce(qual, '') || coalesce(with_check, ''), permissive = 'PERMISSIVE', 0::oid from pg_policies where schemaname = 'public';
create temp table before_pm as select id, name, is_active, deleted_at, is_wallet_credit, wallet_category, is_system, wallet_source from payment_methods;
create temp table before_search as select pg_temp.ids(pg_temp.list(pg_temp.fx('own'), null, null, 'Wallet — Paid')) as w,
                                          pg_temp.ids(pg_temp.list(pg_temp.fx('own'), null, null, 'Redeem')) as r;
select pg_temp.check((select count(*) from before_q where a ? 'refused') between 1 and (select count(*) from before_q) - 50,
  'C0 before 576: some questions are refused (the Stock Keeper, nobody signed in), most answered');

\o
\if :{?mig}
\i :mig
\else
\ir ../../../supabase/576_invoice_labels_and_redeem_products.sql
\endif
\o /dev/null
select pg_temp.check(true, '576 installed');

-- ── A: the figures and the buttons ─────────────────────────────────────────────────────────────────────────────────
create temp table after_all as select pg_temp.list(pg_temp.fx('own'), null) as j;
select pg_temp.check(
  (select (pg_temp.row_of(j, pg_temp.fx(l.k))->>'credit_paid')::numeric = l.credit and (pg_temp.row_of(j, pg_temp.fx(l.k))->>'money_paid')::numeric = l.money
     and pg_temp.row_of(j, pg_temp.fx(l.k))->>'status' = l.status from after_all), 'A1 ' || l.k || ' (' || l.status || '): credit ' || l.credit || ', money ' || l.money || ' in the list')
  from lab l order by l.k;
select pg_temp.check(
  (select (r->>'credit_paid')::numeric = l.credit and (r->>'money_paid')::numeric = l.money
     from jsonb_array_elements(public.customer_purchase_timeline(pg_temp.fx('c1')) || public.customer_purchase_timeline(pg_temp.fx('c2'))) r
    where (r->>'invoice_id')::uuid = pg_temp.fx(l.k)), 'A2 ' || l.k || ': the same two figures on the customer page')
  from lab l order by l.k;
select pg_temp.check((select bool_and(r ? 'credit_paid' and r ? 'money_paid') from after_all, jsonb_array_elements(j->'rows') r),
  'A3 every row of the list carries both figures (0 when none)');
-- each button lists exactly the invoices whose labels hold its label (of the fifteen)
select pg_temp.check(
  (select array(select x from unnest(pg_temp.ids(pg_temp.list(pg_temp.fx('own'), b.status))) x where x = any (array(select pg_temp.fx(k) from lab)) order by x))
  = array(select pg_temp.fx(l.k) from lab l where b.label = any (l.labels) order by 1),
  'A4 button ' || b.label || ' (' || b.status || '): ' || (select string_agg(k, ' ' order by k) from lab l where b.label = any (l.labels)))
  from btn b;
select pg_temp.check(
  (select array(select x from unnest(pg_temp.ids(pg_temp.list(pg_temp.fx('own'), l.status))) x where x = any (array(select pg_temp.fx(k) from lab)) order by x))
  = array(select pg_temp.fx(k) from lab l2 where l2.status = l.status order by 1),
  'A5 the old value ' || l.status || ' lists its status, as before')
  from (select distinct status from lab) l;
-- the new buttons, per store and for the Manager and Staff of one store
select pg_temp.check(
  (select array(select x from unnest(pg_temp.ids(pg_temp.list(pg_temp.fx(w), s, pg_temp.fx(so)))) x where x = any (array(select pg_temp.fx(k) from lab)) order by x))
  = array(select pg_temp.fx(l.k) from lab l join invoices i on i.id = pg_temp.fx(l.k)
           where (case s when 'paid_money' then 'Paid' else 'Redeem Products' end) = any (l.labels)
             and i.store_id = any (case w when 'own' then array[pg_temp.fx('st'), pg_temp.fx('st2')] when 's2' then array[pg_temp.fx('st2')] else array[pg_temp.fx('st')] end)
             and (so is null or i.store_id = pg_temp.fx(so)) order by 1),
  'A6 ' || s || ' as ' || w || coalesce(' at ' || so, ''))
  from (values ('paid_money'), ('redeem_products')) a(s), (values ('own'), ('man'), ('s1'), ('s2')) b(w), (values (null), ('st'), ('st2')) c(so);
select pg_temp.check(pg_temp.list(pg_temp.fx('im'), s) ? 'refused' and pg_temp.list(null, s) ? 'refused', 'A7 ' || s || ': the Stock Keeper and nobody signed in are refused')
  from (values ('paid_money'), ('redeem_products')) a(s);
-- the counts and the summary of a new button agree with its rows; and on the copy's own invoices: paid = paid_money + credit-only
select pg_temp.check((select least((j->>'total')::int, 200) = jsonb_array_length(j->'rows') and (j->'summary'->>'matching')::int = (j->>'total')::int
                        from (select pg_temp.list(pg_temp.fx('own'), s) j) x), 'A8 ' || s || ': total, summary and rows agree')
  from (values ('paid_money'), ('redeem_products')) a(s);
select pg_temp.check(
  (select (pg_temp.list(pg_temp.fx('own'), 'paid')->>'total')::int)
  = (select (pg_temp.list(pg_temp.fx('own'), 'paid_money')->>'total')::int)
  + (select count(*) from invoices i join invoice_credit_money(array(select id from invoices)) c on c.invoice_id = i.id
      where i.deleted_at is null and i.status = 'paid' and c.credit_paid > 0 and not c.money_paid > 0),
  'A9 every store: Paid (old) = Paid (new) + paid with credit alone');
select pg_temp.check(
  (select (pg_temp.list(pg_temp.fx('own'), 'redeem_products')->>'total')::int)
  = (select count(*) from invoices i join invoice_credit_money(array(select id from invoices)) c on c.invoice_id = i.id
      where i.deleted_at is null and i.status in ('paid', 'partially_paid') and c.credit_paid > 0),
  'A10 every store: Redeem Products = paid or part paid with credit > 0');
-- pages of 7 one after another give the same rows in the same order as one page of 200
select pg_temp.check(
  (select array_agg(r->>'id' order by o, n) from generate_series(0, 4) o, jsonb_array_elements(pg_temp.list(pg_temp.fx(w), s, null, null, 'total', 'asc', 7, (o * 7)::int)->'rows') with ordinality a(r, n))
  is not distinct from (select array_agg(r->>'id' order by n) from jsonb_array_elements(pg_temp.list(pg_temp.fx(w), s, null, null, 'total', 'asc', 35, 0)->'rows') with ordinality a(r, n)),
  'A12 ' || s || ' as ' || w || ': page after page, the same rows in the same order')
  from (values ('paid_money'), ('redeem_products')) a(s), (values ('own'), ('s2')) b(w);
-- credit + money - the invoice's refunds = the paid amount the list shows, on every row the Owner sees (the copy's own refunds and
-- corrections too), and on every row of every customer's page
select pg_temp.check(
  (select count(*) from generate_series(0, (select count(*) from invoices) / 200) o, jsonb_array_elements(pg_temp.list(pg_temp.fx('own'), null, null, null, 'created_at', 'desc', 200, (o * 200)::int)->'rows') r
    where (r->>'credit_paid')::numeric + (r->>'money_paid')::numeric - coalesce((select sum(amount) from invoice_refunds f where f.invoice_id = (r->>'id')::uuid), 0)
          is distinct from (r->>'paid_amount')::numeric) = 0
  and (select count(*) from generate_series(0, (select count(*) from invoices) / 200) o, jsonb_array_elements(pg_temp.list(pg_temp.fx('own'), null, null, null, 'created_at', 'desc', 200, (o * 200)::int)->'rows') r)
      = (select count(*) from invoices i where i.deleted_at is null),
  'A13 every invoice in the list (' || (select count(*) from invoices where deleted_at is null) || ', ' || (select count(distinct invoice_id) from invoice_refunds) || ' with refunds): credit + money - refunds = paid');
select pg_temp.check(
  (select count(*) from (select distinct customer_id from invoices where customer_id is not null and deleted_at is null) c,
          jsonb_array_elements(public.customer_purchase_timeline(c.customer_id)) r
    where (r->>'credit_paid')::numeric + (r->>'money_paid')::numeric - coalesce((select sum(amount) from invoice_refunds f where f.invoice_id = (r->>'invoice_id')::uuid), 0)
          is distinct from coalesce((r->>'paid')::numeric, 0)) = 0,
  'A14 every customer''s page: credit + money - refunds = paid');
-- refunds are not looked at: the figures say how the invoice was paid
savepoint r;
do $$
declare inv uuid := pg_temp.fx('MIX'); p uuid;
begin
  p := (select id from invoice_payments where invoice_id = inv and payment_method_id = pg_temp.fx('credit'));
  insert into invoice_refunds(invoice_id, amount, payment_id, kind, reason) values (inv, 25, p, 'partial', 'X576 refund of credit');
  insert into invoice_refunds(invoice_id, amount, payment_id, kind, reason) values (inv, 10, null, 'partial', 'X576 refund naming no payment');
  perform pg_temp.check((select (credit_paid, money_paid) = (60::numeric, 40::numeric) from invoice_credit_money(array[inv]))
                        and (select credit_paid + money_paid - 35 from invoice_credit_money(array[inv])) = invoice_net_received(inv),
    'A15 a refund of 25 of the credit payment and 10 naming no payment: credit 60, money 40 as paid; the sum less the 35 = invoice_net_received');
end $$;
rollback to savepoint r;
-- the counts, for the report
create temp table counts as
  select s, (pg_temp.list(pg_temp.fx('own'), s)->>'total')::int as n
    from (values ('all'), ('unpaid'), ('partially_paid'), ('paid'), ('paid_money'), ('redeem_products'), ('completed_foc'), ('cancelled'), ('refunded'), ('draft')) a(s);
update counts set n = (pg_temp.list(pg_temp.fx('own'), null)->>'total')::int where s = 'all';
select pg_temp.check(true, 'A11 counts (Owner, every store): ' || (select string_agg(s || ' ' || n, ', ' order by s) from counts));

-- ── B: a correction from money to credit and back ──────────────────────────────────────────────────────────────────
savepoint b;
create temp table bal(step text, credit_left numeric);
create function pg_temp.credit_left() returns numeric language sql as
$$ select coalesce(sum(remaining_amount), 0) from customer_credit_lots where customer_id = pg_temp.fx('c1') $$;
do $$
declare inv uuid; p uuid; j jsonb;
begin
  inv := pg_temp.sell('COR', 'st', '[["cash", 100]]');
  insert into bal values ('start', pg_temp.credit_left());
  p := (select id from invoice_payments where invoice_id = inv and entry_kind = 'receipt');
  perform pg_temp.check((select (credit_paid, money_paid) = (0::numeric, 100::numeric) from invoice_credit_money(array[inv])), 'B1 paid with money: credit 0, money 100');
  perform correct_invoice_payment(p, 100, sg_today(), pg_temp.fx('credit'), 'X576 paid with credit in fact', gen_random_uuid());
  insert into bal values ('to credit', pg_temp.credit_left());
  perform pg_temp.check((select (credit_paid, money_paid) = (100::numeric, 0::numeric) from invoice_credit_money(array[inv])), 'B2 corrected to credit: credit 100, money 0 (the reversal takes the 100 of money off)');
  j := pg_temp.list(pg_temp.fx('own'), 'redeem_products');
  perform pg_temp.check(inv = any (pg_temp.ids(j)) and inv <> all (pg_temp.ids(pg_temp.list(pg_temp.fx('own'), 'paid_money'))), 'B3 now under Redeem Products, not under Paid');
  perform pg_temp.check((select status from invoices where id = inv) = 'paid' and (select (bal.credit_left - credit_left) from bal where step = 'start') is not null
                        and (select credit_left from bal where step = 'start') - (select credit_left from bal where step = 'to credit') = 100, 'B4 the credit was spent: 100 less left');
  p := (select id from invoice_payments where invoice_id = inv and entry_kind = 'correction_replacement' and payment_method_id = pg_temp.fx('credit'));
  perform correct_invoice_payment(p, 100, sg_today(), pg_temp.fx('cash'), 'X576 money after all', gen_random_uuid());
  insert into bal values ('back', pg_temp.credit_left());
  perform pg_temp.check((select (credit_paid, money_paid) = (0::numeric, 100::numeric) from invoice_credit_money(array[inv])), 'B5 corrected back to money: credit 0, money 100');
  perform pg_temp.check(inv = any (pg_temp.ids(pg_temp.list(pg_temp.fx('own'), 'paid_money'))) and inv <> all (pg_temp.ids(pg_temp.list(pg_temp.fx('own'), 'redeem_products'))),
                        'B6 under Paid again, not under Redeem Products');
  perform pg_temp.check((select credit_left from bal where step = 'back') = (select credit_left from bal where step = 'start'), 'B7 the credit is given back in full');
  perform pg_temp.check((select (r->>'credit_paid')::numeric = 0 and (r->>'money_paid')::numeric = 100 from jsonb_array_elements(public.customer_purchase_timeline(pg_temp.fx('c1'))) r
                          where (r->>'invoice_id')::uuid = inv), 'B8 the customer page says the same');
  -- a part of the credit taken back: 100 of credit corrected to 70 of credit, the rest in money
  inv := pg_temp.sell('COR2', 'st', '[["credit", 100]]');
  p := (select id from invoice_payments where invoice_id = inv and entry_kind = 'receipt');
  perform correct_invoice_payment(p, 70, sg_today(), pg_temp.fx('credit'), 'X576 seventy', gen_random_uuid());
  perform record_invoice_payment(inv, jsonb_build_array(jsonb_build_object('payment_method_id', pg_temp.fx('cash'), 'amount', 30)), gen_random_uuid());
  perform pg_temp.check((select (credit_paid, money_paid) = (70::numeric, 30::numeric) from invoice_credit_money(array[inv]))
                        and inv = any (pg_temp.ids(pg_temp.list(pg_temp.fx('own'), 'paid_money'))) and inv = any (pg_temp.ids(pg_temp.list(pg_temp.fx('own'), 'redeem_products'))),
                        'B9 credit 100 corrected to 70, 30 paid in money: credit 70, money 30, under both buttons');
end $$;
-- the invoices of B out again, so that C compares like with like (the checks are counted by a sequence, which stays)
rollback to savepoint b;

-- ── C: every old answer, after 576 ─────────────────────────────────────────────────────────────────────────────────
create temp table after_q as select n, who, q, pg_temp.ask(pg_temp.fx(who), q) as a from pg_temp.questions();
select pg_temp.check(
  (select count(*) from before_q b join after_q a using (n) where pg_temp.old_shape(a.a) is distinct from pg_temp.old_shape(b.a)) = 0,
  'C1 all ' || (select count(*) from before_q) || ' answers (' || (select count(*) from before_q where a ? 'refused') || ' of them refusals) as before, the two figures left out: '
  || coalesce((select string_agg(who || ': ' || left(q, 90), ' | ') from (select b.* from before_q b join after_q a using (n)
               where pg_temp.old_shape(a.a) is distinct from pg_temp.old_shape(b.a) order by n limit 3) d), 'none different'));
select pg_temp.check((select count(*) from before_q b join after_q a using (n) where a.a ? 'refused' and a.a = b.a) = (select count(*) from before_q where a ? 'refused'),
  'C2 every refusal word for word as before (' || (select string_agg(distinct who, ' ') from before_q where a ? 'refused') || ')');
select pg_temp.check((select count(*) from before_q where who in ('own', 'adm', 'man', 's1', 's2') and q like '%invoice_list_page(null, ''paid''%' and not a ? 'refused') = 15,
  'C3 the old ''paid'' was asked by the five staff logins at every store and both stores, and answered');
-- the old p_status values with the figures: the rows are the same rows, in the same order
select pg_temp.check((select bool_and(pg_temp.ids(a.a) = pg_temp.ids(b.a)) from before_q b join after_q a using (n) where b.q like '%invoice_list_page%' and not b.a ? 'refused'),
  'C4 every list: the same invoices');
-- searching by the method's name: "Redeem" now finds what "Wallet — Paid" found
select pg_temp.check(cardinality(w) > 0 and r = '{}', 'C5 before 576: "Wallet — Paid" finds the credit invoices, "Redeem" nothing') from before_search;
select pg_temp.check(pg_temp.ids(pg_temp.list(pg_temp.fx('own'), null, null, 'Redeem Products — Paid')) = (select w from before_search)
                     and pg_temp.ids(pg_temp.list(pg_temp.fx('own'), null, null, 'Wallet — Paid')) = '{}',
  'C6 after 576: "Redeem Products — Paid" finds exactly those, "Wallet — Paid" nothing');

-- ── D: the names, the lock, the rights ──────────────────────────────────────────────────────────────────────────────
select pg_temp.check(
  (select array_agg(name order by name) from payment_methods where is_system and is_wallet_credit) =
  array['Redeem Products — Bonus Credit', 'Redeem Products — Credit Package Bonus', 'Redeem Products — Credit Package Paid', 'Redeem Products — Exchange Credit',
        'Redeem Products — Legacy Credit', 'Redeem Products — Paid Credit', 'Redeem Products — Premium Bundle Bonus', 'Redeem Products — Premium Bundle Paid',
        'Redeem Products — Promotional/FOC Credit'], 'D1 the nine names');
select pg_temp.check((select count(*) from payment_methods p join before_pm b using (id)
                       where (p.is_active, p.deleted_at, p.is_wallet_credit, p.wallet_category, p.is_system, p.wallet_source)
                             is not distinct from (b.is_active, b.deleted_at, b.is_wallet_credit, b.wallet_category, b.is_system, b.wallet_source)
                         and (p.name = b.name or p.name = 'Redeem Products — ' || substr(b.name, 10) and left(b.name, 9) = 'Wallet — ')) = (select count(*) from before_pm)
                     and (select count(*) from payment_methods) = (select count(*) from before_pm)
                     and (select count(*) from payment_methods p join before_pm b using (id) where p.name <> b.name) = 9,
  'D2 the same methods, ids and settings; only the nine names changed');
select pg_temp.check((select tgenabled from pg_trigger where tgrelid = 'public.payment_methods'::regclass and tgname = 'protect_system_payment_methods') = 'O',
  'D3 the lock is on');
savepoint d;
create function pg_temp.err(q text) returns text language plpgsql as $$
begin execute q; return null; exception when others then return sqlerrm; end $$;
select pg_temp.check(pg_temp.err(format('update payment_methods set name = %L where id = %L', 'Wallet — Paid Credit', pg_temp.fx('credit'))) like '%cannot be renamed%',
  'D4 the lock refuses a rename back (as the database owner)');
select pg_temp.check(pg_temp.err(format('update payment_methods set wallet_category = %L where id = %L', 'bonus', pg_temp.fx('credit'))) like '%cannot be reconfigured%'
                     and pg_temp.err(format('delete from payment_methods where id = %L', pg_temp.fx('credit'))) like '%cannot be deleted%'
                     and pg_temp.err(format('update payment_methods set is_active = false where id = %L', pg_temp.fx('credit'))) like '%switched off%',
  'D5 and a reconfiguration, a delete, a switch-off');
select pg_temp.check((pg_temp.ask(pg_temp.fx('own'), format('with u as (update payment_methods set name = %L where id = %L returning 1) select to_jsonb(count(*)) from u', 'Anything', pg_temp.fx('credit')))) ? 'refused'
                     and (select name from payment_methods where id = pg_temp.fx('credit')) = 'Redeem Products — Paid Credit', 'D6 an Owner signed in: refused too');
rollback to savepoint d;
create temp view rights_now as
     select p.oid::regprocedure::text as sig, p.proacl::text as acl, p.prosecdef, p.proowner from pg_proc p where p.pronamespace = 'public'::regnamespace
     union all select 'table ' || c.relname, c.relacl::text, c.relrowsecurity, c.relowner from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'v', 'm')
     union all select 'policy ' || tablename || ' ' || policyname, roles::text || coalesce(qual, '') || coalesce(with_check, ''), permissive = 'PERMISSIVE', 0::oid from pg_policies where schemaname = 'public';
select pg_temp.check(
  coalesce((select string_agg(sig, ', ') from (select * from rights_now except select * from before_acl) x), '') = 'invoice_credit_money(uuid[])'
  and not exists (select * from before_acl except select * from rights_now),
  'D7 the rights, owners, "security definer" of every function, table and policy as before; one function more: '
  || coalesce((select string_agg('+' || sig, ', ') from (select * from rights_now except select * from before_acl) x), '')
  || coalesce((select string_agg(' -' || sig, ', ') from (select * from before_acl except select * from rights_now) y), ''));
select pg_temp.check(not has_function_privilege('anon', 'public.invoice_credit_money(uuid[])', 'execute')
                     and not has_function_privilege('authenticated', 'public.invoice_credit_money(uuid[])', 'execute')
                     and not (select prosecdef from pg_proc where oid = 'public.invoice_credit_money(uuid[])'::regprocedure)
                     and pg_temp.ask(pg_temp.fx('own'), 'select to_jsonb(count(*)) from public.invoice_credit_money(array[gen_random_uuid()])') ? 'refused',
  'D8 invoice_credit_money is no endpoint: refused even to an Owner, and runs as its caller');

-- ── E: undo ────────────────────────────────────────────────────────────────────────────────────────────────────────
savepoint e;
\o
\ir ../undo-576.sql
\o /dev/null
create temp table undo_q as select n, who, q, pg_temp.ask(pg_temp.fx(who), q) as a from pg_temp.questions();
select pg_temp.check(pg_temp.fp() = (select fp from before_fp), 'E1 undo: every function exactly as before 576 (' || pg_temp.fp() || ')');
select pg_temp.check((select count(*) from payment_methods p join before_pm b using (id) where p.name = b.name) = (select count(*) from before_pm)
                     and (select tgenabled from pg_trigger where tgrelid = 'public.payment_methods'::regclass and tgname = 'protect_system_payment_methods') = 'O',
  'E2 undo: the nine names back, the lock on');
select pg_temp.check((select count(*) from before_q b join undo_q a using (n) where a.a is distinct from b.a) = 0, 'E3 undo: all answers exactly as before 576');
rollback to savepoint e;

\o
select format('%s checks, %s failed', (select last_value from pg_temp.checks), (select case when is_called then last_value else 0 end from pg_temp.failed_n)) as result;
do $$ begin if (select is_called from pg_temp.failed_n) then raise exception 'FAILED: % of the checks', (select last_value from pg_temp.failed_n); end if; end $$;
rollback;
