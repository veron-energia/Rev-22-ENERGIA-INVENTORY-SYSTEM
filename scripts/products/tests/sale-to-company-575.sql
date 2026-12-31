-- 575: a product whose sale goes to the company (the Owner, 30 Dec 2026). Reports > Sales by Service Staff.
--
--   A  The box: Owner only on both paths (a changed value on a product that exists, a product added with it on: Manager,
--      Inventory Manager and Staff refused; a key sent as it is passes), the audit entry, the months a tick or an untick counts
--      from (never before January 2027), the rights of the table and of the functions.
--   B  Before anything is ticked: every answer of the report and every row of the ledger exactly as before 575.
--   C  Per invoice, over all time: the company's part and the staff's: one ticked product alone; with other items; two service
--      staff; none (the creator); part payments; a payment corrected (amount, method, date, split; the reversal mirrors it); a
--      line refund on each side; a whole refund; a cancellation; an invoice discount and a line discount; a special product; a
--      promotion with a ticked item, a nested one, a chosen product, a chosen promotion, one without any priced item; paid partly
--      with wallet credit; a December invoice paid in January; ticked, unticked, ticked again over three months; another store.
--   D  The report for every period and both stores: revenue = staff + late fees + company, "difference" 0, the same revenue as
--      before 575, the company's figures; old periods (to 31 Dec 2026, every store) exactly as before; only invoices with such
--      lines are read; commission_instalment_backfill's review exactly as before.
--   E  A refund after which the invoice's money is 0: each side ends at 0 (the rule alone, the status set back by hand).
--   F  Undo: the functions exactly as before (fingerprint), the report as before.
--
-- Every name is invented; emails are @example.com and phones are ACMA's fictional mobile range. Disposable local database only;
-- everything is rolled back. 575 is installed by the suite (a history row for 574 is added where the copy lacks it).
--   psql -X -f scripts/products/tests/sale-to-company-575.sql      (-v mig=<file>: install that file instead, for deliberate breaks)
\set ON_ERROR_STOP on
select current_database() = 'postgres' as on_hosted \gset
\if :on_hosted
do $$ begin raise exception 'not run: a database named postgres may be a hosted project''s'; end $$;
\endif
\o /dev/null
begin;
set local statement_timeout = '300s';
set local lock_timeout = '10s';
select to_regclass('public.product_sale_to_company_months') is not null as has_575 \gset
\if :has_575
do $$ begin raise exception 'not run: 575 is in already; this suite installs it itself'; end $$;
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
  perform set_config('request.jwt.claims', json_build_object('sub', coalesce(p, pg_temp.fx('own')), 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', coalesce(p, pg_temp.fx('own'))::text, true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);
end $$;
create function pg_temp.err(q text) returns text language plpgsql as $$
begin execute q; return null; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
create function pg_temp.p(key text, qty int default 1, extra jsonb default '{}') returns jsonb language sql as
$$ select jsonb_build_object('kind', 'product', 'product_id', pg_temp.fx(key), 'quantity', qty) || extra $$;
create function pg_temp.promo(key text, qty int default 1, sel jsonb default null) returns jsonb language sql as
$$ select jsonb_strip_nulls(jsonb_build_object('kind', 'promotion', 'promotion_id', pg_temp.fx(key), 'quantity', qty, 'selections', sel)) $$;
-- an invoice, made today (no invoice can be dated later) and then dated p_date; with what the company and the staff should end with
create table pg_temp.expect(k text primary key, inv uuid, store text, d date, company numeric, staff numeric);
create function pg_temp.sell(p_key text, p_store text, p_lines jsonb, p_date date, p_company numeric, p_staff numeric,
                             p_staff_ids jsonb default null, p_opts jsonb default '{}') returns uuid language plpgsql as $$
declare inv uuid;
begin
  inv := create_invoice_with_details(pg_temp.fx(p_store), pg_temp.fx('c1'), p_lines,
           jsonb_build_object('business_date', sg_today()::text,
                              'service_staff', coalesce(p_staff_ids, jsonb_build_array(pg_temp.fx('s1')::text, pg_temp.fx('s2')::text))) || p_opts);
  update invoices set business_date = p_date where id = inv;
  insert into pg_temp.expect values (p_key, inv, p_store, p_date, p_company, p_staff);
  perform pg_temp.putx(p_key, inv);
  return inv;
end $$;
create temp table fx_pay(v2 uuid);
create function pg_temp.pay(p_inv uuid, p_amount numeric, p_method text default 'cash') returns uuid language plpgsql as $$
declare v uuid;
begin
  perform record_invoice_payment(p_inv, jsonb_build_array(jsonb_build_object('payment_method_id', pg_temp.fx(p_method), 'amount', p_amount)), gen_random_uuid());
  select id into v from invoice_payments where invoice_id = p_inv and entry_kind = 'receipt' and amount = p_amount
   and id not in (select v2 from fx_pay) order by id limit 1;
  insert into fx_pay values (v);
  return v;
end $$;
create function pg_temp.line(p_inv uuid, p_product text) returns uuid language sql as
$$ select id from invoice_items where invoice_id = p_inv and product_id = pg_temp.fx(p_product) order by id limit 1 $$;
-- a refund of some lines from the given payments, each unit of those lines back on the shelf
create function pg_temp.refund(p_inv uuid, p_lines jsonb, p_sources jsonb) returns void language plpgsql as $$
begin
  perform refund_invoice_recorded(p_inv, p_lines, p_sources,
    coalesce((select jsonb_agg(jsonb_build_object('movement_id', o->>'movement_id', 'sellable_quantity', (o->>'quantity')::int - coalesce((o->>'resolved_quantity')::int, 0)))
                from jsonb_array_elements(invoice_refund_options(p_inv)->'stock') o
               where (o->>'quantity')::int > coalesce((o->>'resolved_quantity')::int, 0)
                 and (o->>'product_id')::uuid in (select ii.product_id from invoice_items ii, jsonb_array_elements(p_lines) l
                                                   where ii.id = (l->>'invoice_item_id')::uuid)), '[]'::jsonb),
    'X575 refund', gen_random_uuid());
end $$;
create function pg_temp.co(p_inv uuid) returns numeric language sql as
$$ select coalesce(sum(amount), 0) from invoice_staff_sales_ledger() where invoice_id = p_inv and attribution = 'company' $$;
create function pg_temp.st(p_inv uuid) returns numeric language sql as
$$ select coalesce(sum(amount), 0) from invoice_staff_sales_ledger() where invoice_id = p_inv and attribution <> 'company' $$;
-- the report: 13 periods, for every store and each fixture store (39 answers)
create function pg_temp.answers() returns table(f date, t date, st uuid, r jsonb) language sql as $$
  select q.f, q.t, s.id, report_sales_by_service_staff(q.f, q.t, s.id)
    from (select d::date as f, (d + interval '1 month - 1 day')::date as t from generate_series(date '2026-08-01', date '2027-04-01', interval '1 month') d
          union all select null, null union all select null, date '2026-12-31' union all select date '2026-08-01', date '2026-12-31'
          union all select date '2027-01-01', null) q
   cross join (select null::uuid as id union all select pg_temp.fx('st') union all select pg_temp.fx('st2')) s $$;
create function pg_temp.ledger_revenue(p_store uuid, p_from date, p_to date) returns numeric language sql as
$$ select coalesce(sum(l.amount), 0) from invoice_sales_ledger() l join invoices i on i.id = l.invoice_id
    where (p_store is null or i.store_id = p_store) and (p_from is null or l.sales_date >= p_from) and (p_to is null or l.sales_date <= p_to) $$;

-- ── An invented shop ──────────────────────────────────────────────────────────────────────────────────────────────
do $$
declare u uuid; v uuid; x record; st uuid; st2 uuid; wh uuid; pr uuid; g uuid;
begin
  insert into app_settings default values on conflict do nothing;
  for x in select * from (values ('own', 'X575 Owner', 'owner'), ('man', 'X575 Manager', 'manager'), ('im', 'X575 Stock Keeper', 'inventory_manager'),
                                 ('s1', 'X575 Staff One', 'staff'), ('s2', 'X575 Staff Two', 'staff')) y(k, n, r) loop
    insert into auth.users(id, email) values (gen_random_uuid(), 'x575-' || x.k || '@example.com') returning id into u;
    insert into profiles(id, full_name, email, role) values (u, x.n, 'x575-' || x.k || '@example.com', x.r::user_role);
    perform pg_temp.putx(x.k, u);
  end loop;
  perform pg_temp.as_user(null);
  insert into stores(name, code, country_code) values ('X575 Centre', 'X575C', 'SG') returning id into st; perform pg_temp.putx('st', st);
  insert into stores(name, code, country_code) values ('X575 Kiosk', 'X575K', 'SG') returning id into st2; perform pg_temp.putx('st2', st2);
  insert into user_store_assignments(user_id, store_id) select pg_temp.fx(k), s from unnest(array['man', 'im', 's1', 's2']) k, unnest(array[st, st2]) s;
  insert into payment_methods(name, is_active) values ('X575 Cash', true) returning id into v; perform pg_temp.putx('cash', v);
  insert into payment_methods(name, is_active) values ('X575 Card', true) returning id into v; perform pg_temp.putx('card', v);
  insert into payment_methods(name, is_active, is_wallet_credit) values ('X575 Wallet', true, true) returning id into v; perform pg_temp.putx('wallet', v);
  insert into customers(full_name, phone) values ('X575 Customer One', '+61491570151') returning id into v; perform pg_temp.putx('c1', v);
  -- T (to be ticked) 100, N 60, N2 60.01, N50 50, U (ticked, unticked, ticked again) 80; T2 ticked, without a price anywhere
  for x in select * from (values ('T', 'X575 Tonic', 100), ('N', 'X575 Napkin', 60), ('N2', 'X575 Needle', 60.01), ('N50', 'X575 Nutmeg', 50),
                                 ('U', 'X575 Urn', 80), ('T2', 'X575 Twine', 0)) y(k, n, p) loop
    insert into products(name, sku, product_type) values (x.n, 'X575-' || x.k, 'own') returning id into v; perform pg_temp.putx(x.k, v);
    insert into store_inventory(store_id, product_id, current_qty) values (st, v, 1000), (st2, v, 1000);
    if x.p > 0 then perform set_product_prices(s, v, x.p, x.p, 'available') from unnest(array[st, st2]) s; end if;
  end loop;
  -- a machine sold from the Special page at 500
  insert into warehouses(name, code) values ('X575 Store Room', 'X575W') returning id into wh;
  insert into products(name, sku, product_type) values ('X575 Massager', 'X575-M', 'own') returning id into v; perform pg_temp.putx('M', v);
  insert into special_products(name, sku, sale_price, rate_month, is_active, product_id) values ('X575 Massager', 'X575-SP', 500, 50, true, v) returning id into v;
  perform pg_temp.putx('SP', v);
  insert into special_product_stock(special_product_id, warehouse_id, current_qty) values (v, wh, 10);
  -- PR1: T + N for 120. PR2: PR1 inside + N, for 150. PR3: N + a pick of T or N, for 90. PR4: N + a pick of a promotion (PR1), for 130.
  -- PR5: T2 (no price) and a typed treatment, for 40.
  for x in select * from (values ('PR1', 120), ('PR2', 150), ('PR3', 90), ('PR4', 130), ('PR5', 40)) y(k, p) loop
    insert into promotions(name, code, promo_type, fixed_price, is_active) values ('X575 Set ' || x.k, 'X575-' || x.k, 'bundle', x.p, true) returning id into pr;
    perform pg_temp.putx(x.k, pr); perform set_promotion_price_all_stores(pr, x.p, true);
  end loop;
  perform add_promotion_item(pg_temp.fx('PR1'), 'product', p_product_id => pg_temp.fx('T'), p_quantity => 1);
  perform add_promotion_item(pg_temp.fx('PR1'), 'product', p_product_id => pg_temp.fx('N'), p_quantity => 1);
  insert into promotion_items(promotion_id, item_type, child_promotion_id, quantity) values (pg_temp.fx('PR2'), 'promotion', pg_temp.fx('PR1'), 1);
  perform add_promotion_item(pg_temp.fx('PR2'), 'product', p_product_id => pg_temp.fx('N'), p_quantity => 1);
  perform add_promotion_item(pg_temp.fx('PR3'), 'product', p_product_id => pg_temp.fx('N'), p_quantity => 1);
  insert into promotion_choice_groups(promotion_id, label, item_kind, choose_qty) values (pg_temp.fx('PR3'), 'X575 Pick', 'product', 1) returning id into g;
  perform pg_temp.putx('PR3.g', g);
  insert into promotion_choice_options(group_id, product_id) values (g, pg_temp.fx('T')), (g, pg_temp.fx('N'));
  perform add_promotion_item(pg_temp.fx('PR4'), 'product', p_product_id => pg_temp.fx('N'), p_quantity => 1);
  insert into promotion_choice_groups(promotion_id, label, item_kind, choose_qty) values (pg_temp.fx('PR4'), 'X575 Prize', 'promotion', 1) returning id into g;
  perform pg_temp.putx('PR4.g', g);
  insert into promotion_choice_options(group_id, child_promotion_id) values (g, pg_temp.fx('PR1'));
  insert into promotion_items(promotion_id, item_type, product_id, quantity) values (pg_temp.fx('PR5'), 'product', pg_temp.fx('T2'), 1);
  insert into promotion_items(promotion_id, item_type, treatment_name, quantity) values (pg_temp.fx('PR5'), 'treatment', 'X575 Typed Rub', 1);
  insert into vouchers(name, code, voucher_kind, discount_amount, qty_type, is_active) values ('X575 16 off', 'X575-D16', 'fixed_discount', 16, 'unlimited', true) returning id into v;
  perform pg_temp.putx('D16', v);
end $$;

-- ── The sales (made before 575 goes in; none of it depends on 575) ──────────────────────────────────────────────
do $$
declare inv uuid; p1 uuid; p2 uuid; p3 uuid; jan constant date := date '2027-01-14'; feb constant date := date '2027-02-14';
        mar constant date := date '2027-03-14';
begin
  perform pg_temp.as_user(null);
  -- C1 alone; C2 with another item, two staff, an odd cent; C3 nobody under Served by (the Manager made it)
  perform pg_temp.pay(pg_temp.sell('C1', 'st', jsonb_build_array(pg_temp.p('T')), jan, 100, 0), 100);
  perform pg_temp.pay(pg_temp.sell('C2', 'st', jsonb_build_array(pg_temp.p('T'), pg_temp.p('N2')), jan, 100, 60.01), 160.01);
  perform pg_temp.as_user(pg_temp.fx('man'));
  inv := pg_temp.sell('C3', 'st', jsonb_build_array(pg_temp.p('T'), pg_temp.p('N')), jan, 100, 60, '[]'::jsonb);
  perform pg_temp.as_user(null);
  perform pg_temp.pay(inv, 160);
  -- C4 three part payments: 0.625 of 33.33, 66.67 and 60 = 20.83 + 41.67 + 37.50
  inv := pg_temp.sell('C4', 'st', jsonb_build_array(pg_temp.p('T'), pg_temp.p('N')), jan, 100, 60);
  perform pg_temp.pay(inv, 33.33); perform pg_temp.pay(inv, 66.67); perform pg_temp.pay(inv, 60);
  -- C5 corrections: amount (160 -> 150, then 10 more), method, date, split (160 -> 100, then 60 by card)
  inv := pg_temp.sell('C5a', 'st', jsonb_build_array(pg_temp.p('T'), pg_temp.p('N')), jan, 100, 60);
  p1 := pg_temp.pay(inv, 160); perform pg_temp.putx('C5a.pay', p1);
  perform correct_invoice_payment(p1, 150, sg_today(), pg_temp.fx('cash'), 'X575 wrong amount', gen_random_uuid());
  perform pg_temp.pay(inv, 10);
  inv := pg_temp.sell('C5b', 'st', jsonb_build_array(pg_temp.p('T'), pg_temp.p('N')), jan, 100, 60);
  p1 := pg_temp.pay(inv, 160); perform correct_invoice_payment(p1, 160, sg_today(), pg_temp.fx('card'), 'X575 wrong method', gen_random_uuid());
  inv := pg_temp.sell('C5c', 'st', jsonb_build_array(pg_temp.p('T'), pg_temp.p('N')), jan, 100, 60);
  p1 := pg_temp.pay(inv, 160); perform correct_invoice_payment(p1, 160, sg_today() - 1, pg_temp.fx('cash'), 'X575 wrong date', gen_random_uuid());
  inv := pg_temp.sell('C5d', 'st', jsonb_build_array(pg_temp.p('T'), pg_temp.p('N')), jan, 100, 60);
  p1 := pg_temp.pay(inv, 160); perform correct_invoice_payment(p1, 100, sg_today(), pg_temp.fx('cash'), 'X575 split', gen_random_uuid());
  perform pg_temp.pay(inv, 60, 'card');
  -- C6 the ticked line refunded; C7 the other line refunded; C8 everything refunded; C9 part paid and cancelled
  inv := pg_temp.sell('C6', 'st', jsonb_build_array(pg_temp.p('T'), pg_temp.p('N')), jan, 0, 60);
  p1 := pg_temp.pay(inv, 160);
  perform pg_temp.refund(inv, jsonb_build_array(jsonb_build_object('invoice_item_id', pg_temp.line(inv, 'T'), 'amount', 100)),
                         jsonb_build_array(jsonb_build_object('payment_id', p1, 'amount', 100)));
  inv := pg_temp.sell('C7', 'st', jsonb_build_array(pg_temp.p('T'), pg_temp.p('N')), jan, 100, 0);
  p1 := pg_temp.pay(inv, 160);
  perform pg_temp.refund(inv, jsonb_build_array(jsonb_build_object('invoice_item_id', pg_temp.line(inv, 'N'), 'amount', 60)),
                         jsonb_build_array(jsonb_build_object('payment_id', p1, 'amount', 60)));
  inv := pg_temp.sell('C8', 'st', jsonb_build_array(pg_temp.p('T'), pg_temp.p('N')), jan, 0, 0);
  p1 := pg_temp.pay(inv, 160);
  perform pg_temp.refund(inv, jsonb_build_array(jsonb_build_object('invoice_item_id', pg_temp.line(inv, 'T'), 'amount', 100),
                                                jsonb_build_object('invoice_item_id', pg_temp.line(inv, 'N'), 'amount', 60)),
                         jsonb_build_array(jsonb_build_object('payment_id', p1, 'amount', 160)));
  inv := pg_temp.sell('C9', 'st', jsonb_build_array(pg_temp.p('T'), pg_temp.p('N')), jan, 0, 0);
  perform pg_temp.pay(inv, 80);
  perform cancel_invoice_recorded(inv, 'X575 customer withdrew', gen_random_uuid());
  -- C10 a discount of 16 on the invoice: 90 and 54. C11 20 off the ticked line: 80 and 60.
  perform pg_temp.pay(pg_temp.sell('C10', 'st', jsonb_build_array(pg_temp.p('T'), pg_temp.p('N')), jan, 90, 54, null,
                                   jsonb_build_object('discount_voucher_id', pg_temp.fx('D16'))), 144);
  perform pg_temp.pay(pg_temp.sell('C11', 'st', jsonb_build_array(pg_temp.p('T', 1, '{"line_discount_type":"manual","line_discount_amount":20,"line_discount_reason":"X575 scuffed"}'),
                                                                  pg_temp.p('N')), jan, 80, 60), 140);
  -- C12 the machine from the Special page
  perform pg_temp.pay(pg_temp.sell('C12', 'st', jsonb_build_array(jsonb_build_object('kind', 'special_product', 'special_product_id', pg_temp.fx('SP'), 'quantity', 1),
                                                                  pg_temp.p('N')), jan, 500, 60), 560);
  -- C13 PR1: 120 x 100/160. C14 PR2: 150 x 100/220. C15 PR3 picking T: 90 x 100/160; C15b picking N. C16 PR4 picking PR1: 130 x 100/220.
  -- C16b PR5: no item with a price.
  perform pg_temp.pay(pg_temp.sell('C13', 'st', jsonb_build_array(pg_temp.promo('PR1')), jan, 75, 45), 120);
  perform pg_temp.pay(pg_temp.sell('C14', 'st', jsonb_build_array(pg_temp.promo('PR2')), jan, 68.18, 81.82), 150);
  perform pg_temp.pay(pg_temp.sell('C15', 'st', jsonb_build_array(pg_temp.promo('PR3', 1, jsonb_build_array(jsonb_build_object('group_id', pg_temp.fx('PR3.g'),
    'options', jsonb_build_array(jsonb_build_object('product_id', pg_temp.fx('T'), 'quantity', 1)))))), jan, 56.25, 33.75), 90);
  perform pg_temp.pay(pg_temp.sell('C15b', 'st', jsonb_build_array(pg_temp.promo('PR3', 1, jsonb_build_array(jsonb_build_object('group_id', pg_temp.fx('PR3.g'),
    'options', jsonb_build_array(jsonb_build_object('product_id', pg_temp.fx('N'), 'quantity', 1)))))), jan, 0, 90), 90);
  perform pg_temp.pay(pg_temp.sell('C16', 'st', jsonb_build_array(pg_temp.promo('PR4', 1, jsonb_build_array(jsonb_build_object('group_id', pg_temp.fx('PR4.g'),
    'options', jsonb_build_array(jsonb_build_object('child_promotion_id', pg_temp.fx('PR1'), 'quantity', 1)))))), jan, 59.09, 70.91), 130);
  perform pg_temp.pay(pg_temp.sell('C16b', 'st', jsonb_build_array(pg_temp.promo('PR5')), jan, 0, 40), 40);
  -- C17 a December invoice paid in January: shared as before. C18 60 of 160 paid with wallet credit: 0.625 of the 100 in money.
  perform pg_temp.pay(pg_temp.sell('C17', 'st', jsonb_build_array(pg_temp.p('T'), pg_temp.p('N')), date '2026-12-20', 0, 160), 160);
  inv := pg_temp.sell('C18', 'st', jsonb_build_array(pg_temp.p('T'), pg_temp.p('N')), jan, 62.50, 37.50);
  perform pg_temp.pay(inv, 100); p2 := pg_temp.pay(inv, 60);
  -- (a wallet payment as the report sees it: a payment by a method that is wallet credit)
  update invoice_payments set payment_method_id = pg_temp.fx('wallet') where id = p2;
  -- C19-C21 U: ticked in January, unticked in February, ticked again in March
  perform pg_temp.pay(pg_temp.sell('C19', 'st', jsonb_build_array(pg_temp.p('U'), pg_temp.p('N')), jan, 80, 60), 140);
  perform pg_temp.pay(pg_temp.sell('C20', 'st', jsonb_build_array(pg_temp.p('U'), pg_temp.p('N')), feb, 0, 140), 140);
  perform pg_temp.pay(pg_temp.sell('C21', 'st', jsonb_build_array(pg_temp.p('U'), pg_temp.p('N')), mar, 80, 60), 140);
  -- C22 the other store; C23 T in February
  perform pg_temp.pay(pg_temp.sell('C22', 'st2', jsonb_build_array(pg_temp.p('T')), jan, 100, 0), 100);
  perform pg_temp.pay(pg_temp.sell('C23', 'st', jsonb_build_array(pg_temp.p('T'), pg_temp.p('N')), feb, 100, 60), 160);
  -- Z: T + N50 paid 50 three times (0.6667 of each: 33.33, three times = 99.99); refund T (100), then N50 (50): refunded in full.
  inv := pg_temp.sell('Z', 'st', jsonb_build_array(pg_temp.p('T'), pg_temp.p('N50')), mar, 0, 0);
  p1 := pg_temp.pay(inv, 50); p2 := pg_temp.pay(inv, 50); p3 := pg_temp.pay(inv, 50);
  perform pg_temp.refund(inv, jsonb_build_array(jsonb_build_object('invoice_item_id', pg_temp.line(inv, 'T'), 'amount', 100)),
                         jsonb_build_array(jsonb_build_object('payment_id', p1, 'amount', 50), jsonb_build_object('payment_id', p2, 'amount', 50)));
  perform pg_temp.refund(inv, jsonb_build_array(jsonb_build_object('invoice_item_id', pg_temp.line(inv, 'N50'), 'amount', 50)),
                         jsonb_build_array(jsonb_build_object('payment_id', p3, 'amount', 50)));
  -- Every payment on its invoice's date (C17: 5 January), every refund a day later.
  update invoice_payments p set effective_at = ((case when e.k = 'C17' then date '2027-01-05' else e.d end)::timestamp + interval '12 hours') at time zone 'Asia/Singapore'
    from pg_temp.expect e where p.invoice_id = e.inv;
  update invoice_refunds r set created_at = r.created_at + ((e.d + 1) - sg_today()) * interval '1 day'
    from pg_temp.expect e where r.invoice_id = e.inv;
end $$;

-- What 575 must leave as it is: every answer, every ledger row, the review of earlier part payments (made to read the ledger:
-- part-payment commission switched off in this transaction).
select pg_temp.as_user(null);
create temp table before_answers as select * from pg_temp.answers();
create temp table before_ledger as select * from invoice_staff_sales_ledger();
update app_settings set instalment_commission_from = null where id = true;
create temp table before_backfill as select * from commission_instalment_backfill(false);
\o
\if :{?mig}
\i :mig
\else
insert into supabase_migrations.schema_migrations(version, name, statements)
select to_char(clock_timestamp() at time zone 'utc', 'YYYYMMDDHH24MISS'), '574_therapy_services_in_promotions', array['-- a history row for the suite']
 where (select name from supabase_migrations.schema_migrations order by version desc limit 1) is distinct from '574_therapy_services_in_promotions';
\ir ../../../supabase/575_a_product_whose_sale_goes_to_the_company.sql
\endif
\o /dev/null
select pg_temp.as_user(null);

-- ── B  Nothing ticked: exactly as before ──────────────────────────────────────────────────────────────────────────
do $$
begin
  perform pg_temp.as_user(null);
  perform pg_temp.check((select count(*) from pg_temp.answers() a join before_answers b on b.f is not distinct from a.f and b.t is not distinct from a.t
                          and b.st is not distinct from a.st and b.r = a.r) = 39 and (select count(*) from before_answers) = 39,
    'B1  nothing ticked: all 39 answers of the report exactly as before');
  perform pg_temp.check((select count(*) from (select * from before_ledger except all select * from invoice_staff_sales_ledger()) z) = 0
    and (select count(*) from (select * from invoice_staff_sales_ledger() except all select * from before_ledger) z) = 0,
    'B2  nothing ticked: every row of the ledger as before (' || (select count(*) from before_ledger) || ' rows)');
  perform pg_temp.check((select count(*) from company_sale_lines()) = 0, 'B3  nothing ticked: no invoice is read');
  perform pg_temp.check((select count(*) from products where sale_to_company) = 0, 'B4  no product is ticked by 575 itself');
end $$;

-- ── A  The box ───────────────────────────────────────────────────────────────────────────────────────────────────
do $$
declare e text; m date := greatest(date_trunc('month', sg_today()::timestamp)::date, date '2027-01-01'); v jsonb; n uuid; who text;
begin
  -- a changed value on a product that exists: refused for all but the Owner
  foreach who in array array['man', 'im', 's1'] loop
    perform pg_temp.as_user(pg_temp.fx(who));
    e := pg_temp.err(format('select save_product(%L, %L)', pg_temp.fx('T'), '{"sale_to_company": true}'));
    perform pg_temp.check(e like '42501 Only an%', format('A1  %s may not tick it on a product: %s', who, coalesce(e, 'saved')));
    -- a product added with it on
    e := pg_temp.err(format('select save_product(null, %L)', '{"name": "X575 New ' || who || '", "sku": "X575-NEW-' || who || '", "sale_to_company": true}'));
    perform pg_temp.check(e like '42501 Only an%' and not exists (select 1 from products where sku = 'X575-NEW-' || who),
      format('A2  %s may not add a product with it on: %s', who, coalesce(e, 'saved')));
  end loop;
  perform pg_temp.check((select count(*) from product_sale_to_company_months) = 0 and not (select sale_to_company from products where id = pg_temp.fx('T')),
    'A3  nothing was written by the refusals');
  -- the Owner ticks T, U, T2, the machine M
  perform pg_temp.as_user(null);
  perform save_product(pg_temp.fx(k), '{"sale_to_company": true}') from unnest(array['T', 'U', 'T2', 'M']) k;
  perform pg_temp.check((select count(*) from products where sale_to_company and id in (pg_temp.fx('T'), pg_temp.fx('U'), pg_temp.fx('T2'), pg_temp.fx('M'))) = 4
    and (select count(*) from product_sale_to_company_months where sale_to_company and month = m) = 4 and m >= date '2027-01-01'
    and (select count(*) from product_sale_to_company_months) = 4,
    'A4  the Owner ticks: from the 1st of ' || m || ' (this month, never before January 2027), nothing earlier');
  perform pg_temp.check((select a.old_data->>'sale_to_company' = 'false' and a.new_data->>'sale_to_company' = 'true' and a.action = 'product_updated'
                           from audit_logs a where a.table_name = 'products' and a.record_id = pg_temp.fx('T') order by a.created_at desc, a.id desc limit 1),
    'A5  in the audit log, old and new');
  perform save_product(pg_temp.fx('U'), '{"sale_to_company": false}');
  perform pg_temp.check((select string_agg(month || '=' || sale_to_company, ',') from product_sale_to_company_months where product_id = pg_temp.fx('U')) = m || '=false',
    'A6  unticked in the same month: one row, unticked');
  perform save_product(pg_temp.fx('U'), '{"sale_to_company": true}');
  perform pg_temp.check((select string_agg(month || '=' || sale_to_company, ',') from product_sale_to_company_months where product_id = pg_temp.fx('U')) = m || '=true',
    'A7  ticked again: one row, ticked');
  -- a Manager's save that leaves it as it is
  perform pg_temp.as_user(pg_temp.fx('man'));
  e := pg_temp.err(format('select save_product(%L, %L)', pg_temp.fx('T'), '{"description": "X575 kept", "sale_to_company": true}'));
  perform pg_temp.check(e is null and (select sale_to_company and description = 'X575 kept' from products where id = pg_temp.fx('T')),
    'A8  a Manager''s save sending it as it is: saved, still ticked: ' || coalesce(e, 'ok'));
  e := pg_temp.err(format('select save_product(%L, %L)', pg_temp.fx('T'), '{"description": "X575 kept again"}'));
  perform pg_temp.check(e is null and (select sale_to_company from products where id = pg_temp.fx('T')), 'A9  a Manager''s save leaving it out: still ticked');
  e := pg_temp.err(format('select save_product(%L, %L)', pg_temp.fx('T'), '{"sale_to_company": false}'));
  perform pg_temp.check(e like '42501 Only an%', 'A10 a Manager may not untick it either: ' || coalesce(e, 'saved'));
  e := pg_temp.err(format('select save_product(null, %L)', '{"name": "X575 New Two", "sku": "X575-NEW2", "sale_to_company": false}'));
  perform pg_temp.check(e is null and not (select sale_to_company from products where sku = 'X575-NEW2'), 'A11 a Manager adds one not ticked: ' || coalesce(e, 'ok'));
  perform pg_temp.as_user(null);
  v := save_product(null, '{"name": "X575 New Three", "sku": "X575-NEW3", "product_type": "no_commission", "sale_to_company": true}');
  n := (v->>'product_id')::uuid;
  perform pg_temp.check((select sale_to_company from products where id = n) and exists (select 1 from product_sale_to_company_months where product_id = n and month = m and sale_to_company),
    'A12 the Owner adds a ticked service (every product type): its month too');
  e := pg_temp.err(format('select save_product(%L, %L)', pg_temp.fx('T'), '{"sale_to_company": "yes"}'));
  perform pg_temp.check(e like '%Sale goes to the company must be ticked or not.%', 'A13 not true or false: refused: ' || coalesce(e, 'saved'));
  perform pg_temp.check(not has_table_privilege('authenticated', 'public.product_sale_to_company_months', 'select')
    and not has_table_privilege('anon', 'public.product_sale_to_company_months', 'select')
    and not has_table_privilege('authenticated', 'public.product_sale_to_company_months', 'insert')
    and (select relrowsecurity from pg_class where oid = 'public.product_sale_to_company_months'::regclass), 'A14 the months: no rights for anon or authenticated, row level security on');
  perform pg_temp.check(not has_function_privilege('authenticated', f, 'execute') and not has_function_privilege('anon', f, 'execute'),
    'A15 not callable by anon or authenticated: ' || f)
    from unnest(array['public.company_sale_lines()', 'public.promotion_company_value(uuid,uuid,numeric,date)', 'public.product_sale_to_company_in(uuid,date)',
                      'public.trg_product_sale_to_company_month()', 'public.invoice_staff_sales_ledger()']) f;
  perform pg_temp.check(has_function_privilege('authenticated', 'public.report_sales_by_service_staff(date,date,uuid)', 'execute')
    and not has_function_privilege('anon', 'public.report_sales_by_service_staff(date,date,uuid)', 'execute')
    and has_function_privilege('authenticated', 'public.save_product(uuid,jsonb,uuid[],uuid[])', 'execute')
    and not has_function_privilege('anon', 'public.save_product(uuid,jsonb,uuid[],uuid[])', 'execute'), 'A16 the report and save_product: rights as before');
  perform pg_temp.check((select bool_and(p.prosecdef and p.proconfig @> array['search_path=public, pg_temp']) from pg_proc p
                          where p.oid in ('public.company_sale_lines()'::regprocedure, 'public.promotion_company_value(uuid,uuid,numeric,date)'::regprocedure,
                                          'public.product_sale_to_company_in(uuid,date)'::regprocedure, 'public.trg_product_sale_to_company_month()'::regprocedure)),
    'A17 the new functions: security definer, search_path public, pg_temp');
  perform pg_temp.as_user(pg_temp.fx('s1'));
  perform pg_temp.check(pg_temp.err('select report_sales_by_service_staff(null, null, null)') like '%Only an Owner, Admin or Manager can view sales by service staff%',
    'A18 Staff may not read the report, as before');
  perform pg_temp.as_user(null);
end $$;

-- The months the sales need, as if the Owner had ticked in December: T, T2 and the machine from January; U January on, February off,
-- March on again. (A tick today counts from this month, A4; the suite must not depend on the day it runs.)
delete from product_sale_to_company_months where product_id in (select pg_temp.fx(k) from unnest(array['T', 'U', 'T2', 'M']) k);
insert into product_sale_to_company_months(product_id, month, sale_to_company)
select pg_temp.fx(k), date '2027-01-01', true from unnest(array['T', 'U', 'T2', 'M']) k
union all values (pg_temp.fx('U'), date '2027-02-01', false), (pg_temp.fx('U'), date '2027-03-01', true);
-- and the product with the most real sales before 2027 in this copy, ticked from January as well
insert into product_sale_to_company_months(product_id, month, sale_to_company)
select product_id, date '2027-01-01', true from (select ii.product_id from invoice_items ii join invoices i on i.id = ii.invoice_id
  where ii.line_kind = 'product' and i.business_date < date '2027-01-01' and ii.product_id not in (select v from fx)
  group by 1 order by count(*) desc, 1 limit 1) z;

-- ── C  Each sale ────────────────────────────────────────────────────────────────────────────────────────────────
do $$
declare x record; c numeric; s numeric;
begin
  perform pg_temp.as_user(null);
  for x in select * from pg_temp.expect order by k loop
    c := pg_temp.co(x.inv); s := pg_temp.st(x.inv);
    perform pg_temp.check(c = x.company and s = x.staff, format('C   %s: company %s (expected %s), staff %s (expected %s)', x.k, c, x.company, s, x.staff));
  end loop;
end $$;
do $$
declare v text;
begin
  perform pg_temp.as_user(null);
  perform pg_temp.check(not exists (select 1 from invoice_staff_sales_ledger() group by event_id having sum(amount) <> max(event_amount) or min(event_amount) <> max(event_amount)),
    'C30 every event: staff + company = its amount, to the cent');
  perform pg_temp.check(not exists (select 1 from invoice_staff_sales_ledger() l
      where l.attribution <> 'company' and l.invoice_id in (select inv from pg_temp.expect)
        and l.amount is distinct from (select s.share from invoice_sales_credit_split(l.invoice_id,
              l.event_amount - coalesce((select c.amount from invoice_staff_sales_ledger() c where c.event_id = l.event_id and c.attribution = 'company'), 0)) s
             where s.staff_id is not distinct from l.staff_id)),
    'C31 the staff share the rest exactly as invoice_sales_credit_split splits it');
  select string_agg(attribution || ':' || amount, ' ' order by amount desc) into v from invoice_staff_sales_ledger() where invoice_id = pg_temp.fx('C2');
  perform pg_temp.check(v = 'company:100.00 service_staff:30.01 service_staff:30.00', 'C32 two staff, an odd cent: ' || v);
  select string_agg(attribution || ':' || amount || ':' || coalesce((staff_id = pg_temp.fx('man'))::text, '-'), ' ' order by amount desc) into v
    from invoice_staff_sales_ledger() where invoice_id = pg_temp.fx('C3');
  perform pg_temp.check(v = 'company:100.00:- creator:60.00:true', 'C33 nobody under Served by: the creator has the rest: ' || v);
  perform pg_temp.check((select count(*) from invoice_staff_sales_ledger() where invoice_id = pg_temp.fx('C1') and attribution <> 'company') = 0
    and (select max(staff_count) from invoice_staff_sales_ledger() where invoice_id = pg_temp.fx('C1')) = 0
    and (select max(staff_count) from invoice_staff_sales_ledger() where invoice_id = pg_temp.fx('C2')) = 2,
    'C34 a ticked product alone: no staff row; staff_count counts staff rows only');
  perform pg_temp.check((select string_agg(amount::text, ' ' order by amount) from invoice_staff_sales_ledger() where invoice_id = pg_temp.fx('C4') and attribution = 'company') = '20.83 37.50 41.67',
    'C35 part payments: each its own share');
  perform pg_temp.check((select c.amount = -o.amount and o.amount = 100 from invoice_staff_sales_ledger() c, invoice_staff_sales_ledger() o, invoice_payments r
                          where r.corrects_payment_id = pg_temp.fx('C5a.pay') and r.entry_kind = 'correction_reversal'
                            and c.event_id = r.id and c.attribution = 'company' and o.event_id = pg_temp.fx('C5a.pay') and o.attribution = 'company'),
    'C36 a corrected payment: the reversal mirrors the payment''s company part');
  perform pg_temp.check((select string_agg(event_kind || ':' || amount, ' ' order by event_kind, amount) from invoice_staff_sales_ledger()
                          where invoice_id = pg_temp.fx('C6') and attribution = 'company') = 'receipt:100.00 refund:-100.00'
    and (select string_agg(event_kind || ':' || amount, ' ' order by event_kind, amount) from invoice_staff_sales_ledger()
          where invoice_id = pg_temp.fx('C7') and attribution = 'company') = 'receipt:100.00',
    'C37 refunds come off their own side');
  perform pg_temp.check((select count(*) from invoice_staff_sales_ledger() where invoice_id in (pg_temp.fx('C8'), pg_temp.fx('C9'), pg_temp.fx('Z'))) = 0,
    'C38 refunded in full, cancelled: out of the report as before');
  perform pg_temp.check((select count(*) from (select * from before_ledger where invoice_id = pg_temp.fx('C17')
                          except all select * from invoice_staff_sales_ledger() where invoice_id = pg_temp.fx('C17')) z) = 0
    and (select count(*) from invoice_staff_sales_ledger() where invoice_id = pg_temp.fx('C17')) = (select count(*) from before_ledger where invoice_id = pg_temp.fx('C17')),
    'C39 a December invoice paid in January: rows exactly as before');
  perform pg_temp.check((select count(distinct invoice_id) from company_sale_lines())
                        = (select count(*) from pg_temp.expect where k not in ('C8', 'C9', 'C15b', 'C17', 'Z'))
    and not exists (select 1 from company_sale_lines() c where c.invoice_id not in (select inv from pg_temp.expect)),
    'C40 only invoices of 2027 holding such a line are read (' || (select count(distinct invoice_id) from company_sale_lines()) || '); none of the real ones before 2027');
  perform pg_temp.check((select count(*) from (select * from before_ledger where invoice_id not in (select inv from pg_temp.expect)
                          except all select * from invoice_staff_sales_ledger() where invoice_id not in (select inv from pg_temp.expect)) z) = 0,
    'C41 every real invoice of this copy (before 2027, its most sold product ticked): its rows exactly as before');
end $$;

-- ── D  The report ──────────────────────────────────────────────────────────────────────────────────────────────
do $$
declare x record; r jsonb; bad int := 0; bad_old int := 0; bad_rev int := 0; n int := 0; exp numeric;
begin
  perform pg_temp.as_user(null);
  for x in select a.*, b.r as was from pg_temp.answers() a join before_answers b on b.f is not distinct from a.f and b.t is not distinct from a.t and b.st is not distinct from a.st loop
    n := n + 1;
    if (x.r->>'difference')::numeric <> 0
       or (x.r->>'revenue')::numeric <> (x.r->>'staff_total')::numeric + (x.r->>'late_fees_not_credited')::numeric + coalesce((x.r->>'company_total')::numeric, 0)
                                        - (x.r->>'backfill_in')::numeric + (x.r->>'backfill_out')::numeric then bad := bad + 1; end if;
    if (x.r->>'revenue')::numeric <> (x.was->>'revenue')::numeric or (x.r->>'revenue')::numeric <> pg_temp.ledger_revenue(x.st, x.f, x.t) then bad_rev := bad_rev + 1; end if;
    if x.t is not null and x.t <= date '2026-12-31' and x.r <> x.was then bad_old := bad_old + 1; end if;
  end loop;
  perform pg_temp.check(n = 39 and bad = 0, format('D1  revenue = staff + late fees + company, difference 0: %s of %s answers wrong', bad, n));
  perform pg_temp.check(bad_rev = 0, format('D2  the same revenue as before 575, = the revenue ledger: %s of %s differ', bad_rev, n));
  perform pg_temp.check(bad_old = 0, format('D3  every period to 31 Dec 2026 (every store): exactly as before (%s differ)', bad_old));
  for x in select * from (values ('st', date '2027-01-01', date '2027-01-31'), ('st', date '2027-02-01', date '2027-02-28'), ('st', date '2027-03-01', date '2027-03-31'),
                                 ('st2', date '2027-01-01', date '2027-01-31'), ('st', null, null)) y(s, f, t) loop
    r := report_sales_by_service_staff(x.f, x.t, pg_temp.fx(x.s));
    select coalesce(sum(e.company), 0) into exp from pg_temp.expect e where e.store = x.s and (x.f is null or e.d between x.f and x.t);
    perform pg_temp.check((r->>'company_total')::numeric = exp and (r->'company'->>'shared_sales')::numeric = exp and (r->>'difference')::numeric = 0,
      format('D4  %s %s..%s: company %s (expected %s), difference %s', x.s, x.f, x.t, r->>'company_total', exp, r->>'difference'));
  end loop;
  r := report_sales_by_service_staff(date '2027-01-01', date '2027-01-31', pg_temp.fx('st'));
  perform pg_temp.check((r->'company'->>'invoices_served')::int = (select count(*) from pg_temp.expect where store = 'st' and d between date '2027-01-01' and date '2027-01-31' and company > 0)
    and not exists (select 1 from jsonb_array_elements(r->'rows') j where j->>'staff_id' is null),
    'D5  January: invoices served by the company ' || (r->'company'->>'invoices_served') || '; no staff row without a person');
  perform pg_temp.check((r->'company'->>'receipts_on_invoices_served')::numeric
                        = (select sum(l.amount) from invoice_sales_ledger() l where l.invoice_id in (select c.invoice_id from invoice_staff_sales_ledger() c where c.attribution = 'company' and c.invoice_id in (select inv from pg_temp.expect where store = 'st'))
                              and l.sales_date between date '2027-01-01' and date '2027-01-31'),
    'D6  receipts on the company''s invoices: all their money, also a refund that is the staff''s alone');
  perform pg_temp.check((select sum((j->>'shared_sales')::numeric) from jsonb_array_elements(r->'rows') j)
                        = (select sum(staff) from pg_temp.expect where store = 'st' and (d between date '2027-01-01' and date '2027-01-31' or k = 'C17')),
    'D7  January: what the staff share is everything else (C17, December''s, paid in January, in full)');
  r := report_sales_by_service_staff(date '2027-02-01', date '2027-02-28', pg_temp.fx('st2'));
  perform pg_temp.check(not (r ? 'company_total') and not (r ? 'company'), 'D8  a period without company sales: no company keys');
  perform pg_temp.check((select count(*) from commission_instalment_backfill(false)) = (select count(*) from before_backfill)
    and not exists (select * from commission_instalment_backfill(false) except all select * from before_backfill),
    'D9  commission_instalment_backfill''s review exactly as before (' || (select count(*) from before_backfill) || ' rows, reading the ledger)');
end $$;

-- ── E  A refund after which the invoice's money is 0 ─────────────────────────────────────────────────────────────
savepoint e;
update invoices set status = 'paid' where id = pg_temp.fx('Z');
do $$
begin
  perform pg_temp.as_user(null);
  perform pg_temp.check(pg_temp.co(pg_temp.fx('Z')) = 0 and pg_temp.st(pg_temp.fx('Z')) = 0
    and (select string_agg(amount::text, ' ' order by amount) from invoice_staff_sales_ledger() where invoice_id = pg_temp.fx('Z') and attribution = 'company')
        = '-50.00 -50.00 0.01 33.33 33.33 33.33',
    format('E1  paid 3 x 50 (company 3 x 33.33), refunded T 100 (two rows, -50 each) then N 50 (the company''s last 0.01 back): company %s, staff %s, both 0', pg_temp.co(pg_temp.fx('Z')), pg_temp.st(pg_temp.fx('Z'))));
end $$;
rollback to savepoint e;

-- ── F  Undo ─────────────────────────────────────────────────────────────────────────────────────────────────────
do $$ begin perform pg_temp.check(pg_temp.err('select 1') is null and exists (select 1 from product_sale_to_company_months where sale_to_company), 'F0  ticked: the undo must refuse'); end $$;
savepoint f;
\o
\set ON_ERROR_STOP off
\ir ../undo-575.sql
\set ON_ERROR_STOP on
\o /dev/null
rollback to savepoint f;
do $$ begin perform pg_temp.check(to_regclass('public.product_sale_to_company_months') is not null, 'F1  the undo refused while ticked (the error above is expected)'); end $$;
update product_sale_to_company_months set sale_to_company = false;
\o
\ir ../undo-575.sql
\o /dev/null
do $$
begin
  perform pg_temp.as_user(null);
  perform pg_temp.check((select md5(string_agg(md5(pg_get_functiondef(p.oid)), '' order by p.oid::regprocedure::text)) || '/' || count(*) from pg_proc p
                          where p.pronamespace = 'public'::regnamespace and p.prokind = 'f') = '6e21144b1e338c2c02f63dd5d9321bf2/1547',
    'F2  undo: every function exactly as before 575 (6e21144b…/1547)');
  perform pg_temp.check(to_regclass('public.product_sale_to_company_months') is null
    and not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'products' and column_name = 'sale_to_company')
    and not exists (select 1 from pg_trigger where tgrelid = 'public.products'::regclass and tgname like 'products_sale_to_company%'),
    'F3  undo: table, column and triggers gone');
  perform pg_temp.check((select count(*) from pg_temp.answers() a join before_answers b on b.f is not distinct from a.f and b.t is not distinct from a.t
                          and b.st is not distinct from a.st and b.r = a.r) = 39, 'F4  undo: all 39 answers as before 575');
end $$;

\o
select (select case when is_called then last_value else 0 end from pg_temp.checks) as checks,
       (select case when is_called then last_value else 0 end from pg_temp.failed_n) as failed \gset
\echo :checks checks, :failed failed
rollback;
