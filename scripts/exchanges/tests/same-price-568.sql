-- 568: an exchange compares today's prices, and what is left to pay can be given a manual discount.
--
-- The Owner, 24 Dec 2026: "compare today's shelf prices. Same price means nothing to pay, a dearer item means paying only the
-- difference, and a cheaper one means nothing back. This would also apply to items that were discounted or free." And a "manual
-- discount place in the exchange page".
--
--   A  The case it came from: a pillow out of a discounted bundle (with ten vouchers chosen at the till) for a corset at the same
--      price. Nothing to pay, a S$0.00 replacement invoice, the stock both ways, no commission.
--   B  Items that were discounted, free, dearer or cheaper since, and one that came from an exchange.
--   C  Several items at once, plain and out of bundles; third-party; one without a price is still refused.
--   D  Whole bundles at their own prices, whatever is in them; the rows add up, to the cent.
--   E  The manual discount: part of the charge or all of it, on Items and on a whole bundle; the payment, the replacement invoice,
--      the two reports, commission (paid at once or in parts) and the audit log; and every refusal, with nothing left behind.
--   F  Without one, an exchange is recorded as before 568.
--   G  Who may call what, and what the table itself refuses.
--   H  Its invoice corrected later (a note, as the page sends it): the money stays, S$0.00 stays paid, the discount cannot change.
--
-- Disposable local database only; everything is rolled back. Every name is invented ('X568 ...'), emails are @example.com and
-- phones are ACMA's fictional mobile range (+61 491 570 ...). 568 is installed when it is not in yet.
--   psql -X -f scripts/exchanges/tests/same-price-568.sql
\set ON_ERROR_STOP on
\o /dev/null
begin;
select to_regprocedure('public.exchange_manual_discount(numeric,numeric,text)') is null as need_568 \gset
\if :need_568
\ir ../../../supabase/568_exchanges_todays_prices_and_manual_discount.sql
\endif
set local search_path = public;
set local lock_timeout = '10s';
set local statement_timeout = '120s';
create temp table failed(n serial, msg text);
create function pg_temp.check(ok boolean, msg text) returns void language plpgsql as
$$begin if ok is distinct from true then insert into failed(msg) values (msg); raise notice 'FAIL  %', msg; else raise notice 'PASS  %', msg; end if; end$$;
create temp table fx(k text primary key, v uuid);
create function pg_temp.fx(key text) returns uuid language sql as $$ select v from fx where k = key $$;
create function pg_temp.putx(key text, val uuid) returns uuid language sql as
$$ insert into fx values (key, val) on conflict (k) do update set v = excluded.v returning v $$;
create temp table js(k text primary key, v jsonb);
create function pg_temp.js(key text) returns jsonb language sql as $$ select v from js where k = key $$;
create function pg_temp.putj(key text, val jsonb) returns jsonb language sql as
$$ insert into js values (key, val) on conflict (k) do update set v = excluded.v returning v $$;
-- Acting as a signed-in person (null: the server, keeping auth.uid() for created_by).
create function pg_temp.as_user(p uuid, keep uuid default null) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', case when p is null then '' else json_build_object('sub', p, 'role', 'authenticated')::text end, true);
  perform set_config('request.jwt.claim.sub', coalesce(p, keep)::text, true);
end $$;
-- What a commit does to the replacement invoice: create it now, then go back to waiting for the commit.
create function pg_temp.settle() returns void language plpgsql as $$
begin set constraints public.exchange_creates_invoice immediate; set constraints public.exchange_creates_invoice deferred; end $$;
create function pg_temp.qty(p text) returns integer language sql as
$$ select coalesce((select current_qty from public.store_inventory where store_id = pg_temp.fx('st') and product_id = pg_temp.fx(p)), 0) $$;
create function pg_temp.pl(p text, n int default 1) returns jsonb language sql as
$$ select jsonb_build_object('kind', 'product', 'product_id', pg_temp.fx(p), 'quantity', n) $$;
create function pg_temp.bu(p text, n int default 1) returns jsonb language sql as
$$ select jsonb_build_object('kind', 'promotion', 'promotion_id', pg_temp.fx(p), 'quantity', n) $$;
-- A sale at the store, kept as fx(tag), with a manual discount on the invoice if given; paid in full by cash.
create function pg_temp.sale(tag text, items jsonb, disc numeric default 0) returns numeric language plpgsql as $$
declare v uuid; t numeric;
begin
  perform pg_temp.as_user(null, pg_temp.fx('own'));
  v := public.create_invoice_with_details(pg_temp.fx('st'), pg_temp.fx('cust'), items, jsonb_build_object('business_date', public.sg_today(),
         'manual_discount', disc, 'manual_discount_reason', case when disc > 0 then 'X568 loyalty' end, 'affiliate_id', pg_temp.fx('aff')));
  perform set_config('invoice.manual_discount_reason', '', true);
  select total_amount into t from public.invoices where id = v;
  if t > 0 then perform public.record_invoice_payment(v, jsonb_build_array(jsonb_build_object('payment_method_id', pg_temp.fx('cash'), 'amount', t)), gen_random_uuid()); end if;
  perform pg_temp.putx(tag, v);
  return t;
end $$;
create function pg_temp.line(tag text, p text) returns uuid language sql as
$$ select id from public.invoice_items where invoice_id = pg_temp.fx(tag) and (product_id = pg_temp.fx(p) or promotion_id = pg_temp.fx(p)) order by id limit 1 $$;
-- What comes back: a plain line whole, or an item of a bundle; and what is given for it.
create function pg_temp.back(tag text, p text) returns jsonb language sql as
$$ select jsonb_build_object('invoice_item_id', pg_temp.line(tag, p), 'quantity', (select quantity from public.invoice_items where id = pg_temp.line(tag, p))) $$;
create function pg_temp.back(tag text, bundle text, p text, n int) returns jsonb language sql as
$$ select jsonb_build_object('invoice_item_id', pg_temp.line(tag, bundle), 'product_id', pg_temp.fx(p), 'quantity', n) $$;
create function pg_temp.give(p text, n int default 1) returns jsonb language sql as $$ select jsonb_build_object('product_id', pg_temp.fx(p), 'quantity', n) $$;
create function pg_temp.pays(n numeric) returns jsonb language sql as
$$ select case when n > 0 then jsonb_build_array(jsonb_build_object('payment_method_id', pg_temp.fx('cash'), 'amount', n)) else '[]'::jsonb end $$;
create function pg_temp.off(n numeric, why text default 'X568 regular customer') returns jsonb language sql as $$ select jsonb_build_object('manual_discount', n, 'manual_discount_reason', why) $$;
-- The page's payload, and the exchange made by Staff One as the page makes it, kept as fx(tag) with its invoice as fx(tag || '/inv').
create function pg_temp.items(tag text, returned jsonb, replacement jsonb, pay numeric default 0, extra jsonb default '{}') returns jsonb language sql as
$$ select jsonb_build_object('original_invoice_id', pg_temp.fx(tag), 'processing_store_id', pg_temp.fx('st'), 'returned', returned, 'replacement', replacement,
     'payments', pg_temp.pays(pay), 'reason', 'X568 swap', 'served_by', jsonb_build_array(pg_temp.fx('s1'))) || extra $$;
create function pg_temp.whole(tag text, bundle text, new_bundle text, pay numeric default 0, extra jsonb default '{}') returns jsonb language sql as
$$ select jsonb_build_object('original_invoice_id', pg_temp.fx(tag), 'processing_store_id', pg_temp.fx('st'), 'original_invoice_item_id', pg_temp.line(tag, bundle),
     'new_promotion_id', pg_temp.fx(new_bundle), 'payments', pg_temp.pays(pay), 'reason', 'X568 swap', 'served_by', jsonb_build_array(pg_temp.fx('s1'))) || extra $$;
-- Its answer in one line: credit/replacement/charge/unused, or what it was refused with (and then nothing of it is left).
create function pg_temp.swap(tag text, kind text, p jsonb) returns text language plpgsql as $$
declare v jsonb; e uuid; m text;
begin
  perform pg_temp.as_user(pg_temp.fx('s1'));
  begin
    v := public.create_exchange_with_details(kind, p);
    perform pg_temp.settle();
  exception when others then get stacked diagnostics m = message_text; perform pg_temp.as_user(null, pg_temp.fx('own')); return m; end;
  perform pg_temp.as_user(null, pg_temp.fx('own'));
  e := (v->>'id')::uuid;
  perform pg_temp.putx(tag, e), pg_temp.putj(tag, v), pg_temp.putx(tag || '/inv', (select id from public.invoices where exchange_id = e and is_exchange));
  return (select returned_credit_total || '/' || replacement_total || '/' || topup_amount || '/' || nonrefundable_amount from public.product_exchanges where id = e);
end $$;
-- The replacement invoice: status subtotal/discount/manual/total/paid.
create function pg_temp.inv(tag text) returns text language sql as
$$ select status || ' ' || subtotal || '/' || discount_total || '/' || coalesce(manual_discount::text, '-') || '/' || total_amount || '/' || paid_amount from public.invoices where id = pg_temp.fx(tag || '/inv') $$;
-- What the page shows for an item before Confirm: today/paid/credit.
create function pg_temp.shows(tag text, ln text, p text default null, n int default null) returns text language plpgsql as $$
declare v jsonb; begin
  perform pg_temp.as_user(pg_temp.fx('s1'));
  select x into v from jsonb_array_elements(public.exchange_credit_preview(pg_temp.fx(tag), pg_temp.fx('st'))->'lines') x where x->>'invoice_item_id' = pg_temp.line(tag, ln)::text;
  if p is not null then select o into v from jsonb_array_elements(v->'components') c, jsonb_array_elements(c->'options') o where c->>'product_id' = pg_temp.fx(p)::text and (o->>'quantity')::int = n; end if;
  perform pg_temp.as_user(null, pg_temp.fx('own'));
  return coalesce(v->>'todays', '-') || '/' || coalesce(v->>'paid', '-') || '/' || coalesce(v->>'credit', '-');
end $$;
-- Everything an exchange writes, in one fingerprint: a refusal must change none of it.
create function pg_temp.state() returns text language sql as $$
  select md5((select count(*) || '/' || coalesce(sum(topup_amount), 0) from public.product_exchanges) || (select count(*) from public.product_exchange_items) || '/' || (select count(*) from public.product_exchange_payments)
    || (select count(*) || '/' || coalesce(sum(total_amount), 0) from public.invoices) || (select count(*) from public.invoice_payments) || '/' || (select count(*) from public.stock_movements) || '/' || (select count(*) from public.audit_logs)
    || (select string_agg(store_id || ':' || product_id || ':' || current_qty, ',' order by store_id, product_id) from public.store_inventory)
    || (select string_agg(id || ':' || coalesce(exchanged_at::text, '') || coalesce(component_exchanged::text, ''), ',' order by id) from public.invoice_items)) $$;
create function pg_temp.price(p text, n numeric) returns void language sql as $$ select public.set_product_prices(pg_temp.fx('st'), pg_temp.fx(p), n, n, 'available') $$;
create function pg_temp.rows_of(tag text, d text) returns text language sql as
$$ select string_agg(p.name || ' ' || x.quantity || ' x ' || x.unit_price || ' = ' || x.line_total, ', ' order by p.name) from public.product_exchange_items x join public.products p on p.id = x.product_id where x.exchange_id = pg_temp.fx(tag) and x.direction = d $$;

-- ═════ Fixtures ═════
do $$
declare own uuid := gen_random_uuid(); s1 uuid := gen_random_uuid(); s2 uuid := gen_random_uuid(); st uuid; ref uuid; v uuid; g uuid; x record;
begin
  insert into app_settings default values on conflict do nothing;
  update app_settings set instalment_commission_from = sg_today() where id = true;  -- part payments earn as they arrive (357), as on production
  insert into auth.users(id, email) values (own, 'x568-own@example.com'), (s1, 'x568-s1@example.com'), (s2, 'x568-s2@example.com');
  insert into profiles(id, full_name, email, role) values (own, 'X568 Owner', 'x568-own@example.com', 'owner'),
    (s1, 'X568 Staff One', 'x568-s1@example.com', 'staff'), (s2, 'X568 Staff Two', 'x568-s2@example.com', 'staff');
  perform pg_temp.putx('own', own), pg_temp.putx('s1', s1), pg_temp.putx('s2', s2);
  perform pg_temp.as_user(null, own);
  insert into stores(name, code, country_code) values ('X568 Store', 'X568', 'SG') returning id into st;
  perform pg_temp.putx('st', st);
  insert into stores(name, code, country_code) values ('X568 Other', 'X568O', 'SG') returning id into v;
  perform pg_temp.putx('st2', v);
  insert into user_store_assignments(user_id, store_id) values (s1, st), (s2, v);
  insert into customers(full_name, phone) values ('X568 Buyer', '+61491570156') returning id into v; perform pg_temp.putx('cust', v);
  insert into customers(full_name, phone) values ('X568 Referrer', '+61491570157') returning id into ref;
  insert into customer_affiliates(customer_id, status, activated_at, activated_by) values (ref, 'active', now(), own) returning id into v; perform pg_temp.putx('aff', v);
  insert into payment_methods(name, is_active) values ('X568 Cash', true) returning id into v; perform pg_temp.putx('cash', v);
  -- shelf prices; Z has none. T and U are third-party.
  for x in select * from (values ('Pillow', 'own', 468::numeric), ('Corset', 'own', 468), ('Beads', 'own', 88), ('A', 'own', 100), ('B', 'own', 100), ('C', 'own', 120), ('D', 'own', 50),
                                 ('F', 'own', 1000), ('Ten1', 'own', 10), ('Ten2', 'own', 10), ('Ten3', 'own', 10), ('Ten4', 'own', 10), ('T', 'third_party', 80), ('U', 'third_party', 80), ('Z', 'own', null)) y(k, t, p) loop
    insert into products(name, sku, product_type) values ('X568 ' || x.k, 'X568' || x.k, x.t::product_type) returning id into v;
    perform pg_temp.putx(x.k, v);
    insert into store_inventory(store_id, product_id, current_qty) values (st, v, 50);
    if x.p is not null then perform set_product_prices(st, v, x.p, x.p, 'available'); end if;
  end loop;
  insert into vouchers(name, code, selling_price) values ('X568 Voucher', 'X568V', 188) returning id into v; perform pg_temp.putx('voucher', v);
  -- Bundles by what the store charges for them, and what is in them (its shelf prices):
  --   Set 994 (the pillow, the corset and beads: 1,024, and ten vouchers chosen at the till), AB 150 (A + B: 200), CD 150 (C + 2 D + A: 320),
  --   C1 110 (C: 120), DD 80 (2 D: 100), Thirds 20 (three at 10: 30), Thirds2 25 (the same three, two of the last: 40), Cents 0.02 (four at 10: 40), Old 90 (A), Odd 60 here and 70 set up (D)
  for x in select * from (values ('Set', 994::numeric), ('AB', 150), ('CD', 150), ('C1', 110), ('DD', 80), ('Thirds', 20), ('Thirds2', 25), ('Cents', 0.02), ('Old', 90), ('Odd', 70)) y(k, p) loop
    insert into promotions(name, code, fixed_price) values ('X568 Bundle ' || x.k, 'X568' || x.k, x.p) returning id into v;
    perform pg_temp.putx('b' || x.k, v);
    perform set_promotion_prices(v, st, case when x.k = 'Odd' then 60 else x.p end, null, true);
  end loop;
  insert into promotion_items(promotion_id, item_type, product_id, quantity)
    select pg_temp.fx(b), 'product', pg_temp.fx(p), q from (values ('bSet', 'Pillow', 1), ('bSet', 'Corset', 1), ('bSet', 'Beads', 1), ('bAB', 'A', 1), ('bAB', 'B', 1), ('bCD', 'C', 1), ('bCD', 'D', 2), ('bCD', 'A', 1),
      ('bC1', 'C', 1), ('bDD', 'D', 2), ('bThirds', 'Ten1', 1), ('bThirds', 'Ten2', 1), ('bThirds', 'Ten3', 1), ('bThirds2', 'Ten1', 1), ('bThirds2', 'Ten2', 1), ('bThirds2', 'Ten3', 2), ('bCents', 'Ten1', 1), ('bCents', 'Ten2', 1), ('bCents', 'Ten3', 1), ('bCents', 'Ten4', 1), ('bOld', 'A', 1), ('bOdd', 'D', 1)) y(b, p, q);
  insert into promotion_choice_groups(promotion_id, label, item_kind, choose_qty) values (pg_temp.fx('bSet'), 'X568 vouchers', 'voucher', 10) returning id into g; perform pg_temp.putx('group', g);
  insert into promotion_choice_options(group_id, voucher_id) values (g, pg_temp.fx('voucher'));
end $$;
create function pg_temp.set_line() returns jsonb language sql as
$$ select pg_temp.bu('bSet') || jsonb_build_object('selections', jsonb_build_array(jsonb_build_object('group_id', pg_temp.fx('group'), 'options', jsonb_build_array(jsonb_build_object('voucher_id', pg_temp.fx('voucher'), 'quantity', 10))))) $$;

-- ═════ A The pillow out of the bundle, for a corset at the same price ═════
select pg_temp.check(pg_temp.sale('a', jsonb_build_array(pg_temp.set_line()), 4) = 990, 'A1 the bundle is sold for S$994 less S$4');
select pg_temp.check(pg_temp.shows('a', 'bSet', 'Pillow', 1) = '468.00/159.55/468.00', 'A1 the page shows the pillow at its price today, whatever its share of the bundle was (' || pg_temp.shows('a', 'bSet', 'Pillow', 1) || ')');
select pg_temp.putj('stock', jsonb_build_object('p', pg_temp.qty('Pillow'), 'c', pg_temp.qty('Corset'))), pg_temp.putj('orig', (select to_jsonb(i) from public.invoices i where id = pg_temp.fx('a')));
select pg_temp.putj('state', to_jsonb(pg_temp.state()));
select pg_temp.check(pg_temp.swap('a1', 'items', pg_temp.items('a', jsonb_build_array(pg_temp.back('a', 'bSet', 'Pillow', 1)), jsonb_build_array(pg_temp.give('Corset')), 297.80))
    = 'Nothing is due on this exchange, so no payment can be taken (S$297.80 was entered). Remove the payment.' and pg_temp.state() = pg_temp.js('state') #>> '{}', 'A2 no payment can be taken for it');
select pg_temp.check(pg_temp.swap('a1', 'items', pg_temp.items('a', jsonb_build_array(pg_temp.back('a', 'bSet', 'Pillow', 1)), jsonb_build_array(pg_temp.give('Corset')))) = '468.00/468.00/0.00/0.00', 'A3 the same price: nothing to pay, nothing left over');
select pg_temp.check(pg_temp.inv('a1') = 'paid 468.00/468.00/-/0.00/0.00' and (select exchange_credit_total = 468 and paid_at is not null and manual_discount_reason is null from public.invoices where id = pg_temp.fx('a1/inv')), 'A3 its invoice is S$0.00, paid (' || pg_temp.inv('a1') || ')');
select pg_temp.check(pg_temp.rows_of('a1', 'returned') = 'X568 Pillow 1 x 468.00 = 468.00' and pg_temp.rows_of('a1', 'replacement') = 'X568 Corset 1 x 468.00 = 468.00', 'A3 both items at S$468.00 on it');
select pg_temp.check(pg_temp.qty('Pillow') = (pg_temp.js('stock')->>'p')::int + 1 and pg_temp.qty('Corset') = (pg_temp.js('stock')->>'c')::int - 1, 'A3 the pillow is back in stock and a corset is out');
select pg_temp.check(not exists (select 1 from public.commissions where invoice_id = pg_temp.fx('a1/inv')) and not exists (select 1 from public.staff_commissions where invoice_id = pg_temp.fx('a1/inv')), 'A3 no commission on S$0.00');
select pg_temp.check((select to_jsonb(i) - 'updated_at' from public.invoices i where id = pg_temp.fx('a')) = pg_temp.js('orig') - 'updated_at' and (select jsonb_array_length(component_exchanged) = 1 and exchanged_at is null from public.invoice_items where id = pg_temp.line('a', 'bSet')), 'A3 the bundle''s own invoice is as it was, its pillow marked exchanged');
select pg_temp.check((select (new_data->>'credit')::numeric = 468 and (new_data->>'credit_paid')::numeric = 159.55 and not new_data ? 'manual_discount' from public.audit_logs where record_id = pg_temp.fx('a1') and action = 'exchange_completed'), 'A3 the log keeps the credit and what was paid');
select pg_temp.check(pg_temp.swap('a2', 'items', pg_temp.items('a', jsonb_build_array(pg_temp.back('a', 'bSet', 'Pillow', 1)), jsonb_build_array(pg_temp.give('Corset')))) = 'That component has already been exchanged', 'A4 not a second time');

-- ═════ B Discounted, free, a price that changed since, and an item from an exchange ═════
select pg_temp.check(pg_temp.sale('b1', jsonb_build_array(pg_temp.pl('A')), 25) = 75 and pg_temp.shows('b1', 'A') = '100.00/75.00/100.00'
    and pg_temp.swap('b1x', 'items', pg_temp.items('b1', jsonb_build_array(pg_temp.back('b1', 'A')), jsonb_build_array(pg_temp.give('B')))) = '100.00/100.00/0.00/0.00', 'B1 bought at S$75, for one at the same S$100: nothing to pay');
select pg_temp.check(pg_temp.sale('b2', jsonb_build_array(pg_temp.pl('A')), 25) = 75
    and pg_temp.swap('b2x', 'items', pg_temp.items('b2', jsonb_build_array(pg_temp.back('b2', 'A')), jsonb_build_array(pg_temp.give('C')), 20)) = '100.00/120.00/20.00/0.00', 'B1 for a dearer one: only the difference of S$20');
select pg_temp.check(pg_temp.sale('b3', jsonb_build_array(pg_temp.pl('A')), 25) = 75
    and pg_temp.swap('b3x', 'items', pg_temp.items('b3', jsonb_build_array(pg_temp.back('b3', 'A')), jsonb_build_array(pg_temp.give('D')))) = '100.00/50.00/0.00/50.00' and pg_temp.inv('b3x') = 'paid 50.00/50.00/-/0.00/0.00', 'B1 for a cheaper one: nothing back');
do $$ begin perform pg_temp.as_user(null, pg_temp.fx('own')); perform pg_temp.putx('b4', public.create_invoice(pg_temp.fx('st'), pg_temp.fx('cust'), null, jsonb_build_array(pg_temp.pl('A'), pg_temp.pl('D')), 0, null, null, null));
  perform public.apply_line_foc(pg_temp.line('b4', 'A'), null, null, 'X568 birthday gift');
  perform public.record_invoice_payment(pg_temp.fx('b4'), pg_temp.pays(50), gen_random_uuid()); end $$;
select pg_temp.check(pg_temp.shows('b4', 'A') = '100.00/0.00/100.00' and pg_temp.swap('b4x', 'items', pg_temp.items('b4', jsonb_build_array(pg_temp.back('b4', 'A')), jsonb_build_array(pg_temp.give('C')), 20)) = '100.00/120.00/20.00/0.00', 'B2 a free item counts for its price too: the difference of S$20');
select pg_temp.check(pg_temp.sale('b5', jsonb_build_array(pg_temp.pl('A'))) = 100, 'B3 a third at its S$100');
select pg_temp.price('A', 130);
select pg_temp.check(pg_temp.shows('b5', 'A') = '130.00/100.00/130.00' and pg_temp.swap('b5x', 'items', pg_temp.items('b5', jsonb_build_array(pg_temp.back('b5', 'A')), jsonb_build_array(pg_temp.give('C')))) = '130.00/120.00/0.00/10.00', 'B3 dearer since: it counts for today''s S$130');
select pg_temp.price('A', 80);
select pg_temp.check(pg_temp.sale('b6', jsonb_build_array(pg_temp.pl('B'))) = 100 and pg_temp.swap('b6x', 'items', pg_temp.items('b6', jsonb_build_array(pg_temp.back('b6', 'B')), jsonb_build_array(pg_temp.give('A')))) = '100.00/80.00/0.00/20.00', 'B3 the replacement counts at today''s price as well');
select pg_temp.price('A', 100);
select pg_temp.putx('b7', pg_temp.fx('b2x/inv'));
select pg_temp.check(pg_temp.shows('b7', 'C') = '120.00/120.00/120.00' and pg_temp.swap('b7x', 'items', pg_temp.items('b7', jsonb_build_array(pg_temp.back('b7', 'C')), jsonb_build_array(pg_temp.give('B')))) = '120.00/100.00/0.00/20.00', 'B4 an item from an earlier exchange, exchanged again');

-- ═════ C Several items at once ═════
select pg_temp.check(pg_temp.sale('c1', jsonb_build_array(pg_temp.pl('A', 2), pg_temp.bu('bAB', 2), pg_temp.bu('bDD')), 80) = 500, 'C1 two A, two bundles AB and a bundle DD, S$80 off');
select pg_temp.check(pg_temp.swap('c1x', 'items', pg_temp.items('c1', jsonb_build_array(pg_temp.back('c1', 'A'), pg_temp.back('c1', 'bAB', 'B', 2), pg_temp.back('c1', 'bDD', 'D', 1)), jsonb_build_array(pg_temp.give('C', 3), pg_temp.give('B')), 10))
    = '450.00/460.00/10.00/0.00' and (pg_temp.js('c1x')->>'kind') = 'items', 'C1 2 A, 2 B and 1 D (S$450 today) for 3 C and 1 B (S$460): S$10');
select pg_temp.check(pg_temp.sale('c2', jsonb_build_array(pg_temp.pl('T')), 30) = 50 and pg_temp.swap('c2x', 'items', pg_temp.items('c2', jsonb_build_array(pg_temp.back('c2', 'T')), jsonb_build_array(pg_temp.give('U')))) = '80.00/80.00/0.00/0.00', 'C2 third-party items the same way');
select pg_temp.check(pg_temp.sale('c3', jsonb_build_array(pg_temp.pl('B'))) = 100, 'C3 one more sale');
select pg_temp.check(pg_temp.swap('c3x', 'items', pg_temp.items('c3', jsonb_build_array(pg_temp.back('c3', 'B')), jsonb_build_array(pg_temp.give('Z')))) = 'A replacement product has no active price at the processing store', 'C3 a replacement without a price is still refused');
update public.store_product_prices set is_active = false where store_id = pg_temp.fx('st') and product_id = pg_temp.fx('B');
select pg_temp.check(pg_temp.shows('c3', 'B') = '-/100.00/-' and pg_temp.swap('c3x', 'items', pg_temp.items('c3', jsonb_build_array(pg_temp.back('c3', 'B')), jsonb_build_array(pg_temp.give('A')))) = 'Returned product has no active price at the processing store', 'C3 and so is a returned item without one');
update public.store_product_prices set is_active = true where store_id = pg_temp.fx('st') and product_id = pg_temp.fx('B');

-- ═════ D Whole bundles: their own prices ═════
create function pg_temp.quote(tag text, b text, nb text) returns text language plpgsql as $$ declare v jsonb; begin
  perform pg_temp.as_user(pg_temp.fx('s1')); v := public.exchange_bundle_preview(pg_temp.fx(tag), pg_temp.fx('st'), pg_temp.line(tag, b), pg_temp.fx(nb)); perform pg_temp.as_user(null, pg_temp.fx('own'));
  return coalesce(v->>'problem', (select string_agg(round((v->>k)::numeric, 2)::text, '/' order by n) from unnest(array['credit', 'replacement', 'topup', 'nonrefundable']) with ordinality y(k, n))); end $$;
select pg_temp.check(pg_temp.sale('d1', jsonb_build_array(pg_temp.bu('bAB')), 30) = 120 and pg_temp.shows('d1', 'bAB') = '150.00/120.00/150.00' and pg_temp.quote('d1', 'bAB', 'bCD') = '150.00/150.00/0.00/0.00'
    and pg_temp.swap('d1x', 'bundle', pg_temp.whole('d1', 'bAB', 'bCD')) = '150.00/150.00/0.00/0.00', 'D1 two bundles sold at S$150, the items of one worth S$200 and of the other S$320: nothing to pay');
select pg_temp.check(pg_temp.inv('d1x') = 'paid 150.00/150.00/-/0.00/0.00' and pg_temp.rows_of('d1x', 'returned') = 'X568 A 1 x 75.00 = 75.00, X568 B 1 x 75.00 = 75.00'
    and (select sum(line_total) = 150 and count(*) = 3 from public.product_exchange_items where exchange_id = pg_temp.fx('d1x') and direction = 'replacement'), 'D1 the items share the bundles'' prices: ' || pg_temp.rows_of('d1x', 'replacement'));
select pg_temp.check(pg_temp.sale('d2', jsonb_build_array(pg_temp.bu('bC1'))) = 110 and pg_temp.swap('d2x', 'bundle', pg_temp.whole('d2', 'bC1', 'bAB', 40)) = '110.00/150.00/40.00/0.00' and pg_temp.inv('d2x') = 'paid 150.00/110.00/-/40.00/40.00', 'D2 a dearer bundle: the difference of S$40');
select pg_temp.check(pg_temp.sale('d3', jsonb_build_array(pg_temp.bu('bAB'))) = 150 and pg_temp.swap('d3x', 'bundle', pg_temp.whole('d3', 'bAB', 'bDD')) = '150.00/80.00/0.00/70.00' and pg_temp.inv('d3x') = 'paid 80.00/80.00/-/0.00/0.00', 'D2 a cheaper one: nothing back');
select pg_temp.check(pg_temp.sale('d4', jsonb_build_array(pg_temp.bu('bThirds'))) = 20 and pg_temp.swap('d4x', 'bundle', pg_temp.whole('d4', 'bThirds', 'bThirds2', 5)) = '20.00/25.00/5.00/0.00', 'D3 S$20 for three items at S$10, for S$25');
select pg_temp.check((select string_agg(line_total::text, ',' order by line_total desc) from public.product_exchange_items where exchange_id = pg_temp.fx('d4x') and direction = 'returned') = '6.67,6.67,6.66'
    and (select sum(line_total) = 25 and min(line_total) >= 0 from public.product_exchange_items where exchange_id = pg_temp.fx('d4x') and direction = 'replacement') and pg_temp.inv('d4x') = 'paid 25.00/20.00/-/5.00/5.00', 'D3 the rows add up to the cent: ' || pg_temp.rows_of('d4x', 'replacement'));
select pg_temp.check(pg_temp.sale('d8', jsonb_build_array(pg_temp.bu('bCents'))) = 0.02 and pg_temp.swap('d8x', 'bundle', pg_temp.whole('d8', 'bCents', 'bCents')) = '0.02/0.02/0.00/0.00', 'D3 four items for S$0.02');
select pg_temp.check((select count(*) = 2 and bool_and(y.t = 0.02 and y.low >= 0) from (select sum(line_total) t, min(line_total) low from public.product_exchange_items where exchange_id = pg_temp.fx('d8x') group by direction) y), 'D3 and still its rows add up, none of them below zero');
select pg_temp.check(pg_temp.sale('d5', jsonb_build_array(pg_temp.bu('bOld'))) = 90 and pg_temp.sale('d6', jsonb_build_array(pg_temp.bu('bOdd'))) = 60, 'D4 a bundle of S$90, and one this store charges S$60 for (S$70 where it was set up)');
select public.set_promotion_prices(pg_temp.fx('bOld'), pg_temp.fx('st'), 40, null, false);
select pg_temp.check(pg_temp.quote('d5', 'bOld', 'bDD') = '90.00/80.00/0.00/10.00', 'D4 no longer sold here, it counts for the price it was set up with (' || pg_temp.quote('d5', 'bOld', 'bDD') || ')');
select pg_temp.check(pg_temp.quote('d6', 'bOdd', 'bDD') = '60.00/80.00/20.00/0.00', 'D4 this store''s price where it has one (' || pg_temp.quote('d6', 'bOdd', 'bDD') || ')');
select pg_temp.check(pg_temp.quote('d6', 'bOdd', 'bOld') = 'Bundle "X568 Bundle Old" is not sold at this store', 'D4 a replacement this store does not sell is still refused');
select public.set_promotion_prices(pg_temp.fx('bOld'), pg_temp.fx('st'), null, null, true);
select pg_temp.check(pg_temp.quote('d6', 'bOdd', 'bOld') = 'Bundle price unavailable at the processing store' and pg_temp.swap('d6x', 'bundle', pg_temp.whole('d6', 'bOdd', 'bOld')) = 'Bundle price unavailable at the processing store', 'D4 and so is one without a price here');

-- ═════ E The manual discount ═════
select pg_temp.check(pg_temp.sale('e' || n, jsonb_build_array(pg_temp.pl('A'))) = 100, 'E0 sale ' || n) from generate_series(1, 6) n;
select pg_temp.putj('state', to_jsonb(pg_temp.state()));
create function pg_temp.asks(extra jsonb, pay numeric default 0, p text default 'F') returns text language sql as
$$ select pg_temp.swap('eno', 'items', pg_temp.items('e1', jsonb_build_array(pg_temp.back('e1', 'A')), jsonb_build_array(pg_temp.give(p)), pay, extra)) $$;
select pg_temp.check(pg_temp.asks(pg_temp.off(300, why), 600) = 'Give the internal reason for the manual discount.', 'E1 a discount needs a reason (' || coalesce(quote_literal(why), 'none') || ')') from (values (null::text), (''), ('  '), (E' \n\t')) w(why);
select pg_temp.check(pg_temp.asks(pg_temp.off(900.01)) = 'The manual discount (S$900.01) is more than the additional charge (S$900.00).', 'E1 never more than the additional charge');
select pg_temp.check(pg_temp.asks(pg_temp.off(-5), 900) = 'The manual discount cannot be negative.', 'E1 never below zero');
select pg_temp.check(pg_temp.asks(jsonb_build_object('manual_discount', n, 'manual_discount_reason', 'x'), 900) = 'The manual discount must be an amount in dollars and cents.', 'E1 not ' || n) from unnest(array['NaN', 'Infinity', '10.005']) n;
select pg_temp.check(pg_temp.asks(pg_temp.off(5), 0, 'B') = 'Nothing is due on this exchange, so there is nothing to discount. Remove the manual discount.' and pg_temp.asks(pg_temp.off(5), 0, 'D') like 'Nothing is due on this exchange, so there is nothing to discount.%', 'E1 none when nothing is due');
select pg_temp.check(pg_temp.asks(pg_temp.off(300, repeat('x', 301)), 600) = 'The reason for the manual discount can be at most 300 characters.', 'E1 a reason of at most 300 characters');
select pg_temp.check(pg_temp.asks(pg_temp.off(300), 600.01) = 'Top-up payment (S$600.01) is more than the amount due (S$600.00)', 'E1 the payment is never more than what is left after it');
select pg_temp.check(pg_temp.asks(pg_temp.off(900), 1) like 'Nothing is due on this exchange, so no payment can be taken%', 'E1 all of it given: no payment');
select pg_temp.check(pg_temp.swap('eno', k, pg_temp.items('e1', jsonb_build_array(pg_temp.back('e1', 'A')), jsonb_build_array(pg_temp.give('F')), 600, pg_temp.off(300))) = 'A manual discount cannot be given on this kind of exchange. Reload the page and make the exchange again.', 'E1 not on the older kind ' || k)
  from unnest(array['product', 'bundle_component']) k;
select pg_temp.check(pg_temp.state() = pg_temp.js('state') #>> '{}', 'E1 and none of these left anything behind');

select pg_temp.check(pg_temp.swap('e1x', 'items', pg_temp.items('e1', jsonb_build_array(pg_temp.back('e1', 'A')), jsonb_build_array(pg_temp.give('F')), 600, pg_temp.off(300, E'  X568 regular customer \n'))) = '100.00/1000.00/600.00/0.00', 'E2 S$900 to pay, S$300 off: S$600');
select pg_temp.check((select manual_discount || '/' || manual_discount_reason from public.product_exchanges where id = pg_temp.fx('e1x')) = '300.00/X568 regular customer' and (pg_temp.js('e1x')->>'manual_discount')::numeric = 300, 'E2 the exchange keeps the amount and the reason');
select pg_temp.check(pg_temp.inv('e1x') = 'paid 1000.00/400.00/300.00/600.00/600.00' and (select manual_discount_reason = 'X568 regular customer' and exchange_credit_total = 100 from public.invoices where id = pg_temp.fx('e1x/inv'))
    and (select sum(line_discount) = 100 and sum(line_total) = 1000 from public.invoice_items where invoice_id = pg_temp.fx('e1x/inv')), 'E2 the invoice: S$100 exchange credit on its line, S$300 its own manual discount, S$600 paid (' || pg_temp.inv('e1x') || ')');
select pg_temp.check((select position('regular customer' in coalesce(notes, '')) = 0 from public.invoices where id = pg_temp.fx('e1x/inv')), 'E2 the reason is not in the invoice''s notes');
select pg_temp.as_user(pg_temp.fx('s1'));
select pg_temp.check((select manual_discount = 300 and replacement_total - (returned_credit - nonrefundable_amount) - foc_amount - manual_discount = topup_amount from public.report_exchange_invoices(pg_temp.fx('st'), null, null) where exchange_id = pg_temp.fx('e1x')), 'E2 the Exchange Invoices report has it, and its row adds up');
select pg_temp.check((select r.manual_discount = 300 and r.exchange_credit = 100 and r.voucher_discount = 0 and r.total_discount = 400 from public.report_discounts() r where r.invoice_id = pg_temp.fx('e1x/inv')), 'E2 the Discounts report: S$300 manual, S$100 exchange credit');
select pg_temp.check((select (x->>'additional_charge')::numeric = 600 and (x->>'outstanding')::numeric = 0 from public.exchange_payment_position(pg_temp.fx('e1x')) x), 'E2 S$600 charged and nothing owed');
select pg_temp.as_user(null, pg_temp.fx('own'));
create function pg_temp.earned(tag text) returns text language sql as $$
  select coalesce((select sum(line_amount) from public.commissions where invoice_id = pg_temp.fx(tag || '/inv') and tier = 'tier1' and status = 'earned'), 0)
      || '/' || coalesce((select sum(commission_amount) from public.staff_commissions where invoice_id = pg_temp.fx(tag || '/inv') and status = 'earned'), 0) $$;
create function pg_temp.staff_on(n numeric) returns text language sql as $$ select round(n * staff_commission_rate / 100, 2)::text from public.app_settings where id = true $$;
select pg_temp.check(pg_temp.earned('e1x') = '600.00/' || pg_temp.staff_on(600), 'E3 commission is on the S$600 that was paid (' || pg_temp.earned('e1x') || ')');
select pg_temp.check((select new_data->>'charge_before_discount' = '900.00' and new_data->>'manual_discount' = '300.00' and new_data->>'manual_discount_reason' = 'X568 regular customer' and new_data->>'topup' = '600.00' from public.audit_logs where record_id = pg_temp.fx('e1x') and action = 'exchange_completed')
    and (select new_data->>'manual_discount' = '300.00' and new_data->>'exchange_credit' = '100.00' and new_data->>'net_topup' = '600.00' from public.audit_logs where record_id = pg_temp.fx('e1x/inv') and action = 'exchange_invoice_created'), 'E3 the log says who took off how much and why');

select pg_temp.check(pg_temp.swap('e2x', 'items', pg_temp.items('e2', jsonb_build_array(pg_temp.back('e2', 'A')), jsonb_build_array(pg_temp.give('F')), 0, pg_temp.off(900))) = '100.00/1000.00/0.00/0.00', 'E4 all of it: nothing to pay');
select pg_temp.check(pg_temp.inv('e2x') = 'paid 1000.00/1000.00/900.00/0.00/0.00' and pg_temp.earned('e2x') = '0/0' and (select paid_at is not null and not coalesce(is_full_foc, false) from public.invoices where id = pg_temp.fx('e2x/inv')), 'E4 its invoice paid at S$0.00, no commission');
select pg_temp.check(pg_temp.swap('e3x', 'items', pg_temp.items('e3', jsonb_build_array(pg_temp.back('e3', 'A')), jsonb_build_array(pg_temp.give('F'), pg_temp.give('C', 2)), 200, pg_temp.off(140.01))) = '100.00/1240.00/999.99/0.00' and pg_temp.inv('e3x') = 'partially_paid 1240.00/240.01/140.01/999.99/200.00',
  'E5 S$1,140 to pay, S$140.01 off, S$200 of it now');
select pg_temp.check((select string_agg(line_discount::text, ' ' order by line_discount) = '19.35 80.65' from public.invoice_items where invoice_id = pg_temp.fx('e3x/inv')) and pg_temp.earned('e3x') = '200.00/' || pg_temp.staff_on(200), 'E5 only the S$100 credit is on its two lines, by their price; commission on the S$200 (' || pg_temp.earned('e3x') || ')');
select public.record_invoice_payment(pg_temp.fx('e3x/inv'), pg_temp.pays(799.99), gen_random_uuid());
select pg_temp.check(pg_temp.inv('e3x') = 'paid 1240.00/240.01/140.01/999.99/999.99' and pg_temp.earned('e3x') = '999.99/' || pg_temp.staff_on(999.99), 'E5 the rest later: commission on S$999.99 in all (' || pg_temp.earned('e3x') || ')');

select pg_temp.check(pg_temp.sale('e7', jsonb_build_array(pg_temp.bu('bC1'))) = 110 and pg_temp.swap('e7x', 'bundle', pg_temp.whole('e7', 'bC1', 'bAB', 40, pg_temp.off(15.5))) = 'Top-up payment (S$40.00) is more than the amount due (S$24.50)'
    and pg_temp.swap('e7x', 'bundle', pg_temp.whole('e7', 'bC1', 'bAB', 24, pg_temp.off(15.5))) = 'This exchange needs exactly S$24.50 paid now: S$24.00 was entered.', 'E6 a whole bundle: exactly what is left after the discount');
select pg_temp.check(pg_temp.swap('e7x', 'bundle', pg_temp.whole('e7', 'bC1', 'bAB', 24.5, pg_temp.off(15.5))) = '110.00/150.00/24.50/0.00', 'E6 S$40 to pay, S$15.50 off: S$24.50');
select pg_temp.check(pg_temp.inv('e7x') = 'paid 150.00/125.50/15.50/24.50/24.50' and (select manual_discount || '/' || manual_discount_reason from public.product_exchanges where id = pg_temp.fx('e7x')) = '15.50/X568 regular customer' and pg_temp.earned('e7x') = '24.50/' || pg_temp.staff_on(24.5)
    and (select new_data->>'charge_before_discount' = '40.00' and new_data->>'manual_discount' = '15.50' from public.audit_logs where record_id = pg_temp.fx('e7x') and action = 'bundle_exchange_completed'), 'E6 its invoice, commission and log (' || pg_temp.inv('e7x') || ')');
select pg_temp.check(pg_temp.sale('e8', jsonb_build_array(pg_temp.bu('bC1'))) = 110 and pg_temp.swap('e8x', 'bundle', pg_temp.whole('e8', 'bC1', 'bDD', 0, pg_temp.off(1))) like 'Nothing is due on this exchange, so there is nothing to discount.%'
    and pg_temp.swap('e8x', 'bundle', pg_temp.whole('e8', 'bC1', 'bAB', 0, pg_temp.off(40))) = '110.00/150.00/0.00/0.00', 'E6 none on a cheaper bundle; all of it on a dearer one');

-- An item of an invoice that was itself given a manual discount in an exchange: today's price again, and its own paid value right.
select pg_temp.putx('e9', pg_temp.fx('e1x/inv'));
select pg_temp.check(pg_temp.shows('e9', 'F') = '1000.00/700.00/1000.00', 'E7 what was paid for it: S$600 and the S$100 it was exchanged for (' || pg_temp.shows('e9', 'F') || ')');

-- ═════ F Without a discount ═════
select pg_temp.check(pg_temp.swap('f' || n, 'items', pg_temp.items('e' || (n + 3), jsonb_build_array(pg_temp.back('e' || (n + 3), 'A')), jsonb_build_array(pg_temp.give('C')), 20, x)) = '100.00/120.00/20.00/0.00', 'F1 no discount sent as ' || x::text)
  from (values (1, '{}'::jsonb), (2, '{"manual_discount": 0, "manual_discount_reason": "left in the box"}'), (3, '{"manual_discount": "", "manual_discount_reason": null}')) y(n, x);
select pg_temp.check(pg_temp.inv('f' || n) = 'paid 120.00/100.00/-/20.00/20.00' and (select manual_discount = 0 and manual_discount_reason is null from public.product_exchanges where id = pg_temp.fx('f' || n)) and (select manual_discount_reason is null from public.invoices where id = pg_temp.fx('f' || n || '/inv'))
    and (select not new_data ?| array['manual_discount', 'charge_before_discount', 'manual_discount_reason'] from public.audit_logs where record_id = pg_temp.fx('f' || n) and action = 'exchange_completed')
    and (select not new_data ? 'manual_discount' from public.audit_logs where record_id = pg_temp.fx('f' || n || '/inv') and action = 'exchange_invoice_created'), 'F1 and nothing of one recorded, ' || n) from generate_series(1, 3) n;

-- ═════ G Who may, and the table itself ═════
select pg_temp.check(not has_function_privilege(r, 'public.' || f, 'execute'), 'G1 ' || r || ' cannot call ' || f)
  from unnest(array['anon', 'authenticated']) r, unnest(array['exchange_manual_discount(numeric,numeric,text)', 'create_items_exchange(uuid,uuid,jsonb,jsonb,jsonb,text,text,numeric,text)', 'create_bundle_exchange(uuid,uuid,uuid,uuid,jsonb,text,text,numeric,text)',
    'exchange_credit_value(uuid,uuid,uuid,integer)', 'exchange_bundle_quote(uuid,uuid,uuid,uuid)', 'create_exchange_invoice(uuid)']) f;
select pg_temp.check(has_function_privilege('authenticated', 'public.' || f, 'execute') and not has_function_privilege('anon', 'public.' || f, 'execute'), 'G1 staff call ' || f || ', visitors do not')
  from unnest(array['create_exchange_with_details(text,jsonb)', 'report_exchange_invoices(uuid,date,date)', 'exchange_credit_preview(uuid,uuid)', 'exchange_bundle_preview(uuid,uuid,uuid,uuid)']) f;
create function pg_temp.seen(key text) returns text language plpgsql as $$ declare v text; n int; begin
  perform pg_temp.as_user(pg_temp.fx(key)); set local role authenticated;
  select coalesce(max(manual_discount_reason), 'none') into v from public.product_exchanges where manual_discount > 0 and processing_store_id = pg_temp.fx('st');
  update public.product_exchanges set manual_discount = 1, manual_discount_reason = 'x' where processing_store_id = pg_temp.fx('st'); get diagnostics n = row_count;
  reset role; perform pg_temp.as_user(null, pg_temp.fx('own')); return v || '/' || n; end $$;
grant select on fx to authenticated;
select pg_temp.check(pg_temp.seen('s1') = 'X568 regular customer/0', 'G2 the store''s staff read it and change nothing (' || pg_temp.seen('s1') || ')');
select pg_temp.check(pg_temp.seen('s2') = 'none/0', 'G2 staff of another store see none of it');
create function pg_temp.table_says(d numeric, why text) returns text language plpgsql as $$ declare c text; begin
  update public.product_exchanges set manual_discount = d, manual_discount_reason = why where id = pg_temp.fx('f1'); return 'kept';
  exception when check_violation then get stacked diagnostics c = constraint_name; return c; end $$;
select pg_temp.check(pg_temp.table_says(d, why) = 'product_exchanges_manual_discount', 'G3 the table refuses ' || d || ' with reason ' || coalesce(quote_literal(why), 'none'))
  from (values (5::numeric, null::text), (5, ' '), (-5, 'x'), (0, 'x'), ('NaN', 'x')) y(d, why);
select pg_temp.check(pg_temp.swap('gx', 'items', pg_temp.items('c3', jsonb_build_array(pg_temp.back('c3', 'B')), jsonb_build_array(pg_temp.give('A')))) = '100.00/100.00/0.00/0.00', 'G4 and the last sale is exchanged at the same price');

-- ═════ H The replacement invoice corrected later ═════
-- What the page sends to save a note on it: every line as it is, and the whole header, its discount included.
create function pg_temp.fix(tag text, extra jsonb default '{}') returns text language plpgsql as $$
declare i public.invoices; m text := 'saved'; begin
  select * into i from public.invoices where id = pg_temp.fx(tag || '/inv');
  perform pg_temp.as_user(pg_temp.fx('own'));
  begin
    perform public.correct_invoice(i.id, (select jsonb_agg(jsonb_build_object('invoice_item_id', id, 'kind', line_kind, 'product_id', product_id, 'quantity', quantity, 'unit_price', unit_price) order by id) from public.invoice_items where invoice_id = i.id),
      jsonb_build_object('customer_id', i.customer_id, 'store_id', i.store_id, 'notes', 'X568 the box was opened', 'print_note', null, 'preserve_issued_recipients', false, 'manual_discount', coalesce(i.manual_discount, 0),
        'manual_discount_reason', i.manual_discount_reason, 'discount_voucher_id', null, 'service_staff', (select coalesce(jsonb_agg(staff_id), '[]') from public.invoice_service_staff where invoice_id = i.id),
        'business_date', i.business_date, 'instalment_category', null, 'instalment_method_id', null, 'instalment_months', null, 'expected_edit_count', coalesce(i.edit_count, 0)) || extra, 'X568 a note', gen_random_uuid());
  exception when others then get stacked diagnostics m = message_text; end;
  perform pg_temp.as_user(null, pg_temp.fx('own')); return m; end $$;
create function pg_temp.kept(tag text) returns text language sql as
$$ select pg_temp.inv(tag) || ' ' || coalesce(manual_discount_reason, '-') || case when notes = 'X568 the box was opened' then ' noted' else '' end from public.invoices where id = pg_temp.fx(tag || '/inv') $$;
select pg_temp.check(pg_temp.fix('e2x') = 'saved' and pg_temp.kept('e2x') = 'paid 1000.00/1000.00/900.00/0.00/0.00 X568 regular customer noted', 'H1 discounted in full: the note is saved, and S$0.00 stays paid (' || pg_temp.kept('e2x') || ')');
select pg_temp.check(pg_temp.fix('e1x') = 'saved' and pg_temp.kept('e1x') = 'paid 1000.00/400.00/300.00/600.00/600.00 X568 regular customer noted' and pg_temp.earned('e1x') = '600.00/' || pg_temp.staff_on(600), 'H1 discounted in part: the money and the commission stay (' || pg_temp.kept('e1x') || ')');
select pg_temp.check(pg_temp.fix('e2x', jsonb_build_object('manual_discount', d)) in ('An exchange invoice is system-generated and cannot be edited', 'The items, prices and discount of this invoice come from its exchange, so they stay as they are.'),  -- 570's words
  'H2 its discount cannot be changed there, to S$' || d) from unnest(array[0, 899, 901]) d;
select pg_temp.check(pg_temp.kept('e2x') = 'paid 1000.00/1000.00/900.00/0.00/0.00 X568 regular customer noted', 'H2 and it did not');
select pg_temp.check(pg_temp.fix('a1', '{"manual_discount": null}') = 'saved' and pg_temp.kept('a1') = 'paid 468.00/468.00/-/0.00/0.00 - noted', 'H3 the same price, no discount: S$0.00 stays paid as well (' || pg_temp.kept('a1') || ')');
select pg_temp.check(pg_temp.sale('h1', jsonb_build_array(pg_temp.pl('A'))) = 100 and pg_temp.swap('h1x', 'items', pg_temp.items('h1', jsonb_build_array(pg_temp.back('h1', 'A')), jsonb_build_array(pg_temp.give('F')), 0, pg_temp.off(300))) = '100.00/1000.00/600.00/0.00'
    and pg_temp.fix('h1x') = 'saved' and pg_temp.kept('h1x') = 'unpaid 1000.00/400.00/300.00/600.00/0.00 X568 regular customer noted', 'H4 one still to be paid stays unpaid (' || pg_temp.kept('h1x') || ')');

set constraints all immediate;
\o
select case when count(*) = 0 then 'ALL PASSED' else 'FAILED: ' || string_agg(msg, ' ;; ' order by n) end as same_price_568 from failed;
do $$ begin if exists (select 1 from failed) then raise exception '% check(s) failed', (select count(*) from failed); end if; end $$;
rollback;
