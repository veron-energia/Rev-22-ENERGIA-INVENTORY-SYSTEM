-- 562: someone who served an invoice stays on it when it is corrected, also after they have left.
--   A someone who has left stays: every kind of correction, by each role that may correct, and all the rest of the
--     invoice comes out as on its twin (the same sale and correction, with nobody who left)
--   B someone being added is checked as before, also someone who was taken off; a refusal changes nothing
--   C what reads the list afterwards: the invoice's names, the sales report's shares, staff commission; new invoices
--   D 562 goes in once, refuses a function or rights it does not know, and its undo brings production's refusal back
-- Everyone signs in as a page does (the authenticated role, row rules on). Every person is invented.
--   psql -X -f scripts/invoices/tests/former-staff-served-by-562.sql     (a local copy; all of it is rolled back)
-- 562 is put in here where it is not in yet.
\set ON_ERROR_STOP on
select current_database() = 'postgres' as on_hosted \gset
\if :on_hosted
do $$ begin raise exception 'not run: a database named postgres may be a hosted project''s'; end $$;
\endif
\set fn 'public.update_invoice_internal(uuid,uuid,uuid,jsonb,numeric,text,uuid,jsonb,text,boolean)'
\set before562 cb4e74753473e6765a737b37432b3b26
\set with562 5eb6b5454d902616cad9696d2fb47a8b
\o /dev/null
begin;
set local statement_timeout = '120s';
select md5(pg_get_functiondef(:'fn'::regprocedure)) = :'with562' as is_in \gset
\if :is_in
\else
\ir ../../../supabase/562_someone_who_left_stays_on_the_invoices_they_served.sql
\endif

create temp sequence checks;
create temp table failed(n serial, msg text);
create function pg_temp.check(ok boolean, msg text) returns void language plpgsql as
$$begin
  perform nextval('pg_temp.checks');
  if ok is distinct from true then insert into failed(msg) values (msg); raise notice 'FAIL  %', msg; else raise notice 'PASS  %', msg; end if;
end$$;
create temp table fx(k text primary key, v uuid);
create function pg_temp.fx(key text) returns uuid language sql as $$ select v from fx where k = key $$;
create function pg_temp.put(key text, val uuid) returns uuid language sql as
$$ insert into fx values (key, val) on conflict (k) do update set v = excluded.v returning v $$;
-- The people in this list, as the form sends them.
create function pg_temp.who(variadic keys text[]) returns jsonb language sql as
$$ select coalesce(jsonb_agg(pg_temp.fx(k) order by n), '[]') from unnest(keys) with ordinality u(k, n) $$;

-- q as that login; its answer, or {err, msg}. A refusal undoes everything the call did.
create function pg_temp.call(key text, q text) returns jsonb language plpgsql as
$$declare v jsonb; m text; s text;
begin
  perform set_config('request.jwt.claim.sub', pg_temp.fx(key)::text, true), set_config('request.jwt.claim.role', 'authenticated', true),
          set_config('request.jwt.claims', json_build_object('sub', pg_temp.fx(key), 'role', 'authenticated')::text, true);
  begin
    execute 'set local role authenticated';
    execute q into v;
    execute 'reset role';
    return coalesce(v, 'null'::jsonb);
  exception when others then
    get stacked diagnostics s = returned_sqlstate, m = message_text;
    return jsonb_build_object('err', s, 'msg', m);
  end;
end$$;

-- Signed out: a login is switched off or deleted by the server, not from a page.
create function pg_temp.nobody() returns void language sql as
$$ select set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claim.role', '', true), set_config('request.jwt.claims', '', true) $$;

-- The invoice's lines, and its header, as the correction form sends them back untouched.
create function pg_temp.lines(inv text) returns jsonb language sql as
$$ select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('invoice_item_id', id, 'kind', line_kind::text, 'product_id', product_id,
     'quantity', quantity, 'unit_price', unit_price, 'foc_quantity', nullif(foc_quantity, 0), 'foc_reason', foc_reason)) order by coalesce(foc_quantity, 0), id)
     from public.invoice_items where invoice_id = pg_temp.fx(inv) $$;
create function pg_temp.header(inv text) returns jsonb language sql as
$$ select jsonb_build_object('customer_id', i.customer_id, 'store_id', i.store_id, 'notes', i.notes, 'print_note', i.print_note,
     'preserve_issued_recipients', false, 'manual_discount', i.manual_discount, 'discount_voucher_id', i.discount_voucher_id,
     'service_staff', (select coalesce(jsonb_agg(s.staff_id order by s.created_at, s.staff_id), '[]') from public.invoice_service_staff s where s.invoice_id = i.id),
     'business_date', i.business_date, 'instalment_category', i.instalment_category, 'instalment_method_id', i.instalment_method_id,
     'instalment_months', i.instalment_months, 'manual_discount_reason', i.manual_discount_reason, 'expected_edit_count', coalesce(i.edit_count, 0),
     'payment_methods', '[]'::jsonb, 'payment_corrections', '[]'::jsonb, 'payment_removals', '[]'::jsonb)
     from public.invoices i where i.id = pg_temp.fx(inv) $$;
-- A correction, and the summary shown before it.
create function pg_temp.correct(key text, inv text, items jsonb, hdr jsonb) returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.correct_invoice(%L, %L, %L, %L, gen_random_uuid())', pg_temp.fx(inv), items, hdr, 'F562 keyed wrongly')) $$;
create function pg_temp.review(key text, inv text, items jsonb, hdr jsonb) returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.preview_invoice_correction(%L, %L)', pg_temp.fx(inv), hdr || jsonb_build_object('items', items)))->'outcome' $$;
create function pg_temp.list(inv text) returns text language sql as
$$ select coalesce(string_agg(f.k, ' ' order by f.k), '-') from public.invoice_service_staff s join fx f on f.v = s.staff_id where s.invoice_id = pg_temp.fx(inv) $$;

-- A sale of two items and a free gift, made by the Owner through New Invoice, and paid in cash.
create function pg_temp.sale(inv text, staff jsonb, paid numeric default 200) returns void language plpgsql as
$$declare v jsonb;
begin
  v := pg_temp.call('owner', format('select to_jsonb(public.create_invoice_with_details(%L, %L, %L, %L))', pg_temp.fx('store'), pg_temp.fx('cust'),
    jsonb_build_array(jsonb_build_object('kind', 'product', 'product_id', pg_temp.fx('item'), 'quantity', 2),
                      jsonb_build_object('kind', 'product', 'product_id', pg_temp.fx('gift'), 'quantity', 1, 'foc_quantity', 1, 'foc_reason', 'F562 gift')),
    jsonb_build_object('service_staff', staff, 'business_date', public.sg_today(), 'request_id', gen_random_uuid())));
  if jsonb_typeof(v) <> 'string' then raise exception 'sale %: %', inv, v; end if;
  perform pg_temp.put(inv, (v #>> '{}')::uuid);
  if paid > 0 then
    v := pg_temp.call('owner', format('select public.record_invoice_settlement(%L, %L::jsonb, gen_random_uuid())', pg_temp.fx(inv),
      jsonb_build_object('arrangements', '[]'::jsonb, 'receipts', jsonb_build_array(jsonb_build_object('key', 'line-0',
        'payment_method_id', pg_temp.fx('cash'), 'amount', paid, 'payment_date', public.sg_today())))));
    if v ? 'err' then raise exception 'payment %: %', inv, v; end if;
  end if;
end$$;

-- Everything an invoice is and did, without its ids, times and Served by: the same for two invoices treated alike.
create function pg_temp.shape(inv text) returns jsonb language sql as $$
  select jsonb_build_object(
    'invoice', (select jsonb_build_array(i.status, i.subtotal, i.discount_total, i.total_amount, i.paid_amount, i.manual_discount, i.foc_total, i.edit_count, i.edited_by, i.affiliate_id, i.paid_at is not null, i.locked_at is not null) from public.invoices i where i.id = x),
    'lines', (select jsonb_agg(jsonb_build_array(product_id, quantity, unit_price, line_total, line_discount, foc_quantity, foc_reason, foc_amount) order by product_id, quantity) from public.invoice_items where invoice_id = x),
    'payments', (select jsonb_agg(jsonb_build_array(payment_method_id, amount, entry_kind, locked_at is not null) order by created_at, amount) from public.invoice_payments where invoice_id = x),
    'affiliate', (select jsonb_agg(jsonb_build_array(tier, line_amount, rate, commission_amount, status, reversal_reason) order by created_at, tier, commission_amount, status) from public.commissions where invoice_id = x),
    'staff', (select jsonb_agg(jsonb_build_array(staff_id, invoice_total, share_ratio, commission_amount, status, reversal_reason) order by staff_id, created_at, commission_amount, status) from public.staff_commissions where invoice_id = x),
    'stock', (select jsonb_agg(jsonb_build_array(product_id, movement_type, quantity, from_store_id, to_store_id) order by product_id, created_at, movement_type, quantity) from public.stock_movements where invoice_id = x),
    'audit', (select jsonb_object_agg(action, n) from (select action, count(*) as n from public.audit_logs where record_id = x group by action) a),
    'revisions', (select jsonb_agg(jsonb_build_array(revision_no, edited_by, edit_reason, snapshot->'invoice'->'total_amount', after_snapshot->'invoice'->'total_amount') order by revision_no) from public.invoice_revisions where invoice_id = x))
  from pg_temp.fx(inv) x $$;
-- Every row of every table that belongs to an invoice, its audit rows, and the store's shelves: a refusal changes none.
create function pg_temp.everything(inv text) returns text language plpgsql as
$$declare t text; v text; r text := '';
begin
  for t in select c.table_name from information_schema.columns c join information_schema.tables x using (table_schema, table_name)
            where c.table_schema = 'public' and c.column_name = 'invoice_id' and x.table_type = 'BASE TABLE' order by 1 loop
    execute format('select count(*) || '':'' || md5(coalesce(string_agg(to_jsonb(x)::text, ''|'' order by to_jsonb(x)::text collate "C"), '''')) from public.%I x where x.invoice_id = $1', t) into v using pg_temp.fx(inv);
    r := r || t || v;
  end loop;
  return md5(r || (select to_jsonb(i)::text from public.invoices i where i.id = pg_temp.fx(inv)) || (select count(*) from public.audit_logs)
    || (select string_agg(product_id || ':' || current_qty, '|' order by product_id) from public.store_inventory where store_id = pg_temp.fx('store')));
end$$;
create function pg_temp.shelf(p text) returns int language sql as
$$ select current_qty from public.store_inventory where store_id = pg_temp.fx('store') and product_id = pg_temp.fx(p) $$;

-- ═════ People, a store and its items (invented) ═════
do $$
declare r record; u uuid; st uuid; c uuid; aff uuid; sfx text := lower(substr(md5(random()::text), 1, 6)); ph text := lpad((random() * 9999)::int::text, 4, '0');
begin
  for r in select * from (values ('owner', 'owner'), ('manager', 'manager'), ('staff', 'staff'), ('ann', 'staff'), ('kim', 'staff'), ('deleted', 'staff'),
                                 ('to_admin', 'staff'), ('to_stock', 'manager'), ('left_too', 'staff'), ('admin', 'admin'), ('stock', 'inventory_manager')) x(k, role) loop
    u := gen_random_uuid();
    insert into auth.users(id, email) values (u, 'f562-' || r.k || '-' || sfx || '@tests.invalid');
    insert into public.profiles(id, full_name, email, role) values (u, 'F562 ' || r.k, 'f562-' || r.k || '-' || sfx || '@tests.invalid', r.role::user_role);
    perform pg_temp.put(r.k, u);
  end loop;
  perform set_config('request.jwt.claim.sub', pg_temp.fx('owner')::text, true);
  insert into public.stores(name, code, country_code) values ('F562 Store ' || sfx, 'F562' || sfx, 'SG') returning id into st;
  perform pg_temp.put('store', st);
  insert into public.user_store_assignments(user_id, store_id) select v, st from fx where k not in ('owner', 'admin', 'store');
  for r in select * from (values ('item', 100), ('gift', 40), ('gift2', 30)) x(k, price) loop
    insert into public.products(name, sku, product_type) values ('F562 ' || r.k, 'F562-' || r.k || sfx, 'own') returning id into u;
    insert into public.store_inventory(store_id, product_id, current_qty) values (st, u, 500);
    perform public.set_product_prices(st, u, r.price, r.price, 'available');
    perform pg_temp.put(r.k, u);
  end loop;
  insert into public.payment_methods(name) values ('F562 Cash ' || sfx) returning id into u; perform pg_temp.put('cash', u);
  insert into public.customers(full_name, phone) values ('F562 Referrer', '+6125550' || ph) returning id into c;
  insert into public.customer_affiliates(customer_id, status, store_id, activated_at) values (c, 'active', st, now()) returning id into aff;
  insert into public.customers(full_name, phone, referred_by) values ('F562 Buyer', '+6125551' || ph, c) returning id into u; perform pg_temp.put('cust', u);
end $$;

-- The sales, while everyone still works here; then five people leave or change role. Each invoice has a twin, served by
-- Ann and the staff login instead, so that nothing but Served by is different.
do $$
declare k text; served jsonb := pg_temp.who('ann', 'kim'); twin jsonb := pg_temp.who('ann', 'staff');
begin
  foreach k in array array['gift', 'qty', 'disc', 'quiet', 'note', 'serve', 'byman', 'bystaff', 'twice', 'empty', 'undo'] loop
    perform pg_temp.sale('i_' || k, served); perform pg_temp.sale('t_' || k, twin);
  end loop;
  perform pg_temp.sale('i_unpaid', served, 0); perform pg_temp.sale('t_unpaid', twin, 0);
  perform pg_temp.sale('i_part', served, 50); perform pg_temp.sale('t_part', twin, 50);
  perform pg_temp.sale('i_only', pg_temp.who('kim'));
  perform pg_temp.sale('i_roles', pg_temp.who('deleted', 'to_admin', 'to_stock', 'kim')); perform pg_temp.sale('t_roles', twin);
  perform pg_temp.sale('i_other', pg_temp.who('ann'));
  perform pg_temp.nobody();
  update public.profiles set is_active = false where id in (pg_temp.fx('kim'), pg_temp.fx('left_too'));
  update public.profiles set deleted_at = now() where id = pg_temp.fx('deleted');
  update public.profiles set role = 'admin' where id = pg_temp.fx('to_admin');
  update public.profiles set role = 'inventory_manager' where id = pg_temp.fx('to_stock');
end $$;
select pg_temp.check((select count(*) filter (where k like 'i\_%') = 16 and count(*) filter (where k like 't\_%') = 14 from fx) and pg_temp.list('i_gift') = 'ann kim' and pg_temp.list('t_gift') = 'ann staff'
    and pg_temp.shape('i_gift') = pg_temp.shape('t_gift') and pg_temp.shape('i_gift')->'invoice'->>0 = 'paid' and jsonb_array_length(pg_temp.shape('i_gift')->'affiliate') > 0 and jsonb_array_length(pg_temp.shape('i_gift')->'staff') > 0,
  '0 the sales are made and paid, with affiliate and staff commission, each like its twin');
select pg_temp.check((select string_agg(k || '=' || p.role || '/' || p.is_active || '/' || (p.deleted_at is not null), ' ' order by k) from fx join public.profiles p on p.id = fx.v where k in ('kim', 'left_too', 'deleted', 'to_admin', 'to_stock'))
    = 'deleted=staff/true/true kim=staff/false/false left_too=staff/false/false to_admin=admin/true/false to_stock=inventory_manager/true/false', '0 and those people have left or changed role');

-- ═════ A Someone who has left stays ═════
-- Each correction is a statement of its own, and its check the next one: a read beside it would see what was there before.
create function pg_temp.swap(inv text) returns jsonb language sql as
$$ select jsonb_set(pg_temp.lines(inv), '{1}', jsonb_build_object('kind', 'product', 'product_id', pg_temp.fx('gift2'), 'quantity', 1, 'foc_quantity', 1, 'foc_reason', 'F562 gift')) $$;
create function pg_temp.qty(inv text, n int) returns jsonb language sql as $$ select jsonb_set(pg_temp.lines(inv), '{0,quantity}', to_jsonb(n)) $$;
-- The same correction on an invoice and on its twin: 'saved', or the refusal. what: swap the gift, keep the lines, or a new quantity.
create function pg_temp.both(key text, inv text, what text, patch jsonb default '{}', dropped text default '') returns text language plpgsql as
$$declare k text; v jsonb;
begin
  foreach k in array array['i_' || inv, 't_' || inv] loop
    v := pg_temp.correct(key, k, case what when 'swap' then pg_temp.swap(k) when 'keep' then pg_temp.lines(k) else pg_temp.qty(k, what::int) end, (pg_temp.header(k) || patch) - dropped);
    if v ? 'err' then return k || ': ' || (v->>'msg'); end if;
  end loop;
  return 'saved';
end$$;
-- Served by is who it was, and everything else is as on the twin.
create function pg_temp.kept(inv text, who text default 'ann kim') returns boolean language sql as
$$ select pg_temp.list('i_' || inv) = who and pg_temp.shape('i_' || inv) = pg_temp.shape('t_' || inv) $$;
create function pg_temp.inv(key text) returns public.invoices language sql as $$ select i from public.invoices i where i.id = pg_temp.fx('i_' || key) $$;

-- As INV-2026-0589 was: a paid invoice, its free gift swapped for another.
select pg_temp.check(pg_temp.review('owner', 'i_gift', pg_temp.swap('i_gift'), pg_temp.header('i_gift')) @> '{"checked": true, "total_after": 200, "status_after": "paid"}', 'A1 the summary before saving is worked out, not refused');
select pg_temp.check(pg_temp.kept('gift') and (pg_temp.inv('gift')).edit_count = 0, 'A1 and changes nothing');
select pg_temp.both('owner', 'gift', 'swap') as r \gset
select pg_temp.check(:'r' = 'saved', 'A1 the Owner swaps the gift: ' || :'r');
select pg_temp.check(pg_temp.kept('gift') and (pg_temp.inv('gift')).status = 'paid' and (pg_temp.inv('gift')).edit_count = 1 and pg_temp.shelf('gift2') = 498, 'A1 the one who left is still on it, everything else is as on the twin, and the new gift left the shelf');
select pg_temp.both('owner', 'gift', '1') as r \gset
select pg_temp.check(:'r' = 'saved' and pg_temp.kept('gift') and (pg_temp.inv('gift')).edit_count = 2 and (pg_temp.inv('gift')).total_amount = 100, 'A1 and when it is corrected again: ' || :'r');
select pg_temp.both('owner', 'qty', '3') as r \gset
select pg_temp.check(:'r' = 'saved' and pg_temp.kept('qty') and (pg_temp.inv('qty')).total_amount = 300 and (pg_temp.inv('qty')).status = 'partially_paid', 'A2 one more of an item, so part-paid at S$300: ' || :'r');
select pg_temp.both('owner', 'disc', 'keep', '{"manual_discount": 20, "manual_discount_reason": "F562 regular"}') as r \gset
select pg_temp.check(:'r' = 'saved' and pg_temp.kept('disc') and (pg_temp.inv('disc')).total_amount = 180, 'A3 only the discount, S$180: ' || :'r');
select pg_temp.both('owner', 'quiet', '1', dropped => 'service_staff') as r \gset
select pg_temp.check(:'r' = 'saved' and pg_temp.kept('quiet') and (pg_temp.inv('quiet')).total_amount = 100, 'A4 a correction that does not mention Served by (a script''s) leaves it as it is: ' || :'r');
select pg_temp.both('owner', 'note', 'keep', '{"notes": "F562 note"}') as r \gset
select pg_temp.check(:'r' = 'saved' and pg_temp.kept('note') and (pg_temp.inv('note')).notes = 'F562 note', 'A5 only a note, as before: ' || :'r');
-- Served by itself.
select pg_temp.correct('owner', 'i_serve', pg_temp.lines('i_serve'), pg_temp.header('i_serve') || jsonb_build_object('service_staff', pg_temp.who('ann', 'kim', 'staff', 'manager'))) ? 'err' as r \gset
select pg_temp.check(not :'r' and pg_temp.list('i_serve') = 'ann kim manager staff' and (pg_temp.inv('serve')).total_amount = 200, 'A6 people who work here are added beside the one who left');
select pg_temp.correct('owner', 'i_serve', pg_temp.lines('i_serve'), pg_temp.header('i_serve') || jsonb_build_object('service_staff', pg_temp.who('kim', 'manager'))) ? 'err' as r \gset
select pg_temp.check(not :'r' and pg_temp.list('i_serve') = 'kim manager' and (pg_temp.inv('serve')).edit_count = 2, 'A6 and taken off again, the one who left staying');
-- By a Manager, and by staff of the store.
select pg_temp.both('manager', 'byman', '1') as r \gset
select pg_temp.check(:'r' = 'saved' and pg_temp.kept('byman') and (pg_temp.inv('byman')).edited_by = pg_temp.fx('manager'), 'A7 a Manager corrects it: ' || :'r');
select pg_temp.check(pg_temp.review('staff', 'i_bystaff', pg_temp.qty('i_bystaff', 3), pg_temp.header('i_bystaff')) @> '{"checked": true, "total_after": 300}', 'A8 staff of the store see the summary');
select pg_temp.both('staff', 'bystaff', '3') as r \gset
select pg_temp.check(:'r' = 'saved' and pg_temp.kept('bystaff') and (pg_temp.inv('bystaff')).edited_by = pg_temp.fx('staff'), 'A8 and correct it: ' || :'r');
-- Edit Invoice on an unpaid one, and a part-paid one.
select pg_temp.both('staff', 'unpaid', '4') as r \gset
select pg_temp.check(:'r' = 'saved' and pg_temp.kept('unpaid') and (pg_temp.inv('unpaid')).total_amount = 400 and (pg_temp.inv('unpaid')).status = 'unpaid', 'A9 staff edit an unpaid one: ' || :'r');
select pg_temp.both('owner', 'part', '4') as r \gset
select pg_temp.check(:'r' = 'saved' and pg_temp.kept('part') and (pg_temp.inv('part')).total_amount = 400 and (pg_temp.inv('part')).status = 'partially_paid', 'A9 a part-paid one: ' || :'r');
-- None of the four who served it could be chosen now: a deleted login, a switched-off one, an Admin, an Inventory Manager.
select pg_temp.both('owner', 'roles', 'swap') as r \gset
select pg_temp.check(:'r' = 'saved' and pg_temp.kept('roles', 'deleted kim to_admin to_stock'), 'A10 a deleted login, and people who are now an Admin or an Inventory Manager, stay too: ' || :'r');
select pg_temp.correct('owner', 'i_only', pg_temp.swap('i_only'), pg_temp.header('i_only')) ? 'err' as r \gset
select pg_temp.check(not :'r' and pg_temp.list('i_only') = 'kim' and (pg_temp.inv('only')).edit_count = 1, 'A11 the only one who served it stays');
select pg_temp.correct('owner', 'i_twice', pg_temp.swap('i_twice'), pg_temp.header('i_twice') || jsonb_build_object('service_staff', pg_temp.who('kim', 'ann', 'kim') || 'null'::jsonb)) ? 'err' as r \gset
select pg_temp.check(not :'r' and pg_temp.list('i_twice') = 'ann kim' and (pg_temp.inv('twice')).edit_count = 1, 'A12 sent twice they are on it once, and an empty entry is nobody');

-- ═════ B Someone being added is checked as before ═════
create temp table was(k text primary key, v text);
insert into was values ('other', pg_temp.everything('i_other')), ('empty', pg_temp.everything('i_empty'));
create function pg_temp.add(key text, inv text, variadic keys text[]) returns text language sql as
$$ select coalesce(pg_temp.correct(key, inv, pg_temp.swap(inv), pg_temp.header(inv) || jsonb_build_object('service_staff', pg_temp.who(variadic keys)))->>'msg', 'saved') $$;
select pg_temp.check(pg_temp.add('owner', 'i_other', 'ann', 'kim') = 'A selected service staff was not found or is inactive', 'B1 someone who left is not added to an invoice they did not serve, though they are on others');
select pg_temp.check(pg_temp.add('owner', 'i_other', 'ann', 'left_too') = 'A selected service staff was not found or is inactive' and pg_temp.add('staff', 'i_other', 'ann', 'left_too') = 'A selected service staff was not found or is inactive', 'B1 nor someone else who left, by the Owner or by staff');
select pg_temp.check(pg_temp.add('owner', 'i_other', 'ann', 'deleted') = 'A selected service staff was not found or is inactive', 'B2 nor a deleted login');
select pg_temp.check(pg_temp.add('owner', 'i_other', 'ann', 'admin') = 'Service staff must be Owner, Manager, or Staff (got admin)' and pg_temp.add('owner', 'i_other', 'ann', 'to_admin') = 'Service staff must be Owner, Manager, or Staff (got admin)'
    and pg_temp.add('owner', 'i_other', 'stock') = 'Service staff must be Owner, Manager, or Staff (got inventory_manager)', 'B3 nor an Admin or an Inventory Manager');
select pg_temp.check(pg_temp.correct('owner', 'i_other', pg_temp.swap('i_other'), pg_temp.header('i_other') || jsonb_build_object('service_staff', jsonb_build_array(gen_random_uuid())))->>'msg' = 'A selected service staff was not found or is inactive', 'B4 nor an id that is nobody');
select pg_temp.check(pg_temp.review('owner', 'i_other', pg_temp.swap('i_other'), pg_temp.header('i_other') || jsonb_build_object('service_staff', pg_temp.who('ann', 'kim'))) @> '{"checked": false, "refusal": "A selected service staff was not found or is inactive"}', 'B5 the summary says so before saving');
select pg_temp.check(pg_temp.add('owner', 'i_empty', 'ann', 'kim', 'left_too') = 'A selected service staff was not found or is inactive', 'B6 one who may stay does not let another in');
select pg_temp.check((select bool_and(v = pg_temp.everything('i_' || k)) and count(*) = 2 from was) and pg_temp.list('i_other') = 'ann' and pg_temp.list('i_empty') = 'ann kim', 'B7 none of these refusals changed anything: the invoice, its rows, the audit log, the shelves');
-- Taken off, saved, then added again: that is adding them.
select pg_temp.correct('owner', 'i_empty', pg_temp.lines('i_empty'), pg_temp.header('i_empty') || jsonb_build_object('service_staff', pg_temp.who('ann'))) ? 'err' as r \gset
select pg_temp.check(not :'r' and pg_temp.list('i_empty') = 'ann', 'B8 someone who left can be taken off');
select pg_temp.add('owner', 'i_empty', 'ann', 'kim') as r \gset
select pg_temp.check(:'r' = 'A selected service staff was not found or is inactive' and pg_temp.list('i_empty') = 'ann', 'B8 and then not added again');
select pg_temp.correct('owner', 'i_empty', pg_temp.lines('i_empty'), pg_temp.header('i_empty') || '{"service_staff": []}') ? 'err' as r \gset
select pg_temp.check(not :'r' and pg_temp.list('i_empty') = '-', 'B9 nobody at all, as before');
select pg_temp.nobody();
update public.profiles set is_active = true where id = pg_temp.fx('left_too');
select pg_temp.correct('owner', 'i_empty', pg_temp.lines('i_empty'), pg_temp.header('i_empty') || jsonb_build_object('service_staff', pg_temp.who('left_too'))) ? 'err' as r \gset
select pg_temp.check(not :'r' and pg_temp.list('i_empty') = 'left_too', 'B10 someone whose login is on again can be added');
select pg_temp.check(pg_temp.correct('admin', 'i_undo', pg_temp.swap('i_undo'), pg_temp.header('i_undo')) ? 'err' and pg_temp.correct('stock', 'i_undo', pg_temp.swap('i_undo'), pg_temp.header('i_undo')) ? 'err'
    and pg_temp.correct('kim', 'i_undo', pg_temp.swap('i_undo'), pg_temp.header('i_undo')) ? 'err' and pg_temp.list('i_undo') = 'ann kim', 'B11 an Admin, an Inventory Manager and the one who left may not correct it, as before');

-- ═════ C What reads the list afterwards ═════
select pg_temp.check((select jsonb_agg(x->>'name' order by x->>'name') = '["F562 ann", "F562 kim"]' from jsonb_array_elements(pg_temp.call('staff', format('select public.invoice_display_names(%L)', pg_temp.fx('i_gift')))->'service_staff') x), 'C1 the invoice, its print and its PDF name them');
select pg_temp.check((select count(*) = 2 and sum(share) = 200 and bool_and(attribution = 'service_staff') and bool_or(staff_id = pg_temp.fx('kim')) from public.invoice_sales_credit_split(pg_temp.fx('i_disc'), 200)), 'C2 the sales report shares the sale between both');
select pg_temp.check((select bool_and(status = 'reversed') filter (where staff_id = pg_temp.fx('kim')) and count(*) filter (where staff_id = pg_temp.fx('kim') and status = 'reversed') > 0
    and count(*) filter (where staff_id <> pg_temp.fx('kim') and status = 'earned') > 0 from public.staff_commissions where invoice_id = pg_temp.fx('i_disc')), 'C3 staff commission goes to the store''s active staff, whoever served, as before');
select pg_temp.check(pg_temp.call('owner', format('select to_jsonb(public.create_invoice_with_details(%L, %L, %L, %L))', pg_temp.fx('store'), pg_temp.fx('cust'), jsonb_build_array(jsonb_build_object('kind', 'product', 'product_id', pg_temp.fx('item'), 'quantity', 1)),
    jsonb_build_object('service_staff', pg_temp.who('kim'), 'business_date', public.sg_today(), 'request_id', gen_random_uuid())))->>'msg' ~ 'not found or is inactive', 'C4 a new invoice served by someone who left is refused, as before');
select pg_temp.check(not has_function_privilege('authenticated', :'fn', 'execute') and not has_function_privilege('anon', :'fn', 'execute'), 'C5 nobody signed in can call the changed function itself');

-- ═════ D Putting it in, and taking it out ═════
select pg_temp.check(md5(pg_get_functiondef(:'fn'::regprocedure)) = :'with562', 'D1 562 is in');
savepoint d;
\set ON_ERROR_STOP off
\ir ../../../supabase/562_someone_who_left_stays_on_the_invoices_they_served.sql
\set said :LAST_ERROR_MESSAGE
rollback to d;
\set ON_ERROR_STOP on
select pg_temp.check(:'said' = '562: it is in already. Nothing was changed.', 'D2 a second time is refused');
-- Its undo: production's function again, and production's refusal with it.
savepoint d;
\ir ../undo-562.sql
select md5(pg_get_functiondef(:'fn'::regprocedure)) = :'before562' as ok,
       pg_temp.correct('owner', 'i_undo', pg_temp.swap('i_undo'), pg_temp.header('i_undo'))->>'msg' as said,
       pg_temp.correct('owner', 't_undo', pg_temp.swap('t_undo'), pg_temp.header('t_undo')) ? 'err' as twin_err,
       pg_temp.correct('owner', 'i_undo', pg_temp.lines('i_undo'), pg_temp.header('i_undo') || jsonb_build_object('service_staff', pg_temp.who('ann'))) ? 'err' as off_err \gset d_
\set ON_ERROR_STOP off
\ir ../undo-562.sql
\set said :LAST_ERROR_MESSAGE
rollback to d;
\set ON_ERROR_STOP on
select pg_temp.check(:'d_ok', 'D3 the undo puts production''s function back');
select pg_temp.check(:'d_said' = 'A selected service staff was not found or is inactive' and not :'d_twin_err', 'D3 which refuses the same correction (the fault), and not the twin''s');
select pg_temp.check(not :'d_off_err', 'D3 and allowed it only without them');
select pg_temp.check(:'said' = 'undo-562: 562 is not in. Nothing was changed.', 'D4 a second undo is refused');
-- A function, or rights, it does not know.
savepoint d;
\ir ../undo-562.sql
do $$ begin execute replace(pg_get_functiondef('public.update_invoice_internal(uuid,uuid,uuid,jsonb,numeric,text,uuid,jsonb,text,boolean)'::regprocedure), 'v_ss jsonb;', 'v_ss jsonb; /* another change */'); end $$;
\set ON_ERROR_STOP off
\ir ../../../supabase/562_someone_who_left_stays_on_the_invoices_they_served.sql
\set said :LAST_ERROR_MESSAGE
rollback to d;
\set ON_ERROR_STOP on
select pg_temp.check(:'said' ~ '^562: public.update_invoice_internal is not the one this was tested with', 'D5 a function changed by something else is left alone');
savepoint d;
\ir ../undo-562.sql
grant execute on function public.update_invoice_internal(uuid,uuid,uuid,jsonb,numeric,text,uuid,jsonb,text,boolean) to authenticated;
\set ON_ERROR_STOP off
\ir ../../../supabase/562_someone_who_left_stays_on_the_invoices_they_served.sql
\set said :LAST_ERROR_MESSAGE
rollback to d;
\set ON_ERROR_STOP on
select pg_temp.check(:'said' ~ '^562: the rights on public.update_invoice_internal are not as tested', 'D5 so is one anybody could call');
select pg_temp.check(md5(pg_get_functiondef(:'fn'::regprocedure)) = :'with562' and pg_temp.list('i_undo') = 'ann kim', 'D6 562 is in again, and that invoice is as it was');

\o
-- The two counters are sequences: they count a check also where its row was rolled back.
select case when c.last_value = 48 and not s.is_called and not exists (select 1 from failed) then 'ALL PASSED' else 'FAILED' end as former_staff_562, c.last_value as checks, (select string_agg(msg, ' ;; ' order by n) from failed) as failed
  from pg_temp.checks c, pg_temp.failed_n_seq s;
do $$ begin if exists (select 1 from failed) or (select is_called from pg_temp.failed_n_seq) or (select last_value from pg_temp.checks) <> 48 then raise exception 'not every check passed'; end if; end $$;
rollback;
