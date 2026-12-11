-- "No commission for affiliates" on an own or third-party product (551; the Owner, 3 Dec 2026): it
-- earns no Tier 1 or Tier 2 commission on new sales and keeps its type, its stock and everything
-- else; commission already earned stays.
--
-- Every page call is made as the page makes it: a signed-in login (the authenticated role, its JWT)
-- calling the page's server function; what only the server runs (payments, earning, reconcile,
-- payouts) is called as the database owner with the Owner's claims. The logins: an Owner, a
-- Manager, an Inventory Manager, an Admin, Staff. Rates pinned to production's (15 / 4.5 / 35 / 35,
-- staff 3).
--
--   Y  The path of a product never switched is byte for byte as before 551: the same invoices
--      (own, third party, a service, a Discount Voucher beside a third-party product, a special
--      product and a rental of a third-party machine, a promotion, a part payment) made and paid
--      once with 551 undone (scripts/products/undo-551.sql, in a savepoint) and once with it:
--      every commission row, staff commission, kept kind, preview row and invoice total the same
--      (Y1), and as pinned when this was written (Y2). Y0: the undo ran (it refuses where a
--      function is not 551's, and then Y1 is not compared).
--   E  Earlier sales (before the switch) keep what they earned: an own and a third-party sale
--      (one paid out) and a machine's special product, reconciled after the switch, unchanged and
--      nothing reversed; a part-paid sale whose kind was kept at its first part payment earns own
--      on the rest; an invoice made before the switch and paid after it earns nothing on the line
--      (its kind is read when it first earns, not when it is made).
--   N  New sales: a switched own product, a switched third-party product, a special product and a
--      rental of a switched machine earn no Tier 1 or Tier 2; a switched line beside an ordinary
--      one leaves the ordinary one as it was, and is kept as no_commission; beside a Discount
--      Voucher the ordinary line earns exactly what it earned beside the same product unswitched
--      (the switched third-party line stays out of the voucher's base); a promotion holding
--      switched products earns as before (its own and third-party split is by type, unchanged).
--   S  Staff commission is the same on a switched product's sale as on the same sale before.
--   K  Stock, credit, discount and line kind unchanged: the same stock taken, the same invoice
--      totals and discount, line kind 'product', product_is_service false, purchase_category the
--      same, the type the same.
--   P  The preview agrees with the earning on every paid invoice here, and on an unpaid one.
--   C  The Owner's correction still sets a switched line's kept kind (no_commission to own).
--   I  affiliate_rules_info (signed out) lists switched products with the no-commission ones, a
--      switched machine as no_commission, and the others by type.
--   V  save_product: Owner, Manager, Inventory Manager save the switch (as any other field); Admin
--      and Staff refused 42501 as for any other field; one product_updated entry with the old and
--      new values; not a boolean refused; true on a No-commission product refused, false accepted;
--      a key left out keeps the switch; a switched product made a No-commission one has it
--      cleared; a new product saved with it; the table's check refuses it on a No-commission
--      product; switched off again, new sales earn again.
--   R  Rights: the helper for postgres alone (not anon, signed-in logins or the service role); the
--      six functions keep their grants; 551's AFTER md5s; the function fingerprint after 551.
--   A  The keep point (the audit's pre-check of 551): a sale whose only earning line is switched,
--      paid in full (A), paid and reconciled (I) or part-paid (H) while the switch is on, keeps its
--      kind (no_commission) though no row comes out; switched off, a reconcile, a correction and
--      the rest of the part payment still earn 0/0 on it. A switched line beside an ordinary one
--      (C) stays no_commission. A sale made while switched on but paid after it is off keeps
--      nothing before its payment, and earns (Z); a part-payment sync run before money is in keeps
--      nothing (A8); with no affiliate nothing is kept, part-paid or paid (A9, as before).
--   L1 KNOWN LIMIT (recorded, not built): the voucher-base rule reads the product's type as it is
--      now; a switched third-party product made own re-prices an older reworked invoice's other
--      lines by cents (13.50/4.73 -> 14.25/4.99).
--   B0 (install mode) 551 refuses on functions other than production's after 550.
--   U  (install mode) scripts/products/undo-551.sql refuses when a function is not 551's, puts
--      everything back (fingerprint 505aef62.../1488, no column, no helper); a second undo refuses;
--      551 again makes the same.
--   X  (install mode) 551 a second time refuses.
--
-- Disposable local database only; everything is rolled back. Every name is invented ("Testing
-- 551 ..."), emails @example.invalid, phones +61 491 570 nnn. Run it on a copy of production after
-- 550 (it applies 551); with -v skip_install=1 where 551 is in (B0, U and X skipped).
--   psql -X -v ON_ERROR_STOP=1 -f scripts/products/tests/no-affiliate-commission-551.sql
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
-- (it adds a function, and an older UNDO may check the function fingerprint).
select to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)') is not null as t554_in \gset
\if :t554_in
\ir ../../event-website/undo-554.sql
\endif
-- 553 (only an Owner changes a product's commission settings): where it is in, its UNDO goes first of
-- all, before 552's (552's UNDO, and the older ones, check that the functions they changed are theirs).
select coalesce((select md5(pg_get_functiondef(p.oid)) from pg_proc p
                  where p.oid = to_regprocedure('public.save_product(uuid,jsonb,uuid[],uuid[])')), '') = 'aea7a7664a18830f93f3fad99ec1c949' as t553_in \gset
\if :t553_in
\ir ../../products/undo-553.sql
\endif
-- 552 (the Owner's repair keeps rates; the leaderboards need a proven login): where it is in, its
-- UNDO goes first of all, before 551's and 550's (they check that the functions they changed are theirs).
select coalesce((select md5(pg_get_functiondef(p.oid)) from pg_proc p
                  where p.oid = to_regprocedure('public.affiliate_leaderboard_rows(text,uuid)')), '') = '761bbe811ba7599ceb96f18ee324ac19' as t552_in \gset
\if :t552_in
\ir ../../commissions/undo-552.sql
\endif
set local lock_timeout = '10s';
set local statement_timeout = '600s';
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
select to_regprocedure('public.product_affiliate_commission_kind(public.product_type,boolean)') is not null as had551 \gset
\if :{?skip_install}
\if :had551
\else
\echo 551 is not in: run without -v skip_install
select 1/0;
\endif
\set mode skip
\elif :had551
\echo 551 is already in: run with -v skip_install=1
select 1/0;
\else
\set mode install
\endif
select :'mode' = 'install' as by_us \gset

\if :by_us
-- ═════ B0 551 refuses on other functions ═════
savepoint b0;
create function public.t551_stray() returns int language sql as 'select 1';
\set ON_ERROR_STOP off
\ir ../../../supabase/551_no_commission_for_affiliates_on_stocked_products.sql
\set ON_ERROR_STOP on
rollback to savepoint b0;
select pg_temp.check(:'LAST_ERROR_MESSAGE' like '551: the functions are not production''s after 550%'
                     and to_regprocedure('public.product_affiliate_commission_kind(public.product_type,boolean)') is null
                     and not exists (select 1 from pg_attribute a where a.attrelid = 'public.products'::regclass
                                      and a.attname = 'no_affiliate_commission' and not a.attisdropped),
  'B0 551 refuses on functions other than production''s after 550 and makes nothing: ' || :'LAST_ERROR_MESSAGE');
select pg_temp.check((select f from fp0) = '505aef62595aeb61933825792e3a6209/1488',
  'B1 installed on production''s functions after 550 (505aef62.../1488): ' || (select f from fp0));
\ir ../../../supabase/551_no_commission_for_affiliates_on_stocked_products.sql
\endif
set local search_path = public;

-- ═════ Helpers ═════
create temp table fx(k text primary key, v uuid);
create function pg_temp.fx(key text) returns uuid language sql as $$ select v from fx where k = key $$;
create function pg_temp.put(key text, val uuid) returns uuid language sql as
$$ insert into fx values (key, val) on conflict (k) do update set v = excluded.v returning v $$;
create temp table sfx as select lower(substr(md5(gen_random_uuid()::text), 1, 6)) as s, (floor(random() * 800))::int as ph;
create function pg_temp.sfx() returns text language sql as $$ select s from sfx $$;
create function pg_temp.ph(n int) returns text language sql as
$$ select '+61491570' || lpad((((select ph from sfx) + n) % 1000)::text, 3, '0') $$;
-- A fixture key for an id (products, special products, the promotion), for comparing across runs.
create function pg_temp.key_of(id uuid) returns text language sql as
$$ select coalesce((select k from fx where v = id and k !~ '^(i|c|t1|u):' order by k limit 1), '-') $$;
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

-- ═════ Fixtures (invented), as the database owner ═════
insert into public.app_settings(id) values (true) on conflict do nothing;
update public.app_settings set commission_tier1_own_rate = 15, commission_tier1_third_rate = 4.5,
  commission_tier2_own_rate = 35, commission_tier2_third_rate = 35, staff_commission_rate = 3,
  instalment_commission_from = public.sg_today() - 100,
  machine_commission_from = least(coalesce(machine_commission_from, now()), now() - interval '30 days')
 where id = true;
do $fx$
declare r record; u uuid; s text := pg_temp.sfx(); st uuid; wh uuid;
begin
  for r in select * from (values ('own', 'owner'), ('mgr', 'manager'), ('invm', 'inventory_manager'), ('adm', 'admin'), ('stf', 'staff')) t(k, role) loop
    insert into auth.users(id, email, email_confirmed_at) values (gen_random_uuid(), 't551-' || r.k || '-' || s || '@example.invalid', now()) returning id into u;
    insert into public.profiles(id, full_name, email, role, is_active) values (u, 'Testing 551 ' || r.k, 't551-' || r.k || '-' || s || '@example.invalid', r.role::public.user_role, true);
    perform pg_temp.put(r.k, u);
  end loop;
  insert into public.stores(name, code, country_code) values ('Testing 551 Store', 'T551' || s, 'SG') returning id into st; perform pg_temp.put('st', st);
  insert into public.warehouses(name, code) values ('Testing 551 Warehouse', 'T551W' || s) returning id into wh; perform pg_temp.put('wh', wh);
  insert into public.user_store_assignments(user_id, store_id)
  values (pg_temp.fx('own'), st), (pg_temp.fx('mgr'), st), (pg_temp.fx('invm'), st), (pg_temp.fx('stf'), st);
  insert into public.payment_methods(name, is_active) values ('Testing 551 Cash ' || s, true) returning id into u; perform pg_temp.put('m', u);
  -- po, pt, mt: switched later; pu, pv, mo: never; pr1: the roles' product; pq: no stock (made a service).
  for r in select * from (values ('po', 'own'), ('pt', 'third_party'), ('pu', 'own'), ('pv', 'third_party'),
                                 ('mt', 'third_party'), ('mo', 'own'), ('pr1', 'own'), ('pa', 'own')) t(k, ty) loop
    insert into public.products(name, sku, product_type) values ('Testing 551 ' || r.k, 'T551-' || r.k || '-' || s, r.ty::public.product_type) returning id into u;
    perform pg_temp.put(r.k, u);
    insert into public.store_inventory(store_id, product_id, current_qty) values (st, u, 500);
  end loop;
  insert into public.products(name, sku, product_type) values ('Testing 551 pq', 'T551-pq-' || s, 'own') returning id into u; perform pg_temp.put('pq', u);
  insert into public.products(name, sku, product_type) values ('Testing 551 Session', 'T551-pz-' || s, 'no_commission') returning id into u; perform pg_temp.put('pz', u);
  insert into public.special_products(name, sku, sale_price, rate_month, is_active, product_id)
    values ('Testing 551 SP Partner', 'T551SP' || s, 1000, 100, true, pg_temp.fx('mt')) returning id into u; perform pg_temp.put('sp', u);
  insert into public.special_product_stock(special_product_id, warehouse_id, current_qty) values (u, wh, 20);
  insert into public.special_products(name, sku, sale_price, rate_month, is_active, product_id)
    values ('Testing 551 SP Ours', 'T551SO' || s, 1000, 100, true, pg_temp.fx('mo')) returning id into u; perform pg_temp.put('spo', u);
  insert into public.special_product_stock(special_product_id, warehouse_id, current_qty) values (u, wh, 20);
  insert into public.promotions(name, code) values ('Testing 551 Promo', 'T551PR-' || s) returning id into u; perform pg_temp.put('pr', u);
  insert into public.promotion_items(promotion_id, item_type, product_id, quantity) values (u, 'product', pg_temp.fx('po'), 1), (u, 'product', pg_temp.fx('pt'), 1);
  insert into public.promotion_store_prices(promotion_id, store_id, selling_price) values (u, st, 150);
  insert into public.vouchers(name, code, voucher_kind, discount_amount, qty_type, is_active)
    values ('Testing 551 10 off', 'T551F-' || s, 'fixed_discount', 10, 'unlimited', true) returning id into u; perform pg_temp.put('v10', u);
end $fx$;
select pg_temp.must('pg:own', format('select public.set_product_prices(%L, %L, %s, %s, %L)::text', pg_temp.fx('st'), pg_temp.fx(k), pr, pr, 'available'))
  from (values ('po', 100), ('pt', 100), ('pu', 100), ('pv', 100), ('pz', 50), ('mt', 1000), ('mo', 1000), ('pr1', 100), ('pa', 100)) t(k, pr);
-- A referral chain per invoice: Tier 2 referred Tier 1, who referred the buyer.
create function pg_temp.chain(key text, n int) returns void language plpgsql as $$
declare t2 uuid; t1 uuid; b uuid;
begin
  insert into public.customers(full_name, phone) values ('Testing 551 ' || key || ' T2', pg_temp.ph(n * 3)) returning id into t2;
  insert into public.customers(full_name, phone, referred_by) values ('Testing 551 ' || key || ' T1', pg_temp.ph(n * 3 + 1), t2) returning id into t1;
  insert into public.customers(full_name, phone, referred_by) values ('Testing 551 ' || key || ' Buyer', pg_temp.ph(n * 3 + 2), t1) returning id into b;
  insert into public.customer_affiliates(customer_id, status, store_id, activated_at)
  values (t2, 'active', pg_temp.fx('st'), now()), (t1, 'active', pg_temp.fx('st'), now());
  perform pg_temp.put('c:' || key, b); perform pg_temp.put('t1:' || key, t1);
end $$;
-- An invoice: product keys, 'pr' the promotion, 'sp'/'spo' a special product, 'rent' a month's
-- rental of sp; 'v10' gives the invoice the S$10 Discount Voucher.
create function pg_temp.inv(key text, n int, items text[]) returns uuid language plpgsql as $$
declare j jsonb := '[]'::jsonb; hdr jsonb := jsonb_build_object('business_date', public.sg_today()::text); k text; v uuid;
begin
  perform pg_temp.chain(key, n);
  foreach k in array items loop
    if k = 'v10' then hdr := hdr || jsonb_build_object('discount_voucher_id', pg_temp.fx('v10')); continue; end if;
    j := j || case k
      when 'pr' then jsonb_build_object('kind','promotion','promotion_id',pg_temp.fx('pr'),'quantity',1)
      when 'sp' then jsonb_build_object('kind','special_product','special_product_id',pg_temp.fx('sp'),'quantity',1)
      when 'spo' then jsonb_build_object('kind','special_product','special_product_id',pg_temp.fx('spo'),'quantity',1)
      when 'rent' then jsonb_build_object('kind','rental','special_product_id',pg_temp.fx('sp'),'quantity',1,
                         'rental_rate_type','month','rental_periods',1,'rental_start_date',public.sg_today()::text)
      else jsonb_build_object('kind','product','product_id',pg_temp.fx(k),'quantity',1) end;
  end loop;
  v := pg_temp.must('pg:own', format('select public.create_invoice_with_details(%L, %L, %L::jsonb, %L::jsonb)::text',
         pg_temp.fx('st'), pg_temp.fx('c:' || key), j, hdr))::uuid;
  return pg_temp.put('i:' || key, v);
end $$;
-- A payment (null: what is still owed).
create function pg_temp.pay(key text, amount numeric default null) returns text language plpgsql as $$
declare a numeric;
begin
  select coalesce(amount, i.total_amount - coalesce(i.paid_amount, 0)) into a from public.invoices i where i.id = pg_temp.fx('i:' || key);
  return pg_temp.must('pg:own', format('select public.record_invoice_payment(%L, %L::jsonb, %L)::text', pg_temp.fx('i:' || key),
    jsonb_build_array(jsonb_build_object('payment_method_id', pg_temp.fx('m'), 'amount', a)), gen_random_uuid()));
end $$;
create function pg_temp.reconcile(key text) returns text language sql as $$
  select pg_temp.as_('pg:own', format('select public.reconcile_invoice_commissions(%L, %L)::text', pg_temp.fx('i:' || key), 'Testing 551 worked out again')) $$;
create function pg_temp.amt(key text, which text) returns numeric language sql as $$
  select coalesce(sum(c.commission_amount), 0) from public.commissions c
   where c.invoice_id = pg_temp.fx('i:' || key) and c.tier::text = $2 and c.status in ('earned','paid') $$;
create function pg_temp.amts(key text) returns text language sql as $$
  select pg_temp.amt(key, 'tier1') || '/' || pg_temp.amt(key, 'tier2') $$;
-- Tier 1 and 2 standing per line, as "line:tier:kind:amount".
create function pg_temp.lines(key text) returns text language sql as $$
  select coalesce(string_agg(x, ' ' order by x), '-') from (
    select g || ':' || sum(a) as x from (
      select pg_temp.key_of(coalesce(ii.product_id, ii.special_product_id, ii.promotion_id)) || ':' || c.tier || ':' || c.product_type as g,
             c.commission_amount as a
        from public.commissions c join public.invoice_items ii on ii.id = c.invoice_item_id
       where c.invoice_id = pg_temp.fx('i:' || key) and c.status in ('earned','paid')) r
     group by g having sum(a) <> 0) q $$;
create function pg_temp.staff(key text) returns numeric language sql as $$
  select coalesce(sum(sc.commission_amount), 0) from public.staff_commissions sc
   where sc.invoice_id = pg_temp.fx('i:' || key) and sc.status in ('earned','paid') $$;
create function pg_temp.kept(key text, item text) returns text language sql as $$
  select coalesce((select k.kind from public.invoice_line_commission_kinds k join public.invoice_items ii on ii.id = k.invoice_item_id
                    where ii.invoice_id = pg_temp.fx('i:' || key)
                      and coalesce(ii.product_id, ii.special_product_id, ii.promotion_id) = pg_temp.fx(item)), '-') $$;
-- The preview's and the earning's tier sums.
create function pg_temp.preview(key text) returns text language sql as $$
  select coalesce(sum(o_amount) filter (where o_tier = 'tier1'), 0) || '/' || coalesce(sum(o_amount) filter (where o_tier = 'tier2'), 0)
    from public.invoice_affiliate_commission_preview(pg_temp.fx('i:' || key)) where o_status in ('earned', 'paid') $$;
-- Everything one invoice holds, by fixture keys (ids differ between runs): its commission rows,
-- staff commission, kept kinds, preview rows and its totals.
create function pg_temp.canon(v uuid) returns text language sql as $$
  select coalesce(string_agg(x, ' ' order by x), '-') from (
    select 'c:' || pg_temp.key_of(coalesce(ii.product_id, ii.special_product_id, ii.promotion_id)) || '|' || c.tier || '|' || c.product_type
           || '|' || c.line_amount || '|' || c.rate || '|' || c.commission_amount || '|' || c.status || '|' || coalesce(c.earning_basis::text, '') as x
      from public.commissions c left join public.invoice_items ii on ii.id = c.invoice_item_id where c.invoice_id = v
    union all
    select 's:' || coalesce(sum(sc.commission_amount), 0) || '|' || count(*) from public.staff_commissions sc where sc.invoice_id = v
    union all
    select 'k:' || pg_temp.key_of(coalesce(ii.product_id, ii.special_product_id, ii.promotion_id)) || '|' || k.kind
           || '|' || coalesce(k.own_value::text, '') || '|' || coalesce(k.third_value::text, '')
      from public.invoice_line_commission_kinds k join public.invoice_items ii on ii.id = k.invoice_item_id where k.invoice_id = v
    union all
    select 'p:' || pg_temp.key_of(coalesce(ii.product_id, ii.special_product_id, ii.promotion_id)) || '|' || o.o_tier || '|' || o.o_product_type
           || '|' || o.o_line_amount || '|' || o.o_rate || '|' || o.o_amount || '|' || o.o_status
      from public.invoice_affiliate_commission_preview(v) o left join public.invoice_items ii on ii.id = o.o_invoice_item_id
    union all
    select 'i:' || i.status || '|' || i.total_amount || '|' || coalesce(i.discount_total, 0) || '|' || coalesce(i.paid_amount, 0)
      from public.invoices i where i.id = v) q $$;
create function pg_temp.qty(item text) returns int language sql as $$
  select current_qty from public.store_inventory where store_id = pg_temp.fx('st') and product_id = pg_temp.fx(item) $$;
create function pg_temp.save(who text, item text, fields jsonb) returns text language sql as $$
  select pg_temp.as_(who, format('select public.save_product(%L, %L::jsonb, null, null)::text', pg_temp.fx(item), fields)) $$;
create function pg_temp.flag(item text) returns boolean language plpgsql as $$
declare b boolean;
begin
  execute 'select no_affiliate_commission from public.products where id = $1' into b using pg_temp.fx(item);
  return b;
end $$;
-- A payout of what a referrer has earned this month (the Owner's, as the Commissions page records it).
create function pg_temp.pay_out(who text, amount numeric) returns text language sql as $$
  select pg_temp.must('pg:own', format('select public.affiliate_payout_save(null, null, %L, %L::date, %s, %L, %L::date, %L, null, null, %L)::text',
    pg_temp.fx(who), date_trunc('month', public.sg_today()::timestamp)::date, amount, pg_temp.fx('m'), public.sg_today(), 'Testing 551 payout', gen_random_uuid())) $$;

-- ═════ Y Never switched: byte for byte as before 551 ═════
-- The same sales, once with 551 undone (in a savepoint), once with it.
create function pg_temp.ysales() returns text language plpgsql as $$
declare k text; out text := ''; i int := 0;
begin
  perform pg_temp.inv('Y1', 1, array['pu']); perform pg_temp.pay('Y1');
  perform pg_temp.inv('Y2', 2, array['pv', 'pz']); perform pg_temp.pay('Y2');
  perform pg_temp.inv('Y3', 3, array['pu', 'pv', 'v10']); perform pg_temp.pay('Y3');
  perform pg_temp.inv('Y4', 4, array['pu', 'sp', 'v10']); perform pg_temp.pay('Y4');
  perform pg_temp.inv('Y5', 5, array['rent']); perform pg_temp.pay('Y5');
  perform pg_temp.inv('Y6', 6, array['pr']); perform pg_temp.pay('Y6');
  perform pg_temp.inv('Y7', 7, array['pu', 'spo']); perform pg_temp.pay('Y7', 500); perform pg_temp.pay('Y7');
  perform pg_temp.inv('Y8', 8, array['pz']); perform pg_temp.pay('Y8');
  perform pg_temp.reconcile('Y3');
  foreach k in array array['Y1','Y2','Y3','Y4','Y5','Y6','Y7','Y8'] loop
    out := out || k || '=' || pg_temp.canon(pg_temp.fx('i:' || k)) || E'\n';
  end loop;
  return out || 'rules=' || (public.affiliate_rules_info() -> 'products')::text || (public.affiliate_rules_info() -> 'machines')::text;
end $$;
-- (Where a function is not 551's, the undo refuses: Y0 says so, Y1 is not compared, Y2 still is.)
\set y_undone false
savepoint y0;
\set ON_ERROR_STOP off
\ir ../undo-551.sql
select true as y_undone \gset
\set ON_ERROR_STOP on
\if :y_undone
select pg_temp.ysales() as y_before \gset
\else
\set y_before 'the undo refused'
\endif
rollback to savepoint y0;
select pg_temp.ysales() as y_after \gset
select pg_temp.check(:'y_before' <> 'the undo refused', 'Y0 551''s undo runs here (every function is 551''s), so the sales can be made without 551');
select pg_temp.check(:'y_before' = 'the undo refused'
                     or (regexp_replace(:'y_before', ' k:[^ \n]*', '', 'g') = regexp_replace(:'y_after', ' k:[^ \n]*', '', 'g')
                         and :'y_after' like '%Y1=c:pu|tier1|own|100.00|15.000|15.00|earned%'
                         and :'y_after' like '%Y3=c:pu|tier1|own|90.00|15.000|13.50|earned%' and :'y_after' like '%Y5=c:sp|tier1|third_party|%'),
  'Y1 eight sales of products never switched (own, third party, a service, a Discount Voucher beside a third-party product and a '
  || 'third-party machine, a rental, a promotion, a part payment) hold the same commission rows, staff commission, '
  || 'preview rows and totals with 551 as without it, and the Rules page the same lists');
select pg_temp.check(:'y_before' = 'the undo refused'
                     or (:'y_after' = replace(:'y_before', 'Y8=i:paid|50.00|0.00|50.00 s:1.50|1', 'Y8=i:paid|50.00|0.00|50.00 k:pz|no_commission|| s:1.50|1')
                         and :'y_after' <> :'y_before'),
  'Y3 and the same kept kinds, but for the service-only sale, which earns no row: with 551 its kind is kept at its payment (the keep point)');
select pg_temp.check(md5(split_part(:'y_after', 'rules=', 1)) = '010ede2eee2e7035a9b67f4cb3ba1916',
  'Y2 and exactly what they held when this was written (md5 of every sale''s rows above): ' || md5(split_part(:'y_after', 'rules=', 1)));
\if :{?verbose}
\echo :y_before
\echo =====
\echo :y_after
\endif

-- ═════ E Before the switch: the earlier sales ═════
select pg_temp.inv('E1', 11, array['po']), pg_temp.inv('E2', 12, array['pt']), pg_temp.inv('E3', 13, array['po']),
       pg_temp.inv('E4', 14, array['po']), pg_temp.inv('E5', 15, array['sp']),
       pg_temp.inv('B6', 16, array['pu', 'pt', 'v10']), pg_temp.inv('B7', 17, array['pu', 'sp', 'v10']), pg_temp.inv('B8', 18, array['pr']),
       pg_temp.inv('B9', 19, array['po', 'pu']);
select pg_temp.pay('E1'), pg_temp.pay('E2'), pg_temp.pay('E3', 50), pg_temp.pay('E5'),
       pg_temp.pay('B6'), pg_temp.pay('B7'), pg_temp.pay('B8'), pg_temp.pay('B9');
select pg_temp.pay_out('t1:E1', 15);
create temp table seen(k text primary key, canon text, amts text, staff numeric, lines text, paid numeric);
insert into seen select k, pg_temp.canon(pg_temp.fx('i:' || k)), pg_temp.amts(k), pg_temp.staff(k), pg_temp.lines(k),
  (select coalesce(sum(c.commission_amount), 0) from public.commissions c where c.invoice_id = pg_temp.fx('i:' || k) and c.status = 'paid')
  from unnest(array['E1','E2','E3','E5','B6','B7','B8','B9']) k;
select pg_temp.check(pg_temp.amts('E1') = '15.00/5.25' and pg_temp.amts('E2') = '4.50/1.58' and pg_temp.amts('E3') = '7.50/2.63'
                     and pg_temp.amts('E5') = '45.00/15.75' and pg_temp.lines('B6') = 'pt:tier1:third_party:4.50 pt:tier2:third_party:1.58 pu:tier1:own:13.50 pu:tier2:own:4.73'
                     and pg_temp.kept('E3', 'po') = 'own'
                     and (select count(*) from public.commissions c where c.invoice_id = pg_temp.fx('i:E1') and c.status = 'paid') > 0,
  'E0 before the switch: own S$100 15.00/5.25 (paid out), third party 4.50/1.58, half of own 7.50/2.63 (kind kept own at the part payment), '
  || 'the third-party machine 45.00/15.75, the voucher beside a third-party product on the own line 13.50: '
  || pg_temp.amts('E1') || ' ' || pg_temp.amts('E2') || ' ' || pg_temp.amts('E3') || ' ' || pg_temp.amts('E5') || ' ' || pg_temp.lines('B6'));
create temp table k0 as select pg_temp.fx(k) as id, k, public.purchase_category('product', pg_temp.fx(k)) as cat,
  public.product_is_service(pg_temp.fx(k)) as svc, (select product_type::text from public.products where id = pg_temp.fx(k)) as ty
  from unnest(array['po', 'pt', 'mt']) k;

-- ═════ The switch, by a Manager on the Products page ═════
select pg_temp.save('mgr', 'po', '{"no_affiliate_commission": true}') as v_po, pg_temp.save('mgr', 'pt', '{"no_affiliate_commission": true}') as v_pt,
       pg_temp.save('mgr', 'mt', '{"no_affiliate_commission": true}') as v_mt \gset
select pg_temp.check(:'v_po' like 'ok:%' and :'v_pt' like 'ok:%' and :'v_mt' like 'ok:%'
                     and pg_temp.flag('po') and pg_temp.flag('pt') and pg_temp.flag('mt') and not pg_temp.flag('pu') and not pg_temp.flag('pv'),
  'V1 a Manager switches on No commission for affiliates on an own product, a third-party product and a machine: ' || left(:'v_po', 80));
select pg_temp.check((select count(*) from public.audit_logs a where a.table_name = 'products' and a.record_id = pg_temp.fx('po')
                        and a.action = 'product_updated' and a.changed_by = pg_temp.fx('mgr')
                        and a.old_data ->> 'no_affiliate_commission' = 'false' and a.new_data ->> 'no_affiliate_commission' = 'true'
                        and a.old_data ->> 'product_type' = 'own' and a.new_data ->> 'product_type' = 'own') = 1,
  'V2 one product_updated audit entry, by the Manager, old false and new true, the type own in both');

-- ═════ E After the switch: earlier sales keep what they earned ═════
select pg_temp.reconcile('E1') as r1, pg_temp.reconcile('E2') as r2, pg_temp.reconcile('E5') as r5 \gset
select pg_temp.check(:'r1' like 'ok:%' and :'r2' like 'ok:%' and :'r5' like 'ok:%'
                     and not exists (select 1 from seen s where s.k in ('E1', 'E2', 'E5')
                                      and (s.lines, s.paid, s.staff) is distinct from
                                          (pg_temp.lines(s.k), (select coalesce(sum(c.commission_amount), 0) from public.commissions c
                                                                 where c.invoice_id = pg_temp.fx('i:' || s.k) and c.status = 'paid'), pg_temp.staff(s.k)))
                     and (select paid from seen where k = 'E1') = 15.00
                     and pg_temp.kept('E1', 'po') = 'own' and pg_temp.kept('E2', 'pt') = 'third_party' and pg_temp.kept('E5', 'sp') = 'third_party',
  'E1 reconciled after the switch, the earlier own sale (its S$15 paid out), third-party sale and machine sale hold what they did per line, tier and kind, the payout as it was, their kinds kept: '
  || pg_temp.amts('E1') || ' ' || pg_temp.amts('E2') || ' ' || pg_temp.amts('E5'));
select pg_temp.pay('E3');
select pg_temp.check(pg_temp.amts('E3') = '15.00/5.25' and pg_temp.kept('E3', 'po') = 'own',
  'E2 the part-paid earlier sale earns own on the rest (its kind was kept at the first part payment): ' || pg_temp.amts('E3'));
select pg_temp.check(pg_temp.preview('E4') = '0/0', 'P1 the preview of the unpaid invoice made before the switch: nothing (' || pg_temp.preview('E4') || ')');
select pg_temp.pay('E4');
select pg_temp.check(pg_temp.amts('E4') = '0/0' and pg_temp.staff('E4') = 3.00,
  'E3 an invoice made before the switch and paid after it earns no affiliate commission on the line (its kind is read when it first earns), staff 3.00: '
  || pg_temp.amts('E4') || ' staff ' || pg_temp.staff('E4'));

-- ═════ N New sales ═════
select pg_temp.qty('po') as qpo0, pg_temp.qty('pu') as qpu0 \gset
select pg_temp.inv('N1', 21, array['po']), pg_temp.inv('N2', 22, array['pt']), pg_temp.inv('N3', 23, array['po', 'pu']),
       pg_temp.inv('N4', 24, array['sp']), pg_temp.inv('N5', 25, array['rent']), pg_temp.inv('N6', 26, array['pu', 'pt', 'v10']),
       pg_temp.inv('N7', 27, array['pu', 'sp', 'v10']), pg_temp.inv('N8', 28, array['pr']), pg_temp.inv('N9', 29, array['po', 'pu']);
select pg_temp.check(pg_temp.preview('N3') = '15.00/5.25' and pg_temp.preview('N1') = '0/0',
  'P2 the preview of an unpaid new sale: the switched line nothing, the ordinary one 15.00/5.25: ' || pg_temp.preview('N3') || ' ' || pg_temp.preview('N1'));
select pg_temp.pay(k) from unnest(array['N1','N2','N3','N4','N5','N6','N7','N8']) k;
select pg_temp.pay('N9', 100);
select pg_temp.check(pg_temp.amts('N1') = '0/0' and pg_temp.amts('N2') = '0/0',
  'N1 a new sale of the switched own product and of the switched third-party product: no Tier 1, no Tier 2: ' || pg_temp.amts('N1') || ' ' || pg_temp.amts('N2'));
select pg_temp.check(pg_temp.lines('N3') = 'pu:tier1:own:15.00 pu:tier2:own:5.25' and pg_temp.kept('N3', 'po') = 'no_commission' and pg_temp.kept('N3', 'pu') = 'own',
  'N2 beside an ordinary product: only the ordinary line earns; the switched line is kept as no_commission: ' || pg_temp.lines('N3') || ' ' || pg_temp.kept('N3', 'po'));
select pg_temp.check(pg_temp.amts('N4') = '0/0' and pg_temp.amts('N5') = '0/0',
  'N3 a special product and a rental of the switched machine earn nothing (they follow their machine): ' || pg_temp.amts('N4') || ' ' || pg_temp.amts('N5'));
select pg_temp.check(pg_temp.lines('N6') = 'pu:tier1:own:13.50 pu:tier2:own:4.73'
                     and pg_temp.lines('N6') = (select string_agg(x, ' ' order by x) from unnest(string_to_array((select lines from seen where k = 'B6'), ' ')) x where x like 'pu:%'),
  'N4 beside the switched third-party product and a S$10 Discount Voucher, the own line earns 13.50/4.73 as before the switch (the switched line stays out of the voucher''s base): '
  || pg_temp.lines('N6'));
select pg_temp.check(pg_temp.lines('N7') = 'pu:tier1:own:13.50 pu:tier2:own:4.73'
                     and pg_temp.lines('N7') = (select string_agg(x, ' ' order by x) from unnest(string_to_array((select lines from seen where k = 'B7'), ' ')) x where x like 'pu:%'),
  'N5 the same beside a special product of the switched third-party machine: ' || pg_temp.lines('N7'));
select pg_temp.check(pg_temp.lines('N8') = (select lines from seen where k = 'B8') and pg_temp.amts('N8') = '14.63/5.12',
  'N6 a promotion holding the switched products earns as before (its own and third-party split is by type, unchanged): ' || pg_temp.lines('N8'));
select pg_temp.check(pg_temp.amts('N9') = '7.50/2.63' and pg_temp.kept('N9', 'po') = 'no_commission' and pg_temp.lines('N9') = 'pu:tier1:own:7.50 pu:tier2:own:2.63',
  'N7 a part payment of a new sale: the switched line earns nothing, kept as no_commission at the part payment: ' || pg_temp.lines('N9'));
select pg_temp.pay('N9');
select pg_temp.check(pg_temp.amts('N9') = '15.00/5.25' and pg_temp.lines('N9') = (select lines from seen where k = 'B9') is false
                     and pg_temp.lines('N9') = 'pu:tier1:own:15.00 pu:tier2:own:5.25',
  'N8 settled: the ordinary line alone, 15.00/5.25 (before the switch the same sale earned 30.00/10.50): ' || pg_temp.lines('N9') || ' / ' || (select amts from seen where k = 'B9'));

-- ═════ S Staff commission unchanged ═════
select pg_temp.check(pg_temp.staff('N1') = (select staff from seen where k = 'E1') and pg_temp.staff('N1') = 3.00
                     and pg_temp.staff('N3') = (select staff from seen where k = 'B9') and pg_temp.staff('N3') = 6.00
                     and pg_temp.staff('N6') = (select staff from seen where k = 'B6')
                     and pg_temp.staff('N4') = (select staff from seen where k = 'E5') and pg_temp.staff('N4') = 30.00,
  'S1 staff commission is 3% as before the switch: one switched product 3.00, with an ordinary one 6.00, the voucher sale and the machine as before: '
  || pg_temp.staff('N1') || ' ' || pg_temp.staff('N3') || ' ' || pg_temp.staff('N6') || ' ' || pg_temp.staff('N4'));

-- ═════ K Stock, credit, discount and line kind unchanged ═════
select pg_temp.check(pg_temp.qty('po') = :qpo0 - 4 and pg_temp.qty('pu') = :qpu0 - 4,
  'K1 stock: the switched product is taken off the shelf as the ordinary one (4 sold, one in the promotion: ' || :qpo0 || ' -> ' || pg_temp.qty('po') || '; 4 sold: '
  || :qpu0 || ' -> ' || pg_temp.qty('pu') || ')');
select pg_temp.check(not exists (select 1 from k0 where public.purchase_category('product', k0.id) is distinct from k0.cat
                                  or public.product_is_service(k0.id) is distinct from k0.svc
                                  or (select product_type::text from public.products where id = k0.id) is distinct from k0.ty)
                     and not public.product_is_service(pg_temp.fx('po')),
  'K2 credit category, service (the Service tab) and type of each switched product are as before the switch: '
  || (select string_agg(k || '=' || ty || '/' || cat || '/' || svc, ' ') from k0));
select pg_temp.check((select i.total_amount || '/' || i.discount_total from public.invoices i where i.id = pg_temp.fx('i:N6'))
                     = (select i.total_amount || '/' || i.discount_total from public.invoices i where i.id = pg_temp.fx('i:B6'))
                     and (select string_agg(ii.line_kind::text || ':' || ii.line_total || ':' || coalesce(ii.line_discount, 0), ',' order by ii.line_kind, ii.line_total)
                            from public.invoice_items ii where ii.invoice_id = pg_temp.fx('i:N6'))
                       = (select string_agg(ii.line_kind::text || ':' || ii.line_total || ':' || coalesce(ii.line_discount, 0), ',' order by ii.line_kind, ii.line_total)
                            from public.invoice_items ii where ii.invoice_id = pg_temp.fx('i:B6'))
                     and (select ii.line_kind::text from public.invoice_items ii where ii.invoice_id = pg_temp.fx('i:N1')) = 'product',
  'K3 discounts and line kinds: the voucher sale''s total, discount and lines are those of the same sale before the switch; the line kind is product: '
  || (select i.total_amount || '/' || i.discount_total from public.invoices i where i.id = pg_temp.fx('i:N6')));

-- ═════ P The preview agrees with the earning ═════
select pg_temp.check(not exists (select 1 from unnest(array['E1','E2','E3','E4','E5','N1','N2','N3','N4','N5','N6','N7','N8','N9','B6','B7','B8','B9']) k
                                  where pg_temp.preview(k) <> pg_temp.amts(k)),
  'P3 on every paid invoice here the preview''s tier sums are what was earned: '
  || (select string_agg(k || '=' || pg_temp.preview(k), ' ') from unnest(array['E4','N1','N3','N6','N7','N9']) k));

-- ═════ C The Owner's correction still sets a switched line's kind ═════
select pg_temp.as_('own', format('select public.correct_invoice_commission_basis(%L, null, %L::jsonb, %L, null)::text', pg_temp.fx('i:N3'),
  jsonb_build_array(jsonb_build_object('invoice_item_id', (select id from public.invoice_items where invoice_id = pg_temp.fx('i:N3') and product_id = pg_temp.fx('po')),
                                       'kind', 'own')), 'Testing 551 correction')) as c1 \gset
select pg_temp.check(:'c1' like 'ok:%' and pg_temp.amts('N3') = '30.00/10.50' and pg_temp.kept('N3', 'po') = 'own',
  'C1 the Owner corrects the switched line''s kept kind to own: 30.00/10.50: ' || pg_temp.amts('N3') || ' ' || left(:'c1', 60));

-- ═════ I The Rules page ═════
select pg_temp.as_('anon', 'select public.affiliate_rules_info()::text') as rules \gset
select pg_temp.check(:'rules' like 'ok:%'
                     and (substr(:'rules', 4)::jsonb #> '{products,no_commission}') @> '["Testing 551 po", "Testing 551 pt", "Testing 551 mt", "Testing 551 Session"]'::jsonb
                     and not (substr(:'rules', 4)::jsonb #> '{products,own}') @> '["Testing 551 po"]'::jsonb
                     and not (substr(:'rules', 4)::jsonb #> '{products,third_party}') @> '["Testing 551 pt"]'::jsonb
                     and (substr(:'rules', 4)::jsonb #> '{products,own}') @> '["Testing 551 pu"]'::jsonb
                     and (substr(:'rules', 4)::jsonb #> '{products,third_party}') @> '["Testing 551 pv"]'::jsonb
                     and (substr(:'rules', 4)::jsonb -> 'machines') @> '[{"name": "Testing 551 SP Partner", "earns": "no_commission"}, {"name": "Testing 551 SP Ours", "earns": "own"}]'::jsonb,
  'I1 the Rules page (signed out) lists the switched products and machine with the no-commission ones, the others by type');

-- ═════ V save_product ═════
do $V$
declare r record; a text; b text; n0 int; n1 int;
begin
  for r in select * from (values ('own', true), ('mgr', true), ('invm', true), ('adm', false), ('stf', false)) t(who, may) loop
    select count(*) into n0 from public.audit_logs where table_name = 'products' and record_id = pg_temp.fx('pr1');
    a := pg_temp.save(r.who, 'pr1', '{"no_affiliate_commission": true}');
    b := pg_temp.save(r.who, 'pr1', jsonb_build_object('name', 'Testing 551 pr1 ' || r.who));
    select count(*) into n1 from public.audit_logs where table_name = 'products' and record_id = pg_temp.fx('pr1');
    if r.may then
      perform pg_temp.check(a like 'ok:%' and b like 'ok:%' and pg_temp.flag('pr1') and n1 = n0 + 2,
        'V3 ' || r.who || ' saves the switch as any other field (one audit entry each): ' || left(a, 60));
      perform pg_temp.save('own', 'pr1', '{"no_affiliate_commission": false}');
    else
      perform pg_temp.check(a = 'ERR 42501 Only an Owner, Manager or Inventory Manager can add or change products.' and a = b
                            and not pg_temp.flag('pr1') and n1 = n0,
        'V3 ' || r.who || ' is refused the switch exactly as any other field, nothing written: ' || a);
    end if;
  end loop;
  a := pg_temp.save('mgr', 'pr1', '{"no_affiliate_commission": "yes"}');
  b := pg_temp.save('mgr', 'pr1', '{"no_affiliate_commission": null}');
  perform pg_temp.check(a = 'ERR P0001 No commission for affiliates must be ticked or not.' and b = a
                        and pg_temp.save('mgr', 'pr1', '{"no_affiliate_commission": 1}') = a,
    'V4 not a boolean ("yes", null, 1) refused: ' || a);
  a := pg_temp.save('mgr', 'pz', '{"no_affiliate_commission": true}');
  b := pg_temp.save('mgr', 'pz', '{"no_affiliate_commission": false}');
  perform pg_temp.check(a = 'ERR P0001 A No-commission product earns no affiliate commission already. Untick No commission for affiliates.'
                        and b like 'ok:%' and not pg_temp.flag('pz'),
    'V5 true on a No-commission product refused, false accepted: ' || a);
  a := pg_temp.save('mgr', 'po', '{"name": "Testing 551 po", "default_cost_price": "100"}');
  perform pg_temp.check(a like 'ok:%' and pg_temp.flag('po'), 'V6 a save that leaves the key out keeps the switch: ' || left(a, 60));
  a := pg_temp.save('mgr', 'pq', '{"no_affiliate_commission": true}');
  b := pg_temp.save('mgr', 'pq', '{"product_type": "no_commission"}');
  perform pg_temp.check(a like 'ok:%' and b like 'ok:%' and not pg_temp.flag('pq')
                        and (select product_type::text from public.products where id = pg_temp.fx('pq')) = 'no_commission'
                        and (select string_agg(a2.old_data ->> 'no_affiliate_commission' || '>' || (a2.new_data ->> 'no_affiliate_commission'), ',')
                               from public.audit_logs a2 where a2.table_name = 'products' and a2.record_id = pg_temp.fx('pq')
                                and a2.new_data ->> 'product_type' = 'no_commission') = 'true>false',
    'V7 a switched product made a No-commission one has the switch cleared (in its audit entry): ' || left(b, 60));
  a := pg_temp.as_('mgr', format('select public.save_product(null, %L::jsonb, null, null)::text',
         jsonb_build_object('name', 'Testing 551 new', 'sku', 'T551-new-' || pg_temp.sfx(), 'product_type', 'third_party', 'no_affiliate_commission', true)));
  b := pg_temp.as_('mgr', format('select public.save_product(null, %L::jsonb, null, null)::text',
         jsonb_build_object('name', 'Testing 551 new2', 'sku', 'T551-new2-' || pg_temp.sfx(), 'product_type', 'no_commission', 'no_affiliate_commission', true)));
  perform pg_temp.check(a like 'ok:%' and (select no_affiliate_commission and product_type = 'third_party' from public.products where sku = 'T551-new-' || pg_temp.sfx())
                        and b = 'ERR P0001 A No-commission product earns no affiliate commission already. Untick No commission for affiliates.'
                        and not exists (select 1 from public.products where sku = 'T551-new2-' || pg_temp.sfx()),
    'V8 a new product is saved switched; a new No-commission one switched is refused: ' || b);
  begin
    update public.products set no_affiliate_commission = true where id = pg_temp.fx('pz');
    a := 'updated';
  exception when check_violation then a := 'check';
  end;
  perform pg_temp.check(a = 'check', 'V9 the table refuses the switch on a No-commission product: ' || a);
end $V$;
select pg_temp.save('mgr', 'pt', '{"no_affiliate_commission": false}') as off \gset
select pg_temp.inv('N10', 30, array['pt']);
select pg_temp.pay('N10');
select pg_temp.check(:'off' like 'ok:%' and pg_temp.amts('N10') = '4.50/1.58' and pg_temp.amts('N2') = '0/0',
  'V10 switched off again, a new sale earns as third party again (4.50/1.58); the sale made while switched keeps nothing: ' || pg_temp.amts('N10'));

-- ═════ A The keep point: a sale whose only earning line is switched keeps its kind ═════
create function pg_temp.lines_plus(inv uuid, extra jsonb) returns jsonb language sql as $$
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('invoice_item_id', it.id, 'kind', it.line_kind::text, 'quantity', it.quantity,
           'product_id', it.product_id, 'unit_price', it.unit_price)) order by it.id) || extra
    from public.invoice_items it where it.invoice_id = inv $$;
select pg_temp.save('mgr', 'pa', '{"no_affiliate_commission": true}') as pa_on \gset
select pg_temp.inv('A', 41, array['pa']), pg_temp.inv('I', 42, array['pa']), pg_temp.inv('H', 43, array['pa']),
       pg_temp.inv('C2', 44, array['pa', 'pu']), pg_temp.inv('Z', 45, array['pa']);
select pg_temp.pay('A'), pg_temp.pay('I'), pg_temp.pay('H', 50), pg_temp.pay('C2');
select pg_temp.reconcile('I') as ri \gset
select pg_temp.check(:'pa_on' like 'ok:%' and pg_temp.amts('A') = '0/0' and pg_temp.amts('I') = '0/0' and pg_temp.amts('H') = '0/0'
                     and :'ri' like 'ok:%' and pg_temp.lines('C2') = 'pu:tier1:own:15.00 pu:tier2:own:5.25',
  'A0 while switched on: paid in full, paid and reconciled, part-paid S$50: 0/0; beside an ordinary line only that line: '
  || pg_temp.amts('A') || ' ' || pg_temp.amts('I') || ' ' || pg_temp.amts('H') || ' ' || pg_temp.lines('C2'));
select pg_temp.check(pg_temp.kept('A', 'pa') = 'no_commission' and pg_temp.kept('I', 'pa') = 'no_commission'
                     and pg_temp.kept('H', 'pa') = 'no_commission' and pg_temp.kept('C2', 'pa') = 'no_commission'
                     and not exists (select 1 from public.commissions c where c.invoice_id in (pg_temp.fx('i:A'), pg_temp.fx('i:I'), pg_temp.fx('i:H')))
                     and not exists (select 1 from public.invoice_affiliate_rates r where r.invoice_id in (pg_temp.fx('i:A'), pg_temp.fx('i:H'))),
  'A1 each keeps its kind (no_commission) though no commission row came out, at its payment (H at the part payment); no rates are kept without a row, as before');
select pg_temp.check(pg_temp.kept('Z', 'pa') = '-' and pg_temp.preview('Z') = '0/0',
  'A2 a sale made while switched on and not paid keeps nothing before its payment: ' || pg_temp.kept('Z', 'pa'));
select pg_temp.save('mgr', 'pa', '{"no_affiliate_commission": false}') as pa_off \gset
select pg_temp.reconcile('A') as ra, pg_temp.reconcile('I') as ri2, pg_temp.reconcile('C2') as rc \gset
select pg_temp.check(:'pa_off' like 'ok:%' and :'ra' like 'ok:%' and :'ri2' like 'ok:%' and :'rc' like 'ok:%'
                     and pg_temp.amts('A') = '0/0' and pg_temp.amts('I') = '0/0' and pg_temp.lines('C2') = 'pu:tier1:own:15.00 pu:tier2:own:5.25'
                     and pg_temp.kept('A', 'pa') = 'no_commission' and pg_temp.kept('C2', 'pa') = 'no_commission',
  'A3 switched off, reconciled: A and I still 0/0, C still the ordinary line alone (the audit''s A, I and C): '
  || pg_temp.amts('A') || ' ' || pg_temp.amts('I') || ' ' || pg_temp.lines('C2'));
select pg_temp.as_('pg:own', format('select public.correct_invoice(%L, %L::jsonb, %L::jsonb, %L, %L)::text', pg_temp.fx('i:I'),
  pg_temp.lines_plus(pg_temp.fx('i:I'), jsonb_build_array(jsonb_build_object('kind', 'product', 'product_id', pg_temp.fx('pu'), 'quantity', 1))),
  jsonb_build_object('expected_edit_count', (select coalesce(edit_count, 0) from public.invoices where id = pg_temp.fx('i:I'))),
  'Testing 551 a line added', gen_random_uuid())) as ci \gset
select pg_temp.pay('I') where (select total_amount - paid_amount from public.invoices where id = pg_temp.fx('i:I')) > 0;
select pg_temp.reconcile('I') as ri3 \gset
select pg_temp.check(:'ci' like 'ok:%' and pg_temp.lines('I') = 'pu:tier1:own:15.00 pu:tier2:own:5.25' and pg_temp.kept('I', 'pa') = 'no_commission',
  'A4 a correction after the switch is off (a line added): the switched line still earns nothing, the new line earns: '
  || pg_temp.lines('I') || ' ' || left(:'ci', 60));
select pg_temp.pay('H');
select pg_temp.check(pg_temp.amts('H') = '0/0' and (select status::text from public.invoices where id = pg_temp.fx('i:H')) = 'paid',
  'A5 the rest of the part payment after the switch is off: still 0/0 on the whole S$100 (the audit''s H): ' || pg_temp.amts('H'));
select pg_temp.pay('Z');
select pg_temp.check(pg_temp.amts('Z') = '15.00/5.25' and pg_temp.kept('Z', 'pa') = 'own',
  'A6 the sale made while switched on and paid after it is off earns, kept own at its payment: ' || pg_temp.amts('Z'));
select pg_temp.check(pg_temp.staff('A') = 3.00 and pg_temp.staff('H') = 3.00
                     and not exists (select 1 from unnest(array['A', 'I', 'H', 'C2', 'Z']) k where pg_temp.preview(k) <> pg_temp.amts(k)),
  'A7 staff commission 3.00 on them, and the preview agrees with the earning on each');

-- A8: a run of the part-payment sync before any money is in (as a status change runs it) keeps nothing.
select pg_temp.inv('Z2', 46, array['po']);  -- po: still switched on
select public.sync_instalment_commissions(pg_temp.fx('i:Z2'), 'Testing 551 a run before any money');
select pg_temp.check(pg_temp.kept('Z2', 'po') = '-', 'A8 the part-payment sync run before any money is in keeps nothing: ' || pg_temp.kept('Z2', 'po'));
-- A10: earning run on an unpaid invoice (no caller does; the service role could) keeps nothing either.
select public.earn_invoice_commission(pg_temp.fx('i:Z2'));
select pg_temp.check(pg_temp.kept('Z2', 'po') = '-' and pg_temp.amts('Z2') = '0/0',
  'A10 earning run on an unpaid invoice with no row coming out keeps nothing: ' || pg_temp.kept('Z2', 'po'));
-- A9: no affiliate when the money comes in: nothing kept, at a part payment or in full (as before 551).
do $A9$
declare b uuid; v uuid;
begin
  insert into public.customers(full_name, phone) values ('Testing 551 Lone Buyer', pg_temp.ph(150)) returning id into b;
  perform pg_temp.put('c:LONE', b);
  v := pg_temp.must('pg:own', format('select public.create_invoice_with_details(%L, %L, %L::jsonb, %L::jsonb)::text', pg_temp.fx('st'), b,
         jsonb_build_array(jsonb_build_object('kind', 'product', 'product_id', pg_temp.fx('pu'), 'quantity', 1)),
         jsonb_build_object('business_date', public.sg_today()::text)))::uuid;
  perform pg_temp.put('i:LONE', v);
  perform pg_temp.pay('LONE', 50);
  perform pg_temp.check(pg_temp.kept('LONE', 'pu') = '-', 'A9 no affiliate: a part payment keeps nothing (as before): ' || pg_temp.kept('LONE', 'pu'));
  perform pg_temp.pay('LONE');
  perform pg_temp.check(pg_temp.kept('LONE', 'pu') = '-' and pg_temp.amts('LONE') = '0/0',
    'A9 no affiliate: paid in full keeps nothing either (the accepted gap): ' || pg_temp.kept('LONE', 'pu'));
end $A9$;

-- ═════ L1 KNOWN LIMIT (recorded, not built) ═════
-- The voucher-base rule reads the product's type now: pt (switched when N6 was sold, its line kept
-- as no_commission) made own later moves that line into the voucher's share on the next rework.
select pg_temp.save('mgr', 'pt', '{"product_type": "own"}') as pt_own \gset
select pg_temp.reconcile('N6') as rn6 \gset
select pg_temp.check(:'pt_own' like 'ok:%' and :'rn6' like 'ok:%' and pg_temp.lines('N6') = 'pu:tier1:own:14.25 pu:tier2:own:4.99'
                     and pg_temp.kept('N6', 'pt') = 'no_commission',
  'L1 KNOWN LIMIT: the switched third-party product made own, the older voucher sale reworked: its own line 13.50/4.73 -> '
  || pg_temp.lines('N6') || ' (the switched line still earns nothing). A change here means the rule changed.');

-- ═════ R Rights and pins ═════
select pg_temp.check((select coalesce(string_agg(x::text, ',' order by x::text), '') from pg_proc p, unnest(p.proacl) x
                       where p.oid = 'public.product_affiliate_commission_kind(public.product_type,boolean)'::regprocedure) = 'postgres=X/postgres'
                     and not has_function_privilege('anon', 'public.product_affiliate_commission_kind(public.product_type,boolean)', 'execute')
                     and not has_function_privilege('authenticated', 'public.product_affiliate_commission_kind(public.product_type,boolean)', 'execute')
                     and not has_function_privilege('service_role', 'public.product_affiliate_commission_kind(public.product_type,boolean)', 'execute')
                     and pg_temp.as_('mgr', 'select public.product_affiliate_commission_kind(''own'', true)') like 'ERR 42501%',
  'R1 the helper is postgres''s alone (not anon, signed-in logins or the service role)');
select pg_temp.check(not exists (
    select 1 from (values
      ('invoice_line_kinds_for(uuid)', 'postgres=X/postgres', 'fe7f8fe772f57f5dfdc663ac8d6ecdf1'),
      ('earn_invoice_commission(uuid)', 'postgres=X/postgres,service_role=X/postgres', '99ea111fc93636833322ee840326cfd5'),
      ('sync_instalment_commissions(uuid,text,date,boolean,boolean)', 'postgres=X/postgres,service_role=X/postgres', 'fe5fd38ab47512c969378222494e10ba'),
      ('invoice_affiliate_commission_preview(uuid)', 'postgres=X/postgres,service_role=X/postgres', 'daf392ed72e25ee18489e96c2e6b6581'),
      ('affiliate_rules_info()', 'anon=X/postgres,authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres', '9f8fa4e86886d81617850a40fc502820'),
      ('save_product(uuid,jsonb,uuid[],uuid[])', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres', 'c825a8c75679ad3234de21914b04c29f'),
      ('product_affiliate_commission_kind(product_type,boolean)', 'postgres=X/postgres', 'e047a667b3f0c710ed3d961917f6aa25')) t(sig, acl, m)
    where md5(pg_get_functiondef(to_regprocedure('public.' || t.sig))) is distinct from t.m
       or (select coalesce(string_agg(x::text, ',' order by x::text), '') from pg_proc p, unnest(p.proacl) x
            where p.oid = to_regprocedure('public.' || t.sig)) is distinct from t.acl),
  'R2 the six functions keep their grants; 551''s AFTER md5s');
select pg_temp.check((select f from fp0) = case when :'mode' = 'install' then '505aef62595aeb61933825792e3a6209/1488' else 'e24d9a807f9e1d5811e2ef1a75958908/1489' end,
  'R3 the function fingerprint where this ran: ' || (select f from fp0));
select pg_temp.check(pg_temp.fp() = 'e24d9a807f9e1d5811e2ef1a75958908/1489', 'R4 the function fingerprint with 551: ' || pg_temp.fp());
select pg_temp.check((select format_type(a.atttypid, a.atttypmod) || ' ' || a.attnotnull from pg_attribute a
                       where a.attrelid = 'public.products'::regclass and a.attname = 'no_affiliate_commission') = 'boolean true',
  'R5 products.no_affiliate_commission is boolean not null');

\if :by_us
-- ═════ U The undo ═════
savepoint u0;
create or replace function public.affiliate_rules_info() returns jsonb language sql stable security definer
  set search_path = public, pg_temp as $f$ select '{}'::jsonb $f$;
\set ON_ERROR_STOP off
\ir ../undo-551.sql
\set ON_ERROR_STOP on
rollback to savepoint u0;
select pg_temp.check(:'LAST_ERROR_MESSAGE' like 'undo 551: only part of 551 is there%', 'U0 the undo refuses when a function is not 551''s: ' || :'LAST_ERROR_MESSAGE');
savepoint u1;
\ir ../undo-551.sql
select pg_temp.check(pg_temp.fp() = '505aef62595aeb61933825792e3a6209/1488'
                     and to_regprocedure('public.product_affiliate_commission_kind(public.product_type,boolean)') is null
                     and not exists (select 1 from pg_attribute a where a.attrelid = 'public.products'::regclass
                                      and a.attname = 'no_affiliate_commission' and not a.attisdropped)
                     and not exists (select 1 from pg_constraint k where k.conname = 'products_no_affiliate_commission_own_or_third_party')
                     and pg_temp.kept('N1', 'po') = 'no_commission' and pg_temp.kept('N9', 'po') = 'no_commission' and pg_temp.amts('E1') = '15.00/5.25',
  'U1 the undo puts the six functions back (fingerprint 505aef62.../1488), drops the helper, the check and the column; kept kinds and commission stay: ' || pg_temp.fp());
savepoint u2;
\set ON_ERROR_STOP off
\ir ../undo-551.sql
\set ON_ERROR_STOP on
rollback to savepoint u2;
select pg_temp.check(:'LAST_ERROR_MESSAGE' like 'undo 551: 551 is not in on this database%', 'U2 a second undo refuses: ' || :'LAST_ERROR_MESSAGE');
\ir ../../../supabase/551_no_commission_for_affiliates_on_stocked_products.sql
select pg_temp.check(pg_temp.fp() = 'e24d9a807f9e1d5811e2ef1a75958908/1489'
                     and not exists (select 1 from public.products where no_affiliate_commission),
  'U3 551 after the undo makes the same again (every product unswitched)');
rollback to savepoint u1;
savepoint x1;
\set ON_ERROR_STOP off
\ir ../../../supabase/551_no_commission_for_affiliates_on_stocked_products.sql
\set ON_ERROR_STOP on
rollback to savepoint x1;
select pg_temp.check(:'LAST_ERROR_MESSAGE' like '551 is already in on this database%', 'X1 551 a second time refuses: ' || :'LAST_ERROR_MESSAGE');
\else
\echo NOTE  B0, B1, U and X are skipped (551 was not installed by this file)
\endif

do $$ declare v_failed bigint; v_rows bigint; begin
  select case when is_called then last_value else 0 end into v_failed from pg_temp.failed_n_seq;
  select count(*) into v_rows from failed;
  if v_failed > 0 then raise exception '% check(s) failed. Still recorded: %. %', v_failed, coalesce((select string_agg(msg, E'\n' order by n) from failed), '(none)'), case when v_failed > v_rows then format('%s failure(s) were undone by a rollback to savepoint; see the FAIL lines printed above.', v_failed - v_rows) else '' end; end if;
  raise notice 'All 551 checks passed.';
end $$;
rollback;
