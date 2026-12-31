-- 572: a warehouse sends an invoice's goods once, "Fulfil from" is not for an exchange, a save touches its own payments only, and "None"
-- as the affiliate stays none (the audit's L28 to L31; the Owner, 25 Dec 2026: "Yes, build them").
--
--   A  The warehouse sends once (L28 b): the cases asked for by name. The first settlement; cancelled and reopened (W3, W4); a pair added by
--      Edit Invoice (L3, L1; refused where the warehouse has none: X3b, X4, X4b, X5); the three ways it still sends after a reopening (W7, Y3, Y6);
--      a payment put down and up (E4), taken off and on (E4e, E4x), the date of a wallet payment (E4w3); no entry where nothing moves (WT4,
--      WT5, WTF).
--   B  The other cases of the design of 6 Nov 2026, all 188 with those of A, and what they were before 572.
--   C  "Fulfil from" on the invoice of an exchange (L28 a): refused in words, "this store's stock" accepted; should one have a warehouse,
--      nothing comes from there.
--   D  A payment corrected, split or removed belongs to the invoice being saved (L29). Its own payments as before.
--   E  "None" on an exchange stays none (L30): the three ways, and the controls. Part-paid too, and with somebody above the affiliate (tier 2).
--   F  "None" on an unpaid invoice (L31). Who may choose, as before.
--   G  Nobody signed in can write, change or remove what the warehouse sent.
--   K  572 goes in once, refuses functions, rights and a trigger it does not know and a warehouse already in use, and its undo brings 570's
--      five functions back; after 572 was used, it sets "Fulfil from" back where the warehouse has sent.
--
-- Goods are socks at S$40 and gloves at S$40 (A, B), and a chair at S$60 (C to E). Disposable local database only; everything is rolled back.
-- Every name is invented, emails are @example.com and phones are ACMA's fictional mobile range. 572 is installed when it is not in yet;
-- with -v nomig=1 it is not, and A to F show what was wrong (and that each case of A and B was as written under "before").
--   psql -X -f scripts/invoices/tests/warehouse-once-own-payments-none-572.sql
\set ON_ERROR_STOP on
select current_database() = 'postgres' as on_hosted \gset
\if :on_hosted
do $$ begin raise exception 'not run: a database named postgres may be a hosted project''s'; end $$;
\endif
\o /dev/null
begin;
set local statement_timeout = '120s';
select position('572' in pg_get_functiondef('public.trg_fulfil_from_warehouse()'::regprocedure)) = 0 as need_572 \gset
\if :{?nomig}
\else
\if :need_572
\ir ../../../supabase/572_warehouse_sends_once_own_payments_none_stays_none.sql
\endif
\endif
set local lock_timeout = '10s';
select position('572' in pg_get_functiondef('public.trg_fulfil_from_warehouse()'::regprocedure)) > 0 as with_572 \gset

create temp sequence checks;
create temp table failed(n serial, msg text);
create function pg_temp.check(ok boolean, msg text) returns void language plpgsql as
$$begin perform nextval('pg_temp.checks'); if ok is distinct from true then insert into failed(msg) values (msg); raise notice 'FAIL  %', msg; else raise notice 'PASS  %', msg; end if; end$$;
create temp table fx(k text primary key, v uuid);
create function pg_temp.fx(key text) returns uuid language sql as $$ select v from fx where k = key $$;
create function pg_temp.putx(key text, val uuid) returns uuid language sql as $$ insert into fx values (key, val) on conflict (k) do update set v = excluded.v returning v $$;
create function pg_temp.as_user(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', coalesce(p, pg_temp.fx('own')), 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', coalesce(p, pg_temp.fx('own'))::text, true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);
end $$;
-- What waits for a commit, done now (the whole test is one transaction).
create function pg_temp.commits() returns void language plpgsql as $$
begin
  set constraints public.credit_given_back_follows, public.exchange_creates_invoice, public.stock_return_exchange_hold immediate;
  set constraints public.credit_given_back_follows, public.exchange_creates_invoice, public.stock_return_exchange_hold deferred;
end $$;

-- ── An invented shop ──────────────────────────────────────────────────────────────────────────────────────────────────
do $$
declare u uuid; v uuid; g uuid; a uuid; b uuid; x record; st uuid; st2 uuid;
begin
  insert into app_settings default values on conflict do nothing;
  for x in select * from (values ('own', 'X572 Owner', 'owner'), ('man', 'X572 Manager', 'manager'), ('s1', 'X572 Staff', 'staff'), ('stock', 'X572 Stock', 'inventory_manager'), ('adm', 'X572 Admin', 'admin')) y(k, n, r) loop
    insert into auth.users(id, email) values (gen_random_uuid(), 'x572-' || x.k || '@example.com') returning id into u;
    insert into profiles(id, full_name, email, role) values (u, x.n, 'x572-' || x.k || '@example.com', x.r::user_role);
    perform pg_temp.putx(x.k, u);
  end loop;
  perform pg_temp.as_user(null);
  insert into stores(name, code, country_code) values ('X572 Store', 'X572', 'SG') returning id into st; perform pg_temp.putx('st', st);
  insert into stores(name, code, country_code) values ('X572 Other Store', 'X572O', 'SG') returning id into st2; perform pg_temp.putx('st2', st2);
  insert into user_store_assignments(user_id, store_id) select pg_temp.fx(k), st from unnest(array['man', 's1', 'stock']) k;
  insert into warehouses(name, code) values ('X572 Warehouse', 'X572W') returning id into v; perform pg_temp.putx('wh', v);
  insert into warehouses(name, code) values ('X572 Second Warehouse', 'X572V') returning id into v; perform pg_temp.putx('wh2', v);
  insert into payment_methods(name, is_active) values ('X572 Cash', true) returning id into v; perform pg_temp.putx('cash', v);
  perform pg_temp.putx('wallet', (select id from payment_methods where name = 'Redeem Products — Credit Package Paid' and is_wallet_credit and deleted_at is null));
  -- pr, a pair of socks at S$40; gl, gloves at S$40; ch, a chair at S$60
  for x in select * from (values ('pr', 'X572 Socks', 40), ('gl', 'X572 Gloves', 40), ('ch', 'X572 Chair', 60)) y(k, n, p) loop
    insert into products(name, sku, product_type) values (x.n, 'X572-' || x.k, 'own') returning id into v; perform pg_temp.putx(x.k, v);
    insert into store_inventory(store_id, product_id, current_qty) values (st, v, 1000), (st2, v, 1000);
    insert into warehouse_inventory(warehouse_id, product_id, current_qty) values (pg_temp.fx('wh'), v, 1000), (pg_temp.fx('wh2'), v, 1000);
    perform set_product_prices(s, v, x.p, x.p, 'available') from unnest(array[st, st2]) s;
  end loop;
  -- sv, a visit at S$50: a service, which holds no stock anywhere
  insert into products(name, sku, product_type) values ('X572 Visit', 'X572-sv', 'no_commission') returning id into v; perform pg_temp.putx('sv', v);
  perform set_product_prices(s, v, 50, 50, 'available') from unnest(array[st, st2]) s;
  -- prm, a S$70 promotion of two pairs of socks; bx, a S$50 blind box: socks and gloves, or two pairs of gloves
  insert into promotions(name, code, fixed_price) values ('X572 Two Socks', 'X572-2S', 70) returning id into v; perform pg_temp.putx('prm', v);
  insert into promotion_items(promotion_id, item_type, product_id, quantity) values (v, 'product', pg_temp.fx('pr'), 2);
  perform set_promotion_prices(v, st, 70, 70, true);
  insert into promotions(name, code) values ('X572 Prize One', 'X572-P1') returning id into a; perform pg_temp.putx('prize', a);
  insert into promotions(name, code) values ('X572 Prize Two', 'X572-P2') returning id into b;
  insert into promotion_items(promotion_id, item_type, product_id, quantity) values (a, 'product', pg_temp.fx('pr'), 1), (a, 'product', pg_temp.fx('gl'), 1), (b, 'product', pg_temp.fx('gl'), 2);
  insert into promotions(name, code) values ('X572 Blind Box', 'X572-BX') returning id into v; perform pg_temp.putx('bx', v);
  insert into promotion_choice_groups(promotion_id, label, item_kind, choose_qty) values (v, 'Choose your prize', 'promotion', 1) returning id into g; perform pg_temp.putx('bxg', g);
  insert into promotion_choice_options(group_id, child_promotion_id) values (g, a), (g, b);
  perform set_promotion_prices(v, st, 50, 50, true);
  -- v, vouchers at S$30; th, sessions at S$20; cp, a S$100 Credit Package whose paid credit buys products too
  insert into vouchers(name, code, voucher_kind, qty_type, selling_price, is_active) values ('X572 Voucher', 'X572-V', 'normal', 'unlimited', 30, true) returning id into v; perform pg_temp.putx('v', v);
  insert into voucher_store_prices(voucher_id, store_id, selling_price, available_at_store) values (v, st, 30, true), (v, st2, 30, true);
  perform pg_temp.putx('th', (upsert_therapy_service(null, 'X572-TH', 'X572 Session', 20, 30, 'per_hours', 1, 5, null, true, null) ->> 'id')::uuid);
  perform set_therapy_service_store(pg_temp.fx('th'), st, true, null);
  insert into credit_packages(name, customer_price, paid_credit_amount, bonus_enabled, allow_product, allow_therapy) values ('X572 Package', 100, 100, false, true, true) returning id into v; perform pg_temp.putx('cp', v);
  insert into credit_package_stores(package_id, store_id) values (v, st), (v, st2);
  perform set_credit_package_spending_rules(v, array['therapy_session', 'own_product'], array['own_product', 'third_party_product'], 'X572 products too');
end $$;
create temp sequence phones;
create function pg_temp.customer(p_name text) returns uuid language sql as
$$ insert into customers(full_name, phone) values ('X572 ' || p_name, '+61491570' || lpad((nextval('pg_temp.phones') % 1000)::text, 3, '0')) returning id $$;

-- ── The steps of a case, each as the app makes it ─────────────────────────────────────────────────────────────────────
--   order k,k      the invoice form, nothing paid: pr a pair of socks (pr2 two), gl gloves, prm the promotion, bx the blind box, v two
--                  vouchers, th three sessions, cp the Credit Package, sv a visit, which is a service
--   wh | wh2 | nowh   "Fulfil from" the warehouse, the second warehouse, the store
--   pay [n]        Record Payment of n, or of what is owed        credit, wallet   a Credit Package bought; what is owed paid with it
--   fix n          Correct payment: the last one n more (or less)  date n           the last one n days earlier
--   split a b      the last payment made two                       unpay            the last payment removed
--   edfix n, edunpay   the same two inside Edit Invoice
--   cancel, reopen     money n   "Record refund paid" of n with no line
--   back k n [how] [u]   a refund by line: n of the line of k, its units (or u of them) back good, damaged, or kept by the customer
--   refund [how], gcancel how   the guided Refund in full, and Cancel, asked for and approved, with "Record refund paid"
--   qty n, price p n   Edit Invoice: the socks' line n units, at p each      addgl, dropgl, swapgl   gloves added, taken off, for the socks
--   glqty n        Edit Invoice: the gloves' line n units
--   unpack n p, pack n p   Edit Invoice: the promotion or blind box made into lines, n pairs in all at p each; n pairs of the line at p, the rest the promotion
--   unpack n p m   the same, and in that save S$m go from the larger payment to the other
--   move           Edit Invoice: the other store                   note             Edit Invoice: a note alone
--   foc            free of charge, and confirmed                   makefoc [n], unfoc   Edit Invoice: made free of charge, and charged again
--   giftpr         Edit Invoice: all of it free of charge, and a pair of socks added, free as well
--   chargepr       Edit Invoice: the visit charged at S$10, and a pair of socks added at S$40
--   exch           exchanged for gloves of the same price          hand             handed over before full payment
--   ret [how]      Record items returned                           toship n         n pairs of socks moved from the store to the warehouse
--   oldrefund, reject   the older refund request, and an Owner saying no
--   hour           an hour goes by for what the invoice took so far, and for what came back
--   old            a send from before 572 is in the history: an entry that does not say what was sent
--   force          a warehouse on the invoice past the app
--   setw n, sets n     the warehouse, the store, has n pairs of socks
-- A refused step ends the case; "!" before a step: it is refused, and the case goes on.
create function pg_temp.kinds(p text) returns jsonb language sql as $$
  select jsonb_agg(case
      when k ~ '^(pr|gl|ch|sv)[2-9]?$' then jsonb_build_object('kind', 'product', 'product_id', pg_temp.fx(left(k, 2)), 'quantity', coalesce(nullif(substr(k, 3), ''), '1')::int)
      when k = 'prm' then jsonb_build_object('kind', 'promotion', 'promotion_id', pg_temp.fx('prm'), 'quantity', 1)
      when k = 'bx' then jsonb_build_object('kind', 'promotion', 'promotion_id', pg_temp.fx('bx'), 'quantity', 1, 'selections', jsonb_build_array(jsonb_build_object('group_id', pg_temp.fx('bxg'), 'options', jsonb_build_array(
        jsonb_build_object('product_id', null, 'voucher_id', null, 'therapy_package_id', null, 'credit_package_id', null, 'child_promotion_id', pg_temp.fx('prize'), 'quantity', 1)))))
      when k = 'v' then jsonb_build_object('kind', 'voucher', 'voucher_id', pg_temp.fx('v'), 'quantity', 2)
      when k = 'th' then jsonb_build_object('kind', 'therapy', 'therapy_service_id', pg_temp.fx('th'), 'quantity', 3)
      when k = 'cp' then jsonb_build_object('kind', 'credit_package', 'credit_package_id', pg_temp.fx('cp'), 'quantity', 1) end order by n)
    from unnest(string_to_array(p, ',')) with ordinality u(k, n) $$;
create function pg_temp.owed(p uuid) returns numeric language sql as $$ select (invoice_financial_position(p)->>'outstanding')::numeric $$;
-- The payment a correction takes: the last one (all have one time here: the one most is left of, so not one that was refunded).
create function pg_temp.lastpay(p uuid) returns invoice_payments language sql as $$
  select q from invoice_payments q where q.invoice_id = p and q.entry_kind in ('receipt', 'correction_replacement')
     and not exists (select 1 from invoice_payments r where r.corrects_payment_id = q.id and r.entry_kind = 'correction_reversal') order by invoice_payment_remaining(q.id) desc, q.id limit 1 $$;
-- The line of k, and the payments that still hold n, as the Refund window sends them.
create function pg_temp.line(p uuid, k text) returns uuid language sql as $$
  select id from invoice_items where invoice_id = p and pg_temp.fx(k) in (product_id, voucher_id, therapy_service_id, credit_package_id) order by id limit 1 $$;
create function pg_temp.sources(p uuid, n numeric) returns jsonb language plpgsql as $$
declare s jsonb := '[]'; r record; begin
  for r in select id, invoice_payment_remaining(id) as rem from invoice_payments where invoice_id = p and entry_kind in ('receipt', 'correction_replacement') and invoice_payment_remaining(id) > 0 order by created_at, id loop
    exit when n <= 0; s := s || jsonb_build_object('payment_id', r.id, 'amount', least(r.rem, n)); n := n - least(r.rem, n); end loop;
  return s; end $$;
create function pg_temp.answer(p_movement text, how text, n int) returns jsonb language sql as $$
  select jsonb_build_object('movement_id', p_movement, 'sellable_quantity', case how when 'good' then n else 0 end, 'damaged_quantity', case how when 'damaged' then n else 0 end, 'not_returned_quantity', case how when 'kept' then n else 0 end) $$;
-- Edit Invoice, as the page sends it: the lines (some of their fields changed) and the header (some more in it).
create function pg_temp.lines(p uuid) returns jsonb language sql as $$
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('invoice_item_id', id, 'kind', line_kind, 'credit_package_id', credit_package_id, 'voucher_id', voucher_id, 'therapy_service_id', therapy_service_id, 'product_id', product_id,
    'promotion_id', promotion_id, 'quantity', quantity, 'unit_price', unit_price)) order by id) from invoice_items where invoice_id = p $$;
create function pg_temp.edit(p uuid, p_lines jsonb, p_header jsonb default '{}') returns void language sql as $$
  select correct_invoice(id, p_lines, jsonb_build_object('expected_edit_count', edit_count, 'customer_id', customer_id, 'store_id', store_id) || p_header, 'X572 a correction', gen_random_uuid()) from invoices where id = p $$;

create temp table base(place text, item text, qty int, primary key (place, item));  -- what a place has at the start of a case
create function pg_temp.has(p_place text, p_item text) returns int language sql as $$
  select coalesce((select current_qty from store_inventory where store_id = pg_temp.fx(p_place) and product_id = pg_temp.fx(p_item)), (select current_qty from warehouse_inventory where warehouse_id = pg_temp.fx(p_place) and product_id = pg_temp.fx(p_item))) $$;
create function pg_temp.put(p_place text, n int) returns void language plpgsql as $$ begin  -- n pairs of socks there, not counted as moved by the app
  update base set qty = qty + n - pg_temp.has(p_place, 'pr') where place = p_place and item = 'pr';
  update store_inventory set current_qty = n where store_id = pg_temp.fx(p_place) and product_id = pg_temp.fx('pr');
  update warehouse_inventory set current_qty = n where warehouse_id = pg_temp.fx(p_place) and product_id = pg_temp.fx('pr'); end $$;
create function pg_temp.step(p_st text) returns text language plpgsql as $$
declare w text[] := regexp_split_to_array(p_st, '\s+'); inv uuid := pg_temp.fx('inv'); st uuid := pg_temp.fx('st'); wh uuid := pg_temp.fx('wh'); pr uuid := pg_temp.fx('pr');
  p invoice_payments; r jsonb; pl jsonb; x uuid; n int := 0; v_id uuid := gen_random_uuid(); why text := 'X572 ' || p_st;
begin
  p := pg_temp.lastpay(inv);
  case w[1]
  when 'order' then perform pg_temp.putx('inv', create_invoice_with_details(st, pg_temp.fx('cust'), pg_temp.kinds(w[2]), jsonb_build_object('business_date', sg_today()::text)));
  when 'wh', 'wh2' then perform set_invoice_fulfilment_warehouse(inv, pg_temp.fx(w[1]));
  when 'nowh' then perform set_invoice_fulfilment_warehouse(inv, null);
  when 'pay' then perform record_invoice_payment(inv, jsonb_build_array(jsonb_build_object('payment_method_id', pg_temp.fx('cash'), 'amount', coalesce(w[2]::numeric, pg_temp.owed(inv)))), v_id)
                    where coalesce(w[2]::numeric, pg_temp.owed(inv)) > 0;
  when 'credit' then
    x := create_invoice_with_details(st, pg_temp.fx('cust'), pg_temp.kinds('cp'), jsonb_build_object('business_date', sg_today()::text));
    perform record_invoice_payment(x, jsonb_build_array(jsonb_build_object('payment_method_id', pg_temp.fx('cash'), 'amount', 100)), v_id);
  when 'wallet' then perform record_invoice_payment(inv, jsonb_build_array(jsonb_build_object('payment_method_id', pg_temp.fx('wallet'), 'amount', pg_temp.owed(inv))), v_id);
  when 'fix' then perform correct_invoice_payment(p.id, p.amount + w[2]::numeric, sg_today(), p.payment_method_id, why, v_id);
  when 'date' then perform correct_invoice_payment(p.id, p.amount, sg_today() - w[2]::int, p.payment_method_id, why, v_id);
  when 'split' then perform split_invoice_payment(p.id, (select jsonb_agg(jsonb_build_object('amount', a::numeric, 'date', sg_today()::text, 'payment_method_id', p.payment_method_id)) from unnest(w[2:3]) a), why, v_id);
  when 'unpay' then perform remove_invoice_payment(p.id, why, v_id);
  when 'edfix' then perform pg_temp.edit(inv, pg_temp.lines(inv), jsonb_build_object('payment_corrections', jsonb_build_array(jsonb_build_object('payment_id', p.id, 'amount', p.amount + w[2]::numeric, 'date', sg_today()::text, 'payment_method_id', p.payment_method_id))));
  when 'edunpay' then perform pg_temp.edit(inv, pg_temp.lines(inv), jsonb_build_object('payment_removals', jsonb_build_array(p.id)));
  when 'cancel' then perform cancel_invoice_recorded(inv, why, v_id);
  when 'reopen' then perform reopen_invoice(inv, why, v_id);
  when 'money' then perform refund_invoice_recorded(inv, jsonb_build_array(jsonb_build_object('amount', w[2]::numeric)), pg_temp.sources(inv, w[2]::numeric), '[]', why, v_id);
  when 'back' then
    x := pg_temp.line(inv, w[2]); r := invoice_refund_options_before_sessions(inv);
    perform refund_invoice_recorded(inv, jsonb_build_array(jsonb_build_object('invoice_item_id', x, 'amount', w[3]::numeric) || coalesce(
        (select jsonb_build_object('benefits', jsonb_build_array(jsonb_build_object('benefit_id', b->>'id', 'amount', w[3]::numeric))) from jsonb_array_elements(r->'benefits') b
          where b->>'invoice_item_id' = x::text and b->>'benefit_kind' in ('paid', 'voucher') and (b->>'max_refund')::numeric > 0 limit 1), '{}')),
      pg_temp.sources(inv, w[3]::numeric),
      (select coalesce(jsonb_agg(pg_temp.answer(s->>'movement_id', coalesce(w[4], 'good'), least(coalesce(w[5]::int, 1000), (s->>'quantity')::int - (s->>'resolved_quantity')::int))), '[]')
         from jsonb_array_elements(r->'stock') s join stock_movements m on m.id = (s->>'movement_id')::uuid and m.product_id = pg_temp.fx(w[2]) where (s->>'quantity')::int > (s->>'resolved_quantity')::int), why, v_id);
  when 'refund', 'gcancel' then
    r := request_invoice_action_v2(inv, case w[1] when 'refund' then 'refund_full' else 'cancel' end, '[]', why, null, v_id); x := (r->>'request_id')::uuid;
    loop  -- approved as its plan reads then; again while it says the plan has changed
      n := n + 1; pl := invoice_action_plan(inv, case w[1] when 'refund' then 'refund_full' else 'cancel' end, '[]');
      r := resolve_invoice_action_v2(x, true, why, pl->>'plan_hash',
        (select coalesce(jsonb_agg(jsonb_build_object('code', o->>'code', 'reason', 'X572 all right') || case when (o->>'amount_required')::boolean then jsonb_build_object('amount', (o->>'default_amount')::numeric) else '{}' end), '[]') from jsonb_array_elements(coalesce(pl->'overrides_required', '[]')) o),
        case when w[2] is not null then (select coalesce(jsonb_agg(pg_temp.answer(s->>'movement_id', w[2], (s->>'outstanding')::int)), '[]') from jsonb_array_elements(coalesce(pl->'stock', '[]')) s where (s->>'outstanding')::int > 0) end, true);
      exit when coalesce(r->>'status', '') <> 'pending' or w[2] is null or n = 10;
    end loop;
  when 'qty', 'price' then
    perform pg_temp.edit(inv, (select jsonb_agg(case when l->>'product_id' = pr::text then l || jsonb_build_object('quantity', w[cardinality(w)]::int) || case w[1] when 'price' then jsonb_build_object('unit_price', w[2]::numeric) else '{}' end else l end order by o)
      from jsonb_array_elements(pg_temp.lines(inv)) with ordinality e(l, o)));
  when 'addgl' then perform pg_temp.edit(inv, pg_temp.lines(inv) || pg_temp.kinds('gl'));
  when 'glqty' then perform pg_temp.edit(inv, (select jsonb_agg(case when l->>'product_id' = pg_temp.fx('gl')::text then l || jsonb_build_object('quantity', w[2]::int) else l end order by o) from jsonb_array_elements(pg_temp.lines(inv)) with ordinality e(l, o)));
  when 'dropgl' then perform pg_temp.edit(inv, (select jsonb_agg(l) from jsonb_array_elements(pg_temp.lines(inv)) l where l->>'product_id' is distinct from pg_temp.fx('gl')::text));
  when 'swapgl' then perform pg_temp.edit(inv, pg_temp.kinds('gl'));
  when 'unpack' then perform pg_temp.edit(inv, (select jsonb_agg(l || case when l->>'product_id' = pr::text then jsonb_build_object('quantity', w[2]::int, 'unit_price', w[3]::numeric) else '{}' end order by o)
      from jsonb_array_elements(pg_temp.lines(inv)) with ordinality e(l, o) where l->>'promotion_id' is null) || case when pg_temp.lines(inv)::text like '%' || pg_temp.fx('bx') || '%' then pg_temp.kinds('gl') else '[]' end,
      case when w[4] is null then '{}' else (select jsonb_build_object('payment_corrections', jsonb_agg(jsonb_build_object('payment_id', q.id, 'amount', q.amount + case q.o when 1 then -1 else 1 end * w[4]::numeric,
          'date', sg_today()::text, 'payment_method_id', q.payment_method_id) order by q.o))
        from (select y.*, row_number() over (order by y.amount desc) as o from invoice_payments y where y.invoice_id = inv and y.entry_kind = 'receipt') q) end);
  when 'pack' then perform pg_temp.edit(inv, (select jsonb_agg(l || jsonb_build_object('quantity', w[2]::int, 'unit_price', w[3]::numeric)) from jsonb_array_elements(pg_temp.lines(inv)) l) || pg_temp.kinds('prm'));
  when 'move' then perform pg_temp.edit(inv, pg_temp.lines(inv), jsonb_build_object('store_id', pg_temp.fx('st2')));
  when 'note' then perform pg_temp.edit(inv, pg_temp.lines(inv), jsonb_build_object('notes', 'X572 a note'));
  when 'foc' then perform apply_line_foc(pg_temp.line(inv, 'pr'), null, null, 'X572 a gift'); perform confirm_foc_invoice(inv, 'X572 confirmed');
  when 'makefoc', 'unfoc' then
    perform pg_temp.edit(inv, (select jsonb_agg(jsonb_build_object('invoice_item_id', id, 'kind', line_kind, 'product_id', product_id, 'quantity', q, 'unit_price', coalesce(foc_original_unit_price, unit_price), 'foc_quantity', case w[1] when 'unfoc' then 0 else q end)
      || case w[1] when 'unfoc' then '{}' else '{"foc_reason": "X572 a gift"}'::jsonb end order by id) from (select i.*, coalesce(w[2]::int, i.quantity) as q from invoice_items i where invoice_id = inv) i));
  when 'giftpr' then
    perform pg_temp.edit(inv, (select jsonb_agg(jsonb_build_object('invoice_item_id', id, 'kind', line_kind, 'product_id', product_id, 'quantity', quantity, 'unit_price', unit_price, 'foc_quantity', quantity, 'foc_reason', 'X572 a gift') order by id)
      from invoice_items where invoice_id = inv) || jsonb_build_array((pg_temp.kinds('pr')->0) || '{"foc_quantity": 1, "foc_reason": "X572 a gift"}'::jsonb));
  when 'chargepr' then perform pg_temp.edit(inv, (select jsonb_agg(l || '{"unit_price": 10, "foc_quantity": 0}'::jsonb) from jsonb_array_elements(pg_temp.lines(inv)) l) || pg_temp.kinds('pr'));
  when 'exch' then
    perform create_exchange_with_details('items', jsonb_build_object('original_invoice_id', inv, 'processing_store_id', st, 'reason', why, 'served_by', jsonb_build_array(pg_temp.fx('s1')), 'raised_by', pg_temp.fx('s1'),
      'returned', jsonb_build_array(jsonb_build_object('invoice_item_id', pg_temp.line(inv, 'pr'), 'quantity', 1)), 'replacement', jsonb_build_array(jsonb_build_object('product_id', pg_temp.fx('gl'), 'quantity', 1)), 'payments', '[]'::jsonb));
  when 'hand' then perform record_invoice_handover(inv, jsonb_build_object('items', jsonb_build_array(jsonb_build_object('product_id', pr, 'qty', 1))), v_id);
  when 'ret' then perform record_invoice_goods_return(inv, (select jsonb_agg(jsonb_build_object('product_id', g.product_id, coalesce(w[2], 'good'), g.quantity)) from invoice_goods_out(inv) g), why, v_id);
  when 'toship' then
    x := (create_transfer_request('store_to_warehouse', 'store', st, 'warehouse', wh, jsonb_build_array(jsonb_build_object('product_id', pr, 'quantity', w[2]::int)), why)->>'id')::uuid;
    perform review_and_dispatch_transfer(x, (select jsonb_agg(jsonb_build_object('line_id', id, 'kind', 'product', 'product_id', pr, 'approved_quantity', w[2]::int, 'sources', jsonb_build_array(jsonb_build_object('source_type', 'store', 'source_id', st, 'quantity', w[2]::int))))
      from transfer_request_lines where transfer_request_id = x), 'approved');
    perform receive_transfer(x, null, 'arrived', true);
  when 'oldrefund' then perform pg_temp.putx('req', request_invoice_action(inv, 'invoice_refund', true, why));
  when 'reject' then perform resolve_invoice_action_v2(pg_temp.fx('req'), false, why, null, '[]', null, false);
  when 'force' then update invoices set fulfil_warehouse_id = wh where id = inv;
  when 'old' then perform write_audit_ex('invoices', inv, 'invoice_fulfilled_from_warehouse', null, jsonb_build_object('warehouse', wh), 'inventory', null, st);
  when 'hour' then update stock_movements set created_at = created_at - interval '1 hour' where invoice_id = inv; update invoice_stock_dispositions set created_at = created_at - interval '1 hour' where invoice_id = inv;
  when 'setw' then perform pg_temp.put('wh', w[2]::int);
  when 'sets' then perform pg_temp.put('st', w[2]::int);
  end case;
  perform pg_temp.commits();
  return null;
exception when others then
  return p_st || ': ' || regexp_replace(regexp_replace(sqlerrm, 'INV-[0-9-]+', 'INV'), 'EX-[0-9]+-[0-9a-f]+', 'EX');
end $$;

-- The guided Refund in full with less money than the lines are worth refunds them in the order its plan lists them, which nothing fixes.
-- Here (in this test alone) the lines of one kind come first: the products, or the kind a case names.
do $$ declare d text := pg_get_functiondef('public.invoice_refund_options_before_sessions(uuid)'::regprocedure); a constant text := '=it.id::text),0)))),''[]'')'; begin
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception 'the plan''s lines are not read as this test knows them'; end if;
  execute replace(d, a, '=it.id::text),0))) order by case when it.line_kind::text = current_setting(''x572.first'') then 0 else 1 end, it.id),''[]'')'); end $$;
set local x572.first = 'product';

-- What the warehouse sent for the invoice: its entries in the history, and the units of k they say went out from there.
create function pg_temp.sends(p uuid) returns bigint language sql as $$ select count(*) from audit_logs where table_name = 'invoices' and record_id = p and action = 'invoice_fulfilled_from_warehouse' $$;
create function pg_temp.sent(p uuid, p_place text, k text) returns bigint language sql as $$
  select coalesce(sum((e->>'quantity')::int), 0) from audit_logs a, jsonb_array_elements(a.new_data->'sent') e
   where a.table_name = 'invoices' and a.record_id = p and a.action = 'invoice_fulfilled_from_warehouse' and a.new_data->>'warehouse' = pg_temp.fx(p_place)::text and e->>'product_id' = pg_temp.fx(k)::text $$;
create function pg_temp.moved(p_place text, k text) returns int language sql as $$ select pg_temp.has(p_place, k) - qty from base where place = p_place and item = k $$;
-- What a case ends with: the pairs of socks the warehouse (W) and the store (S) have more or less than before it, then the second warehouse
-- (V), the other store (O) and the gloves where any moved, how many sends the history has, the status where it is not paid, and the refusal.
-- In the Owner's figures, warehouse 100 and store 50 at the start: "W-1 S0" is 99 and 50, "W-2 S0" is 98 and 50, "W-1 S-1" is 99 and 49.
create function pg_temp.play(p_steps text) returns text language plpgsql as $$
declare st text; said text; inv uuid; begin
  update store_inventory set current_qty = 1000 where store_id in (pg_temp.fx('st'), pg_temp.fx('st2'));
  update warehouse_inventory set current_qty = 1000 where warehouse_id in (pg_temp.fx('wh'), pg_temp.fx('wh2'));
  delete from base; insert into base select p, i, 1000 from unnest(array['wh', 'wh2', 'st', 'st2']) p, unnest(array['pr', 'gl']) i;
  delete from fx where k in ('inv', 'req'); perform pg_temp.putx('cust', pg_temp.customer('Buyer'));
  foreach st in array string_to_array(p_steps, '; ') loop
    said := pg_temp.step(ltrim(st, '!'));
    if left(st, 1) = '!' then
      if said is null then return 'not refused: ' || st; end if; said := null;
    end if;
    exit when said is not null;
  end loop;
  inv := pg_temp.fx('inv');
  return 'W' || pg_temp.moved('wh', 'pr') || ' S' || pg_temp.moved('st', 'pr') || coalesce(' V' || nullif(pg_temp.moved('wh2', 'pr'), 0), '') || coalesce(' O' || nullif(pg_temp.moved('st2', 'pr'), 0), '')
    || case when pg_temp.moved('wh', 'gl') <> 0 or pg_temp.moved('st', 'gl') <> 0 then ' gloves W' || pg_temp.moved('wh', 'gl') || ' S' || pg_temp.moved('st', 'gl') else '' end
    || ', ' || pg_temp.sends(inv) || case pg_temp.sends(inv) when 1 then ' send' else ' sends' end
    || (select case when status = 'paid' then '' else ', ' || status end from invoices where id = inv) || coalesce(' | ' || said, '');
end $$;

-- ═════ A, B  The warehouse sends once (L28 b) ═════
-- A case's name (those of 481's test and of the design of 6 Nov), the kind of line its guided plan has first where that matters, its steps,
-- what it ends with, what it ended with before 572 where that was something else, and in words. A refusal is written to its "…".
create temp table cases(n serial primary key, k text, first text, steps text, after text, before text, note text);
--  A  The cases asked for by name
insert into cases(k, first, steps, after, before, note) values
  ('W1c', null, 'order pr; wh; pay 40', 'W-1 S0, 1 send', null, 'the first settlement: the warehouse sends once'),
  ('W1', null, 'order pr,v; pay 50; wh; pay', 'W-1 S0, 1 send', null, 'part of it paid first, then the rest: sent once'),
  ('L1b', null, 'order pr; pay 40', 'W0 S-1, 0 sends', null, 'no warehouse chosen: the store gives them'),
  ('W3', null, 'order pr,v; pay 50; wh; pay; cancel; reopen', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'cancelled and reopened, which settles it at once: the store gives them'),
  ('W4', null, 'order pr,v; pay 50; wh; pay; cancel; back pr 40; reopen; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'cancelled, the socks refunded, reopened and paid: the store gives them'),
  ('L3', null, 'order pr; wh; pay 40; price 20 2', 'W-2 S0, 2 sends', 'W-1 S-1, 1 send', 'a pair added by Edit Invoice and the invoice stays paid: that pair goes from the warehouse at once'),
  ('L1', null, 'order pr; wh; pay 40; qty 2; pay', 'W-2 S0, 2 sends', 'W-3 S1, 2 sends', 'a pair added and more is owed: that pair goes from the warehouse at full payment'),
  ('L1h', null, 'order pr; wh; pay 40; qty 2; hour; pay', 'W-2 S0, 2 sends', 'W-3 S1, 2 sends', 'the same, paid an hour after the store gave the pair'),
  ('X3b', null, 'setw 1; order pr; wh; pay 40; price 20 2', 'W-1 S0, 1 send | price 20 2: Warehouse stock ran out for "X572 Socks" (need 1, have 0). This invoice is settled and fulfilled from that warehouse: add stock to the warehouse first, then save this correction again.', 'W-1 S-1, 1 send', 'a pair added, still paid, and the warehouse has none: refused'),
  ('X4', null, 'setw 1; order pr; wh; pay 40; qty 2; pay', 'W-1 S-1, 1 send, partially_paid | pay: Warehouse stock ran out for "X572 Socks" (need 1, have 0)', 'W-1 S-1, 1 send, partially_paid | pay: Warehouse stock ran out for "X572 Socks" (need 2, have 0)', 'a pair added, more owed, and the warehouse has none: the payment is refused'),
  ('X4b', null, 'setw 1; order pr; wh; pay 40; qty 2; !pay; setw 1; pay', 'W-2 S0, 2 sends', 'W-1 S-1, 1 send, partially_paid | pay: Warehouse stock ran out for "X572 Socks" (need 2, have 1)', 'then the warehouse has one: the same payment goes through, and that pair alone is sent'),
  ('X5', null, 'setw 1; order pr; wh; pay 40; !price 20 2; !price 20 2; setw 1; price 20 2', 'W-2 S0, 2 sends', 'not refused: !price 20 2', 'refused so twice, then the warehouse has one: the same save goes through'),
  ('W7', null, 'order pr; wh; pay 40; back pr 40 damaged; reopen; pay', 'W-2 S0, 2 sends', null, 'came back damaged, reopened and paid: the warehouse sends the replacement (our reading 1)'),
  ('Y3', null, 'order pr; wh; pay 40; cancel; money 10; reopen; wh2; pay', 'W-1 S1 V-1, 2 sends', null, 'reopened, and another warehouse chosen: that one sends (our reading 2)'),
  ('Y6', null, 'order pr; pay 40; cancel; money 10; reopen; wh; pay', 'W-1 S0, 1 send', null, 'the store gave them, reopened, and a warehouse chosen: its first send (our reading 3)'),
  ('E4', null, 'order pr; wh; pay 40; fix -10; fix 10', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'a payment put down and up'),
  ('E4e', null, 'order pr; wh; pay 40; edunpay; pay 40', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'a payment taken off in Edit Invoice, and paid again'),
  ('E4x', null, 'order pr; wh; pay 40; unpay; pay 40', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'a payment removed, and paid again'),
  ('E4w3', null, 'credit; order pr; wh; wallet; date 1', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'the date of a wallet payment corrected'),
  ('WT4', null, 'order pr,v; pay 50; wh; pay; cancel; back v 30; reopen; refund; pay', 'W-1 S1, 1 send', 'W-1 S1, 2 sends', 'sent, cancelled, a voucher refunded, reopened, refunded in full, paid: no entry where nothing moves'),
  ('WT5', null, 'order pr,cp; pay 50; wh; pay; cancel; back cp 50; reopen; refund; pay', 'W-1 S1, 1 send', 'W-1 S1, 2 sends', 'the same with a Credit Package'),
  ('WTF', null, 'order pr,v; pay 50; wh; pay; cancel; back v 30; reopen; refund; pay; fix -5; fix 5', 'W-1 S1, 1 send', 'W-1 S1, 3 sends', 'WT4, then a payment down and up: still no entry');
--  B1  Settled for the first time
insert into cases(k, first, steps, after, before, note) values
  ('W1f', null, 'order pr; wh; pay 30; fix 10', 'W-1 S0, 1 send', null, 'by correcting the payment'),
  ('W1e', null, 'order pr2; wh; pay 40; qty 1', 'W-1 S0, 1 send', null, 'by Edit Invoice, the line lowered to the money held'),
  ('W1s', null, 'order pr; wh; pay 20; split 10 20', 'W0 S0, 0 sends, partially_paid', null, 'a split that raises the money, but not to all of it'),
  ('W1t', null, 'order pr; wh; pay 20; split 20 20', 'W-1 S0, 1 send', null, 'a split that raises it to all of it'),
  ('SV', null, 'order pr,sv; wh; pay', 'W-1 S0, 1 send', null, 'with a visit, which is a service: only the socks are asked for'),
  ('W1w', null, 'credit; order pr; wh; pay 10; wallet', 'W-1 S0, 1 send', null, 'part in cash, the rest from the wallet'),
  ('E4w1', null, 'credit; order pr; wh; wallet', 'W-1 S0, 1 send', null, 'from the wallet'),
  ('E4m', null, 'order pr; wh; pay 40; date 1', 'W-1 S0, 1 send', null, 'then the date of a cash payment corrected'),
  ('I6', null, 'order pr; wh; pay 40; fix 20; fix -20', 'W-1 S0, 1 send', null, 'then overpaid and back: it stays paid');
--  B2  Settled again after its payments were corrected
insert into cases(k, first, steps, after, before, note) values
  ('E4p', null, 'order pr; wh; pay 40; fix -10; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'down, then the rest paid'),
  ('E4two', null, 'order pr; wh; pay 40; fix -10; fix 10; fix -5; fix 5', 'W-1 S0, 1 send', 'W-3 S2, 3 sends', 'down and up twice'),
  ('E4f', null, 'order pr; wh; pay 40; edfix -10; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'down in Edit Invoice, then paid'),
  ('E4s', null, 'order pr; wh; pay 40; split 20 10; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'split to less, then the rest paid'),
  ('E4w2', null, 'credit; order pr; wh; wallet; date 1; date 2', 'W-1 S0, 1 send', 'W-3 S2, 3 sends', 'the date of a wallet payment corrected twice'),
  ('E4r', null, 'order pr2; wh; pay 40; back pr 40; pay; fix -10; fix 10', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'one of two pairs refunded before it was settled, then down and up'),
  ('W2', null, 'order pr,v; pay 50; wh; back pr 40; pay', 'W0 S0, 0 sends', 'W0 S0, 1 send', 'refunded before it was settled: nothing is sent, and nothing noted'),
  ('WQ1', null, 'order pr,v; pay 50; wh; back pr 40; pay; fix -5; fix 5', 'W0 S0, 0 sends', 'W0 S0, 2 sends', 'the same, then down and up');
--  B3  Cancelled or refunded, and reopened
insert into cases(k, first, steps, after, before, note) values
  ('CA1', null, 'order pr; wh; pay 40; cancel', 'W-1 S1, 1 send, cancelled', null, 'cancelled: the socks are in the store'),
  ('W3p', null, 'order pr; wh; pay 40; cancel; reopen', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'the socks alone'),
  ('W3x2', null, 'order pr; wh; pay 40; cancel; reopen; cancel; reopen', 'W-1 S0, 1 send', 'W-3 S2, 3 sends', 'twice'),
  ('H1', null, 'order pr; wh; pay 40; cancel; reopen; fix -10; fix 10', 'W-1 S0, 1 send', 'W-3 S2, 3 sends', 'then down and up'),
  ('H2', null, 'credit; order pr; wh; wallet; cancel; reopen; date 1', 'W-1 S0, 1 send', 'W-3 S2, 3 sends', 'then the date of a wallet payment'),
  ('H3', null, 'order pr; wh; pay 40; cancel; money 10; reopen; fix 10; fix -10; fix 10', 'W-1 S0, 1 send', 'W-3 S2, 3 sends', 'reopened part-paid, settled by correcting the payment, down and up'),
  ('H4', null, 'order pr; wh; pay 40; cancel; money 10; reopen; pay; fix -5; fix 5', 'W-1 S0, 1 send', 'W-3 S2, 3 sends', 'reopened part-paid, paid, down and up'),
  ('H5', null, 'order pr; wh; pay 40; cancel; reopen; fix -10; fix 10', 'W-1 S0, 1 send', 'W-3 S2, 3 sends', 'settled, cancelled and reopened, down and up'),
  ('H6', null, 'order pr; wh; pay 40; cancel; reopen; fix -10; fix 10', 'W-1 S0, 1 send', 'W-3 S2, 3 sends', 'reopened, down and up'),
  ('H7', null, 'order pr; wh; pay 40; cancel; reopen; edfix -10; pay', 'W-1 S0, 1 send', 'W-3 S2, 3 sends', 'reopened, down in Edit Invoice, paid'),
  ('H8', null, 'order pr; wh; pay 40; fix -10; fix 10; cancel; reopen; fix -10; fix 10', 'W-1 S0, 1 send', 'W-4 S3, 4 sends', 'down and up, reopened, down and up'),
  ('H9', null, 'order pr; wh; pay 40; cancel; reopen; fix -10; qty 2; fix 50', 'W-2 S0, 2 sends', 'W-4 S2, 3 sends', 'reopened, down, a pair added, settled by correcting the payment'),
  ('H10', null, 'order pr; wh; pay 40; cancel; reopen; fix -10; qty 2; pay', 'W-2 S0, 2 sends', 'W-4 S2, 3 sends', 'the same, settled by Record Payment'),
  ('T1a', null, 'order pr; wh; pay 40; cancel; reopen; cancel; reopen; cancel; reopen; fix -5; fix 5', 'W-1 S0, 1 send', 'W-5 S4, 5 sends', 'cancelled and reopened three times, down and up'),
  ('T1b', null, 'order pr; wh; pay 40; back pr 40; reopen; pay; back pr 40; reopen; pay', 'W-1 S0, 1 send', 'W-3 S2, 3 sends', 'refunded with the socks back, reopened and paid, twice'),
  ('W5', null, 'order pr; wh; pay 40; back pr 40; reopen; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'refunded with the socks back, reopened and paid'),
  ('W6', null, 'order pr; wh; pay 40; back pr 40 kept; reopen; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'refunded and kept by the customer (Not returned), reopened and paid: nothing is sent'),
  ('I8', null, 'order th,pr; pay 50; wh; pay; cancel; reopen', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'with sessions on the invoice'),
  ('Z1', null, 'order pr,v; pay 50; wh; back pr 40; pay; cancel; reopen', 'W0 S0, 0 sends, partially_paid', 'W0 S0, 1 send, partially_paid', 'settled with the socks refunded, cancelled and reopened: they are charged again, and not yet paid'),
  ('Z2', null, 'order pr,v; pay 50; wh; back pr 40; pay; cancel; back v 30; reopen; pay', 'W-1 S0, 1 send', 'W-1 S0, 2 sends', 'the same, and paid: its first send'),
  ('LC1', null, 'order pr; wh; pay 40; fix 40; cancel; qty 2; reopen', 'W-2 S0, 2 sends', 'W-3 S1, 2 sends', 'overpaid, cancelled, a pair added, reopened'),
  ('RT4', null, 'order pr; wh; pay 40; cancel; reopen; fix -10; ret; fix 10', 'W-1 S0, 1 send', 'W-3 S2, 3 sends', 'reopened, down, the socks recorded as returned, up'),
  ('S2W1', null, 'order pr; wh; pay 40; cancel; toship 1; reopen', 'W0 S-1, 1 send', 'W-1 S0, 2 sends', 'cancelled, the socks sent back to the warehouse by a transfer, reopened: the store gives them'),
  ('S2W2', null, 'order pr; wh; pay 40; cancel; toship 1; money 10; reopen; pay', 'W0 S-1, 1 send', 'W-1 S0, 2 sends', 'the same, reopened part-paid and paid'),
  ('S2W3', null, 'order pr; wh; pay 40; back pr 40; toship 1; reopen; pay', 'W0 S-1, 1 send', 'W-1 S0, 2 sends', 'refunded with the socks back, a transfer, reopened and paid');
--  B4  The guided Cancel and Refund in full
insert into cases(k, first, steps, after, before, note) values
  ('G1', null, 'order pr; wh; pay 40; gcancel good; reopen; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'cancelled, reopened, paid'),
  ('G2', null, 'order pr; wh; pay 40; refund good; reopen; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'refunded in full, reopened, paid'),
  ('G3', null, 'order pr,v; pay 50; wh; pay; gcancel good', 'W-1 S1, 1 send, cancelled', null, 'cancelled, with vouchers'),
  ('G4', null, 'order pr,v; pay 50; wh; pay; refund good; date 1', 'W-1 S1, 1 send, refunded', null, 'refunded in full, then a payment''s date'),
  ('G5', null, 'order pr,v; pay 50; wh; pay; gcancel good; reopen; pay; fix -5; fix 5', 'W-1 S0, 1 send', 'W-3 S2, 3 sends', 'cancelled, reopened, paid, down and up'),
  ('G6', null, 'order pr; wh; pay 40; gcancel kept; reopen; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'cancelled, the socks kept by the customer, reopened, paid'),
  ('G7', null, 'order pr; wh; pay 40; gcancel damaged; reopen; pay', 'W-2 S0, 2 sends', null, 'cancelled, the socks damaged, reopened, paid: a replacement'),
  ('G8', null, 'order pr; wh; pay 40; refund kept; reopen; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'refunded in full, kept, reopened, paid'),
  ('G9', null, 'order pr; wh; pay 40; refund damaged; reopen; pay', 'W-2 S0, 2 sends', null, 'refunded in full, damaged, reopened, paid: a replacement'),
  ('G10', null, 'order pr; wh; pay 40; refund good; reopen; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'refunded in full, returned, reopened, paid'),
  ('G11', null, 'order pr; wh; pay 40; gcancel good; reopen; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'cancelled, returned, reopened, paid'),
  ('G12', null, 'order pr,v; pay 50; wh; pay; gcancel good', 'W-1 S1, 1 send, cancelled', null, 'cancelled, returned, with vouchers'),
  ('G13', null, 'order pr,v; pay 50; wh; pay; refund good; date 1', 'W-1 S1, 1 send, refunded', null, 'refunded in full, returned, then a payment''s date'),
  ('G14', null, 'order pr,v; pay 50; wh; pay; gcancel good; reopen; pay; fix -5; fix 5', 'W-1 S0, 1 send', 'W-3 S2, 3 sends', 'cancelled, returned, reopened, paid, down and up');
--  B5  Its lines changed
insert into cases(k, first, steps, after, before, note) values
  ('L2', null, 'order pr3; wh; pay 120; qty 2; fix -10; fix 10', 'W-3 S1, 1 send', null, '3 sent, one taken off, down and up'),
  ('L2b', null, 'order pr3; wh; pay 120; qty 2; fix -50; fix 50', 'W-3 S1, 1 send', 'W-5 S3, 2 sends', 'the same, down below what it charges, and up'),
  ('L3f', null, 'order pr; wh; pay 40; price 20 2; fix -10; fix 10', 'W-2 S0, 2 sends', 'W-3 S1, 2 sends', 'L3, then down and up'),
  ('L4', null, 'order pr; wh; pay 40; addgl; pay', 'W-1 S0 gloves W-1 S0, 2 sends', 'W-2 S1 gloves W-1 S0, 2 sends', 'gloves added, and paid'),
  ('L5', null, 'order pr,gl; wh; pay 80; dropgl', 'W-1 S0 gloves W-1 S1, 1 send', null, 'the gloves taken off'),
  ('L7', null, 'order pr2; wh; pay 80; back pr 40 good 1; fix -10; fix 10', 'W-2 S1, 1 send', 'W-3 S2, 2 sends', '2 sent, one refunded and back, down and up'),
  ('L8', null, 'order pr2; wh; pay 80; back pr 40 good 1; cancel; reopen; pay', 'W-2 S0, 1 send', 'W-4 S2, 2 sends', '2 sent, one refunded and back, cancelled, reopened, paid'),
  ('L9', null, 'order pr2; wh; pay 40; back pr 40; pay; qty 3; pay', 'W-2 S0, 2 sends', 'W-3 S1, 2 sends', '1 of 2 refunded, 1 sent, raised to 3, paid'),
  ('L10', null, 'order pr2; wh; pay 80; cancel; money 10; reopen; qty 1', 'W-2 S1, 1 send', 'W-3 S2, 2 sends', '2 sent, cancelled, reopened, lowered to 1'),
  ('L11', null, 'order pr; wh; pay 40; cancel; money 10; reopen; qty 3; pay', 'W-3 S0, 2 sends', 'W-4 S1, 2 sends', '1 sent, cancelled, reopened, raised to 3, paid'),
  ('L12', null, 'order pr; wh; pay 40; qty 2; pay; qty 1; fix -5; fix 5', 'W-2 S1, 2 sends', 'W-3 S2, 2 sends', 'raised and paid, lowered, down and up'),
  ('L13', null, 'order pr; wh; pay 40; price 20 2; qty 1; qty 2', 'W-2 S0, 2 sends', 'W-1 S-1, 1 send', 'raised, lowered and raised again, always paid'),
  ('L14', null, 'order pr; wh; pay 40; qty 2; cancel; reopen; pay', 'W-2 S0, 2 sends', 'W-3 S1, 2 sends', 'raised, cancelled, reopened, paid'),
  ('L15', null, 'order pr; wh; pay 40; swapgl', 'W-1 S1 gloves W-1 S0, 2 sends', 'W-1 S1 gloves W0 S-1, 1 send', 'the socks swapped for gloves of the same price'),
  ('L16', null, 'order pr2; wh; pay 40; back pr 40; pay; fix 20; hour; price 50 2', 'W-1 S0, 1 send', null, 'a price raised, which the money covers: nothing is sent'),
  ('N1', null, 'order pr; wh; pay 40; note', 'W-1 S0, 1 send', null, 'a note alone'),
  ('N2', null, 'order pr2; wh; pay 40; back pr 40; pay; fix 20; hour; price 50 2; note', 'W-1 S0, 1 send', null, 'L16, then a note'),
  ('N4', null, 'order pr2; wh; pay 40; back pr 40; pay; fix 20; hour; price 50 2; fix -5; fix 5', 'W-2 S0, 2 sends', 'W-3 S1, 2 sends', 'L16, then down and up: the pair the store gives now is sent'),
  ('I1', null, 'order pr; wh; pay 40; qty 2; qty 1', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'raised, then lowered again, before any payment'),
  ('PL1', null, 'order pr2,prm; wh; pay; hour; unpack 4 37.5', 'W-2 S-2, 1 send', null, '2 pairs and a promotion of two, made into 4 pairs at the same total: the store gave the promotion''s before, nothing is sent'),
  ('PL2', null, 'order pr,bx; wh; pay; hour; unpack 2 25', 'W-1 S-1 gloves W0 S-1, 1 send', null, 'a pair and a blind box, made into two pairs and gloves at the same total: nothing is sent'),
  ('PL3', null, 'setw 2; order pr2,prm; wh; pay; hour; unpack 4 37.5', 'W-2 S-2, 1 send', null, 'PL1 with the warehouse empty: saved, as before'),
  ('PL4', null, 'order pr2,prm; wh; pay; hour; unpack 5 30', 'W-3 S-2, 2 sends', 'W-2 S-3, 1 send', 'PL1 with one pair more: only that one is sent'),
  ('PL5', null, 'order pr2,prm; wh; pay; hour; unpack 4 40; pay', 'W-4 S0, 2 sends', 'W-6 S2, 2 sends', 'PL1 with S$10 more to pay, and paid: sent, though the store gave them before (a known one)'),
  ('PL6', null, 'order pr3; wh; pay; hour; pack 1 50', 'W-3 S0, 1 send', null, '3 pairs made into one and the promotion: nothing goes back, nothing is sent'),
  ('PL7', null, 'order pr,prm; wh; pay; hour; unpack 2 55', 'W-1 S-1, 1 send', null, 'a pair and a promotion of two, the promotion taken off and the line made 2 pairs: the store gives the second from what came back'),
  ('PL8', null, 'order pr2,prm; wh; pay; hour; unpack 4 37.5; hour; fix -5; fix 5; fix -5; fix 5', 'W-4 S0, 2 sends', 'W-10 S6, 3 sends', 'PL1, then down and up twice: sent, but once (a known one)'),
  ('PL9', null, 'order pr2,prm; wh; pay; hour; unpack 4 37.5; hour; makefoc', 'W-2 S-2, 1 send, completed_foc', 'W-6 S2, 2 sends, completed_foc', 'PL1, then made free of charge: nothing is sent'),
  ('PL10', null, 'order pr,prm; wh; pay; hour; unpack 2 55; hour; pack 2 20', 'W-2 S-2, 2 sends', 'W-1 S-3, 1 send', 'PL7, then the promotion on again at the same total: the pair the store had given is sent, once (a known one)'),
  ('PL11', null, 'order pr2,prm; wh; pay 100; pay; hour; unpack 4 37.5 10', 'W-4 S0, 2 sends', 'W-6 S2, 2 sends', 'PL1, paid in two parts, and S$10 moved from one part to the other in that save: sent, though the store gave them before (a known one)'),
  ('I2', null, 'order pr2; wh; pay 80; qty 1; cancel; reopen', 'W-2 S1, 1 send', 'W-3 S2, 2 sends', '2 sent, lowered to 1, cancelled, reopened'),
  ('I9', null, 'order pr2,gl; wh; pay 120; back gl 40 good 1; fix -10; fix 10', 'W-2 S0 gloves W-1 S1, 1 send', 'W-4 S2 gloves W-1 S1, 2 sends', 'two products, one refunded and back, down and up');
--  B6  Moved to the other store
insert into cases(k, first, steps, after, before, note) values
  ('L6', null, 'order pr; wh; pay 40; move', 'W-1 S1 O-1, 1 send', null, 'after it was sent'),
  ('L6f', null, 'order pr; wh; pay 40; move; fix -10; fix 10', 'W-1 S1 O-1, 1 send', 'W-2 S1, 2 sends', 'then down and up'),
  ('I4', null, 'order pr; wh; pay 40; cancel; reopen; move', 'W-1 S1 O-1, 1 send', 'W-2 S2 O-1, 2 sends', 'after it was reopened'),
  ('I5', null, 'order pr; wh; pay 40; cancel; money 10; reopen; move; pay', 'W-1 S1 O-1, 1 send', 'W-2 S1, 2 sends', 'reopened part-paid, moved, paid'),
  ('N3', null, 'order pr2; wh; pay 40; back pr 40; pay; fix 20; hour; price 50 2; move', 'W-2 S1 O-1, 2 sends', 'W-1 S1 O-2, 1 send', 'L16, then moved: the other store gives both pairs, and the one not sent yet is sent');
--  B7  "Fulfil from" changed
insert into cases(k, first, steps, after, before, note) values
  ('Y1', null, 'order pr; wh; pay 40; fix -10; nowh; fix 10', 'W-1 S0, 1 send', null, 'sent, down, the store chosen, up'),
  ('Y2', null, 'order pr; wh; pay 40; fix -10; wh2; fix 10', 'W-1 S0, 1 send, partially_paid | wh2: Goods on this invoice already left this store with the customer (handed…', null, 'sent, down, another warehouse: refused as before'),
  ('Y4', null, 'order pr; wh; pay 40; cancel; money 10; reopen; nowh; pay', 'W-1 S0, 1 send', null, 'reopened, the store chosen, paid'),
  ('Y5', null, 'order pr; wh; pay 40; cancel; money 10; reopen; nowh; wh; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'reopened, the store chosen, then the same warehouse again'),
  ('Y7', null, 'order pr; pay 40; fix -10; wh; fix 10', 'W0 S-1, 0 sends, partially_paid | wh: Goods on this invoice already left this store with the customer (handed…', null, 'given by the store, down, a warehouse chosen: refused as before'),
  ('I3', null, 'order pr; wh; pay 40; cancel; money 40; reopen; nowh; wh; pay 40', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'all paid back, reopened, the store and the same warehouse chosen, paid'),
  ('Q3a', null, 'order pr; wh; pay 40; cancel; money 10; reopen; wh2; pay; fix -5; fix 5', 'W-1 S1 V-1, 2 sends', 'W-1 S2 V-2, 3 sends', 'one warehouse, another after the reopening, down and up'),
  ('Q3b', null, 'order pr; wh; pay 40; cancel; money 10; reopen; wh2; pay; cancel; money 10; reopen; wh; pay', 'W-1 S1 V-1, 2 sends', 'W-2 S2 V-1, 3 sends', 'one warehouse, another, then the first again: it sent them already'),
  ('T1c', null, 'order pr; wh; pay 40; cancel; money 10; reopen; nowh; pay; cancel; money 10; reopen; wh; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'sent, reopened and given by the store, reopened and the warehouse chosen again: it sent them already'),
  ('CP2', null, 'order pr; pay 40; back pr 40; reopen; wh; pay 40', 'W-1 S0, 1 send', null, 'given by the store, refunded and back, reopened, a warehouse chosen, paid'),
  ('CP1', null, 'order pr; pay 40; back pr 40; reopen; wh; fix 40', 'W-1 S1, 1 send', null, 'the same, settled by correcting the payment (a known one: the store gave nothing, and got one)'),
  ('CP1f', null, 'order pr; pay 40; back pr 40; reopen; wh; makefoc', 'W-1 S1, 1 send, completed_foc', null, 'the same, settled by making it free of charge (the same known one)'),
  ('CAP1', null, 'setw 1; order pr; wh; pay 40; cancel; money 10; reopen; nowh; wh', 'W-1 S1, 1 send, partially_paid | wh: That warehouse cannot cover this invoice: X572 Socks (need 1, have 0)', null, 'the same warehouse chosen again when it has none: refused as before, though it would send nothing'),
  ('HO1', null, 'order pr; wh; pay 40; cancel; money 10; reopen; hand', 'W-1 S1, 1 send, partially_paid | hand: INV is set to fulfil from a warehouse, so its goods leave the warehouse…', null, 'reopened, handed over by the store: refused as before while a warehouse is chosen'),
  ('HO2', null, 'order pr; wh; pay 40; cancel; money 10; reopen; nowh; hand; pay', 'W-1 S0, 1 send', null, 'the store chosen, handed over, paid'),
  ('HO3', null, 'order pr; wh; pay 40; cancel; money 10; reopen; nowh; hand; wh', 'W-1 S0, 1 send, partially_paid | wh: Goods on this invoice already left this store with the customer (handed…', null, 'then the warehouse chosen again: refused as before'),
  ('HO4', null, 'order pr2; pay 40; hand; force; pay', 'W0 S-1, 0 sends, partially_paid | pay: Goods on INV were handed over from the store before it was paid in full,…', null, 'handed over, and a warehouse put on it past the app: the payment is refused, as before');
--  B8  Damaged
insert into cases(k, first, steps, after, before, note) values
  ('DM1', null, 'order pr; wh; pay 40; back pr 40 damaged; reopen; pay; fix -5; fix 5', 'W-2 S0, 2 sends', 'W-3 S1, 3 sends', 'damaged, reopened, paid, down and up: one replacement'),
  ('DM2', null, 'order pr; pay 40; back pr 40 damaged; reopen; wh; pay', 'W-1 S-1, 1 send', null, 'given by the store and damaged, reopened, a warehouse chosen: its first send'),
  ('DM2f', null, 'order pr; pay 40; back pr 40 damaged; reopen; hour; wh; pay; fix -5; fix 5', 'W-1 S-1, 1 send', 'W-2 S0, 2 sends', 'the same, then down and up: what the store gave before does not count'),
  ('DM3', null, 'order pr2; wh; pay 80; back pr 40 damaged 1; fix -5; fix 5', 'W-2 S0, 1 send', 'W-3 S1, 2 sends', '2 sent, 1 refunded and damaged, down and up: nothing'),
  ('DM4', null, 'order pr; wh; pay 40; back pr 40 damaged; reopen; pay; cancel; reopen', 'W-2 S0, 2 sends', 'W-3 S1, 3 sends', 'damaged, reopened, paid, cancelled, reopened: one replacement'),
  ('DM5', null, 'order pr; wh; pay 40; back pr 40 damaged; reopen; pay; back pr 40 damaged; reopen; pay; fix -5; fix 5', 'W-3 S0, 3 sends', 'W-4 S1, 4 sends', 'damaged twice: two replacements'),
  ('DM6', null, 'order pr2; wh; pay 80; back pr 40 damaged 1; note; date 1', 'W-2 S0, 1 send', null, '1 of 2 damaged, a note, a payment''s date: nothing'),
  ('EX1', null, 'order pr2; wh; pay 80; back pr 40 damaged 1; cancel; reopen; pay', 'W-3 S0, 2 sends', 'W-4 S1, 2 sends', '1 of 2 damaged, cancelled, reopened, paid: a replacement'),
  ('EX2', null, 'order pr2; wh; pay 80; back pr 40 damaged 1; qty 3; pay', 'W-3 S0, 2 sends', 'W-4 S1, 2 sends', '1 of 2 damaged, raised to 3, paid'),
  ('DM7', null, 'order pr2; wh; pay 80; back pr 40 damaged 1; qty 3; pay; fix -5; fix 5', 'W-3 S0, 2 sends', 'W-6 S3, 3 sends', 'the same, then down and up'),
  ('EX3', null, 'order pr2; wh; pay 80; back pr 40 kept 1; qty 3; pay', 'W-2 S0, 1 send', 'W-4 S2, 2 sends', '1 of 2 kept by the customer, raised to 3, paid'),
  ('EX4', null, 'order pr2; wh; pay 80; back pr 40 good 1; qty 3; pay', 'W-2 S0, 1 send', 'W-4 S2, 2 sends', '1 of 2 back in the store, raised to 3, paid'),
  ('DM8', null, 'order pr; wh; pay 40; back pr 10 damaged; note; fix -5; fix 5', 'W-2 S1, 2 sends', null, 'S$10 of S$40 refunded and the pair damaged, down and up (a known one: the store gave nothing, and got one)'),
  ('DM8f', null, 'order pr; wh; pay 40; gcancel damaged; reopen; makefoc', 'W-2 S1, 2 sends, completed_foc', null, 'damaged, cancelled, reopened, made free of charge (the same known one)'),
  ('EX5', null, 'order pr; wh; pay 40; qty 2; gcancel damaged; reopen; pay', 'W-4 S0, 2 sends', 'W-3 S-1, 2 sends', 'raised to 2 and not paid yet, both damaged, cancelled, reopened, paid: two replacements'),
  ('RTD1', null, 'order pr; wh; pay 40; cancel; reopen; fix -10; ret damaged; fix 10', 'W-2 S0, 2 sends', 'W-3 S1, 3 sends', 'reopened, down, recorded as returned damaged, up'),
  ('RTD2', null, 'order pr; wh; pay 40; cancel; reopen; fix -10; ret damaged; fix 10; fix -5; fix 5', 'W-2 S0, 2 sends', 'W-4 S2, 4 sends', 'then down and up'),
  ('DM9', null, 'order pr2; pay 80; back pr 40 damaged 1; cancel; reopen; wh; pay', 'W-2 S-1, 1 send', null, 'a warehouse chosen when it is settled already: refused as before'),
  ('DM10', null, 'order pr2; pay 80; back pr 40 damaged 1; cancel; money 10; reopen; hour; wh; pay; fix -5; fix 5', 'W-2 S-1, 1 send', 'W-4 S1, 2 sends', 'given by the store, 1 of 2 damaged, reopened, a warehouse chosen, paid, down and up'),
  ('DM11', null, 'order pr; wh; pay 40; price 40 2; refund damaged; pay; note', 'W-3 S0, 2 sends', 'W-2 S-1, 2 sends', '1 sent, raised to 2, both damaged, paid, a note'),
  ('DM12', null, 'order pr; wh; pay 40; price 40 2; refund damaged; pay; note; fix -5; fix 5', 'W-3 S0, 2 sends', 'W-3 S0, 3 sends', 'then down and up'),
  ('DM13', null, 'order pr; wh; pay 40; cancel; reopen; refund damaged; reopen; pay', 'W-2 S0, 2 sends', 'W-3 S1, 3 sends', 'sent, cancelled, reopened and given by the store, damaged, reopened, paid: the warehouse sends that replacement too'),
  ('DMP', null, 'order pr,prm; wh; pay; refund damaged; reopen; pay; fix -5; fix 5', 'W-2 S-4, 2 sends', 'W-3 S-3, 3 sends', 'a pair, and a promotion of two pairs, all damaged, reopened, paid, down and up: the warehouse replaces its own pair, the store the promotion''s'),
  ('WD1', null, 'order pr; wh; pay 40; back pr 40 damaged; reopen; wh2; pay', 'W-1 S0 V-1, 2 sends', null, 'damaged, reopened, another warehouse chosen: that one sends'),
  ('WD2', null, 'order pr; wh; pay 40; back pr 40 damaged; reopen; wh2; pay; cancel; money 10; reopen; wh; pay', 'W-2 S1 V-1, 3 sends', null, 'then the first again (a known one: it sends a replacement the other has sent)'),
  ('DK1', null, 'order pr; wh; pay 40; cancel; money 10; reopen; nowh; pay; back pr 40 damaged; reopen; pay; cancel; money 10; reopen; wh; pay', 'W-2 S0, 2 sends', null, 'the store in between, and the first again (the same known one)'),
  ('DA1', null, 'order pr; wh; pay 40; addgl; hour; pay; back gl 40 damaged; cancel; reopen; pay', 'W-1 S0 gloves W-2 S0, 3 sends', 'W-3 S2 gloves W-2 S0, 3 sends', 'gloves added, an hour later paid and sent, damaged, cancelled, reopened, paid: a replacement'),
  ('DA2', null, 'order pr; wh; pay 40; addgl; hour; pay; back gl 40 damaged; glqty 2; pay', 'W-1 S0 gloves W-2 S0, 3 sends', 'W-3 S2 gloves W-2 S0, 3 sends', 'the same, not cancelled, their line made two pairs, and paid: that pair alone is sent'),
  ('DK2', null, 'order pr,prm; wh; pay; refund damaged; reopen; pay; refund damaged; reopen; pay', 'W-5 S-4, 3 sends', 'W-3 S-6, 3 sends', 'a pair and a promotion of two, all damaged twice (a known one: the second time two pairs too many)'),
  ('DK3', null, 'order pr,prm; wh; pay; cancel; reopen; fix -10; ret damaged; unpack 1 40', 'W-4 S0, 2 sends', 'W-3 S-1, 3 sends', 'all damaged, and the promotion taken off (a known one: two too many)'),
  ('DK4', null, 'order pr; wh; pay 40; back pr 40 damaged; reopen; pack 1 40; pay', 'W-1 S-3, 1 send', 'W-2 S-2, 2 sends', 'a pair damaged, reopened, the promotion added (a known one: one too few)'),
  ('DK5', null, 'order pr,prm; wh; pay; back pr 40 damaged 1; cancel; reopen; pay', 'W-1 S-3, 1 send', 'W-2 S-2, 2 sends', 'a pair and the promotion, the pair alone damaged (a known one: one too few)');
--  B9  Nothing a warehouse sends
insert into cases(k, first, steps, after, before, note) values
  ('OLD', null, 'order pr; wh; old; pay', 'W0 S-1, 1 send', 'W-1 S0, 2 sends', 'where a send from before 572 is in the history, which does not say what was sent: it counts as everything'),
  ('OLD2', null, 'order pr; wh; old; wh2; pay', 'W0 S0 V-1, 2 sends', null, 'but not for another warehouse, chosen later'),
  ('P1', null, 'order prm; wh; pay 70', 'W0 S-2, 0 sends', 'W0 S-2, 1 send', 'a promotion alone'),
  ('P2', null, 'order v; wh; pay 60', 'W0 S0, 0 sends', 'W0 S0, 1 send', 'vouchers alone'),
  ('P3', null, 'order bx; wh; pay 50', 'W0 S-1 gloves W0 S-1, 0 sends', 'W0 S-1 gloves W0 S-1, 1 send', 'a blind box alone'),
  ('P5', null, 'order cp; wh; pay 100', 'W0 S0, 0 sends', 'W0 S0, 1 send', 'a Credit Package alone'),
  ('P6', null, 'order th; wh; pay 60', 'W0 S0, 0 sends', 'W0 S0, 1 send', 'sessions alone'),
  ('P7', null, 'order bx; wh; pay 50; fix -10; fix 10', 'W0 S-1 gloves W0 S-1, 0 sends', 'W0 S-1 gloves W0 S-1, 2 sends', 'a blind box, down and up'),
  ('NM1', null, 'order prm; wh; pay 70; fix -5; fix 5', 'W0 S-2, 0 sends', 'W0 S-2, 2 sends', 'a promotion, down and up'),
  ('NM3', null, 'order v; wh; pay 60; fix -5; fix 5', 'W0 S0, 0 sends', 'W0 S0, 2 sends', 'vouchers, down and up'),
  ('P4', null, 'order pr,prm; wh; pay 110', 'W-1 S-2, 1 send', null, 'socks and a promotion of socks: the warehouse sends the line, the store gives the promotion'),
  ('NM2', null, 'order pr,prm; wh; pay 110; fix -5; fix 5', 'W-1 S-2, 1 send', 'W-2 S-1, 2 sends', 'the same, down and up'),
  ('P8', null, 'order pr,prm; wh; pay 110; price 20 2', 'W-2 S-2, 2 sends', 'W-1 S-3, 1 send', 'the same, a pair added to the line'),
  ('P9', null, 'order pr2,prm; wh; pay 150; fix -5; fix 5', 'W-2 S-2, 1 send', 'W-4 S0, 2 sends', 'two pairs and the promotion, down and up');
--  B10 Free of charge, exchanged, an empty warehouse
insert into cases(k, first, steps, after, before, note) values
  ('F1', null, 'order pr; wh; foc', 'W-1 S0, 1 send, completed_foc', null, 'free of charge counts as settled'),
  ('F2', null, 'order pr; wh; foc; unfoc; pay 40', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'charged again, and paid'),
  ('F3', null, 'order pr; wh; pay 40; makefoc', 'W-1 S0, 1 send, completed_foc', 'W-2 S1, 2 sends, completed_foc', 'paid, then made free of charge'),
  ('F5', null, 'order pr; wh; pay 40; hour; makefoc 2', 'W-2 S0, 2 sends, completed_foc', 'W-3 S1, 2 sends, completed_foc', 'paid, then made free of charge with a pair added: that pair alone is sent'),
  ('MF1', null, 'order sv; wh; pay 50; giftpr', 'W-1 S0, 1 send, completed_foc', 'W-1 S0, 2 sends, completed_foc', 'a paid visit made free of charge, a pair of socks added in that save: that pair is sent'),
  ('MF2', null, 'order sv; wh; pay 50; makefoc; chargepr', 'W-1 S0, 1 send', 'W-1 S0, 3 sends', 'the other way round: charged again, and a pair added'),
  ('MF3', null, 'order sv; wh; pay 50; chargepr; makefoc', 'W-1 S0, 1 send, completed_foc', 'W-1 S0, 2 sends, completed_foc', 'a pair added to a paid visit, then all made free of charge'),
  ('MF4', null, 'sets 0; order sv; wh; pay 50; giftpr', 'W-1 S0, 1 send, completed_foc', 'W-1 S0, 2 sends, completed_foc', 'MF1 where the store has none: the warehouse sends it, as before'),
  ('MF5', null, 'order pr2; wh; pay 40; back pr 40; pay; hour; makefoc', 'W-2 S0, 2 sends, completed_foc', 'W-3 S1, 2 sends, completed_foc', 'one of 2 refunded before it was settled, then made free of charge: the second is sent too'),
  ('MF6', null, 'order sv; wh; pay 50; makefoc; giftpr; fix -5', 'W-1 S0, 1 send', 'W-1 S0, 3 sends', 'free of charge, a pair added free of charge, then a payment corrected, which makes it a paid one again'),
  ('NS1', null, 'order sv; wh; pay 50; chargepr', 'W0 S0, 0 sends', 'W0 S0, 1 send', 'a pair added to a paid visit: nothing is taken or sent until it settles again (a known one, 457)'),
  ('F4', null, 'order pr; wh; foc; cancel; reopen', 'W-1 S0, 1 send, completed_foc', 'W-2 S1, 2 sends, completed_foc', 'free of charge, cancelled, reopened'),
  ('F6', null, 'order pr; wh; pay 40; gcancel good; reopen; makefoc', 'W-1 S1, 1 send, completed_foc', 'W-2 S2, 2 sends, completed_foc', 'sent, cancelled, reopened, made free of charge: nothing more is sent (a known one: the store gives nothing either)'),
  ('FQ1', null, 'order pr; wh; foc; makefoc 2', 'W-2 S0, 2 sends, completed_foc', 'W-1 S-1, 1 send, completed_foc', 'free of charge, a pair added free of charge'),
  ('I7', null, 'order pr; wh; foc; qty 2', 'W-1 S-1, 1 send, unpaid', null, 'free of charge, a pair added to be paid: not yet'),
  ('I7p', null, 'order pr; wh; foc; qty 2; pay', 'W-2 S0, 2 sends', 'W-3 S1, 2 sends', 'then paid'),
  ('XC1', null, 'order pr; wh; pay 40; exch; fix -5; fix 5', 'W-1 S1 gloves W0 S-1, 1 send', 'W-2 S2 gloves W0 S-1, 2 sends', 'exchanged at the store, down and up'),
  ('XC2', null, 'order pr; wh; pay 40; exch; note', 'W-1 S1 gloves W0 S-1, 1 send', null, 'exchanged, a note'),
  ('XC3', null, 'order pr; wh; pay 40; exch; qty 2; pay', 'W-1 S1 gloves W0 S-1, 1 send | qty 2: Items on INV were exchanged (EX): the exchange already put them back…', null, 'exchanged, a pair added: refused as before'),
  ('XC4', null, 'order pr; wh; pay 40; exch; cancel', 'W-1 S1 gloves W0 S-1, 1 send | cancel: Items on INV were exchanged (EX): the exchange already put them back…', null, 'exchanged, cancelled: refused as before'),
  ('X1', null, 'setw 1; order pr; wh; pay 40; fix -10; fix 10', 'W-1 S0, 1 send', 'W-1 S0, 1 send, partially_paid | fix 10: Warehouse stock ran out for "X572 Socks" (need 1, have 0)', 'the warehouse had one pair, and sent it: down and up needs no other'),
  ('CAP2', null, 'setw 1; order pr; wh; pay 40; cancel; money 10; reopen; pay', 'W-1 S0, 1 send', 'W-1 S1, 1 send, partially_paid | pay: Warehouse stock ran out for "X572 Socks" (need 1, have 0)', 'the same, cancelled, reopened, paid'),
  ('X3', null, 'setw 1; order pr; wh; pay 40; price 20 2', 'W-1 S0, 1 send | price 20 2: Warehouse stock ran out for "X572 Socks" (need 1, have 0). This invoice is settled and fulfilled from that warehouse: add stock to the warehouse first, then save this correction again.', 'W-1 S-1, 1 send', 'X3b with the message alone'),
  ('X3c', null, 'setw 1; order pr; wh; pay 40; price 20 2; fix -5; fix 5', 'W-1 S0, 1 send | price 20 2: Warehouse stock ran out for "X572 Socks" (need 1, have 0). This invoice is settled and fulfilled from that warehouse: add stock to the warehouse first, then save this correction again.', 'W-1 S-1, 1 send, partially_paid | fix 5: Warehouse stock ran out for "X572 Socks" (need 2, have 0)', 'X3b, then down and up'),
  ('X2', null, 'setw 5; sets 0; order pr; wh; pay 40', 'W0 S0, 0 sends, unpaid | pay 40: Insufficient store stock for X572 Socks (have 0, need 1 incl.…', null, 'the store has none: the payment is refused as before, though the warehouse has some'),
  ('RT1', null, 'order pr; pay 40; fix -10; ret; wh; fix 10', 'W0 S-1, 0 sends, partially_paid | ret: Items returned are recorded here only on an unpaid or part-paid invoice…', null, 'Record items returned is refused on it as before'),
  ('RT2', null, 'order pr; wh; pay 40; fix -10; ret; fix 10', 'W-1 S0, 1 send, partially_paid | ret: Items returned are recorded here only on an unpaid or part-paid invoice…', null, 'the same on one a warehouse sent'),
  ('RT3', null, 'order pr; wh; pay 40; fix -10; ret; note; fix 10; fix -5; fix 5', 'W-1 S0, 1 send, partially_paid | ret: Items returned are recorded here only on an unpaid or part-paid invoice…', null, 'the same'),
  ('R1', null, 'order pr; wh; pay 40; oldrefund; reject', 'W-1 S0, 1 send, refund_requested | reject: Rejecting this request would put INV back to paid, which takes its…', null, 'an older refund request turned down: refused as before (409)');
--  B11 A guided Refund in full with less money than the lines are worth, by which line its plan has first
insert into cases(k, first, steps, after, before, note) values
  ('OP1a', null, 'order pr,v; pay 50; wh; pay; cancel; back pr 40; reopen; pay 10; refund; pay', 'W-1 S1, 1 send', 'W-1 S1, 2 sends', 'the socks first'),
  ('OP1a', 'voucher', 'order pr,v; pay 50; wh; pay; cancel; back pr 40; reopen; pay 10; refund; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'the vouchers first'),
  ('OP1b', null, 'order v,pr; pay 50; wh; pay; cancel; back pr 40; reopen; pay 10; refund; pay', 'W-1 S1, 1 send', 'W-1 S1, 2 sends', 'written the other way round'),
  ('OP1b', 'voucher', 'order v,pr; pay 50; wh; pay; cancel; back pr 40; reopen; pay 10; refund; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'the same, the vouchers first'),
  ('OP4a', null, 'order pr,th; pay 50; wh; pay; cancel; back pr 40; back th 20; reopen; refund; pay', 'W-1 S1, 1 send', 'W-1 S1, 2 sends', 'with sessions, the socks first'),
  ('OP4a', 'therapy', 'order pr,th; pay 50; wh; pay; cancel; back pr 40; back th 20; reopen; refund; pay', 'W-1 S1, 1 send, partially_paid | refund: Settle the reopened invoice before changing its queued sessions', null, 'the sessions first: refused as before'),
  ('OP4b', null, 'order th,pr; pay 50; wh; pay; cancel; back pr 40; back th 20; reopen; refund; pay', 'W-1 S1, 1 send', 'W-1 S1, 2 sends', 'written the other way round'),
  ('OP4b', 'therapy', 'order th,pr; pay 50; wh; pay; cancel; back pr 40; back th 20; reopen; refund; pay', 'W-1 S1, 1 send, partially_paid | refund: Settle the reopened invoice before changing its queued sessions', null, 'the same, the sessions first'),
  ('OP5a', null, 'order pr,v; pay 50; wh; pay; cancel; money 40; reopen; pay 10; refund; pay', 'W-1 S1, 1 send', 'W-1 S1, 2 sends', 'money paid back with no line, the socks first'),
  ('OP5a', 'voucher', 'order pr,v; pay 50; wh; pay; cancel; money 40; reopen; pay 10; refund; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'the vouchers first'),
  ('OP5b', null, 'order v,pr; pay 50; wh; pay; cancel; money 40; reopen; pay 10; refund; pay', 'W-1 S1, 1 send', 'W-1 S1, 2 sends', 'written the other way round'),
  ('OP5b', 'voucher', 'order v,pr; pay 50; wh; pay; cancel; money 40; reopen; pay 10; refund; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'the same, the vouchers first'),
  ('OP6a', null, 'order pr,v; pay 50; wh; cancel; reopen; refund; pay', 'W0 S0, 0 sends, partially_paid | cancel: Review the original issued voucher units and redemption evidence…', null, 'never settled and with vouchers: Cancel is refused as before'),
  ('OP6b', null, 'order v,pr; pay 50; wh; cancel; reopen; refund; pay', 'W0 S0, 0 sends, partially_paid | cancel: Review the original issued voucher units and redemption evidence…', null, 'written the other way round'),
  ('OP7a', null, 'order pr,v; pay 50; wh; pay; cancel; back pr 40; reopen; qty 2; refund; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'raised after the reopening, the socks first'),
  ('OP7a', 'voucher', 'order pr,v; pay 50; wh; pay; cancel; back pr 40; reopen; qty 2; refund; pay', 'W-2 S0, 2 sends', 'W-3 S1, 2 sends', 'the vouchers first'),
  ('OP7b', null, 'order v,pr; pay 50; wh; pay; cancel; back pr 40; reopen; qty 2; refund; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'written the other way round'),
  ('OP7b', 'voucher', 'order v,pr; pay 50; wh; pay; cancel; back pr 40; reopen; qty 2; refund; pay', 'W-2 S0, 2 sends', 'W-3 S1, 2 sends', 'the same, the vouchers first'),
  ('OP7c', null, 'order pr,v; pay 50; wh; pay; cancel; back pr 40; reopen; pay 10; qty 2; refund; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'part-paid and raised, the socks first'),
  ('OP7c', 'voucher', 'order pr,v; pay 50; wh; pay; cancel; back pr 40; reopen; pay 10; qty 2; refund; pay', 'W-2 S0, 2 sends', 'W-3 S1, 2 sends', 'the vouchers first'),
  ('OP7d', null, 'order v,pr; pay 50; wh; pay; cancel; back pr 40; reopen; pay 10; qty 2; refund; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'written the other way round'),
  ('OP7d', 'voucher', 'order v,pr; pay 50; wh; pay; cancel; back pr 40; reopen; pay 10; qty 2; refund; pay', 'W-2 S0, 2 sends', 'W-3 S1, 2 sends', 'the same, the vouchers first'),
  ('OP7e', null, 'order pr2,v; pay 50; wh; pay; cancel; back pr 40; reopen; pay 10; refund; pay', 'W-2 S2, 1 send', 'W-2 S2, 2 sends', '2 sent, the socks first'),
  ('OP7e', 'voucher', 'order pr2,v; pay 50; wh; pay; cancel; back pr 40; reopen; pay 10; refund; pay', 'W-2 S1, 1 send', 'W-3 S2, 2 sends', 'the vouchers first'),
  ('OP7f', null, 'order v,pr2; pay 50; wh; pay; cancel; back pr 40; reopen; pay 10; refund; pay', 'W-2 S2, 1 send', 'W-2 S2, 2 sends', 'written the other way round'),
  ('OP7f', 'voucher', 'order v,pr2; pay 50; wh; pay; cancel; back pr 40; reopen; pay 10; refund; pay', 'W-2 S1, 1 send', 'W-3 S2, 2 sends', 'the same, the vouchers first'),
  ('OP8a', null, 'order pr,cp; pay 50; wh; cancel; reopen; refund; pay', 'W0 S0, 0 sends', 'W0 S0, 1 send', 'never settled, with a Credit Package'),
  ('OP8a', 'credit_package', 'order pr,cp; pay 50; wh; cancel; reopen; refund; pay', 'W0 S0, 0 sends', 'W0 S0, 1 send', 'the package first'),
  ('OP8b', null, 'order cp,pr; pay 50; wh; cancel; reopen; refund; pay', 'W0 S0, 0 sends', 'W0 S0, 1 send', 'written the other way round'),
  ('OP8b', 'credit_package', 'order cp,pr; pay 50; wh; cancel; reopen; refund; pay', 'W0 S0, 0 sends', 'W0 S0, 1 send', 'the same, the package first'),
  ('OP9', null, 'order pr,v; pay 50; wh; refund', 'W0 S0, 0 sends, partially_paid | refund: This invoice needs review before a request can be raised: Sold…', null, 'part-paid, with vouchers: refused as before'),
  ('OR1', null, 'order pr,v; pay 50; wh; pay; cancel; back pr 40; reopen; pay 10; refund; pay', 'W-1 S1, 1 send', 'W-1 S1, 2 sends', 'as OP1a'),
  ('OR1', 'voucher', 'order pr,v; pay 50; wh; pay; cancel; back pr 40; reopen; pay 10; refund; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'as OP1a, the vouchers first'),
  ('OR2', null, 'order pr,v; pay 50; wh; back pr 40; pay; cancel; reopen; pay 10; refund; pay', 'W0 S0, 0 sends', 'W0 S0, 2 sends', 'as Z3a'),
  ('OR2', 'voucher', 'order pr,v; pay 50; wh; back pr 40; pay; cancel; reopen; pay 10; refund; pay', 'W-1 S0, 1 send', 'W-1 S0, 2 sends', 'as Z3a, the vouchers first'),
  ('OR3', null, 'order pr,v; pay 50; wh; pay; cancel; back pr 40; reopen; pay 10; qty 2; refund; pay', 'W-1 S0, 1 send', 'W-2 S1, 2 sends', 'as OP7c'),
  ('OR3', 'voucher', 'order pr,v; pay 50; wh; pay; cancel; back pr 40; reopen; pay 10; qty 2; refund; pay', 'W-2 S0, 2 sends', 'W-3 S1, 2 sends', 'as OP7c, the vouchers first'),
  ('OR4', null, 'order pr2,v; pay 50; wh; pay; cancel; back pr 40; reopen; pay 10; refund; pay', 'W-2 S2, 1 send', 'W-2 S2, 2 sends', 'as OP7e'),
  ('OR4', 'voucher', 'order pr2,v; pay 50; wh; pay; cancel; back pr 40; reopen; pay 10; refund; pay', 'W-2 S1, 1 send', 'W-3 S2, 2 sends', 'as OP7e, the vouchers first'),
  ('Z3a', null, 'order pr,v; pay 50; wh; back pr 40; pay; cancel; reopen; pay 10; refund; pay', 'W0 S0, 0 sends', 'W0 S0, 2 sends', 'settled with the socks refunded, reopened, the socks first: nothing is sent'),
  ('Z3a', 'voucher', 'order pr,v; pay 50; wh; back pr 40; pay; cancel; reopen; pay 10; refund; pay', 'W-1 S0, 1 send', 'W-1 S0, 2 sends', 'the vouchers first: its first send'),
  ('Z3b', null, 'order v,pr; pay 50; wh; back pr 40; pay; cancel; reopen; pay 10; refund; pay', 'W0 S0, 0 sends', 'W0 S0, 2 sends', 'written the other way round'),
  ('Z3b', 'voucher', 'order v,pr; pay 50; wh; back pr 40; pay; cancel; reopen; pay 10; refund; pay', 'W-1 S0, 1 send', 'W-1 S0, 2 sends', 'the same, the vouchers first');
create function pg_temp.is(said text, want text) returns boolean language sql as $$ select case when right(want, 1) = '…' then left(said, length(want) - 1) = left(want, -1) else said = want end $$;
create function pg_temp.run(p int) returns void language plpgsql as $$
declare c cases; said text; units boolean; begin
  select * into c from cases where n = p;
  perform set_config('x572.first', coalesce(c.first, 'product'), true);
  said := pg_temp.play(c.steps);
  if current_setting('x572.in')::boolean then  -- the units on record are the units the warehouse has less (but for those a transfer brought back)
    select bool_and(pg_temp.sent(pg_temp.fx('inv'), w, i) = case when w = 'wh' and i = 'pr' then coalesce(substring(c.steps from 'toship (\d+)')::int, 0) else 0 end - pg_temp.moved(w, i))
      into units from unnest(array['wh', 'wh2']) w, unnest(array['pr', 'gl']) i;
  elsif not pg_temp.is(said, coalesce(c.before, c.after)) then
    raise exception '% was not so before 572: %', c.k, said;
  end if;
  perform pg_temp.check(pg_temp.is(said, c.after) and units is not false, c.k || coalesce(', ' || c.first || ' first', '') || ': ' || c.note
    || case when pg_temp.is(said, c.after) then '' else ' [' || said || ']' end || case when units is false then ' [the units on record are others]' else '' end);
end $$;
select set_config('x572.in', :'with_572', true);
select format('select pg_temp.run(%s)', n) from cases where k not like 'OLD%' order by n \gexec
savepoint old;  -- and taken back: 572 does not go in over such an entry (K6)
select pg_temp.run(n) from cases where k like 'OLD%' order by n;
rollback to old;

-- ═════ C  "Fulfil from" on the invoice of an exchange (L28 a) ═════
select pg_temp.putx('cust', pg_temp.customer('Regular')), pg_temp.putx('ref', pg_temp.customer('Referrer')), pg_temp.putx('other', pg_temp.customer('Other Affiliate'));
insert into customer_affiliates(customer_id, status, activated_at, activated_by) select pg_temp.fx(k), 'active', now(), pg_temp.fx('own') from unnest(array['ref', 'other']) k;
select pg_temp.putx(k || '/aff', (select id from customer_affiliates where customer_id = pg_temp.fx(k))) from unnest(array['ref', 'other']) k;
-- What somebody signed in asks for, on the page's own login (the authenticated role, row rules on): 'done', or what it was refused with,
-- and then nothing of it is left.
create function pg_temp.does(p_who text, p_sql text, p_role text default 'authenticated') returns text language plpgsql as $$
declare m text := 'done'; begin
  perform pg_temp.as_user(pg_temp.fx(p_who));
  begin
    execute format('set local role %I', p_role); execute p_sql; execute 'reset role';
    perform pg_temp.commits();
  exception when others then m := sqlerrm; end;
  perform pg_temp.as_user(null); return m; end $$;
-- An invoice k made at the counter (p_paid of it paid in cash); and k as the invoice of an exchange: a pair of socks (the sale 'k/sale', S$40)
-- for a chair (S$60), with p_paid of the S$20 paid.
create function pg_temp.sale(k text, p_items text, p_paid numeric, p_header jsonb default '{}') returns void language plpgsql as $$ begin
  perform pg_temp.putx(k, create_invoice_with_details(pg_temp.fx('st'), pg_temp.fx('cust'), pg_temp.kinds(p_items), jsonb_build_object('business_date', sg_today()::text, 'service_staff', jsonb_build_array(pg_temp.fx('s1'))) || p_header));
  if p_paid > 0 then perform record_invoice_payment(pg_temp.fx(k), jsonb_build_array(jsonb_build_object('payment_method_id', pg_temp.fx('cash'), 'amount', p_paid)), gen_random_uuid()); end if; end $$;
create function pg_temp.pay(k text, n numeric) returns text language sql as $$ select pg_temp.does('own', format('select public.record_invoice_settlement(%L, %L, gen_random_uuid())', pg_temp.fx(k), jsonb_build_object('receipts', jsonb_build_array(jsonb_build_object('key', 'x572', 'payment_method_id', pg_temp.fx('cash'), 'amount', n))))) $$;
create function pg_temp.swap(k text, p_paid numeric, p_affiliate jsonb default null) returns void language plpgsql as $$ begin
  if pg_temp.fx(k || '/sale') is null then perform pg_temp.sale(k || '/sale', 'pr', 40); end if;
  perform create_exchange_with_details('items', jsonb_strip_nulls(jsonb_build_object('original_invoice_id', pg_temp.fx(k || '/sale'), 'processing_store_id', pg_temp.fx('st'), 'reason', 'X572 swap', 'served_by', jsonb_build_array(pg_temp.fx('s1')),
    'raised_by', pg_temp.fx('s1'), 'affiliate', p_affiliate, 'returned', jsonb_build_array(jsonb_build_object('invoice_item_id', pg_temp.line(pg_temp.fx(k || '/sale'), 'pr'), 'quantity', 1)),
    'replacement', jsonb_build_array(jsonb_build_object('product_id', pg_temp.fx('ch'), 'quantity', 1)),
    'payments', case when p_paid > 0 then jsonb_build_array(jsonb_build_object('payment_method_id', pg_temp.fx('cash'), 'amount', p_paid)) else '[]'::jsonb end)));
  perform pg_temp.commits();
  perform pg_temp.putx(k, (select i.id from invoices i join product_exchanges e on e.id = i.exchange_id where i.is_exchange and e.original_invoice_id = pg_temp.fx(k || '/sale'))); end $$;
create function pg_temp.from_there(p_who text, k text, p_place text) returns text language sql as $$ select pg_temp.does(p_who, format('select public.set_invoice_fulfilment_warehouse(%L, %L)', pg_temp.fx(k), pg_temp.fx(p_place))) $$;
create function pg_temp.at(k text) returns text language sql as $$ select coalesce((select w.name from warehouses w where w.id = i.fulfil_warehouse_id), 'the store') || ', ' || i.status || ', ' || i.edit_count from invoices i where i.id = pg_temp.fx(k) $$;
create function pg_temp.chairs() returns text language sql as $$ select 'W' || pg_temp.has('wh', 'ch') || ' S' || pg_temp.has('st', 'ch') $$;
\set no_exchange '''The items of an exchange left the store when the exchange was made, so its invoice cannot be fulfilled from a warehouse.'''
do $$ begin perform pg_temp.swap('c', 5); perform pg_temp.swap('c2', 0); perform pg_temp.sale('c3', 'pr', 0); end $$;
select pg_temp.chairs() as chairs \gset
savepoint c;
select pg_temp.from_there('own', 'c', 'wh') = :no_exchange and pg_temp.from_there('man', 'c', 'wh') = :no_exchange as part, pg_temp.from_there('own', 'c2', 'wh') = :no_exchange as unpaid \gset
select pg_temp.at('c') = 'the store, partially_paid, 0' and not exists (select 1 from audit_logs where record_id = pg_temp.fx('c') and action = 'invoice_fulfilment_set') as nothing \gset
rollback to c;
select pg_temp.check(:'part', 'C1 part-paid: refused in words, to an Owner and a Manager');
select pg_temp.check(:'unpaid', 'C1 with nothing paid as well');
select pg_temp.check(:'nothing', 'C1 nothing of it is kept');
select pg_temp.check(pg_temp.from_there('own', 'c', null) = 'done' and pg_temp.at('c') = 'the store, partially_paid, 0', 'C2 "this store''s stock" is accepted, and changes nothing');
update invoices set fulfil_warehouse_id = pg_temp.fx('wh') where id in (pg_temp.fx('c'), pg_temp.fx('c2'));
savepoint c;
select pg_temp.from_there('own', 'c', 'wh2') = :no_exchange as other \gset
rollback to c;
select pg_temp.from_there('man', 'c', null) = 'done' and pg_temp.at('c') = 'the store, partially_paid, 1' as off \gset
rollback to c;
select pg_temp.check(:'other', 'C3 one that has a warehouse is given no other');
select pg_temp.check(:'off', 'C3 it can be taken off');
select pg_temp.pay('c', 15) as said \gset
select pg_temp.check(:'said' = 'done' and pg_temp.at('c') = 'X572 Warehouse, paid, 0' and pg_temp.chairs() = :'chairs' and pg_temp.sends(pg_temp.fx('c')) = 0, 'C4 paid in full with one on it: no chair from the warehouse, none given to the store, no entry (' || :'said' || '; ' || pg_temp.at('c') || '; ' || pg_temp.chairs() || ', was ' || :'chairs' || ')');
select pg_temp.check(pg_temp.pay('c2', 20) = 'done' and pg_temp.at('c2') = 'X572 Warehouse, paid, 0' and pg_temp.chairs() = :'chairs' and pg_temp.sends(pg_temp.fx('c2')) = 0, 'C4 paid at once: the same');
select pg_temp.check(pg_temp.from_there('s1', 'c3', 'wh') = 'Only an Owner or Manager can fulfil an invoice from a warehouse' and pg_temp.from_there('stock', 'c3', 'wh') = 'Only an Owner or Manager can fulfil an invoice from a warehouse', 'C5 on every other invoice, Staff and an Inventory Manager are refused as before');
select pg_temp.check(pg_temp.from_there('man', 'c3', 'wh') = 'done' and pg_temp.at('c3') = 'X572 Warehouse, unpaid, 1' and pg_temp.from_there('own', 'c3', null) = 'done' and pg_temp.at('c3') = 'the store, unpaid, 2', 'C5 a Manager and an Owner choose, as before');

-- ═════ D  A payment corrected, split or removed belongs to the invoice being saved (L29) ═════
-- a and b, two sales paid in cash; gone, one that was paid and deleted since. A save of a, as the page sends it.
do $$ begin perform pg_temp.sale('a', 'pr', 40); perform pg_temp.sale('b', 'gl', 40); perform pg_temp.sale('gone', 'gl', 40); perform pg_temp.sale('staff', 'pr', 40); end $$;
update invoices set deleted_at = now() where id = pg_temp.fx('gone');
create function pg_temp.pid(k text) returns uuid language sql as $$ select (pg_temp.lastpay(pg_temp.fx(k))).id $$;
create function pg_temp.change(p uuid, extra jsonb default '{}') returns jsonb language sql as $$ select jsonb_build_object('payment_corrections', jsonb_build_array(jsonb_build_object('payment_id', p, 'amount', 40, 'date', sg_today()::text, 'payment_method_id', pg_temp.fx('cash')) || extra)) $$;
create function pg_temp.save(p_who text, k text, p_header jsonb) returns text language sql as $$
  select pg_temp.does(p_who, format('select public.correct_invoice(%L, %L, %L, ''X572 a correction'', gen_random_uuid())', id, pg_temp.lines(id), jsonb_build_object('expected_edit_count', edit_count) || p_header)) from invoices where id = pg_temp.fx(k) $$;
-- Everything of the invented shop's invoices, and the goods.
create function pg_temp.all_of_it() returns text language plpgsql as $$
declare r text := ''; v text; t text; begin
  foreach t in array array['invoice_items', 'invoice_payments', 'commissions', 'staff_commissions', 'stock_movements', 'invoice_revisions'] loop
    execute format('select count(*) || md5(coalesce(string_agg(x::text, ''|'' order by x::text collate "C"), '''')) from public.%I x where invoice_id in (select id from public.invoices where store_id in ($1, $2))', t) into v using pg_temp.fx('st'), pg_temp.fx('st2'); r := r || v;
  end loop;
  return md5(r || (select string_agg(x::text, '|' order by id) from invoices x where store_id in (pg_temp.fx('st'), pg_temp.fx('st2'))) || (select string_agg(x::text, '|' order by x::text collate "C") from store_inventory x where store_id = pg_temp.fx('st'))
    || (select count(*) from audit_logs)); end $$;
create function pg_temp.money(k text) returns text language sql as $$ select status || ' ' || paid_amount || ': ' || (select coalesce(string_agg(q.amount::text, ' + ' order by q.amount), 'none') from invoice_payments q where q.invoice_id = i.id and q.entry_kind in ('receipt', 'correction_replacement') and not exists (select 1 from invoice_payments r where r.corrects_payment_id = q.id and r.entry_kind = 'correction_reversal')) from invoices i where id = pg_temp.fx(k) $$;
create temp table was as select pg_temp.all_of_it() as v;
\set not_of_it '''That payment does not belong to this invoice, nothing changed'''
-- A save of a tried and taken back: what it was refused with, or what it would leave of a's money and b's.
create function pg_temp.tries(p_header jsonb, p_who text default 'own') returns text language plpgsql as $$
declare said text; begin
  begin
    said := pg_temp.save(p_who, 'a', p_header) || case when pg_temp.all_of_it() = (select v from was) then ', nothing changed' else ' [a ' || pg_temp.money('a') || ', b ' || pg_temp.money('b') || ']' end;
    raise exception using errcode = 'X5720', message = said;
  exception when sqlstate 'X5720' then said := sqlerrm; end;
  return said; end $$;
create function pg_temp.off(p uuid) returns jsonb language sql as $$ select jsonb_build_object('payment_removals', jsonb_build_array(p)) $$;
create function pg_temp.two(p uuid, a numeric, b numeric) returns jsonb language sql as $$ select jsonb_build_object('payment_corrections', jsonb_build_array(jsonb_build_object('payment_id', p, 'parts',
  (select jsonb_agg(jsonb_build_object('amount', x, 'date', sg_today()::text, 'payment_method_id', pg_temp.fx('cash'))) from unnest(array[a, b]) x)))) $$;
select pg_temp.check(said = :not_of_it, 'D1 another invoice''s payment is not removed: ' || said) from pg_temp.tries(pg_temp.off(pg_temp.pid('b'))) said;
select pg_temp.check(said = :not_of_it, 'D1 nor its amount corrected: ' || said) from pg_temp.tries(pg_temp.change(pg_temp.pid('b'), '{"amount": 10}')) said;
select pg_temp.check(said = :not_of_it, 'D1 nor its date: ' || said) from pg_temp.tries(pg_temp.change(pg_temp.pid('b'), jsonb_build_object('date', sg_today() - 1))) said;
select pg_temp.check(said = :not_of_it, 'D1 nor is it split: ' || said) from pg_temp.tries(pg_temp.two(pg_temp.pid('b'), 10, 30)) said;
select pg_temp.check(said = :not_of_it, 'D1 a Manager is told the same: ' || said) from pg_temp.tries(pg_temp.off(pg_temp.pid('b')), 'man') said;
select pg_temp.check(said = :not_of_it, 'D2 an id that is not found, to remove: ' || said) from pg_temp.tries(pg_temp.off(gen_random_uuid())) said;
select pg_temp.check(said = :not_of_it, 'D2 to correct: ' || said) from pg_temp.tries(pg_temp.change(gen_random_uuid(), '{"amount": 10}')) said;
select pg_temp.check(said = :not_of_it, 'D2 no id at all: ' || said) from pg_temp.tries(pg_temp.change(null, '{"amount": 10}')) said;
select pg_temp.check(said = :not_of_it, 'D3 the payment of a deleted invoice, to remove: ' || said) from pg_temp.tries(pg_temp.off(pg_temp.pid('gone'))) said;
select pg_temp.check(said = :not_of_it, 'D3 to correct: ' || said) from pg_temp.tries(pg_temp.change(pg_temp.pid('gone'), '{"amount": 10}')) said;
select pg_temp.check(said = :not_of_it, 'D4 with one of its own beside it, and a note: nothing of the save is kept: ' || said)
  from pg_temp.tries(pg_temp.change(pg_temp.pid('a'), '{"amount": 30}') || pg_temp.off(pg_temp.pid('b')) || '{"notes": "X572 a note"}') said;
select pg_temp.check(pg_temp.tries(jsonb_build_object('payment_methods', jsonb_build_array(jsonb_build_object('payment_id', pg_temp.pid('b'), 'payment_method_id', pg_temp.fx('cash'))))) = :not_of_it, 'D5 the words are those of the payment method''s own refusal, as before');
-- Its own payments, as before.
select pg_temp.pid('a') as first \gset
select pg_temp.check(pg_temp.save('own', 'a', pg_temp.change(pg_temp.pid('a'), '{"amount": 30}')) = 'done' and pg_temp.money('a') = 'partially_paid 30.00: 30.00', 'D6 its own is corrected (' || pg_temp.money('a') || ')');
select pg_temp.check(pg_temp.save('man', 'a', pg_temp.change(pg_temp.pid('a'), jsonb_build_object('date', sg_today() - 1))) = 'done' and pg_temp.money('a') = 'paid 40.00: 40.00', 'D6 and corrected again, by a Manager, to another day (' || pg_temp.money('a') || ')');
select pg_temp.check(pg_temp.save('own', 'a', pg_temp.two(pg_temp.pid('a'), 25, 15)) = 'done' and pg_temp.money('a') = 'paid 40.00: 15.00 + 25.00', 'D6 split in two (' || pg_temp.money('a') || ')');
select pg_temp.check(pg_temp.save('own', 'a', pg_temp.off((select id from invoice_payments where invoice_id = pg_temp.fx('a') and amount = 15))) = 'done' and pg_temp.money('a') = 'partially_paid 25.00: 25.00', 'D6 one of the two removed (' || pg_temp.money('a') || ')');
select pg_temp.check(said like '%current replacement payment%', 'D6 one that was corrected already is refused in its own words: ' || said) from pg_temp.save('own', 'a', pg_temp.change(:'first', '{"amount": 10}')) said;
select pg_temp.check(pg_temp.save('s1', 'staff', pg_temp.off(pg_temp.pid('staff'))) like 'Only an Owner or Manager%' and pg_temp.money('staff') = 'paid 40.00: 40.00', 'D7 Staff are refused their own invoice''s payments as before (' || pg_temp.save('s1', 'staff', pg_temp.off(pg_temp.pid('staff'))) || ')');
do $$ declare r uuid := gen_random_uuid(); i invoices; h jsonb; one jsonb; two jsonb; begin
  select * into i from invoices where id = pg_temp.fx('b'); h := pg_temp.off(pg_temp.pid('b')) || jsonb_build_object('expected_edit_count', i.edit_count);
  one := correct_invoice(i.id, pg_temp.lines(i.id), h, 'X572 twice', r); two := correct_invoice(i.id, pg_temp.lines(i.id), h, 'X572 twice', r);
  perform pg_temp.check((one->>'success')::boolean and not one ? 'replayed' and (two->>'replayed')::boolean and (select status = 'unpaid' and paid_amount = 0 from invoices where id = i.id), 'D8 the same save sent twice is done once, as before'); end $$;

-- ═════ E  "None" on an exchange stays none (L30) ═════
-- The customer was referred by "Referrer". Who earns on an invoice, and what is written on it.
update customers set referred_by = pg_temp.fx('ref') where id = pg_temp.fx('cust');
create function pg_temp.earns(k text) returns text language sql as $$
  select coalesce(string_agg(distinct replace(c.full_name, 'X572 ', ''), ', '), 'nobody') from commissions m join customers c on c.id = m.referrer_customer_id
   where m.invoice_id = pg_temp.fx(k) and m.commission_amount > 0 and m.status::text not in ('reversed', 'cancelled') $$;
create function pg_temp.has_affiliate(k text) returns text language sql as $$
  select coalesce((select replace(c.full_name, 'X572 ', '') from customer_affiliates a join customers c on c.id = a.customer_id where a.id = i.affiliate_id), case when i.affiliate_selection_explicit then 'None' else 'not chosen' end) from invoices i where i.id = pg_temp.fx(k) $$;
create function pg_temp.of(k text) returns text language sql as $$ select pg_temp.has_affiliate(k) || ', ' || pg_temp.earns(k) $$;
-- An affiliate of the sale alone: deleted before the exchange (chosen on the form), or suspended (chosen in Correct Invoice, which marks it).
create function pg_temp.affiliate(p_name text) returns uuid language plpgsql as $$ declare a uuid; begin
  insert into customer_affiliates(customer_id, status, activated_at, activated_by) values (pg_temp.customer(p_name), 'active', now(), pg_temp.fx('own')) returning id into a; return pg_temp.putx(p_name, a); end $$;
create function pg_temp.exchanged(k text, p_way text, p_paid numeric) returns void language plpgsql as $$ begin
  perform pg_temp.sale(k || '/sale', 'pr', 40, case when p_way = 'sale deleted' then jsonb_build_object('affiliate_id', pg_temp.affiliate(k)) when p_way like '%sale other' then jsonb_build_object('affiliate_id', pg_temp.fx('other/aff')) else '{}' end);
  if p_way like '%sale none' or p_way = 'sale suspended' then
    if pg_temp.save('own', k || '/sale', jsonb_build_object('affiliate_id', case when p_way = 'sale suspended' then pg_temp.affiliate(k) end)) <> 'done' then raise exception 'the sale''s affiliate'; end if; end if;
  if p_way = 'sale deleted' then update customer_affiliates set deleted_at = now() where id = pg_temp.fx(k); end if;
  if p_way = 'sale suspended' then update customer_affiliates set manually_suspended = true, suspended_at = now() where id = pg_temp.fx(k); end if;
  perform pg_temp.swap(k, p_paid, case when p_way like 'none%' then '{"mode": "none"}' when p_way like 'chosen%' then jsonb_build_object('mode', 'set', 'id', pg_temp.fx('other/aff')) end); end $$;
do $$ declare w text; n int := 0; begin
  foreach w in array array['nobody chose', 'none', 'sale none', 'sale deleted', 'sale suspended', 'sale other', 'chosen, sale none', 'none, sale other'] loop n := n + 1;
    perform pg_temp.exchanged('e' || n, w, 20), pg_temp.exchanged('p' || n, w, 5); end loop; end $$;
select pg_temp.check(pg_temp.of('e1/sale') = 'not chosen, Referrer' and pg_temp.of('e1') = 'not chosen, Referrer', 'E1 nobody chose on the sale: the customer''s referrer earns on both, as before (' || pg_temp.of('e1') || ')');
select pg_temp.check(pg_temp.of('e2') = 'None, nobody', 'E2 way 1, "None" chosen on the exchange: nobody earns (' || pg_temp.of('e2') || ')');
select pg_temp.check(pg_temp.of('e3/sale') = 'None, nobody' and pg_temp.of('e3') = 'None, nobody', 'E3 way 2, left as the sale, which has "None": nobody earns (' || pg_temp.of('e3') || ')');
select pg_temp.check(pg_temp.of('e4/sale') like 'e4, %' and pg_temp.of('e4') = 'None, nobody', 'E4 way 3, left as the sale, whose affiliate is deleted: nobody earns (' || pg_temp.of('e4') || ')');
select pg_temp.check(pg_temp.of('e5') = 'None, nobody', 'E4 or no longer eligible: nobody earns (' || pg_temp.of('e5') || ')');
select pg_temp.check(pg_temp.of('e6/sale') = 'Other Affiliate, Other Affiliate' and pg_temp.of('e6') = 'Other Affiliate, Other Affiliate', 'E5 left as the sale, whose affiliate is still one: they earn, as before (' || pg_temp.of('e6') || ')');
select pg_temp.check(pg_temp.of('e7') = 'Other Affiliate, Other Affiliate', 'E5 one chosen on the exchange earns, though the sale has "None", as before (' || pg_temp.of('e7') || ')');
select pg_temp.check(pg_temp.of('e8/sale') = 'Other Affiliate, Other Affiliate' and pg_temp.of('e8') = 'None, nobody', 'E5 "None" on the exchange, though the sale has an affiliate: nobody earns on the exchange (' || pg_temp.of('e8') || ')');
update customer_affiliates set manually_suspended = false, suspended_at = null where id = (select affiliate_id from invoices where id = pg_temp.fx('p5/sale'));  -- active again before the rest is paid
create temp table part as select k, pg_temp.of(k) || ', ' || (select status from invoices where id = pg_temp.fx(k)) as then_, pg_temp.pay(k, 15) as paid, null::text as now_ from (select 'p' || g as k from generate_series(1, 8) g) g;
update part set now_ = pg_temp.of(k);
select pg_temp.check((select string_agg(then_, '; ' order by k) from part) = 'not chosen, Referrer, partially_paid; None, nobody, partially_paid; None, nobody, partially_paid; None, nobody, partially_paid; None, nobody, partially_paid; Other Affiliate, Other Affiliate, partially_paid; Other Affiliate, Other Affiliate, partially_paid; None, nobody, partially_paid',
  'E6 part-paid, S$5 of S$20: who earns on that is the same as above (' || (select string_agg(then_, '; ' order by k) from part) || ')');
select pg_temp.check((select string_agg(now_, '; ' order by k) from part where paid = 'done') = 'not chosen, Referrer; None, nobody; None, nobody; None, nobody; None, nobody; Other Affiliate, Other Affiliate; Other Affiliate, Other Affiliate; None, nobody',
  'E6 and once the rest is paid (' || (select string_agg(now_, '; ' order by k) from part) || ')');
select pg_temp.check(pg_temp.save('own', 'e2', '{"notes": "X572 a note"}') = 'done' and pg_temp.of('e2') = 'None, nobody', 'E7 a note on it later: still nobody (' || pg_temp.of('e2') || ')');
-- Alma referred the buyer and is the sale's affiliate; Cora referred Alma, so she earns tier 2 there. Alma is suspended before the exchange.
create function pg_temp.commission(k text) returns text language sql as $$ select coalesce(string_agg(replace(c.full_name, 'X572 ', '') || ' ' || m.tier || ' ' || m.status, ', ' order by m.tier::text), 'none') from commissions m join customers c on c.id = m.referrer_customer_id where m.invoice_id = pg_temp.fx(k) and m.commission_amount > 0 $$;
do $$ declare alma uuid; before uuid := pg_temp.fx('cust'); begin
  perform pg_temp.affiliate('Cora'); alma := pg_temp.affiliate('Alma');
  update customers set referred_by = (select customer_id from customer_affiliates where id = pg_temp.fx('Cora')) where id = (select customer_id from customer_affiliates where id = alma);
  perform pg_temp.putx('cust', pg_temp.customer('Buyer of Alma')); update customers set referred_by = (select customer_id from customer_affiliates where id = alma) where id = pg_temp.fx('cust');
  perform pg_temp.sale('e9/sale', 'pr', 40, jsonb_build_object('affiliate_id', alma)), pg_temp.sale('e10/sale', 'pr', 40);
  update customer_affiliates set manually_suspended = true, suspended_at = now() where id = alma;
  perform pg_temp.swap('e9', 20), pg_temp.swap('e10', 20); perform pg_temp.putx('cust', before); end $$;
select pg_temp.check(pg_temp.commission('e9/sale') = 'Alma tier1 earned, Cora tier2 earned' and pg_temp.has_affiliate('e9') = 'None' and pg_temp.commission('e9') = 'none', 'E8 way 3 with an affiliate of their own above: neither earns on the exchange, though both did on the sale (sale: ' || pg_temp.commission('e9/sale') || '; exchange: ' || pg_temp.has_affiliate('e9') || ', ' || pg_temp.commission('e9') || ')');
select pg_temp.check(pg_temp.has_affiliate('e10') = 'not chosen' and pg_temp.commission('e10') = 'Alma tier1 blocked, Cora tier2 earned', 'E8 where nobody chose on that sale: Alma is blocked and Cora earns, as before (' || pg_temp.has_affiliate('e10') || ', ' || pg_temp.commission('e10') || ')');
do $$ begin perform pg_temp.putx('cust2', pg_temp.customer('Another Buyer')); update customers set referred_by = pg_temp.fx('other') where id = pg_temp.fx('cust2'); end $$;
select pg_temp.check(pg_temp.save('own', 'e3', jsonb_build_object('customer_id', pg_temp.fx('cust2'))) = 'done' and pg_temp.of('e3') = 'None, nobody', 'E7 another customer, with a referrer of their own: still nobody (' || pg_temp.of('e3') || ')');
select pg_temp.check(pg_temp.save('own', 'e1', jsonb_build_object('customer_id', pg_temp.fx('cust2'))) = 'done' and pg_temp.of('e1') = 'not chosen, Other Affiliate', 'E7 where nobody chose, that referrer earns, as before (' || pg_temp.of('e1') || ')');

-- ═════ F  "None" on an unpaid invoice (L31) ═════
create function pg_temp.choose(p_who text, k text, a uuid) returns text language sql as $$ select pg_temp.does(p_who, format('select public.set_invoice_affiliate(%L, %L)', pg_temp.fx(k), a)) $$;
create function pg_temp.history(k text) returns text language sql as $$
  select coalesce((select string_agg(edit_reason, ', ' order by revision_no) from invoice_revisions where invoice_id = pg_temp.fx(k)), 'none') || ' / ' || (select count(*) from audit_logs where record_id = pg_temp.fx(k) and action = 'invoice_affiliate_set') || ' / ' || (select edit_count from invoices where id = pg_temp.fx(k)) $$;
do $$ declare t text; begin foreach t in array array['f1', 'f2', 'f3', 'f4'] loop perform pg_temp.sale(t, 'pr', 0); end loop; end $$;
select pg_temp.check(pg_temp.choose('s1', 'f1', null) = 'Only an Owner or Manager can change the affiliate on an invoice after it is made' and pg_temp.choose('stock', 'f1', null) = 'Only an Owner or Manager can change the affiliate on an invoice after it is made'
  and pg_temp.has_affiliate('f1') = 'not chosen' and pg_temp.history('f1') = 'none / 0 / 0', 'F1 Staff and an Inventory Manager are refused as before');
select pg_temp.check(pg_temp.choose('man', 'f1', null) = 'done' and pg_temp.has_affiliate('f1') = 'None' and pg_temp.history('f1') = 'Affiliate set to None / 1 / 1', 'F2 "None" where nobody had chosen: kept, with an entry in its history (' || pg_temp.has_affiliate('f1') || '; ' || pg_temp.history('f1') || ')');
create function pg_temp.logged(k text) returns text language sql as $$ select string_agg(coalesce(reason, '-') || ': ' || coalesce(old_data->>'affiliate_id', 'nobody') || ' to ' || coalesce(new_data->>'affiliate_id', 'nobody'), ', ') from audit_logs where record_id = pg_temp.fx(k) and action = 'invoice_affiliate_set' $$;
select pg_temp.check(pg_temp.logged('f1') = 'Affiliate set to None: nobody to nobody', 'F2 the Audit Log says what was done, as before and after read the same there (' || coalesce(pg_temp.logged('f1'), 'nothing') || ')');
select pg_temp.check((invoice_effective_affiliate(pg_temp.fx('f1'))->>'has_affiliate')::boolean is false and (invoice_effective_affiliate(pg_temp.fx('f3'))->>'has_affiliate')::boolean, 'F2 the page is told that nobody earns on it');
select pg_temp.check((set_invoice_affiliate(pg_temp.fx('f1'), null)->>'unchanged')::boolean and pg_temp.history('f1') = 'Affiliate set to None / 1 / 1', 'F3 "None" once more is unchanged');
select pg_temp.check(pg_temp.choose('own', 'f2', pg_temp.fx('other/aff')) = 'done' and (set_invoice_affiliate(pg_temp.fx('f2'), pg_temp.fx('other/aff'))->>'unchanged')::boolean and pg_temp.has_affiliate('f2') = 'Other Affiliate' and pg_temp.history('f2') = 'Affiliate selected / 1 / 1', 'F4 one chosen, and chosen once more: as before');
select pg_temp.check(pg_temp.logged('f2') = '-: nobody to ' || pg_temp.fx('other/aff'), 'F4 the Audit Log says who, and needs no more, as before');
select pg_temp.check(pg_temp.choose('own', 'f2', null) = 'done' and pg_temp.has_affiliate('f2') = 'None' and pg_temp.history('f2') = 'Affiliate selected, Affiliate removed / 2 / 2', 'F4 taken off: as before');
select pg_temp.check(pg_temp.choose('own', 'f4', null) = 'done' and pg_temp.choose('own', 'f4', pg_temp.fx('other/aff')) = 'done' and pg_temp.has_affiliate('f4') = 'Other Affiliate', 'F4 one chosen after "None"');
do $$ declare t text; begin foreach t in array array['f1', 'f2', 'f3', 'f4'] loop perform pg_temp.pay(t, 40); end loop; end $$;
select pg_temp.check(pg_temp.of('f1') = 'None, nobody', 'F5 paid: nobody earns on the one with "None" (' || pg_temp.of('f1') || ')');
select pg_temp.check(pg_temp.of('f2') = 'None, nobody', 'F5 nor on the one it was taken off');
select pg_temp.check(pg_temp.of('f3') = 'not chosen, Referrer', 'F5 where nobody chose, the customer''s referrer, as before');
select pg_temp.check(pg_temp.of('f4') = 'Other Affiliate, Other Affiliate', 'F5 the one chosen after "None" earns');
select pg_temp.check(pg_temp.choose('own', 'f3', null) = 'The affiliate can only be changed while the invoice is unpaid' and pg_temp.of('f3') = 'not chosen, Referrer', 'F6 on a paid one it is refused as before');

-- ═════ G  Nobody signed in can write what the warehouse sent ═════
insert into audit_logs(table_name, record_id, action, new_data) values ('invoices', pg_temp.fx('f3'), 'invoice_fulfilled_from_warehouse', jsonb_build_object('warehouse', pg_temp.fx('wh'), 'sent', '[]'::jsonb)) returning id as entry \gset
create temp table tried as
select r.role_, r.who, a.what, pg_temp.does(coalesce(r.who, 'own'), a.sql, r.role_) as said
  from (values ('anon', null), ('service_role', null), ('authenticated', 'own'), ('authenticated', 'adm'), ('authenticated', 'man'), ('authenticated', 's1'), ('authenticated', 'stock')) r(role_, who),
       (values ('insert', format('insert into public.audit_logs(table_name, record_id, action, new_data) values (''invoices'', %L, ''invoice_fulfilled_from_warehouse'', ''{}'')', pg_temp.fx('f3'))),
               ('update', format('update public.audit_logs set new_data = ''{}'' where id = %L', :'entry')), ('delete', format('delete from public.audit_logs where id = %L', :'entry')), ('truncate', 'truncate public.audit_logs'),
               ('write_audit', format('select public.write_audit(''invoices'', %L::uuid, ''invoice_fulfilled_from_warehouse'', null::jsonb, ''{}''::jsonb)', pg_temp.fx('f3'))),
               ('write_audit_ex', format('select public.write_audit_ex(''invoices'', %L::uuid, ''invoice_fulfilled_from_warehouse'', null::jsonb, ''{}''::jsonb, ''inventory'', null::text, null::uuid)', pg_temp.fx('f3')))) a(what, sql);
select pg_temp.check((select count(*) from tried) = 42 and not exists (select 1 from tried where said !~ case when what like 'write%' then '^permission denied for function ' || what || '$' else '^permission denied for table audit_logs$' end),
  'G1 the Audit Log takes no line, change or removal from any login (Owner, Admin, Manager, Staff, Inventory Manager), from nobody signed in or from the server''s key; nor do its two writers (' || coalesce((select string_agg(distinct role_ || coalesce(' ' || who, '') || ' ' || what || ': ' || said, '; ') from tried where said !~ '^permission denied'), 'all refused') || ')');
create function pg_temp.owner_does(p_sql text) returns text language plpgsql as $$ begin execute p_sql; return 'done'; exception when others then return sqlerrm; end $$;
select pg_temp.check(pg_temp.owner_does(format('update audit_logs set new_data = ''{}'' where id = %L', :'entry')) = 'The Audit Log keeps every entry: it cannot be changed.' and pg_temp.owner_does(format('delete from audit_logs where id = %L', :'entry')) = 'The Audit Log keeps every entry: it cannot be deleted.'
  and pg_temp.owner_does('truncate audit_logs') like 'The Audit Log keeps every entry%', 'G2 an entry is not changed or removed by the table''s owner either');
select pg_temp.check((select string_agg(p.oid::regprocedure::text, ', ') from pg_proc p where p.pronamespace <> pg_my_temp_schema() and p.prosrc like '%invoice_fulfilled_from_warehouse%') = 'trg_fulfil_from_warehouse()' and not has_function_privilege('authenticated', 'public.trg_fulfil_from_warehouse()', 'execute'),
  'G3 one function writes such an entry, and it is a trigger nobody can call');

\if :with_572
-- ═════ K  Putting it in, and taking it out ═════
create temp table mine as select oid::regprocedure::text as f, oid from pg_proc where oid in ('public.correct_invoice(uuid,jsonb,jsonb,text,uuid)'::regprocedure, 'public.create_exchange_invoice(uuid)'::regprocedure, 'public.set_invoice_affiliate(uuid,uuid)'::regprocedure,
  'public.set_invoice_fulfilment_warehouse(uuid,uuid)'::regprocedure, 'public.trg_fulfil_from_warehouse()'::regprocedure);
create function pg_temp.texts() returns text language sql as $$ select string_agg(md5(pg_get_functiondef(oid)), ' ' order by f collate "C") from mine $$;
create function pg_temp.settings() returns text language sql as $$ select string_agg(p.oid::regprocedure || ' ' || p.proacl::text || ' ' || p.proowner::regrole || ' ' || p.prosecdef || ' ' || p.provolatile::text || ' ' || coalesce(p.proconfig::text, '-'), ' ' order by m.f collate "C") from mine m join pg_proc p on p.oid = m.oid $$;
create function pg_temp.others() returns text language sql as $$ select md5(string_agg(md5(pg_get_functiondef(p.oid)) || p.proacl::text, ' ' order by p.oid)) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind in ('f', 'p') and p.oid not in (select oid from mine) $$;
create temp table kept as select pg_temp.texts() as with_572, pg_temp.settings() as rights, pg_temp.others() as others;
set local lock_timeout = '5s';
savepoint k;
\set ON_ERROR_STOP off
\ir ../../../supabase/572_warehouse_sends_once_own_payments_none_stays_none.sql
\set said :LAST_ERROR_MESSAGE
rollback to k;
\set ON_ERROR_STOP on
select pg_temp.check(:'said' = '572: it, or a part of it, is in already. Nothing was changed.', 'K1 a second time is refused');
savepoint k;
\ir ../undo-572.sql
select pg_temp.texts() = '28872e80376645ff50f81b21b8897ba7 127080bc404a20b734c073a67633efb8 4b0274f8b7a070fd7d3617c7765a5bb9 c05b9a969e052f0cf6eb99f4d99d8d43 e3a4f5516c7ec000333e6e1735afb892'
   and pg_temp.settings() = rights and pg_temp.others() = others as ok, pg_temp.play('order pr; wh; pay 40; fix -10; fix 10') as said from kept \gset k_
\set ON_ERROR_STOP off
\ir ../undo-572.sql
\set said :LAST_ERROR_MESSAGE
rollback to k;
\set ON_ERROR_STOP on
select pg_temp.check(:'k_ok', 'K2 the undo puts 570''s five functions back, their rights and settings and every other function untouched');
select pg_temp.check(:'k_said' = 'W-2 S1, 2 sends', 'K2 and a payment put down and up sends again (the fault): ' || :'k_said');
select pg_temp.check(:'said' = 'undo-572: 572, or a part of it, is not in. Nothing was changed.', 'K3 a second undo is refused');
savepoint k;
\ir ../undo-572.sql
\ir ../../../supabase/572_warehouse_sends_once_own_payments_none_stays_none.sql
select pg_temp.check(pg_temp.texts() = with_572 and pg_temp.settings() = rights and pg_temp.others() = others, 'K4 in again after the undo, the same') from kept;
rollback to k;
-- 572 was used, then taken out: a, sent and paid; b, sent and cancelled; c, sent and its payment put down; d, a warehouse chosen and nothing
-- paid; e, sent, cancelled, reopened part-paid, and the second warehouse chosen; f, as a, and deleted since.
savepoint k;
create function pg_temp.used(k text, p_steps text) returns text language plpgsql as $$ declare st text; said text; w int; v int; s int; begin  -- the steps that make k; or more steps on it, and what the two warehouses and the store have more or less after them
  if pg_temp.fx(k) is null then said := pg_temp.play(p_steps); perform pg_temp.putx(k, pg_temp.fx('inv')); return said; end if;
  perform pg_temp.putx('inv', pg_temp.fx(k)); w := pg_temp.has('wh', 'pr'); v := pg_temp.has('wh2', 'pr'); s := pg_temp.has('st', 'pr');
  foreach st in array string_to_array(p_steps, '; ') loop said := pg_temp.step(st); exit when said is not null; end loop;
  return coalesce(said || ', ', '') || 'W' || pg_temp.has('wh', 'pr') - w || ' V' || pg_temp.has('wh2', 'pr') - v || ' S' || pg_temp.has('st', 'pr') - s; end $$;
create function pg_temp.froms() returns text language sql as $$ select string_agg(right(x.k, 1) || ' ' || coalesce((select replace(name, 'X572 ', '') from warehouses w where w.id = i.fulfil_warehouse_id), 'the store'), ', ' order by x.k) from fx x join invoices i on i.id = x.v where x.k like 'u/%' $$;
create temp table days as select k, pg_temp.used(k, steps) as said, want from (values ('u/a', 'order pr; wh; pay 40', 'W-1 S0, 1 send'), ('u/b', 'order pr; wh; pay 40; cancel', 'W-1 S1, 1 send, cancelled'), ('u/c', 'order pr; wh; pay 40; fix -10', 'W-1 S0, 1 send, partially_paid'),
  ('u/d', 'order pr; wh', 'W0 S0, 0 sends, unpaid'), ('u/e', 'order pr; wh; pay 40; cancel; money 10; reopen; wh2', 'W-1 S1, 1 send, partially_paid'), ('u/f', 'order pr; wh; pay 40', 'W-1 S0, 1 send')) y(k, steps, want);
update invoices set deleted_at = now() where id = pg_temp.fx('u/f');
create function pg_temp.but_from() returns text language sql as $$ select md5((select string_agg((to_jsonb(i) - 'fulfil_warehouse_id')::text, '|' order by i.id) from invoices i where store_id = pg_temp.fx('st')) || (select count(*) from audit_logs) || (select count(*) from stock_movements)
  || (select string_agg(x::text, '|' order by x::text collate "C") from store_inventory x where store_id = pg_temp.fx('st')) || (select string_agg(x::text, '|' order by x::text collate "C") from warehouse_inventory x where warehouse_id in (pg_temp.fx('wh'), pg_temp.fx('wh2')))) $$;
select pg_temp.froms() as from_before, pg_temp.but_from() as rest_before \gset
\ir ../undo-572.sql
select pg_temp.froms() as from_after, pg_temp.but_from() as rest_after, current_setting('undo572.fulfil_from') as named \gset
select pg_temp.check((select bool_and(said = want) from days) and :'from_before' = 'a Warehouse, b Warehouse, c Warehouse, d Warehouse, e Second Warehouse, f Warehouse' and :'from_after' = 'a the store, b the store, c the store, d Warehouse, e Second Warehouse, f the store',
  'K8 the undo sets "Fulfil from" back where that warehouse has sent, settled, cancelled and deleted ones too, and nowhere else (' || :'from_after' || ')');
select pg_temp.check(:'rest_before' = :'rest_after', 'K8 and nothing else of any invoice, no stock, no entry');
select pg_temp.check((select bool_and((position(i.invoice_no || ' (' in :'named') > 0) = (x.k in ('u/a', 'u/b', 'u/c', 'u/f'))) from fx x join invoices i on i.id = x.v where x.k like 'u/%') and :'named' like '%(cancelled, X572 Warehouse)%' and :'named' like '%(paid, deleted, X572 Warehouse)%',
  'K8 it names them, with their status and warehouse');
create temp table later as select k, pg_temp.used(k, steps) as said, want from (values ('u/a', 'fix -10; fix 10', 'W0 V0 S0'), ('u/b', 'reopen', 'W0 V0 S-1'), ('u/c', 'fix 10', 'W0 V0 S0'), ('u/d', 'pay', 'W-1 V0 S0'), ('u/e', 'pay', 'W0 V-1 S0')) y(k, steps, want);
select pg_temp.check((select bool_and(said = want) from later), 'K9 with 570''s text then: a down and up moves nothing, b reopened comes from the store, c paid again moves nothing, d and e are sent, once, by the warehouse chosen (' || (select string_agg(right(k, 1) || ' ' || said, ', ' order by k) from later) || ')');
\set ON_ERROR_STOP off
\ir ../../../supabase/572_warehouse_sends_once_own_payments_none_stays_none.sql
\set said :LAST_ERROR_MESSAGE
rollback to k;
\set ON_ERROR_STOP on
select pg_temp.check(:'said' ~ '^572: a warehouse was used on invoices since this was tested \(2 sent without a list', 'K9 after those two sends 572 does not go in as it is: ' || :'said');
savepoint k;
\ir ../undo-572.sql
do $$ begin execute replace(pg_get_functiondef('public.create_exchange_invoice(uuid)'::regprocedure), 'v_n integer;', 'v_n integer; /* another change */'); end $$;
\set ON_ERROR_STOP off
\ir ../../../supabase/572_warehouse_sends_once_own_payments_none_stays_none.sql
\set said :LAST_ERROR_MESSAGE
rollback to k;
\set ON_ERROR_STOP on
select pg_temp.check(:'said' ~ '^572: public.create_exchange_invoice\(uuid\) is not the one this was tested with', 'K5 a function changed by something else is left alone: ' || :'said');
savepoint k;
\ir ../undo-572.sql
grant execute on function public.create_exchange_invoice(uuid) to authenticated;
\set ON_ERROR_STOP off
\ir ../../../supabase/572_warehouse_sends_once_own_payments_none_stays_none.sql
\set said :LAST_ERROR_MESSAGE
rollback to k;
\set ON_ERROR_STOP on
select pg_temp.check(:'said' ~ '^572: the rights on public.create_exchange_invoice\(uuid\) are not as tested', 'K5 so is one anybody could call: ' || :'said');
savepoint k;
\ir ../undo-572.sql
drop trigger fulfil_from_warehouse on public.invoices;
create trigger fulfil_from_warehouse after update of status on public.invoices for each row execute function public.trg_fulfil_from_warehouse();
\set ON_ERROR_STOP off
\ir ../../../supabase/572_warehouse_sends_once_own_payments_none_stays_none.sql
\set said :LAST_ERROR_MESSAGE
rollback to k;
\set ON_ERROR_STOP on
select pg_temp.check(:'said' ~ '^572: the trigger fulfil_from_warehouse on public.invoices is not as tested', 'K5 so is another trigger: ' || :'said');
-- A warehouse used before 572 is in: an entry with no list (as before 572), or one chosen and nothing sent yet.
savepoint k;
\ir ../undo-572.sql
select pg_temp.play('order pr; wh; pay 40') as old \gset
select invoice_no as sent_no from invoices where id = pg_temp.fx('inv') \gset
\set ON_ERROR_STOP off
\ir ../../../supabase/572_warehouse_sends_once_own_payments_none_stays_none.sql
\set said :LAST_ERROR_MESSAGE
rollback to k;
\set ON_ERROR_STOP on
select pg_temp.check(:'said' ~ '^572: a warehouse was used on invoices since this was tested \(1 sent without a list', 'K6 a send from before 572 stops it: ' || :'said');
select pg_temp.check(position(:'sent_no' || ' (paid, sent)' in :'said') > 0, 'K6 and it says which invoice');
savepoint k;
\ir ../undo-572.sql
alter table public.audit_logs disable trigger audit_logs_keep_every_entry;
delete from public.audit_logs where action = 'invoice_fulfilled_from_warehouse';
\set ON_ERROR_STOP off
savepoint kk;
\ir ../../../supabase/572_warehouse_sends_once_own_payments_none_stays_none.sql
\set said :LAST_ERROR_MESSAGE
rollback to kk;
\set ON_ERROR_STOP on
update public.invoices set fulfil_warehouse_id = null where fulfil_warehouse_id is not null;
select pg_temp.play('order pr; wh') as chosen \gset
select invoice_no as chosen_no from invoices where id = pg_temp.fx('inv') \gset
\set ON_ERROR_STOP off
savepoint kk;
\ir ../../../supabase/572_warehouse_sends_once_own_payments_none_stays_none.sql
\set said1 :LAST_ERROR_MESSAGE
rollback to kk;
\set ON_ERROR_STOP on
select set_invoice_fulfilment_warehouse(pg_temp.fx('inv'), null);
-- one that was cancelled, and one deleted, before anything was paid
select pg_temp.play('order pr; wh; cancel') as cancelled, pg_temp.play('order pr; wh') as deleted \gset
update public.invoices set deleted_at = now() where id = pg_temp.fx('inv');
select count(*) as left_over from public.invoices where fulfil_warehouse_id is not null \gset
\set ok f
\set ON_ERROR_STOP off
\ir ../../../supabase/572_warehouse_sends_once_own_payments_none_stays_none.sql
select pg_temp.texts() = with_572 as ok from kept \gset
rollback to k;
\set ON_ERROR_STOP on
select pg_temp.check(:'said' ~ '^572: a warehouse was used on invoices since this was tested \(0 sent without a list', 'K7 so does a warehouse chosen on an invoice: ' || :'said');
select pg_temp.check(position('1 with "Fulfil from" set): ' || :'chosen_no' || ' (unpaid, not sent yet). ' in :'said1') > 0 and :'said1' like '%set "Fulfil from" back to this store''s stock, run this again%', 'K7 it says which, and what to do: ' || :'said1');
select pg_temp.check(:'ok' and :left_over = 2, 'K7 set back, it goes in, as with none chosen and none sent, which was production''s state on 25 Dec 2026; one cancelled and one deleted before anything was sent do not stop it');
\endif

set constraints all immediate;
\o
-- The two counters are sequences: they count a check also where its row was rolled back.
select case when s.is_called or exists (select 1 from failed) then 'FAILED' else 'ALL PASSED' end as warehouse_once_own_payments_none_572, c.last_value as checks, (select count(*) from failed) as failed_checks from pg_temp.checks c, pg_temp.failed_n_seq s;
do $$ begin if exists (select 1 from failed) or (select is_called from pg_temp.failed_n_seq) then raise exception 'not every check passed'; end if; end $$;
rollback;
