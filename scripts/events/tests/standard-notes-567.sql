-- 567: VIP people and the Standard tickets they stand on: the four notes of the audit on 561, and two found since.
--   A the VIP ticket of someone who came in free (FOC): another name, phone or customer on it only by staff with access to the
--     event, as on an S$84 upgrade; everything else on that invoice as before
--   B a cancelled or refunded VIP invoice corrected: nobody on the guest list moves, and any staff who may correct it can
--   C an S$84 upgrade whose Standard ticket is gone: said as it is, never "came in free"; and its cancelled invoice can be corrected
--   E someone who signed up free on the website: that entry is not put back beside their VIP ticket
--   D tickets of other events, corrected while their invoice is cancelled, end as they did before 567
-- Each statement is its own transaction, as each press in the app is. The same moment twice is standard-notes-race-567.sh.
-- It COMMITS what it makes (every person invented, ACMA's fictional +61 2 5550 phones): throwaway copy only, with 567 in.
--   psql -X -v throwaway=1 -f scripts/events/tests/standard-notes-567.sql
\set ON_ERROR_STOP on
\if :{?throwaway}
\else
do $$ begin raise exception 'not run: this file commits what it makes. Use a throwaway copy, with -v throwaway=1'; end $$;
\endif
select current_database() = 'postgres' as on_hosted \gset
\if :on_hosted
do $$ begin raise exception 'not run: a database named postgres may be a hosted project''s'; end $$;
\endif
\o /dev/null
set lock_timeout = '10s';
set statement_timeout = '120s';
create temp table failed(n serial, msg text);
create function pg_temp.check(ok boolean, msg text) returns void language plpgsql as
$$begin if ok is distinct from true then insert into failed(msg) values (msg); raise notice 'FAIL  %', msg; else raise notice 'PASS  %', msg; end if; end$$;
create temp table fx(k text primary key, v uuid);
create temp table tx(k text primary key, v text);
create function pg_temp.fx(key text) returns uuid language sql as $$ select v from fx where k = key $$;
create function pg_temp.tx(key text) returns text language sql as $$ select v from tx where k = key $$;
create function pg_temp.putx(key text, val uuid) returns uuid language sql as
$$ insert into fx values (key, val) on conflict (k) do update set v = excluded.v returning v $$;
create function pg_temp.put(key text, val text) returns text language sql as
$$ insert into tx values (key, val) on conflict (k) do update set v = excluded.v returning v $$;
create function pg_temp.d(n int) returns date language sql as $$ select public.sg_today() + n $$;
create function pg_temp.ph(n int) returns text language sql as $$ select '+6125550' || lpad(((pg_temp.tx('phbase')::int + n) % 10000)::text, 4, '0') $$;

-- q as that login, the way a page reaches it, with the checks a commit makes; its answer, or { err: SQLSTATE, msg }.
create function pg_temp.call(key text, q text) returns jsonb language plpgsql as
$$declare v jsonb; st text; m text; r text := case when key in ('anon', 'service') then case key when 'anon' then 'anon' else 'service_role' end else 'authenticated' end;
begin
  perform set_config('request.jwt.claim.sub', coalesce(pg_temp.fx(key)::text, ''), true), set_config('request.jwt.claim.role', r, true),
          set_config('request.jwt.claims', json_build_object('sub', pg_temp.fx(key), 'role', r)::text, true);
  begin
    execute 'set local role ' || r;
    execute q into v;
    execute 'reset role';
    set constraints all immediate;
    set constraints all deferred;
    return coalesce(v, 'null'::jsonb);
  exception when others then
    get stacked diagnostics st = returned_sqlstate, m = message_text;
    return jsonb_build_object('err', st, 'msg', m);
  end;
end$$;
-- A read in its own right: one written into the statement that made the change would see what was there before it.
create function pg_temp.val(q text) returns text language plpgsql as $$declare v text; begin execute q into v; return v; end$$;
create function pg_temp.limit_is(ev text) returns integer language sql as $$ select people_limit from public.event_vip_limits where event_id = pg_temp.fx(ev) $$;
create function pg_temp.set_limit(key text, ev text, n int) returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.event_vip_limit_save(p_event_id => %L, p_limit => %L)', pg_temp.fx(ev), n)) $$;
create function pg_temp.places(key text, ev text) returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.event_vip_places(p_event_id => %L)', pg_temp.fx(ev))) $$;
-- On the list / with payments waiting / with open checkouts.
create function pg_temp.n(ev text) returns text language sql as $$ select on_list || '/' || paid || '/' || people from public.event_vip_count(pg_temp.fx(ev)) $$;
-- What stands on an event and its money, in one fingerprint: a refusal must change none of it.
create function pg_temp.state() returns text language sql as $$
  select md5(coalesce((select string_agg(to_jsonb(g)::text, '|' order by g.id) from public.event_guests g), '')
    || coalesce((select string_agg(to_jsonb(d)::text, '|' order by d.guest_id, d.day) from public.event_guest_days d), '')
    || coalesce((select string_agg(to_jsonb(i)::text, '|' order by i.id) from public.invoices i), '')
    || coalesce((select string_agg(to_jsonb(i)::text, '|' order by i.id) from public.invoice_items i), '')
    || (select count(*) from public.invoice_payments) || '/' || (select count(*) from public.invoice_revisions) || '/' || (select count(*) from public.audit_logs)
    || coalesce((select string_agg(to_jsonb(o)::text, '|' order by o.id) from public.event_vip_orders o), '')) $$;
-- A person on a ticket: their days (1 to 3: the event's first, second, third) and, on an upgrade, their Standard record.
create function pg_temp.person(nm text, ph int default null, cust uuid default null, guest uuid default null, days int[] default null, up uuid default null) returns jsonb language sql as
$$ select jsonb_strip_nulls(jsonb_build_object('name', nm, 'phone', case when ph is not null then pg_temp.ph(ph) end, 'customer_id', cust, 'guest_id', guest, 'upgrade_of', up,
     'days', case when days is not null then (select coalesce(jsonb_agg(pg_temp.d(13 + x)), '[]') from unnest(days) x) end)) $$;
create function pg_temp.days_of(opt text) returns jsonb language sql as
$$ select to_jsonb(array(select d.day from public.event_days d join public.event_ticket_options o on o.event_id = d.event_id where o.id = pg_temp.fx(opt) order by d.day limit (select days_count from public.event_ticket_options where id = pg_temp.fx(opt)))) $$;
create function pg_temp.line(opt text, people jsonb) returns jsonb language sql as
$$ select jsonb_build_object('kind', 'event_ticket', 'event_ticket_option_id', pg_temp.fx(opt), 'quantity', jsonb_array_length(people), 'event_days', pg_temp.days_of(opt), 'attendees', people) $$;
-- A sale at the counter by that login; the invoice is kept as fx(tag). more: extra keys of the line; hdr: of the invoice.
create function pg_temp.sell(key text, tag text, opt text, people jsonb, cust uuid default null, more jsonb default '{}', hdr jsonb default '{}', others jsonb default '[]') returns jsonb language plpgsql as
$$declare v jsonb; begin
  v := pg_temp.call(key, format('select to_jsonb(public.create_invoice_with_details(%L, %L, %L::jsonb, %L::jsonb))', pg_temp.fx('store'), coalesce(cust, pg_temp.fx('buyer')),
         jsonb_build_array(pg_temp.line(opt, people) || more) || others, jsonb_build_object('business_date', public.sg_today(), 'manual_discount', 0, 'request_id', gen_random_uuid()) || hdr));
  if jsonb_typeof(v) = 'string' then perform pg_temp.putx(tag, (v #>> '{}')::uuid); end if;
  return v;
end$$;
create function pg_temp.ok(v jsonb) returns boolean language sql as $$ select case when jsonb_typeof(v) = 'object' then not (v ? 'err') else true end $$;
-- Sold and paid.
create function pg_temp.sold(tag text, opt text, people jsonb, cust uuid default null) returns boolean language plpgsql as
$$declare v jsonb; begin
  v := pg_temp.sell('staff', tag, opt, people, cust); if jsonb_typeof(v) <> 'string' then raise notice 'sell %: %', tag, v; return false; end if;
  v := pg_temp.pay('staff', tag); if not pg_temp.ok(v) then raise notice 'pay %: %', tag, v; return false; end if;
  return pg_temp.money(tag) like 'paid/%';
end$$;
create function pg_temp.pay(key text, tag text) returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.record_invoice_settlement(%L, %L::jsonb, %L)', pg_temp.fx(tag),
     jsonb_build_object('arrangements', '[]'::jsonb, 'receipts', jsonb_build_array(jsonb_build_object('key', 'line-0', 'payment_method_id', pg_temp.fx('cash'),
       'amount', (select total_amount from public.invoices where id = pg_temp.fx(tag)), 'payment_date', public.sg_today()))), gen_random_uuid())) $$;
-- The invoice's ticket line as a correction sends it back, with the people given (or its own, as invoice_event_guests gives them).
create function pg_temp.back(tag text, opt text default null, people jsonb default null) returns jsonb language sql as
$$ select jsonb_build_array(jsonb_build_object('kind', 'event_ticket', 'invoice_item_id', it.id, 'unit_price', it.unit_price,
      'event_ticket_option_id', coalesce(pg_temp.fx(opt), it.event_ticket_option_id),
      'event_days', case when opt is null then to_jsonb(it.event_days) else pg_temp.days_of(opt) end,
      'quantity', jsonb_array_length(p.x), 'attendees', p.x))
     from public.invoice_items it
     cross join lateral (select coalesce(people, (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('guest_id', g.id, 'name', g.name, 'phone', g.phone, 'customer_id', g.customer_id,
                                                           'days', (select jsonb_agg(d.day order by d.day) from public.event_guest_days d where d.guest_id = g.id), 'upgrade_of', g.upgrade_of)) order by g.line_position)
                                                    from public.event_guests g where g.invoice_item_id = it.id and (g.status = 'registered' or g.cancelled_reason like 'Upgraded to VIP%'))) as x) p
    where it.invoice_id = pg_temp.fx(tag) and it.line_kind = 'event_ticket' $$;
create function pg_temp.correct(key text, tag text, items jsonb) returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.correct_invoice(%L, %L::jsonb, %L::jsonb, %L, %L)', pg_temp.fx(tag), items, '{}', 'SN567 correction', gen_random_uuid())) $$;
-- Cancel or refund as the app does it: staff ask, an Owner or Manager allows it, and any money is recorded as paid back.
create function pg_temp.cancel(key text, tag text, act text default 'cancel', lines jsonb default '[]') returns jsonb language plpgsql as
$$declare r jsonb; begin
  r := pg_temp.call('staff', format('select public.request_invoice_action_v2(%L, %L, %L::jsonb, %L, null, %L)', pg_temp.fx(tag), act, lines, 'SN567 cancel', gen_random_uuid()));
  if r ? 'err' then return r; end if;
  return pg_temp.call(key, format('select public.resolve_invoice_action_v2(%L, true, %L, %L, %L::jsonb, null, %L)', r->>'request_id', 'SN567 cancelled', r->'plan'->>'plan_hash', '[]',
    (select paid_amount > 0 from public.invoices where id = pg_temp.fx(tag))));
end$$;
create function pg_temp.plan_block(tag text, act text default 'cancel', lines jsonb default '[]') returns text language plpgsql as
$$declare v jsonb; begin
  perform set_config('request.jwt.claim.sub', pg_temp.fx('owner')::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  v := public.invoice_action_plan(pg_temp.fx(tag), act, lines);
  return (select string_agg((b->>'code') || ': ' || (b->>'message'), ' | ') from jsonb_array_elements(v->'blockers') b);
end$$;
create function pg_temp.reopen(key text, tag text) returns jsonb language sql as
$$ select pg_temp.call(key, format('select to_jsonb(public.reopen_invoice(%L, %L, %L))', pg_temp.fx(tag), 'SN567 reopen', gen_random_uuid())) $$;
create function pg_temp.guest(tag text, nm text) returns uuid language sql as $$ select id from public.event_guests where invoice_id = pg_temp.fx(tag) and name = nm order by created_at desc limit 1 $$;
-- status/total/paid of an invoice; status, reason and days (1, 2, 3; * checked in) of a guest; how often someone is on the list.
create function pg_temp.money(tag text) returns text language sql as $$ select status || '/' || total_amount || '/' || paid_amount from public.invoices where id = pg_temp.fx(tag) $$;
create function pg_temp.g(gid uuid) returns text language sql as
$$ select g.status || coalesce(' (' || split_part(g.cancelled_reason, ' ·', 1) || ')', '') || ' '
       || coalesce((select string_agg((d.day - pg_temp.d(13)) || case when d.attended_at is not null then '*' else '' end, ',' order by d.day) from public.event_guest_days d where d.guest_id = g.id), '-')
     from public.event_guests g where g.id = gid $$;
create function pg_temp.listed(nm text, ev text default 'ev') returns bigint language sql as $$ select count(*) from public.event_guests where event_id = pg_temp.fx(ev) and name = nm and status = 'registered' $$;
create function pg_temp.entry(key text default 'staff', ev text default 'ev') returns jsonb language sql as $$ select pg_temp.call(key, format('select public.event_entry(%L)', pg_temp.fx(ev))) $$;
create function pg_temp.set_days(key text, gid uuid, days int[], ev text default 'ev') returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.event_save_guest(%L::jsonb)', (select jsonb_build_object('id', g.id, 'event_id', pg_temp.fx(ev), 'name', g.name, 'phone', g.phone, 'customer_id', g.customer_id,
     'days', (select coalesce(jsonb_agg(pg_temp.d(13 + x)), '[]') from unnest(days) x)) from public.event_guests g where g.id = gid))) $$;
create function pg_temp.check_in(gid uuid, n int, yes boolean default true) returns jsonb language sql as
$$ select pg_temp.call('staff', format('select public.event_check_in(%L, %L, %L, %L)', gid, pg_temp.d(13 + n), yes, case when yes then 'D' || n end)) $$;

-- The event's website: one message, as the edge function hands it in.
create function pg_temp.web(key text, typ text, body jsonb) returns jsonb language sql as
$$ select pg_temp.call('service', format('select public.event_web_call(%L, %L, %L, %L::jsonb)', pg_temp.tx('hash:' || key),
     case when typ in ('event_info', 'person', 'sync') then null else gen_random_uuid() end, typ,
     jsonb_build_object('type', typ, 'event', pg_temp.tx('code')) || body)) $$;
create function pg_temp.bid(prefix text, tag text) returns text language sql as
$$ select prefix || '-' || to_char(public.sg_today(), 'YYYYMMDD') || '-' || upper(substr(md5(pg_temp.tx('sfx') || prefix || tag), 1, 8)) $$;
-- Registers one person (free); their token is kept as tx('t:<first name>').
create function pg_temp.reg(key text, first text, ph int) returns jsonb language plpgsql as
$$declare v jsonb; begin
  v := pg_temp.web(key, 'register', jsonb_build_object('registration', jsonb_build_object('registration_id', pg_temp.bid('REG', key || first),
    'submitted_at', now(), 'referral_code', null, 'people', jsonb_build_array(jsonb_build_object('position', 1, 'first_name', first, 'last_name', 'Vlimit',
      'phone', pg_temp.ph(ph), 'email', 'sn567-' || lower(first) || '-' || lower(pg_temp.tx('sfx')) || '@example.com', 'days', jsonb_build_array(pg_temp.d(14)), 'vip', false)))));
  perform pg_temp.put('t:' || first, v->'people'->0->>'upgrade_token');
  return v;
end$$;
create function pg_temp.person_of(first text) returns public.event_registration_people language sql as
$$ select * from public.event_registration_people where upgrade_token = pg_temp.tx('t:' || first) $$;
create function pg_temp.toks(firsts text[]) returns jsonb language sql as $$ select jsonb_agg(pg_temp.tx('t:' || f) order by n) from unnest(firsts) with ordinality u(f, n) $$;
create function pg_temp.checkout(tag text, firsts text[], key text default 'live', ago interval default '0') returns jsonb language sql as
$$ select pg_temp.web(key, 'vip_checkout', jsonb_build_object('order', jsonb_build_object('order_id', pg_temp.bid('VIP', tag), 'upgrade_tokens', pg_temp.toks(firsts),
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', 'sn567-payer@example.com', 'phone', null), 'livemode', key = 'live', 'checkout_opened_at', now() - ago))) $$;
create function pg_temp.uid(s text) returns text language sql as
$$ select substr(md5(s), 1, 8) || '-' || substr(md5(s), 9, 4) || '-4' || substr(md5(s), 14, 3) || '-a' || substr(md5(s), 18, 3) || '-' || substr(md5(s), 21, 12) $$;
create function pg_temp.paid(tag text, firsts text[], key text default 'live') returns jsonb language sql as
$$ select pg_temp.web(key, 'vip_paid', jsonb_build_object('payment', jsonb_build_object('order_id', pg_temp.bid('VIP', tag), 'provider', 'hitpay',
     'payment_request_id', pg_temp.uid('r' || tag || pg_temp.tx('sfx')), 'payment_id', pg_temp.uid('p' || tag || pg_temp.tx('sfx')), 'amount_cents', 9400 * cardinality(firsts),
     'currency', 'SGD', 'livemode', key = 'live', 'paid_at', now(), 'upgrade_tokens', pg_temp.toks(firsts),
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', 'sn567-payer@example.com', 'phone', null)))) $$;
create function pg_temp.transfer(tag text, firsts text[]) returns jsonb language sql as
$$ select pg_temp.web('live', 'vip_transfer', jsonb_build_object('order', jsonb_build_object('order_id', pg_temp.bid('VIP', tag), 'upgrade_tokens', pg_temp.toks(firsts),
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', 'sn567-payer@example.com', 'phone', pg_temp.ph(8000 + length(tag))), 'method', 'paynow', 'reference', 'REF ' || tag,
     'paid_on', public.sg_today(), 'amount_cents', 9400 * cardinality(firsts), 'submitted_at', now()))) $$;
create function pg_temp.o(tag text) returns public.event_vip_orders language sql as $$ select * from public.event_vip_orders where order_id = pg_temp.bid('VIP', tag) $$;
create function pg_temp.invoices_of(tag text) returns bigint language sql as
$$ select count(*) from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref where o.order_id = pg_temp.bid('VIP', tag) and op.invoice_id is not null $$;
create function pg_temp.make(key text, tag text) returns jsonb language sql as $$ select pg_temp.call(key, format('select public.event_vip_order_invoice(%L)', (pg_temp.o(tag)).id)) $$;
-- The checkout opened longer ago than it lasts (70 minutes).
create function pg_temp.run_out(tag text) returns void language sql as
$$ update public.event_vip_orders set created_at = created_at - interval '71 minutes', checkout_opened_at = checkout_opened_at - interval '71 minutes',
          expires_at = expires_at - interval '71 minutes' where order_id = pg_temp.bid('VIP', tag) $$;
create function pg_temp.sale() returns text language sql as $$ select (pg_temp.web('live', 'event_info', '{}')->'event'->'vip'->>'on_sale') $$;

-- ═════ Fixtures ═════
do $$
declare sfx text := upper(substr(md5(random()::text || clock_timestamp()::text), 1, 6)); u uuid; k text; st uuid; st2 uuid; x uuid; n text; pm uuid[] := '{}'; v1 uuid; v2 uuid; src uuid; e uuid; r jsonb;
begin
  if to_regprocedure('public.event_hold_standard_tickets(uuid,uuid[])') is null then raise exception '567 is not in on this database'; end if;
  insert into tx values ('sfx', sfx), ('phbase', (floor(random() * 1500))::int::text);
  foreach k in array array['owner', 'manager', 'admin', 'staff', 'stock', 'elsewhere', 'left', 'customer'] loop
    u := gen_random_uuid();
    insert into auth.users(id, email) values (u, 'sn567-' || k || '-' || lower(sfx) || '@example.invalid');
    insert into fx values (k, u);
  end loop;
  insert into public.profiles(id, full_name, email, role, is_active)
  select f.v, 'SN567 ' || f.k, 'sn567-' || f.k || '-' || lower(sfx) || '@example.invalid',
         case f.k when 'stock' then 'inventory_manager' when 'elsewhere' then 'manager' when 'left' then 'owner' else f.k end::public.user_role, f.k <> 'left' from fx f where f.k <> 'customer';
  insert into public.app_settings(id) values (true) on conflict (id) do nothing;
  perform set_config('request.jwt.claim.sub', pg_temp.fx('owner')::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  insert into public.stores(name, code, country_code) values ('SN567 Hall ' || sfx, 'SN567H' || sfx, 'SG') returning id into st;
  insert into public.stores(name, code, country_code) values ('SN567 Shop ' || sfx, 'SN567S' || sfx, 'SG') returning id into st2;
  insert into fx values ('store', st), ('shop', st2);
  insert into public.user_store_assignments(user_id, store_id) select pg_temp.fx(q), st from unnest(array['manager', 'staff', 'stock', 'left']) q union all select pg_temp.fx('elsewhere'), st2;
  insert into public.payment_methods(name, is_active) values ('SN567 Cash ' || sfx, true) returning id into x; insert into fx values ('cash', x);
  foreach n in array array['HitPay (online)', 'PayNow', 'Bank Transfer'] loop
    x := null;
    select id into x from public.payment_methods where lower(btrim(name)) = lower(n) and deleted_at is null order by created_at limit 1;
    if x is null then insert into public.payment_methods(name, is_active) values (n, true) returning id into x; else update public.payment_methods set is_active = true where id = x; end if;
    pm := pm || x;
  end loop;
  insert into public.customer_source_options(label, is_active, requires_details, sort_order) values ('SN567 ' || sfx, true, true, 9999) returning id into src;
  insert into public.vouchers(name, code, voucher_kind, qty_type, selling_price, is_active) values ('SN567 3-in-1 ' || sfx, 'SN5673IN1' || sfx, 'normal', 'unlimited', 216, true) returning id into v1;
  insert into public.voucher_store_prices(voucher_id, store_id, selling_price, available_at_store) values (v1, st, 216, true);
  insert into fx values ('three', v1);
  -- The seminar with the limit (three days, VIP covers all; one free day too), another seminar, and one with no website.
  e := public.event_save(jsonb_build_object('name', 'SN567 Winter ' || sfx, 'daily_start', '10:00', 'daily_end', '19:00',
    'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(14)), jsonb_build_object('day', pg_temp.d(15)), jsonb_build_object('day', pg_temp.d(16))), 'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', '3 Days', 'days_count', 3, 'price', 94), jsonb_build_object('name', 'Standard', 'days_count', 3, 'price', 10),
                                 jsonb_build_object('name', 'VIP upgrade', 'days_count', 3, 'price', 84))));
  insert into fx values ('ev', e);
  insert into fx select case name when '3 Days' then 'vip' when 'Standard' then 'std' else 'up' end, id from public.event_ticket_options where event_id = e;
  insert into public.products(name, sku, product_type) values ('SN567 Socks', 'SN567-S-' || sfx, 'own') returning id into x; insert into fx values ('socks', x);
  insert into public.store_inventory(store_id, product_id, current_qty) values (st, x, 5);
  perform public.event_web_settings_save(e, jsonb_build_object('code', 'SN567-' || sfx, 'mode', 'live', 'venue', null, 'store_id', st, 'acting_profile_id', pg_temp.fx('owner'),
    'vip_option_id', pg_temp.fx('vip'), 'vip_voucher_ids', jsonb_build_array(v1), 'gift_product_ids', jsonb_build_array(pg_temp.fx('socks')), 'hitpay_payment_method_id', pm[1],
    'paynow_payment_method_id', pm[2], 'bank_payment_method_id', pm[3], 'source_option_id', src, 'source_details', 'SN567 (website)', 'sync_url', null));
  insert into public.event_paid_entry(event_id, standard_option_id, upgrade_option_id) values (e, pg_temp.fx('std'), pg_temp.fx('up'));
  insert into tx values ('code', 'SN567-' || sfx);
  foreach k in array array['live', 'test'] loop
    r := public.event_web_key_create(e, k, 'SN567 ' || k);
    insert into tx values ('hash:' || k, encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
  end loop;
  e := public.event_save(jsonb_build_object('name', 'SN567 Autumn ' || sfx, 'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(0)), jsonb_build_object('day', pg_temp.d(1))), 'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', '2 Day', 'days_count', 2, 'price', 94))));
  insert into fx values ('other', e); insert into fx select 'other_vip', id from public.event_ticket_options where event_id = e;
  insert into public.customers(full_name, phone) values ('Vlimit Buyer', pg_temp.ph(1)) returning id into x; insert into fx values ('buyer', x);
  insert into public.customers(full_name, phone) values ('Ana Vlimit', pg_temp.ph(2)) returning id into x; insert into fx values ('ana', x);
  insert into public.customers(full_name, phone) values ('Ana Vlimit', pg_temp.ph(3)) returning id into x; insert into fx values ('ana_other', x);
  -- 526's and 555's website flows ask for no more here; the message tables as they are now:
  insert into tx values ('messages', (select (select count(*) from public.affiliate_whatsapp_outbox) || '/' || (select count(*) from public.auth_email_deliveries) || '/' || (select count(*) from public.affiliate_email_codes)
                                            || '/' || (select count(*) from net.http_request_queue)));
end $$;

-- At a store that is not the seminar's: its Manager (elsewhere), someone at its counter (counter), and someone who works at both (both).
do $$ declare u uuid; k text; x uuid; begin
  foreach k in array array['counter', 'both'] loop
    u := gen_random_uuid();
    insert into auth.users(id, email) values (u, 'sn567-' || k || '-' || lower(pg_temp.tx('sfx')) || '@example.invalid');
    insert into public.profiles(id, full_name, email, role, is_active) values (u, 'SN567 ' || k, 'sn567-' || k || '-' || lower(pg_temp.tx('sfx')) || '@example.invalid', 'staff', true);
    insert into fx values (k, u);
  end loop;
  insert into public.user_store_assignments(user_id, store_id) values (pg_temp.fx('counter'), pg_temp.fx('shop')), (pg_temp.fx('both'), pg_temp.fx('shop')), (pg_temp.fx('both'), pg_temp.fx('store'));
  insert into public.customers(full_name, phone) values ('Max Vlimit', pg_temp.ph(450)) returning id into x; insert into fx values ('max', x);
end $$;
create function pg_temp.up_of(nm text, ph int, tag text, cust uuid default null) returns jsonb language sql as $$ select pg_temp.person(nm, ph, cust, null, null, pg_temp.guest(tag, nm)) $$;
create function pg_temp.item(tag text) returns uuid language sql as $$ select id from public.invoice_items where invoice_id = pg_temp.fx(tag) and line_kind = 'event_ticket' $$;
create function pg_temp.sell_shop(key text, tag text, opt text, people jsonb, cust uuid default null) returns jsonb language plpgsql as
$$declare v jsonb; begin
  v := pg_temp.call(key, format('select to_jsonb(public.create_invoice_with_details(%L, %L, %L::jsonb, %L::jsonb))', pg_temp.fx('shop'), coalesce(cust, pg_temp.fx('buyer')),
         jsonb_build_array(pg_temp.line(opt, people)), jsonb_build_object('business_date', public.sg_today(), 'manual_discount', 0, 'request_id', gen_random_uuid())));
  if jsonb_typeof(v) = 'string' then perform pg_temp.putx(tag, (v #>> '{}')::uuid); end if;
  return v;
end$$;
create function pg_temp.cancel_shop(tag text) returns jsonb language plpgsql as
$$declare r jsonb; begin
  r := pg_temp.call('counter', format('select public.request_invoice_action_v2(%L, %L, %L::jsonb, %L, null, %L)', pg_temp.fx(tag), 'cancel', '[]', 'SN567 cancel', gen_random_uuid()));
  if r ? 'err' then return r; end if;
  return pg_temp.call('elsewhere', format('select public.resolve_invoice_action_v2(%L, true, %L, %L, %L::jsonb, null, %L)', r->>'request_id', 'SN567 cancelled', r->'plan'->>'plan_hash', '[]',
    (select paid_amount > 0 from public.invoices where id = pg_temp.fx(tag))));
end$$;
create function pg_temp.denied(v jsonb) returns boolean language sql as
$$ select coalesce(v->>'err' = '42501' and v->>'msg' = 'Only staff with access to this event can sell or change its VIP upgrades. Ask one of them to do it.', false) $$;
create function pg_temp.whole() returns text language sql as
$$ select (select count(*) from public.invoices) || '/' || (select count(*) from public.invoice_items) || '/' || (select count(*) from public.audit_logs) || '/'
       || (select md5(string_agg(g::text, '|' order by g.id)) from public.event_guests g where g.event_id = pg_temp.fx('ev')) || '/' || pg_temp.n('ev') $$;
create function pg_temp.free(key text, tag text, people jsonb, cust uuid default null, others jsonb default '[]') returns jsonb language sql as
$$ select pg_temp.sell(key, tag, 'std', people, cust, jsonb_build_object('foc_quantity', jsonb_array_length(people), 'foc_reason', 'SN567 guest of the house'), '{}', others) $$;
create function pg_temp.confirm(key text, tag text) returns jsonb language sql as $$ select pg_temp.call(key, format('select public.confirm_foc_invoice(%L, null)', pg_temp.fx(tag))) $$;
create function pg_temp.un_foc(key text, tag text) returns jsonb language sql as $$ select pg_temp.call(key, format('select public.remove_line_foc(%L, %L)', pg_temp.item(tag), 'SN567 pays after all')) $$;
create function pg_temp.back_foc(tag text, people jsonb default null) returns jsonb language sql as
$$ select jsonb_set(jsonb_set(b, '{0,foc_quantity}', b->0->'quantity'), '{0,foc_reason}', '"SN567 guest of the house"') from pg_temp.back(tag, null, people) b $$;
create function pg_temp.stands_on(tag text, nm text) returns uuid language sql as $$ select upgrade_of from public.event_guests where id = pg_temp.guest(tag, nm) $$;
create function pg_temp.kept(tag text, opt text) returns jsonb language sql as
$$ select jsonb_agg(jsonb_build_object('kind', 'event_ticket', 'invoice_item_id', it.id, 'unit_price', it.unit_price, 'event_ticket_option_id', it.event_ticket_option_id, 'event_days', to_jsonb(it.event_days), 'quantity', it.quantity,
      'attendees', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('guest_id', g.id, 'name', g.name, 'phone', g.phone, 'customer_id', g.customer_id,
                      'days', (select jsonb_agg(d.day order by d.day) from public.event_guest_days d where d.guest_id = g.id))) order by g.line_position) from public.event_guests g where g.invoice_item_id = it.id and g.status = 'registered')))
     from public.invoice_items it where it.invoice_id = pg_temp.fx(tag) and it.event_ticket_option_id = pg_temp.fx(opt) $$;

-- The invoice's ticket lines as the form sends them back: everyone who is on them, also while the invoice is cancelled.
create function pg_temp.back_all(tag text) returns jsonb language sql as $$
  select jsonb_agg(jsonb_build_object('kind', 'event_ticket', 'invoice_item_id', it.id, 'unit_price', it.unit_price, 'event_ticket_option_id', it.event_ticket_option_id, 'event_days', to_jsonb(it.event_days), 'quantity', it.quantity,
      'attendees', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('guest_id', g.id, 'name', g.name, 'phone', g.phone, 'customer_id', g.customer_id, 'upgrade_of', g.upgrade_of,
                      'days', (select jsonb_agg(d.day order by d.day) from public.event_guest_days d where d.guest_id = g.id))) order by g.line_position) from public.event_guests g
                    where g.invoice_item_id = it.id and (g.status = 'registered' or g.cancelled_reason in ('Invoice cancelled or refunded', 'Ticket refunded') or g.cancelled_reason like 'Upgraded to VIP%')))
      || case when it.foc_quantity > 0 then jsonb_build_object('foc_quantity', it.foc_quantity, 'foc_reason', it.foc_reason) else '{}' end order by it.id)
    from public.invoice_items it where it.invoice_id = pg_temp.fx(tag) and it.line_kind = 'event_ticket' $$;
-- Something else on an invoice corrected, its people as they are (or the items given).
create function pg_temp.note(key text, tag text, items jsonb default null) returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.correct_invoice(%L, %L::jsonb, %L::jsonb, %L, %L)', pg_temp.fx(tag), coalesce(items, pg_temp.back_all(tag)), jsonb_build_object('notes', 'SN567 by ' || key || ' ' || clock_timestamp()), 'SN567 a note', gen_random_uuid())) $$;
create function pg_temp.with_name(tag text, k int, nm text) returns jsonb language sql as $$ select jsonb_set(pg_temp.back_all(tag), array['0', 'attendees', k::text, 'name'], to_jsonb(nm)) $$;
-- The guest list of the seminar: who is on it, by what, since when it says so; and what the log has of people moved to VIP and back.
create function pg_temp.guest_list() returns text language sql as $$
  select md5(string_agg(concat_ws('/', g.id, g.name, g.phone, g.customer_id, g.status, g.cancelled_reason, g.cancelled_at, g.upgrade_of, g.notes,
      (select string_agg(d.day || coalesce('*' || d.attended_at, ''), ',' order by d.day) from public.event_guest_days d where d.guest_id = g.id)), '|' order by g.id)) from public.event_guests g where g.event_id = pg_temp.fx('ev') $$;
create function pg_temp.moves() returns bigint language sql as $$ select count(*) from public.audit_logs where action in ('event_guest_upgraded', 'event_guest_upgrade_ended') $$;
create function pg_temp.said(v jsonb, m text) returns boolean language plpgsql as $$ begin if coalesce(v->>'msg', '') !~ m then raise notice '   it said: %', v; return false; end if; return true; end $$;
create function pg_temp.done(v jsonb) returns boolean language plpgsql as $$ begin if not pg_temp.ok(v) then raise notice '   it said: %', v; return false; end if; return true; end $$;

-- ═════ A The VIP ticket of someone who came in free ═════
-- Ann and Ben came in free; an Owner sold them VIP at the other store, with Cy, who has no Standard ticket, on the same line.
select pg_temp.check(jsonb_typeof(pg_temp.free('staff', 'a_free', jsonb_build_array(pg_temp.person('Ann Vlimit', 10, null, null, array[1]), pg_temp.person('Ben Vlimit', 10, null, null, array[2])))) = 'string' and pg_temp.done(pg_temp.confirm('staff', 'a_free')), 'A0 two people let in free');
select pg_temp.check(jsonb_typeof(pg_temp.sell_shop('owner', 'a_vip', 'vip', jsonb_build_array(pg_temp.person('Ben Vlimit', 10), pg_temp.person('Ann Vlimit', 10), pg_temp.person('Cy Vlimit', 12)))) = 'string' and pg_temp.done(pg_temp.pay('counter', 'a_vip'))
    and pg_temp.money('a_vip') = 'paid/282.00/282.00' and pg_temp.listed('Ann Vlimit') = 1 and pg_temp.stands_on('a_vip', 'Ann Vlimit') = pg_temp.guest('a_free', 'Ann Vlimit') and pg_temp.stands_on('a_vip', 'Ben Vlimit') = pg_temp.guest('a_free', 'Ben Vlimit')
    and pg_temp.stands_on('a_vip', 'Cy Vlimit') is null, 'A0 VIP for them, and for someone new, on one line at the other store');
select pg_temp.put('w', pg_temp.whole());
select pg_temp.check(pg_temp.denied(pg_temp.correct(k, 'a_vip', case w when 'another name' then pg_temp.with_name('a_vip', 1, 'Dee Vlimit') when 'the name put right' then pg_temp.with_name('a_vip', 1, 'Anna Vlimit')
      when 'another phone' then jsonb_set(pg_temp.back_all('a_vip'), '{0,attendees,1,phone}', to_jsonb(pg_temp.ph(13))) when 'no phone' then pg_temp.back_all('a_vip') #- '{0,attendees,1,phone}'
      else jsonb_set(pg_temp.back_all('a_vip'), '{0,attendees,1,customer_id}', to_jsonb(pg_temp.fx('ana'))) end)), 'A1 refused to ' || k || ', in the words of an upgrade: ' || w)
  from unnest(array['counter', 'elsewhere']) k, unnest(array['another name', 'the name put right', 'another phone', 'no phone', 'another customer']) w;
select pg_temp.check(pg_temp.whole() = pg_temp.tx('w'), 'A1 and nothing was saved by any of it');
select pg_temp.put('l', pg_temp.guest_list());
select pg_temp.check(pg_temp.done(pg_temp.note(k, 'a_vip')) and pg_temp.val(format('select notes from public.invoices where id = %L', pg_temp.fx('a_vip'))) like 'SN567 by ' || k || ' %' and pg_temp.guest_list() = pg_temp.tx('l'), 'A2 something else on that invoice is corrected by ' || k || ' as before, and the guest list stays') from unnest(array['counter', 'elsewhere']) k;
select pg_temp.check(pg_temp.done(pg_temp.correct('counter', 'a_vip', pg_temp.with_name('a_vip', 2, 'Cyril Vlimit'))) and pg_temp.listed('Cyril Vlimit') = 1, 'A2 and so is the name of the one who had no Standard ticket');
select pg_temp.check(pg_temp.done(pg_temp.correct(k, 'a_vip', pg_temp.with_name('a_vip', 1, nm))) and pg_temp.listed(nm) = 1 and pg_temp.stands_on('a_vip', nm) = pg_temp.guest('a_free', 'Ann Vlimit'), 'A3 staff with access put hers right: ' || k) from (values ('both', 'Anna Vlimit'), ('owner', 'Annie Vlimit')) v(k, nm);
select pg_temp.check(pg_temp.done(pg_temp.correct('counter', 'a_vip', jsonb_set(pg_temp.back_all('a_vip') #- '{0,attendees,1}', '{0,quantity}', '2'))) and pg_temp.listed('Annie Vlimit') = 1 and pg_temp.g(pg_temp.guest('a_free', 'Annie Vlimit')) = 'registered 1'
    and pg_temp.g(pg_temp.guest('a_free', 'Ben Vlimit')) like 'cancelled (Upgraded to VIP)%', 'A4 the counter there may still take her off the VIP ticket: the free guest she was, under the name she has by now');
select pg_temp.check(pg_temp.said(pg_temp.correct('counter', 'a_vip', pg_temp.back('a_vip', null, pg_temp.back('a_vip')->0->'attendees' || jsonb_build_array(pg_temp.person('Annie Vlimit', 10)))), '^Annie Vlimit is on the guest list already, by a free \(FOC\) Standard ticket \(.+\)\. Staff with access to this event sell them VIP: ask one of them\.$'), 'A4 but not put her on again');
select pg_temp.check(pg_temp.done(pg_temp.correct('counter', 'a_vip', pg_temp.back('a_vip', null, pg_temp.back('a_vip')->0->'attendees' || jsonb_build_array(pg_temp.person('Dan Vlimit', 14))))) and pg_temp.listed('Dan Vlimit') = 1 and pg_temp.stands_on('a_vip', 'Dan Vlimit') is null, 'A4 someone else in her place is an ordinary VIP');

-- ═════ B A cancelled or refunded VIP invoice, corrected ═════
select pg_temp.check(jsonb_typeof(pg_temp.free('staff', 'b_free', jsonb_build_array(pg_temp.person('Eva Vlimit', 20, null, null, array[1, 2])))) = 'string' and pg_temp.done(pg_temp.confirm('staff', 'b_free'))
    and jsonb_typeof(pg_temp.sell_shop('owner', 'b_vip', 'vip', jsonb_build_array(pg_temp.person('Eva Vlimit', 20)))) = 'string' and pg_temp.done(pg_temp.pay('counter', 'b_vip')) and pg_temp.done(pg_temp.check_in(pg_temp.guest('b_vip', 'Eva Vlimit'), 1)), 'B0 someone free, then VIP, and checked in');
select pg_temp.check(pg_temp.done(pg_temp.cancel_shop('b_vip')) and pg_temp.g(pg_temp.guest('b_free', 'Eva Vlimit')) = 'registered 1*,2' and pg_temp.listed('Eva Vlimit') = 1, 'B0 cancelled by that store: the free guest she was, with her check-in');
select pg_temp.put('l', pg_temp.guest_list()), pg_temp.put('m', pg_temp.moves()::text);
select pg_temp.check(pg_temp.done(pg_temp.note(k, 'b_vip')) and pg_temp.val(format('select notes from public.invoices where id = %L', pg_temp.fx('b_vip'))) like 'SN567 by ' || k || ' %', 'B1 the cancelled invoice is corrected by ' || k) from unnest(array['elsewhere', 'owner']) k;
select pg_temp.check(pg_temp.guest_list() = pg_temp.tx('l') and pg_temp.moves()::text = pg_temp.tx('m') and pg_temp.money('b_vip') like 'cancelled/%', 'B1 nobody on the guest list moved, and the log has no move to VIP and back');
select pg_temp.check(pg_temp.denied(pg_temp.correct('elsewhere', 'b_vip', pg_temp.with_name('b_vip', 0, 'Eve Vlimit'))) and pg_temp.guest_list() = pg_temp.tx('l'), 'B2 another name on it is still for staff with access');
select pg_temp.check(pg_temp.done(pg_temp.correct('owner', 'b_vip', pg_temp.with_name('b_vip', 0, 'Evelyn Vlimit'))) and pg_temp.g(pg_temp.guest('b_vip', 'Evelyn Vlimit')) = 'cancelled (Invoice cancelled or refunded) 1*,2,3' and pg_temp.listed('Eva Vlimit') = 1 and pg_temp.listed('Evelyn Vlimit') = 0
    and pg_temp.moves()::text = pg_temp.tx('m'), 'B2 put on by an Owner it is the cancelled ticket''s alone: the free guest keeps her own');
select pg_temp.check(pg_temp.done(pg_temp.reopen('owner', 'b_vip')) and pg_temp.listed('Evelyn Vlimit') = 1 and pg_temp.listed('Eva Vlimit') = 0 and pg_temp.stands_on('b_vip', 'Evelyn Vlimit') = pg_temp.guest('b_free', 'Eva Vlimit'), 'B3 reopened, she is VIP again, once');
select pg_temp.check(pg_temp.done(pg_temp.pay('counter', 'b_vip')) and pg_temp.done(pg_temp.cancel_shop('b_vip')) and pg_temp.listed('Evelyn Vlimit') = 1 and pg_temp.g(pg_temp.guest('b_free', 'Evelyn Vlimit')) = 'registered 1*,2', 'B3 and cancelled again, the free guest she was');

-- An S$84 upgrade's cancelled invoice is as it was: 561 had it so.
select pg_temp.check(pg_temp.sold('b_std', 'std', jsonb_build_array(pg_temp.person('Fay Vlimit', 21, null, null, array[2]))) and pg_temp.sold('b_up', 'up', jsonb_build_array(pg_temp.up_of('Fay Vlimit', 21, 'b_std'))) and pg_temp.done(pg_temp.cancel('manager', 'b_up'))
    and pg_temp.g(pg_temp.guest('b_std', 'Fay Vlimit')) = 'registered 2', 'B4 an upgrade sold, and cancelled');
select pg_temp.put('l', pg_temp.guest_list()), pg_temp.put('m', pg_temp.moves()::text);
select pg_temp.check(pg_temp.done(pg_temp.note('manager', 'b_up')) and pg_temp.guest_list() = pg_temp.tx('l') and pg_temp.moves()::text = pg_temp.tx('m'), 'B4 its invoice corrected: nobody moves');

-- Refunded: one of two VIP lines on an invoice paid back in full, then something else on that invoice corrected.
select pg_temp.check(jsonb_typeof(pg_temp.free('staff', 'b_free2', jsonb_build_array(pg_temp.person('Gil Vlimit', 22, null, null, array[3])))) = 'string' and pg_temp.done(pg_temp.confirm('staff', 'b_free2'))
    and jsonb_typeof(pg_temp.sell('staff', 'b_two', 'vip', jsonb_build_array(pg_temp.person('Gil Vlimit', 22)), null, '{}', '{}', jsonb_build_array(pg_temp.line('other_vip', jsonb_build_array(pg_temp.person('Hub Vlimit', 23)))))) = 'string' and pg_temp.done(pg_temp.pay('staff', 'b_two')), 'B5 VIP after a free ticket, beside another event''s ticket');
select pg_temp.putx('b_line', (select id from public.invoice_items where invoice_id = pg_temp.fx('b_two') and event_ticket_option_id = pg_temp.fx('vip')));
select pg_temp.check(pg_temp.done(pg_temp.cancel('manager', 'b_two', 'refund_partial', jsonb_build_array(jsonb_build_object('invoice_item_id', pg_temp.fx('b_line'), 'quantity', 1, 'amount', 94)))) and pg_temp.g(pg_temp.guest('b_free2', 'Gil Vlimit')) = 'registered 3'
    and pg_temp.g(pg_temp.guest('b_two', 'Gil Vlimit')) like 'cancelled (Ticket refunded)%', 'B5 the VIP ticket paid back: the free guest he was');
select pg_temp.put('l', pg_temp.guest_list()), pg_temp.put('m', pg_temp.moves()::text);
do $$ declare v jsonb := pg_temp.note('owner', 'b_two'); begin raise notice 'B5 a part-refunded invoice corrected: %', v; perform pg_temp.put('b5', v::text); end $$;
select pg_temp.check(pg_temp.guest_list() = pg_temp.tx('l') and pg_temp.moves()::text = pg_temp.tx('m'), 'B5 and corrected since, whatever it answers, nobody moves');
-- One of two people's VIP price paid back, on one line: both are VIP until one is taken off it. Corrected since, they do not go off the list and on again.
select pg_temp.check(jsonb_typeof(pg_temp.free('staff', 'b_free3', jsonb_build_array(pg_temp.person('Ira Vlimit', 29, null, null, array[2]), pg_temp.person('Una Vlimit', 29, null, null, array[3])))) = 'string' and pg_temp.done(pg_temp.confirm('staff', 'b_free3'))
    and jsonb_typeof(pg_temp.sell('staff', 'b_part', 'vip', jsonb_build_array(pg_temp.person('Una Vlimit', 29), pg_temp.person('Ira Vlimit', 29)))) = 'string' and pg_temp.done(pg_temp.pay('staff', 'b_part')), 'B7 two people free, then VIP on one line');
select pg_temp.putx('b_line', (select id from public.invoice_items where invoice_id = pg_temp.fx('b_part')));
select pg_temp.check(pg_temp.done(pg_temp.cancel('manager', 'b_part', 'refund_partial', jsonb_build_array(jsonb_build_object('invoice_item_id', pg_temp.fx('b_line'), 'quantity', 1, 'amount', 94)))) and pg_temp.stands_on('b_part', 'Ira Vlimit') = pg_temp.guest('b_free3', 'Ira Vlimit')
    and pg_temp.g(pg_temp.guest('b_part', 'Ira Vlimit')) = 'registered 1,2,3' and pg_temp.g(pg_temp.guest('b_part', 'Una Vlimit')) = 'registered 1,2,3', 'B7 one price of the two paid back: both are VIP still');
select pg_temp.put('l', pg_temp.guest_list()), pg_temp.put('m', pg_temp.moves()::text);
select pg_temp.check(pg_temp.done(pg_temp.note('owner', 'b_part')) and pg_temp.guest_list() = pg_temp.tx('l') and pg_temp.moves()::text = pg_temp.tx('m'), 'B7 its invoice corrected: nobody moves, and the log has no move either');

-- The cancelled VIP ticket of someone who came in free is made another event's (one of the other store), and that invoice reopened.
do $$ declare e uuid; begin
  perform set_config('request.jwt.claim.sub', pg_temp.fx('owner')::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  e := public.event_save(jsonb_build_object('name', 'SN567 Far ' || pg_temp.tx('sfx'), 'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(20))), 'store_ids', jsonb_build_array(pg_temp.fx('shop')),
    'options', jsonb_build_array(jsonb_build_object('name', '1 Day', 'days_count', 1, 'price', 94))));
  insert into fx values ('far', e); insert into fx select 'far_vip', id from public.event_ticket_options where event_id = e;
end $$;
create function pg_temp.made(tag text, opt text) returns jsonb language sql as
$$ select jsonb_set(jsonb_set(pg_temp.back_all(tag) #- '{0,unit_price}', '{0,event_ticket_option_id}', to_jsonb(pg_temp.fx(opt))), '{0,event_days}', pg_temp.days_of(opt)) $$;
select pg_temp.check(jsonb_typeof(pg_temp.free('staff', 'b_free3', jsonb_build_array(pg_temp.person('Rae Vlimit', 24, null, null, array[2])))) = 'string' and pg_temp.done(pg_temp.confirm('staff', 'b_free3'))
    and jsonb_typeof(pg_temp.sell_shop('owner', 'b_far', 'vip', jsonb_build_array(pg_temp.person('Rae Vlimit', 24)))) = 'string' and pg_temp.done(pg_temp.pay('counter', 'b_far')) and pg_temp.done(pg_temp.cancel_shop('b_far')) and pg_temp.listed('Rae Vlimit') = 1, 'B6 someone free, then VIP, cancelled by the other store');
select pg_temp.put('l', pg_temp.guest_list()), pg_temp.put('m', pg_temp.moves()::text);
select pg_temp.check(pg_temp.denied(pg_temp.correct('elsewhere', 'b_far', jsonb_set(pg_temp.made('b_far', 'far_vip'), '{0,attendees,0,name}', '"Ray Vlimit"'))), 'B6 made that store''s own event''s ticket, another name on it is still for staff with access to this one');
select pg_temp.check(pg_temp.done(pg_temp.correct('elsewhere', 'b_far', pg_temp.made('b_far', 'far_vip'))) and pg_temp.listed('Rae Vlimit') = 1 and pg_temp.listed('Rae Vlimit', 'far') = 0 and pg_temp.moves()::text = pg_temp.tx('m'), 'B6 under their own name it is made so');
select pg_temp.check(pg_temp.done(pg_temp.reopen('elsewhere', 'b_far')) and pg_temp.listed('Rae Vlimit', 'far') = 1 and pg_temp.stands_on('b_far', 'Rae Vlimit') is null and pg_temp.g(pg_temp.guest('b_free3', 'Rae Vlimit')) = 'registered 2' and pg_temp.moves()::text = pg_temp.tx('m'),
  'B6 reopened, they are on that event''s list, and their free entry here stays');

-- ═════ C An S$84 upgrade whose Standard ticket is gone ═════
-- Ida and Jo paid S$10 each, on a line of their own; both upgraded on one invoice. Ida is taken off it, and her S$10 ticket off its invoice.
select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 'c_std', 'std', jsonb_build_array(pg_temp.person('Ida Vlimit', 30, null, null, array[1])), null, '{}', '{}', jsonb_build_array(pg_temp.line('std', jsonb_build_array(pg_temp.person('Jo Vlimit', 31, null, null, array[2])))))) = 'string'
    and pg_temp.done(pg_temp.pay('staff', 'c_std')) and pg_temp.sold('c_up', 'up', jsonb_build_array(pg_temp.up_of('Ida Vlimit', 30, 'c_std'), pg_temp.up_of('Jo Vlimit', 31, 'c_std'))) and pg_temp.money('c_up') = 'paid/168.00/168.00', 'C0 two Standard tickets, and the upgrade of both on one invoice');
select pg_temp.putx('ida', pg_temp.guest('c_up', 'Ida Vlimit')), pg_temp.putx('ida_std', pg_temp.guest('c_std', 'Ida Vlimit'));
select pg_temp.check(pg_temp.done(pg_temp.correct('manager', 'c_up', pg_temp.back('c_up', null, (select jsonb_agg(p) from jsonb_array_elements(pg_temp.back('c_up')->0->'attendees') p where p->>'name' = 'Jo Vlimit')))) and pg_temp.g(pg_temp.fx('ida_std')) = 'registered 1', 'C0 one of them taken off it: a Standard guest again');
select pg_temp.check(pg_temp.done(pg_temp.correct('manager', 'c_std', (select jsonb_agg(l) from jsonb_array_elements(pg_temp.back_all('c_std')) l where l->'attendees'->0->>'name' = 'Jo Vlimit'))) and pg_temp.g(pg_temp.fx('ida_std')) like 'cancelled (Ticket line removed from the invoice)%', 'C0 and her Standard ticket off its invoice');
create function pg_temp.ida_back() returns jsonb language sql as $$ select pg_temp.back('c_up', null, pg_temp.back('c_up')->0->'attendees' || jsonb_build_array(pg_temp.person('Ida Vlimit', 30, null, pg_temp.fx('ida')))) $$;
select pg_temp.check(pg_temp.said(pg_temp.correct('manager', 'c_up', pg_temp.ida_back()), '^Ida Vlimit''s Standard ticket \(.+\) is cancelled or refunded, so it cannot be upgraded\.$'), 'C1 put back on the upgrade, she is refused for what it is: her Standard ticket is gone, not "came in free"');
select pg_temp.check(pg_temp.g(pg_temp.fx('ida')) like 'cancelled (Taken off the ticket line)%' and pg_temp.listed('Ida Vlimit') = 0, 'C1 and is on no list');
-- The whole upgrade cancelled, and then the Standard ticket off its invoice: the cancelled one can still be corrected.
select pg_temp.check(pg_temp.sold('c_kim', 'std', jsonb_build_array(pg_temp.person('Kim Vlimit', 32, null, null, array[3]))) and pg_temp.sold('c_kim_up', 'up', jsonb_build_array(pg_temp.up_of('Kim Vlimit', 32, 'c_kim'))) and pg_temp.done(pg_temp.cancel('manager', 'c_kim_up'))
    and pg_temp.done(pg_temp.correct('manager', 'c_kim', jsonb_build_array(pg_temp.line('other_vip', jsonb_build_array(pg_temp.person('Kim Vlimit', 32)))))) and pg_temp.g(pg_temp.guest('c_kim', 'Kim Vlimit')) is not null and pg_temp.listed('Kim Vlimit') = 0, 'C2 an upgrade cancelled, and its Standard ticket made another event''s');
select pg_temp.put('l', pg_temp.guest_list()), pg_temp.put('m', pg_temp.moves()::text);
select pg_temp.check(pg_temp.done(pg_temp.note('manager', 'c_kim_up')) and pg_temp.guest_list() = pg_temp.tx('l') and pg_temp.moves()::text = pg_temp.tx('m'), 'C2 the cancelled upgrade''s invoice is corrected, and nobody moves');
select pg_temp.check(pg_temp.said(pg_temp.reopen('manager', 'c_kim_up'), '^Kim Vlimit''s Standard ticket \(.+\) is cancelled or refunded, so it cannot be upgraded\.$') and pg_temp.listed('Kim Vlimit') = 0, 'C2 and is not reopened without it');
-- Someone who did come in free, whose free ticket was taken off its invoice while they are VIP: their S$94 is not made S$84.
select pg_temp.check(jsonb_typeof(pg_temp.free('staff', 'c_free', jsonb_build_array(pg_temp.person('Lou Vlimit', 33)), null, jsonb_build_array(pg_temp.line('other_vip', jsonb_build_array(pg_temp.person('Max Vlimit', 34)))))) = 'string'
    and pg_temp.sold('c_lou', 'vip', jsonb_build_array(pg_temp.person('Lou Vlimit', 33))) and pg_temp.stands_on('c_lou', 'Lou Vlimit') = pg_temp.guest('c_free', 'Lou Vlimit')
    and pg_temp.done(pg_temp.correct('manager', 'c_free', (select jsonb_agg(l) from jsonb_array_elements(pg_temp.back_all('c_free')) l where l->'attendees'->0->>'name' = 'Max Vlimit'))) and pg_temp.val(format('select count(*) from public.invoice_items it join public.event_guests g on g.invoice_item_id = it.id where g.id = %L', pg_temp.guest('c_free', 'Lou Vlimit'))) = '0', 'C3 someone free, then VIP; the free ticket is taken off its invoice');
select pg_temp.put('w', pg_temp.whole());
select pg_temp.check(pg_temp.said(pg_temp.correct('owner', 'c_lou', pg_temp.back('c_lou', 'up') #- '{0,unit_price}'), '^Lou Vlimit came in free \(FOC\), so they pay the full VIP price\. Keep the VIP ticket on this line\.$') and pg_temp.whole() = pg_temp.tx('w'), 'C3 the VIP ticket is not made the S$84 upgrade: they came in free');

-- ═════ E Someone who signed up free on the website, and their VIP ticket ═════
create function pg_temp.entry_of(first text) returns uuid language sql as $$ select (pg_temp.person_of(first)).free_guest_id $$;
create function pg_temp.off(key text, first text) returns jsonb language sql as $$ select pg_temp.call(key, format('select public.event_set_guest_cancelled(%L, true, %L)', pg_temp.entry_of(first), 'SN567 cannot come')) $$;
create function pg_temp.restore(key text, first text) returns jsonb language sql as $$ select pg_temp.call(key, format('select public.event_set_guest_cancelled(%L, false, null)', pg_temp.entry_of(first))) $$;
create function pg_temp.web_invoice(tag text) returns uuid language sql as $$ select op.invoice_id from public.event_vip_order_people op where op.order_ref = (pg_temp.o(tag)).id $$;
select pg_temp.check(pg_temp.reg('live', f, 50 + n::int) @> '{"ok": true}' and pg_temp.listed(f || ' Vlimit') = 1, 'E0 signed up free on the website: ' || f) from unnest(array['Vi', 'Wes', 'Xan']) with ordinality u(f, n);
select pg_temp.check(pg_temp.checkout('e1', array['Vi']) @> '{"status": "ok"}' and pg_temp.paid('e1', array['Vi']) @> '{"status": "invoiced"}' and pg_temp.listed('Vi Vlimit') = 1 and pg_temp.g(pg_temp.entry_of('Vi')) like 'cancelled (Upgraded to VIP)%', 'E1 VIP paid online: one place, the VIP one');
select pg_temp.putx('e_vi', pg_temp.web_invoice('e1'));
select pg_temp.check(pg_temp.said(pg_temp.restore('staff', 'Vi'), '^Vi Vlimit is a VIP guest: their VIP record is on the list$') and pg_temp.listed('Vi Vlimit') = 1, 'E1 the free entry is not put back beside it, as before');
select pg_temp.check(pg_temp.done(pg_temp.cancel('manager', 'e_vi')) and pg_temp.g(pg_temp.entry_of('Vi')) like 'registered%' and pg_temp.done(pg_temp.off('staff', 'Vi')) and pg_temp.listed('Vi Vlimit') = 0
    and pg_temp.done(pg_temp.reopen('manager', 'e_vi')) and pg_temp.listed('Vi Vlimit') = 1 and pg_temp.g(pg_temp.entry_of('Vi')) like 'cancelled (SN567 cannot come)%', 'E2 their VIP invoice cancelled, taken off the list by staff, and the invoice reopened: VIP again');
select pg_temp.put('l', pg_temp.guest_list());
select pg_temp.check(pg_temp.said(pg_temp.restore('staff', 'Vi'), '^Vi Vlimit is a VIP guest: their VIP record is on the list$') and pg_temp.guest_list() = pg_temp.tx('l') and pg_temp.listed('Vi Vlimit') = 1, 'E2 nor is a free entry that staff took off the list');
select pg_temp.check(pg_temp.done(pg_temp.cancel('manager', 'e_vi')) and pg_temp.listed('Vi Vlimit') = 0, 'E2 the VIP invoice cancelled again: off the list, as staff wanted');
select pg_temp.check(pg_temp.done(pg_temp.restore('staff', 'Vi')) and pg_temp.listed('Vi Vlimit') = 1 and pg_temp.g(pg_temp.entry_of('Vi')) like 'registered%', 'E2 and put back then, with no VIP ticket');
select pg_temp.check(pg_temp.checkout('e3', array['Wes']) @> '{"status": "ok"}' and pg_temp.done(pg_temp.off('staff', 'Wes')) and pg_temp.paid('e3', array['Wes']) @> '{"status": "needs_review"}' and pg_temp.listed('Wes Vlimit') = 0, 'E3 taken off the list before their VIP payment came: it waits for a Manager');
select pg_temp.check(pg_temp.done(pg_temp.make('manager', 'e3')) and pg_temp.listed('Wes Vlimit') = 1, 'E3 who makes the invoice all the same: VIP');
select pg_temp.put('l', pg_temp.guest_list());
select pg_temp.check(pg_temp.said(pg_temp.restore(k, 'Wes'), '^Wes Vlimit is a VIP guest: their VIP record is on the list$') and pg_temp.guest_list() = pg_temp.tx('l') and pg_temp.listed('Wes Vlimit') = 1, 'E3 and the free entry is not put back beside it: ' || k) from unnest(array['staff', 'manager', 'owner']) k;
select pg_temp.check(pg_temp.done(pg_temp.off('staff', 'Xan')) and pg_temp.listed('Xan Vlimit') = 0 and pg_temp.done(pg_temp.restore('staff', 'Xan')) and pg_temp.listed('Xan Vlimit') = 1, 'E4 someone who is not VIP is taken off and put back as before');

-- While the website takes the S$10: whoever pays it there has a Standard ticket as their first entry, and it is said as before.
create function pg_temp.web_pays(tag text, first text, vip boolean, cents int) returns text language plpgsql as $$
declare v jsonb; t jsonb := pg_temp.toks(array[first]); x jsonb; begin
  x := jsonb_build_object('order_id', pg_temp.bid('VIP', tag), 'upgrade_tokens', case when vip then t else '[]' end, 'entry_tokens', case when vip then '[]' else t end, 'livemode', true,
    'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', 'sn567-payer@example.com', 'phone', null));
  v := pg_temp.web('live', 'vip_checkout', jsonb_build_object('order', x || jsonb_build_object('checkout_opened_at', now())));
  if v->>'status' <> 'ok' then return v->>'reason'; end if;
  v := pg_temp.web('live', 'vip_paid', jsonb_build_object('payment', x || jsonb_build_object('provider', 'hitpay', 'payment_request_id', pg_temp.uid('r' || tag || pg_temp.tx('sfx')), 'payment_id', pg_temp.uid('p' || tag || pg_temp.tx('sfx')),
    'amount_cents', cents, 'currency', 'SGD', 'paid_at', now())));
  return v->>'status'; end $$;
create function pg_temp.fee_there(yes boolean) returns boolean language sql as $$ select pg_temp.done(pg_temp.call('owner', format('select public.event_entry_save(%L, true, 10, %L)', pg_temp.fx('ev'), yes))) $$;
create function pg_temp.forced(gid uuid) returns text language plpgsql as $$ begin update public.event_guests set status = 'registered', cancelled_reason = null, cancelled_at = null where id = gid; return 'put back'; exception when others then return sqlerrm; end $$;
select pg_temp.check(pg_temp.fee_there(true), 'E5 the website takes the S$10');
do $$ declare f text; v jsonb; n int := 0; begin foreach f in array array['Yas', 'Zed'] loop n := n + 1;
  v := pg_temp.web('live', 'register', jsonb_build_object('registration', jsonb_build_object('registration_id', pg_temp.bid('REG', 'live' || f), 'submitted_at', now(), 'referral_code', null, 'entry_price_cents', 1000, 'people', jsonb_build_array(jsonb_build_object(
    'position', 1, 'first_name', f, 'last_name', 'Vlimit', 'phone', pg_temp.ph(53 + n), 'email', 'sn567-' || lower(f) || '@example.com', 'days', jsonb_build_array(pg_temp.d(14)), 'vip', false)))));
  perform pg_temp.put('t:' || f, v->'people'->0->>'upgrade_token'); end loop; end $$;
select pg_temp.check(pg_temp.web_pays('e5' || f, f, false, 1000) = 'invoiced' and pg_temp.listed(f || ' Vlimit') = 1 and pg_temp.putx('e_' || f, pg_temp.web_invoice('e5' || f)) is not null and pg_temp.entry_of(f) = pg_temp.guest('e_' || f, f || ' Vlimit'), 'E5 signed up and paid it there: a Standard guest: ' || f) from unnest(array['Yas', 'Zed']) f;
select pg_temp.check(pg_temp.web_pays('e6', 'Yas', true, 8400) = 'invoiced' and pg_temp.listed('Yas Vlimit') = 1 and pg_temp.g(pg_temp.entry_of('Yas')) like 'cancelled (Upgraded to VIP)%', 'E5 one of them pays the other S$84 there: VIP, on that ticket');
select pg_temp.check(pg_temp.forced(pg_temp.entry_of('Yas')) = 'Yas Vlimit is a VIP guest: their VIP record is on the list' and pg_temp.listed('Yas Vlimit') = 1, 'E5 the Standard ticket is not put on the list beside it by whatever means');
select pg_temp.check(pg_temp.done(pg_temp.cancel('manager', 'e_Zed')) and pg_temp.listed('Zed Vlimit') = 0 and pg_temp.web_pays('e7', 'Zed', true, 9400) = 'invoiced' and pg_temp.listed('Zed Vlimit') = 1, 'E6 the other is paid back, and then buys VIP there');
select pg_temp.check(pg_temp.said(pg_temp.reopen('manager', 'e_Zed'), '^Zed Vlimit already has a newer VIP record \(INV-.+\)\. Cancel or refund it before reopening this invoice\.$') and pg_temp.listed('Zed Vlimit') = 1, 'E6 the S$10 invoice is not reopened beside it, in the words it had');
select pg_temp.check(pg_temp.fee_there(false), 'E6 and the website lets people sign up free again');

-- ═════ D Every other event's tickets ═════
select pg_temp.check(pg_temp.sold('d_one', 'other_vip', jsonb_build_array(pg_temp.person('Ned Vlimit', 40), pg_temp.person('Oz Vlimit', 41))) and pg_temp.done(pg_temp.cancel('manager', 'd_one')) and pg_temp.listed('Ned Vlimit', 'other') = 0, 'D1 another event''s ticket for two, cancelled');
select pg_temp.putx('ned', pg_temp.guest('d_one', 'Ned Vlimit')), pg_temp.put('at', (select cancelled_at::text from public.event_guests where id = pg_temp.guest('d_one', 'Ned Vlimit')));
select pg_temp.check(pg_temp.done(pg_temp.correct('manager', 'd_one', pg_temp.with_name('d_one', 0, 'Ed Vlimit'))) and pg_temp.val(format('select g.name || ''/'' || g.status || ''/'' || g.cancelled_reason || ''/'' || (g.cancelled_at::text = %L) from public.event_guests g where g.id = %L', pg_temp.tx('at'), pg_temp.fx('ned'))) = 'Ed Vlimit/cancelled/Invoice cancelled or refunded/true',
  'D1 a name put right on it: the person stays off the list, since when they were cancelled');
select pg_temp.check(pg_temp.done(pg_temp.correct('manager', 'd_one', jsonb_set(jsonb_set(pg_temp.back_all('d_one'), '{0,attendees}', jsonb_build_array(pg_temp.back_all('d_one')->0->'attendees'->0, pg_temp.person('Pip Vlimit', 42))), '{0,quantity}', '2')))
    and pg_temp.listed('Ed Vlimit', 'other') + pg_temp.listed('Oz Vlimit', 'other') + pg_temp.listed('Pip Vlimit', 'other') = 0 and pg_temp.g(pg_temp.guest('d_one', 'Oz Vlimit')) like 'cancelled (Taken off the ticket line)%', 'D1 one person in place of another on it: nobody is on the list');
select pg_temp.check(pg_temp.done(pg_temp.reopen('manager', 'd_one')) and pg_temp.listed('Ed Vlimit', 'other') = 1 and pg_temp.listed('Pip Vlimit', 'other') = 1 and pg_temp.listed('Oz Vlimit', 'other') = 0, 'D1 reopened, the two it has now are on it');
select pg_temp.check(pg_temp.done(pg_temp.correct('manager', 'd_one', pg_temp.with_name('d_one', 0, 'Eddie Vlimit'))) and pg_temp.listed('Eddie Vlimit', 'other') = 1, 'D2 and corrected as any: a name put right');
select pg_temp.check(pg_temp.sold('d_plain', 'vip', jsonb_build_array(pg_temp.person('Quin Vlimit', 43))) and pg_temp.done(pg_temp.cancel('manager', 'd_plain')) and pg_temp.done(pg_temp.correct('manager', 'd_plain', pg_temp.with_name('d_plain', 0, 'Quinn Vlimit'))) and pg_temp.listed('Quinn Vlimit') = 0
    and pg_temp.done(pg_temp.reopen('manager', 'd_plain')) and pg_temp.listed('Quinn Vlimit') = 1, 'D2 an ordinary VIP ticket cancelled, a name put right, and reopened');

select pg_temp.check(not has_function_privilege(r, 'public.event_hold_standard_tickets(uuid,uuid[])', 'execute'), 'D3 what 567 adds is closed to ' || r) from unnest(array['anon', 'authenticated']) r;
select pg_temp.check((select (select count(*) from public.affiliate_whatsapp_outbox) || '/' || (select count(*) from public.auth_email_deliveries) || '/' || (select count(*) from public.affiliate_email_codes) || '/' || (select count(*) from net.http_request_queue)) = pg_temp.tx('messages'), 'D3 no message was sent to anyone');
select pg_temp.check(not exists (select 1 from public.event_guests v join public.event_guests s on s.id = v.upgrade_of where v.event_id = pg_temp.fx('ev') and v.status = 'registered' and s.status = 'registered')
    and not exists (select 1 from public.event_guests g join public.invoices i on i.id = g.invoice_id where g.event_id in (pg_temp.fx('ev'), pg_temp.fx('other')) and i.status in ('cancelled', 'refunded') and g.status = 'registered')
    and not exists (select 1 from public.event_registration_people p join public.event_guests f on f.id = p.free_guest_id join public.event_guests v on v.id = p.vip_guest_id where p.event_id = pg_temp.fx('ev') and f.id <> v.id and f.status = 'registered' and v.status = 'registered'),
  'D4 at the end nobody is on the list twice, or by a cancelled invoice');

\o
select case when count(*) = 0 then 'ALL PASSED' else 'FAILED: ' || string_agg(msg, ' ;; ' order by n) end as standard_notes_567 from failed;
do $$ begin if exists (select 1 from failed) then raise exception '% check(s) failed', (select count(*) from failed); end if; end $$;
