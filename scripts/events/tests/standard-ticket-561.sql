-- 561: an event with paid entry: the Standard ticket (S$10, once per person, any or all days) and its upgrade to VIP (S$84).
--   A what 561 set up for January, who reads it, and what is closed to everyone
--   B selling a Standard ticket: one price for everyone, each person's own days, never VIP
--   C nobody twice: the same person on another invoice or the same one, someone VIP, someone free on the website; and what
--     stays possible (a family on one phone, two VIP tickets as before)
--   D the days changed, on the Guests page and on the invoice, with nothing more to pay; no free guest added there
--   E the upgrade: only a paid Standard ticket, S$84, once; check-ins, notes, answers and the gift come along
--   F VIP full: no upgrade, Standard still sells
--   G cancelled and refunded, in the right order; reopened; part refunds; names put right
--   H the website as it is: free sign-ups and VIP go on; someone with a ticket gets no second place and no VIP charge
--   I the tickets on the event's page: prices that fit together, a page opened before 561, customers merged
--   J every other event as before; no message sent
--   K rarer ways in: the VIP voucher on the upgrade's invoice, discount vouchers, a ticket changed to another event's, VIP by email link or transfer
--   L commission: S$10 and S$84 earn what one S$94 ticket earns, and a refund takes back its own; payments that fail
--   M only staff with access to the event upgrade; N a paid Standard ticket made VIP on its own invoice is an upgrade too
--   P let in free: FOC on the Standard ticket, and the full S$94 for VIP after it
-- Each statement is its own transaction, as each press in the app is. The same moment twice is standard-ticket-race-561.sh.
-- It COMMITS what it makes (every person invented, ACMA's fictional +61 2 5550 phones): throwaway copy only, with 561 in.
--   psql -X -v throwaway=1 -f scripts/events/tests/standard-ticket-561.sql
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
$$ select pg_temp.call(key, format('select public.correct_invoice(%L, %L::jsonb, %L::jsonb, %L, %L)', pg_temp.fx(tag), items, '{}', 'ST561 correction', gen_random_uuid())) $$;
-- Cancel or refund as the app does it: staff ask, an Owner or Manager allows it, and any money is recorded as paid back.
create function pg_temp.cancel(key text, tag text, act text default 'cancel', lines jsonb default '[]') returns jsonb language plpgsql as
$$declare r jsonb; begin
  r := pg_temp.call('staff', format('select public.request_invoice_action_v2(%L, %L, %L::jsonb, %L, null, %L)', pg_temp.fx(tag), act, lines, 'ST561 cancel', gen_random_uuid()));
  if r ? 'err' then return r; end if;
  return pg_temp.call(key, format('select public.resolve_invoice_action_v2(%L, true, %L, %L, %L::jsonb, null, %L)', r->>'request_id', 'ST561 cancelled', r->'plan'->>'plan_hash', '[]',
    (select paid_amount > 0 from public.invoices where id = pg_temp.fx(tag))));
end$$;
create function pg_temp.plan_block(tag text, act text default 'cancel', lines jsonb default '[]') returns text language plpgsql as
$$declare v jsonb; begin
  perform set_config('request.jwt.claim.sub', pg_temp.fx('owner')::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  v := public.invoice_action_plan(pg_temp.fx(tag), act, lines);
  return (select string_agg((b->>'code') || ': ' || (b->>'message'), ' | ') from jsonb_array_elements(v->'blockers') b);
end$$;
create function pg_temp.reopen(key text, tag text) returns jsonb language sql as
$$ select pg_temp.call(key, format('select to_jsonb(public.reopen_invoice(%L, %L, %L))', pg_temp.fx(tag), 'ST561 reopen', gen_random_uuid())) $$;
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
      'phone', pg_temp.ph(ph), 'email', 'st561-' || lower(first) || '-' || lower(pg_temp.tx('sfx')) || '@example.com', 'days', jsonb_build_array(pg_temp.d(14)), 'vip', false)))));
  perform pg_temp.put('t:' || first, v->'people'->0->>'upgrade_token');
  return v;
end$$;
create function pg_temp.person_of(first text) returns public.event_registration_people language sql as
$$ select * from public.event_registration_people where upgrade_token = pg_temp.tx('t:' || first) $$;
create function pg_temp.toks(firsts text[]) returns jsonb language sql as $$ select jsonb_agg(pg_temp.tx('t:' || f) order by n) from unnest(firsts) with ordinality u(f, n) $$;
create function pg_temp.checkout(tag text, firsts text[], key text default 'live', ago interval default '0') returns jsonb language sql as
$$ select pg_temp.web(key, 'vip_checkout', jsonb_build_object('order', jsonb_build_object('order_id', pg_temp.bid('VIP', tag), 'upgrade_tokens', pg_temp.toks(firsts),
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', 'st561-payer@example.com', 'phone', null), 'livemode', key = 'live', 'checkout_opened_at', now() - ago))) $$;
create function pg_temp.uid(s text) returns text language sql as
$$ select substr(md5(s), 1, 8) || '-' || substr(md5(s), 9, 4) || '-4' || substr(md5(s), 14, 3) || '-a' || substr(md5(s), 18, 3) || '-' || substr(md5(s), 21, 12) $$;
create function pg_temp.paid(tag text, firsts text[], key text default 'live') returns jsonb language sql as
$$ select pg_temp.web(key, 'vip_paid', jsonb_build_object('payment', jsonb_build_object('order_id', pg_temp.bid('VIP', tag), 'provider', 'hitpay',
     'payment_request_id', pg_temp.uid('r' || tag || pg_temp.tx('sfx')), 'payment_id', pg_temp.uid('p' || tag || pg_temp.tx('sfx')), 'amount_cents', 9400 * cardinality(firsts),
     'currency', 'SGD', 'livemode', key = 'live', 'paid_at', now(), 'upgrade_tokens', pg_temp.toks(firsts),
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', 'st561-payer@example.com', 'phone', null)))) $$;
create function pg_temp.transfer(tag text, firsts text[]) returns jsonb language sql as
$$ select pg_temp.web('live', 'vip_transfer', jsonb_build_object('order', jsonb_build_object('order_id', pg_temp.bid('VIP', tag), 'upgrade_tokens', pg_temp.toks(firsts),
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', 'st561-payer@example.com', 'phone', pg_temp.ph(8000 + length(tag))), 'method', 'paynow', 'reference', 'REF ' || tag,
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
  if to_regclass('public.event_paid_entry') is null then raise exception '561 is not in on this database'; end if;
  insert into tx values ('sfx', sfx), ('phbase', (floor(random() * 1500))::int::text);
  foreach k in array array['owner', 'manager', 'admin', 'staff', 'stock', 'elsewhere', 'left', 'customer'] loop
    u := gen_random_uuid();
    insert into auth.users(id, email) values (u, 'st561-' || k || '-' || lower(sfx) || '@example.invalid');
    insert into fx values (k, u);
  end loop;
  insert into public.profiles(id, full_name, email, role, is_active)
  select f.v, 'ST561 ' || f.k, 'st561-' || f.k || '-' || lower(sfx) || '@example.invalid',
         case f.k when 'stock' then 'inventory_manager' when 'elsewhere' then 'manager' when 'left' then 'owner' else f.k end::public.user_role, f.k <> 'left' from fx f where f.k <> 'customer';
  insert into public.app_settings(id) values (true) on conflict (id) do nothing;
  perform set_config('request.jwt.claim.sub', pg_temp.fx('owner')::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  insert into public.stores(name, code, country_code) values ('ST561 Hall ' || sfx, 'ST561H' || sfx, 'SG') returning id into st;
  insert into public.stores(name, code, country_code) values ('ST561 Shop ' || sfx, 'ST561S' || sfx, 'SG') returning id into st2;
  insert into fx values ('store', st), ('shop', st2);
  insert into public.user_store_assignments(user_id, store_id) select pg_temp.fx(q), st from unnest(array['manager', 'staff', 'stock', 'left']) q union all select pg_temp.fx('elsewhere'), st2;
  insert into public.payment_methods(name, is_active) values ('ST561 Cash ' || sfx, true) returning id into x; insert into fx values ('cash', x);
  foreach n in array array['HitPay (online)', 'PayNow', 'Bank Transfer'] loop
    x := null;
    select id into x from public.payment_methods where lower(btrim(name)) = lower(n) and deleted_at is null order by created_at limit 1;
    if x is null then insert into public.payment_methods(name, is_active) values (n, true) returning id into x; else update public.payment_methods set is_active = true where id = x; end if;
    pm := pm || x;
  end loop;
  insert into public.customer_source_options(label, is_active, requires_details, sort_order) values ('ST561 ' || sfx, true, true, 9999) returning id into src;
  insert into public.vouchers(name, code, voucher_kind, qty_type, selling_price, is_active) values ('ST561 3-in-1 ' || sfx, 'ST5613IN1' || sfx, 'normal', 'unlimited', 216, true) returning id into v1;
  insert into public.voucher_store_prices(voucher_id, store_id, selling_price, available_at_store) values (v1, st, 216, true);
  insert into fx values ('three', v1);
  -- The seminar with the limit (three days, VIP covers all; one free day too), another seminar, and one with no website.
  e := public.event_save(jsonb_build_object('name', 'ST561 Winter ' || sfx, 'daily_start', '10:00', 'daily_end', '19:00',
    'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(14)), jsonb_build_object('day', pg_temp.d(15)), jsonb_build_object('day', pg_temp.d(16))), 'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', '3 Days', 'days_count', 3, 'price', 94), jsonb_build_object('name', 'Standard', 'days_count', 3, 'price', 10),
                                 jsonb_build_object('name', 'VIP upgrade', 'days_count', 3, 'price', 84))));
  insert into fx values ('ev', e);
  insert into fx select case name when '3 Days' then 'vip' when 'Standard' then 'std' else 'up' end, id from public.event_ticket_options where event_id = e;
  insert into public.products(name, sku, product_type) values ('ST561 Socks', 'ST561-S-' || sfx, 'own') returning id into x; insert into fx values ('socks', x);
  insert into public.store_inventory(store_id, product_id, current_qty) values (st, x, 5);
  perform public.event_web_settings_save(e, jsonb_build_object('code', 'ST561-' || sfx, 'mode', 'live', 'venue', null, 'store_id', st, 'acting_profile_id', pg_temp.fx('owner'),
    'vip_option_id', pg_temp.fx('vip'), 'vip_voucher_ids', jsonb_build_array(v1), 'gift_product_ids', jsonb_build_array(pg_temp.fx('socks')), 'hitpay_payment_method_id', pm[1],
    'paynow_payment_method_id', pm[2], 'bank_payment_method_id', pm[3], 'source_option_id', src, 'source_details', 'ST561 (website)', 'sync_url', null));
  insert into public.event_paid_entry(event_id, standard_option_id, upgrade_option_id) values (e, pg_temp.fx('std'), pg_temp.fx('up'));
  insert into tx values ('code', 'ST561-' || sfx);
  foreach k in array array['live', 'test'] loop
    r := public.event_web_key_create(e, k, 'ST561 ' || k);
    insert into tx values ('hash:' || k, encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
  end loop;
  e := public.event_save(jsonb_build_object('name', 'ST561 Autumn ' || sfx, 'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(0)), jsonb_build_object('day', pg_temp.d(1))), 'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', '2 Day', 'days_count', 2, 'price', 94))));
  insert into fx values ('other', e); insert into fx select 'other_vip', id from public.event_ticket_options where event_id = e;
  insert into public.customers(full_name, phone) values ('Vlimit Buyer', pg_temp.ph(1)) returning id into x; insert into fx values ('buyer', x);
  insert into public.customers(full_name, phone) values ('Ana Vlimit', pg_temp.ph(2)) returning id into x; insert into fx values ('ana', x);
  insert into public.customers(full_name, phone) values ('Ana Vlimit', pg_temp.ph(3)) returning id into x; insert into fx values ('ana_other', x);
  -- 526's and 555's website flows ask for no more here; the message tables as they are now:
  insert into tx values ('messages', (select (select count(*) from public.affiliate_whatsapp_outbox) || '/' || (select count(*) from public.auth_email_deliveries) || '/' || (select count(*) from public.affiliate_email_codes)
                                            || '/' || (select count(*) from net.http_request_queue)));
end $$;

-- ═════ A January, as 561 set it up ═════
select pg_temp.putx('jan', s.event_id), pg_temp.putx('jan_vip', s.vip_option_id) from public.event_web_settings s where s.code = 'JANUARY-JAN27';
select pg_temp.putx('jan_std', r.standard_option_id), pg_temp.putx('jan_up', r.upgrade_option_id) from public.event_paid_entry r where r.event_id = pg_temp.fx('jan');
select pg_temp.check((select string_agg(name || ' ' || days_count || ' ' || price || ' ' || is_active, ', ' order by sort_order) from public.event_ticket_options where id in (pg_temp.fx('jan_std'), pg_temp.fx('jan_up')))
    = 'Standard 3 10.00 true, VIP upgrade 3 84.00 true', 'A1 January has a Standard ticket at S$10 and a VIP upgrade at S$84, both for its three days');
select pg_temp.check((select string_agg(name || ' ' || days_count || ' ' || price || ' ' || is_active, ', ' order by sort_order) from public.event_ticket_options where event_id = pg_temp.fx('jan') and id not in (pg_temp.fx('jan_std'), pg_temp.fx('jan_up')))
    = '2 Days 2 94.00 false, 3 Days 3 94.00 true' and (select people_limit from public.event_vip_limits where event_id = pg_temp.fx('jan')) = 10, 'A1 its tickets from before are as they were, and its limit is 10 VIP people');
select pg_temp.check((select count(*) from public.event_paid_entry where event_id not in (pg_temp.fx('jan'), pg_temp.fx('ev'))) = 0
    and (select count(*) from public.audit_logs where record_id = pg_temp.fx('jan') and action = 'event_changed' and reason like 'Paid entry: the Standard ticket%') = 1, 'A1 no other event has paid entry, and the audit log says what was set up');
select pg_temp.check(pg_temp.entry(k) @> jsonb_build_object('paid_entry', true, 'standard_option_id', pg_temp.fx('std'), 'upgrade_option_id', pg_temp.fx('up'), 'vip_option_id', pg_temp.fx('vip'),
    'standard_price', 10, 'upgrade_price', 84, 'vip_price', 94, 'standard_on_sale', true), 'A2 whoever runs the event reads its tickets: ' || k) from unnest(array['owner', 'manager', 'admin', 'staff']) k;
select pg_temp.check(pg_temp.entry(k)->>'err' = '42501', 'A2 may not: ' || k) from unnest(array['stock', 'elsewhere', 'left', 'customer', 'anon']) k;
select pg_temp.check(pg_temp.entry('staff', 'other') @> '{"paid_entry": false}' and not pg_temp.entry('staff', 'other') ? 'standard_option_id', 'A2 an event without paid entry says so');  -- (564 says more)
select pg_temp.check(pg_temp.call(k, 'select to_jsonb(count(*)) from public.event_paid_entry')->>'err' = '42501'
    and pg_temp.call(k, format('with u as (delete from public.event_paid_entry where event_id = %L returning 1) select to_jsonb(count(*)) from u', pg_temp.fx('ev')))->>'err' = '42501'
    and pg_temp.call(k, format('select to_jsonb(public.event_ticket_held(%L, %L, %L, null))', pg_temp.fx('ev'), 'A', 'B'))->>'err' = '42501'
    and pg_temp.call(k, format('select to_jsonb(public.event_set_entry_days(%L, %L))', gen_random_uuid(), '[]'))->>'err' = '42501'
    and pg_temp.call(k, format('select to_jsonb(public.event_sync_entry_line(%L, %L))', gen_random_uuid(), '{}'))->>'err' = '42501', 'A3 the table and the server''s own functions are closed to ' || k)
  from unnest(array['owner', 'staff', 'customer', 'anon']) k;

-- ═════ B Selling a Standard ticket ═════
select pg_temp.check(pg_temp.sold('s_ana', 'std', jsonb_build_array(pg_temp.person('Ana Vlimit', 2, pg_temp.fx('ana'), null, array[1, 3])), pg_temp.fx('ana')) and pg_temp.money('s_ana') = 'paid/10.00/10.00', 'B1 a Standard ticket is S$10, paid on an invoice');
select pg_temp.check(pg_temp.g(pg_temp.guest('s_ana', 'Ana Vlimit')) = 'registered 1,3', 'B1 she comes on the two days she chose');
select pg_temp.check(pg_temp.sold('s_fam', 'std', jsonb_build_array(pg_temp.person('Fay Vlimit', 10, null, null, array[1]), pg_temp.person('Gus Vlimit', 10, null, null, array[2, 3]), pg_temp.person('Hal Vlimit', 10, null, null, array[1, 2, 3])))
    and pg_temp.money('s_fam') = 'paid/30.00/30.00' and pg_temp.g(pg_temp.guest('s_fam', 'Fay Vlimit')) = 'registered 1' and pg_temp.g(pg_temp.guest('s_fam', 'Gus Vlimit')) = 'registered 2,3'
    and pg_temp.g(pg_temp.guest('s_fam', 'Hal Vlimit')) = 'registered 1,2,3', 'B2 three people of a family on one phone: S$10 each, whatever days, each their own');
select pg_temp.check(pg_temp.n('ev') = '0/0/0' and pg_temp.places('staff', 'ev') @> '{"people": 0}', 'B3 a Standard ticket takes no VIP place');
select pg_temp.check(pg_temp.call('staff', format('select public.event_vip_gift_give(%L, %L, null, %L)', pg_temp.guest('s_ana', 'Ana Vlimit'), pg_temp.fx('socks'), gen_random_uuid()))->>'msg' = 'Ana Vlimit is not a VIP guest', 'B3 nor a VIP gift');
select pg_temp.check((select count(*) from public.invoice_items where invoice_id = pg_temp.fx('s_ana')) = 1 and (select public.event_vip_invoice_items(pg_temp.fx('s_ana'))) is not distinct from null, 'B3 nor a VIP voucher: one line on the invoice');
select pg_temp.check(pg_temp.sold('s_old', 'std', jsonb_build_array(pg_temp.person('Ola Vlimit', 11))) and pg_temp.g(pg_temp.guest('s_old', 'Ola Vlimit')) = 'registered 1,2,3', 'B4 sold from a page opened before 561 (no days said): every day');
select pg_temp.put('s', pg_temp.state());
select pg_temp.check(pg_temp.sell('staff', 'x', 'std', jsonb_build_array(pg_temp.person('No Days', 12, null, null, '{}')))->>'msg' = 'Choose the day(s) No Days is coming', 'B5 one day at least');
select pg_temp.check(pg_temp.sell('staff', 'x', 'std', jsonb_build_array(pg_temp.person('Off Days', 12, null, null, array[1, 9])))->>'msg' = 'A chosen day is not a day of this event', 'B5 only the event''s days');
select pg_temp.check(pg_temp.sell('staff', 'x', 'std', jsonb_build_array(pg_temp.person('No Phone')))->>'msg' ~ '^Give No Phone''s phone number: it keeps each person to one "Standard" ticket', 'B5 a phone, or a customer record');
select pg_temp.check(pg_temp.sell('staff', 'x', 'std', jsonb_build_array(pg_temp.person('One', 13)), null, '{"quantity": 2}')->>'msg' ~ '1 name\(s\) given for 2 person\(s\)', 'B5 every person named');
select pg_temp.check(pg_temp.sell(k, 'x', 'std', jsonb_build_array(pg_temp.person('Cheap One', 12)), null, '{"line_discount_type": "manual", "line_discount_amount": 5, "line_discount_reason": "ST561 less"}')->>'msg' = 'The "Standard" ticket takes no discount. Take the discount off that line.', 'B6 no discount on the line: ' || k)
  from unnest(array['manager', 'owner']) k;
select pg_temp.check(pg_temp.sell(k, 'x', 'std', jsonb_build_array(pg_temp.person('Cheap One', 12)), null, '{}', '{"manual_discount": 4, "manual_discount_reason": "ST561 less"}')->>'msg' ~ 'takes no discount, and a discount on the whole invoice would include it', 'B6 nor on the whole invoice: ' || k)
  from unnest(array['manager', 'owner']) k;
select pg_temp.check(pg_temp.correct('owner', 's_ana', jsonb_set(pg_temp.back('s_ana'), '{0,unit_price}', '8'))->>'msg' = 'The "Standard" ticket is S$10 for everyone. Take the other price off that line.', 'B6 nor another price, from an Owner either');
select pg_temp.check(pg_temp.state() = pg_temp.tx('s'), 'B6 and each of those refusals left nothing behind');
select pg_temp.check(pg_temp.sell(k, 'x', 'std', jsonb_build_array(pg_temp.person('Not Allowed', 14)))->>'err' is not null, 'B7 who cannot sell at this store cannot sell it: ' || k) from unnest(array['stock', 'elsewhere', 'left', 'customer', 'anon']) k;

-- ═════ C Nobody twice ═════
select pg_temp.put('s', pg_temp.state());
select pg_temp.check(pg_temp.sell('staff', 'x', 'std', jsonb_build_array(pg_temp.person('Ana V.', null, pg_temp.fx('ana'))), pg_temp.fx('ana'))->>'msg' ~ '^Ana Vlimit has a Standard ticket already \(.+\)\. It is paid once for all the days', 'C1 the same customer again is refused, with the invoice they have');
select pg_temp.check(pg_temp.sell('owner', 'x', 'std', jsonb_build_array(pg_temp.person('VLIMIT ana', 2)))->>'msg' ~ 'has a Standard ticket already', 'C1 and the same phone and name, in another order, on someone else''s invoice, from an Owner');
select pg_temp.check(pg_temp.sell('staff', 'x', 'std', jsonb_build_array(pg_temp.person('Twin Vlimit', 15), pg_temp.person('twin vlimit', 15)))->>'msg' ~ '^(Twin Vlimit|twin vlimit) is named twice on this invoice\.', 'C2 nor twice on one invoice');
select pg_temp.check(pg_temp.correct('manager', 's_fam', pg_temp.back('s_fam', null, pg_temp.back('s_fam')->0->'attendees' || jsonb_build_array(pg_temp.person('Ana Vlimit', 2))))->>'msg' ~ 'has a Standard ticket already', 'C2 nor added to an invoice sold earlier');
select pg_temp.check(pg_temp.correct('staff', 's_fam', jsonb_set(jsonb_set(pg_temp.back('s_fam'), '{0,attendees,0,name}', '"Ana Vlimit"'), '{0,attendees,0,phone}', to_jsonb(pg_temp.ph(2))))->>'msg' ~ 'has a Standard ticket already', 'C2 nor by putting a ticket in their name');
select pg_temp.check(pg_temp.state() = pg_temp.tx('s'), 'C2 and nothing was kept of any of them');
select pg_temp.check(pg_temp.sold('s_son', 'std', jsonb_build_array(pg_temp.person('Ana Vlimit (son)', 2, null, null, array[2]))) and pg_temp.listed('Ana Vlimit (son)') = 1, 'C3 "Ana Vlimit (son)" on her phone is another person');
select pg_temp.check(pg_temp.sold('s_ana_other', 'std', jsonb_build_array(pg_temp.person('Ana Vlimit', 3, pg_temp.fx('ana_other'), null, array[2])), pg_temp.fx('ana_other')), 'C3 and so is the other customer of her name, on her own phone');
select pg_temp.check(pg_temp.sold('v_vic', 'vip', jsonb_build_array(pg_temp.person('Vic Vlimit', 20))) and pg_temp.money('v_vic') = 'paid/94.00/94.00' and pg_temp.n('ev') = '1/1/1' and pg_temp.g(pg_temp.guest('v_vic', 'Vic Vlimit')) = 'registered 1,2,3', 'C4 VIP is sold as before: S$94, every day');
select pg_temp.check(pg_temp.sell('staff', 'x', 'std', jsonb_build_array(pg_temp.person('Vic Vlimit', 20)))->>'msg' ~ '^Vic Vlimit is VIP already \(.+\)\. VIP covers every day', 'C4 someone who is VIP is sold no Standard ticket');
select pg_temp.check(pg_temp.sell('staff', 'x', 'vip', jsonb_build_array(pg_temp.person('Ana Vlimit', 2, pg_temp.fx('ana'))), pg_temp.fx('ana'))->>'msg' ~ '^Ana Vlimit has a Standard ticket already \(.+\)\. Sell the VIP upgrade \(S\$84\) instead of the full VIP ticket', 'C4 and someone with a Standard ticket is not charged the full VIP price');
select pg_temp.check(pg_temp.n('ev') = '1/1/1' and pg_temp.listed('Ana Vlimit') = 2 and pg_temp.listed('Vic Vlimit') = 1, 'C4 one VIP still');
select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 'v_vic2', 'vip', jsonb_build_array(pg_temp.person('Vic Vlimit', 20)))) = 'string' and pg_temp.n('ev') = '1/1/1' and pg_temp.ok(pg_temp.cancel('manager', 'v_vic2')), 'C5 two VIP tickets for one person: as before 561 (one VIP person)');
select pg_temp.check(pg_temp.sell('staff', 's_unpaid', 'std', jsonb_build_array(pg_temp.person('Una Vlimit', 21, null, null, array[1]))) is not null and pg_temp.money('s_unpaid') = 'unpaid/10.00/0.00'
    and pg_temp.sell('staff', 'x', 'std', jsonb_build_array(pg_temp.person('Una Vlimit', 21)))->>'msg' ~ 'has a Standard ticket already', 'C6 an invoice not paid yet counts: the same ticket is not sold again');
select pg_temp.check(pg_temp.ok(pg_temp.call('staff', format('select to_jsonb(public.delete_invoice(%L, %L)::text)', pg_temp.fx('s_unpaid'), 'ST561 by mistake'))) and pg_temp.listed('Una Vlimit') = 0
    and pg_temp.sold('s_una', 'std', jsonb_build_array(pg_temp.person('Una Vlimit', 21, null, null, array[1]))), 'C6 deleted unpaid, it can be sold again');

-- ═════ D Their days ═════
select pg_temp.check(pg_temp.ok(pg_temp.set_days(k, pg_temp.guest('s_ana', 'Ana Vlimit'), d)) and pg_temp.g(pg_temp.guest('s_ana', 'Ana Vlimit')) = 'registered ' || array_to_string(d, ',')
    and pg_temp.money('s_ana') = 'paid/10.00/10.00', 'D1 the days are changed on the Guests page, by ' || k || ', with nothing more to pay') from (values ('staff', array[2]), ('manager', array[1, 2, 3])) t(k, d);
select pg_temp.check((select string_agg((a.old_data->'days')::text || ' to ' || (a.new_data->'days')::text, '; ' order by a.created_at) from public.audit_logs a where a.record_id = pg_temp.guest('s_ana', 'Ana Vlimit') and a.action = 'event_guest_days_changed')
    = format('["%s", "%s"] to ["%s"]; ["%s"] to ["%s", "%s", "%s"]', pg_temp.d(14), pg_temp.d(16), pg_temp.d(15), pg_temp.d(15), pg_temp.d(14), pg_temp.d(15), pg_temp.d(16)), 'D1 and the audit log has each change');
select pg_temp.check((pg_temp.check_in(pg_temp.guest('s_ana', 'Ana Vlimit'), 1)->>'check_in_code') = 'D1' and pg_temp.g(pg_temp.guest('s_ana', 'Ana Vlimit')) = 'registered 1*,2,3', 'D2 she checks in on her day');
select pg_temp.check(pg_temp.check_in(pg_temp.guest('s_fam', 'Fay Vlimit'), 2)->>'msg' ~ 'is not registered for', 'D2 nobody checks in on a day they did not choose');
select pg_temp.check(pg_temp.ok(pg_temp.set_days('staff', pg_temp.guest('s_fam', 'Fay Vlimit'), array[1, 2])) and pg_temp.ok(pg_temp.check_in(pg_temp.guest('s_fam', 'Fay Vlimit'), 2)) and pg_temp.g(pg_temp.guest('s_fam', 'Fay Vlimit')) = 'registered 1,2*', 'D2 the day added, they do');
select pg_temp.check(pg_temp.set_days('staff', pg_temp.guest('s_ana', 'Ana Vlimit'), array[2, 3])->>'msg' = 'Ana Vlimit has already checked in on a day being removed. Keep that day.'
    and pg_temp.set_days('staff', pg_temp.guest('s_ana', 'Ana Vlimit'), '{}')->>'msg' = 'Choose the day(s) Ana Vlimit is coming' and pg_temp.g(pg_temp.guest('s_ana', 'Ana Vlimit')) = 'registered 1*,2,3', 'D3 a day she came on stays, and one day at least');
select pg_temp.check(pg_temp.ok(pg_temp.correct('staff', 's_fam', jsonb_set(pg_temp.back('s_fam'), '{0,attendees,1,days}', jsonb_build_array(pg_temp.d(14))))) and pg_temp.g(pg_temp.guest('s_fam', 'Gus Vlimit')) = 'registered 1'
    and pg_temp.g(pg_temp.guest('s_fam', 'Hal Vlimit')) = 'registered 1,2,3' and pg_temp.money('s_fam') = 'paid/30.00/30.00', 'D4 or on the invoice, with no other change to it');
select pg_temp.check(pg_temp.ok(pg_temp.correct('staff', 's_fam', (select jsonb_set(pg_temp.back('s_fam'), '{0,attendees}', jsonb_agg(x - 'days' order by n)) from jsonb_array_elements(pg_temp.back('s_fam')->0->'attendees') with ordinality q(x, n))))
    and pg_temp.g(pg_temp.guest('s_fam', 'Fay Vlimit')) = 'registered 1,2*' and pg_temp.g(pg_temp.guest('s_fam', 'Gus Vlimit')) = 'registered 1', 'D4 corrected from a page opened before 561, everyone keeps their days');
select pg_temp.check(pg_temp.call(k, format('select public.event_save_guest(%L::jsonb)', jsonb_build_object('event_id', pg_temp.fx('ev'), 'name', 'Free Vlimit', 'days', jsonb_build_array(pg_temp.d(14)))))->>'msg'
    = 'Guests of this event come in with a ticket. Sell the "Standard" ticket (S$10) on an invoice: New Invoice, then Event ticket. To let someone in free, make that line FOC.', 'D5 no free guest is added by ' || k) from unnest(array['staff', 'manager', 'owner']) k;
select pg_temp.check(pg_temp.ok(pg_temp.call('staff', format('select public.event_save_guest(%L::jsonb)', jsonb_build_object('event_id', pg_temp.fx('other'), 'name', 'Free Other', 'days', jsonb_build_array(pg_temp.d(0)))))), 'D5 another event takes them as before');
select pg_temp.check(pg_temp.set_days('staff', pg_temp.guest('v_vic', 'Vic Vlimit'), array[1])->>'msg' is not null and pg_temp.g(pg_temp.guest('v_vic', 'Vic Vlimit')) = 'registered 1,2,3', 'D6 a VIP''s days stay with the invoice, as before');
-- Someone staff put on the list free before 561 went in (its Guests page still allowed it): nothing happens to them by itself.
with g as (insert into public.event_guests(event_id, name, phone, source, registered_by, created_by, updated_by)
             values (pg_temp.fx('ev'), 'Early Vlimit', pg_temp.ph(195), 'free', pg_temp.fx('staff'), pg_temp.fx('staff'), pg_temp.fx('staff')) returning id),
     d as (insert into public.event_guest_days(guest_id, day) select g.id, pg_temp.d(14) from g)
select pg_temp.putx('early', g.id) from g;
select pg_temp.check(pg_temp.ok(pg_temp.set_days('staff', pg_temp.fx('early'), array[1, 2])) and pg_temp.ok(pg_temp.check_in(pg_temp.fx('early'), 1)) and pg_temp.g(pg_temp.fx('early')) = 'registered 1*,2', 'D7 a free guest from before 561 stays on the list: days changed, checked in');
select pg_temp.check(pg_temp.sell('staff', 's_early0', 'std', jsonb_build_array(pg_temp.person('Early Vlimit', 195, null, null, array[1])))->>'msg'
    = 'Early Vlimit is on the guest list already as a free guest. No ticket was sold. If they should pay, cancel that free entry on the event''s Guests page first, then sell the ticket.' and pg_temp.listed('Early Vlimit') = 1, 'D7 no ticket is sold beside their free entry');
select pg_temp.check(pg_temp.ok(pg_temp.check_in(pg_temp.fx('early'), 1, false)) and pg_temp.ok(pg_temp.call('staff', format('select public.event_set_guest_cancelled(%L, true, %L)', pg_temp.fx('early'), 'ST561 pays now')))
    and pg_temp.sold('s_early', 'std', jsonb_build_array(pg_temp.person('Early Vlimit', 195, null, null, array[1, 2]))) and pg_temp.listed('Early Vlimit') = 1 and pg_temp.money('s_early') = 'paid/10.00/10.00', 'D7 the free entry cancelled, they pay S$10 and are listed once');
select pg_temp.check(pg_temp.call(k, format('select public.event_set_guest_cancelled(%L, false, null)', pg_temp.fx('early')))->>'msg'
    = 'Guests of this event come in with a ticket. Sell Early Vlimit one on an invoice: New Invoice, then Event ticket. To let them in free, make that line FOC.' and pg_temp.listed('Early Vlimit') = 1, 'D7 and the free entry is not put back beside it, by ' || k) from unnest(array['staff', 'owner']) k;
select pg_temp.check(pg_temp.ok(pg_temp.cancel('manager', 's_early')) and pg_temp.listed('Early Vlimit') = 0, 'D7 their ticket is cancelled and refunded as any other');

-- ═════ E The upgrade ═════
create function pg_temp.std_pick(key text, cust uuid default null, q text default null) returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.event_standard_guests(%L, %L, %L)', pg_temp.fx('ev'), cust, q)) $$;
select pg_temp.check(pg_temp.ok(pg_temp.call('staff', format('select public.event_staff_note_save(%L, %L, %L, 0)', pg_temp.guest('s_ana', 'Ana Vlimit'), pg_temp.d(14), 'ST561 note')))
    and pg_temp.ok(pg_temp.call('staff', format('select public.event_planning_save(%L, %L, 0, null)', pg_temp.guest('s_ana', 'Ana Vlimit'), '{"food": "vegan"}'))), 'E0 a staff note and her planning answers, on her Standard ticket');
select pg_temp.check((select count(*) = 8 and bool_and(x->'problem' = 'null') from jsonb_array_elements(pg_temp.std_pick('staff')->'guests') x) and pg_temp.std_pick('staff', pg_temp.fx('ana'))->'guests'->0->>'name' = 'Ana Vlimit'
    and (select count(*) from jsonb_array_elements(pg_temp.std_pick('staff', null, 'fam')->'guests') x) = 0 and (select string_agg(x->>'name', ',') from jsonb_array_elements(pg_temp.std_pick('staff', null, 'hal')->'guests') x) = 'Hal Vlimit', 'E1 the Standard tickets to choose from: all of them, the invoice''s customer first, found by name');
select pg_temp.check(pg_temp.std_pick(k)->>'err' is not null, 'E1 not for ' || k) from unnest(array['stock', 'left', 'customer', 'anon']) k;
select pg_temp.check(pg_temp.sold('u_ana', 'up', jsonb_build_array(pg_temp.person('Ana Vlimit', 2, pg_temp.fx('ana'), null, null, pg_temp.guest('s_ana', 'Ana Vlimit'))), pg_temp.fx('ana')) and pg_temp.money('u_ana') = 'paid/84.00/84.00' and pg_temp.money('s_ana') = 'paid/10.00/10.00', 'E2 her paid Standard ticket is upgraded for S$84, on an invoice of its own');
select pg_temp.check(pg_temp.n('ev') = '2/2/2' and pg_temp.listed('Ana Vlimit') = 2 and pg_temp.g(pg_temp.guest('s_ana', 'Ana Vlimit')) = 'cancelled (Upgraded to VIP) 1*,2,3'
    and pg_temp.g(pg_temp.guest('u_ana', 'Ana Vlimit')) = 'registered 1*,2,3', 'E2 one VIP more, and she is on the list once, with the day she came');
select pg_temp.check((select check_in_code || '/' || (checked_in_by = pg_temp.fx('staff')) from public.event_guest_days where guest_id = pg_temp.guest('u_ana', 'Ana Vlimit') and day = pg_temp.d(14)) = 'D1/true'
    and (select string_agg(note, '') from public.event_guest_staff_notes where guest_id = pg_temp.guest('u_ana', 'Ana Vlimit')) = 'ST561 note' and not exists (select 1 from public.event_guest_staff_notes where guest_id = pg_temp.guest('s_ana', 'Ana Vlimit'))
    and exists (select 1 from public.event_planning_answers where guest_id = pg_temp.guest('u_ana', 'Ana Vlimit')), 'E2 her check-in, code, note and answers are with her');
select pg_temp.check((select count(*) from public.audit_logs where record_id = pg_temp.guest('s_ana', 'Ana Vlimit') and action = 'event_guest_upgraded') = 1 and (select count(*) from public.audit_logs where record_id = pg_temp.fx('u_ana') and action = 'event_ticket_people_changed') = 1, 'E2 and the audit log has it');
select pg_temp.put('s', pg_temp.state());
select pg_temp.check(pg_temp.sell('staff', 'x', 'up', jsonb_build_array(pg_temp.person('Ana Vlimit', 2, pg_temp.fx('ana'), null, null, pg_temp.guest('s_ana', 'Ana Vlimit'))), pg_temp.fx('ana'))->>'msg' ~ '^Ana Vlimit is VIP already', 'E3 once only, chosen from the list');
select pg_temp.check(pg_temp.sell('owner', 'x', 'up', jsonb_build_array(pg_temp.person('Ana Vlimit', 2)))->>'msg' ~ '^Ana Vlimit has no Standard ticket found', 'E3 or typed');
select pg_temp.check(pg_temp.sell('owner', 'x', o, jsonb_build_array(pg_temp.person('Ana Vlimit', 2, pg_temp.fx('ana'))), pg_temp.fx('ana'))->>'msg' ~ m, 'E3 nor sold another: ' || o) from (values ('std', '^Ana Vlimit is VIP already'), ('vip', '^Ana Vlimit is VIP already')) t(o, m);
select pg_temp.check(pg_temp.sell('staff', 'x', 'up', jsonb_build_array(pg_temp.person('Nobody Vlimit', 30)))->>'msg' ~ '^Nobody Vlimit has no Standard ticket found under this name and phone', 'E4 someone without a Standard ticket cannot be upgraded');
select pg_temp.check(pg_temp.sell('staff', 'x', 'up', jsonb_build_array(pg_temp.person('Vic Vlimit', 20, null, null, null, pg_temp.guest('v_vic', 'Vic Vlimit'))))->>'msg' ~ '^Vic Vlimit has no Standard ticket for this event', 'E4 nor someone VIP at the full price');
select pg_temp.check(pg_temp.state() = pg_temp.tx('s'), 'E4 and nothing was kept of any of them');
select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 's_owe', 'std', jsonb_build_array(pg_temp.person('Owe Vlimit', 31, null, null, array[1])))) = 'string'
    and pg_temp.sell('staff', 'x', 'up', jsonb_build_array(pg_temp.person('Owe Vlimit', 31, null, null, null, pg_temp.guest('s_owe', 'Owe Vlimit'))))->>'msg' ~ '^Owe Vlimit''s Standard ticket \(.+\) is not paid in full yet\. Take that payment first', 'E5 a Standard ticket not paid is not upgraded');
select pg_temp.check((pg_temp.std_pick('staff', null, 'owe')->'guests'->0->>'problem') ~ 'is not paid in full yet', 'E5 and the list to choose from says so');
select pg_temp.check(pg_temp.ok(pg_temp.call('staff', format('select public.record_invoice_settlement(%L, %L::jsonb, %L)', pg_temp.fx('s_owe'), jsonb_build_object('arrangements', '[]'::jsonb, 'receipts', jsonb_build_array(jsonb_build_object('key', 'line-0', 'payment_method_id', pg_temp.fx('cash'), 'amount', 4, 'payment_date', public.sg_today()))), gen_random_uuid())))
    and pg_temp.money('s_owe') = 'partially_paid/10.00/4.00' and pg_temp.sell('owner', 'x', 'up', jsonb_build_array(pg_temp.person('Owe Vlimit', 31)))->>'msg' ~ 'is not paid in full yet', 'E5 nor part paid');
select pg_temp.check(pg_temp.ok(pg_temp.call('staff', format('select public.record_invoice_settlement(%L, %L::jsonb, %L)', pg_temp.fx('s_owe'), jsonb_build_object('arrangements', '[]'::jsonb, 'receipts', jsonb_build_array(jsonb_build_object('key', 'line-0', 'payment_method_id', pg_temp.fx('cash'), 'amount', 6, 'payment_date', public.sg_today()))), gen_random_uuid())))
    and pg_temp.sold('u_owe', 'up', jsonb_build_array(pg_temp.person('VLIMIT Owe', 31))) and pg_temp.g(pg_temp.guest('s_owe', 'Owe Vlimit')) = 'cancelled (Upgraded to VIP) 1' and pg_temp.g(pg_temp.guest('u_owe', 'Owe Vlimit')) = 'registered 1,2,3', 'E5 paid in full, it is; also when the person is typed, by phone and name');
select pg_temp.check(pg_temp.sell('staff', 'x', 'std', jsonb_build_array(pg_temp.person('Same Bill', 32)), null, '{}', '{}', jsonb_build_array(pg_temp.line('up', jsonb_build_array(pg_temp.person('Same Bill', 32)))))->>'err' is not null and pg_temp.listed('Same Bill') = 0, 'E6 a Standard ticket and its upgrade are not sold on one invoice');
select pg_temp.check(pg_temp.sell('owner', 'x', 'up', jsonb_build_array(pg_temp.person('Hal Vlimit', 10)), null, m, h)->>'msg' ~ w, 'E6 no discount on the upgrade, and never free: ' || m::text || h::text)
  from (values ('{"foc_quantity": 1, "foc_reason": "ST561 free"}'::jsonb, '{}'::jsonb, '^The "VIP upgrade" ticket is never free\. Take the FOC off that line\.$'), ('{"line_discount_type": "percentage", "line_discount_percent": 10, "line_discount_reason": "ST561 less"}', '{}', 'takes no discount'),
    ('{}', '{"manual_discount": 4, "manual_discount_reason": "ST561 less"}', 'takes no discount')) t(m, h, w);
select pg_temp.check(pg_temp.n('ev') = '3/3/3', 'E6 three VIP people');
-- The gift, once per person.
select pg_temp.check(pg_temp.ok(pg_temp.call('staff', format('select public.event_vip_gift_give(%L, %L, null, %L)', pg_temp.guest('u_ana', 'Ana Vlimit'), pg_temp.fx('socks'), gen_random_uuid())))
    and pg_temp.call('staff', format('select public.event_vip_gift_give(%L, %L, null, %L)', pg_temp.guest('u_ana', 'Ana Vlimit'), pg_temp.fx('socks'), gen_random_uuid()))->>'msg' ~ 'already has their gift', 'E7 upgraded, she gets the VIP gift, once');
select pg_temp.check(pg_temp.check_in(pg_temp.guest('u_ana', 'Ana Vlimit'), 2) ? 'attended_at' and pg_temp.check_in(pg_temp.guest('s_ana', 'Ana Vlimit'), 3)->>'msg' ~ 'is not registered', 'E7 and checks in as VIP, not on her Standard record');
-- Her invoice's list of people, as the page reads it.
select pg_temp.check((pg_temp.call('staff', format('select public.invoice_event_guests(%L)', pg_temp.fx('s_ana')))#>'{lines,0}') @> '{"kind": "standard", "guests": [{"name": "Ana Vlimit"}]}'
    and (pg_temp.call('staff', format('select public.invoice_event_guests(%L)', pg_temp.fx('s_ana')))#>>'{lines,0,guests,0,upgraded_by}') = (select invoice_no from public.invoices where id = pg_temp.fx('u_ana'))
    and (pg_temp.call('staff', format('select public.invoice_event_guests(%L)', pg_temp.fx('u_ana')))#>>'{lines,0,guests,0,upgrade_of}') = pg_temp.guest('s_ana', 'Ana Vlimit')::text, 'E8 the Standard invoice still names her, with the upgrade''s invoice');
select pg_temp.check(pg_temp.ok(pg_temp.correct('staff', 's_ana', pg_temp.back('s_ana'))) and pg_temp.g(pg_temp.guest('s_ana', 'Ana Vlimit')) = 'cancelled (Upgraded to VIP) 1*,2,3' and pg_temp.listed('Ana Vlimit') = 2, 'E8 saved again unchanged, nothing moves');
select pg_temp.check(pg_temp.correct('manager', 's_ana', jsonb_set(pg_temp.back('s_ana'), '{0,attendees,0,name}', '"Someone Else"'))->>'msg' ~ '^Ana Vlimit is VIP now \(.+\)\. Change their name or phone there', 'E8 her name is changed on the VIP invoice');
select pg_temp.check(pg_temp.ok(pg_temp.correct('staff', 'u_ana', jsonb_set(pg_temp.back('u_ana'), '{0,attendees,0,name}', '"Anna Vlimit"'))) and pg_temp.n('ev') = '3/3/3' and pg_temp.g(pg_temp.guest('u_ana', 'Anna Vlimit')) = 'registered 1*,2*,3', 'E8 as here');

-- ═════ F VIP full ═════
select pg_temp.check(pg_temp.set_limit('owner', 'ev', 4) @> '{"limit": 4, "people": 3, "left": 1}', 'F1 the limit is 4, one place left');
select pg_temp.put('s', pg_temp.state());
select pg_temp.check(pg_temp.sell('staff', 'x', 'up', jsonb_build_array(pg_temp.person('Hal Vlimit', 10, null, null, null, pg_temp.guest('s_fam', 'Hal Vlimit')), pg_temp.person('Gus Vlimit', 10, null, null, null, pg_temp.guest('s_fam', 'Gus Vlimit'))))->>'msg' ~ '^VIP is full: ".*" takes 4 VIP people in all, and this would make 5', 'F2 two upgrades with one place left are refused');
select pg_temp.check(pg_temp.state() = pg_temp.tx('s'), 'F2 and both keep their Standard tickets, with nothing to pay');
select pg_temp.check(pg_temp.sold('u_hal', 'up', jsonb_build_array(pg_temp.person('Hal Vlimit', 10, null, null, null, pg_temp.guest('s_fam', 'Hal Vlimit')))) and pg_temp.n('ev') = '4/4/4' and pg_temp.places('staff', 'ev') @> '{"left": 0}', 'F2 one fills it');
select pg_temp.check(pg_temp.sell(k, 'x', o, jsonb_build_array(pg_temp.person(p, h)))->>'msg' ~ 'VIP is full', 'F3 full, nobody more: ' || o || ' by ' || k)
  from (values ('up', 'Gus Vlimit', 10), ('vip', 'New Vip', 33)) t(o, p, h), unnest(array['staff', 'owner']) k;
select pg_temp.check(pg_temp.sold('s_new', 'std', jsonb_build_array(pg_temp.person('New Vlimit', 34, null, null, array[3]))) and pg_temp.n('ev') = '4/4/4', 'F3 while Standard still sells');
select pg_temp.check(pg_temp.ok(pg_temp.correct('staff', 'u_hal', jsonb_set(pg_temp.back('u_hal'), '{0,attendees,0,name}', '"Harold Vlimit"'))) and pg_temp.n('ev') = '4/4/4', 'F3 and a VIP''s name is put right');
select pg_temp.check(pg_temp.ok(pg_temp.cancel('manager', 'v_vic')) and pg_temp.n('ev') = '3/3/3' and pg_temp.sold('u_gus', 'up', jsonb_build_array(pg_temp.person('Gus Vlimit', 10, null, null, null, pg_temp.guest('s_fam', 'Gus Vlimit')))) and pg_temp.n('ev') = '4/4/4', 'F4 a VIP cancelled, the place goes to an upgrade');
select pg_temp.check(pg_temp.correct('manager', 's_new', pg_temp.back('s_new', 'vip'))->>'msg' ~ 'VIP is full' and pg_temp.g(pg_temp.guest('s_new', 'New Vlimit')) = 'registered 3', 'F5 a Standard ticket made a VIP one on its own invoice passes the same limit');
select pg_temp.check(pg_temp.set_limit('owner', 'ev', 9) @> '{"limit": 9}' and pg_temp.ok(pg_temp.correct('manager', 's_new', pg_temp.back('s_new', 'vip') #- '{0,unit_price}')) and pg_temp.money('s_new') = 'partially_paid/94.00/10.00' and pg_temp.n('ev') = '5/5/5'
    and pg_temp.g(pg_temp.guest('s_new', 'New Vlimit')) = 'registered 1,2,3', 'F5 with a place, it is S$94 with S$10 paid: S$84 to pay');
select pg_temp.check(pg_temp.ok(pg_temp.correct('manager', 's_new', pg_temp.back('s_new', 'std') #- '{0,unit_price}')) and pg_temp.money('s_new') = 'paid/10.00/10.00' and pg_temp.n('ev') = '4/4/4' and pg_temp.g(pg_temp.guest('s_new', 'New Vlimit')) = 'registered 1,2,3', 'F5 and back');

-- ═════ G Cancelled and refunded ═════
-- Everyone on an event's list with their days, and its invoices' money.
create function pg_temp.people(ev text default 'ev') returns text language sql as $$ select md5(string_agg(g.id || g.name || pg_temp.g(g.id) || i.status || i.total_amount || i.paid_amount, '|' order by g.id))
  from public.event_guests g left join public.invoices i on i.id = g.invoice_id where g.event_id = pg_temp.fx(ev) $$;
create function pg_temp.item(tag text) returns uuid language sql as $$ select id from public.invoice_items where invoice_id = pg_temp.fx(tag) and line_kind = 'event_ticket' $$;
select pg_temp.put('s', pg_temp.people());
select pg_temp.check(pg_temp.plan_block('s_ana', a) ~ ('^event_upgrade_stands: Anna Vlimit is VIP by an upgrade \(' || (select invoice_no from public.invoices where id = pg_temp.fx('u_ana')) || '\) that stands on this Standard ticket\. Cancel or refund '), 'G1 the Standard ticket cannot go while her upgrade stands, and the page says why: ' || a) from unnest(array['cancel', 'refund_full']) a;
select pg_temp.check(pg_temp.cancel('owner', 's_ana', a)->>'msg' ~ 'VIP by an upgrade', 'G1 nor by an Owner: ' || a) from unnest(array['cancel', 'refund_full']) a;
select pg_temp.check(pg_temp.cancel('owner', 's_ana', 'refund_partial', jsonb_build_array(jsonb_build_object('invoice_item_id', pg_temp.item('s_ana'), 'quantity', 1)))->>'msg' ~ 'VIP by an upgrade', 'G1 nor as a part refund');
select pg_temp.check(pg_temp.correct('manager', 's_fam', pg_temp.back('s_fam', null, jsonb_build_array(pg_temp.back('s_fam')->0->'attendees'->0, pg_temp.back('s_fam')->0->'attendees'->2)))->>'msg' ~ '^Gus Vlimit is VIP by an upgrade \(.+\) that stands on this Standard ticket\. Cancel or refund', 'G1 nor is someone upgraded taken off it');
select pg_temp.check(pg_temp.correct('manager', 's_ana', pg_temp.back('s_ana', 'other_vip') #- '{0,unit_price}')->>'msg' ~ 'went from a Standard ticket to VIP, so it cannot become another ticket', 'G1 nor made another event''s ticket');
select pg_temp.check(pg_temp.correct('manager', 'u_ana', pg_temp.back('u_ana', o) #- '{0,unit_price}')->>'msg' ~ m, 'G1 nor is an upgrade made another ticket: ' || o) from (values ('vip', 'went from a Standard ticket to VIP, so it cannot become another ticket'), ('std', '^Anna Vlimit went from a Standard ticket to VIP, so this line cannot become another ticket')) t(o, m);
select pg_temp.check(pg_temp.people() = pg_temp.tx('s') and pg_temp.money('s_ana') = 'paid/10.00/10.00' and pg_temp.n('ev') = '4/4/4', 'G1 and everyone, and the money, is as it was');
-- The upgrade refunded: Standard again, with what happened meanwhile.
select pg_temp.check(pg_temp.ok(pg_temp.cancel('manager', 'u_ana', 'refund_full')) and pg_temp.money('u_ana') like 'refunded/%' and pg_temp.n('ev') = '3/3/3' and pg_temp.g(pg_temp.guest('u_ana', 'Anna Vlimit')) like 'cancelled (Invoice cancelled or refunded)%'
    and pg_temp.g(pg_temp.guest('s_ana', 'Anna Vlimit')) = 'registered 1*,2*,3' and pg_temp.money('s_ana') = 'paid/10.00/10.00', 'G2 the upgrade refunded: she is a Standard guest again, under her name as it is now, with both check-ins, and her S$10 stands');
select pg_temp.check((select string_agg(note, '') from public.event_guest_staff_notes where guest_id = pg_temp.guest('s_ana', 'Anna Vlimit')) = 'ST561 note' and exists (select 1 from public.event_planning_answers where guest_id = pg_temp.guest('s_ana', 'Anna Vlimit'))
    and (select count(*) from public.audit_logs where record_id = pg_temp.guest('s_ana', 'Anna Vlimit') and action = 'event_guest_upgrade_ended') = 1, 'G2 her note and answers are back with her, and the audit log has it');
select pg_temp.check(pg_temp.plan_block('s_ana', 'cancel') is null, 'G2 and now nothing holds her Standard ticket');
-- Upgraded again: no second gift.
select pg_temp.check(pg_temp.sold('u_ana2', 'up', jsonb_build_array(pg_temp.person('Anna Vlimit', 2, pg_temp.fx('ana'), null, null, pg_temp.guest('s_ana', 'Anna Vlimit'))), pg_temp.fx('ana')) and pg_temp.n('ev') = '4/4/4' and pg_temp.g(pg_temp.guest('u_ana2', 'Anna Vlimit')) = 'registered 1*,2*,3'
    and pg_temp.call('staff', format('select public.event_vip_gift_give(%L, %L, null, %L)', pg_temp.guest('u_ana2', 'Anna Vlimit'), pg_temp.fx('socks'), gen_random_uuid()))->>'msg' ~ 'already has their gift', 'G3 upgraded again later: VIP again, and the gift she had counts');
select pg_temp.check(pg_temp.reopen('manager', 'u_ana')->>'err' is not null and pg_temp.n('ev') = '4/4/4', 'G3 the refunded upgrade is not reopened beside it');
select pg_temp.check(pg_temp.ok(pg_temp.cancel('manager', 'u_ana2')) and pg_temp.g(pg_temp.guest('s_ana', 'Anna Vlimit')) = 'registered 1*,2*,3' and pg_temp.ok(pg_temp.reopen('manager', 'u_ana2')) and pg_temp.n('ev') = '4/4/4'
    and pg_temp.g(pg_temp.guest('s_ana', 'Anna Vlimit')) like 'cancelled (Upgraded to VIP)%', 'G4 an upgrade cancelled by mistake and reopened stands again');
select pg_temp.check(pg_temp.ok(pg_temp.cancel('manager', 'u_ana2')) and pg_temp.ok(pg_temp.cancel('manager', 's_ana')) and pg_temp.listed('Anna Vlimit') = 0 and pg_temp.money('s_ana') like 'cancelled/%', 'G5 the upgrade first, then the Standard ticket: both cancelled, and she is off the list');
select pg_temp.check(pg_temp.reopen('manager', 'u_ana2')->>'msg' ~ '^Anna Vlimit''s Standard ticket \(.+\) is cancelled or refunded, so it cannot be upgraded' and pg_temp.listed('Anna Vlimit') = 0, 'G5 the upgrade is not reopened without its Standard ticket');
select pg_temp.check(pg_temp.sold('s_ana3', 'std', jsonb_build_array(pg_temp.person('Anna Vlimit', 2, pg_temp.fx('ana'), null, array[3])), pg_temp.fx('ana')) and pg_temp.reopen('manager', 's_ana')->>'msg' ~ 'has a Standard ticket already', 'G5 she can buy again, and the old one is then not reopened');
-- Several people on one invoice: part refunds.
select pg_temp.check(pg_temp.sold('s_three', 'std', jsonb_build_array(pg_temp.person('Ida Vlimit', 50, null, null, array[1]), pg_temp.person('Jon Vlimit', 51, null, null, array[2]), pg_temp.person('Kay Vlimit', 52, null, null, array[3])))
    and pg_temp.sold('u_ida', 'up', jsonb_build_array(pg_temp.person('Ida Vlimit', 50))) and pg_temp.n('ev') = '4/4/4', 'G6 three Standard tickets on one invoice, one of them upgraded');
select pg_temp.check(pg_temp.ok(pg_temp.cancel('manager', 's_three', 'refund_partial', jsonb_build_array(jsonb_build_object('invoice_item_id', pg_temp.item('s_three'), 'quantity', 2)))) and pg_temp.val(format('select public.event_ticket_line_refunded(%L)', pg_temp.item('s_three'))) = '20.00' and pg_temp.money('s_three') = 'paid/30.00/10.00', 'G6 the two others are refunded');
select pg_temp.check(pg_temp.cancel('manager', 's_three', 'refund_partial', jsonb_build_array(jsonb_build_object('invoice_item_id', pg_temp.item('s_three'), 'quantity', 1)))->>'msg' ~ 'Ida Vlimit is VIP by an upgrade', 'G6 the upgraded one''s S$10 is not, while the upgrade stands');
select pg_temp.check(pg_temp.sell('staff', 'x', 'up', jsonb_build_array(pg_temp.person('Jon Vlimit', 51)))->>'msg' ~ '(Part of .+ was refunded, so it no longer pays for Jon Vlimit''s Standard ticket|is not paid in full yet)', 'G6 nor is a refunded one upgraded');
select pg_temp.check(pg_temp.ok(pg_temp.cancel('manager', 'u_ida', 'refund_full')) and pg_temp.g(pg_temp.guest('s_three', 'Ida Vlimit')) = 'registered 1' and pg_temp.ok(pg_temp.cancel('manager', 's_three', 'refund_partial', jsonb_build_array(jsonb_build_object('invoice_item_id', pg_temp.item('s_three'), 'quantity', 1))))
    and pg_temp.val(format('select count(*) from public.event_guests where invoice_id = %L and status = ''registered''', pg_temp.fx('s_three'))) = '0', 'G6 the upgrade refunded, so is the last S$10, and all three are off the list');
-- One invoice upgrading two people, one taken off it.
select pg_temp.check(pg_temp.sold('s_pair', 'std', jsonb_build_array(pg_temp.person('Lee Vlimit', 53, null, null, array[1]), pg_temp.person('May Vlimit', 54, null, null, array[2])))
    and pg_temp.sold('u_pair', 'up', jsonb_build_array(pg_temp.person('Lee Vlimit', 53), pg_temp.person('May Vlimit', 54))) and pg_temp.money('u_pair') = 'paid/168.00/168.00' and pg_temp.n('ev') = '5/5/5', 'G7 two people upgraded on one invoice: S$84 each, two places');
select pg_temp.check(pg_temp.ok(pg_temp.correct('manager', 'u_pair', pg_temp.back('u_pair', null, jsonb_build_array(pg_temp.back('u_pair')->0->'attendees'->0)))) and pg_temp.n('ev') = '4/4/4' and pg_temp.g(pg_temp.guest('s_pair', 'May Vlimit')) = 'registered 2' and pg_temp.listed('Lee Vlimit') = 1, 'G7 one taken off it is a Standard guest again');
select pg_temp.check(pg_temp.correct('manager', 'u_pair', jsonb_set(pg_temp.back('u_pair'), '{0,attendees,0,upgrade_of}', to_jsonb(pg_temp.guest('s_pair', 'May Vlimit'))))->>'msg' ~ '^This upgrade is Lee Vlimit''s\. To upgrade someone else, take Lee Vlimit off this line', 'G7 an upgrade is not moved to someone else''s Standard ticket');
select pg_temp.check(pg_temp.ok(pg_temp.correct('manager', 'u_pair', pg_temp.back('u_pair', null, jsonb_build_array(pg_temp.person('May Vlimit', 54))))) and pg_temp.g(pg_temp.guest('s_pair', 'Lee Vlimit')) = 'registered 1' and pg_temp.g(pg_temp.guest('s_pair', 'May Vlimit')) = 'cancelled (Upgraded to VIP) 2' and pg_temp.n('ev') = '4/4/4', 'G7 one person in place of the other: each as they should be');
-- A Standard payment put right downwards after the upgrade: nothing is cancelled by itself, and the event's page shows it.
select pg_temp.check((select bool_and((x->>'standard_paid')::boolean) and count(*) = 4 from jsonb_array_elements(pg_temp.entry()->'upgrades') x), 'G8 the event''s page has each upgrade with its Standard invoice, paid');
select pg_temp.check(pg_temp.ok(pg_temp.call('manager', format('select public.correct_invoice_payment(%L, 15, %L, %L, %L, %L)', (select id from public.invoice_payments where invoice_id = pg_temp.fx('s_pair')), public.sg_today(), pg_temp.fx('cash'), 'ST561 S$5 was missing', gen_random_uuid())))
    and pg_temp.money('s_pair') = 'partially_paid/20.00/15.00' and pg_temp.n('ev') = '4/4/4', 'G8 a Standard payment put right to less than the ticket: the VIP stands');
select pg_temp.check((select string_agg(x->>'standard_paid', ',' order by x->>'standard_paid') from jsonb_array_elements(pg_temp.entry()->'upgrades') x) = 'false,true,true,true'
    and (select x->>'standard_invoice_no' from jsonb_array_elements(pg_temp.entry()->'upgrades') x where x->>'standard_paid' = 'false') = (select invoice_no from public.invoices where id = pg_temp.fx('s_pair')), 'G8 and staff see which Standard invoice is not paid');
select pg_temp.check((select count(*) from fx f join public.invoices i on i.id = f.v where f.k ~ '^[suv]_' and i.status::text in ('cancelled', 'refunded') and not exists (select 1 from public.audit_logs a where a.record_id = i.id)) = 0
    and (select count(distinct p.invoice_id) from public.invoice_payments p where p.invoice_id in (select v from fx where k in ('s_ana', 'u_ana', 'u_ana2', 's_three', 'u_ida', 'v_vic'))) = 6, 'G9 cancelled and refunded invoices keep their payments and their audit history');

-- ═════ H The website ═════
select pg_temp.put('website', (select md5(string_agg(to_jsonb(p)::text, '|' order by p.id)) from public.event_registration_people p));
select pg_temp.check(pg_temp.reg('live', f, 300 + n::int) @> '{"ok": true, "status": "registered", "people": [{"already_registered": false, "vip": "none"}]}', 'H0 free sign-ups go on: ' || f) from unnest(array['Wa', 'Wb', 'Wc', 'Wd', 'We']) with ordinality u(f, n);
-- The same person on a new form.
create function pg_temp.again(key text, first text, ph int, n int default 1) returns jsonb language sql as
$$ select pg_temp.web(key, 'register', jsonb_build_object('registration', jsonb_build_object('registration_id', pg_temp.bid('REG', key || first || 'again' || n), 'submitted_at', now(), 'referral_code', null,
     'people', jsonb_build_array(jsonb_build_object('position', 1, 'first_name', first, 'last_name', 'Vlimit', 'phone', pg_temp.ph(ph), 'email', 'st561-again@example.com', 'days', jsonb_build_array(pg_temp.d(14)), 'vip', true)))))->'people'->0 $$;
select pg_temp.put('again', pg_temp.again('live', 'Wa', 301)::text);
select pg_temp.check(pg_temp.tx('again')::jsonb - 'entry' = '{"position": 1, "person_id": null, "upgrade_token": null, "days": null, "already_registered": true, "vip": null}', 'H0 and someone registered already is told so, as before');
select pg_temp.check((select count(*) = 5 and bool_and(x->>'ticket_guest_id' is null) from jsonb_array_elements(pg_temp.entry()->'web_free') x), 'H1 the event''s page lists them for staff to look at');
-- ('other_record', and 'nothing_to_pay' for the checkout: since 565, whichever ticket the other record is.)
create function pg_temp.view(first text) returns text language sql as $$ select coalesce(public.event_web_person_view((pg_temp.person_of(first)).id)->>'reason', 'can buy VIP') $$;
select pg_temp.put('s', pg_temp.state());
select pg_temp.check(pg_temp.sell('staff', 'x', 'std', jsonb_build_array(pg_temp.person('Wa Vlimit', 301)))->>'msg' ~ '^Wa Vlimit is on the guest list already: they signed up free on the website\. No ticket was sold\.' and pg_temp.state() = pg_temp.tx('s'), 'H2 someone free on the website is sold no Standard ticket, and is not charged or changed');
select pg_temp.check(pg_temp.view('Wa') = 'can buy VIP' and pg_temp.checkout('w1', array['Wa']) @> '{"status": "ok", "total_cents": 9400}' and pg_temp.paid('w1', array['Wa']) @> '{"status": "invoiced"}' and pg_temp.n('ev') = '5/5/5' and pg_temp.listed('Wa Vlimit') = 1, 'H3 VIP on the website goes on as before: S$94');
select pg_temp.check(pg_temp.sell('staff', 'x', o, jsonb_build_array(pg_temp.person('Wa Vlimit', 301)))->>'msg' ~ m, 'H3 a website VIP is sold no ' || o) from (values ('std', 'Wa Vlimit is VIP already'), ('up', 'has no Standard ticket found')) t(o, m);
-- Someone with a Standard ticket signs up on the website.
select pg_temp.check(pg_temp.sold('s_web', 'std', jsonb_build_array(pg_temp.person('Sam Vlimit', 320, null, null, array[1]))) and pg_temp.sold('v_web', 'vip', jsonb_build_array(pg_temp.person('Tia Vlimit', 321))), 'H4 a Standard and a VIP guest from the counter');
select pg_temp.put('s', (select count(*) || '/' || (select count(*) from public.event_guests) || '/' || (select count(*) from public.invoices) from public.event_registration_people));
select pg_temp.check(pg_temp.again('live', 'Sam', 320) = pg_temp.tx('again')::jsonb, 'H4 the Standard guest signing up there gets the same "already registered" as anyone: no link to VIP');
select pg_temp.check(pg_temp.again('live', 'Tia', 321) = pg_temp.tx('again')::jsonb, 'H4 and so does the VIP guest');
select pg_temp.check((select count(*) || '/' || (select count(*) from public.event_guests) || '/' || (select count(*) from public.invoices) from public.event_registration_people) = pg_temp.tx('s') and pg_temp.listed('Sam Vlimit') = 1 and pg_temp.g(pg_temp.guest('s_web', 'Sam Vlimit')) = 'registered 1', 'H4 no second place, and their tickets are as they were');
select pg_temp.check((select jsonb_agg(x->'days') = jsonb_build_array(jsonb_build_array(pg_temp.d(14)), jsonb_build_array(pg_temp.d(14))) and bool_and((x->>'guest_id')::uuid in (pg_temp.guest('s_web', 'Sam Vlimit'), pg_temp.guest('v_web', 'Tia Vlimit'))) from jsonb_array_elements(pg_temp.entry()->'web_again') x), 'H4 staff see both tries, with the days chosen');
select pg_temp.put('r_mix', pg_temp.web('live', 'register', jsonb_build_object('registration', jsonb_build_object('registration_id', pg_temp.bid('REG', 'mix'), 'submitted_at', now(), 'referral_code', null, 'people', jsonb_build_array(
    jsonb_build_object('position', 1, 'first_name', 'Sam', 'last_name', 'Vlimit', 'phone', pg_temp.ph(320), 'email', 'st561-mix@example.com', 'days', jsonb_build_array(pg_temp.d(15)), 'vip', true),
    jsonb_build_object('position', 2, 'first_name', 'Wim', 'last_name', 'Vlimit', 'phone', pg_temp.ph(320), 'email', 'st561-mix2@example.com', 'days', jsonb_build_array(pg_temp.d(15)), 'vip', false)))))::text);
select pg_temp.check((pg_temp.tx('r_mix')::jsonb->'people'->0) = pg_temp.tx('again')::jsonb and pg_temp.tx('r_mix')::jsonb->'people'->1 @> '{"position": 2, "already_registered": false, "vip": "none"}' and pg_temp.listed('Wim Vlimit') = 1, 'H5 in a group, the others are registered');
select pg_temp.check(pg_temp.again('test', 'Sam', 320) = pg_temp.tx('again')::jsonb and jsonb_array_length(pg_temp.entry()->'web_again') = 3, 'H5 a test key is answered the same, and leaves nothing');
-- Registered free first; a ticket at the counter later (the free entry cancelled by staff, or VIP sold beside it).
select pg_temp.check(pg_temp.ok(pg_temp.call('staff', format('select public.event_set_guest_cancelled(%L, true, %L)', (pg_temp.person_of('Wb')).free_guest_id, 'ST561 pays at the counter'))) and pg_temp.sold('s_wb', 'std', jsonb_build_array(pg_temp.person('Wb Vlimit', 302, null, null, array[2]))), 'H6 the free entry cancelled by staff, the Standard ticket is sold');
select pg_temp.check(pg_temp.view('Wb') = 'other_record' and pg_temp.checkout('w2', array['Wb'])->>'status' = 'refused' and pg_temp.again('live', 'Wb', 302) = pg_temp.tx('again')::jsonb, 'H6 their old link sells no VIP, and signing up again gives "already registered"');
select pg_temp.check(pg_temp.call('manager', format('select public.event_set_guest_cancelled(%L, false, null)', (pg_temp.person_of('Wb')).free_guest_id))->>'msg' ~ '^Wb Vlimit has a ticket for this event \(.+\), so they are on the guest list already' and pg_temp.listed('Wb Vlimit') = 1, 'H6 and the free entry is not put back beside the ticket');
select pg_temp.check(pg_temp.ok(pg_temp.call('staff', format('select public.event_set_guest_cancelled(%L, true, %L)', (pg_temp.person_of('Wc')).free_guest_id, 'ST561 by mistake'))) and pg_temp.ok(pg_temp.call('staff', format('select public.event_set_guest_cancelled(%L, false, null)', (pg_temp.person_of('Wc')).free_guest_id))) and pg_temp.view('Wc') = 'can buy VIP', 'H6 someone without a ticket is put back as before');
select pg_temp.check(pg_temp.sold('v_wd', 'vip', jsonb_build_array(pg_temp.person('Wd Vlimit', 304))), 'H7 VIP at the counter for someone free on the website: as before');
select pg_temp.check(pg_temp.view('Wd') = 'other_record' and pg_temp.checkout('w3', array['Wd']) @> '{"status": "refused", "reason": "nothing_to_pay"}', 'H7 and the website charges them no second VIP');
select pg_temp.check((select x->>'ticket_guest_id' from jsonb_array_elements(pg_temp.entry()->'web_free') x where (x->>'guest_id')::uuid = (pg_temp.person_of('Wd')).free_guest_id) = pg_temp.guest('v_wd', 'Wd Vlimit')::text and pg_temp.listed('Wd Vlimit') = 2, 'H7 and the event''s page points out the free entry beside the ticket; nothing is cancelled by itself');
-- A Standard ticket and a website record of one person both standing (staff matched a held sign-up to them later).
update public.event_guests set customer_id = pg_temp.fx('ana') where id = (pg_temp.person_of('We')).free_guest_id;
update public.event_registration_people set customer_id = pg_temp.fx('ana') where id = (pg_temp.person_of('We')).id;
select pg_temp.check(pg_temp.view('We') = 'other_record' and pg_temp.checkout('w4', array['We']) @> jsonb_build_object('status', 'refused', 'reason', 'nothing_to_pay', 'person_ids', jsonb_build_array((pg_temp.person_of('We')).id)) and (pg_temp.o('w4')).id is null, 'H8 a Standard guest''s website link sells no VIP either');
select pg_temp.check(pg_temp.paid('w4', array['We']) @> '{"status": "needs_review"}' and (pg_temp.o('w4')).review_reason ~ '^Person 1 on this order has a Standard ticket already: refund this VIP payment' and pg_temp.invoices_of('w4') = 0 and (pg_temp.o('w4')).amount_paid_cents = 9400, 'H8 paid all the same, the payment is kept for a Manager, with no invoice');
select pg_temp.put('n8', pg_temp.n('ev'));
select pg_temp.check(pg_temp.make('manager', 'w4') @> '{"status": "needs_review"}' and (pg_temp.o('w4')).review_reason ~ 'has a Standard ticket already' and pg_temp.invoices_of('w4') = 0 and pg_temp.n('ev') = pg_temp.tx('n8') and pg_temp.listed('Anna Vlimit') = 1, 'H8 and Create invoices is refused too, so nobody is charged twice');
select pg_temp.check(pg_temp.ok(pg_temp.cancel('manager', 's_ana3')) and pg_temp.make('manager', 'w4') @> '{"status": "invoiced"}' and pg_temp.invoices_of('w4') = 1, 'H8 with the Standard ticket refunded instead, it goes through');
select pg_temp.check(pg_temp.web('live', 'event_info', '{}')->'event' @> '{"registration_open": true, "vip": {"on_sale": true, "price_cents": 9400}}' and not (pg_temp.web('live', 'event_info', '{}')::text ~* 'standard|upgrade"|"paid_entry'), 'H9 the website is told the same as before: free registration open, VIP S$94');
select pg_temp.check((pg_temp.call('staff', format('select public.event_guest_list(%L)', pg_temp.fx('ev')))->>'err') is null, 'H9 the guest list reads');

-- ═════ I The tickets on the event's page ═════
create function pg_temp.save_ev(key text, opts jsonb) returns jsonb language sql as
$$ select pg_temp.call(key, format('select to_jsonb(public.event_save(%L::jsonb))', (select jsonb_build_object('id', e.id, 'name', e.name, 'daily_start', e.daily_start, 'daily_end', e.daily_end,
     'days', (select jsonb_agg(jsonb_build_object('day', d.day) order by d.day) from public.event_days d where d.event_id = e.id), 'store_ids', jsonb_build_array(pg_temp.fx('store')), 'options', opts) from public.events e where e.id = pg_temp.fx('ev')))) $$;
create function pg_temp.opts(vip numeric, std numeric, up numeric) returns jsonb language sql as
$$ select jsonb_build_array(jsonb_build_object('id', pg_temp.fx('vip'), 'name', '3 Days', 'days_count', 3, 'price', vip), jsonb_build_object('id', pg_temp.fx('std'), 'name', 'Standard', 'days_count', 3, 'price', std),
     jsonb_build_object('id', pg_temp.fx('up'), 'name', 'VIP upgrade', 'days_count', 3, 'price', up)) $$;
select pg_temp.check(pg_temp.ok(pg_temp.save_ev('manager', pg_temp.opts(94, 10, 84))), 'I1 the event saved with its three tickets');
select pg_temp.check(pg_temp.save_ev('owner', o)->>'msg' ~ 'must cost the VIP price less the "Standard" price: ', 'I1 prices that do not add up are refused: ' || (o->0->>'price') || ', ' || (o->1->>'price') || ', ' || (o->2->>'price')) from unnest(array[pg_temp.opts(94, 12, 84), pg_temp.opts(94, 10, 80), pg_temp.opts(100, 10, 84)]) o;
select pg_temp.check(pg_temp.ok(pg_temp.save_ev('owner', pg_temp.opts(99, 12, 87))) and pg_temp.entry() @> '{"standard_price": 12, "upgrade_price": 87, "vip_price": 99}', 'I1 changed together, they go');
select pg_temp.check(pg_temp.ok(pg_temp.correct('staff', 's_fam', pg_temp.back('s_fam'))) and pg_temp.money('s_fam') = 'paid/30.00/30.00' and pg_temp.ok(pg_temp.save_ev('owner', pg_temp.opts(94, 10, 84))), 'I1 an invoice sold before keeps its price');
select pg_temp.check(pg_temp.save_ev('owner', jsonb_build_array(pg_temp.opts(94, 10, 84)->0))->>'msg' ~ '"Standard" is on INV-.* so they cannot be removed\. Take them off sale instead', 'I2 a page opened before they were added does not remove them');
select pg_temp.check((select count(*) from public.event_ticket_options where event_id = pg_temp.fx('ev')) = 3, 'I2 all three are there');
do $$ declare e uuid; begin  -- an event with paid entry that nobody bought: it can go whole
  perform set_config('request.jwt.claim.sub', pg_temp.fx('owner')::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  e := public.event_save(jsonb_build_object('name', 'ST561 Gone ' || pg_temp.tx('sfx'), 'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(5))), 'store_ids', jsonb_build_array(pg_temp.fx('store')),
         'options', jsonb_build_array(jsonb_build_object('name', 'S', 'days_count', 1, 'price', 10), jsonb_build_object('name', 'U', 'days_count', 1, 'price', 84))));
  insert into public.event_paid_entry select e, (select id from public.event_ticket_options where event_id = e and name = 'S'), (select id from public.event_ticket_options where event_id = e and name = 'U');
  insert into fx values ('gone', e);
end $$;
select pg_temp.check(pg_temp.call('owner', format('select to_jsonb(public.event_save(%L::jsonb))', (select jsonb_build_object('id', pg_temp.fx('gone'), 'name', 'ST561 Gone', 'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(5))), 'store_ids', jsonb_build_array(pg_temp.fx('store')),
    'options', jsonb_build_array(jsonb_build_object('id', o.id, 'name', 'S', 'days_count', 1, 'price', 10))) from public.event_ticket_options o where o.event_id = pg_temp.fx('gone') and o.name = 'S')))->>'msg' ~ '^The "U" ticket belongs to this event''s paid entry', 'I2 also when nobody has bought one');
do $$ begin delete from public.events where id = pg_temp.fx('gone'); end $$;
select pg_temp.check(not exists (select 1 from public.events where id = pg_temp.fx('gone')) and not exists (select 1 from public.event_paid_entry where event_id = pg_temp.fx('gone')), 'I2 an event deleted whole takes them with it');
-- Two records of one customer, each with a ticket, are merged (the server runs it for an Owner).
create function pg_temp.merge(keep text, gone text) returns jsonb language plpgsql as
$$begin
  perform set_config('request.jwt.claim.sub', pg_temp.fx('owner')::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  perform public.merge_customer_records(pg_temp.fx(keep), pg_temp.fx(gone), 'ST561 the same person', gen_random_uuid());
  set constraints all immediate; set constraints all deferred;
  return '{}';
exception when others then return jsonb_build_object('err', sqlstate, 'msg', sqlerrm); end$$;
do $$ declare a uuid; b uuid; begin
  insert into public.customers(full_name, phone) values ('Mia Vlimit', pg_temp.ph(60)) returning id into a; insert into public.customers(full_name, phone) values ('Mia Tan Vlimit', pg_temp.ph(61)) returning id into b;
  insert into fx values ('mia', a), ('mia2', b);
end $$;
select pg_temp.check(pg_temp.sold('s_mia', 'std', jsonb_build_array(pg_temp.person('Mia Vlimit', 60, pg_temp.fx('mia'), null, array[1])), pg_temp.fx('mia')) and pg_temp.sold('s_mia2', 'std', jsonb_build_array(pg_temp.person('Mia Tan Vlimit', 61, pg_temp.fx('mia2'), null, array[2])), pg_temp.fx('mia2'))
    and pg_temp.merge('mia', 'mia2') = '{}', 'I3 two customer records with a ticket each are still merged');
select pg_temp.check((select count(*) from public.event_guests where event_id = pg_temp.fx('ev') and customer_id = pg_temp.fx('mia') and status = 'registered') = 2 and pg_temp.ok(pg_temp.cancel('manager', 's_mia2')) and pg_temp.ok(pg_temp.set_days('staff', pg_temp.guest('s_mia', 'Mia Vlimit'), array[1, 2])), 'I3 and the second ticket can be refunded');

-- ═════ K Rarer ways in ═════
-- The VIP's 3-in-1 voucher given by hand, free, on the upgrade's invoice (as staff may with a VIP ticket today).
select pg_temp.check(pg_temp.sold('s_kit', 'std', jsonb_build_array(pg_temp.person('Kit Vlimit', 80, null, null, array[2])), pg_temp.fx('buyer'))
    and jsonb_typeof(pg_temp.sell('manager', 'u_kit', 'up', jsonb_build_array(pg_temp.person('Kit Vlimit', 80)), null, '{}', '{}',
      jsonb_build_array(jsonb_build_object('kind', 'voucher', 'voucher_id', pg_temp.fx('three'), 'quantity', 1, 'is_foc', true, 'foc_reason', 'Included with VIP · counter')))) = 'string'
    and pg_temp.ok(pg_temp.pay('staff', 'u_kit')) and pg_temp.money('u_kit') = 'paid/84.00/84.00', 'K1 an upgrade with the VIP voucher free on its invoice: S$84');
create function pg_temp.vouchers_of(tag text) returns text language sql as
$$ select coalesce(string_agg(v.status || ' ' || v.quantity, ', ' order by v.id), 'none') from public.invoice_benefit_values b join public.customer_reward_vouchers v on v.id = b.reward_voucher_id where b.invoice_id = pg_temp.fx(tag) $$;
select pg_temp.check(pg_temp.vouchers_of('u_kit') = 'held 1' and pg_temp.ok(pg_temp.cancel('manager', 'u_kit', 'refund_full')) and pg_temp.vouchers_of('u_kit') = 'revoked 1'
    and pg_temp.g(pg_temp.guest('s_kit', 'Kit Vlimit')) = 'registered 2' and pg_temp.listed('Kit Vlimit') = 1, 'K1 the upgrade refunded, the voucher is taken back and the Standard ticket stands');
-- A discount voucher on the whole invoice.
do $$ declare v uuid; begin
  insert into public.vouchers(name, code, voucher_kind, qty_type, selling_price, is_active, discount_amount, discount_category) values ('ST561 less ' || pg_temp.tx('sfx'), 'ST561L' || pg_temp.tx('sfx'), 'fixed_discount', 'unlimited', 0, true, 5, 'voucher') returning id into v;
  insert into public.voucher_store_prices(voucher_id, store_id, selling_price, available_at_store) values (v, pg_temp.fx('store'), 0, true);
  insert into fx values ('less', v);
end $$;
select pg_temp.check(pg_temp.sell('manager', 'x', 'std', jsonb_build_array(pg_temp.person('Dis Vlimit', 81)), null, '{}', jsonb_build_object('discount_voucher_id', pg_temp.fx('less')))->>'msg' ~ 'takes no discount, and a discount on the whole invoice would include it', 'K2 no discount voucher on the whole invoice either');
select pg_temp.check(pg_temp.sell('manager', 'x', 'std', jsonb_build_array(pg_temp.person('Dis Vlimit', 81)), null, jsonb_build_object('line_voucher_id', pg_temp.fx('less')))->>'msg' ~ '^A line voucher cannot discount an event ticket', 'K2 nor on the line, as with any ticket');
-- A ticket of another event made a Standard ticket of this one, and back.
select pg_temp.check(pg_temp.sold('o_move', 'other_vip', jsonb_build_array(pg_temp.person('Mov Vlimit', 82))), 'K3 a ticket of another event');
select pg_temp.put('mv_r', pg_temp.correct('manager', 'o_move', jsonb_set(pg_temp.back('o_move', 'std', jsonb_build_array(pg_temp.person('Mov Vlimit', 82, null, pg_temp.guest('o_move', 'Mov Vlimit'), array[3]))), '{0,unit_price}', '10'))::text);
select pg_temp.check(pg_temp.ok(pg_temp.tx('mv_r')::jsonb) and pg_temp.money('o_move') = 'paid/10.00/94.00' and (pg_temp.tx('mv_r')::jsonb->>'refund_due')::numeric = 84 and pg_temp.listed('Mov Vlimit') = 1 and pg_temp.listed('Mov Vlimit', 'other') = 0 and pg_temp.val(format('select days::text from (select string_agg((d.day - pg_temp.d(13))::text, '','') as days from public.event_guests g join public.event_guest_days d on d.guest_id = g.id where g.event_id = %L and g.name = ''Mov Vlimit'' and g.status = ''registered'') t', pg_temp.fx('ev'))) = '3', 'K3 corrected into a Standard ticket of this one: on its list once, on the day chosen, with S$84 to pay back');
-- VIP links asked for by email, and a bank transfer, by someone with a Standard ticket as well as a website entry.
select pg_temp.check(pg_temp.reg('live', f, 330 + n::int) @> '{"ok": true}', 'K4 signed up on the website: ' || f) from unnest(array['Xa', 'Xb']) with ordinality u(f, n);
update public.event_registration_people set customer_id = pg_temp.fx('mia') where id = (pg_temp.person_of('Xa')).id;  -- matched by staff to a customer with a Standard ticket
update public.event_guests set customer_id = pg_temp.fx('mia') where id = (pg_temp.person_of('Xa')).free_guest_id;
create function pg_temp.link(first text, ph int) returns text language plpgsql as
$$declare v jsonb; r uuid := gen_random_uuid(); begin
  v := pg_temp.call('service', format('select public.event_web_vip_link_request(%L, %L, %L::jsonb)', pg_temp.tx('hash:live'), r, jsonb_build_object('type', 'vip_link_request', 'event', pg_temp.tx('code'),
         'request', jsonb_build_object('phone', pg_temp.ph(ph), 'email', 'st561-' || lower(first) || '-' || lower(pg_temp.tx('sfx')) || '@example.com'))));
  return (v->>'status') || ' ' || coalesce((select q.outcome from public.event_vip_link_requests q where q.request_id = r), 'none');
end$$;
insert into public.event_vip_link_salt(salt) select 'st561-made-up-salt-for-a-throwaway-copy' where not exists (select 1 from public.event_vip_link_salt);
select pg_temp.check(pg_temp.link('Xa', 331) = 'received not_available' and pg_temp.link('Xb', 332) = 'received no_site', 'K4 "Get VIP" by email: nothing for someone with a Standard ticket; anyone else as before');
select pg_temp.check(pg_temp.set_limit('owner', 'ev', 14) @> '{"limit": 14}', 'K4 an Owner makes room');
select pg_temp.check(pg_temp.transfer('x1', array['Xa']) @> '{"status": "needs_review"}' and (pg_temp.o('x1')).review_reason ~ 'has a Standard ticket already: refund this VIP payment' and pg_temp.invoices_of('x1') = 0
    and pg_temp.transfer('x2', array['Xb']) @> '{"status": "recorded"}', 'K4 a bank transfer for VIP by a Standard guest waits for a Manager; anyone else''s as before');

-- ═════ L Commission, and payments that fail ═════
update public.app_settings set commission_tier1_own_rate = 15, commission_tier2_own_rate = 35, staff_commission_rate = 3 where id = true;
do $$ declare up uuid; aff uuid; a uuid; b uuid; begin
  insert into public.customers(full_name, phone) values ('Upline Vlimit', pg_temp.ph(440)) returning id into up;
  insert into public.customers(full_name, phone) values ('Affi Vlimit', pg_temp.ph(441)) returning id into aff;
  update public.customers set referred_by = up where id = aff;
  insert into public.customer_affiliates(customer_id, status, referral_code) values (up, 'active', 'SU' || pg_temp.tx('sfx')), (aff, 'active', 'SA' || pg_temp.tx('sfx'));
  insert into public.customers(full_name, phone) values ('Lia Vlimit', pg_temp.ph(442)) returning id into a;
  insert into public.customers(full_name, phone) values ('Leo Vlimit', pg_temp.ph(443)) returning id into b;
  update public.customers set referred_by = aff where id in (a, b);
  insert into fx values ('lia', a), ('leo', b);
end $$;
-- What an invoice earns now: the affiliate / the affiliate's own referrer / the store's staff together.
create function pg_temp.earns(tag text) returns text language sql as
$$ select concat_ws('/', coalesce((select sum(c.commission_amount) from public.commissions c where c.invoice_id = pg_temp.fx(tag) and c.tier = 'tier1' and c.status = 'earned'), 0),
                         coalesce((select sum(c.commission_amount) from public.commissions c where c.invoice_id = pg_temp.fx(tag) and c.tier = 'tier2' and c.status = 'earned'), 0),
                         coalesce((select sum(s.commission_amount) from public.staff_commissions s where s.invoice_id = pg_temp.fx(tag) and s.status = 'earned'), 0)) $$;
select pg_temp.check(pg_temp.set_limit('owner', 'ev', 30) @> '{"limit": 30}', 'L1 an Owner makes room');
select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 'c_std', 'std', jsonb_build_array(pg_temp.person('Lia Vlimit', 442, pg_temp.fx('lia'), null, array[1, 2])), pg_temp.fx('lia'))) = 'string' and pg_temp.earns('c_std') = '0/0/0',
  'L1 a Standard ticket earns nobody anything until it is paid');
select pg_temp.check(pg_temp.ok(pg_temp.pay('staff', 'c_std')) and pg_temp.earns('c_std') = '1.50/0.53/0.30', 'L1 paid, it earns on S$10, at the rates of any ticket: ' || pg_temp.earns('c_std'));
select pg_temp.check(pg_temp.sold('c_up', 'up', jsonb_build_array(pg_temp.person('Lia Vlimit', 442, pg_temp.fx('lia'))), pg_temp.fx('lia')) and pg_temp.earns('c_up') = '12.60/4.41/2.52' and pg_temp.earns('c_std') = '1.50/0.53/0.30',
  'L2 the upgrade earns on its S$84, and the S$10 is not counted again: ' || pg_temp.earns('c_up'));
select pg_temp.check(pg_temp.sold('c_vip', 'vip', jsonb_build_array(pg_temp.person('Leo Vlimit', 443, pg_temp.fx('leo'))), pg_temp.fx('leo')) and pg_temp.earns('c_vip') = '14.10/4.94/2.82', 'L2 together what one S$94 ticket earns: ' || pg_temp.earns('c_vip'));
select pg_temp.check(pg_temp.ok(pg_temp.cancel('manager', 'c_up', 'refund_full')) and pg_temp.earns('c_up') = '0/0/0' and pg_temp.earns('c_std') = '1.50/0.53/0.30', 'L3 the upgrade refunded, its commission is taken back and the Standard ticket''s stands');
select pg_temp.check(pg_temp.ok(pg_temp.cancel('manager', 'c_std', 'refund_full')) and pg_temp.earns('c_std') = '0/0/0' and pg_temp.listed('Lia Vlimit') = 0, 'L3 then the Standard ticket, and none is left');
-- A payment that does not go through at the counter: too much, or by a method no longer used.
create function pg_temp.pay_wrong(tag text, how text) returns jsonb language plpgsql as
$$declare v jsonb; pm uuid := pg_temp.fx('cash'); begin
  if how = 'method' then insert into public.payment_methods(name, is_active) values ('ST561 Old ' || gen_random_uuid(), false) returning id into pm; end if;
  v := pg_temp.call('staff', format('select public.record_invoice_settlement(%L, %L::jsonb, %L)', pg_temp.fx(tag), jsonb_build_object('arrangements', '[]'::jsonb, 'receipts',
         jsonb_build_array(jsonb_build_object('key', 'line-0', 'payment_method_id', pm, 'amount', case when how = 'amount' then 12 else 10 end, 'payment_date', public.sg_today()))), gen_random_uuid()));
  return v;
end$$;
select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 'c_fail', 'std', jsonb_build_array(pg_temp.person('Fay Vlimit', 444, null, null, array[2])))) = 'string', 'L4 a Standard ticket, not paid yet');
select pg_temp.check(pg_temp.pay_wrong('c_fail', how) ? 'err' and pg_temp.money('c_fail') = 'unpaid/10.00/0.00' and not exists (select 1 from public.invoice_payments where invoice_id = pg_temp.fx('c_fail'))
    and pg_temp.g(pg_temp.guest('c_fail', 'Fay Vlimit')) = 'registered 2', 'L4 a payment that fails (' || how || ') records nothing: the ticket stays unpaid, and she stays on the list') from unnest(array['amount', 'method']) how;
select pg_temp.check(pg_temp.sell('staff', 'x', 'up', jsonb_build_array(pg_temp.person('Fay Vlimit', 444)))->>'msg' ~ 'is not paid in full yet', 'L4 and she is sold no upgrade on it');
select pg_temp.check(pg_temp.ok(pg_temp.pay('staff', 'c_fail')) and pg_temp.money('c_fail') = 'paid/10.00/10.00' and pg_temp.val(format('select count(*) from public.invoice_payments where invoice_id = %L', pg_temp.fx('c_fail'))) = '1', 'L4 paid properly, once');
-- The last VIP place, held by a website checkout whose card payment fails (the website sends no payment then).
select pg_temp.check(pg_temp.reg('live', 'Yq', 445) @> '{"ok": true}' and pg_temp.set_limit('owner', 'ev', (select people + 1 from public.event_vip_count(pg_temp.fx('ev')))) ->> 'err' is null, 'L5 one VIP place left');
select pg_temp.check(not (pg_temp.checkout('y1', array['Yq']) ? 'err') and pg_temp.sold('c_last', 'up', jsonb_build_array(pg_temp.person('Fay Vlimit', 444))),
  'L5 while someone is paying for it on the website, the counter sells it all the same: nobody has paid for it yet (566, the owner, 22 Dec 2026)');
select pg_temp.check((select people from public.event_vip_count(pg_temp.fx('ev'))) = pg_temp.limit_is('ev') + 1, 'L5 whoever is still paying has no place any more');
select pg_temp.run_out('y1');
select pg_temp.check(pg_temp.invoices_of('y1') = 0 and (pg_temp.person_of('Yq')).vip_guest_id is null and pg_temp.listed('Yq Vlimit') = 1, 'L5 their payment fails: no invoice and no VIP, and their free entry stands');
select pg_temp.check((select people from public.event_vip_count(pg_temp.fx('ev'))) = pg_temp.limit_is('ev'), 'L5 and VIP is full');
select pg_temp.check(pg_temp.paid('y1', array['Yq']) @> '{"status": "needs_review"}' and (pg_temp.o('y1')).review_reason ~ 'VIP is full' and pg_temp.invoices_of('y1') = 0, 'L5 their payment after all that: kept for a Manager, with no invoice');
select pg_temp.check((select on_list from public.event_vip_count(pg_temp.fx('ev'))) <= pg_temp.limit_is('ev') and pg_temp.set_limit('owner', 'ev', 60) @> '{"limit": 60}', 'L5 and the guest list is within the limit');

-- ═════ M Only staff with access to the event upgrade ═════
-- At a store that is not the seminar's: its Manager (elsewhere), someone at its counter (counter), and someone who works at both stores (both).
do $$ declare u uuid; k text; x uuid; begin
  foreach k in array array['counter', 'both'] loop
    u := gen_random_uuid();
    insert into auth.users(id, email) values (u, 'st561-' || k || '-' || lower(pg_temp.tx('sfx')) || '@example.invalid');
    insert into public.profiles(id, full_name, email, role, is_active) values (u, 'ST561 ' || k, 'st561-' || k || '-' || lower(pg_temp.tx('sfx')) || '@example.invalid', 'staff', true);
    insert into fx values (k, u);
  end loop;
  insert into public.user_store_assignments(user_id, store_id) values (pg_temp.fx('counter'), pg_temp.fx('shop')), (pg_temp.fx('both'), pg_temp.fx('shop')), (pg_temp.fx('both'), pg_temp.fx('store'));
  insert into public.customers(full_name, phone) values ('Max Vlimit', pg_temp.ph(450)) returning id into x; insert into fx values ('max', x);
end $$;
create function pg_temp.sell_shop(key text, tag text, opt text, people jsonb, cust uuid default null) returns jsonb language plpgsql as
$$declare v jsonb; begin
  v := pg_temp.call(key, format('select to_jsonb(public.create_invoice_with_details(%L, %L, %L::jsonb, %L::jsonb))', pg_temp.fx('shop'), coalesce(cust, pg_temp.fx('buyer')),
         jsonb_build_array(pg_temp.line(opt, people)), jsonb_build_object('business_date', public.sg_today(), 'manual_discount', 0, 'request_id', gen_random_uuid())));
  if jsonb_typeof(v) = 'string' then perform pg_temp.putx(tag, (v #>> '{}')::uuid); end if;
  return v;
end$$;
create function pg_temp.cancel_shop(tag text) returns jsonb language plpgsql as
$$declare r jsonb; begin
  r := pg_temp.call('counter', format('select public.request_invoice_action_v2(%L, %L, %L::jsonb, %L, null, %L)', pg_temp.fx(tag), 'cancel', '[]', 'ST561 cancel', gen_random_uuid()));
  if r ? 'err' then return r; end if;
  return pg_temp.call('elsewhere', format('select public.resolve_invoice_action_v2(%L, true, %L, %L, %L::jsonb, null, %L)', r->>'request_id', 'ST561 cancelled', r->'plan'->>'plan_hash', '[]',
    (select paid_amount > 0 from public.invoices where id = pg_temp.fx(tag))));
end$$;
-- Refused for want of access, in the same words whoever it is about; and everything there is, to see that a refusal saved nothing.
create function pg_temp.denied(v jsonb) returns boolean language sql as
$$ select coalesce(v->>'err' = '42501' and v->>'msg' = 'Only staff with access to this event can sell or change its VIP upgrades. Ask one of them to do it.', false) $$;
create function pg_temp.whole() returns text language sql as
$$ select (select count(*) from public.invoices) || '/' || (select count(*) from public.invoice_items) || '/' || (select count(*) from public.audit_logs) || '/'
       || (select md5(string_agg(g::text, '|' order by g.id)) from public.event_guests g where g.event_id = pg_temp.fx('ev')) || '/' || pg_temp.n('ev') $$;
create function pg_temp.offered(key text, st text) returns text language sql as
$$ select string_agg(x->>'kind', ',' order by x->>'kind') from jsonb_array_elements(pg_temp.call(key, format('select public.event_ticket_options_for_sale(%L, %L)', pg_temp.fx(st), public.sg_today()))) x where (x->>'event_id')::uuid = pg_temp.fx('ev') $$;
create function pg_temp.up_of(nm text, ph int, tag text, cust uuid default null) returns jsonb language sql as $$ select pg_temp.person(nm, ph, cust, null, null, pg_temp.guest(tag, nm)) $$;

select pg_temp.check(jsonb_typeof(pg_temp.sell_shop('counter', 'm_max', 'std', jsonb_build_array(pg_temp.person('Max Vlimit', 450, pg_temp.fx('max'), null, array[2])), pg_temp.fx('max'))) = 'string'
    and pg_temp.ok(pg_temp.pay('counter', 'm_max')) and pg_temp.money('m_max') = 'paid/10.00/10.00', 'M1 a Standard ticket is sold at another store, by its own staff, as before');
select pg_temp.check(jsonb_typeof(pg_temp.sell_shop(k, t, 'std', jsonb_build_array(pg_temp.person(nm, ph, null, null, array[1])))) = 'string', 'M1 and so is ' || nm || '''s, by ' || k)
  from (values ('counter', 'm_moe', 'Moe Vlimit', 451), ('elsewhere', 'm_meg', 'Meg Vlimit', 452)) v(k, t, nm, ph);
select pg_temp.check(pg_temp.ok(pg_temp.pay('elsewhere', 'm_meg')) and pg_temp.ok(pg_temp.check_in(pg_temp.guest('m_max', 'Max Vlimit'), 2)), 'M1 one of them paid; and the seminar''s own staff check the other in');

select pg_temp.check(pg_temp.denied(pg_temp.std_pick(k, c, q)), 'M2 no Standard guest is named to ' || k || ': ' || w) from unnest(array['elsewhere', 'counter']) k,
  (values (null::uuid, null::text, 'asking for all'), (pg_temp.fx('max'), null, 'asking for their own customer'), (pg_temp.fx('ana'), null, 'asking for another customer'), (null, 'Max', 'asking by name'), (null, pg_temp.ph(450), 'asking by phone')) v(c, q, w);
select pg_temp.check((select string_agg(x->>'name', ',') from jsonb_array_elements(pg_temp.std_pick(k, null, 'Max')->'guests') x) = 'Max Vlimit', 'M2 and one is to ' || k) from unnest(array['both', 'staff', 'manager', 'owner', 'admin']) k;
select pg_temp.check(pg_temp.offered(k, st) = w, 'M3 the tickets offered to ' || k || ': ' || w) from (values ('elsewhere', 'shop', 'standard,vip'), ('counter', 'shop', 'standard,vip'),
  ('both', 'shop', 'standard,upgrade,vip'), ('staff', 'store', 'standard,upgrade,vip'), ('manager', 'store', 'standard,upgrade,vip'), ('owner', 'shop', 'standard,upgrade,vip'), ('admin', 'shop', 'standard,upgrade,vip')) v(k, st, w);

select pg_temp.put('m_before', pg_temp.whole());
select pg_temp.check(pg_temp.denied(pg_temp.sell_shop(k, 'x', 'up', jsonb_build_array(p), pg_temp.fx('max'))), 'M4 a new invoice, refused to ' || k || ': ' || w) from unnest(array['elsewhere', 'counter']) k, (values
  (pg_temp.up_of('Max Vlimit', 450, 'm_max', pg_temp.fx('max')), 'their own paid customer, with the guest record''s id'), (pg_temp.up_of('Hal Vlimit', 450, 's_fam'), 'someone of the seminar''s store, with the id'),
  (pg_temp.person('Max Vlimit', 450, pg_temp.fx('max')), 'by customer'), (pg_temp.person('Max Vlimit', 450), 'by phone and name'),
  (pg_temp.person('No Ticket Vlimit', 459), 'someone without a ticket, in the same words'), (pg_temp.person('Max Vlimit', 450, null, null, null, gen_random_uuid()), 'an id that is nobody''s, in the same words')) v(p, w);
select pg_temp.check(pg_temp.denied(pg_temp.correct(k, t, case when w ~ 'made' then pg_temp.back(t, 'up', jsonb_build_array(pg_temp.up_of('Max Vlimit', 450, 'm_max', pg_temp.fx('max')))) #- '{0,unit_price}'
      else pg_temp.back(t) || jsonb_build_array(pg_temp.line('up', jsonb_build_array(pg_temp.up_of('Max Vlimit', 450, 'm_max', pg_temp.fx('max'))))) end)), 'M4 an invoice edited, refused to ' || k || ': ' || w)
  from (values ('counter', 'm_moe', 'a line added, unpaid'), ('elsewhere', 'm_moe', 'a line added, unpaid'), ('counter', 'm_moe', 'its line made an upgrade'), ('counter', 'm_meg', 'a line added, paid'), ('elsewhere', 'm_meg', 'a line added, paid'), ('elsewhere', 'm_meg', 'its line made an upgrade, paid')) v(k, t, w);
select pg_temp.check(pg_temp.sell_shop(k, 'x', 'up', jsonb_build_array(pg_temp.person('Max Vlimit', 450, pg_temp.fx('max'), g)))->>'msg' = 'A person on this ticket line belongs to another ticket. Reload the invoice and try again.', 'M4 nor with the id given as the person''s own record, to ' || k || ': ' || w)
  from unnest(array['elsewhere', 'counter']) k, (values (pg_temp.guest('m_max', 'Max Vlimit'), 'a real one'), (gen_random_uuid(), 'nobody''s, in the same words')) v(g, w);
select pg_temp.check(pg_temp.whole() = pg_temp.tx('m_before') and pg_temp.g(pg_temp.guest('m_max', 'Max Vlimit')) = 'registered 2*', 'M4 and nothing was saved by any of it: no invoice, line, guest, VIP place or audit entry');

select pg_temp.check(jsonb_typeof(pg_temp.sell_shop('both', 'm_up', 'up', jsonb_build_array(pg_temp.up_of('Max Vlimit', 450, 'm_max', pg_temp.fx('max'))), pg_temp.fx('max'))) = 'string' and pg_temp.ok(pg_temp.pay('counter', 'm_up'))
    and pg_temp.money('m_up') = 'paid/84.00/84.00' and pg_temp.listed('Max Vlimit') = 1 and pg_temp.g(pg_temp.guest('m_up', 'Max Vlimit')) = 'registered 1,2*,3', 'M5 someone with access sells it at that store too: S$84 more, one guest, their check-in kept; the counter there takes the payment');
select pg_temp.check(pg_temp.ok(pg_temp.call(k, format('select public.correct_invoice(%L, %L::jsonb, %L::jsonb, %L, %L)', pg_temp.fx('m_up'), pg_temp.back('m_up'), jsonb_build_object('notes', 'ST561 by ' || k), 'ST561 a note', gen_random_uuid())))
    and pg_temp.val(format('select notes from public.invoices where id = %L', pg_temp.fx('m_up'))) = 'ST561 by ' || k and pg_temp.g(pg_temp.guest('m_up', 'Max Vlimit')) = 'registered 1,2*,3', 'M5 something else on that invoice corrected by ' || k || ', and the upgrade stands') from unnest(array['elsewhere', 'counter']) k;
select pg_temp.put('m_before', pg_temp.whole());
select pg_temp.check(pg_temp.denied(pg_temp.correct(k, 'm_up', case w when 'another name' then jsonb_set(pg_temp.back('m_up'), '{0,attendees,0,name}', '"Meg Vlimit"') when 'another phone' then jsonb_set(pg_temp.back('m_up'), '{0,attendees,0,phone}', to_jsonb(pg_temp.ph(452)))
      when 'someone added' then pg_temp.back('m_up', 'up', pg_temp.back('m_up')->0->'attendees' || jsonb_build_array(pg_temp.up_of('Meg Vlimit', 452, 'm_meg')))
      else pg_temp.back('m_up', 'up', jsonb_build_array(pg_temp.up_of('Meg Vlimit', 452, 'm_meg'))) end)), 'M6 the upgrade is not changed by ' || k || ': ' || w)
  from unnest(array['elsewhere', 'counter']) k, unnest(array['another name', 'another phone', 'someone added', 'someone else in their place']) w;
select pg_temp.check(pg_temp.whole() = pg_temp.tx('m_before'), 'M6 and nothing was saved by any of it');

select pg_temp.check(pg_temp.ok(pg_temp.cancel_shop('m_up')) and pg_temp.g(pg_temp.guest('m_max', 'Max Vlimit')) = 'registered 2*' and pg_temp.listed('Max Vlimit') = 1, 'M7 its own store cancels and refunds the upgrade as before: a Standard guest again');
select pg_temp.check(pg_temp.denied(pg_temp.reopen('elsewhere', 'm_up')) and pg_temp.g(pg_temp.guest('m_max', 'Max Vlimit')) = 'registered 2*' and pg_temp.money('m_up') like 'cancelled/%', 'M7 but its Manager does not bring it back');
select pg_temp.check(pg_temp.ok(pg_temp.reopen('owner', 'm_up')) and pg_temp.g(pg_temp.guest('m_max', 'Max Vlimit')) like 'cancelled (Upgraded to VIP)%' and pg_temp.listed('Max Vlimit') = 1, 'M7 an Owner does');
select pg_temp.check(pg_temp.ok(pg_temp.pay('counter', 'm_up')) and pg_temp.ok(pg_temp.correct('counter', 'm_up', jsonb_build_array(pg_temp.line('other_vip', jsonb_build_array(pg_temp.person('Max Vlimit', 450, pg_temp.fx('max'))))))) and pg_temp.g(pg_temp.guest('m_max', 'Max Vlimit')) = 'registered 2*'
    and pg_temp.listed('Max Vlimit') = 1, 'M7 and paid again, taking it off by correcting the invoice is, like cancelling, still open to that store''s own staff: a Standard guest again');
select pg_temp.check(pg_temp.denied(pg_temp.correct('counter', 'm_up', jsonb_build_array(pg_temp.line('up', jsonb_build_array(pg_temp.up_of('Max Vlimit', 450, 'm_max', pg_temp.fx('max'))))))) and pg_temp.g(pg_temp.guest('m_max', 'Max Vlimit')) = 'registered 2*', 'M7 but they cannot put it on again');

select pg_temp.check(pg_temp.sell_shop('counter', 'x', 'vip', jsonb_build_array(pg_temp.person('Meg Vlimit', 452)))->>'msg' ~ '^Meg Vlimit has a Standard ticket already \(.+\)\. Sell the VIP upgrade \(S\$84\) instead of the full VIP ticket, once that Standard ticket is paid\. Staff with access to this event do that: ask one of them\.$', 'M8 the full VIP ticket refused there says who sells the upgrade');
select pg_temp.check(pg_temp.sell('staff', 'x', 'vip', jsonb_build_array(pg_temp.person('Meg Vlimit', 452)))->>'msg' ~ 'once that Standard ticket is paid\.$', 'M8 and to the seminar''s own staff, as before');
select pg_temp.check(jsonb_typeof(pg_temp.sell_shop('counter', 'm_vip', 'vip', jsonb_build_array(pg_temp.person('Mel Vlimit', 453)))) = 'string' and pg_temp.listed('Mel Vlimit') = 1 and jsonb_typeof(pg_temp.sell_shop('counter', 'm_other', 'other_vip', jsonb_build_array(pg_temp.person('Mel Vlimit', 453)))) = 'string', 'M8 the full VIP ticket, and another event''s, are sold there as before');

delete from public.user_store_assignments where user_id = pg_temp.fx('both') and store_id = pg_temp.fx('store');
select pg_temp.check(pg_temp.denied(pg_temp.sell_shop('both', 'x', 'up', jsonb_build_array(pg_temp.up_of('Meg Vlimit', 452, 'm_meg')))) and pg_temp.denied(pg_temp.std_pick('both')) and pg_temp.offered('both', 'shop') = 'standard,vip', 'M9 someone taken off the seminar''s store can no more, from that moment, whatever their page still shows');
insert into public.event_stores(event_id, store_id) values (pg_temp.fx('ev'), pg_temp.fx('shop'));
select pg_temp.check(pg_temp.offered('counter', 'shop') = 'standard,upgrade,vip' and jsonb_typeof(pg_temp.sell_shop('counter', 'm_up2', 'up', jsonb_build_array(pg_temp.up_of('Meg Vlimit', 452, 'm_meg')))) = 'string' and pg_temp.listed('Meg Vlimit') = 1, 'M9 that store added to the seminar''s own: its counter upgrades too');
delete from public.event_stores where event_id = pg_temp.fx('ev') and store_id = pg_temp.fx('shop');

-- ═════ N A paid Standard ticket made VIP on its own invoice is an upgrade too ═════
-- The invoices are the other store's own, and so are counter (Staff) and elsewhere (its Manager).
insert into public.user_store_assignments(user_id, store_id) values (pg_temp.fx('both'), pg_temp.fx('store'));
create function pg_temp.no_turn(v jsonb) returns boolean language sql as
$$ select coalesce(v->>'err' = '42501' and v->>'msg' = 'Only staff with access to this event can turn a paid Standard ticket into VIP. Ask one of them to do it.', false) $$;
-- Its ticket line made VIP where it stands, as the form sends it: the new ticket's price is the database's to say.
create function pg_temp.turned(tag text, people jsonb default null) returns jsonb language sql as $$ select pg_temp.back(tag, 'vip', people) #- '{0,unit_price}' $$;
-- One of its ticket lines as it stands, people and all (for an invoice with more than one).
create function pg_temp.kept(tag text, opt text) returns jsonb language sql as
$$ select jsonb_agg(jsonb_build_object('kind', 'event_ticket', 'invoice_item_id', it.id, 'unit_price', it.unit_price, 'event_ticket_option_id', it.event_ticket_option_id, 'event_days', to_jsonb(it.event_days), 'quantity', it.quantity,
      'attendees', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('guest_id', g.id, 'name', g.name, 'phone', g.phone, 'customer_id', g.customer_id,
                      'days', (select jsonb_agg(d.day order by d.day) from public.event_guest_days d where d.guest_id = g.id))) order by g.line_position) from public.event_guests g where g.invoice_item_id = it.id and g.status = 'registered')))
     from public.invoice_items it where it.invoice_id = pg_temp.fx(tag) and it.event_ticket_option_id = pg_temp.fx(opt) $$;
create function pg_temp.vip_for(nm text, ph int) returns jsonb language sql as $$ select jsonb_build_array(pg_temp.line('vip', jsonb_build_array(pg_temp.person(nm, ph)))) $$;

select pg_temp.check(jsonb_typeof(pg_temp.sell_shop(k, t, 'std', p)) = 'string', 'N1 sold at the other store by ' || k || ': ' || t) from (values
  ('counter', 'n_ced', jsonb_build_array(pg_temp.person('Ced Vlimit', 460, null, null, array[1]))), ('elsewhere', 'n_cai', jsonb_build_array(pg_temp.person('Cai Vlimit', 461, null, null, array[1]))),
  ('counter', 'n_two', jsonb_build_array(pg_temp.person('Cyd Vlimit', 462, null, null, array[1]), pg_temp.person('Coe Vlimit', 463, null, null, array[2]))),
  ('counter', 'n_cas', jsonb_build_array(pg_temp.person('Cas Vlimit', 464, null, null, array[1]))), ('counter', 'n_cat', jsonb_build_array(pg_temp.person('Cat Vlimit', 465, null, null, array[1]))),
  ('counter', 'n_cor', jsonb_build_array(pg_temp.person('Cor Vlimit', 466, null, null, array[1]))), ('counter', 'n_cub', jsonb_build_array(pg_temp.person('Cub Vlimit', 467, null, null, array[1]))),
  ('counter', 'n_cog', jsonb_build_array(pg_temp.person('Cog Vlimit', 468, null, null, array[1])))) v(k, t, p);
select pg_temp.check(pg_temp.ok(pg_temp.pay('counter', t)), 'N1 and paid: ' || t) from unnest(array['n_ced', 'n_cai', 'n_two', 'n_cat', 'n_cor', 'n_cub', 'n_cog']) t;

select pg_temp.put('n_before', pg_temp.whole());
select pg_temp.check(pg_temp.no_turn(pg_temp.correct(k, t, l)), 'N2 refused to ' || k || ' on their own store''s paid invoice: ' || w) from unnest(array['counter', 'elsewhere']) k, (values
  ('n_ced', pg_temp.turned('n_ced'), 'the ticket changed to VIP (F5''s correction)'),
  ('n_ced', jsonb_set(pg_temp.turned('n_ced'), '{0,attendees,0,name}', '"Somebody Vlimit"'), 'the ticket changed, and the name with it'),
  ('n_ced', pg_temp.turned('n_ced', jsonb_build_array(pg_temp.person('Ced Vlimit', 460))), 'the ticket changed, the person typed again'),
  ('n_ced', pg_temp.turned('n_ced', jsonb_build_array(pg_temp.person('Dot Vlimit', 469))), 'the ticket changed, someone else typed'),
  ('n_ced', pg_temp.vip_for('Ced Vlimit', 460), 'the line replaced by a VIP one'),
  ('n_ced', pg_temp.vip_for('Dot Vlimit', 469), 'the line replaced by a VIP one for someone else'),
  ('n_two', pg_temp.vip_for('Cyd Vlimit', 462) || pg_temp.back('n_two', null, jsonb_build_array(pg_temp.back('n_two')->0->'attendees'->1)), 'one of two people moved to a VIP line, above'),
  ('n_two', pg_temp.back('n_two', null, jsonb_build_array(pg_temp.back('n_two')->0->'attendees'->1)) || pg_temp.vip_for('Cyd Vlimit', 462), 'one of two people moved to a VIP line, below'),
  ('n_ced', jsonb_build_array(pg_temp.back('n_ced', 'other_vip')->0 #- '{unit_price}') || pg_temp.vip_for('Ced Vlimit', 460), 'the ticket changed to another event''s, and a VIP line put on')) v(t, l, w);
select pg_temp.check(pg_temp.whole() = pg_temp.tx('n_before') and pg_temp.money('n_ced') = 'paid/10.00/10.00' and pg_temp.g(pg_temp.guest('n_ced', 'Ced Vlimit')) = 'registered 1', 'N2 and nothing was saved by any of it');

-- Nor by putting back a VIP guest the line had before it was a Standard one (never from the form: it sends only who is on the line).
select pg_temp.check(jsonb_typeof(pg_temp.sell_shop('counter', 'n_cos', 'vip', jsonb_build_array(pg_temp.person('Cos Vlimit', 476)))) = 'string', 'N2 a VIP ticket sold, unpaid');
select pg_temp.putx('n_cos_vip', pg_temp.guest('n_cos', 'Cos Vlimit'));
select pg_temp.check(pg_temp.ok(pg_temp.correct('counter', 'n_cos', pg_temp.back('n_cos', 'std', jsonb_build_array(pg_temp.person('Cot Vlimit', 477, null, null, array[1]))) #- '{0,unit_price}')) and pg_temp.money('n_cos') = 'unpaid/10.00/0.00', 'N2 made a Standard one for someone else');
select pg_temp.check(pg_temp.ok(pg_temp.pay('counter', 'n_cos')), 'N2 and paid');
select pg_temp.check(pg_temp.no_turn(pg_temp.correct(k, 'n_cos', pg_temp.turned('n_cos', jsonb_build_array(pg_temp.person('Cos Vlimit', 476, null, pg_temp.fx('n_cos_vip')))))) and pg_temp.money('n_cos') = 'paid/10.00/10.00', 'N2 and that VIP guest not put back by ' || k) from unnest(array['counter', 'elsewhere']) k;

-- In two corrections: the Standard ticket comes off first, as any ticket can (another event's in its place), then VIP goes on.
select pg_temp.check(pg_temp.ok(pg_temp.correct('counter', 'n_cat', jsonb_build_array(pg_temp.line('other_vip', jsonb_build_array(pg_temp.person('Cat Vlimit', 465)))))), 'N3 a paid Standard line replaced by another event''s');
select pg_temp.check(pg_temp.ok(pg_temp.correct('counter', 'n_ced', pg_temp.back('n_ced', 'other_vip') #- '{0,unit_price}')) and pg_temp.money('n_ced') = 'partially_paid/94.00/10.00', 'N3 and one changed to it where it stands');
select pg_temp.put('n_before', pg_temp.whole());
select pg_temp.check(pg_temp.no_turn(pg_temp.correct(k, t, l)), 'N3 then VIP refused to ' || k || ': ' || w) from unnest(array['counter', 'elsewhere']) k, (values
  ('n_cat', pg_temp.vip_for('Cat Vlimit', 465), 'in place of the replaced line'), ('n_cat', pg_temp.back('n_cat') || pg_temp.vip_for('Cat Vlimit', 465), 'beside it'),
  ('n_cat', pg_temp.back('n_cat') || pg_temp.vip_for('Dot Vlimit', 469), 'beside it, for someone else'), ('n_cat', pg_temp.turned('n_cat'), 'the new line changed'),
  ('n_ced', pg_temp.turned('n_ced'), 'the changed ticket changed again'), ('n_ced', pg_temp.vip_for('Ced Vlimit', 460), 'the changed line replaced')) v(t, l, w);
select pg_temp.check(pg_temp.whole() = pg_temp.tx('n_before'), 'N3 and nothing was saved by any of it');
select pg_temp.check(jsonb_typeof(pg_temp.sell_shop('counter', 'n_cat2', 'vip', jsonb_build_array(pg_temp.person('Cat Vlimit', 465)))) = 'string' and pg_temp.money('n_cat2') = 'unpaid/94.00/0.00' and pg_temp.listed('Cat Vlimit') = 1, 'N3 while the full VIP ticket on a new invoice is a new sale');

-- What staff without access do as before.
select pg_temp.check(pg_temp.ok(pg_temp.correct('counter', 'n_two', pg_temp.back('n_two') || pg_temp.vip_for('Don Vlimit', 470))) and pg_temp.money('n_two') = 'partially_paid/114.00/20.00' and pg_temp.listed('Don Vlimit') = 1
    and pg_temp.g(pg_temp.guest('n_two', 'Cyd Vlimit')) = 'registered 1' and pg_temp.g(pg_temp.guest('n_two', 'Coe Vlimit')) = 'registered 2', 'N4 a VIP ticket sold beside Standard ones that stay: S$94 more');
select pg_temp.check(pg_temp.no_turn(pg_temp.correct(k, 'n_two', jsonb_set(pg_temp.kept('n_two', 'std') #- '{0,attendees,0}', '{0,quantity}', '1') || pg_temp.vip_for('Cyd Vlimit', 462))), 'N4 but no Standard one made VIP as that one comes off: refused to ' || k) from unnest(array['counter', 'elsewhere']) k;
select pg_temp.check(pg_temp.ok(pg_temp.correct('counter', 'n_two', pg_temp.kept('n_two', 'std'))) and pg_temp.money('n_two') = 'paid/20.00/20.00' and pg_temp.listed('Don Vlimit') = 0, 'N4 that VIP ticket taken off again');
select pg_temp.check(pg_temp.ok(pg_temp.correct('counter', 'n_two', pg_temp.kept('n_two', 'std') || pg_temp.vip_for('Eve Vlimit', 475))) and pg_temp.money('n_two') = 'partially_paid/114.00/20.00' and pg_temp.listed('Eve Vlimit') = 1, 'N4 and one sold to someone else');
select pg_temp.check(pg_temp.ok(pg_temp.correct('elsewhere', 'n_cai', jsonb_set(jsonb_set(pg_temp.back('n_cai'), '{0,attendees,0,name}', '"Caius Vlimit"'), '{0,attendees,0,days}', jsonb_build_array(pg_temp.d(15), pg_temp.d(16)))))
    and pg_temp.money('n_cai') = 'paid/10.00/10.00' and pg_temp.g(pg_temp.guest('n_cai', 'Caius Vlimit')) = 'registered 2,3', 'N4 a paid Standard ticket corrected: the name and the days');
select pg_temp.check(pg_temp.ok(pg_temp.correct('counter', 'n_cai', jsonb_build_array(pg_temp.line('std', jsonb_build_array(pg_temp.person('Caius Vlimit', 461, null, null, array[2])))) || pg_temp.vip_for('Dez Vlimit', 471)))
    and pg_temp.listed('Caius Vlimit') = 1 and pg_temp.listed('Dez Vlimit') = 1 and pg_temp.money('n_cai') = 'partially_paid/104.00/10.00', 'N4 its line taken off and put on again, with a VIP ticket sold to someone else in the same correction');
select pg_temp.check(pg_temp.ok(pg_temp.correct('counter', 'n_cas', pg_temp.turned('n_cas'))) and pg_temp.money('n_cas') = 'unpaid/94.00/0.00' and pg_temp.listed('Cas Vlimit') = 1, 'N4 before anything is paid a wrong ticket is put right: the full S$94 to pay');
select pg_temp.check(jsonb_typeof(pg_temp.sell_shop('counter', 'n_cil', 'std', jsonb_build_array(pg_temp.person('Cil Vlimit', 473, null, null, array[1])))) = 'string', 'N4 a Standard ticket sold');
select pg_temp.check(pg_temp.ok(pg_temp.correct('counter', 'n_cil', jsonb_build_array(pg_temp.line('other_vip', jsonb_build_array(pg_temp.person('Cil Vlimit', 473)))))), 'N4 taken off before anything was paid');
select pg_temp.check(pg_temp.ok(pg_temp.pay('counter', 'n_cil')), 'N4 and the invoice paid since');
select pg_temp.check(pg_temp.ok(pg_temp.correct('counter', 'n_cil', pg_temp.back('n_cil') || pg_temp.vip_for('Cil Vlimit', 473))) and pg_temp.money('n_cil') = 'partially_paid/188.00/94.00', 'N4 VIP for them there is a new sale: no S$10 was ever paid');
select pg_temp.check(pg_temp.ok(pg_temp.cancel_shop('n_cog')) and pg_temp.listed('Cog Vlimit') = 0, 'N4 a Standard ticket cancelled and paid back');
select pg_temp.check(pg_temp.no_turn(pg_temp.correct('elsewhere', 'n_cog', pg_temp.turned('n_cog', jsonb_build_array(pg_temp.person('Cog Vlimit', 468))))), 'N4 that cancelled invoice is not made a VIP one by its Manager (they could reopen it)');
select pg_temp.check(jsonb_typeof(pg_temp.sell_shop('counter', 'n_cog2', 'vip', jsonb_build_array(pg_temp.person('Cog Vlimit', 468)))) = 'string' and pg_temp.money('n_cog2') = 'unpaid/94.00/0.00' and pg_temp.listed('Cog Vlimit') = 1, 'N4 and the full VIP ticket sold to them on a new invoice');

-- With access, on that store's invoices too.
select pg_temp.check(pg_temp.ok(pg_temp.correct('both', 'n_cor', pg_temp.turned('n_cor'))) and pg_temp.money('n_cor') = 'partially_paid/94.00/10.00' and pg_temp.g(pg_temp.guest('n_cor', 'Cor Vlimit')) = 'registered 1,2,3' and pg_temp.listed('Cor Vlimit') = 1,
  'N5 staff with access change the ticket: S$94 with S$10 paid, S$84 to pay');
select pg_temp.check(pg_temp.ok(pg_temp.correct('owner', 'n_cub', pg_temp.vip_for('Cub Vlimit', 467))) and pg_temp.money('n_cub') = 'partially_paid/94.00/10.00' and pg_temp.listed('Cub Vlimit') = 1, 'N5 an Owner replaces the line: the same');
select pg_temp.check(pg_temp.ok(pg_temp.call('counter', format('select public.record_invoice_settlement(%L, %L::jsonb, %L)', pg_temp.fx('n_cub'), jsonb_build_object('arrangements', '[]'::jsonb, 'receipts',
    jsonb_build_array(jsonb_build_object('key', 'line-0', 'payment_method_id', pg_temp.fx('cash'), 'amount', 84, 'payment_date', public.sg_today()))), gen_random_uuid()))) and pg_temp.money('n_cub') = 'paid/94.00/94.00', 'N5 that store''s counter takes the S$84');
select pg_temp.check(pg_temp.ok(pg_temp.correct(k, 'n_cub', jsonb_set(pg_temp.back('n_cub'), '{0,attendees,0,name}', to_jsonb(nm)))) and pg_temp.listed(nm) = 1, 'N5 and ' || k || ' there puts the VIP''s name right') from (values ('counter', 'Cubby Vlimit'), ('elsewhere', 'Cub Vlimit')) v(k, nm);
select pg_temp.check(pg_temp.ok(pg_temp.correct('counter', 'n_cub', pg_temp.vip_for('Cub Vlimit', 467))) and pg_temp.money('n_cub') = 'paid/94.00/94.00' and pg_temp.listed('Cub Vlimit') = 1, 'N5 takes the VIP line off and puts it on again');
select pg_temp.check(pg_temp.ok(pg_temp.correct('counter', 'n_cub', pg_temp.back('n_cub') || pg_temp.vip_for('Dov Vlimit', 474))) and pg_temp.money('n_cub') = 'partially_paid/188.00/94.00' and pg_temp.listed('Dov Vlimit') = 1, 'N5 and sells a VIP ticket to someone else on it');
select pg_temp.check(pg_temp.sold('n_cot', 'std', jsonb_build_array(pg_temp.person('Cot Vlimit', 472, null, null, array[1]))) and pg_temp.ok(pg_temp.correct('staff', 'n_cot', pg_temp.vip_for('Cot Vlimit', 472))) and pg_temp.money('n_cot') = 'partially_paid/94.00/10.00',
  'N5 and so do the seminar''s own Staff, on their own store''s invoice');
delete from public.user_store_assignments where user_id = pg_temp.fx('both') and store_id = pg_temp.fx('store');
select pg_temp.check(pg_temp.no_turn(pg_temp.correct('both', 'n_two', pg_temp.vip_for('Coe Vlimit', 463))), 'N6 someone taken off the seminar''s store can no more');

-- ═════ P Let in free: FOC on the Standard ticket ═════
-- With the FOC the app has: on the sale, by Make FOC and Remove FOC on the invoice, completed by Confirm FOC, or by a correction.
create function pg_temp.free(key text, tag text, people jsonb, cust uuid default null, others jsonb default '[]') returns jsonb language sql as
$$ select pg_temp.sell(key, tag, 'std', people, cust, jsonb_build_object('foc_quantity', jsonb_array_length(people), 'foc_reason', 'ST561 guest of the house'), '{}', others) $$;
create function pg_temp.free_shop(key text, tag text, people jsonb) returns jsonb language plpgsql as
$$declare v jsonb; begin
  v := pg_temp.call(key, format('select to_jsonb(public.create_invoice_with_details(%L, %L, %L::jsonb, %L::jsonb))', pg_temp.fx('shop'), pg_temp.fx('buyer'),
         jsonb_build_array(pg_temp.line('std', people) || jsonb_build_object('foc_quantity', jsonb_array_length(people), 'foc_reason', 'ST561 guest of the house')),
         jsonb_build_object('business_date', public.sg_today(), 'manual_discount', 0, 'request_id', gen_random_uuid())));
  if jsonb_typeof(v) = 'string' then perform pg_temp.putx(tag, (v #>> '{}')::uuid); end if;
  return v;
end$$;
create function pg_temp.confirm(key text, tag text) returns jsonb language sql as $$ select pg_temp.call(key, format('select public.confirm_foc_invoice(%L, null)', pg_temp.fx(tag))) $$;
create function pg_temp.make_foc(key text, tag text, n int default null) returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.apply_line_foc(%L, %L, null, %L)', pg_temp.item(tag), n, 'ST561 guest of the house')) $$;
create function pg_temp.un_foc(key text, tag text) returns jsonb language sql as $$ select pg_temp.call(key, format('select public.remove_line_foc(%L, %L)', pg_temp.item(tag), 'ST561 pays after all')) $$;
-- The invoice's ticket line as a correction sends it back, FOC and all.
create function pg_temp.back_foc(tag text, people jsonb default null) returns jsonb language sql as
$$ select jsonb_set(jsonb_set(b, '{0,foc_quantity}', b->0->'quantity'), '{0,foc_reason}', '"ST561 guest of the house"') from pg_temp.back(tag, null, people) b $$;
-- Who the event's page says came in free; the VIP people now; the Standard record a VIP one stands on.
create function pg_temp.came_free(key text default 'staff') returns text language sql as
$$ select coalesce(string_agg(g.name, ', ' order by g.name), '-') from jsonb_array_elements_text(pg_temp.entry(key)->'foc') f join public.event_guests g on g.id = f::uuid $$;
create function pg_temp.vips() returns int language sql as $$ select people from public.event_vip_count(pg_temp.fx('ev')) $$;
create function pg_temp.stands_on(tag text, nm text) returns uuid language sql as $$ select upgrade_of from public.event_guests where id = pg_temp.guest(tag, nm) $$;
create function pg_temp.free_words(nm text) returns text language sql as
$$ select '^' || nm || ' came in free \(FOC, .+\), so they pay the full VIP price of S\$94: sell them the VIP ticket, under the same name and phone\.$' $$;

select pg_temp.put('p_vips', pg_temp.vips()::text);
select pg_temp.check(jsonb_typeof(pg_temp.free(k, 'p_' || k, jsonb_build_array(pg_temp.person('Pf ' || initcap(k), h, null, null, array[1, 2])))) = 'string' and pg_temp.money('p_' || k) = 'unpaid/0.00/0.00'
    and pg_temp.g(pg_temp.guest('p_' || k, 'Pf ' || initcap(k))) = 'registered 1,2', 'P1 a Standard ticket given free on the sale, by ' || k || ': nothing to pay, on the list for the days chosen')
  from (values ('staff', 500), ('manager', 501), ('owner', 502), ('admin', 503)) v(k, h);
select pg_temp.check(pg_temp.ok(pg_temp.confirm('staff', 'p_' || k)) and pg_temp.money('p_' || k) = 'completed_foc/0.00/0.00' and pg_temp.listed('Pf ' || initcap(k)) = 1, 'P1 and completed as FOC, with no payment: ' || k) from unnest(array['staff', 'manager', 'owner', 'admin']) k;
select pg_temp.check(pg_temp.came_free() = 'Pf Admin, Pf Manager, Pf Owner, Pf Staff', 'P1 the event''s page has who came in free: ' || pg_temp.came_free());
select pg_temp.check((select it.foc_reason || '/' || (it.foc_by = pg_temp.fx('staff')) || '/' || it.foc_amount || '/' || it.unit_price from public.invoice_items it where it.id = pg_temp.item('p_staff')) = 'ST561 guest of the house/true/10.00/10.00', 'P1 its invoice has the reason, who gave it, and the S$10 it is worth');
select pg_temp.check(pg_temp.vips()::text = pg_temp.tx('p_vips') and pg_temp.call('staff', format('select public.event_vip_gift_give(%L, %L, null, %L)', pg_temp.guest('p_staff', 'Pf Staff'), pg_temp.fx('socks'), gen_random_uuid()))->>'msg' = 'Pf Staff is not a VIP guest', 'P1 it is no VIP: no place, no gift');
select pg_temp.check(pg_temp.ok(pg_temp.check_in(pg_temp.guest('p_owner', 'Pf Owner'), 2)) and pg_temp.ok(pg_temp.set_days('staff', pg_temp.guest('p_owner', 'Pf Owner'), array[2, 3])) and pg_temp.g(pg_temp.guest('p_owner', 'Pf Owner')) = 'registered 2*,3', 'P1 they check in, and their days are changed, as with any Standard ticket');

select pg_temp.put('s', pg_temp.state());
select pg_temp.check(pg_temp.free(k, 'x', jsonb_build_array(pg_temp.person('Pf Nobody', 509)))->>'err' is not null, 'P2 not given by who cannot sell here: ' || k) from unnest(array['stock', 'elsewhere', 'left', 'customer', 'anon']) k;
select pg_temp.check(pg_temp.sell('owner', 'x', 'std', jsonb_build_array(pg_temp.person('Pf Nobody', 509)), null, '{"foc_quantity": 1}')->>'msg' ~* 'reason', 'P2 nor without a reason');
select pg_temp.check(pg_temp.sell(k, 'x', 'std', jsonb_build_array(pg_temp.person('Pf Nobody', 509), pg_temp.person('Pf Pays', 510)), null, '{"foc_quantity": 1, "foc_reason": "ST561 one of two"}')->>'msg'
    = 'FOC on the "Standard" ticket is for everyone on its line. Put the people who pay on a line of their own.', 'P2 nor for one of two people on a line, by ' || k) from unnest(array['staff', 'owner']) k;
select pg_temp.check(pg_temp.free('owner', 'x', jsonb_build_array(pg_temp.person(nm, h)))->>'msg' ~ m, 'P2 nor to someone on the list already: ' || nm) from (values ('Pf Staff', 500, '^Pf Staff has a Standard ticket already'), ('Mel Vlimit', 453, '^Mel Vlimit is VIP already'),
  ('Yq Vlimit', 445, '^Yq Vlimit is on the guest list already: they signed up free on the website')) v(nm, h, m);
select pg_temp.check(pg_temp.state() = pg_temp.tx('s'), 'P2 and nothing was kept of any of them');

-- Free and paid people on one invoice, each on a line of their own.
select pg_temp.check(jsonb_typeof(pg_temp.free('staff', 'p_mix', jsonb_build_array(pg_temp.person('Pip Vlimit', 511, null, null, array[1])), null, jsonb_build_array(pg_temp.line('std', jsonb_build_array(pg_temp.person('Pam Vlimit', 512, null, null, array[3])))))) = 'string'
    and pg_temp.money('p_mix') = 'unpaid/10.00/0.00' and pg_temp.ok(pg_temp.pay('staff', 'p_mix')) and pg_temp.money('p_mix') = 'paid/10.00/10.00', 'P3 one free and one who pays, on one invoice: S$10');
select pg_temp.check(pg_temp.came_free() ~ 'Pip Vlimit' and pg_temp.came_free() !~ 'Pam Vlimit', 'P3 and the event''s page knows which is which');
select pg_temp.check(pg_temp.sell('owner', 'x', 'up', jsonb_build_array(pg_temp.up_of('Pip Vlimit', 511, 'p_mix')))->>'msg' ~ pg_temp.free_words('Pip Vlimit') and pg_temp.sold('p_pam_up', 'up', jsonb_build_array(pg_temp.up_of('Pam Vlimit', 512, 'p_mix'))), 'P3 S$84 makes VIP of the one who paid, not of the other');

-- Make FOC and Remove FOC on the invoice.
select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 'p_two', 'std', jsonb_build_array(pg_temp.person('Pat Vlimit', 513, null, null, array[1]), pg_temp.person('Pet Vlimit', 514, null, null, array[2])))) = 'string', 'P4 two Standard tickets on one line, not paid yet');
select pg_temp.check(pg_temp.make_foc('staff', 'p_two', 1)->>'msg' = 'FOC on the "Standard" ticket is for everyone on its line. Put the people who pay on a line of their own.' and pg_temp.money('p_two') = 'unpaid/20.00/0.00', 'P4 Make FOC for one of them is refused');
select pg_temp.check(pg_temp.make_foc(k, 'p_two')->>'err' is not null, 'P4 and for both, to ' || k) from unnest(array['stock', 'elsewhere', 'left', 'customer', 'anon']) k;
select pg_temp.check(pg_temp.ok(pg_temp.make_foc('staff', 'p_two')) and pg_temp.money('p_two') = 'unpaid/0.00/0.00' and pg_temp.came_free() ~ 'Pat Vlimit, Pet Vlimit' and pg_temp.g(pg_temp.guest('p_two', 'Pat Vlimit')) = 'registered 1', 'P4 for both it is given: nothing to pay, and their days are as they were');
select pg_temp.check(pg_temp.ok(pg_temp.un_foc('staff', 'p_two')) and pg_temp.money('p_two') = 'unpaid/20.00/0.00' and pg_temp.came_free() !~ 'Pat Vlimit', 'P4 Remove FOC: S$20 to pay again');
select pg_temp.check(pg_temp.ok(pg_temp.pay('staff', 'p_two')) and pg_temp.make_foc('owner', 'p_two')->>'msg' = 'FOC cannot be changed on a paid invoice' and pg_temp.sold('p_pat_up', 'up', jsonb_build_array(pg_temp.up_of('Pat Vlimit', 513, 'p_two'))), 'P4 paid, it stays paid, and is upgraded for S$84 as any');

-- Someone who came in free wants VIP: the full S$94, and one guest all the same.
select pg_temp.check(jsonb_typeof(pg_temp.free('staff', 'p_pia', jsonb_build_array(pg_temp.person('Pia Vlimit', 515, null, null, array[1, 2])))) = 'string' and pg_temp.ok(pg_temp.confirm('staff', 'p_pia')) and pg_temp.ok(pg_temp.check_in(pg_temp.guest('p_pia', 'Pia Vlimit'), 1))
    and pg_temp.ok(pg_temp.call('staff', format('select public.event_staff_note_save(%L, %L, %L, 0)', pg_temp.guest('p_pia', 'Pia Vlimit'), pg_temp.d(14), 'ST561 free note')))
    and pg_temp.ok(pg_temp.call('staff', format('select public.event_planning_save(%L, %L, 0, null)', pg_temp.guest('p_pia', 'Pia Vlimit'), '{"food": "vegan"}'))), 'P5 she came in free, has checked in, and has a note and planning answers');
select pg_temp.check((pg_temp.std_pick('staff', null, 'pia')->'guests'->0->>'problem') ~ pg_temp.free_words('Pia Vlimit'), 'P5 the list to choose an upgrade from says: the full price');
select pg_temp.put('s', pg_temp.state());
select pg_temp.check(pg_temp.sell(k, 'x', 'up', jsonb_build_array(p))->>'msg' ~ pg_temp.free_words('Pia Vlimit'), 'P5 S$84 is refused, by ' || k || ': ' || w) from unnest(array['staff', 'owner']) k,
  (values (pg_temp.up_of('Pia Vlimit', 515, 'p_pia'), 'chosen from the list'), (pg_temp.person('Pia Vlimit', 515), 'typed')) v(p, w);
select pg_temp.check(pg_temp.state() = pg_temp.tx('s'), 'P5 and nothing was kept of it');
select pg_temp.put('p_vips', pg_temp.vips()::text);
select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 'p_pia_vip', 'vip', jsonb_build_array(pg_temp.person('Pia Vlimit', 515)))) = 'string' and pg_temp.money('p_pia_vip') = 'unpaid/94.00/0.00', 'P6 the full VIP ticket is sold to her: S$94');
select pg_temp.check(pg_temp.listed('Pia Vlimit') = 1 and pg_temp.g(pg_temp.guest('p_pia', 'Pia Vlimit')) = 'cancelled (Upgraded to VIP) 1*,2' and pg_temp.g(pg_temp.guest('p_pia_vip', 'Pia Vlimit')) = 'registered 1*,2,3' and pg_temp.vips() = pg_temp.tx('p_vips')::int + 1, 'P6 she is on the list once, VIP, with the day she came; one VIP place');
select pg_temp.check((select string_agg(note, '') from public.event_guest_staff_notes where guest_id = pg_temp.guest('p_pia_vip', 'Pia Vlimit')) = 'ST561 free note' and exists (select 1 from public.event_planning_answers where guest_id = pg_temp.guest('p_pia_vip', 'Pia Vlimit'))
    and (select count(*) from public.audit_logs where record_id = pg_temp.guest('p_pia', 'Pia Vlimit') and action = 'event_guest_upgraded' and new_data->>'after_foc' = 'true') = 1, 'P6 her note and answers are with her, and the audit log has it');
select pg_temp.check((select x->>'standard_foc' || '/' || (x->>'standard_paid') from jsonb_array_elements(pg_temp.entry()->'upgrades') x where x->>'guest_id' = pg_temp.guest('p_pia_vip', 'Pia Vlimit')::text) = 'true/false'
    and (select x->>'standard_foc' from jsonb_array_elements(pg_temp.entry()->'upgrades') x where x->>'guest_id' = pg_temp.guest('p_pam_up', 'Pam Vlimit')::text) = 'false', 'P6 the event''s page tells her free ticket from a paid one');
select pg_temp.check(pg_temp.ok(pg_temp.pay('staff', 'p_pia_vip')) and pg_temp.money('p_pia_vip') = 'paid/94.00/94.00' and pg_temp.money('p_pia') = 'completed_foc/0.00/0.00' and pg_temp.ok(pg_temp.call('staff', format('select public.event_vip_gift_give(%L, %L, null, %L)', pg_temp.guest('p_pia_vip', 'Pia Vlimit'), pg_temp.fx('socks'), gen_random_uuid()))), 'P6 paid, with the VIP gift');
select pg_temp.put('s', pg_temp.state());
select pg_temp.check(pg_temp.sell('owner', 'x', o, jsonb_build_array(pg_temp.person('Pia Vlimit', 515)))->>'msg' ~ m, 'P6 she is sold no other: ' || o) from (values ('vip', '^Pia Vlimit is VIP already'), ('std', '^Pia Vlimit is VIP already'), ('up', '^Pia Vlimit has no Standard ticket found')) v(o, m);
select pg_temp.check(pg_temp.free('owner', 'x', jsonb_build_array(pg_temp.person('Pia Vlimit', 515)))->>'msg' ~ '^Pia Vlimit is VIP already' and pg_temp.state() = pg_temp.tx('s'), 'P6 nor another free one');

-- Her VIP ticket ends, or her free one does.
select pg_temp.check(pg_temp.ok(pg_temp.cancel('manager', 'p_pia_vip')) and pg_temp.listed('Pia Vlimit') = 1 and pg_temp.g(pg_temp.guest('p_pia', 'Pia Vlimit')) = 'registered 1*,2' and pg_temp.vips() = pg_temp.tx('p_vips')::int, 'P7 the VIP ticket cancelled and paid back: her free ticket stands again, with her check-in');
select pg_temp.check((select string_agg(note, '') from public.event_guest_staff_notes where guest_id = pg_temp.guest('p_pia', 'Pia Vlimit')) = 'ST561 free note' and exists (select 1 from public.event_planning_answers where guest_id = pg_temp.guest('p_pia', 'Pia Vlimit')), 'P7 and with her note and answers');
select pg_temp.check(pg_temp.ok(pg_temp.reopen('manager', 'p_pia_vip')) and pg_temp.listed('Pia Vlimit') = 1 and pg_temp.g(pg_temp.guest('p_pia', 'Pia Vlimit')) like 'cancelled (Upgraded to VIP)%' and pg_temp.stands_on('p_pia_vip', 'Pia Vlimit') = pg_temp.guest('p_pia', 'Pia Vlimit'), 'P7 reopened, she is VIP again, once');
select pg_temp.check(pg_temp.plan_block('p_pia', 'cancel') is null and pg_temp.ok(pg_temp.cancel('manager', 'p_pia')) and pg_temp.money('p_pia') like 'cancelled/%' and pg_temp.listed('Pia Vlimit') = 1 and pg_temp.g(pg_temp.guest('p_pia_vip', 'Pia Vlimit')) = 'registered 1*,2,3',
  'P7 her free ticket can be cancelled while she is VIP: she paid the full price');
select pg_temp.check(pg_temp.ok(pg_temp.cancel('manager', 'p_pia_vip')) and pg_temp.listed('Pia Vlimit') = 0 and pg_temp.g(pg_temp.guest('p_pia', 'Pia Vlimit')) like 'cancelled (Invoice cancelled or refunded)%', 'P7 then the VIP one too: she is off the list');
select pg_temp.check(pg_temp.ok(pg_temp.reopen('manager', 'p_pia_vip')) and pg_temp.listed('Pia Vlimit') = 1 and pg_temp.stands_on('p_pia_vip', 'Pia Vlimit') is null, 'P7 her VIP ticket reopened stands on its own');
select pg_temp.check(pg_temp.reopen('manager', 'p_pia')->>'msg' ~ '^Pia Vlimit is VIP already', 'P7 and the free one is not reopened beside it');
select pg_temp.check(jsonb_typeof(pg_temp.free('staff', 'p_pom', jsonb_build_array(pg_temp.person('Pom Vlimit', 516)))) = 'string' and pg_temp.ok(pg_temp.confirm('staff', 'p_pom')) and pg_temp.sold('p_pom_vip', 'vip', jsonb_build_array(pg_temp.person('Pom Vlimit', 516))), 'P7 someone else free, then VIP');
select pg_temp.check(pg_temp.ok(pg_temp.correct('manager', 'p_pom', jsonb_build_array(pg_temp.line('other_vip', jsonb_build_array(pg_temp.person('Pom Vlimit', 516)))))) and pg_temp.listed('Pom Vlimit') = 1 and pg_temp.ok(pg_temp.cancel('manager', 'p_pom_vip')) and pg_temp.listed('Pom Vlimit') = 0,
  'P7 the free ticket taken off its invoice while they are VIP does not come back when the VIP one goes');
select pg_temp.check(jsonb_typeof(pg_temp.free('staff', 'p_pen', jsonb_build_array(pg_temp.person('Pen Vlimit', 528)))) = 'string' and jsonb_typeof(pg_temp.sell('staff', 'p_pen_vip', 'vip', jsonb_build_array(pg_temp.person('Pen Vlimit', 528)))) = 'string'
    and pg_temp.ok(pg_temp.call('staff', format('select to_jsonb(public.delete_invoice(%L, %L)::text)', pg_temp.fx('p_pen'), 'ST561 by mistake'))) and pg_temp.listed('Pen Vlimit') = 1
    and pg_temp.ok(pg_temp.call('staff', format('select to_jsonb(public.delete_invoice(%L, %L)::text)', pg_temp.fx('p_pen_vip'), 'ST561 by mistake'))) and pg_temp.listed('Pen Vlimit') = 0, 'P7 both deleted unpaid, the free one first: off the list');

-- What was free stays free, and what was paid stays paid, while a VIP ticket stands on it.
select pg_temp.check(jsonb_typeof(pg_temp.free('staff', 'p_poe', jsonb_build_array(pg_temp.person('Poe Vlimit', 517)))) = 'string' and jsonb_typeof(pg_temp.sell('staff', 'p_poe_vip', 'vip', jsonb_build_array(pg_temp.person('Poe Vlimit', 517)))) = 'string' and pg_temp.listed('Poe Vlimit') = 1, 'P8 VIP is sold to someone whose free invoice is not completed yet');
select pg_temp.check(v->>'msg' ~ '^VIP at the full price: Poe Vlimit \(.+\)\. This Standard ticket stays free \(FOC\), so that they do not pay twice\.$', 'P8 the FOC is not taken off it: ' || w)
  from (values (pg_temp.un_foc('owner', 'p_poe'), 'Remove FOC'), (pg_temp.correct('owner', 'p_poe', pg_temp.back('p_poe')), 'a correction')) t(v, w);
select pg_temp.check(pg_temp.ok(pg_temp.confirm('staff', 'p_poe')) and pg_temp.money('p_poe') = 'completed_foc/0.00/0.00' and pg_temp.listed('Poe Vlimit') = 1, 'P8 Confirm FOC goes on as before');
select pg_temp.check(pg_temp.correct('owner', 'p_two', pg_temp.back_foc('p_two'))->>'msg' ~ '^VIP by an upgrade of this Standard ticket: Pat Vlimit \(.+\)\. It stays paid while they are\. Cancel or refund the upgrade first\.$', 'P8 nor is a paid one made free under an S$84 upgrade');
select pg_temp.check(pg_temp.correct('manager', 'p_poe_vip', pg_temp.back('p_poe_vip', o) #- '{0,unit_price}')->>'msg' ~ m, 'P8 the VIP ticket is not made another one: ' || o) from (values
  ('up', '^Poe Vlimit came in free \(FOC\), so they pay the full VIP price\. Keep the VIP ticket on this line\.$'), ('std', '^Poe Vlimit went from a Standard ticket to VIP, so this line cannot become another ticket\. Cancel their VIP ticket first\.$'),
  ('other_vip', '^Someone on this ticket line went from a Standard ticket to VIP, so it cannot become another ticket\. Cancel their VIP ticket first\.$')) v(o, m);
select pg_temp.check(pg_temp.correct('manager', 'p_poe', pg_temp.back('p_poe', o) #- '{0,unit_price}')->>'msg' ~ 'went from a Standard ticket to VIP, so it cannot become another ticket', 'P8 nor their free one: ' || o) from unnest(array['vip', 'other_vip']) o;
select pg_temp.check(pg_temp.ok(pg_temp.correct('staff', 'p_poe_vip', jsonb_set(pg_temp.back('p_poe_vip'), '{0,attendees,0,name}', '"Poet Vlimit"'))) and pg_temp.listed('Poet Vlimit') = 1 and pg_temp.stands_on('p_poe_vip', 'Poet Vlimit') = pg_temp.guest('p_poe', 'Poe Vlimit'), 'P8 their name is put right on the VIP invoice');
select pg_temp.check(pg_temp.ok(pg_temp.correct('staff', 'p_poe_vip', pg_temp.back('p_poe_vip', null, pg_temp.back('p_poe_vip')->0->'attendees' || jsonb_build_array(pg_temp.person('Pug Vlimit', 518))))) and pg_temp.money('p_poe_vip') = 'unpaid/188.00/0.00'
    and pg_temp.listed('Poet Vlimit') = 1 and pg_temp.listed('Pug Vlimit') = 1 and pg_temp.stands_on('p_poe_vip', 'Pug Vlimit') is null, 'P8 and someone else is added to it');
select pg_temp.check(pg_temp.ok(pg_temp.correct('staff', 'p_poe_vip', pg_temp.back('p_poe_vip', null, jsonb_build_array(pg_temp.back('p_poe_vip')->0->'attendees'->1)))) and pg_temp.listed('Pug Vlimit') = 1 and pg_temp.g(pg_temp.guest('p_poe', 'Poet Vlimit')) = 'registered 1,2,3', 'P8 taken off it, they are the free guest they were');

-- Several at once; the same invoice; VIP full; the FOC taken off in time.
select pg_temp.check(jsonb_typeof(pg_temp.free('staff', 'p_trio', jsonb_build_array(pg_temp.person('Pol Vlimit', 519), pg_temp.person('Pru Vlimit', 519), pg_temp.person('Paz Vlimit', 520)))) = 'string' and pg_temp.ok(pg_temp.confirm('manager', 'p_trio')), 'P9 three people free on one line');
select pg_temp.check(pg_temp.sell('staff', 'x', 'std', jsonb_build_array(pg_temp.person('Pod Vlimit', 521)), null, '{"foc_quantity": 1, "foc_reason": "ST561 free"}', '{}', jsonb_build_array(pg_temp.line('vip', jsonb_build_array(pg_temp.person('Pod Vlimit', 521)))))->>'msg' ~ '^Pod Vlimit is named twice on this invoice', 'P9 a free ticket and a VIP one for one person are not put on one invoice');
-- (566: the transfers from above that nobody confirmed hold their places on the website only; out of the way, so that one place left is one at the counter.)
select pg_temp.check(pg_temp.ok(pg_temp.call('manager', format('select public.event_vip_order_dismiss(%L, %L, true)', o.id, 'ST561 never arrived'))), 'P9 a transfer that never arrived is dismissed')
  from public.event_vip_orders o where o.event_id = pg_temp.fx('ev') and o.provider <> 'hitpay' and o.status in ('recorded', 'needs_review') and not o.is_test;
select pg_temp.put('p_vips', pg_temp.vips()::text);
select pg_temp.check(pg_temp.set_limit('owner', 'ev', pg_temp.vips() + 1) ->> 'err' is null and pg_temp.sell('staff', 'x', 'vip', jsonb_build_array(pg_temp.person('Pol Vlimit', 519), pg_temp.person('Pru Vlimit', 519)))->>'msg' ~ '^VIP is full' and pg_temp.listed('Pol Vlimit') = 1
    and pg_temp.g(pg_temp.guest('p_trio', 'Pol Vlimit')) = 'registered 1,2,3', 'P9 with one VIP place left, two of them are refused and keep their free tickets');
select pg_temp.check(pg_temp.set_limit('owner', 'ev', 60) @> '{"limit": 60}' and pg_temp.sold('p_trio_vip', 'vip', jsonb_build_array(pg_temp.person('Vlimit Pol', 519), pg_temp.person('Pim Vlimit', 522), pg_temp.person('Pru Vlimit', 519))) and pg_temp.money('p_trio_vip') = 'paid/282.00/282.00'
    and pg_temp.vips() = pg_temp.tx('p_vips')::int + 3, 'P9 with room: two of them and someone new on one VIP invoice, S$94 each, three places');
select pg_temp.check((select string_agg(g.name || ' ' || (g.upgrade_of is not null), ', ' order by g.line_position) from public.event_guests g where g.invoice_id = pg_temp.fx('p_trio_vip') and g.status = 'registered') = 'Vlimit Pol true, Pim Vlimit false, Pru Vlimit true'
    and pg_temp.g(pg_temp.guest('p_trio', 'Paz Vlimit')) = 'registered 1,2,3' and pg_temp.g(pg_temp.guest('p_trio', 'Pol Vlimit')) like 'cancelled (Upgraded to VIP)%' and pg_temp.g(pg_temp.guest('p_trio', 'Pru Vlimit')) like 'cancelled (Upgraded to VIP)%', 'P9 each of them once on the list; the third stays a free guest');
select pg_temp.check(jsonb_typeof(pg_temp.free('staff', 'p_pun', jsonb_build_array(pg_temp.person('Pun Vlimit', 523)))) = 'string' and pg_temp.ok(pg_temp.un_foc('staff', 'p_pun')) and pg_temp.ok(pg_temp.pay('staff', 'p_pun')) and pg_temp.money('p_pun') = 'paid/10.00/10.00'
    and pg_temp.sold('p_pun_up', 'up', jsonb_build_array(pg_temp.up_of('Pun Vlimit', 523, 'p_pun'))) and pg_temp.listed('Pun Vlimit') = 1, 'P9 the FOC taken off and S$10 paid: VIP is S$84 more');

-- A completed FOC invoice corrected.
select pg_temp.check(pg_temp.ok(pg_temp.correct('manager', 'p_staff', jsonb_set(pg_temp.back_foc('p_staff'), '{0,attendees,0,days}', jsonb_build_array(pg_temp.d(16))))) and pg_temp.money('p_staff') = 'completed_foc/0.00/0.00' and pg_temp.g(pg_temp.guest('p_staff', 'Pf Staff')) = 'registered 3', 'P10 the days changed on the invoice: still free');
select pg_temp.check(pg_temp.ok(pg_temp.correct('manager', 'p_staff', pg_temp.back_foc('p_staff', pg_temp.back('p_staff')->0->'attendees' || jsonb_build_array(pg_temp.person('Pf Guest', 524, null, null, array[1]))))) and pg_temp.money('p_staff') = 'completed_foc/0.00/0.00' and pg_temp.came_free() ~ 'Pf Guest', 'P10 someone added to it free');
select pg_temp.check(pg_temp.correct('manager', 'p_staff', jsonb_set(pg_temp.back_foc('p_staff'), '{0,foc_quantity}', '1'))->>'msg' ~ '^FOC on the "Standard" ticket is for everyone on its line\.', 'P10 not for one of the two only');
select pg_temp.check(pg_temp.ok(pg_temp.correct('manager', 'p_manager', pg_temp.back('p_manager'))) and pg_temp.money('p_manager') = 'unpaid/10.00/0.00' and pg_temp.came_free() !~ 'Pf Manager' and (pg_temp.std_pick('staff', null, 'pf manager')->'guests'->0->>'problem') ~ 'is not paid in full yet'
    and pg_temp.ok(pg_temp.pay('staff', 'p_manager')) and pg_temp.sold('p_manager_up', 'up', jsonb_build_array(pg_temp.up_of('Pf Manager', 501, 'p_manager'))), 'P10 the FOC taken off by a correction: S$10 to pay, and then S$84 for VIP');
select pg_temp.check(pg_temp.ok(pg_temp.cancel('manager', 'p_admin')) and pg_temp.listed('Pf Admin') = 0 and pg_temp.ok(pg_temp.reopen('manager', 'p_admin')) and pg_temp.listed('Pf Admin') = 1, 'P10 a free ticket cancelled is off the list, and reopened on it again');

-- At another store: free entry as any FOC; VIP for a free guest is the seminar's own staff's to sell.
select pg_temp.check(jsonb_typeof(pg_temp.free_shop('counter', 'p_shop', jsonb_build_array(pg_temp.person('Pix Vlimit', 525)))) = 'string' and pg_temp.ok(pg_temp.confirm('counter', 'p_shop')) and pg_temp.listed('Pix Vlimit') = 1, 'P11 free entry is given at another store, by its own staff');
select pg_temp.put('m_before', pg_temp.whole());
select pg_temp.check(v->>'err' = '42501' and v->>'msg' ~ '^Pix Vlimit is on the guest list already, by a free \(FOC\) Standard ticket \(.+\)\. Staff with access to this event sell them VIP: ask one of them\.$', 'P11 the full VIP ticket for them is refused to ' || k)
  from unnest(array['counter', 'elsewhere']) k cross join lateral (select pg_temp.sell_shop(k, 'x', 'vip', jsonb_build_array(pg_temp.person('Pix Vlimit', 525)))) t(v);
select pg_temp.check(pg_temp.whole() = pg_temp.tx('m_before') and jsonb_typeof(pg_temp.sell_shop('counter', 'p_shop_new', 'vip', jsonb_build_array(pg_temp.person('Pad Vlimit', 526)))) = 'string', 'P11 nothing was saved by that; and VIP for anyone else they sell as before');
select pg_temp.check(jsonb_typeof(pg_temp.sell_shop('owner', 'p_shop_vip', 'vip', jsonb_build_array(pg_temp.person('Pix Vlimit', 525)))) = 'string' and pg_temp.listed('Pix Vlimit') = 1 and pg_temp.ok(pg_temp.pay('counter', 'p_shop_vip')), 'P11 an Owner sells it there; that counter takes the payment');
select pg_temp.check(pg_temp.denied(pg_temp.correct('counter', 'p_shop_vip', jsonb_set(pg_temp.back('p_shop_vip'), '{0,attendees,0,name}', '"Pixie Vlimit"'))) and pg_temp.listed('Pix Vlimit') = 1
    and pg_temp.ok(pg_temp.correct('owner', 'p_shop_vip', jsonb_set(pg_temp.back('p_shop_vip'), '{0,attendees,0,name}', '"Pixie Vlimit"'))) and pg_temp.listed('Pixie Vlimit') = 1, 'P11 their name is put right by staff with access to the seminar, as on an S$84 upgrade (567), and not by that counter');
select pg_temp.check(pg_temp.ok(pg_temp.cancel_shop('p_shop_vip')) and pg_temp.g(pg_temp.guest('p_shop', 'Pixie Vlimit')) = 'registered 1,2,3' and pg_temp.denied(pg_temp.reopen('elsewhere', 'p_shop_vip')) and pg_temp.listed('Pixie Vlimit') = 1, 'P11 that store cancels it: free again; its Manager does not bring the VIP back');
select pg_temp.check(pg_temp.ok(pg_temp.reopen('owner', 'p_shop_vip')) and pg_temp.g(pg_temp.guest('p_shop', 'Pixie Vlimit')) like 'cancelled (Upgraded to VIP)%', 'P11 an Owner does');
select pg_temp.check(jsonb_typeof(pg_temp.free_shop('counter', 'p_shop2', jsonb_build_array(pg_temp.person('Pax Vlimit', 527)))) = 'string' and pg_temp.ok(pg_temp.correct('counter', 'p_shop2', pg_temp.turned('p_shop2'))) and pg_temp.money('p_shop2') = 'unpaid/94.00/0.00' and pg_temp.listed('Pax Vlimit') = 1,
  'P11 a free ticket made VIP on its own invoice is the full S$94: nothing was paid that could count');

-- The website, for someone let in free at the counter.
select pg_temp.check(jsonb_typeof(pg_temp.free('staff', 'p_pow', jsonb_build_array(pg_temp.person('Pow Vlimit', 530)))) = 'string' and pg_temp.again('live', 'Pow', 530) = pg_temp.tx('again')::jsonb and pg_temp.listed('Pow Vlimit') = 1, 'P12 signing up there they are told "already registered", as anyone');
do $$ declare x uuid; begin
  insert into public.customers(full_name, phone) values ('Pyx Vlimit', pg_temp.ph(531)) returning id into x; insert into fx values ('pyx', x);
end $$;
select pg_temp.check(pg_temp.reg('live', 'Pz', 532) @> '{"ok": true}' and jsonb_typeof(pg_temp.free('staff', 'p_pyx', jsonb_build_array(pg_temp.person('Pyx Vlimit', 531, pg_temp.fx('pyx'))), pg_temp.fx('pyx'))) = 'string', 'P12 a free website sign-up, and someone free at the counter');
update public.event_guests set customer_id = pg_temp.fx('pyx') where id = (pg_temp.person_of('Pz')).free_guest_id;  -- staff match the two later
update public.event_registration_people set customer_id = pg_temp.fx('pyx') where id = (pg_temp.person_of('Pz')).id;
select pg_temp.check(pg_temp.view('Pz') = 'other_record' and pg_temp.paid('pz1', array['Pz']) @> '{"status": "needs_review"}' and (pg_temp.o('pz1')).review_reason = 'Person 1 on this order has a free (FOC) Standard ticket: cancel that ticket first, then create this order''s invoice'
    and pg_temp.invoices_of('pz1') = 0, 'P12 a VIP payment of theirs that comes all the same waits for a Manager, with what to do');
select pg_temp.check(pg_temp.ok(pg_temp.cancel('manager', 'p_pyx')) and pg_temp.make('manager', 'pz1') @> '{"status": "invoiced"}' and pg_temp.invoices_of('pz1') = 1, 'P12 the free ticket cancelled, their VIP invoice is made: S$94, paid once');

-- Commission: nothing on a free ticket, and the full VIP ticket earns as any.
do $$ declare x uuid; begin
  insert into public.customers(full_name, phone, referred_by) select 'Peg Vlimit', pg_temp.ph(533), c.referred_by from public.customers c where c.id = pg_temp.fx('lia') returning id into x; insert into fx values ('peg', x);
end $$;
select pg_temp.check(jsonb_typeof(pg_temp.free('staff', 'p_peg', jsonb_build_array(pg_temp.person('Peg Vlimit', 533, pg_temp.fx('peg'))), pg_temp.fx('peg'))) = 'string' and pg_temp.ok(pg_temp.confirm('staff', 'p_peg')) and pg_temp.earns('p_peg') = '0/0/0', 'P13 a free ticket earns nobody anything');
select pg_temp.check(pg_temp.sold('p_peg_vip', 'vip', jsonb_build_array(pg_temp.person('Peg Vlimit', null, pg_temp.fx('peg'))), pg_temp.fx('peg')) and pg_temp.earns('p_peg_vip') = '14.10/4.94/2.82' and pg_temp.listed('Peg Vlimit') = 1, 'P13 their VIP ticket, known by the customer record alone, earns what any S$94 one does: ' || pg_temp.earns('p_peg_vip'));

-- ═════ J Everything else as before ═════
select pg_temp.check(pg_temp.sold('o_one', 'other_vip', jsonb_build_array(pg_temp.person('Oto One', 70))) and pg_temp.money('o_one') = 'paid/94.00/94.00', 'J1 another event sells as before');
select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 'o_two', 'other_vip', jsonb_build_array(pg_temp.person('Oto One', 70), pg_temp.person('No Phone Other')))) = 'string', 'J1 also to the same person again, and without a phone');
select pg_temp.check(jsonb_typeof(pg_temp.sell('manager', 'o_free', 'other_vip', jsonb_build_array(pg_temp.person('Free Ticket', 71)), null, '{"foc_quantity": 1, "foc_reason": "ST561 guest of the house"}')) = 'string' and pg_temp.money('o_free') like '%/0.00/0.00', 'J1 and free of charge');
select pg_temp.check(jsonb_typeof(pg_temp.sell('manager', 'o_less', 'other_vip', jsonb_build_array(pg_temp.person('Less Ticket', 72)), null, '{"line_discount_type": "manual", "line_discount_amount": 14, "line_discount_reason": "ST561 less"}')) = 'string' and pg_temp.money('o_less') = 'unpaid/80.00/0.00', 'J1 and at a discount');
select pg_temp.check(jsonb_typeof(pg_temp.sell('manager', 'v_free', 'vip', jsonb_build_array(pg_temp.person('House Vip', 73)), null, '{"foc_quantity": 1, "foc_reason": "ST561 guest of the house"}')) = 'string' and pg_temp.ok(pg_temp.cancel('manager', 'v_free')), 'J2 the full VIP ticket of this event too, as before');
select pg_temp.check((pg_temp.call('staff', format('select public.invoice_event_guests(%L)', pg_temp.fx('o_one')))#>'{lines,0,kind}') = 'null'
    and (select string_agg(coalesce(x->>'kind', '-'), ',' order by x->>'kind') from jsonb_array_elements(pg_temp.call('staff', format('select public.event_ticket_options_for_sale(%L, %L)', pg_temp.fx('store'), public.sg_today()))) x where (x->>'event_id')::uuid in (pg_temp.fx('ev'), pg_temp.fx('other'))) = 'standard,upgrade,vip,-', 'J3 the invoice page knows which ticket is which, and another event''s is neither');
select pg_temp.check((select (select count(*) from public.affiliate_whatsapp_outbox) || '/' || (select count(*) from public.auth_email_deliveries) || '/' || (select count(*) from public.affiliate_email_codes) || '/' || (select count(*) from net.http_request_queue)) = pg_temp.tx('messages'), 'J4 nothing here sent or queued a message');
select pg_temp.check((select count(*) from (select 1 from public.event_guests g where g.event_id = pg_temp.fx('ev') and g.source = 'ticket' and g.status = 'registered' and g.ticket_option_id = pg_temp.fx('std') and g.phone is not null and (g.customer_id is distinct from pg_temp.fx('mia')) group by g.name, g.phone, g.customer_id having count(*) > 1) t) = 0
    and not exists (select 1 from public.event_guests v join public.event_guests s on s.id = v.upgrade_of where v.status = 'registered' and s.status = 'registered'), 'J5 at the end nobody holds two Standard tickets, or a Standard and its upgrade');

\o
select case when count(*) = 0 then 'ALL PASSED' else 'FAILED: ' || string_agg(msg, ' ;; ' order by n) end as standard_ticket_561 from failed;
do $$ begin if exists (select 1 from failed) then raise exception '% check(s) failed', (select count(*) from failed); end if; end $$;
