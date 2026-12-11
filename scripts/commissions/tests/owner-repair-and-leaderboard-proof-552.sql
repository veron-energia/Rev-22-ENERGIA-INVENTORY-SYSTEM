-- The Owner's repair works on a sale that earned no row, and the leaderboards rank a record only
-- through a proven portal login (552; the audit, 3 Dec 2026).
--
-- Every page call is made as the page makes it (a signed-in login calling the page's server
-- function); payments, earning and reconcile are called as the database owner with the Owner's
-- claims. Rates pinned to production's (15 / 4.5 / 35 / 35, staff 3).
--
--   Y  Byte for byte: eight sales (own, third party, a service alone, a Discount Voucher beside a
--      third-party product, a third-party machine, a rental, a promotion, a part payment) made once
--      with 552 undone (scripts/commissions/undo-552.sql, in a savepoint) and once with it: every
--      commission row, staff commission, kept kind, preview row and total the same (Y1); the kept
--      rates the same but for the service-only sale, which earns no row and now keeps its rates of
--      the day it was paid (Y3); as pinned (Y2). Y0: the undo ran.
--   K  Keep point: a sale whose only earning line is switched to No commission for affiliates, paid
--      in full (A), paid and reconciled (I), part-paid (H): 0/0, kinds AND rates kept (the settings
--      of the day the money came in; a later settings change leaves them). Never before money: an
--      unpaid sale, a part-payment sync run and an earning run before any money keep neither; a
--      dry run keeps nothing; with no affiliate nothing is kept.
--   O  The Owner's repair: with the switch off, A, I and H set back to own earn 15.00/5.25 (H on its
--      half, 7.50/2.63, then the rest paid 15.00/5.25); C (a row and rates) as before, 30.00/10.50.
--      Safety net: a sale that keeps its kinds and no rates (as 551 v2 left them): the window shows
--      the settings now and rates_kept false; the preview keeps nothing; the correction keeps the
--      rates of then (rates_kept_now) and corrects. A part payment on such a sale keeps its rates.
--      An invoice that keeps neither is refused in the same words. Answers for every other invoice
--      are key for key as before.
--   V  L23 (b): a sale kept before 552 as 551 v2 left it (552 undone, sold and paid while switched
--      on, switched off): the repair is refused; 552 in again: the window offers it and the repair
--      keeps the rates of the repair moment (the settings then) and earns.
--   L  L22: a record whose only login is a stranger's (claimed, email verified, its link not proven)
--      is not ranked and reads has_login false, verified false on the staff panel; the same with its
--      own proven login is ranked; the staff panel's keys are as before.
--   R  Rights and pins: the five functions keep their grants; 552's AFTER md5s; the fingerprint.
--   B0 (install mode) 552 refuses on functions other than production's after 551 v2.
--   U  (install mode) scripts/commissions/undo-552.sql refuses when a function is not 552's, puts
--      them back (fingerprint e24d9a80.../1489); a second undo refuses; 552 again makes the same.
--   X  (install mode) 552 a second time refuses.
--
-- Disposable local database only; everything is rolled back. Every name is invented ("Testing
-- 552 ..."), emails @example.invalid, phones +61 491 570 nnn. Run it on a copy of production after
-- 551 v2 (it applies 552); with -v skip_install=1 where 552 is in (B0, U and X skipped).
--   psql -X -v ON_ERROR_STOP=1 -f scripts/commissions/tests/owner-repair-and-leaderboard-proof-552.sql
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
-- 553 (only an Owner changes a product's commission settings): where it is in, its UNDO goes first of
-- all, before 552's (552's UNDO, and the older ones, check that the functions they changed are theirs).
select coalesce((select md5(pg_get_functiondef(p.oid)) from pg_proc p
                  where p.oid = to_regprocedure('public.save_product(uuid,jsonb,uuid[],uuid[])')), '') = 'aea7a7664a18830f93f3fad99ec1c949' as t553_in \gset
\if :t553_in
\ir ../../products/undo-553.sql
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
select md5(pg_get_functiondef('public.affiliate_leaderboard_rows(text,uuid)'::regprocedure)) = '761bbe811ba7599ceb96f18ee324ac19'
    or md5(pg_get_functiondef('public.earn_invoice_commission(uuid)'::regprocedure)) = '661cb32323f32b258f20f7f0998a6322' as had552 \gset
\if :{?skip_install}
\if :had552
\else
\echo 552 is not in: run without -v skip_install
select 1/0;
\endif
\set mode skip
\elif :had552
\echo 552 is already in: run with -v skip_install=1
select 1/0;
\else
\set mode install
\endif
select :'mode' = 'install' as by_us \gset

\if :by_us
-- ═════ B0 552 refuses on other functions ═════
savepoint b0;
create function public.t552_stray() returns int language sql as 'select 1';
\set ON_ERROR_STOP off
\ir ../../../supabase/552_owner_repair_keeps_rates_and_leaderboard_needs_a_proven_login.sql
\set ON_ERROR_STOP on
rollback to savepoint b0;
select pg_temp.check(:'LAST_ERROR_MESSAGE' like '552: the functions are not production''s after 551%'
                     and md5(pg_get_functiondef('public.affiliate_leaderboard_rows(text,uuid)'::regprocedure)) = 'c6de9492dce9b68f532e95cbcd06f143',
  'B0 552 refuses on functions other than production''s after 551 v2 and changes nothing: ' || :'LAST_ERROR_MESSAGE');
select pg_temp.check((select f from fp0) = 'e24d9a807f9e1d5811e2ef1a75958908/1489',
  'B1 installed on production''s functions after 551 v2 (e24d9a80.../1489): ' || (select f from fp0));
\ir ../../../supabase/552_owner_repair_keeps_rates_and_leaderboard_needs_a_proven_login.sql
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
    insert into auth.users(id, email, email_confirmed_at) values (gen_random_uuid(), 't552-' || r.k || '-' || s || '@example.invalid', now()) returning id into u;
    insert into public.profiles(id, full_name, email, role, is_active) values (u, 'Testing 552 ' || r.k, 't552-' || r.k || '-' || s || '@example.invalid', r.role::public.user_role, true);
    perform pg_temp.put(r.k, u);
  end loop;
  insert into public.stores(name, code, country_code) values ('Testing 552 Store', 'T552' || s, 'SG') returning id into st; perform pg_temp.put('st', st);
  insert into public.warehouses(name, code) values ('Testing 552 Warehouse', 'T552W' || s) returning id into wh; perform pg_temp.put('wh', wh);
  insert into public.user_store_assignments(user_id, store_id)
  values (pg_temp.fx('own'), st), (pg_temp.fx('mgr'), st), (pg_temp.fx('invm'), st), (pg_temp.fx('stf'), st);
  insert into public.payment_methods(name, is_active) values ('Testing 552 Cash ' || s, true) returning id into u; perform pg_temp.put('m', u);
  -- po, pt, mt: switched later; pu, pv, mo: never; pr1: the roles' product; pq: no stock (made a service).
  for r in select * from (values ('po', 'own'), ('pt', 'third_party'), ('pu', 'own'), ('pv', 'third_party'),
                                 ('mt', 'third_party'), ('mo', 'own'), ('pr1', 'own'), ('pa', 'own')) t(k, ty) loop
    insert into public.products(name, sku, product_type) values ('Testing 552 ' || r.k, 'T552-' || r.k || '-' || s, r.ty::public.product_type) returning id into u;
    perform pg_temp.put(r.k, u);
    insert into public.store_inventory(store_id, product_id, current_qty) values (st, u, 500);
  end loop;
  insert into public.products(name, sku, product_type) values ('Testing 552 pq', 'T552-pq-' || s, 'own') returning id into u; perform pg_temp.put('pq', u);
  insert into public.products(name, sku, product_type) values ('Testing 552 Session', 'T552-pz-' || s, 'no_commission') returning id into u; perform pg_temp.put('pz', u);
  insert into public.special_products(name, sku, sale_price, rate_month, is_active, product_id)
    values ('Testing 552 SP Partner', 'T552SP' || s, 1000, 100, true, pg_temp.fx('mt')) returning id into u; perform pg_temp.put('sp', u);
  insert into public.special_product_stock(special_product_id, warehouse_id, current_qty) values (u, wh, 20);
  insert into public.special_products(name, sku, sale_price, rate_month, is_active, product_id)
    values ('Testing 552 SP Ours', 'T552SO' || s, 1000, 100, true, pg_temp.fx('mo')) returning id into u; perform pg_temp.put('spo', u);
  insert into public.special_product_stock(special_product_id, warehouse_id, current_qty) values (u, wh, 20);
  insert into public.promotions(name, code) values ('Testing 552 Promo', 'T552PR-' || s) returning id into u; perform pg_temp.put('pr', u);
  insert into public.promotion_items(promotion_id, item_type, product_id, quantity) values (u, 'product', pg_temp.fx('po'), 1), (u, 'product', pg_temp.fx('pt'), 1);
  insert into public.promotion_store_prices(promotion_id, store_id, selling_price) values (u, st, 150);
  insert into public.vouchers(name, code, voucher_kind, discount_amount, qty_type, is_active)
    values ('Testing 552 10 off', 'T552F-' || s, 'fixed_discount', 10, 'unlimited', true) returning id into u; perform pg_temp.put('v10', u);
end $fx$;
select pg_temp.must('pg:own', format('select public.set_product_prices(%L, %L, %s, %s, %L)::text', pg_temp.fx('st'), pg_temp.fx(k), pr, pr, 'available'))
  from (values ('po', 100), ('pt', 100), ('pu', 100), ('pv', 100), ('pz', 50), ('mt', 1000), ('mo', 1000), ('pr1', 100), ('pa', 100)) t(k, pr);
-- A referral chain per invoice: Tier 2 referred Tier 1, who referred the buyer.
create function pg_temp.chain(key text, n int) returns void language plpgsql as $$
declare t2 uuid; t1 uuid; b uuid;
begin
  insert into public.customers(full_name, phone) values ('Testing 552 ' || key || ' T2', pg_temp.ph(n * 3)) returning id into t2;
  insert into public.customers(full_name, phone, referred_by) values ('Testing 552 ' || key || ' T1', pg_temp.ph(n * 3 + 1), t2) returning id into t1;
  insert into public.customers(full_name, phone, referred_by) values ('Testing 552 ' || key || ' Buyer', pg_temp.ph(n * 3 + 2), t1) returning id into b;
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
  select pg_temp.as_('pg:own', format('select public.reconcile_invoice_commissions(%L, %L)::text', pg_temp.fx('i:' || key), 'Testing 552 worked out again')) $$;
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
    select 'r:' || r.tier1_own_rate || '|' || r.tier1_third_rate || '|' || r.tier2_own_rate || '|' || r.tier2_third_rate
      from public.invoice_affiliate_rates r where r.invoice_id = v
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
    pg_temp.fx(who), date_trunc('month', public.sg_today()::timestamp)::date, amount, pg_temp.fx('m'), public.sg_today(), 'Testing 552 payout', gen_random_uuid())) $$;


create function pg_temp.rates(key text) returns text language sql as $$
  select coalesce((select r.tier1_own_rate || '/' || r.tier1_third_rate || '/' || r.tier2_own_rate || '/' || r.tier2_third_rate
                     from public.invoice_affiliate_rates r where r.invoice_id = pg_temp.fx('i:' || key)), '-') $$;
create function pg_temp.lines_plus(inv uuid, extra jsonb) returns jsonb language sql as $$
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('invoice_item_id', it.id, 'kind', it.line_kind::text, 'quantity', it.quantity,
           'product_id', it.product_id, 'unit_price', it.unit_price)) order by it.id) || extra
    from public.invoice_items it where it.invoice_id = inv $$;
-- The Owner's correction of one line's kind ('own'), through the page's function.
create function pg_temp.repair(key text, item text, kind text default 'own') returns text language sql as $$
  select pg_temp.as_('own', format('select public.correct_invoice_commission_basis(%L, null, %L::jsonb, %L, null)::text', pg_temp.fx('i:' || key),
    jsonb_build_array(jsonb_build_object('invoice_item_id', (select id from public.invoice_items where invoice_id = pg_temp.fx('i:' || key)
                                                              and product_id = pg_temp.fx(item)), 'kind', kind)), 'Testing 552 repair')) $$;
create function pg_temp.repair_preview(key text, item text) returns text language sql as $$
  select pg_temp.as_('own', format('select public.preview_invoice_commission_correction(%L, null, %L::jsonb)::text', pg_temp.fx('i:' || key),
    jsonb_build_array(jsonb_build_object('invoice_item_id', (select id from public.invoice_items where invoice_id = pg_temp.fx('i:' || key)
                                                              and product_id = pg_temp.fx(item)), 'kind', 'own')))) $$;
create function pg_temp.basis(key text) returns text language sql as $$
  select pg_temp.as_('own', format('select public.invoice_commission_kept_basis(%L)::text', pg_temp.fx('i:' || key))) $$;

-- ═════ Y Byte for byte ═════
-- The Owner's window answer, without ids and in a fixed order (its lines are ordered by id).
create function pg_temp.basis_canon(key text) returns text language plpgsql as $$
declare t text := pg_temp.basis(key); j jsonb;
begin
  if t not like 'ok:%' then return t; end if;
  j := substr(t, 4)::jsonb;
  return md5(coalesce((j - 'lines')::text, '') || '|' || coalesce((select string_agg((l - 'invoice_item_id')::text, ';' order by (l - 'invoice_item_id')::text)
                                                         from jsonb_array_elements(j -> 'lines') l), ''));
end $$;
create function pg_temp.ysales() returns text language plpgsql as $$
declare k text; out text := '';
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
    out := out || k || '=' || pg_temp.canon(pg_temp.fx('i:' || k)) || ' b:' || pg_temp.basis_canon(k) || E'\n';
  end loop;
  return out;
end $$;
\set y_undone false
savepoint y0;
\set ON_ERROR_STOP off
\ir ../undo-552.sql
select true as y_undone \gset
\set ON_ERROR_STOP on
\if :y_undone
select pg_temp.ysales() as y_before \gset
\else
\set y_before 'the undo refused'
\endif
rollback to savepoint y0;
select pg_temp.ysales() as y_after \gset
select pg_temp.check(:'y_before' <> 'the undo refused', 'Y0 552''s undo runs here (every function is 552''s)');
select pg_temp.check(:'y_before' = 'the undo refused'
                     or (regexp_replace(regexp_replace(:'y_before', ' r:[^ \n]*', '', 'g'), 'Y8=([^\n]*) b:[0-9a-f]+', 'Y8=\1', 'g')
                         = regexp_replace(regexp_replace(:'y_after', ' r:[^ \n]*', '', 'g'), 'Y8=([^\n]*) b:[0-9a-f]+', 'Y8=\1', 'g')
                         and :'y_after' like '%Y1=c:pu|tier1|own|100.00|15.000|15.00|earned%'),
  'Y1 eight ordinary sales hold the same commission rows, staff commission, kept kinds, preview rows, totals and Owner''s window answers with 552 as without it');
select pg_temp.check(:'y_before' = 'the undo refused'
                     or (:'y_before' ~ 'Y8=[^\n]*k:pz\|no_commission\|\| s:1\.50\|1 b:' and :'y_before' !~ 'Y8=[^\n]* r:'
                         and :'y_after' ~ 'Y8=[^\n]*k:pz\|no_commission\|\| r:15\|4\.5\|35\|35 s:1\.50\|1 b:'
                         and regexp_replace(:'y_before', 'Y8=[^\n]*', '', 'g') = regexp_replace(:'y_after', 'Y8=[^\n]*', '', 'g')),
  'Y3 and the same kept rates, but for the service-only sale (no row): with 552 it keeps its rates of the day it was paid with its kinds');
select pg_temp.check(md5(:'y_after') = '6c7064008dbe60cd27137af29d6d7eae', 'Y2 and exactly what they held when this was written: ' || md5(:'y_after'));
\if :{?verbose}
\echo :y_before
\echo =====
\echo :y_after
\endif

-- ═════ K The keep point: kinds and rates together ═════
select pg_temp.save('mgr', 'pa', '{"no_affiliate_commission": true}') as pa_on \gset
select pg_temp.inv('A', 41, array['pa']), pg_temp.inv('I', 42, array['pa']), pg_temp.inv('H', 43, array['pa']),
       pg_temp.inv('C', 44, array['pa', 'pu']), pg_temp.inv('Z', 45, array['pa']), pg_temp.inv('Z2', 46, array['pa']);
select pg_temp.pay('A'), pg_temp.pay('I'), pg_temp.pay('H', 50), pg_temp.pay('C');
select pg_temp.reconcile('I') as ri \gset
select pg_temp.check(:'pa_on' like 'ok:%' and :'ri' like 'ok:%' and pg_temp.amts('A') = '0/0' and pg_temp.amts('I') = '0/0' and pg_temp.amts('H') = '0/0'
                     and pg_temp.lines('C') = 'pu:tier1:own:15.00 pu:tier2:own:5.25',
  'K0 switched on: paid in full, paid and reconciled, part-paid S$50: 0/0; beside an ordinary line only that line');
select pg_temp.check(pg_temp.kept('A', 'pa') = 'no_commission' and pg_temp.kept('I', 'pa') = 'no_commission' and pg_temp.kept('H', 'pa') = 'no_commission'
                     and pg_temp.rates('A') = '15/4.5/35/35' and pg_temp.rates('I') = '15/4.5/35/35'
                     and pg_temp.rates('H') = '15/4.5/35/35' and pg_temp.rates('C') = '15/4.5/35/35'
                     and not exists (select 1 from public.commissions c where c.invoice_id in (pg_temp.fx('i:A'), pg_temp.fx('i:I'), pg_temp.fx('i:H'))),
  'K1 each keeps its kinds AND its rates (the settings of the day the money came in) though no row came out (H at its part payment): '
  || pg_temp.rates('A') || ' ' || pg_temp.rates('H'));
select public.sync_instalment_commissions(pg_temp.fx('i:Z2'), 'Testing 552 a run before any money');
select public.earn_invoice_commission(pg_temp.fx('i:Z2'));
select pg_temp.check(pg_temp.rates('Z') = '-' and pg_temp.kept('Z', 'pa') = '-' and pg_temp.rates('Z2') = '-' and pg_temp.kept('Z2', 'pa') = '-',
  'K2 never before money: an unpaid sale, a part-payment sync run and an earning run before any money keep neither kinds nor rates');
do $K3$
declare b uuid; v uuid;
begin
  insert into public.customers(full_name, phone) values ('Testing 552 Lone Buyer', pg_temp.ph(150)) returning id into b;
  v := pg_temp.must('pg:own', format('select public.create_invoice_with_details(%L, %L, %L::jsonb, %L::jsonb)::text', pg_temp.fx('st'), b,
         jsonb_build_array(jsonb_build_object('kind', 'product', 'product_id', pg_temp.fx('pa'), 'quantity', 1)),
         jsonb_build_object('business_date', public.sg_today()::text)))::uuid;
  perform pg_temp.put('i:LONE', v);
  perform pg_temp.pay('LONE', 50); perform pg_temp.pay('LONE');
  perform pg_temp.check(pg_temp.rates('LONE') = '-' and pg_temp.kept('LONE', 'pa') = '-',
    'K3 no affiliate when the money comes in: neither kept, part-paid or paid (as before)');
end $K3$;
-- The rates stay those of the day the money came in.
update public.app_settings set commission_tier1_own_rate = 20 where id = true;
select pg_temp.reconcile('A') as ra0 \gset
select pg_temp.check(:'ra0' like 'ok:%' and pg_temp.rates('A') = '15/4.5/35/35',
  'K4 a later settings change (Tier 1 own 20) leaves the kept rates of A: ' || pg_temp.rates('A'));
update public.app_settings set commission_tier1_own_rate = 15 where id = true;

-- ═════ O The Owner's repair ═════
select pg_temp.save('mgr', 'pa', '{"no_affiliate_commission": false}') as pa_off \gset
select pg_temp.reconcile('A') as ra, pg_temp.reconcile('I') as ri2 \gset
select pg_temp.check(:'pa_off' like 'ok:%' and pg_temp.amts('A') = '0/0' and pg_temp.amts('I') = '0/0',
  'O0 switched off, A and I reconciled: still 0/0 (551 v2''s keep point)');
select pg_temp.basis('A') as ba \gset
select pg_temp.check(:'ba' like 'ok:%' and (substr(:'ba', 4)::jsonb -> 'rates') = '{"tier1_own": 15.00, "tier1_third": 4.50, "tier2_own": 35.00, "tier2_third": 35.00}'::jsonb
                     and not (substr(:'ba', 4)::jsonb ? 'rates_kept'),
  'O1 the window shows A''s kept rates, key for key as for any invoice with rates: ' || left(:'ba', 160));
select pg_temp.repair('A', 'pa') as oa, pg_temp.repair('I', 'pa') as oi, pg_temp.repair('H', 'pa') as oh \gset
select pg_temp.check(:'oa' like 'ok:%' and :'oi' like 'ok:%' and :'oh' like 'ok:%'
                     and pg_temp.amts('A') = '15.00/5.25' and pg_temp.amts('I') = '15.00/5.25' and pg_temp.amts('H') = '7.50/2.63'
                     and pg_temp.kept('A', 'pa') = 'own' and not (substr(:'oa', 4)::jsonb ? 'rates_kept_now'),
  'O2 (L23 (a), the audit''s trial) one switched product, S$100, paid while on (kinds and rates kept), switched off, set back to own by the Owner''s repair, EARNS; with I and H: 15.00/5.25, 15.00/5.25, and H on its half 7.50/2.63: 15.00/5.25, 15.00/5.25, and H on its half 7.50/2.63 (the audit''s I was refused before 552): '
  || pg_temp.amts('A') || ' ' || pg_temp.amts('I') || ' ' || pg_temp.amts('H') || ' ' || left(:'oi', 60));
select pg_temp.pay('H');
select pg_temp.check(pg_temp.amts('H') = '15.00/5.25', 'O3 the rest of H paid: 15.00/5.25 on the whole S$100: ' || pg_temp.amts('H'));
select pg_temp.repair('C', 'pa') as oc \gset
select pg_temp.check(:'oc' like 'ok:%' and pg_temp.amts('C') = '30.00/10.50' and not (substr(:'oc', 4)::jsonb ? 'rates_kept_now'),
  'O4 C (a row and rates) as before: 30.00/10.50: ' || pg_temp.amts('C'));
-- The safety net: a sale that keeps its kinds and no rates (as 551 v2 left them).
select pg_temp.save('mgr', 'pa', '{"no_affiliate_commission": true}') as pa_on2 \gset
select pg_temp.inv('L', 47, array['pa']), pg_temp.inv('LH', 48, array['pa']);
select pg_temp.pay('L'), pg_temp.pay('LH', 50);
delete from public.invoice_affiliate_rates where invoice_id in (pg_temp.fx('i:L'), pg_temp.fx('i:LH'));
select pg_temp.save('mgr', 'pa', '{"no_affiliate_commission": false}') as pa_off2 \gset
update public.app_settings set commission_tier1_own_rate = 20 where id = true;
select pg_temp.basis('L') as bl \gset
select pg_temp.check(:'bl' like 'ok:%' and (substr(:'bl', 4)::jsonb -> 'rates' ->> 'tier1_own') = '20'
                     and (substr(:'bl', 4)::jsonb -> 'rates_kept') = 'false'::jsonb and pg_temp.rates('L') = '-'
                     and (substr(:'bl', 4)::jsonb -> 'lines' -> 0 ->> 'kind') = 'no_commission',
  'O5 a sale keeping its kinds and no rates: the window shows the rates a correction keeps (the settings now, Tier 1 own 20) and rates_kept false: ' || left(:'bl', 200));
select pg_temp.repair_preview('L', 'pa') as pl \gset
select pg_temp.check(:'pl' like 'ok:%' and (substr(:'pl', 4)::jsonb -> 'after' ->> 'tier1') = '20.00' and pg_temp.rates('L') = '-'
                     and pg_temp.amts('L') = '0/0' and pg_temp.kept('L', 'pa') = 'no_commission',
  'O6 its preview: Tier 1 20.00 after, and nothing kept or changed: ' || left(:'pl', 160));
select pg_temp.repair('L', 'pa') as ol \gset
select pg_temp.check(:'ol' like 'ok:%' and (substr(:'ol', 4)::jsonb -> 'rates_kept_now') = 'true'::jsonb
                     and pg_temp.rates('L') = '20/4.5/35/35' and pg_temp.amts('L') = '20.00/7.00' and pg_temp.kept('L', 'pa') = 'own'
                     and (select count(*) from public.audit_logs a where a.record_id = pg_temp.fx('i:L') and a.action = 'invoice_commission_basis_corrected') = 1,
  'O7 the correction keeps its rates of then (rates_kept_now) and corrects: 20.00/7.00, one audit entry: ' || pg_temp.amts('L'));
select pg_temp.pay('LH', 10);
select pg_temp.check(pg_temp.rates('LH') = '20/4.5/35/35' and pg_temp.kept('LH', 'pa') = 'no_commission' and pg_temp.amts('LH') = '0/0',
  'O8 a part payment on such a sale keeps its rates (the settings of that day) and its kind stays: ' || pg_temp.rates('LH'));
update public.app_settings set commission_tier1_own_rate = 15 where id = true;
select pg_temp.as_('own', format('select public.correct_invoice_commission_basis(%L, %L::jsonb, null, %L, null)::text', pg_temp.fx('i:LONE'),
  '{"tier1_own": 14}', 'Testing 552')) as onone, pg_temp.basis('LONE') as blone \gset
select pg_temp.check(:'onone' = 'ERR P0001 This invoice has earned no affiliate commission yet, so it keeps no rates or line kinds to correct.'
                     and :'blone' like 'ok:%' and (substr(:'blone', 4)::jsonb -> 'rates') = 'null'::jsonb and not (substr(:'blone', 4)::jsonb ? 'rates_kept'),
  'O9 an invoice that keeps neither is refused in the same words, now true; the window shows no rates: ' || :'onone');

-- ═════ V L23 (b): a sale kept before 552, as 551 v2 left it (kinds, no rates) ═════
-- 552 is undone here (551 v2's functions), the sale is made and paid while switched on, the switch
-- goes off, the Owner's repair is refused (the audit's finding); then 552 goes in again (its file)
-- and the same repair keeps the rates of the repair moment and earns.
savepoint v0;
\set v_undone false
\set ON_ERROR_STOP off
\ir ../undo-552.sql
select true as v_undone \gset
\set ON_ERROR_STOP on
\if :v_undone
select pg_temp.save('mgr', 'pa', '{"no_affiliate_commission": true}') as pa_on3 \gset
select pg_temp.inv('V', 49, array['pa']);
select pg_temp.pay('V');
select pg_temp.save('mgr', 'pa', '{"no_affiliate_commission": false}') as pa_off3 \gset
select pg_temp.repair('V', 'pa') as v_before \gset
select pg_temp.check(pg_temp.kept('V', 'pa') = 'no_commission' and pg_temp.rates('V') = '-' and pg_temp.amts('V') = '0/0'
                     and :'v_before' = 'ERR P0001 This invoice has earned no affiliate commission yet, so it keeps no rates or line kinds to correct.',
  'V1 before 552 (551 v2): the sale keeps its kind and no rates, and the Owner''s repair is refused (the audit''s finding): ' || :'v_before');
\ir ../../../supabase/552_owner_repair_keeps_rates_and_leaderboard_needs_a_proven_login.sql
update public.app_settings set commission_tier1_own_rate = 18 where id = true;
select pg_temp.basis('V') as bv \gset
select pg_temp.repair('V', 'pa') as v_after \gset
select pg_temp.check(:'bv' like 'ok:%' and (substr(:'bv', 4)::jsonb -> 'rates_kept') = 'false'::jsonb
                     and :'v_after' like 'ok:%' and (substr(:'v_after', 4)::jsonb -> 'rates_kept_now') = 'true'::jsonb
                     and pg_temp.rates('V') = '18/4.5/35/35' and pg_temp.amts('V') = '18.00/6.30' and pg_temp.kept('V', 'pa') = 'own',
  'V2 after 552: the window offers it (rates_kept false), and the repair keeps the rates of the repair moment (the settings then: Tier 1 own 18 here) and earns: '
  || pg_temp.rates('V') || ' ' || pg_temp.amts('V'));
update public.app_settings set commission_tier1_own_rate = 15 where id = true;
\else
rollback to savepoint v0;
\endif
select pg_temp.check(:'v_undone', 'V0 552''s undo runs here, so a sale can be kept as 551 v2 kept it');

-- ═════ L L22: a login counts only when its link to the record is proven ═════
create function pg_temp.aff(key text, p_proven boolean) returns uuid language plpgsql as $$
declare c uuid := gen_random_uuid(); u uuid := gen_random_uuid(); s text := pg_temp.sfx();
begin
  insert into public.customers(id, full_name, first_name, last_name, phone, email, created_at)
  values (c, 'Testing 552 ' || key || ' ' || s, 'Testing', key, pg_temp.ph(200 + length(key) * 7 + case when p_proven then 0 else 3 end),
          't552-aff-' || lower(key) || '-' || s || '@example.invalid', case when p_proven then now() else now() - interval '30 days' end);
  insert into public.customer_affiliates(customer_id, status, activated_at, referral_code)
  values (c, 'active', now() - interval '90 days', upper('T552' || key || s));
  insert into auth.users(id, email, email_confirmed_at)
  values (u, case when p_proven then 't552-aff-' || lower(key) || '-' || s else 't552-stranger-' || lower(key) || '-' || s end || '@example.invalid', now());
  insert into public.affiliate_accounts(auth_user_id, customer_id, status, email_verified_at) values (u, c, 'claimed', now());
  set local session_replication_role = replica;
  insert into public.commissions(invoice_id, buyer_customer_id, referrer_customer_id, tier, line_amount, rate, commission_amount, status, invoice_paid_date)
  values (gen_random_uuid(), c, c, 'tier1', 5000, 15, 750, 'earned', public.sg_today());
  set local session_replication_role = origin;
  perform pg_temp.put('aff:' || key, c); perform pg_temp.put('u:' || key, u);
  return c;
end $$;
select pg_temp.aff('Own', true), pg_temp.aff('Stranger', false);
create temp table lb as select * from public.affiliate_leaderboard_rows(to_char(public.sg_today(), 'YYYY-MM'), null);
select pg_temp.check((select public.affiliate_login_link_proof(pg_temp.fx('u:Stranger'), pg_temp.fx('aff:Stranger'))) is null
                     and (select public.affiliate_login_link_proof(pg_temp.fx('u:Own'), pg_temp.fx('aff:Own'))) is not null,
  'L0 the fixture: the stranger''s login on the record is not proven, the own one is');
select pg_temp.check((select not has_login and not verified and not eligible and rank_commission_month is null and rank_commission_lifetime is null
                        from lb where customer_id = pg_temp.fx('aff:Stranger')),
  'L1 a record whose only login is a stranger''s (claimed, email verified, not proven) is not ranked and reads no portal login');
select pg_temp.check((select has_login and verified and eligible and rank_commission_month is not null and rank_commission_lifetime is not null
                        from lb where customer_id = pg_temp.fx('aff:Own')),
  'L2 the same with its own proven login is ranked');
select pg_temp.as_('own', 'select public.affiliate_leaderboard_staff()::text') as staff \gset
select pg_temp.check(:'staff' like 'ok:%'
                     and (select e ->> 'has_login' = 'false' and e ->> 'verified' = 'false'
                            from jsonb_array_elements(substr(:'staff', 4)::jsonb -> 'affiliates') e where e ->> 'customer_id' = pg_temp.fx('aff:Stranger')::text)
                     and (select string_agg(k, ',' order by k) from jsonb_object_keys((select e from jsonb_array_elements(substr(:'staff', 4)::jsonb -> 'affiliates') e
                            where e ->> 'customer_id' = pg_temp.fx('aff:Stranger')::text)) k)
                       = (select string_agg(k, ',' order by k) from jsonb_object_keys((select e from jsonb_array_elements(substr(:'staff', 4)::jsonb -> 'affiliates') e
                            where e ->> 'customer_id' = pg_temp.fx('aff:Own')::text)) k),
  'L3 the staff panel: the stranger''s record reads has_login false, verified false, with the same keys as any other');

-- ═════ R Rights and pins ═════
select pg_temp.check(not exists (
    select 1 from (values
      ('earn_invoice_commission(uuid)', 'postgres=X/postgres,service_role=X/postgres', '661cb32323f32b258f20f7f0998a6322'),
      ('sync_instalment_commissions(uuid,text,date,boolean,boolean)', 'postgres=X/postgres,service_role=X/postgres', 'ff77dfc873339d5e57e0415d725844ac'),
      ('invoice_commission_correction_apply(uuid,jsonb,jsonb,text)', 'postgres=X/postgres', 'e906c1fcba48cce6e6f8d78261bdb8f7'),
      ('invoice_commission_kept_basis(uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres', '1c8a30d33132f972753c834b6ae20e95'),
      ('affiliate_leaderboard_rows(text,uuid)', 'postgres=X/postgres,service_role=X/postgres', '761bbe811ba7599ceb96f18ee324ac19')) t(sig, acl, m)
    where md5(pg_get_functiondef(to_regprocedure('public.' || t.sig))) is distinct from t.m
       or (select coalesce(string_agg(x::text, ',' order by x::text), '') from pg_proc p, unnest(p.proacl) x
            where p.oid = to_regprocedure('public.' || t.sig)) is distinct from t.acl),
  'R1 the five functions keep their grants; 552''s AFTER md5s');
select pg_temp.check((select f from fp0) = case when :'mode' = 'install' then 'e24d9a807f9e1d5811e2ef1a75958908/1489' else '24d8db00a528b9e363869f348366f946/1489' end,
  'R2 the function fingerprint where this ran: ' || (select f from fp0));
select pg_temp.check(pg_temp.fp() = '24d8db00a528b9e363869f348366f946/1489', 'R3 the function fingerprint with 552: ' || pg_temp.fp());

\if :by_us
-- ═════ U The undo ═════
savepoint u0;
create or replace function public.invoice_commission_kept_basis(p_invoice_id uuid) returns jsonb language plpgsql stable security definer
  set search_path = public, pg_temp as $f$ begin return '{}'::jsonb; end $f$;
\set ON_ERROR_STOP off
\ir ../undo-552.sql
\set ON_ERROR_STOP on
rollback to savepoint u0;
select pg_temp.check(:'LAST_ERROR_MESSAGE' like 'undo 552: only part of 552 is there%', 'U0 the undo refuses when a function is not 552''s: ' || :'LAST_ERROR_MESSAGE');
savepoint u1;
\ir ../undo-552.sql
select pg_temp.check(pg_temp.fp() = 'e24d9a807f9e1d5811e2ef1a75958908/1489' and pg_temp.rates('A') = '15/4.5/35/35',
  'U1 the undo puts the five functions back (fingerprint e24d9a80.../1489); kept rates stay: ' || pg_temp.fp());
savepoint u2;
\set ON_ERROR_STOP off
\ir ../undo-552.sql
\set ON_ERROR_STOP on
rollback to savepoint u2;
select pg_temp.check(:'LAST_ERROR_MESSAGE' like 'undo 552: 552 is not in on this database%', 'U2 a second undo refuses: ' || :'LAST_ERROR_MESSAGE');
\ir ../../../supabase/552_owner_repair_keeps_rates_and_leaderboard_needs_a_proven_login.sql
select pg_temp.check(pg_temp.fp() = '24d8db00a528b9e363869f348366f946/1489', 'U3 552 after the undo makes the same again');
rollback to savepoint u1;
savepoint x1;
\set ON_ERROR_STOP off
\ir ../../../supabase/552_owner_repair_keeps_rates_and_leaderboard_needs_a_proven_login.sql
\set ON_ERROR_STOP on
rollback to savepoint x1;
select pg_temp.check(:'LAST_ERROR_MESSAGE' like '552 is already in on this database%', 'X1 552 a second time refuses: ' || :'LAST_ERROR_MESSAGE');
\else
\echo NOTE  B0, B1, U and X are skipped (552 was not installed by this file)
\endif

do $$ declare v_failed bigint; v_rows bigint; begin
  select case when is_called then last_value else 0 end into v_failed from pg_temp.failed_n_seq;
  select count(*) into v_rows from failed;
  if v_failed > 0 then raise exception '% check(s) failed. Still recorded: %. %', v_failed, coalesce((select string_agg(msg, E'\n' order by n) from failed), '(none)'), case when v_failed > v_rows then format('%s failure(s) were undone by a rollback to savepoint; see the FAIL lines printed above.', v_failed - v_rows) else '' end; end if;
  raise notice 'All 552 checks passed.';
end $$;
rollback;
