-- 570: Correct Invoice on the invoice of an exchange (the Owner, 24 Dec 2026).
--
--   A  Everything that can be corrected, sent as the page sends it (0 for "no discount"): saved, and only that changes.
--   B  The exchange follows in its customer, date and "Raised by": only what was corrected, with an entry in the audit log.
--      "Raised by" is somebody who may raise an exchange.
--   C  Its items, prices, discount (and the reason for it) and store are refused in words, and nothing is left behind.
--   D  Its date: from the 1st of this month, not before the original sale, nor after a later exchange of its goods; an exchange from
--      an earlier month keeps its date.
--   E  Served by: 562's rule, as on every other invoice.
--   F  Who may correct it, that it takes a reason, and that the exchange is there and its store theirs.
--   G  The summary before saving says what the save then does. One given free of charge stays paid as well.
--   H  With a payment, a manual discount, or still to be paid: the money stays.
--   L  Its payments are corrected as on every other invoice: method, amount, date, in two, taken off, paid again. The goods stay.
--   I  A new exchange's invoice is signed by the person chosen under "Raised by".
--   J  Every other invoice is corrected as before.
--   K  570 goes in once, refuses functions and rights it does not know, and its undo brings the old refusal back.
--
-- Corrections are made on the page's own login (the authenticated role, row rules on). Today is the 20th of this month for the
-- whole test, so there are earlier days in it. Disposable local database only; everything is rolled back. Every name is invented,
-- emails are @example.com and phones are ACMA's fictional mobile range. 570 is installed when it is not in yet.
--   psql -X -f scripts/exchanges/tests/correct-exchange-invoice-570.sql
\set ON_ERROR_STOP on
select current_database() = 'postgres' as on_hosted \gset
\if :on_hosted
do $$ begin raise exception 'not run: a database named postgres may be a hosted project''s'; end $$;
\endif
\o /dev/null
begin;
set local statement_timeout = '120s';
select position('570' in pg_get_functiondef('public.correct_invoice(uuid,jsonb,jsonb,text,uuid)'::regprocedure)) = 0 as need_570 \gset
\if :need_570
\ir ../../../supabase/570_an_exchange_invoice_can_be_corrected.sql
\endif
set local lock_timeout = '10s';
create or replace function public.sg_today() returns date language sql stable as $$ select date_trunc('month', now() at time zone 'Asia/Singapore')::date + 19 $$;

create temp sequence checks;
create temp table failed(n serial, msg text);
create function pg_temp.check(ok boolean, msg text) returns void language plpgsql as
$$begin perform nextval('pg_temp.checks'); if ok is distinct from true then insert into failed(msg) values (msg); raise notice 'FAIL  %', msg; else raise notice 'PASS  %', msg; end if; end$$;
create temp table fx(k text primary key, v uuid);
create function pg_temp.fx(key text) returns uuid language sql as $$ select v from fx where k = key $$;
create function pg_temp.putx(key text, val uuid) returns uuid language sql as $$ insert into fx values (key, val) on conflict (k) do update set v = excluded.v returning v $$;
create function pg_temp.who(variadic keys text[]) returns jsonb language sql as $$ select coalesce(jsonb_agg(pg_temp.fx(k) order by n), '[]') from unnest(keys) with ordinality u(k, n) $$;
create function pg_temp.day(n int) returns date language sql as $$ select date_trunc('month', public.sg_today()::timestamp)::date + n - 1 $$;  -- the nth of this month
create function pg_temp.said(d date) returns text language sql as $$ select to_char(d, 'FMDD Mon YYYY') $$;
create function pg_temp.as_user(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', case when p is null then '' else json_build_object('sub', p, 'role', 'authenticated')::text end, true);
  perform set_config('request.jwt.claim.sub', coalesce(p, pg_temp.fx('own'))::text, true);
end $$;

do $$
declare u uuid; v uuid; x record;
begin
  insert into app_settings default values on conflict do nothing;
  for x in select * from (values ('own', 'X570 Owner', 'owner'), ('man', 'X570 Manager', 'manager'), ('far', 'X570 Manager Elsewhere', 'manager'), ('s1', 'X570 Staff One', 'staff'),
                                 ('s2', 'X570 Staff Two', 'staff'), ('left', 'X570 Staff Who Left', 'staff'), ('gone', 'X570 Staff Deleted', 'staff'), ('stock', 'X570 Stock', 'inventory_manager'), ('adm', 'X570 Admin', 'admin')) y(k, n, r) loop
    insert into auth.users(id, email) values (gen_random_uuid(), 'x570-' || x.k || '@example.com') returning id into u;
    insert into profiles(id, full_name, email, role) values (u, x.n, 'x570-' || x.k || '@example.com', x.r::user_role);
    perform pg_temp.putx(x.k, u);
  end loop;
  perform pg_temp.as_user(null);
  insert into stores(name, code, country_code) values ('X570 Store', 'X570', 'SG') returning id into v; perform pg_temp.putx('st', v);
  insert into stores(name, code, country_code) values ('X570 Other', 'X570O', 'SG') returning id into v; perform pg_temp.putx('st2', v);
  insert into user_store_assignments(user_id, store_id) select pg_temp.fx(k), pg_temp.fx(s) from (values ('man', 'st'), ('man', 'st2'), ('far', 'st2'), ('s1', 'st'), ('s2', 'st'), ('left', 'st'), ('stock', 'st')) y(k, s);
  for x in select * from (values ('cust', 'X570 Buyer', '+61491570156'), ('cust2', 'X570 Other Buyer', '+61491570157'), ('ref', 'X570 Referrer', '+61491570158')) y(k, n, p) loop
    insert into customers(full_name, phone) values (x.n, x.p) returning id into v; perform pg_temp.putx(x.k, v);
  end loop;
  insert into customer_affiliates(customer_id, status, activated_at, activated_by) values (pg_temp.fx('ref'), 'active', now(), pg_temp.fx('own')) returning id into v; perform pg_temp.putx('aff', v);
  insert into payment_methods(name, is_active) values ('X570 Cash', true) returning id into v; perform pg_temp.putx('cash', v);
  insert into payment_methods(name, is_active) values ('X570 Card', true) returning id into v; perform pg_temp.putx('card', v);
  for x in select * from (values ('Pillow', 468), ('Corset', 468), ('Chair', 600), ('Socks', 20)) y(k, p) loop
    insert into products(name, sku, product_type) values ('X570 ' || x.k, 'X570' || x.k, 'own') returning id into v; perform pg_temp.putx(x.k, v);
    insert into store_inventory(store_id, product_id, current_qty) values (pg_temp.fx('st'), v, 50), (pg_temp.fx('st2'), v, 50);
    perform set_product_prices(pg_temp.fx('st'), v, x.p, x.p, 'available'), set_product_prices(pg_temp.fx('st2'), v, x.p, x.p, 'available');
  end loop;
  insert into vouchers(name, code, selling_price) values ('X570 Voucher', 'X570V', 10) returning id into v; perform pg_temp.putx('voucher', v);
end $$;

-- A pillow sold on that day, paid in cash; then exchanged today for something else, by s1, with Staff Two under "Raised by".
create function pg_temp.sale(tag text, d date default public.sg_today() - 5, p text default 'Pillow') returns void language plpgsql as $$
declare v uuid; begin
  perform pg_temp.as_user(null);
  v := public.create_invoice_with_details(pg_temp.fx('st'), pg_temp.fx('cust'), jsonb_build_array(jsonb_build_object('kind', 'product', 'product_id', pg_temp.fx(p), 'quantity', 1)),
         jsonb_build_object('business_date', d, 'service_staff', pg_temp.who('s1'), 'affiliate_id', pg_temp.fx('aff')));
  perform public.record_invoice_payment(v, jsonb_build_array(jsonb_build_object('payment_method_id', pg_temp.fx('cash'), 'amount', (select total_amount from public.invoices where id = v))), gen_random_uuid());
  perform pg_temp.putx(tag || '/sale', v);
end $$;
create function pg_temp.swap(tag text, p text default 'Corset', pay numeric default 0, extra jsonb default '{}', d date default public.sg_today() - 5) returns text language plpgsql as $$
declare e uuid; begin
  perform pg_temp.sale(tag, d);
  perform pg_temp.as_user(pg_temp.fx('s1'));
  e := (public.create_exchange_with_details('items', jsonb_build_object('original_invoice_id', pg_temp.fx(tag || '/sale'), 'processing_store_id', pg_temp.fx('st'), 'reason', 'X570 swap', 'served_by', pg_temp.who('s1'), 'raised_by', pg_temp.fx('s2'),
    'returned', (select jsonb_agg(jsonb_build_object('invoice_item_id', id, 'quantity', 1)) from public.invoice_items where invoice_id = pg_temp.fx(tag || '/sale')),
    'replacement', jsonb_build_array(jsonb_build_object('product_id', pg_temp.fx(p), 'quantity', 1)),
    'payments', case when pay > 0 then jsonb_build_array(jsonb_build_object('payment_method_id', pg_temp.fx('cash'), 'amount', pay)) else '[]' end) || extra)->>'id')::uuid;
  set constraints public.exchange_creates_invoice immediate; set constraints public.exchange_creates_invoice deferred;
  perform pg_temp.as_user(null);
  perform pg_temp.putx(tag || '/ex', e), pg_temp.putx(tag, (select id from public.invoices where exchange_id = e and is_exchange));
  return pg_temp.money(tag);
end $$;
create function pg_temp.money(tag text) returns text language sql as
$$ select status || ' ' || subtotal || '/' || discount_total || '/' || coalesce(manual_discount::text, '-') || '/' || total_amount || '/' || paid_amount from public.invoices where id = pg_temp.fx(tag) $$;

-- What the page sends: every line as it is, and the whole header, 0 for "no discount".
create function pg_temp.lines(tag text, extra jsonb default '{}') returns jsonb language sql as
$$ select jsonb_agg(jsonb_build_object('invoice_item_id', id, 'kind', line_kind, 'product_id', product_id, 'quantity', quantity, 'unit_price', unit_price, 'foc_quantity', 0, 'foc_reason_id', null, 'foc_reason', null,
     'line_discount_type', null, 'line_voucher_id', null, 'line_discount_amount', null, 'line_discount_percent', null, 'line_discount_reason', null) || extra order by id) from public.invoice_items where invoice_id = pg_temp.fx(tag) $$;
create function pg_temp.header(tag text) returns jsonb language sql as
$$ select jsonb_build_object('customer_id', customer_id, 'store_id', store_id, 'notes', notes, 'print_note', print_note, 'preserve_issued_recipients', false, 'manual_discount', coalesce(manual_discount, 0), 'discount_voucher_id', discount_voucher_id,
     'service_staff', (select coalesce(jsonb_agg(staff_id), '[]') from public.invoice_service_staff where invoice_id = i.id), 'business_date', business_date, 'instalment_category', null, 'instalment_method_id', null, 'instalment_months', null,
     'manual_discount_reason', manual_discount_reason, 'expected_edit_count', coalesce(edit_count, 0), 'payment_methods', '[]'::jsonb, 'payment_corrections', '[]'::jsonb, 'payment_removals', '[]'::jsonb) from public.invoices i where id = pg_temp.fx(tag) $$;
-- Saved as the page saves it ("without" names what is left out): 'saved', or what it was refused with (and then nothing of it is left).
create function pg_temp.fix(tag text, extra jsonb default '{}', who text default 'own', lines jsonb default null, why text default 'X570 a correction') returns text language plpgsql as $$
declare id uuid := pg_temp.fx(tag); it jsonb := coalesce(lines, pg_temp.lines(tag)); h jsonb := (pg_temp.header(tag) || extra) - 'without' - coalesce(extra->>'without', ''); v jsonb; m text; begin
  perform pg_temp.as_user(pg_temp.fx(who));
  begin
    execute 'set local role authenticated';
    v := public.correct_invoice(id, it, h, why, gen_random_uuid());
    execute 'reset role';
    m := case when v ? 'unchanged' then 'unchanged' when (v->>'success')::boolean then 'saved' end;
  exception when others then get stacked diagnostics m = message_text; end;
  perform pg_temp.as_user(null); return m; end $$;
-- The summary before saving: total and status it foresees, or what it would be refused with.
create function pg_temp.foresees(tag text, extra jsonb default '{}', lines jsonb default null, who text default 'own') returns text language plpgsql as $$
declare id uuid := pg_temp.fx(tag); h jsonb := pg_temp.header(tag) || extra || jsonb_build_object('items', coalesce(lines, pg_temp.lines(tag))); v jsonb; m text; begin
  perform pg_temp.as_user(pg_temp.fx(who));
  begin
    execute 'set local role authenticated';
    v := public.preview_invoice_correction(id, h);
    execute 'reset role';
    m := coalesce((select 'refused: ' || (r->>'detail') from jsonb_array_elements(v->'needs_review') r where r->>'area' = 'correction'),
      (v->'outcome'->>'total_after') || ' ' || (v->'outcome'->>'status_after') || ', owing ' || (v->'outcome'->>'outstanding_after') || ': ' || (select e->>'detail' from jsonb_array_elements(v->'effects') e where e->>'area' = 'total'));
  exception when others then get stacked diagnostics m = message_text; end;
  perform pg_temp.as_user(null); return m; end $$;

create function pg_temp.names(tag text) returns text language sql as
$$ select coalesce(string_agg(p.full_name, ', ' order by p.full_name), 'nobody') from public.invoice_service_staff s join public.profiles p on p.id = s.staff_id where s.invoice_id = pg_temp.fx(tag) $$;
-- The invoice and its exchange, but for what a save always writes (when, by whom, the counts of edits and of date changes).
create function pg_temp.inv(tag text) returns jsonb language sql as $$ select to_jsonb(i) - array['updated_at', 'edited_at', 'edited_by', 'edit_count', 'business_date_version'] || jsonb_build_object('served', pg_temp.names(tag)) from public.invoices i where id = pg_temp.fx(tag) $$;
create function pg_temp.ex(tag text) returns jsonb language sql as $$ select to_jsonb(e) - 'updated_at' from public.product_exchanges e where id = pg_temp.fx(tag || '/ex') $$;
-- What is different in b.
create function pg_temp.diff(a jsonb, b jsonb) returns text language sql as $$ select coalesce(string_agg(k, ' ' order by k), 'nothing') from jsonb_object_keys(a || b) k where a->k is distinct from b->k $$;
-- Everything else a correction must leave alone on an exchange invoice: its lines, payments, stock, commission, and every other invoice and exchange.
create function pg_temp.rest(tag text) returns text language plpgsql as $$
declare r text := ''; v text; t text; begin
  foreach t in array array['invoice_items', 'invoice_payments', 'stock_movements', 'staff_commissions', 'commissions', 'store_inventory', 'product_exchange_items', 'product_exchange_payments', 'product_exchange_service_staff'] loop
    execute format('select count(*) || md5(coalesce(string_agg((to_jsonb(x) - ''updated_at'')::text, ''|'' order by (to_jsonb(x) - ''updated_at'')::text collate "C"), '''')) from public.%I x', t) into v; r := r || t || v;
  end loop;
  return md5(r || (select md5(string_agg((to_jsonb(i) - 'updated_at')::text, '|' order by id)) from public.invoices i where id <> pg_temp.fx(tag))
    || (select md5(coalesce(string_agg((to_jsonb(e) - 'updated_at')::text, '|' order by id), '')) from public.product_exchanges e where id <> pg_temp.fx(tag || '/ex')));
end $$;
-- One correction, in one line: what it said | what changed on the invoice | on the exchange | whether the rest stayed.
create function pg_temp.does(tag text, extra jsonb default '{}', who text default 'own', lines jsonb default null) returns text language plpgsql as $$
declare i jsonb := pg_temp.inv(tag); e jsonb := pg_temp.ex(tag); r text := pg_temp.rest(tag); m text; begin
  m := pg_temp.fix(tag, extra, who, lines);
  return m || ' | ' || pg_temp.diff(i, pg_temp.inv(tag)) || ' | ' || pg_temp.diff(e, pg_temp.ex(tag)) || case when pg_temp.rest(tag) = r then '' else ' | the rest changed' end;
end $$;
create function pg_temp.logged(tag text) returns bigint language sql as $$ select count(*) from public.audit_logs where table_name = 'product_exchanges' and record_id = pg_temp.fx(tag || '/ex') and action = 'exchange_corrected' $$;
create function pg_temp.edits(tag text) returns int language sql as $$ select coalesce(edit_count, 0) from public.invoices where id = pg_temp.fx(tag) $$;

-- ═════ A What can be corrected ═════
select pg_temp.check(pg_temp.swap('a') = 'paid 468.00/468.00/-/0.00/0.00', 'A0 a pillow for a corset at the same price: S$0.00, paid, no discount');
select pg_temp.check(pg_temp.does('a') = 'unchanged | nothing | nothing' and pg_temp.edits('a') = 0, 'A1 nothing changed, sent as the page sends it: nothing is saved');
select pg_temp.check(pg_temp.does('a', x) = 'saved | ' || c || ' | nothing' and pg_temp.edits('a') = n, 'A' || n + 1 || ' ' || w)
  from (values (1, 'the internal notes', '{"notes": "X570 the box was opened"}'::jsonb, 'notes'),
               (2, 'the printed note', '{"print_note": "X570 thank you"}', 'print_note'),
               (3, 'who served', jsonb_build_object('service_staff', pg_temp.who('own', 's1')), 'served'),
               (4, 'the referrer, to none', '{"affiliate_id": null}', 'affiliate_id affiliate_selection_explicit'),
               (5, 'and to somebody', jsonb_build_object('affiliate_id', pg_temp.fx('aff')), 'affiliate_id')) y(n, w, x, c);
select pg_temp.check(pg_temp.money('a') = 'paid 468.00/468.00/-/0.00/0.00' and pg_temp.names('a') = 'X570 Owner, X570 Staff One', 'A7 after all five: still S$0.00, paid, no discount, and served by the two');
select pg_temp.check(pg_temp.does('a', '{"notes": "X570 sent as none", "manual_discount": null}') = 'saved | notes | nothing', 'A8 "no discount" sent as none is the same');
select pg_temp.check((select count(*) = 6 and bool_and(edit_reason = 'X570 a correction' and edited_by = pg_temp.fx('own')) from public.invoice_revisions where invoice_id = pg_temp.fx('a') and not coalesce((snapshot->>'unchanged')::boolean, false)), 'A9 each is in the revision history, with its reason');
select pg_temp.check(pg_temp.logged('a') = 0, 'A9 and none of them is an entry on the exchange');

-- ═════ B The exchange follows ═════
select pg_temp.check(pg_temp.does('a', jsonb_build_object('customer_id', pg_temp.fx('cust2'))) = 'saved | customer_id | customer_id' and (pg_temp.ex('a')->>'customer_id')::uuid = pg_temp.fx('cust2'), 'B1 another customer: on the exchange too');
select pg_temp.check(pg_temp.does('a', jsonb_build_object('business_date', public.sg_today() - 2)) = 'saved | business_date | exchange_date' and (pg_temp.ex('a')->>'exchange_date')::date = public.sg_today() - 2, 'B2 another day: on the exchange too');
select pg_temp.check(pg_temp.does('a', jsonb_build_object('created_by', pg_temp.fx('s1'))) = 'saved | created_by | raised_by' and (pg_temp.ex('a')->>'raised_by')::uuid = pg_temp.fx('s1'), 'B3 another person under "Raised by": on the exchange too');
select pg_temp.check(pg_temp.does('a', jsonb_build_object('customer_id', pg_temp.fx('cust'), 'business_date', public.sg_today(), 'created_by', pg_temp.fx('s2'))) = 'saved | business_date created_by customer_id | customer_id exchange_date raised_by', 'B4 all three at once');
select pg_temp.check(pg_temp.logged('a') = 4 and (select old_data = jsonb_build_object('customer_id', pg_temp.fx('cust2'), 'exchange_date', public.sg_today() - 2, 'raised_by', pg_temp.fx('s1')) and new_data = jsonb_build_object('customer_id', pg_temp.fx('cust'), 'exchange_date', public.sg_today(), 'raised_by', pg_temp.fx('s2'))
      and changed_by = pg_temp.fx('own') and store_id = pg_temp.fx('st') and module = 'exchanges' and reason = 'X570 a correction' from public.audit_logs where record_id = pg_temp.fx('a/ex') and action = 'exchange_corrected' and new_data->>'raised_by' = pg_temp.fx('s2')::text and old_data->>'raised_by' = pg_temp.fx('s1')::text), 'B5 each is in the audit log: before, after, who and why');
-- An invoice made before 570 is signed by whoever entered the exchange; the exchange already says who raised it.
update public.invoices set created_by = pg_temp.fx('own') where id = pg_temp.fx('a');
select pg_temp.check(pg_temp.does('a', jsonb_build_object('created_by', pg_temp.fx('s2'))) = 'saved | created_by | nothing' and pg_temp.logged('a') = 4, 'B6 set to the one the exchange has already: the exchange is as it was, and no entry');
-- What the exchange has of its own stays when something else is corrected.
update public.product_exchanges set exchange_date = null, raised_by = pg_temp.fx('own') where id = pg_temp.fx('a/ex');
select pg_temp.check(pg_temp.does('a', jsonb_build_object('customer_id', pg_temp.fx('cust2'))) = 'saved | customer_id | customer_id', 'B7 only what was corrected is written on the exchange');
select pg_temp.check((select customer_id = pg_temp.fx('cust') from public.invoices where id = pg_temp.fx('a/sale')), 'B8 the original sale keeps its own customer');
-- Whoever raises an exchange is checked when it is made (set_exchange_details); so here too, by the page and by a direct call.
update public.profiles set is_active = false where id = pg_temp.fx('left');
update public.profiles set deleted_at = now() where id = pg_temp.fx('gone');
select pg_temp.check(pg_temp.does('a', jsonb_build_object('created_by', v), w) = 'An exchange is raised by an active Owner, Admin, Manager or Staff member. Choose one of them under "Raised by". | nothing | nothing', 'B9 "Raised by" is not ' || n || ', for ' || w)
  from unnest(array['own', 'man']) w, (values (pg_temp.fx('stock')::text, 'an Inventory Manager'), (pg_temp.fx('left')::text, 'someone who has left'), (pg_temp.fx('gone')::text, 'someone deleted'), (gen_random_uuid()::text, 'nobody we know'), ('', 'empty')) y(v, n);
select pg_temp.check(pg_temp.foresees('a', jsonb_build_object('created_by', pg_temp.fx('stock'))) = 'refused: An exchange is raised by an active Owner, Admin, Manager or Staff member. Choose one of them under "Raised by".', 'B9 the summary says it before saving');
select pg_temp.check(pg_temp.does('a', jsonb_build_object('created_by', pg_temp.fx(k))) = 'saved | created_by | raised_by', 'B10 it can be ' || n) from (values ('adm', 'an Admin'), ('man', 'a Manager'), ('own', 'the Owner')) y(k, n);
update public.profiles set is_active = false where id = pg_temp.fx('man');
select pg_temp.check(pg_temp.does('a', jsonb_build_object('notes', 'X570 signed by the Owner')) = 'saved | notes | nothing' and pg_temp.does('a', jsonb_build_object('created_by', pg_temp.fx('own'), 'notes', 'X570 the same')) = 'saved | notes | nothing', 'B11 only a change of it is checked');
update public.invoices set created_by = pg_temp.fx('man') where id = pg_temp.fx('a'); update public.product_exchanges set raised_by = pg_temp.fx('man') where id = pg_temp.fx('a/ex');
select pg_temp.check(pg_temp.does('a', jsonb_build_object('created_by', pg_temp.fx('man'), 'notes', 'X570 raised by one who left')) = 'saved | notes | nothing', 'B11 someone who raised it and has left since stays on it');
update public.profiles set is_active = true where id in (pg_temp.fx('left'), pg_temp.fx('man'));

-- ═════ C Its items, prices, discount and store ═════
select pg_temp.check(pg_temp.swap('c', 'Chair', 100, '{"manual_discount": 32, "manual_discount_reason": "X570 regular customer"}') = 'paid 600.00/500.00/32.00/100.00/100.00', 'C0 a dearer chair, S$32 off, S$100 paid');
create temp table keep as select pg_temp.inv(t) as i, pg_temp.ex(t) as e, pg_temp.rest(t) as r, pg_temp.edits(t) as n, t from unnest(array['a', 'c']) t;
select pg_temp.check(pg_temp.fix(t, x, 'own', l) = 'The items, prices and discount of this invoice come from its exchange, so they stay as they are.', 'C1 ' || w || case t when 'a' then ', on an even exchange' else ', on a discounted one' end)
  from unnest(array['a', 'c']) t, lateral (values ('two of them', '{}'::jsonb, pg_temp.lines(t, '{"quantity": 2}')), ('another price', '{}', pg_temp.lines(t, '{"unit_price": 1}')), ('another item', '{}', pg_temp.lines(t, jsonb_build_object('product_id', pg_temp.fx('Socks')))),
    ('given free', '{}', pg_temp.lines(t, '{"foc_quantity": 1, "foc_reason": "X570"}')), ('a line discount', '{}', pg_temp.lines(t, '{"line_discount_type": "manual", "line_discount_amount": 5, "line_discount_reason": "X570"}')),
    ('a second item', '{}', pg_temp.lines(t) || jsonb_build_array(jsonb_build_object('kind', 'product', 'product_id', pg_temp.fx('Socks'), 'quantity', 1))), ('S$10 off', '{"manual_discount": 10, "manual_discount_reason": "X570"}', null),
    ('a discount voucher', jsonb_build_object('discount_voucher_id', pg_temp.fx('voucher')), null)) y(w, x, l);
select pg_temp.check(pg_temp.fix('c', jsonb_build_object('manual_discount', d)) = 'The items, prices and discount of this invoice come from its exchange, so they stay as they are.', 'C2 its S$32 changed to ' || coalesce(d::text, 'none')) from unnest(array[0, 31.99, 33, null]::numeric[]) d;
select pg_temp.check(pg_temp.fix('c', jsonb_build_object('manual_discount_reason', r)) = 'The items, prices and discount of this invoice come from its exchange, so they stay as they are.', 'C2 the reason for its S$32 ' || w) from (values ('X570 another one', 'reworded'), ('', 'emptied'), (null, 'sent as none')) y(r, w);
select pg_temp.check(pg_temp.fix('c', '{"manual_discount_reason": "  X570 regular customer "}') = 'unchanged', 'C2 the same reason with spaces round it is the same');
select pg_temp.check(pg_temp.fix(t, jsonb_build_object('store_id', pg_temp.fx('st2'))) = 'The goods of this exchange came back to X570 Store and left from there, so its invoice stays at that store.', 'C3 another store') from unnest(array['a', 'c']) t;
select pg_temp.check(pg_temp.fix('a', '{"notes": "X570 with it"}', 'own', pg_temp.lines('a', '{"quantity": 2}')) like 'The items, prices and discount%', 'C4 refused as a whole, with a note that could have been saved');
select pg_temp.check(pg_temp.inv(t) = i and pg_temp.ex(t) = e and pg_temp.rest(t) = r and pg_temp.edits(t) = n, 'C5 nothing of these is left behind' || case t when 'a' then ' on the first' else ' on the second' end) from keep;

-- ═════ D Its date ═════
select pg_temp.check(pg_temp.swap('d1', d => pg_temp.day(10)) like 'paid %' and pg_temp.swap('d2', d => pg_temp.day(1) - 6) like 'paid %', 'D0 two exchanges of today: one sold on the 10th, one sold last month');
select pg_temp.check(pg_temp.fix('d1', jsonb_build_object('business_date', pg_temp.day(9))) = 'An exchange cannot be dated before the original sale (' || pg_temp.said(pg_temp.day(10)) || ').', 'D1 not the day before the sale');
select pg_temp.check(pg_temp.does('d1', jsonb_build_object('business_date', pg_temp.day(10))) = 'saved | business_date | exchange_date', 'D1 the day of the sale');
select pg_temp.check(pg_temp.fix('d2', jsonb_build_object('business_date', pg_temp.day(1) - 1)) = 'An exchange can be dated from the 1st of this month (' || pg_temp.said(pg_temp.day(1)) || ') at the earliest. An earlier month may already be in Xero.', 'D2 not the last day of last month');
select pg_temp.check(pg_temp.does('d2', jsonb_build_object('business_date', pg_temp.day(1))) = 'saved | business_date | exchange_date', 'D2 the 1st of this month');
select pg_temp.check(pg_temp.fix('d2', jsonb_build_object('business_date', public.sg_today() + 1)) = 'The invoice date cannot be after today.' and pg_temp.fix('d2', '{"business_date": null}') = 'Keep the invoice date; it cannot be cleared.', 'D3 not tomorrow, and not cleared');
-- Made last month, on its last day; and one from before exchanges and invoices had a date (production has one).
select pg_temp.check(pg_temp.swap('d3', d => pg_temp.day(1) - 6) like 'paid %', 'D4 a third one');
set local session_replication_role = replica;  -- an invoice's creation time is locked
update public.invoices set business_date = case when id = pg_temp.fx('d2') then pg_temp.day(1) - 1 end, created_at = created_at - interval '1 month' where id in (pg_temp.fx('d2'), pg_temp.fx('d3'));
update public.product_exchanges set exchange_date = case when id = pg_temp.fx('d2/ex') then pg_temp.day(1) - 1 end where id in (pg_temp.fx('d2/ex'), pg_temp.fx('d3/ex'));
set local session_replication_role = origin;
select pg_temp.check(pg_temp.fix(t, jsonb_build_object('business_date', d)) = 'This exchange is from an earlier month, which may already be in Xero, so its date stays as it is.', 'D4 from an earlier month' || case t when 'd3' then ' (no date of its own)' else '' end || ': not to ' || w)
  from unnest(array['d2', 'd3']) t, (values (pg_temp.day(1) - 2, 'another day of it'), (pg_temp.day(1), 'this month'), (public.sg_today(), 'today')) y(d, w);
select pg_temp.check(pg_temp.does('d2', '{"notes": "X570 last month"}') = 'saved | notes | nothing' and pg_temp.does('d3', '{"notes": "X570 no date"}') = 'saved | notes | nothing', 'D5 the rest of both can still be corrected');

-- Its goods exchanged again: this invoice is the original sale of that one.
create function pg_temp.again(tag text, of text, d date, p text default null) returns text language plpgsql as $$
declare e uuid; begin
  perform pg_temp.as_user(pg_temp.fx('s1'));
  e := (public.create_exchange_with_details('items', jsonb_build_object('original_invoice_id', pg_temp.fx(of), 'processing_store_id', pg_temp.fx('st'), 'reason', 'X570 again', 'served_by', pg_temp.who('s1'), 'raised_by', pg_temp.fx('s2'), 'exchange_date', d,
    'returned', (select jsonb_agg(jsonb_build_object('invoice_item_id', id, 'quantity', 1)) from public.invoice_items where invoice_id = pg_temp.fx(of) and product_id = coalesce(pg_temp.fx(p), product_id)),
    'replacement', jsonb_build_array(jsonb_build_object('product_id', pg_temp.fx('Pillow'), 'quantity', 1)), 'payments', '[]'::jsonb))->>'id')::uuid;
  set constraints public.exchange_creates_invoice immediate; set constraints public.exchange_creates_invoice deferred;
  perform pg_temp.as_user(null);
  perform pg_temp.putx(tag || '/ex', e), pg_temp.putx(tag, (select id from public.invoices where exchange_id = e and is_exchange));
  return (select business_date::text from public.invoices where id = pg_temp.fx(tag));
end $$;
select pg_temp.check(pg_temp.swap('d5', extra => jsonb_build_object('exchange_date', pg_temp.day(16))) like 'paid %' and pg_temp.again('d6', 'd5', pg_temp.day(18)) = pg_temp.day(18)::text, 'D6 an exchange of the 16th, whose goods were exchanged again on the 18th');
select pg_temp.check(pg_temp.does('d5', jsonb_build_object('business_date', pg_temp.day(19))) = 'Goods of this invoice were exchanged again on ' || pg_temp.said(pg_temp.day(18)) || ', so it cannot be dated after that day. | nothing | nothing', 'D6 the first is not dated after the second');
select pg_temp.check(pg_temp.does('d5', jsonb_build_object('business_date', pg_temp.day(18))) = 'saved | business_date | exchange_date' and pg_temp.fix('d6', jsonb_build_object('business_date', pg_temp.day(17))) = 'An exchange cannot be dated before the original sale (' || pg_temp.said(pg_temp.day(18)) || ').', 'D6 the same day is right, and the second not before the first');
select pg_temp.check(pg_temp.does('d6', jsonb_build_object('business_date', pg_temp.day(19))) = 'saved | business_date | exchange_date' and pg_temp.does('d5', jsonb_build_object('business_date', pg_temp.day(19))) = 'saved | business_date | exchange_date', 'D7 once the second is moved, the first can follow');
update public.product_exchanges set status = 'reversed' where id = pg_temp.fx('d6/ex');
select pg_temp.check(pg_temp.does('d5', jsonb_build_object('business_date', pg_temp.day(20))) = 'saved | business_date | exchange_date', 'D8 one that was taken back does not count');
update public.product_exchanges set status = 'completed' where id = pg_temp.fx('d6/ex');
select pg_temp.check(pg_temp.swap('d7', pay => 20, extra => jsonb_build_object('exchange_date', pg_temp.day(16), 'replacement', jsonb_build_array(jsonb_build_object('product_id', pg_temp.fx('Corset'), 'quantity', 1), jsonb_build_object('product_id', pg_temp.fx('Socks'), 'quantity', 1)))) like 'paid 488.00/%'
  and pg_temp.again('d8', 'd7', pg_temp.day(17), 'Corset') = pg_temp.day(17)::text and pg_temp.again('d9', 'd7', pg_temp.day(19), 'Socks') = pg_temp.day(19)::text, 'D9 a corset and socks of the 16th, the one exchanged again on the 17th, the other on the 19th');
select pg_temp.check(pg_temp.fix('d7', jsonb_build_object('business_date', pg_temp.day(18))) = 'Goods of this invoice were exchanged again on ' || pg_temp.said(pg_temp.day(17)) || ', so it cannot be dated after that day.', 'D9 the first of the two counts');
set local session_replication_role = replica;
update public.product_exchanges set exchange_date = null, created_at = (pg_temp.day(16) + time '12:00') at time zone 'Asia/Singapore' where id = pg_temp.fx('d8/ex');
update public.invoices set business_date = null, created_at = (pg_temp.day(12) + time '12:00') at time zone 'Asia/Singapore' where id = pg_temp.fx('d7/sale');
set local session_replication_role = origin;
select pg_temp.check(pg_temp.fix('d7', jsonb_build_object('business_date', pg_temp.day(17))) = 'Goods of this invoice were exchanged again on ' || pg_temp.said(pg_temp.day(16)) || ', so it cannot be dated after that day.', 'D10 a later exchange without a date counts on the day it was made');
select pg_temp.check(pg_temp.fix('d7', jsonb_build_object('business_date', pg_temp.day(11))) = 'An exchange cannot be dated before the original sale (' || pg_temp.said(pg_temp.day(12)) || ').', 'D10 and so does an original sale without one');
select pg_temp.check(pg_temp.does('d7', jsonb_build_object('business_date', d)) = 'saved | business_date | exchange_date', 'D10 the days between are right: the ' || extract(day from d)) from unnest(array[pg_temp.day(14), pg_temp.day(12)]) d;

-- ═════ E Served by ═════
select pg_temp.check(pg_temp.swap('e') like 'paid %', 'E0 an exchange served by Staff One');
select pg_temp.check(pg_temp.does('e', jsonb_build_object('service_staff', pg_temp.who('left', 'own'))) = 'saved | served | nothing' and pg_temp.names('e') = 'X570 Owner, X570 Staff Who Left', 'E1 two others instead');
update public.profiles set is_active = false where id = pg_temp.fx('left');
select pg_temp.check(pg_temp.does('e', jsonb_build_object('service_staff', pg_temp.who('left', 's1', 's2') || '[null, ""]'::jsonb)) = 'saved | served | nothing' and pg_temp.names('e') = 'X570 Staff One, X570 Staff Two, X570 Staff Who Left', 'E2 someone who has left stays on it; one is taken off, two are added, an empty entry is nobody');
select pg_temp.check(pg_temp.does('e', jsonb_build_object('service_staff', pg_temp.who('s2', 'left', 's1'))) = 'unchanged | nothing | nothing', 'E3 the same people in another order: nothing to save');
select pg_temp.check(pg_temp.does('e', jsonb_build_object('service_staff', pg_temp.who('s1', 'left', 's1'))) = 'saved | served | nothing' and pg_temp.names('e') = 'X570 Staff One, X570 Staff Who Left', 'E4 sent twice they are on it once');
select pg_temp.check(pg_temp.does('e', jsonb_build_object('service_staff', pg_temp.who('s1'))) = 'saved | served | nothing' and pg_temp.names('e') = 'X570 Staff One', 'E5 the one who left can be taken off');
select pg_temp.check(pg_temp.does('e', jsonb_build_object('service_staff', pg_temp.who('s1', 'left'))) = 'A selected service staff was not found or is inactive | nothing | nothing', 'E6 and not be added again');
select pg_temp.check(pg_temp.does('e', jsonb_build_object('service_staff', jsonb_build_array(gen_random_uuid()))) = 'A selected service staff was not found or is inactive | nothing | nothing', 'E7 nobody who is not there');
select pg_temp.check(pg_temp.does('e', jsonb_build_object('service_staff', pg_temp.who('s2', k))) = 'Service staff must be Owner, Manager, or Staff (got ' || r || ') | nothing | nothing', 'E7 nobody of another role: ' || r) from (values ('stock', 'inventory_manager'), ('adm', 'admin')) y(k, r);
select pg_temp.check(pg_temp.does('e', '{"service_staff": []}') = 'saved | served | nothing' and pg_temp.names('e') = 'nobody', 'E8 everybody taken off');
select pg_temp.check(pg_temp.does('e', jsonb_build_object('service_staff', pg_temp.who('man'), 'notes', 'X570 both')) = 'saved | notes served | nothing' and pg_temp.names('e') = 'X570 Manager', 'E9 with a note in the same save');
select pg_temp.check(pg_temp.does('e', '{"without": "service_staff", "notes": "X570 by a call"}') = 'saved | notes | nothing' and pg_temp.names('e') = 'X570 Manager', 'E10 a call that does not say who served leaves them as they are');

-- ═════ F Who, and why ═════
select pg_temp.check(pg_temp.does('e', '{"notes": "X570 by a Manager"}', 'man') = 'saved | notes | nothing' and pg_temp.does('e', jsonb_build_object('created_by', pg_temp.fx('man')), 'man') = 'saved | created_by | raised_by', 'F1 a Manager of the store');
select pg_temp.check(pg_temp.does('e', '{"notes": "X570 no"}', w) = m || ' | nothing | nothing', 'F2 not ' || n)
  from (values ('far', 'a Manager of another store', 'No access to this invoice'), ('s1', 'the Staff who made it', 'Only an Owner or Manager can correct this invoice. Staff can correct a paid or part-paid invoice of their own store while no refund or cancellation request is waiting on it'),
               ('adm', 'an Admin', 'Only an Owner or Manager can correct this invoice')) y(w, n, m);
select pg_temp.check(pg_temp.fix('e', '{"notes": "X570 no"}', 'stock') <> 'saved' and pg_temp.inv('e')->>'notes' = 'X570 by a Manager', 'F2 nor an Inventory Manager');
select pg_temp.check(pg_temp.fix('e', '{"notes": "X570 no"}', 'own', null, w) = 'A correction reason is required', 'F3 a reason is needed') from (values (null::text), ('  ')) y(w);
-- The exchange is written as well, so it has to be there, and at a store the person may work with (both always so today).
insert into public.stores(name, code, country_code) values ('X570 Third', 'X570T', 'SG') returning pg_temp.putx('st3', id) is null as x \gset ignore_
update public.product_exchanges set processing_store_id = pg_temp.fx('st3') where id = pg_temp.fx('e/ex');
select pg_temp.check(pg_temp.does('e', '{"notes": "X570 no"}', 'man') = 'No access to this exchange''s store | nothing | nothing' and pg_temp.does('e', '{"notes": "X570 by the Owner"}') = 'saved | notes | nothing', 'F5 a Manager without access to the exchange''s store is refused, the Owner is not');
update public.product_exchanges set processing_store_id = pg_temp.fx('st') where id = pg_temp.fx('e/ex');
set local session_replication_role = replica;
update public.invoices set exchange_id = null where id = pg_temp.fx('e');
set local session_replication_role = origin;
select pg_temp.check(pg_temp.fix('e', '{"notes": "X570 no"}') = 'The exchange of this invoice was not found, so the invoice cannot be corrected.', 'F6 an invoice without its exchange is refused in words');
set local session_replication_role = replica;
update public.invoices set exchange_id = pg_temp.fx('e/ex') where id = pg_temp.fx('e');
set local session_replication_role = origin;
select pg_temp.check(pg_temp.fix('e', jsonb_build_object('notes', 'X570 no', 'expected_edit_count', pg_temp.edits('e') - 1)) like 'This invoice was changed by another user%', 'F4 not over somebody else''s change');

-- ═════ G The summary before saving ═════
select pg_temp.check(pg_temp.foresees('d1', x) = '0.00 paid, owing 0.00: The total stays S$0.00. It stays paid.', 'G1 S$0.00 stays paid, with ' || w || ' (' || pg_temp.foresees('d1', x) || ')') from (values ('nothing changed', '{}'::jsonb), ('a note', '{"notes": "X570"}'), ('someone else served', jsonb_build_object('service_staff', pg_temp.who('s2')))) y(w, x);
select pg_temp.check(pg_temp.foresees('c', '{"notes": "X570"}') like '100.00 paid, owing 0.00: The total stays S$100.00.%', 'G2 S$100 paid stays paid (' || pg_temp.foresees('c', '{"notes": "X570"}') || ')');
select pg_temp.check(pg_temp.foresees('d1', x, l) = 'refused: ' || pg_temp.fix('d1', x, 'own', l), 'G3 what the save would refuse, in the same words: ' || w)
  from (values ('an item', '{}'::jsonb, pg_temp.lines('d1', '{"quantity": 2}')), ('a discount', '{"manual_discount": 10, "manual_discount_reason": "X570"}', null), ('the store', jsonb_build_object('store_id', pg_temp.fx('st2')), null),
               ('a day', jsonb_build_object('business_date', pg_temp.day(9)), null), ('a person', jsonb_build_object('service_staff', pg_temp.who('left')), null)) y(w, x, l);
select pg_temp.check(pg_temp.edits('d1') = 1 and pg_temp.logged('d1') = 1, 'G4 looking saves nothing');
-- A dearer chair for the pillow, the S$132 more given free of charge: made as paid, and it stays paid.
create function pg_temp.free(tag text) returns text language plpgsql as $$
declare e uuid; begin
  perform pg_temp.sale(tag);
  perform pg_temp.as_user(pg_temp.fx('own'));
  e := (public.create_exchange_with_details('product', jsonb_build_object('original_invoice_id', pg_temp.fx(tag || '/sale'), 'processing_store_id', pg_temp.fx('st'), 'reason', 'X570 swap', 'served_by', pg_temp.who('s1'), 'raised_by', pg_temp.fx('s2'),
    'returned', (select jsonb_agg(jsonb_build_object('invoice_item_id', id, 'quantity', 1)) from public.invoice_items where invoice_id = pg_temp.fx(tag || '/sale')),
    'replacement', jsonb_build_array(jsonb_build_object('product_id', pg_temp.fx('Chair'), 'quantity', 1)), 'foc', true, 'foc_reason', 'X570 goodwill', 'payments', '[]'::jsonb))->>'id')::uuid;
  set constraints public.exchange_creates_invoice immediate; set constraints public.exchange_creates_invoice deferred;
  perform pg_temp.as_user(null);
  perform pg_temp.putx(tag || '/ex', e), pg_temp.putx(tag, (select id from public.invoices where exchange_id = e and is_exchange));
  return pg_temp.money(tag) || (select ' free ' || has_foc || ' ' || foc_total from public.invoices where id = pg_temp.fx(tag));
end $$;
select pg_temp.check(pg_temp.free('g') = 'paid 600.00/600.00/-/0.00/0.00 free true 132.00', 'G5 an exchange given free of charge (' || pg_temp.money('g') || ')');
select pg_temp.check(pg_temp.foresees('g', x) = '0.00 paid, owing 0.00: The total stays S$0.00. It stays paid.' and pg_temp.does('g', x) = 'saved | ' || c || ' | ' || e and pg_temp.money('g') = 'paid 600.00/600.00/-/0.00/0.00', 'G5 stays paid, in the summary and once saved: ' || w)
  from (values (1, 'a note', '{"notes": "X570"}'::jsonb, 'notes', 'nothing'), (2, 'who served', jsonb_build_object('service_staff', pg_temp.who('s2')), 'served', 'nothing'), (3, '"Raised by"', jsonb_build_object('created_by', pg_temp.fx('s1')), 'created_by', 'raised_by'),
               (4, 'the customer and the day', jsonb_build_object('customer_id', pg_temp.fx('cust2'), 'business_date', pg_temp.day(18)), 'business_date customer_id', 'customer_id exchange_date')) y(n, w, x, c, e);

-- ═════ H With money on it ═════
select pg_temp.check(pg_temp.does('c', jsonb_build_object('notes', 'X570 chair', 'service_staff', pg_temp.who('s2'), 'business_date', public.sg_today() - 1)) = 'saved | business_date notes served | exchange_date' and pg_temp.money('c') = 'paid 600.00/500.00/32.00/100.00/100.00', 'H1 discounted and paid: the money and its commission stay');
select pg_temp.check((select manual_discount_reason = 'X570 regular customer' and exchange_credit_total = 468 from public.invoices where id = pg_temp.fx('c')), 'H1 with the discount''s reason and the exchange credit');
select pg_temp.check(pg_temp.fix('c', jsonb_build_object('payment_methods', jsonb_build_array(jsonb_build_object('payment_id', (select id from public.invoice_payments where invoice_id = pg_temp.fx('c')), 'payment_method_id', pg_temp.fx('card'))))) = 'saved', 'H2 how it was paid');
select pg_temp.check((select payment_method_id = pg_temp.fx('card') and amount = 100 from public.invoice_payments where invoice_id = pg_temp.fx('c')) and pg_temp.money('c') = 'paid 600.00/500.00/32.00/100.00/100.00', 'H2 by card, still S$100');
select pg_temp.check(pg_temp.swap('h', 'Chair', 0, '{"manual_discount": 32, "manual_discount_reason": "X570 regular customer"}') = 'unpaid 600.00/500.00/32.00/100.00/0.00', 'H3 one still to be paid');
select pg_temp.check(pg_temp.does('h', jsonb_build_object('notes', 'X570 pays later', 'service_staff', pg_temp.who('s2'))) = 'saved | notes served | nothing' and pg_temp.foresees('h', '{"notes": "X570"}') like '100.00 unpaid, owing 100.00:%', 'H3 stays unpaid');
select pg_temp.as_user(null);
select public.record_invoice_payment(pg_temp.fx('h'), jsonb_build_array(jsonb_build_object('payment_method_id', pg_temp.fx('cash'), 'amount', 40)), gen_random_uuid());
select pg_temp.check(pg_temp.does('h', '{"notes": "X570 paid a part"}') = 'saved | notes | nothing' and pg_temp.money('h') = 'partially_paid 600.00/500.00/32.00/100.00/40.00', 'H4 paid in part stays so');

-- ═════ L Its payments ═════
insert into public.products(name, sku, product_type) values ('X570 Bed', 'X570Bed', 'own') returning pg_temp.putx('Bed', id) is null as x \gset ignore_
insert into public.store_inventory(store_id, product_id, current_qty) values (pg_temp.fx('st'), pg_temp.fx('Bed'), 50);
select public.set_product_prices(pg_temp.fx('st'), pg_temp.fx('Bed'), 2000, 2000, 'available') is null as x \gset ignore_
-- The payment that stands; all that stand, as money taken; the goods; the commission that stands.
create function pg_temp.pay(tag text) returns uuid language sql as $$ select p.id from public.invoice_payments p where p.invoice_id = pg_temp.fx(tag) and p.entry_kind <> 'correction_reversal'
  and not exists (select 1 from public.invoice_payments r where r.corrects_payment_id = p.id and r.entry_kind = 'correction_reversal') order by p.amount desc limit 1 $$;
create function pg_temp.taken(tag text) returns text language sql as $$ select coalesce(string_agg(replace(m.name, 'X570 ', '') || ' ' || p.amount || ' on the ' || to_char(p.effective_at at time zone 'Asia/Singapore', 'FMDD'), ' + ' order by p.amount desc), 'none') from public.invoice_payments p join public.payment_methods m on m.id = p.payment_method_id
  where p.invoice_id = pg_temp.fx(tag) and p.entry_kind <> 'correction_reversal' and not exists (select 1 from public.invoice_payments r where r.corrects_payment_id = p.id and r.entry_kind = 'correction_reversal') $$;
create function pg_temp.goods() returns text language sql as $$ select count(*) || md5(string_agg(to_jsonb(m)::text, '|' order by m.id)) || (select md5(string_agg(store_id::text || product_id || current_qty, '|' order by store_id, product_id)) from public.store_inventory) from public.stock_movements m $$;
create function pg_temp.earned(tag text) returns text language sql as $$ select (select coalesce(sum(commission_amount), 0) from public.staff_commissions where invoice_id = pg_temp.fx(tag) and status <> 'reversed') || ' for staff, ' || (select coalesce(sum(commission_amount), 0) from public.commissions where invoice_id = pg_temp.fx(tag) and status <> 'reversed') || ' for the referrer' $$;
create function pg_temp.position(tag text) returns text language plpgsql as $$ declare v jsonb; begin
  perform pg_temp.as_user(pg_temp.fx('own')); v := public.exchange_payment_position(pg_temp.fx(tag || '/ex')); perform pg_temp.as_user(null); return (v->>'received') || ' received, ' || (v->>'outstanding') || ' outstanding'; end $$;
create function pg_temp.back(tag text) returns numeric language plpgsql as $$ declare v jsonb; begin
  perform pg_temp.as_user(pg_temp.fx('own')); v := public.invoice_financial_position(pg_temp.fx(tag)); perform pg_temp.as_user(null); return (v->>'refund_due')::numeric; end $$;
create function pg_temp.parts(tag text, parts jsonb) returns jsonb language sql as $$ select jsonb_build_object('payment_corrections', jsonb_build_array(jsonb_build_object('payment_id', pg_temp.pay(tag), 'parts', parts))) $$;
create function pg_temp.part(amount numeric, method text default 'cash', d date default public.sg_today()) returns jsonb language sql as $$ select jsonb_build_object('amount', amount, 'date', d, 'payment_method_id', pg_temp.fx(method)) $$;
select pg_temp.check(pg_temp.swap('l', 'Chair', 132) = 'paid 600.00/468.00/-/132.00/132.00' and pg_temp.taken('l') = 'Cash 132.00 on the 20' and pg_temp.earned('l') = '3.96 for staff, 19.80 for the referrer', 'L0 a dearer chair, S$132 paid in cash today (commission ' || pg_temp.earned('l') || ')');
select pg_temp.check(pg_temp.swap('l2', 'Bed', 1532) = 'paid 2000.00/468.00/-/1532.00/1532.00', 'L0 and a bed, S$1,532 paid');
create temp table was as select pg_temp.goods() as goods, pg_temp.earned('l') as earned, pg_temp.ex('l') as ex;
select pg_temp.check(pg_temp.fix('l', pg_temp.parts('l', jsonb_build_array(pg_temp.part(132, 'card', pg_temp.day(19))))) = 'saved' and pg_temp.money('l') = 'paid 600.00/468.00/-/132.00/132.00' and pg_temp.taken('l') = 'Card 132.00 on the 19', 'L1 by card, the day before');
select pg_temp.check(pg_temp.fix('l', pg_temp.parts('l', jsonb_build_array(pg_temp.part(100, 'card'), pg_temp.part(32, 'cash')))) = 'saved' and pg_temp.money('l') = 'paid 600.00/468.00/-/132.00/132.00' and pg_temp.taken('l') = 'Card 100.00 on the 20 + Cash 32.00 on the 20', 'L2 in two: S$100 by card, S$32 in cash');
select pg_temp.check(pg_temp.fix('l', pg_temp.parts('l', jsonb_build_array(pg_temp.part(60, 'card')))) = 'saved' and pg_temp.money('l') = 'partially_paid 600.00/468.00/-/132.00/92.00' and pg_temp.position('l') = '92.00 received, 40.00 outstanding', 'L3 it was only S$60 by card: part paid, S$40 owing (' || pg_temp.position('l') || ')');
select pg_temp.check(pg_temp.fix('l', pg_temp.parts('l', jsonb_build_array(pg_temp.part(120, 'card')))) = 'saved' and pg_temp.money('l') = 'paid 600.00/468.00/-/132.00/152.00' and pg_temp.back('l') = 20, 'L4 it was S$120: paid, and S$20 is due back');
select pg_temp.check(pg_temp.fix('l', jsonb_build_object('payment_removals', jsonb_build_array(pg_temp.pay('l')))) = 'saved' and pg_temp.taken('l') = 'Cash 32.00 on the 20' and pg_temp.money('l') = 'partially_paid 600.00/468.00/-/132.00/32.00', 'L5 the card payment never was');
select pg_temp.check(pg_temp.fix('l', jsonb_build_object('payment_removals', jsonb_build_array(pg_temp.pay('l')))) = 'saved' and pg_temp.taken('l') = 'none' and pg_temp.money('l') = 'unpaid 600.00/468.00/-/132.00/0.00' and pg_temp.earned('l') = '0 for staff, 0.00 for the referrer' and pg_temp.position('l') = '0.00 received, 132.00 outstanding', 'L6 nor the cash: unpaid, no commission, S$132 owing (' || pg_temp.position('l') || ')');
select pg_temp.as_user(pg_temp.fx('own')) is null as x, public.record_invoice_payment(pg_temp.fx('l'), jsonb_build_array(jsonb_build_object('payment_method_id', pg_temp.fx('cash'), 'amount', 132)), gen_random_uuid()) is null as y \gset ignore_
select pg_temp.check(pg_temp.money('l') = 'paid 600.00/468.00/-/132.00/132.00' and pg_temp.earned('l') = earned and pg_temp.position('l') = '132.00 received, 0.00 outstanding', 'L7 paid again: paid, with its commission (' || pg_temp.earned('l') || ', ' || pg_temp.position('l') || ')') from was;
select pg_temp.check(pg_temp.goods() = goods and pg_temp.ex('l') = ex, 'L8 through all of it no goods moved, and the exchange is as it was') from was;
select pg_temp.check(pg_temp.does('l', jsonb_build_object('payment_removals', jsonb_build_array(pg_temp.pay('l')), 'manual_discount', 10, 'manual_discount_reason', 'X570')) = 'The items, prices and discount of this invoice come from its exchange, so they stay as they are. | nothing | nothing', 'L9 nothing of a payment is changed with something that is refused');
-- As on every invoice (533): a Manager takes back up to S$1,000, an Owner any amount.
select pg_temp.check(pg_temp.does('l2', jsonb_build_object('payment_removals', jsonb_build_array(pg_temp.pay('l2'))), 'man') = m and pg_temp.does('l2', pg_temp.parts('l2', jsonb_build_array(pg_temp.part(500))), 'man') = m, 'L10 a Manager does not take off or lower it by more than S$1,000')
  from (values ('A Manager can take back up to S$1,000 on an invoice, refunds and lowered payments together; an Owner does anything above that. | nothing | nothing')) y(m);
select pg_temp.check(pg_temp.fix('l2', pg_temp.parts('l2', jsonb_build_array(pg_temp.part(532))), 'man') = 'saved' and pg_temp.money('l2') = 'partially_paid 2000.00/468.00/-/1532.00/532.00', 'L10 by S$1,000 a Manager does');
select pg_temp.check(pg_temp.fix('l2', jsonb_build_object('payment_removals', jsonb_build_array(pg_temp.pay('l2')))) = 'saved' and pg_temp.money('l2') = 'unpaid 2000.00/468.00/-/1532.00/0.00', 'L10 and the Owner all of it');
-- And credit: an Owner may say it was paid from the customer's credit (533), a Manager not.
insert into public.payment_methods(name, is_active, is_wallet_credit, wallet_category) values ('X570 Credit', true, true, 'paid') returning pg_temp.putx('credit', id) is null as x \gset ignore_
select pg_temp.as_user(pg_temp.fx('own')) is null as x, public.add_legacy_credit(pg_temp.fx('cust'), 'paid', 200, public.sg_today() - 30, pg_temp.fx('st'), 'X570-CR', 'X570', public.sg_today() - 30, gen_random_uuid()) is null as y \gset ignore_
create function pg_temp.credit() returns numeric language sql as $$ select coalesce(sum(remaining_amount), 0) from public.customer_credit_lots where customer_id = pg_temp.fx('cust') $$;
select pg_temp.check(pg_temp.does('l', pg_temp.parts('l', jsonb_build_array(pg_temp.part(132, 'credit'))), 'man') = 'Only an Owner can change a payment into or out of wallet credit. | nothing | nothing' and pg_temp.credit() = 200, 'L11 a Manager does not turn it into credit');
select pg_temp.check(pg_temp.fix('l', pg_temp.parts('l', jsonb_build_array(pg_temp.part(132, 'credit')))) = 'saved' and pg_temp.taken('l') = 'Credit 132.00 on the 20' and pg_temp.money('l') = 'paid 600.00/468.00/-/132.00/132.00' and pg_temp.credit() = 68, 'L11 the Owner does, and the credit is spent once (' || pg_temp.credit() || ' left)');
select pg_temp.check(pg_temp.fix('l', pg_temp.parts('l', jsonb_build_array(pg_temp.part(132, 'cash')))) = 'saved' and pg_temp.credit() = 200 and pg_temp.money('l') = 'paid 600.00/468.00/-/132.00/132.00', 'L11 and back into cash, with the credit back');
select pg_temp.check(pg_temp.goods() = goods, 'L12 and still no goods moved') from was;

-- ═════ I Who signs a new exchange's invoice ═════
select pg_temp.check((select i.created_by = pg_temp.fx('s2') and e.raised_by = pg_temp.fx('s2') and e.created_by = pg_temp.fx('s1') from public.invoices i join public.product_exchanges e on e.id = i.exchange_id where i.id = pg_temp.fx('c')), 'I1 the person chosen under "Raised by", not the one signed in');
select pg_temp.check((select received_by = pg_temp.fx('s1') from public.invoice_payments where invoice_id = pg_temp.fx('c')), 'I1 the payment was received by the one signed in');
select pg_temp.check(pg_temp.swap('i', extra => '{"raised_by": null}') like 'paid %', 'I2 an exchange with nobody chosen');
select pg_temp.check((select i.created_by = pg_temp.fx('s1') and e.raised_by = pg_temp.fx('s1') from public.invoices i join public.product_exchanges e on e.id = i.exchange_id where i.id = pg_temp.fx('i')), 'I2 the one signed in raised it, and signs its invoice');

-- ═════ J Every other invoice ═════
create function pg_temp.plain(tag text, extra jsonb default '{}', lines jsonb default null) returns text language plpgsql as $$
declare i jsonb := pg_temp.inv(tag); m text := pg_temp.fix(tag, extra, 'own', lines); begin return m || ' | ' || pg_temp.diff(i, pg_temp.inv(tag)); end $$;
select pg_temp.sale('j');
select pg_temp.check(pg_temp.plain('j/sale') = 'unchanged | nothing', 'J1 nothing changed');
select pg_temp.check(pg_temp.plain('j/sale', jsonb_build_object('business_date', pg_temp.day(1) - 40)) = 'saved | business_date', 'J2 a day in an earlier month');
select pg_temp.check(pg_temp.plain('j/sale', jsonb_build_object('store_id', pg_temp.fx('st2'))) = 'saved | store_id', 'J3 another store');
select pg_temp.check(pg_temp.plain('j/sale', jsonb_build_object('service_staff', pg_temp.who('own'))) = 'saved | served' and pg_temp.names('j/sale') = 'X570 Owner', 'J4 who served');
select pg_temp.check(pg_temp.plain('j/sale', '{"manual_discount": 68, "manual_discount_reason": "X570 loyalty"}') = 'saved | discount_total manual_discount manual_discount_reason total_amount' and pg_temp.money('j/sale') = 'paid 468.00/68.00/68.00/400.00/468.00', 'J5 a discount');
select pg_temp.check(pg_temp.plain('j/sale', '{}', pg_temp.lines('j/sale', '{"quantity": 2}')) like 'saved | %' and pg_temp.money('j/sale') = 'partially_paid 936.00/68.00/68.00/868.00/468.00', 'J6 two of them');
select pg_temp.sale('j2');
select pg_temp.check(pg_temp.foresees('j2/sale', '{}', l) like '0.00 completed_foc, %' and pg_temp.plain('j2/sale', '{}', l) like 'saved | %' and pg_temp.money('j2/sale') = 'completed_foc 0.00/0.00/0.00/0.00/468.00', 'J7 all of it free of charge: Completed FOC, in the summary and once saved (' || pg_temp.money('j2/sale') || ')')
  from pg_temp.lines('j2/sale', '{"foc_quantity": 1, "foc_reason": "X570 goodwill"}') l;

-- ═════ K Putting it in, and taking it out ═════
-- 572 changed two of the three functions after 570, so it comes out first, as it has to before 570 can.
select position('572' in pg_get_functiondef('public.create_exchange_invoice(uuid)'::regprocedure)) > 0 as have_572 \gset
\if :have_572
\ir ../../invoices/undo-572.sql
\endif
create function pg_temp.fns() returns text language sql as $$ select string_agg(md5(pg_get_functiondef(p.oid)) || p.proacl::text, ' ' order by p.oid::regprocedure::text collate "C") from pg_proc p
  where p.oid in ('public.correct_invoice(uuid,jsonb,jsonb,text,uuid)'::regprocedure, 'public.preview_invoice_correction(uuid,jsonb)'::regprocedure, 'public.create_exchange_invoice(uuid)'::regprocedure) $$;
create function pg_temp.settings() returns text language sql as $$ select string_agg(p.oid::regprocedure || ' ' || p.proacl::text || ' ' || p.proowner::regrole || ' ' || p.prosecdef || ' ' || p.provolatile::text || ' ' || coalesce(p.proconfig::text, '-'), ' ' order by p.oid::regprocedure::text collate "C") from pg_proc p
  where p.oid in ('public.correct_invoice(uuid,jsonb,jsonb,text,uuid)'::regprocedure, 'public.preview_invoice_correction(uuid,jsonb)'::regprocedure, 'public.create_exchange_invoice(uuid)'::regprocedure) $$;
create temp table texts as select pg_temp.fns() as with_570, pg_temp.settings() as rights;
set local lock_timeout = '5s';
savepoint k;
\set ON_ERROR_STOP off
\ir ../../../supabase/570_an_exchange_invoice_can_be_corrected.sql
\set said :LAST_ERROR_MESSAGE
rollback to k;
\set ON_ERROR_STOP on
select pg_temp.check(:'said' = '570: it, or a part of it, is in already. Nothing was changed.', 'K1 a second time is refused');
savepoint k;
\ir ../undo-570.sql
select pg_temp.fns() like 'f8f43a857c7b1f4d9a6c4c46e0af0cc1%d8fb40a27fc95f7fb082111d2e1f5f9f%46c28ebbd57bbef821b0c65895524781%' and pg_temp.settings() = (select rights from texts) as ok, pg_temp.fix('d1', '{"notes": "X570 undone"}') as said, pg_temp.fix('j/sale', '{"notes": "X570 undone"}') as plain \gset k_
\set ON_ERROR_STOP off
\ir ../undo-570.sql
\set said :LAST_ERROR_MESSAGE
rollback to k;
\set ON_ERROR_STOP on
select pg_temp.check(:'k_ok', 'K2 the undo puts 568''s functions back, their rights and settings untouched');
select pg_temp.check(:'k_said' = 'An exchange invoice is system-generated and cannot be edited' and :'k_plain' = 'saved', 'K2 which refuse even a note, as sent by the page (the fault)');
select pg_temp.check(:'said' = 'undo-570: 570, or a part of it, is not in. Nothing was changed.', 'K3 a second undo is refused');
savepoint k;
\ir ../undo-570.sql
\ir ../../../supabase/570_an_exchange_invoice_can_be_corrected.sql
select pg_temp.check(pg_temp.fns() = with_570 and pg_temp.settings() = rights, 'K4 in again after the undo, the same') from texts;
\ir ../undo-570.sql
do $$ begin execute replace(pg_get_functiondef('public.create_exchange_invoice(uuid)'::regprocedure), 'v_n integer;', 'v_n integer; /* another change */'); end $$;
\set ON_ERROR_STOP off
\ir ../../../supabase/570_an_exchange_invoice_can_be_corrected.sql
\set said :LAST_ERROR_MESSAGE
rollback to k;
\set ON_ERROR_STOP on
select pg_temp.check(:'said' ~ '^570: public.create_exchange_invoice\(uuid\) is not the one this was tested with', 'K5 a function changed by something else is left alone');
savepoint k;
\ir ../undo-570.sql
grant execute on function public.create_exchange_invoice(uuid) to authenticated;
\set ON_ERROR_STOP off
\ir ../../../supabase/570_an_exchange_invoice_can_be_corrected.sql
\set said :LAST_ERROR_MESSAGE
rollback to k;
\set ON_ERROR_STOP on
select pg_temp.check(:'said' ~ '^570: the rights on public.create_exchange_invoice\(uuid\) are not as tested', 'K5 so is one anybody could call');

set constraints all immediate;
\o
-- The two counters are sequences: they count a check also where its row was rolled back.
select case when s.is_called or exists (select 1 from failed) then 'FAILED' else 'ALL PASSED' end as correct_exchange_invoice_570, c.last_value as checks, (select string_agg(msg, ' ;; ' order by n) from failed) as failed from pg_temp.checks c, pg_temp.failed_n_seq s;
do $$ begin if exists (select 1 from failed) or (select is_called from pg_temp.failed_n_seq) then raise exception 'not every check passed'; end if; end $$;
rollback;
