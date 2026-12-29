-- 574: a therapy service as an item of a promotion (the Owner, 28 Dec 2026: "I cannot select the service from the therapy service").
--
--   A  The item: who may add it, what is kept, the refusals; an old page's call without the new argument; the rights.
--   B  The promotion's value at a store (own price, standard price), the bundle weight, the commission split.
--   C  The sale: one row per line and service, quantities, paid value by price (the cents add up, the largest weight takes the
--      rest), no second grant; a line of two; a store with its own price.
--   D  Nested promotions and the same service twice: one row, units added.
--   E  The paid value where products and vouchers share the line; every weight 0; services worth 0 beside a product.
--   F  A promotion given free of charge: the treatments with a paid value of 0.
--   G  Refund: a part refund leaves the treatments, the whole rest closes them, a used one refuses the whole rest (a part refund
--      still possible), a waiting reopening refuses.
--   H  Cancel and reopen: cancelled, then given back, no second row.
--   I  Correct Invoice: a line left as it is keeps exactly what it has, also after the promotion changed; a quantity changed: settled
--      anew; another customer or store: they go along as they are, refunded ones refunded; a used treatment refuses the change.
--   J  A line paid before 574, also without a paid date: nothing given later (unchanged correction, another customer, cancel and
--      reopen); a changed one is settled anew.
--   K  An archived service in a promotion: sold at its price, given.
--   P  A promotion the customer picks in a promotion (a prize) gives its services too; another pick by a correction; a refund.
--   L  A promotion without services: nothing given, as before.
--   M  invoice_display_names: service staff by name, then id.
--
-- Every name is invented; emails are @example.com and phones are ACMA's fictional mobile range. Disposable local database only;
-- everything is rolled back. 574 is installed when it is not in yet, after the invoice of J was paid.
--   psql -X -f scripts/invoices/tests/therapy-services-in-promotions-574.sql
\set ON_ERROR_STOP on
select current_database() = 'postgres' as on_hosted \gset
\if :on_hosted
do $$ begin raise exception 'not run: a database named postgres may be a hosted project''s'; end $$;
\endif
\o /dev/null
begin;
set local statement_timeout = '120s';
set local lock_timeout = '10s';
select to_regclass('public.promotion_line_therapy_settled') is null as need_574 \gset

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
-- an error's text, or null
create function pg_temp.err(q text) returns text language plpgsql as $$
begin execute q; return null; exception when others then return sqlerrm; end $$;
create function pg_temp.sell(p_store text, p_cust text, p_promo text, p_qty int, p_key text) returns uuid language plpgsql as $$
declare inv uuid;
begin
  inv := create_invoice_with_details(pg_temp.fx(p_store), pg_temp.fx(p_cust),
           jsonb_build_array(jsonb_build_object('kind', 'promotion', 'promotion_id', pg_temp.fx(p_promo), 'quantity', p_qty)),
           jsonb_build_object('business_date', sg_today()));
  perform record_invoice_payment(inv, jsonb_build_array(jsonb_build_object('payment_method_id', pg_temp.fx('cash'),
            'amount', (select total_amount from invoices where id = inv))), gen_random_uuid());
  perform pg_temp.putx(p_key, inv);
  perform pg_temp.putx(p_key || '.line', (select id from invoice_items where invoice_id = inv and line_kind = 'promotion' order by id limit 1));
  return inv;
end $$;
-- the corrected lines, as InvoicesPage.tsx sends them
create function pg_temp.lines(p_inv uuid, p_qty int default null) returns jsonb language sql as $$
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('invoice_item_id', it.id, 'kind', it.line_kind, 'promotion_id', it.promotion_id,
           'product_id', it.product_id, 'quantity', case when it.line_kind = 'promotion' then coalesce(p_qty, it.quantity) else it.quantity end,
           'unit_price', it.unit_price)) order by it.id)
    from invoice_items it where it.invoice_id = p_inv $$;
create function pg_temp.correct(p_inv uuid, p_qty int default null, p_cust uuid default null, p_note text default null, p_store uuid default null) returns void language plpgsql as $$
begin
  perform correct_invoice(p_inv, pg_temp.lines(p_inv, p_qty),
    jsonb_strip_nulls(jsonb_build_object('expected_edit_count', (select edit_count from invoices where id = p_inv),
      'customer_id', coalesce(p_cust, (select customer_id from invoices where id = p_inv)), 'notes', p_note, 'store_id', p_store)),
    'X574 correction', gen_random_uuid());
end $$;
-- the current rows of a line, in one text: service name, purchased, used, refunded, cancelled, paid value, status
create function pg_temp.rows(p_line uuid) returns text language sql as $$
  select coalesce(string_agg(s.service_name_snapshot || ':' || s.quantity_purchased || '/' || s.quantity_used || '/' || s.quantity_refunded
           || '/' || s.quantity_cancelled || '/' || s.paid_value_snapshot || '/' || s.status, ' ' order by s.service_name_snapshot), '-')
    from customer_therapy_sessions s where s.invoice_item_id = p_line and s.is_current $$;
create function pg_temp.pay_all(p_inv uuid) returns void language plpgsql as $$
begin
  if (select status from invoices where id = p_inv) not in ('unpaid', 'partially_paid') then return; end if;
  perform record_invoice_payment(p_inv, jsonb_build_array(jsonb_build_object('payment_method_id', pg_temp.fx('cash'),
    'amount', greatest((select total_amount - coalesce(paid_amount, 0) from invoices where id = p_inv), 0))), gen_random_uuid());
end $$;
create function pg_temp.refund(p_inv uuid, p_amount numeric, p_stock jsonb default '[]') returns void language plpgsql as $$
begin
  perform refund_invoice_recorded(p_inv,
    jsonb_build_array(jsonb_build_object('invoice_item_id', (select id from invoice_items where invoice_id = p_inv and line_kind = 'promotion' order by id limit 1), 'amount', p_amount)),
    jsonb_build_array(jsonb_build_object('payment_id', (select id from invoice_payments where invoice_id = p_inv order by created_at desc, id limit 1), 'amount', p_amount)),
    p_stock, 'X574 refund', gen_random_uuid());
end $$;

-- ── An invented shop, and one sale paid before 574 (J) ────────────────────────────────────────────────────────────────
do $$
declare u uuid; v uuid; x record; st uuid; st2 uuid; inv uuid;
begin
  insert into app_settings default values on conflict do nothing;
  for x in select * from (values ('own', 'X574 Owner', 'owner'), ('man', 'X574 Manager', 'manager'), ('s1', 'X574 Staff', 'staff')) y(k, n, r) loop
    insert into auth.users(id, email) values (gen_random_uuid(), 'x574-' || x.k || '@example.com') returning id into u;
    insert into profiles(id, full_name, email, role) values (u, x.n, 'x574-' || x.k || '@example.com', x.r::user_role);
    perform pg_temp.putx(x.k, u);
  end loop;
  perform pg_temp.as_user(null);
  insert into stores(name, code, country_code) values ('X574 Centre', 'X574', 'SG') returning id into st; perform pg_temp.putx('st', st);
  insert into stores(name, code, country_code) values ('X574 Roadshow', 'X574R', 'SG') returning id into st2; perform pg_temp.putx('st2', st2);
  insert into user_store_assignments(user_id, store_id) select pg_temp.fx(k), st from unnest(array['man', 's1']) k;
  insert into payment_methods(name, is_active) values ('X574 Cash', true) returning id into v; perform pg_temp.putx('cash', v);
  for x in select * from (values ('c1', 'X574 Customer One', '+61491570101'), ('c2', 'X574 Customer Two', '+61491570102'),
                                 ('c3', 'X574 Customer Three', '+61491570103')) y(k, n, p) loop
    insert into customers(full_name, phone) values (x.n, x.p) returning id into v; perform pg_temp.putx(x.k, v);
  end loop;
  -- pr: a product at S$40
  insert into products(name, sku, product_type) values ('X574 Socks', 'X574-PR', 'own') returning id into v; perform pg_temp.putx('pr', v);
  insert into store_inventory(store_id, product_id, current_qty) values (st, v, 1000), (st2, v, 1000);
  perform set_product_prices(s, v, 40, 40, 'available') from unnest(array[st, st2]) s;
  -- four services (S$120, 210, 900, 85); at the roadshow F and K have prices of their own and none is offered there
  for x in select * from (values ('K', 'X574 Kay Rub', 120, 60), ('B', 'X574 Bee Wrap', 210, 60), ('F', 'X574 Fir Steam', 900, 90),
                                 ('E', 'X574 Elm Soak', 85, 45), ('Z1', 'X574 Zero One', 0, 30), ('Z2', 'X574 Zero Two', 0, 30),
                                 ('A', 'X574 Archived Rub', 80, 30), ('Q', 'X574 Quiet Rub', 70, 30),
                                 ('O1', 'X574 Odd One', 7, 30), ('O2', 'X574 Odd Two', 7, 30), ('O3', 'X574 Odd Three', 9, 30)) y(k, n, p, m) loop
    insert into therapy_services(service_code, name, standard_price, duration_minutes, is_active) values ('X574' || x.k, x.n, x.p, x.m, true) returning id into v;
    perform pg_temp.putx(x.k, v);
    insert into therapy_service_stores(service_id, store_id, is_available) values (v, st, true);
  end loop;
  update therapy_services set is_active = false where id = pg_temp.fx('Q');
  insert into therapy_service_stores(service_id, store_id, is_available, price_override) values (pg_temp.fx('F'), st2, false, 1000), (pg_temp.fx('K'), st2, false, 130);
  -- J: a promotion (socks and a typed treatment) sold and paid before 574
  insert into promotions(name, code, promo_type, fixed_price, is_active) values ('X574 Old Bundle', 'X574-OLD', 'bundle', 60, true) returning id into v;
  perform pg_temp.putx('P0', v); perform set_promotion_price_all_stores(v, 60, true);
  insert into promotion_items(promotion_id, item_type, product_id, quantity) values (v, 'product', pg_temp.fx('pr'), 1);
  insert into promotion_items(promotion_id, item_type, treatment_name, quantity) values (v, 'treatment', 'X574 Typed Massage', 1);
  perform pg_temp.sell('st', 'c1', 'P0', 1, 'J');
  perform pg_temp.sell('st', 'c1', 'P0', 1, 'J2');
  -- J5: partly paid, then a correction brings the total down to what was paid: paid, without a paid date
  inv := create_invoice_with_details(st, pg_temp.fx('c1'), jsonb_build_array(jsonb_build_object('kind', 'promotion', 'promotion_id', pg_temp.fx('P0'), 'quantity', 1)),
           jsonb_build_object('business_date', sg_today()));
  perform record_invoice_payment(inv, jsonb_build_array(jsonb_build_object('payment_method_id', pg_temp.fx('cash'), 'amount', 40)), gen_random_uuid());
  perform correct_invoice(inv, pg_temp.lines(inv), jsonb_build_object('expected_edit_count', (select edit_count from invoices where id = inv), 'manual_discount', 20,
    'manual_discount_reason', 'X574 discount'), 'X574 discount', gen_random_uuid());
  perform pg_temp.putx('J5', inv); perform pg_temp.putx('J5.line', (select id from invoice_items where invoice_id = inv));
end $$;

\if :need_574
\ir ../../../supabase/574_therapy_services_in_promotions.sql
\else
-- 574 was in already: J's line is what 574 finds of a line paid before it
insert into promotion_line_therapy_settled(invoice_item_id) select pg_temp.fx('J.line') on conflict do nothing;
\endif
select pg_temp.check(exists (select 1 from promotion_line_therapy_settled where invoice_item_id = pg_temp.fx('J.line')),
  'J0  a promotion line paid before 574 is settled from the start');
select pg_temp.check((select status = 'paid' and paid_at is null from invoices where id = pg_temp.fx('J5'))
  and exists (select 1 from promotion_line_therapy_settled where invoice_item_id = pg_temp.fx('J5.line')),
  'J0b also one made paid by Correct Invoice, which writes no paid date');

-- ── A  The item ──────────────────────────────────────────────────────────────────────────────────────────────────────
do $$
declare v uuid; e text; it record;
begin
  perform pg_temp.as_user(null);
  insert into promotions(name, code, promo_type, fixed_price, is_active) values ('X574 Quiet Year', 'X574-P', 'bundle', 2500, true) returning id into v;
  perform pg_temp.putx('P', v); perform set_promotion_price_all_stores(v, 2500, true);
  perform pg_temp.as_user(pg_temp.fx('s1'));
  e := pg_temp.err(format('select add_promotion_item(%L, ''treatment'', p_quantity => 4, p_therapy_service_id => %L)', v, pg_temp.fx('K')));
  perform pg_temp.check(e like 'Only an Owner or Manager%', 'A1  staff cannot add a service: ' || coalesce(e, 'added'));
  perform pg_temp.as_user(pg_temp.fx('man'));
  perform add_promotion_item(v, 'treatment', p_quantity => 4, p_therapy_service_id => pg_temp.fx('K'));
  perform pg_temp.as_user(null);
  perform add_promotion_item(v, 'treatment', p_quantity => 3, p_therapy_service_id => pg_temp.fx('B'));
  perform add_promotion_item(v, 'treatment', p_treatment_name => 'ignored', p_quantity => 2, p_therapy_service_id => pg_temp.fx('F'));
  perform add_promotion_item(v, 'treatment', p_quantity => 6, p_therapy_service_id => pg_temp.fx('E'));
  select * into it from promotion_items where promotion_id = v and therapy_service_id = pg_temp.fx('F');
  perform pg_temp.check(it.item_type = 'treatment' and it.treatment_name = 'X574 Fir Steam' and it.quantity = 2,
    'A2  a service is kept as a treatment named as the service: ' || coalesce(it.treatment_name, '-'));
  perform pg_temp.check((select count(*) from promotion_items where promotion_id = v) = 4, 'A2b the manager and the owner added four');
  e := pg_temp.err(format('select add_promotion_item(%L, ''product'', p_product_id => %L, p_therapy_service_id => %L)', v, pg_temp.fx('pr'), pg_temp.fx('K')));
  perform pg_temp.check(e = 'A therapy service is added as a treatment', 'A3  a service only as a treatment: ' || coalesce(e, 'added'));
  e := pg_temp.err(format('select add_promotion_item(%L, ''treatment'', p_therapy_service_id => %L)', v, pg_temp.fx('Q')));
  perform pg_temp.check(e = 'Select an active therapy service', 'A4  an inactive service is refused: ' || coalesce(e, 'added'));
  e := pg_temp.err(format('select add_promotion_item(%L, ''treatment'', p_therapy_service_id => %L)', v, gen_random_uuid()));
  perform pg_temp.check(e = 'Select an active therapy service', 'A4b an unknown service is refused: ' || coalesce(e, 'added'));
  e := pg_temp.err(format('select add_promotion_item(%L, ''treatment'')', v));
  perform pg_temp.check(e = 'Enter a treatment name', 'A4c a typed treatment still needs its name: ' || coalesce(e, 'added'));
  -- a page from before 574 calls it with its own ten arguments, by name
  insert into promotions(name, code, promo_type, fixed_price, is_active) values ('X574 Typed Only', 'X574-T', 'bundle', 50, true) returning id into v;
  perform pg_temp.putx('T', v); perform set_promotion_price_all_stores(v, 50, true);
  perform add_promotion_item(p_promotion_id => v, p_item_type => 'treatment', p_product_id => null, p_voucher_id => null, p_child_promotion_id => null,
    p_treatment_name => '  X574 Typed Rub ', p_quantity => 3, p_notes => null, p_therapy_package_id => null, p_credit_package_id => null);
  select * into it from promotion_items where promotion_id = v;
  perform pg_temp.check(it.treatment_name = 'X574 Typed Rub' and it.therapy_service_id is null and it.quantity = 3,
    'A5  an old page''s call saves a typed treatment as before');
  e := pg_temp.err(format('insert into promotion_items(promotion_id, item_type, voucher_id, therapy_service_id) values (%L, ''voucher'', null, %L)', v, pg_temp.fx('K')));
  perform pg_temp.check(e like '%promotion_items_service_is_treatment%', 'A6  the table refuses a service on another kind: ' || coalesce(e, 'saved'));
  perform pg_temp.check(not has_function_privilege('anon', 'public.promotion_line_therapy_services(uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public.promotion_line_therapy_services(uuid)', 'execute')
    and has_function_privilege('authenticated', 'public.add_promotion_item(uuid,promotion_item_type,uuid,uuid,uuid,text,integer,text,uuid,uuid,uuid)', 'execute')
    and not has_function_privilege('anon', 'public.add_promotion_item(uuid,promotion_item_type,uuid,uuid,uuid,text,integer,text,uuid,uuid,uuid)', 'execute')
    and (select count(*) from pg_proc where proname = 'add_promotion_item' and pronamespace = 'public'::regnamespace) = 1,
    'A7  rights: the helper for nobody signed in, add_promotion_item one function for staff');
  perform pg_temp.check(not has_table_privilege('authenticated', 'public.promotion_line_therapy_settled', 'select')
    and not has_table_privilege('anon', 'public.promotion_line_therapy_settled', 'insert'), 'A7b nobody signed in reads or writes the settled lines');
  perform pg_temp.check((select new_data->>'therapy_service' from audit_logs where table_name = 'promotion_items' and action = 'promotion_item_added'
     and new_data->>'promotion' = pg_temp.fx('P')::text and new_data ? 'therapy_service' order by created_at desc limit 1) is not null,
    'A8  the Audit Log names the service');
end $$;

-- ── B  Values ────────────────────────────────────────────────────────────────────────────────────────────────────────
do $$
begin
  perform pg_temp.as_user(null);
  perform pg_temp.check(promotion_original_total(pg_temp.fx('P'), pg_temp.fx('st')) = 3420,
    'B1  original value at the centre 4x120+3x210+2x900+6x85 = 3420: ' || promotion_original_total(pg_temp.fx('P'), pg_temp.fx('st')));
  perform pg_temp.check(promotion_original_total(pg_temp.fx('P'), pg_temp.fx('st2')) = 3660,
    'B2  at the roadshow F and K at their own S$1000 and S$130 (not offered there): ' || promotion_original_total(pg_temp.fx('P'), pg_temp.fx('st2')));
  perform pg_temp.check(promotion_non_product_value(pg_temp.fx('P'), pg_temp.fx('st')) = 3420, 'B3  the bundle weight counts them');
  perform pg_temp.check((select string_agg(ptype || '=' || original_value, ',' order by original_value) from promotion_commission_items(pg_temp.fx('P'), pg_temp.fx('st'), 2)) =
    'own=960.00,own=1020.00,own=1260.00,own=3600.00', 'B4  commission: own, at their price, times the line: '
    || (select string_agg(ptype || '=' || original_value, ',' order by original_value) from promotion_commission_items(pg_temp.fx('P'), pg_temp.fx('st'), 2)));
  perform pg_temp.check((select sum(original_value) from promotion_commission_items(pg_temp.fx('P'), pg_temp.fx('st'), 1, 'member')) = 3420,
    'B5  the four-argument commission items the same');
  perform pg_temp.check(promotion_original_total(pg_temp.fx('T'), pg_temp.fx('st')) = 0
    and (select sum(original_value) from promotion_commission_items(pg_temp.fx('T'), pg_temp.fx('st'), 1)) = 0, 'B6  a typed treatment still counts 0');
end $$;

-- ── C  The sale ──────────────────────────────────────────────────────────────────────────────────────────────────────
do $$
declare s record; n int; n_promo uuid;
begin
  perform pg_temp.as_user(null);
  perform pg_temp.sell('st', 'c1', 'P', 1, 'C');
  perform pg_temp.check(pg_temp.rows(pg_temp.fx('C.line')) =
    'X574 Bee Wrap:3/0/0/0/460.53/available X574 Elm Soak:6/0/0/0/372.81/available X574 Fir Steam:2/0/0/0/1315.78/available X574 Kay Rub:4/0/0/0/350.88/available',
    'C1  four rows; 2500 by price (460.53 = 2500x630/3420), the largest weight (Fir Steam: 1315.79 less the cent too many) takes the rest: ' || pg_temp.rows(pg_temp.fx('C.line')));
  perform pg_temp.check((select sum(paid_value_snapshot) from customer_therapy_sessions where invoice_item_id = pg_temp.fx('C.line')) = 2500.00,
    'C2  the cents add up to the line');
  select * into s from customer_therapy_sessions where invoice_item_id = pg_temp.fx('C.line') and service_id = pg_temp.fx('F');
  perform pg_temp.check(s.unit_price_snapshot = 900 and s.service_minutes_snapshot = 90 and s.customer_id = pg_temp.fx('c1')
    and s.store_id = pg_temp.fx('st') and s.invoice_id = pg_temp.fx('C'), 'C3  price, minutes, customer, store, invoice of the row');
  perform pg_temp.check((select string_agg(service_name || '=' || remaining, ',' order by service_name) from customer_therapy_session_balance(pg_temp.fx('c1'))) =
    'X574 Bee Wrap=3,X574 Elm Soak=6,X574 Fir Steam=2,X574 Kay Rub=4', 'C4  the Therapy balance shows them');
  n := create_therapy_sessions_for_invoice(pg_temp.fx('C'));
  perform pg_temp.check(n = 0 and (select count(*) from customer_therapy_sessions where invoice_id = pg_temp.fx('C')) = 4, 'C5  given once');
  -- two at the roadshow: F at S$1000, K at S$130; weight 2x3660
  perform pg_temp.sell('st2', 'c2', 'P', 2, 'C2');
  perform pg_temp.check(pg_temp.rows(pg_temp.fx('C2.line')) =
    'X574 Bee Wrap:6/0/0/0/860.66/available X574 Elm Soak:12/0/0/0/696.72/available X574 Fir Steam:4/0/0/0/2732.24/available X574 Kay Rub:8/0/0/0/710.38/available',
    'C6  a line of two at the roadshow (F at 1000, K at 130): ' || pg_temp.rows(pg_temp.fx('C2.line')));
  perform pg_temp.check((select sum(paid_value_snapshot) from customer_therapy_sessions where invoice_item_id = pg_temp.fx('C2.line'))
    = (select invoice_discounted_line_value(pg_temp.fx('C2.line'))), 'C7  the cents add up to 5000');
  perform pg_temp.check((select unit_price_snapshot from customer_therapy_sessions where invoice_item_id = pg_temp.fx('C2.line') and service_id = pg_temp.fx('F')) = 1000,
    'C8  the roadshow''s own price on the row');
  -- cents that do not add up: 10 x 7/23 = 3.04 twice, 10 x 9/23 = 3.91; the largest weight takes the rest (3.92)
  insert into promotions(name, code, promo_type, fixed_price, is_active) values ('X574 Odd Cents', 'X574-OC', 'bundle', 10, true) returning id into n_promo;
  perform set_promotion_price_all_stores(n_promo, 10, true); perform pg_temp.putx('OC', n_promo);
  perform add_promotion_item(n_promo, 'treatment', p_quantity => 1, p_therapy_service_id => pg_temp.fx(k)) from unnest(array['O1', 'O2', 'O3']) k;
  perform pg_temp.sell('st', 'c1', 'OC', 1, 'C9');
  perform pg_temp.check(pg_temp.rows(pg_temp.fx('C9.line')) = 'X574 Odd One:1/0/0/0/3.04/available X574 Odd Three:1/0/0/0/3.92/available X574 Odd Two:1/0/0/0/3.04/available',
    'C9  3.04 + 3.04 + 3.91 = 9.99: the cent goes to the largest weight: ' || pg_temp.rows(pg_temp.fx('C9.line')));
end $$;

-- ── D  Nested, and the same service twice ───────────────────────────────────────────────────────────────────────────
do $$
declare ch uuid; nn uuid;
begin
  perform pg_temp.as_user(null);
  insert into promotions(name, code, promo_type, fixed_price, is_active) values ('X574 Inner', 'X574-IN', 'bundle', 100, true) returning id into ch;
  perform set_promotion_price_all_stores(ch, 100, true);
  perform add_promotion_item(ch, 'treatment', p_quantity => 1, p_therapy_service_id => pg_temp.fx('K'));
  perform add_promotion_item(ch, 'product', p_product_id => pg_temp.fx('pr'), p_quantity => 1);
  insert into promotions(name, code, promo_type, fixed_price, is_active) values ('X574 Outer', 'X574-OUT', 'bundle', 500, true) returning id into nn;
  perform pg_temp.putx('N', nn); perform set_promotion_price_all_stores(nn, 500, true);
  perform add_promotion_item(nn, 'promotion', p_child_promotion_id => ch, p_quantity => 2);
  perform add_promotion_item(nn, 'treatment', p_quantity => 1, p_therapy_service_id => pg_temp.fx('K'));
  perform add_promotion_item(nn, 'treatment', p_quantity => 2, p_therapy_service_id => pg_temp.fx('K'));
  perform pg_temp.check(promotion_original_total(nn, pg_temp.fx('st')) = 2 * (120 + 40) + 3 * 120, 'D1  original value with the nested one: '
    || promotion_original_total(nn, pg_temp.fx('st')));
  perform pg_temp.sell('st', 'c1', 'N', 2, 'D');
  -- K: (2 inner x 1 + 1 + 2) x 2 = 10 units; weight 10x120 = 1200 of 1200 + 4 socks x 40 = 1360: 1000 x 1200/1360 = 882.35
  perform pg_temp.check(pg_temp.rows(pg_temp.fx('D.line')) = 'X574 Kay Rub:10/0/0/0/882.35/available',
    'D2  one row, units added through the nested promotion; socks keep their share: ' || pg_temp.rows(pg_temp.fx('D.line')));
end $$;

-- ── E  Paid value beside products and vouchers; weights 0 ───────────────────────────────────────────────────────────
do $$
declare m uuid; vv uuid;
begin
  perform pg_temp.as_user(null);
  insert into vouchers(name, code, voucher_kind, qty_type, selling_price, is_active) values ('X574 Gift Voucher', 'X574-V', 'normal', 'unlimited', 50, true) returning id into vv;
  insert into promotions(name, code, promo_type, fixed_price, is_active) values ('X574 Mixed', 'X574-M', 'bundle', 295, true) returning id into m;
  perform pg_temp.putx('M', m); perform set_promotion_price_all_stores(m, 295, true);
  perform add_promotion_item(m, 'product', p_product_id => pg_temp.fx('pr'), p_quantity => 1);
  perform add_promotion_item(m, 'voucher', p_voucher_id => vv, p_quantity => 1);
  perform add_promotion_item(m, 'treatment', p_quantity => 1, p_therapy_service_id => pg_temp.fx('B'));
  perform pg_temp.sell('st', 'c1', 'M', 1, 'SE');
  perform pg_temp.check(pg_temp.rows(pg_temp.fx('SE.line')) = 'X574 Bee Wrap:1/0/0/0/206.50/available',
    'E1  beside S$40 socks and a S$50 voucher: 295 x 210/300 = 206.50: ' || pg_temp.rows(pg_temp.fx('SE.line')));
  insert into promotions(name, code, promo_type, fixed_price, is_active) values ('X574 Zeros', 'X574-Z', 'bundle', 40, true) returning id into m;
  perform pg_temp.putx('Z', m); perform set_promotion_price_all_stores(m, 40, true);
  perform add_promotion_item(m, 'treatment', p_quantity => 1, p_therapy_service_id => pg_temp.fx('Z1'));
  perform add_promotion_item(m, 'treatment', p_quantity => 3, p_therapy_service_id => pg_temp.fx('Z2'));
  perform pg_temp.sell('st', 'c1', 'Z', 1, 'SE2');
  perform pg_temp.check(pg_temp.rows(pg_temp.fx('SE2.line')) = 'X574 Zero One:1/0/0/0/10.00/available X574 Zero Two:3/0/0/0/30.00/available',
    'E2  every weight 0: equally per unit: ' || pg_temp.rows(pg_temp.fx('SE2.line')));
  insert into promotions(name, code, promo_type, fixed_price, is_active) values ('X574 Zero And Socks', 'X574-ZS', 'bundle', 30, true) returning id into m;
  perform pg_temp.putx('ZS', m); perform set_promotion_price_all_stores(m, 30, true);
  perform add_promotion_item(m, 'product', p_product_id => pg_temp.fx('pr'), p_quantity => 1);
  perform add_promotion_item(m, 'treatment', p_quantity => 2, p_therapy_service_id => pg_temp.fx('Z1'));
  perform pg_temp.sell('st', 'c1', 'ZS', 1, 'SE3');
  perform pg_temp.check(pg_temp.rows(pg_temp.fx('SE3.line')) = 'X574 Zero One:2/0/0/0/0.00/available',
    'E3  a service worth 0 beside socks: given, paid 0: ' || pg_temp.rows(pg_temp.fx('SE3.line')));
end $$;

-- ── F  Free of charge ───────────────────────────────────────────────────────────────────────
do $$
declare inv uuid;
begin
  perform pg_temp.as_user(null);
  inv := create_invoice_with_details(pg_temp.fx('st'), pg_temp.fx('c3'),
           jsonb_build_array(jsonb_build_object('kind', 'promotion', 'promotion_id', pg_temp.fx('M'), 'quantity', 1, 'foc_quantity', 1, 'foc_reason', 'X574 gift')),
           jsonb_build_object('business_date', sg_today()));
  perform confirm_foc_invoice(inv, 'X574 gift');
  perform pg_temp.check((select status from invoices where id = inv) = 'completed_foc'
    and (select string_agg(pg_temp.rows(id), ' ') from invoice_items where invoice_id = inv) = 'X574 Bee Wrap:1/0/0/0/0.00/available',
    'F1  a promotion free of charge: given, paid 0: ' || (select i.status || ' ' || pg_temp.rows(ii.id) from invoices i join invoice_items ii on ii.invoice_id = i.id where i.id = inv));
end $$;

-- ── G  Refund ────────────────────────────────────────────────────────────────────────────────────────────────────────
do $$
declare before text; e text;
begin
  perform pg_temp.as_user(null);
  perform pg_temp.sell('st', 'c2', 'P', 1, 'G');
  before := pg_temp.rows(pg_temp.fx('G.line'));
  perform pg_temp.refund(pg_temp.fx('G'), 100);
  perform pg_temp.check(pg_temp.rows(pg_temp.fx('G.line')) = before, 'G1  a part refund leaves the treatments');
  update customer_therapy_sessions set quantity_used = 1 where invoice_item_id = pg_temp.fx('G.line') and service_id = pg_temp.fx('K') and is_current;
  e := pg_temp.err(format('select pg_temp.refund(%L, 2400)', pg_temp.fx('G')));
  perform pg_temp.check(e = 'Treatments of X574 Quiet Year have been used, so the whole rest of this line cannot be refunded. A part refund is still possible.',
    'G2  a used one refuses the whole rest: ' || coalesce(e, 'refunded'));
  update customer_therapy_sessions set quantity_used = quantity_purchased where invoice_item_id = pg_temp.fx('G.line') and is_current;
  e := pg_temp.err(format('select pg_temp.refund(%L, 2400)', pg_temp.fx('G')));
  perform pg_temp.check(e like 'Treatments of X574 Quiet Year have been used%', 'G2b every treatment used refuses the whole rest too: ' || coalesce(e, 'refunded'));
  perform pg_temp.refund(pg_temp.fx('G'), 50);
  perform pg_temp.check((select count(*) from invoice_refunds where invoice_id = pg_temp.fx('G')) = 2
    and (select sum(quantity_refunded) from customer_therapy_sessions where invoice_item_id = pg_temp.fx('G.line') and is_current) = 0,
    'G3  a part refund is still possible then, and leaves them');
  update customer_therapy_sessions set quantity_used = 0 where invoice_item_id = pg_temp.fx('G.line') and is_current;
  perform pg_temp.refund(pg_temp.fx('G'), 2350);
  perform pg_temp.check(pg_temp.rows(pg_temp.fx('G.line')) =
    'X574 Bee Wrap:3/0/3/0/460.53/refunded X574 Elm Soak:6/0/6/0/372.81/refunded X574 Fir Steam:2/0/2/0/1315.78/refunded X574 Kay Rub:4/0/4/0/350.88/refunded',
    'G4  the whole rest closes every unused treatment: ' || pg_temp.rows(pg_temp.fx('G.line')));
  perform pg_temp.check((select count(*) || ' ' || sum(quantity) from invoice_therapy_session_events where invoice_id = pg_temp.fx('G') and event_kind = 'refund') = '4 -15',
    'G5  one refund event per row, 15 units');
  perform pg_temp.check(not exists (select 1 from customer_therapy_session_balance(pg_temp.fx('c2')) b
     join customer_therapy_sessions s on s.service_id = b.service_id and s.invoice_id = pg_temp.fx('C2')) or
     (select sum(remaining) from customer_therapy_session_balance(pg_temp.fx('c2'))) = 30, 'G6  the balance keeps only what was not refunded (the roadshow sale''s 30)');
  perform pg_temp.check((select status from invoices where id = pg_temp.fx('G')) = 'refunded', 'G7  the invoice is refunded');
end $$;

-- ── H  Cancel and reopen; a refund while a reopening waits ──────────────────────────────────────────────────────────
do $$
declare e text;
begin
  perform pg_temp.as_user(null);
  perform pg_temp.sell('st', 'c3', 'P', 1, 'H');
  perform cancel_invoice_recorded(pg_temp.fx('H'), 'X574 cancel', gen_random_uuid());
  perform pg_temp.check(pg_temp.rows(pg_temp.fx('H.line')) =
    'X574 Bee Wrap:3/0/0/3/460.53/cancelled X574 Elm Soak:6/0/0/6/372.81/cancelled X574 Fir Steam:2/0/0/2/1315.78/cancelled X574 Kay Rub:4/0/0/4/350.88/cancelled',
    'H1  a cancel cancels them: ' || pg_temp.rows(pg_temp.fx('H.line')));
  -- the money is still held, so the reopening settles at once
  perform reopen_invoice(pg_temp.fx('H'), 'X574 reopen', gen_random_uuid());
  perform pg_temp.check((select status from invoices where id = pg_temp.fx('H')) = 'paid' and pg_temp.rows(pg_temp.fx('H.line')) =
    'X574 Bee Wrap:3/0/0/0/460.53/available X574 Elm Soak:6/0/0/0/372.81/available X574 Fir Steam:2/0/0/0/1315.78/available X574 Kay Rub:4/0/0/0/350.88/available'
    and (select count(*) from customer_therapy_sessions where invoice_id = pg_temp.fx('H')) = 4,
    'H2  reopened and paid: the same four rows back, none added: ' || pg_temp.rows(pg_temp.fx('H.line')));
  -- a reopening that waits for one of them (as reopen_invoice queues it): the whole rest is refused, nothing changes
  insert into invoice_reopen_sessions(invoice_id, session_id, request_id, quantity)
  select pg_temp.fx('H'), id, gen_random_uuid(), 1 from customer_therapy_sessions where invoice_item_id = pg_temp.fx('H.line') and is_current and service_id = pg_temp.fx('E');
  e := pg_temp.err(format('select pg_temp.refund(%L, 2500)', pg_temp.fx('H')));
  perform pg_temp.check(e = 'Settle the reopened invoice before changing its queued sessions'
    and (select sum(quantity_refunded) from customer_therapy_sessions where invoice_item_id = pg_temp.fx('H.line') and is_current) = 0,
    'H3  while a reopening waits the whole rest is refused: ' || coalesce(e, 'refunded'));
  delete from invoice_reopen_sessions where invoice_id = pg_temp.fx('H');
end $$;

-- ── I  Correct Invoice ──────────────────────────────────────────────────────────────────────────────────────────────
do $$
declare before text; e text; n_ev int; n_rows int; inv uuid; ln uuid;
begin
  perform pg_temp.as_user(null);
  perform pg_temp.sell('st', 'c1', 'P', 1, 'I');
  select md5(string_agg(to_jsonb(s)::text, '' order by s.id)) into before from customer_therapy_sessions s where s.invoice_id = pg_temp.fx('I');
  -- the promotion changes after the sale: Bee Wrap out, one more Elm Soak, a new service in
  delete from promotion_items where promotion_id = pg_temp.fx('P') and therapy_service_id = pg_temp.fx('B');
  perform add_promotion_item(pg_temp.fx('P'), 'treatment', p_quantity => 1, p_therapy_service_id => pg_temp.fx('E'));
  perform add_promotion_item(pg_temp.fx('P'), 'treatment', p_quantity => 1, p_therapy_service_id => pg_temp.fx('A'));
  perform pg_temp.correct(pg_temp.fx('I'), p_note => 'X574 a note only');
  perform pg_temp.check((select md5(string_agg(to_jsonb(s)::text, '' order by s.id)) from customer_therapy_sessions s where s.invoice_id = pg_temp.fx('I')) = before
    and not exists (select 1 from invoice_therapy_session_events where invoice_id = pg_temp.fx('I')),
    'I1  a correction that leaves the line: every row exactly as it was, none added, none closed, after the promotion changed');
  perform pg_temp.correct(pg_temp.fx('I'), p_qty => 2);
  perform pg_temp.check((select status from invoices where id = pg_temp.fx('I')) = 'partially_paid' and pg_temp.rows(pg_temp.fx('I.line')) = '-',
    'I2a a quantity of two: the old rows closed, the new ones wait for the payment, as for a service on its own line');
  perform pg_temp.pay_all(pg_temp.fx('I'));
  select count(*) into n_ev from invoice_therapy_session_events where invoice_id = pg_temp.fx('I') and event_kind = 'correction';
  select count(*) into n_rows from customer_therapy_sessions where invoice_id = pg_temp.fx('I') and not is_current and status = 'cancelled';
  perform pg_temp.check(n_ev = 4 and n_rows = 4, 'I2  a quantity of two: the four rows closed (' || n_ev || ' events)');
  perform pg_temp.check(pg_temp.rows(pg_temp.fx('I.line')) like 'X574 Archived Rub:2/0/0/0/%/available X574 Elm Soak:14/0/0/0/%/available X574 Fir Steam:4/%/available X574 Kay Rub:8/%/available'
    and (select sum(paid_value_snapshot) from customer_therapy_sessions where invoice_item_id = pg_temp.fx('I.line') and is_current)
        = (select invoice_discounted_line_value(pg_temp.fx('I.line'))),
    'I3  ... and settled anew from what the promotion holds now: ' || pg_temp.rows(pg_temp.fx('I.line')));
  -- the promotion changes again (Archived Rub out, Bee Wrap in), then only the customer, then only the store: what the line holds goes along as it is
  before := pg_temp.rows(pg_temp.fx('I.line'));
  delete from promotion_items where promotion_id = pg_temp.fx('P') and therapy_service_id = pg_temp.fx('A');
  perform add_promotion_item(pg_temp.fx('P'), 'treatment', p_quantity => 3, p_therapy_service_id => pg_temp.fx('B'));
  perform pg_temp.correct(pg_temp.fx('I'), p_cust => pg_temp.fx('c2'));
  perform pg_temp.check(pg_temp.rows(pg_temp.fx('I.line')) = before
    and (select count(*) from customer_therapy_sessions where invoice_id = pg_temp.fx('I') and is_current and customer_id = pg_temp.fx('c2')) = 4
    and not exists (select 1 from customer_therapy_sessions where invoice_id = pg_temp.fx('I') and is_current and customer_id <> pg_temp.fx('c2'))
    and exists (select 1 from promotion_line_therapy_settled where invoice_item_id = pg_temp.fx('I.line')),
    'I4  another customer: the treatments go along as they were, although the promotion changed: ' || pg_temp.rows(pg_temp.fx('I.line')));
  perform pg_temp.correct(pg_temp.fx('I'), p_store => pg_temp.fx('st2'));
  perform pg_temp.check((select store_id from invoices where id = pg_temp.fx('I')) = pg_temp.fx('st2') and pg_temp.rows(pg_temp.fx('I.line')) = before
    and (select bool_and(store_id = pg_temp.fx('st2') and customer_id = pg_temp.fx('c2')) from customer_therapy_sessions where invoice_id = pg_temp.fx('I') and is_current),
    'I4b another store: the same: ' || pg_temp.rows(pg_temp.fx('I.line')));
  perform pg_temp.check((select count(*) || ' ' || count(*) filter (where status = 'cancelled' and quantity_cancelled = quantity_purchased) from customer_therapy_sessions
     where invoice_id = pg_temp.fx('I') and not is_current) = '12 12', 'I4c the rows before each change are closed and kept');
  update customer_therapy_sessions set quantity_used = 1 where invoice_item_id = pg_temp.fx('I.line') and is_current and service_id = pg_temp.fx('K');
  e := pg_temp.err(format('select pg_temp.correct(%L, 1)', pg_temp.fx('I')));
  perform pg_temp.check(e like 'Used therapy sessions must keep%', 'I5  a used one refuses a change of the line: ' || coalesce(e, 'corrected'));
  update customer_therapy_sessions set quantity_used = 0 where invoice_item_id = pg_temp.fx('I.line') and is_current;
  -- the promotion back as sold
  delete from promotion_items where promotion_id = pg_temp.fx('P') and therapy_service_id = pg_temp.fx('E') and quantity = 1;
  -- a promotion line refunded in full on an invoice that stays paid, then only another customer: nothing is given back
  inv := create_invoice_with_details(pg_temp.fx('st'), pg_temp.fx('c1'), jsonb_build_array(
           jsonb_build_object('kind', 'promotion', 'promotion_id', pg_temp.fx('P'), 'quantity', 1),
           jsonb_build_object('kind', 'promotion', 'promotion_id', pg_temp.fx('T'), 'quantity', 1)), jsonb_build_object('business_date', sg_today()));
  perform pg_temp.pay_all(inv);
  select id into ln from invoice_items where invoice_id = inv and promotion_id = pg_temp.fx('P');
  perform refund_invoice_recorded(inv, jsonb_build_array(jsonb_build_object('invoice_item_id', ln, 'amount', 2500)),
    jsonb_build_array(jsonb_build_object('payment_id', (select id from invoice_payments where invoice_id = inv), 'amount', 2500)), '[]', 'X574 refund', gen_random_uuid());
  before := pg_temp.rows(ln);
  perform pg_temp.correct(inv, p_cust => pg_temp.fx('c2'));
  perform pg_temp.check((select customer_id from invoices where id = inv) = pg_temp.fx('c2') and before like '%/refunded%' and before not like '%/available%' and pg_temp.rows(ln) = before,
    'I6  refunded treatments stay refunded for another customer (invoice ' || (select status from invoices where id = inv) || '): ' || pg_temp.rows(ln));
end $$;

-- ── J  A line paid before 574 ───────────────────────────────────────────────────────────────────────────────────────
do $$
begin
  perform pg_temp.as_user(null);
  perform add_promotion_item(pg_temp.fx('P0'), 'treatment', p_quantity => 1, p_therapy_service_id => pg_temp.fx('K'));
  perform pg_temp.correct(pg_temp.fx('J'), p_note => 'X574 a note only');
  perform pg_temp.check(not exists (select 1 from customer_therapy_sessions where invoice_id = pg_temp.fx('J')), 'J1  a correction that leaves it: nothing given');
  perform cancel_invoice_recorded(pg_temp.fx('J'), 'X574 cancel', gen_random_uuid());
  perform reopen_invoice(pg_temp.fx('J'), 'X574 reopen', gen_random_uuid());
  perform pg_temp.pay_all(pg_temp.fx('J'));
  perform pg_temp.check((select status from invoices where id = pg_temp.fx('J')) = 'paid'
    and not exists (select 1 from customer_therapy_sessions where invoice_id = pg_temp.fx('J')), 'J2  cancelled, reopened and paid again: nothing given');
  perform pg_temp.correct(pg_temp.fx('J'), p_qty => 2);
  perform pg_temp.pay_all(pg_temp.fx('J'));
  perform pg_temp.check(pg_temp.rows(pg_temp.fx('J.line')) like 'X574 Kay Rub:2/0/0/0/%/available',
    'J3  a quantity changed by a correction: settled anew: ' || pg_temp.rows(pg_temp.fx('J.line')));
  -- only another customer (or store): the line held nothing, so it stays as it is, also at a later settlement
  perform pg_temp.correct(pg_temp.fx('J2'), p_cust => pg_temp.fx('c2'));
  perform cancel_invoice_recorded(pg_temp.fx('J2'), 'X574 cancel', gen_random_uuid());
  perform reopen_invoice(pg_temp.fx('J2'), 'X574 reopen', gen_random_uuid());
  perform pg_temp.pay_all(pg_temp.fx('J2'));
  perform pg_temp.check((select customer_id from invoices where id = pg_temp.fx('J2')) = pg_temp.fx('c2')
    and exists (select 1 from promotion_line_therapy_settled where invoice_item_id = pg_temp.fx('J2.line'))
    and not exists (select 1 from customer_therapy_sessions where invoice_id = pg_temp.fx('J2')),
    'J4  another customer only: still settled, nothing given, also after cancel, reopen and payment');
  perform pg_temp.correct(pg_temp.fx('J5'), p_note => 'X574 a note only');
  perform cancel_invoice_recorded(pg_temp.fx('J5'), 'X574 cancel', gen_random_uuid());
  perform reopen_invoice(pg_temp.fx('J5'), 'X574 reopen', gen_random_uuid());
  perform pg_temp.pay_all(pg_temp.fx('J5'));
  perform pg_temp.check((select status from invoices where id = pg_temp.fx('J5')) = 'paid' and not exists (select 1 from customer_therapy_sessions where invoice_id = pg_temp.fx('J5')),
    'J5  the one without a paid date: nothing given either, by a correction or a reopening');
end $$;

-- ── K  An archived service ──────────────────────────────────────────────────────────────────────────────────────────
do $$
declare h uuid;
begin
  perform pg_temp.as_user(null);
  insert into promotions(name, code, promo_type, fixed_price, is_active) values ('X574 Rub Trio', 'X574-H', 'bundle', 200, true) returning id into h;
  perform pg_temp.putx('HH', h); perform set_promotion_price_all_stores(h, 200, true);
  perform add_promotion_item(h, 'treatment', p_quantity => 3, p_therapy_service_id => pg_temp.fx('A'));
  perform archive_therapy_service(pg_temp.fx('A'), 'X574 retired');
  perform pg_temp.check(promotion_original_total(h, pg_temp.fx('st')) = 240, 'K1  archived: still at its price in the original value');
  perform pg_temp.sell('st', 'c1', 'HH', 1, 'SK');
  perform pg_temp.check((select total_amount from invoices where id = pg_temp.fx('SK')) = 200
    and pg_temp.rows(pg_temp.fx('SK.line')) = 'X574 Archived Rub:3/0/0/0/200.00/available', 'K2  sold at its price, and given: ' || pg_temp.rows(pg_temp.fx('SK.line')));
end $$;

-- ── P  A promotion picked in a promotion ──────────────────────────────────────────────────────────────
create function pg_temp.box(p_item uuid, p_qty int, p_prizes jsonb, p_product text) returns jsonb language sql as $$
  select jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('invoice_item_id', p_item, 'kind', 'promotion', 'promotion_id', pg_temp.fx('BOX'), 'quantity', p_qty,
    'selections', jsonb_build_array(
      jsonb_build_object('group_id', pg_temp.fx('BOX.prize'), 'options', (select jsonb_agg(jsonb_build_object('child_promotion_id', pg_temp.fx(k), 'quantity', q)) from jsonb_each_text(p_prizes) e(k, q))),
      jsonb_build_object('group_id', pg_temp.fx('BOX.extra'), 'options', jsonb_build_array(jsonb_build_object('product_id', pg_temp.fx(p_product), 'quantity', p_qty))))))) $$;
-- the treatments a line holds are those its saved contents give
create function pg_temp.agrees(p_line uuid) returns boolean language sql as $$
  select (select jsonb_object_agg(s.service_id, s.quantity_purchased) from customer_therapy_sessions s where s.invoice_item_id = p_line and s.is_current)
       = (select jsonb_object_agg(g.service_id, g.units) from promotion_line_therapy_services(p_line) g) $$;
do $$
declare v uuid; a uuid; b uuid; bx uuid; g uuid; inv uuid; ln uuid; before text;
begin
  perform pg_temp.as_user(null);
  insert into products(name, sku, product_type) values ('X574 Cap', 'X574-CAP', 'own') returning id into v; perform pg_temp.putx('cap', v);
  insert into store_inventory(store_id, product_id, current_qty) values (pg_temp.fx('st'), v, 1000);
  perform set_product_prices(pg_temp.fx('st'), v, 40, 40, 'available');
  insert into promotions(name, code, promo_type, fixed_price, is_active) values ('X574 Prize A', 'X574-PA', 'bundle', 1, true) returning id into a; perform pg_temp.putx('PA', a);
  insert into promotions(name, code, promo_type, fixed_price, is_active) values ('X574 Prize B', 'X574-PB', 'bundle', 1, true) returning id into b; perform pg_temp.putx('PB', b);
  insert into promotions(name, code, promo_type, fixed_price, is_active) values ('X574 Box', 'X574-BOX', 'bundle', 100, true) returning id into bx; perform pg_temp.putx('BOX', bx);
  perform set_promotion_price_all_stores(x, p, true) from (values (a, 1), (b, 1), (bx, 100)) y(x, p);
  perform add_promotion_item(a, 'product', p_product_id => pg_temp.fx('pr'), p_quantity => 1);
  perform add_promotion_item(a, 'treatment', p_quantity => 2, p_therapy_service_id => pg_temp.fx('B'));
  perform add_promotion_item(b, 'treatment', p_quantity => 3, p_therapy_service_id => pg_temp.fx('K'));
  perform add_promotion_item(bx, 'treatment', p_quantity => 1, p_therapy_service_id => pg_temp.fx('E'));
  insert into promotion_choice_groups(promotion_id, label, item_kind, choose_qty) values (bx, 'X574 Prize', 'promotion', 1) returning id into g; perform pg_temp.putx('BOX.prize', g);
  insert into promotion_choice_options(group_id, child_promotion_id) values (g, a), (g, b);
  insert into promotion_choice_groups(promotion_id, label, item_kind, choose_qty) values (bx, 'X574 Extra', 'product', 1) returning id into g; perform pg_temp.putx('BOX.extra', g);
  insert into promotion_choice_options(group_id, product_id) values (g, pg_temp.fx('pr')), (g, pg_temp.fx('cap'));
  inv := create_invoice_with_details(pg_temp.fx('st'), pg_temp.fx('c3'), pg_temp.box(null, 1, '{"PA":1}', 'pr'), jsonb_build_object('business_date', sg_today()));
  perform pg_temp.pay_all(inv); select id into ln from invoice_items where invoice_id = inv;
  -- 100 x (85 + 2x210) / (85 + 2x210 + the prize's socks 40 + the picked socks 40 = 585) = 86.32: 14.53 and 71.79
  perform pg_temp.check(pg_temp.rows(ln) = 'X574 Bee Wrap:2/0/0/0/71.79/available X574 Elm Soak:1/0/0/0/14.53/available',
    'P1  the prize''s treatments too, its socks counted once: ' || pg_temp.rows(ln));
  before := pg_temp.rows(ln);
  perform correct_invoice(inv, pg_temp.box(ln, 1, '{"PB":1}', 'pr'), jsonb_build_object('expected_edit_count', (select edit_count from invoices where id = inv)), 'X574 prize', gen_random_uuid());
  perform pg_temp.check(pg_temp.agrees(ln), 'P2  a correction of nothing but the prize: the treatments are those of the prize the invoice shows: ' || pg_temp.rows(ln));
  perform correct_invoice(inv, pg_temp.box(ln, 1, '{"PB":1}', 'cap'), jsonb_build_object('expected_edit_count', (select edit_count from invoices where id = inv)), 'X574 prize and extra', gen_random_uuid());
  perform pg_temp.pay_all(inv);
  -- 100 x (85 + 3x120) / (445 + the cap 40) = 91.75: 17.53, the largest weight takes the rest
  perform pg_temp.check(pg_temp.agrees(ln) and pg_temp.rows(ln) = 'X574 Elm Soak:1/0/0/0/17.53/available X574 Kay Rub:3/0/0/0/74.22/available'
    and (select count(*) from invoice_therapy_session_events where invoice_id = inv and event_kind = 'correction') = 2,
    'P3  another prize and another extra: the old treatments closed, the new prize''s given: ' || pg_temp.rows(ln));
  before := (select md5(string_agg(to_jsonb(s)::text, '' order by s.id)) from customer_therapy_sessions s where s.invoice_id = inv);
  perform correct_invoice(inv, pg_temp.box(ln, 1, '{"PB":1}', 'pr'), jsonb_build_object('expected_edit_count', (select edit_count from invoices where id = inv)), 'X574 extra only', gen_random_uuid());
  perform pg_temp.pay_all(inv);
  perform pg_temp.check((select md5(string_agg(to_jsonb(s)::text, '' order by s.id)) from customer_therapy_sessions s where s.invoice_id = inv) = before,
    'P4  another extra only: the treatments exactly as they were');
  perform pg_temp.refund(inv, 100, (select jsonb_agg(jsonb_build_object('movement_id', o->>'movement_id', 'sellable_quantity', (o->>'quantity')::int - coalesce((o->>'resolved_quantity')::int, 0)))
    from jsonb_array_elements(invoice_refund_options(inv)->'stock') o where (o->>'quantity')::int > coalesce((o->>'resolved_quantity')::int, 0)));
  perform pg_temp.check(pg_temp.rows(ln) = 'X574 Elm Soak:1/0/1/0/17.53/refunded X574 Kay Rub:3/0/3/0/74.22/refunded', 'P5  the whole refund closes them: ' || pg_temp.rows(ln));
  inv := create_invoice_with_details(pg_temp.fx('st'), pg_temp.fx('c3'), pg_temp.box(null, 2, '{"PA":1,"PB":1}', 'pr'), jsonb_build_object('business_date', sg_today()));
  perform pg_temp.pay_all(inv); select id into ln from invoice_items where invoice_id = inv;
  perform pg_temp.check(pg_temp.rows(ln) like 'X574 Bee Wrap:2/% X574 Elm Soak:2/% X574 Kay Rub:3/%'
    and (select sum(paid_value_snapshot) from customer_therapy_sessions where invoice_item_id = ln) = round(200.00 * (2*85 + 2*210 + 3*120) / (2*85 + 2*210 + 3*120 + 40 + 80), 2),
    'P6  two boxes, a prize of each: the picks are for the whole line: ' || pg_temp.rows(ln));
end $$;

-- ── L  Without services ─────────────────────────────────────────────────────────────────────────────────────────────
do $$
begin
  perform pg_temp.as_user(null);
  perform pg_temp.sell('st', 'c1', 'T', 1, 'L');
  perform pg_temp.check(not exists (select 1 from customer_therapy_sessions where invoice_id = pg_temp.fx('L'))
    and exists (select 1 from promotion_line_therapy_settled where invoice_item_id = pg_temp.fx('L.line')), 'L1  typed treatments only: nothing given, the line settled');
  perform pg_temp.refund(pg_temp.fx('L'), 50);
  perform pg_temp.check((select status from invoices where id = pg_temp.fx('L')) = 'refunded', 'L2  refunded as before');
  perform pg_temp.check((select jsonb_array_length(invoice_refund_options(pg_temp.fx('C'))->'therapy_sessions')) = 4
    and (select bool_and(e ? 'session_id' and e ? 'service_id') from jsonb_array_elements(invoice_refund_options(pg_temp.fx('C'))->'therapy_sessions') e),
    'L3  the refund options list each row with its session and service');
end $$;

-- ── M  Service staff by name ────────────────────────────────────────────────────────────────────────────────────────
do $$
declare z uuid; a uuid;
begin
  perform pg_temp.as_user(null);
  insert into auth.users(id, email) values ('00000000-0000-4000-8000-000000057401', 'x574-zed@example.com') returning id into z;  -- by id Zed comes first
  insert into profiles(id, full_name, email, role) values (z, 'X574 Zed', 'x574-zed@example.com', 'staff');
  insert into auth.users(id, email) values ('ffffffff-ffff-4fff-8fff-ffffffff5740', 'x574-amy@example.com') returning id into a;
  insert into profiles(id, full_name, email, role) values (a, 'X574 Amy', 'x574-amy@example.com', 'staff');
  insert into invoice_service_staff(invoice_id, staff_id) values (pg_temp.fx('C'), z), (pg_temp.fx('C'), a);
  perform pg_temp.check((select string_agg(e->>'name', ',' order by o) from jsonb_array_elements(invoice_display_names(pg_temp.fx('C'))->'service_staff') with ordinality x(e, o))
    = 'X574 Amy,X574 Zed', 'M1  service staff in the order of their names');
end $$;

\o
select count(*) filter (where true) as failed, (select last_value from checks) as checks from failed \gset
\echo 574 suite: :checks checks, :failed failed
select msg as "FAILED" from failed order by n;
rollback;
