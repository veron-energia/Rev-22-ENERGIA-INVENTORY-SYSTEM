#!/bin/sh
# The last VIP places, asked for at the same moment at the counter, by unpaid website orders, by payments and by transfers being
# confirmed (566): the guest list never passes the limit, no unpaid order keeps the counter from a place, no payment is lost,
# whoever holds a place and pays has it before a transfer confirmed after its time, and no deadlock.
#
# Each race is many connections that start together and each keep their transaction open for a moment, as a slow one would.
# Last, all of it at random for some seconds, with the guest list looked at all the while.
#
# DISPOSABLE COPY ONLY, with 566 in: this COMMITS invented rows (a login, a store, an event "VP566 Race ...", a website,
# registrations on ACMA's fictional +61 2 5550 phones) and leaves them; drop the copy after. The connection comes from
# the usual PG* variables. As in vip-limit-race-560.sh, invoice numbers come from a sequence on this copy.
#   PGDATABASE=m566_race sh scripts/events/tests/vip-places-race-566.sh
set -eu
q() { psql -X -q -At -v ON_ERROR_STOP=1 -c "$1"; }
[ "$(q "select current_database() <> 'postgres' and to_regprocedure('public.event_vip_held(uuid,uuid)') is not null")" = t ] || { echo "FAIL: 566 is not in on this copy"; exit 1; }
[ "$(q "select count(*) from public.events where name like 'VP566 Race %'")" = 0 ] || { echo "FAIL: use a fresh copy"; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FAILED=0
check() { if [ "$1" = "$2" ]; then echo "PASS  $3"; else echo "FAIL  $3: expected '$2', got '$1'"; FAILED=1; fi; }

psql -X -q -v ON_ERROR_STOP=1 >/dev/null <<'SQL'
create schema vp566;
grant usage on schema vp566 to authenticated, service_role;
create table vp566.fx(k text primary key, v text);
create table vp566.gate(n int primary key);
create function vp566.x(text) returns text language sql stable security definer as $$ select v from vp566.fx where k = $1 $$;
create function vp566.ph(n int) returns text language sql as $$ select '+6125550' || lpad((4000 + n)::text, 4, '0') $$;
create function vp566.login() returns void language sql as $$ select set_config('request.jwt.claim.sub', vp566.x('owner'), true), set_config('request.jwt.claim.role', 'authenticated', true) $$;
create function vp566.bid(p text, tag text) returns text language sql security definer as $$ select p || '-' || to_char(public.sg_today(), 'YYYYMMDD') || '-' || upper(substr(md5(vp566.x('sfx') || p || tag), 1, 8)) $$;
create function vp566.uid(s text) returns text language sql as
$$ select substr(md5(s), 1, 8) || '-' || substr(md5(s), 9, 4) || '-4' || substr(md5(s), 14, 3) || '-a' || substr(md5(s), 18, 3) || '-' || substr(md5(s), 21, 12) $$;
-- A sale at the counter of one ticket ('std', 'up' or 'vip'), as the invoice form makes it; and its payment.
create function vp566.sell(opt text, nm text, n int) returns uuid language sql as $$
  select public.create_invoice_with_details(vp566.x('store')::uuid, vp566.x('buyer')::uuid, jsonb_build_array(jsonb_build_object('kind', 'event_ticket', 'event_ticket_option_id', vp566.x(opt), 'quantity', 1,
      'event_days', vp566.x('days')::jsonb, 'attendees', jsonb_build_array(jsonb_build_object('name', nm, 'phone', vp566.ph(n)) || case when opt = 'std' then jsonb_build_object('days', vp566.x('days')::jsonb - 1) else '{}' end))),
    jsonb_build_object('business_date', public.sg_today(), 'manual_discount', 0, 'request_id', gen_random_uuid())) $$;
create function vp566.pay(inv uuid) returns text language sql as $$
  select case when (public.record_invoice_settlement(inv, jsonb_build_object('arrangements', '[]'::jsonb, 'receipts', jsonb_build_array(jsonb_build_object('key', 'line-0', 'payment_method_id', vp566.x('cash'),
    'amount', (select total_amount from public.invoices where id = inv), 'payment_date', public.sg_today()))), gen_random_uuid())->>'remaining_due')::numeric = 0 then 'paid' else 'not paid' end $$;
-- The website's messages, as the edge function hands them in.
create function vp566.web(typ text, body jsonb) returns jsonb language sql security definer as $$
  select public.event_web_call(vp566.x('hash'), case when typ in ('event_info', 'person', 'sync') then null else gen_random_uuid() end, typ, jsonb_build_object('type', typ, 'event', vp566.x('code')) || body) $$;
create function vp566.toks(whos text[]) returns jsonb language sql security definer as $$ select coalesce(jsonb_agg(vp566.x('t:' || w) order by n), '[]') from unnest(whos) with ordinality u(w, n) $$;
-- One person signs up (id: the form's); what they are told. Their link is kept as fx('t:<who>').
create function vp566.reg(who text, n int, id text default null, later int default 0) returns text language plpgsql security definer as $$
declare v jsonb; begin
  v := vp566.web('register', jsonb_build_object('registration', jsonb_build_object('registration_id', vp566.bid('REG', coalesce(id, who)), 'submitted_at', now(), 'referral_code', null, 'entry_price_cents', 1000,
    'people', jsonb_build_array(jsonb_build_object('position', 1, 'first_name', who, 'last_name', 'Race', 'phone', vp566.ph(n), 'email', 'vp566r-' || lower(who) || '@example.com', 'days', jsonb_build_array(public.sg_today() + 14 + later), 'vip', false)))));
  if v->'people'->0->>'upgrade_token' is not null then insert into vp566.fx values ('t:' || who, v->'people'->0->>'upgrade_token') on conflict (k) do update set v = excluded.v; end if;
  return case when v->>'status' <> 'registered' then coalesce(v->>'reason', v->>'error', v::text) when (v->'people'->0->>'already_registered')::boolean then 'already' else v->'people'->0->>'entry' end;
end $$;
create function vp566.checkout(tag text, vips text[], entries text[]) returns text language sql as $$
  select coalesce(v->>'reason', v->>'error', v->>'status') from vp566.web('vip_checkout', jsonb_build_object('order', jsonb_build_object('order_id', vp566.bid('VIP', tag), 'upgrade_tokens', vp566.toks(vips), 'entry_tokens', vp566.toks(entries),
    'payer', jsonb_build_object('name', 'Payer', 'email', 'vp566r@example.com', 'phone', null), 'livemode', true, 'checkout_opened_at', now()))) v $$;
create function vp566.paid(tag text, vips text[], entries text[], cents int) returns text language sql as $$
  select coalesce(v->>'reason', v->>'error', v->>'status') from vp566.web('vip_paid', jsonb_build_object('payment', jsonb_build_object('order_id', vp566.bid('VIP', tag), 'provider', 'hitpay', 'upgrade_tokens', vp566.toks(vips), 'entry_tokens', vp566.toks(entries),
    'payment_request_id', vp566.uid('r' || tag || vp566.x('sfx')), 'payment_id', vp566.uid('p' || tag || vp566.x('sfx')), 'amount_cents', cents, 'currency', 'SGD', 'livemode', true, 'paid_at', now(),
    'payer', jsonb_build_object('name', 'Payer', 'email', 'vp566r@example.com', 'phone', null)))) v $$;
create function vp566.o(tag text) returns public.event_vip_orders language sql stable security definer as $$ select * from public.event_vip_orders where order_id = vp566.bid('VIP', tag) $$;
create function vp566.orders(pat text) returns text language sql stable security definer as $$
  select coalesce(string_agg(n || ' ' || s, ', ' order by s), 'none') from (select status || case when status = 'pending' and expires_at <= now() then ' (ran out)' else '' end as s, count(*) as n
    from public.event_vip_orders where payer_name = 'Payer' and order_id in (select vp566.bid('VIP', pat || i) from generate_series(1, 20) i) group by 1) x $$;
create function vp566.person(who text) returns uuid language sql stable security definer as $$ select id from public.event_registration_people where upgrade_token = vp566.x('t:' || who) $$;
-- How people stand on the guest list: each of their entries that is on it.
create function vp566.who(pat text) returns text language sql stable security definer as $$
  select coalesce(string_agg(g.name || ' ' || case when g.source = 'free' then 'free' when g.ticket_option_id::text = vp566.x('std') then 'Standard' when g.upgrade_of is not null then 'VIP by upgrade' else 'VIP' end, ', ' order by g.name, g.created_at), 'nobody')
    from public.event_guests g where g.event_id = vp566.x('ev')::uuid and g.status = 'registered' and g.name like pat $$;
create function vp566.room(n int) returns void language sql security definer as $$
  update public.event_vip_limits set people_limit = (select received from public.event_vip_held(vp566.x('ev')::uuid)) + n where event_id = vp566.x('ev')::uuid $$;
-- What must never be: more VIP than the limit; one person twice on the list (a Standard ticket or an upgrade, and another
-- entry beside it); someone on the list whose ticket is not paid; an order marked invoiced with somebody left out.
create function vp566.wrong() returns text language sql stable security definer as $$
  select nullif(concat_ws(', ', (select 'over the limit' from public.event_vip_limits l, public.event_vip_count(l.event_id) c where l.event_id = vp566.x('ev')::uuid and c.on_list > l.people_limit),
    (select 'twice: ' || min(g.name) from public.event_guests g where g.event_id = vp566.x('ev')::uuid and g.status = 'registered' group by lower(g.name), g.phone
      having count(*) > 1 and bool_or(g.source = 'free' or g.ticket_option_id::text = vp566.x('std') or g.upgrade_of is not null) limit 1),
    (select 'not paid: ' || min(g.name) from public.event_guests g join public.event_registration_people p on g.id in (p.free_guest_id, p.vip_guest_id) join public.invoices i on i.id = g.invoice_id
      where g.event_id = vp566.x('ev')::uuid and g.status = 'registered' and i.status <> 'paid'),
    (select 'left out: ' || min(o.order_id) from public.event_vip_orders o join public.event_vip_order_people op on op.order_ref = o.id where o.event_id = vp566.x('ev')::uuid and o.status = 'invoiced' and op.invoice_id is null)), '') $$;
do $$
declare s text := upper(substr(md5(random()::text), 1, 6)); u uuid := gen_random_uuid(); st uuid; x uuid; n text; pm uuid[] := '{}'; v1 uuid; src uuid; e uuid; r jsonb;
begin
  insert into vp566.fx values ('sfx', s), ('owner', u::text), ('code', 'VP566R-' || s), ('days', jsonb_build_array(public.sg_today() + 14, public.sg_today() + 15, public.sg_today() + 16)::text);
  insert into auth.users(id, email) values (u, 'vp566race-' || lower(s) || '@example.invalid');
  insert into public.profiles(id, full_name, email, role, is_active) values (u, 'VP566 Race Owner', 'vp566race-' || lower(s) || '@example.invalid', 'owner', true);
  insert into public.app_settings(id) values (true) on conflict (id) do nothing;
  perform set_config('request.jwt.claim.sub', u::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  insert into public.stores(name, code, country_code) values ('VP566 Race ' || s, 'VP566R' || s, 'SG') returning id into st;
  insert into public.payment_methods(name, is_active) values ('VP566 Race Cash ' || s, true) returning id into x; insert into vp566.fx values ('cash', x::text), ('store', st::text);
  foreach n in array array['HitPay (online)', 'PayNow', 'Bank Transfer'] loop
    x := null; select id into x from public.payment_methods where lower(btrim(name)) = lower(n) and deleted_at is null order by created_at limit 1;
    if x is null then insert into public.payment_methods(name, is_active) values (n, true) returning id into x; else update public.payment_methods set is_active = true where id = x; end if;
    pm := pm || x;
  end loop;
  insert into public.customer_source_options(label, is_active, requires_details, sort_order) values ('VP566 Race ' || s, true, true, 9999) returning id into src;
  insert into public.vouchers(name, code, voucher_kind, qty_type, selling_price, is_active) values ('VP566 Race 3-in-1 ' || s, 'VP566R' || s, 'normal', 'unlimited', 216, true) returning id into v1;
  insert into public.voucher_store_prices(voucher_id, store_id, selling_price, available_at_store) values (v1, st, 216, true);
  e := public.event_save(jsonb_build_object('name', 'VP566 Race ' || s, 'days', (select jsonb_agg(jsonb_build_object('day', d)) from jsonb_array_elements_text(vp566.x('days')::jsonb) d), 'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', '3 Days', 'days_count', 3, 'price', 94))));
  insert into vp566.fx values ('ev', e::text), ('vip', (select id::text from public.event_ticket_options where event_id = e));
  perform public.event_web_settings_save(e, jsonb_build_object('code', 'VP566R-' || s, 'mode', 'live', 'venue', null, 'store_id', st, 'acting_profile_id', u, 'vip_option_id', vp566.x('vip'),
    'vip_voucher_ids', jsonb_build_array(v1), 'gift_product_ids', '[]'::jsonb, 'hitpay_payment_method_id', pm[1], 'paynow_payment_method_id', pm[2], 'bank_payment_method_id', pm[3], 'source_option_id', src,
    'source_details', 'VP566 race', 'sync_url', null));
  perform public.event_entry_save(e, true, 10, true);
  insert into vp566.fx select k.k, case k.k when 'std' then q.standard_option_id else q.upgrade_option_id end::text from public.event_paid_entry q, (values ('std'), ('up')) k(k) where q.event_id = e;
  r := public.event_web_key_create(e, 'live', 'VP566 race'); insert into vp566.fx values ('hash', encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
  perform public.event_vip_limit_save(e, 100);
  insert into public.customers(full_name, phone) values ('Race Buyer', vp566.ph(0)) returning id into x; insert into vp566.fx values ('buyer', x::text);
end $$;
-- The limit on a website's requests (120 in 10 minutes) is not what is tested here: on this copy none of them count.
alter table public.event_web_requests alter column received_at set default now() - interval '11 minutes';
create sequence public.vp566_numbers start 500000;
create or replace function public.next_invoice_no() returns text language sql security definer set search_path to 'public', 'pg_temp' as
$$ select 'INV-' || to_char(now(), 'YYYY') || '-' || nextval('public.vp566_numbers') $$;
create sequence vp566.orders_no; grant usage on sequence vp566.orders_no to public;
-- A transfer reported, for VIP; and what staff do with it: its money confirmed (the whole amount, or another), dismissed, restored.
create function vp566.transfer(tag text, whos text[], cents int default null) returns text language sql as $$
  select coalesce(v->>'reason', v->>'error', v->>'status') from vp566.web('vip_transfer', jsonb_build_object('order', jsonb_build_object('order_id', vp566.bid('VIP', tag), 'upgrade_tokens', vp566.toks(whos), 'entry_tokens', '[]'::jsonb,
    'payer', jsonb_build_object('name', 'Payer', 'email', 'vp566r@example.com', 'phone', null), 'method', 'paynow', 'reference', 'REF ' || tag, 'paid_on', public.sg_today(), 'amount_cents', coalesce(cents, 9400 * cardinality(whos)), 'submitted_at', now()))) v $$;
create function vp566.staff(what text, tag text, cents int default null) returns text language plpgsql as $$ declare v jsonb; i uuid := (vp566.o(tag)).id; begin
  perform vp566.login();
  case what when 'confirm' then v := public.event_vip_order_invoice(i, cents);
            when 'dismiss' then v := public.event_vip_order_dismiss(i, 'race', true);
            else v := public.event_vip_order_dismiss(i, null, false); end case;
  return what || ' ' || coalesce(v->>'status', 'ok'); end $$;
-- As if an order had come so much earlier.
create function vp566.older(tag text, ago interval) returns void language sql security definer as $$
  update public.event_vip_orders set created_at = created_at - ago, paid_received_at = paid_received_at - ago, vip_held_until = vip_held_until - ago, checkout_opened_at = checkout_opened_at - ago where order_id = vp566.bid('VIP', tag) $$;
-- On the guest list / with the money received / with transfers in their time / with open checkouts, of the limit; and what is
-- left at the counter.
create function vp566.n() returns text language sql stable security definer as $$ select concat_ws('/', c.on_list, c.received, c.reported, c.people) || ' of ' || l.people_limit from public.event_vip_limits l cross join lateral public.event_vip_held(l.event_id) c where l.event_id = vp566.x('ev')::uuid $$;
create function vp566.left_over() returns int language sql stable security definer as $$ select l.people_limit - c.on_list from public.event_vip_limits l cross join lateral public.event_vip_held(l.event_id) c where l.event_id = vp566.x('ev')::uuid $$;
create function vp566.on_it(nm text) returns bigint language sql stable security definer as $$ select count(*) from public.event_guests where event_id = vp566.x('ev')::uuid and source = 'ticket' and status = 'registered' and name like nm $$;
-- What else must never be: an order that waits, with an invoice; money confirmed on one that is dismissed, or on HitPay's; a
-- transfer that holds its places longer than 24 hours from the first message for its people.
create function vp566.odd() returns text language sql stable security definer as $$
  select nullif(concat_ws(', ', (select 'an invoice on one that waits: ' || min(o.order_id) from public.event_vip_orders o join public.event_vip_order_people op on op.order_ref = o.id where o.event_id = vp566.x('ev')::uuid and o.status <> 'invoiced' and op.invoice_id is not null),
    (select 'confirmed and dismissed: ' || min(o.order_id) from public.event_vip_orders o where o.event_id = vp566.x('ev')::uuid and o.status = 'dismissed' and o.money_confirmed_at is not null),
    (select 'HitPay confirmed: ' || min(o.order_id) from public.event_vip_orders o where o.event_id = vp566.x('ev')::uuid and o.provider = 'hitpay' and o.money_confirmed_at is not null),
    (select 'holds too long: ' || min(o.order_id) from public.event_vip_orders o where o.event_id = vp566.x('ev')::uuid and o.provider <> 'hitpay' and o.vip_held_until > o.created_at + interval '24 hours'),
    (select 'paid and forgotten: ' || min(o.order_id) from public.event_vip_orders o where o.event_id = vp566.x('ev')::uuid and o.amount_paid_cents is not null and o.provider = 'hitpay' and o.status not in ('invoiced', 'needs_review', 'recorded'))), '') $$;
-- One thing at random, of what the counter, the website and a Manager do, for 24 people who signed up.
create function vp566.op(s int, i int) returns text language plpgsql security definer as $$
declare r float := random(); k int := 1 + floor(random() * 24); w text := 'Z' || k; ev uuid := vp566.x('ev')::uuid; v jsonb; o record; tag text := 'z' || nextval('vp566.orders_no'); inv uuid; did text; begin
  if r < 0.20 then perform vp566.login(); inv := vp566.sell('vip', 'Counter ' || s || ' ' || i, 1000 + s * 100 + i); did := 'counter VIP';
  elsif r < 0.34 then
    select g.invoice_id into inv from public.event_guests g where g.event_id = ev and g.name like 'Counter %' and g.status = case when r < 0.29 then 'registered' else 'cancelled' end order by random() limit 1;
    if inv is null or not pg_try_advisory_xact_lock(566, hashtext(inv::text)) then return 'nothing'; end if;
    perform vp566.login();
    if r < 0.29 then perform public.cancel_invoice_recorded(inv, 'race', gen_random_uuid()); did := 'cancelled'; else perform public.reopen_invoice(inv, 'race', gen_random_uuid()); did := 'reopened'; end if;
  elsif r < 0.46 then did := 'checkout: ' || vp566.checkout(tag, array[w], '{}');
  elsif r < 0.58 then did := 'transfer: ' || vp566.transfer(tag, array[w], case when random() < 0.2 then 5000 end);
  elsif r < 0.68 then
    select x.order_id, x.amount_total_cents, array(select p.upgrade_token from public.event_vip_order_people op join public.event_registration_people p on p.id = op.person_id where op.order_ref = x.id order by op.position) as vt
      into o from public.event_vip_orders x where x.event_id = ev and x.provider = 'hitpay' and x.status in ('pending', 'dismissed') and x.amount_paid_cents is null order by x.created_at desc, random() limit 1;
    if o.order_id is null then return 'nothing'; end if;
    v := vp566.web('vip_paid', jsonb_build_object('payment', jsonb_build_object('order_id', o.order_id, 'provider', 'hitpay', 'upgrade_tokens', to_jsonb(o.vt), 'entry_tokens', '[]'::jsonb, 'payment_request_id', vp566.uid('r' || o.order_id),
      'payment_id', vp566.uid('p' || o.order_id), 'amount_cents', o.amount_total_cents, 'currency', 'SGD', 'livemode', true, 'paid_at', now(), 'payer', jsonb_build_object('name', 'Payer', 'email', 'vp566r@example.com', 'phone', null))));
    did := 'paid: ' || coalesce(v->>'reason', v->>'error', v->>'status');
  elsif r < 0.92 then
    select x.id, x.status, x.amount_total_cents into o from public.event_vip_orders x where x.event_id = ev and x.provider = 'paynow' and x.status in ('recorded', 'needs_review', 'dismissed') order by random() limit 1;
    if o.id is null or not pg_try_advisory_xact_lock(566, hashtext(o.id::text)) then return 'nothing'; end if;
    perform vp566.login();
    if o.status = 'dismissed' then perform public.event_vip_order_dismiss(o.id, null, false); did := 'restored';
    elsif r < 0.72 then update public.event_vip_orders set created_at = created_at - interval '25 hours', vip_held_until = vip_held_until - interval '25 hours' where id = o.id; did := 'its time over';
    elsif r < 0.86 then did := 'confirmed: ' || (public.event_vip_order_invoice(o.id, o.amount_total_cents)->>'status');
    elsif r < 0.88 then did := 'another amount: ' || (public.event_vip_order_invoice(o.id, 100)->>'status');
    else perform public.event_vip_order_dismiss(o.id, 'race', true); did := 'dismissed'; end if;
  elsif r < 0.96 then perform vp566.login(); perform public.event_vip_limit_save(ev, (select greatest(people, 1) from public.event_vip_count(ev))); did := 'limit lowered';
  elsif r < 0.98 then perform vp566.login(); perform public.event_vip_limit_save(ev, (select people_limit + 1 from public.event_vip_limits where event_id = ev)); did := 'limit raised';
  else perform vp566.login(); perform public.event_vip_orders_list(ev); perform public.event_vip_places(ev); perform vp566.web('event_info', '{}'); did := 'looked'; end if;
  perform pg_sleep(random() * 0.03);
  return did; end $$;
SQL

# Each racer is a connection of its own; all start at the same moment, and each keeps its transaction open a moment.
start_race() { rm -f "$T"/out.* "$T"/err.*; PIDS=''; q "select vp566.web('event_info', '{}')" >/dev/null; AT=$(q "select clock_timestamp() + interval '1.2 seconds'"); N=0; }
racer() { # racer role sql [seconds after the others]
  N=$((N + 1))
  ( printf "select pg_sleep(greatest(0, extract(epoch from ('%s'::timestamptz - clock_timestamp()))) + %s) \\\\g /dev/null\nbegin;\nset local role %s;\n%s\n%s\nselect pg_sleep(0.2) \\\\g /dev/null\ncommit;\n\\\\echo DONE\n" \
      "$AT" "${3:-0}" "$1" "$([ "$1" = authenticated ] && echo 'select vp566.login() \g /dev/null')" "$2" \
    | psql -X -q -At -v ON_ERROR_STOP=1 >"$T/out.$N" 2>"$T/err.$N" || true ) &
  PIDS="$PIDS $!"
}
finish() { for p in $PIDS; do wait "$p" || true; done; }
errs() { cat "$T"/err.* | grep 'ERROR' | grep -Evc "${1:-nothing at all}" || true; }
dead() { cat "$T"/err.* | grep -c deadlock || true; }
says() { cat "$T"/out.* | grep -Ev '^(DONE)?$' | sort | uniq -c | sed -e 's/^ *//' | paste -s -d ',' - | sed -e 's/,/, /g'; }
web() { racer service_role "select vp566.$1;" "${2:-0}"; }
staff() { racer authenticated "select vp566.staff('$1', '$2');" "${3:-0}"; }
one_of() { R=$1; shift; for w in "$@"; do [ "$R" = "$w" ] && { echo fits; return; }; done; echo "$R"; }
sell() { racer authenticated "select 'sold' from vp566.sell('vip', '$1', $2);" "${3:-0}"; }
full_n() { cat "$T"/err.* | grep -c 'VIP is full' || true; }
other() { errs 'VIP is full'; }
# How many answered so, and were saved: a sale is refused only as its transaction ends, after it has answered.
said() { for f in "$T"/out.*; do if grep -q '^DONE' "$f"; then grep "^$1\$" "$f" || true; fi; done | wc -l | tr -d ' '; }
says() { for f in "$T"/out.*; do if grep -q '^DONE' "$f"; then grep -Ev '^(DONE)?$' "$f" || true; fi; done | sort | uniq -c | sed -e 's/^ *//' | paste -s -d ',' - | sed -e 's/,/, /g'; }
q "select vp566.reg(p || i, 100 * n::int + i) from unnest(array['Ann', 'Ben', 'Cat', 'Dan', 'Eve']) with ordinality u(p, n), generate_series(1, 8) i; select vp566.reg('Z' || k, 600 + k) from generate_series(1, 24) k" >/dev/null

# R1 6 sales and 6 checkouts for the last place: the counter sells it, whoever is on the website
for t in 1 2; do
  q "select vp566.room(1)"; start_race; for i in 1 2 3 4 5 6; do sell "R1 Guest $t$i" $((700 + 10 * t + i)) "$([ $t = 2 ] && echo 0.08 || echo 0)"; done; for i in 1 2 3 4; do web "checkout('r1-$t$i', array['Ann$((4 * t - 4 + i))'], '{}')"; done; finish
  check "$(said sold) sold, $(full_n) refused, $(other) errors, $(q 'select vp566.left_over()') left; checkouts open: $(one_of "$(said ok)" 0 1)" "1 sold, 5 refused, 0 errors, 0 left; checkouts open: fits" "R1 6 sales and 4 checkouts at once for the last place ($t of 2): one sale, and at most one checkout"
done

# R2 the checkout that held the last place is paid while 6 sales ask for it: one has it, and the payment is never lost
q "update public.event_vip_orders set expires_at = now() where status = 'pending'"
for t in 1 2 3; do d=$(echo '0/0 0.08/0 0/0.08' | cut -d' ' -f$t)
  q "select vp566.room(1); select vp566.checkout('r2-$t', array['Ben$t'], '{}')" >/dev/null
  start_race; web "paid('r2-$t', array['Ben$t'], '{}', 9400)" "${d%/*}"; for i in 1 2 3 4 5 6; do sell "R2 Guest $t$i" $((730 + 10 * t + i)) "${d#*/}"; done; finish
  check "$(( $(said sold) + $(said invoiced) )) has it, $(( $(said invoiced) + $(said needs_review) )) payment on record, $(other) errors, $(q "select vp566.left_over() || ' left, ' || (o.status = 'invoiced' or o.review_reason ~ '^VIP is full') || ' ' || o.amount_paid_cents from vp566.o('r2-$t') o")" "1 has it, 1 payment on record, 0 errors, 0 left, true 9400" "R2 paid while 6 sales ask for its place ($t of 3): $(says)"
done
# ... and a payment that came too late holds the next place that comes free, against 6 sales
q "select vp566.room(1); select vp566.checkout('r2-4', array['Ben4'], '{}')" >/dev/null; q "begin; select vp566.login(); select vp566.sell('vip', 'R2 Last', 770); commit" >/dev/null
check "$(q "select vp566.paid('r2-4', array['Ben4'], '{}', 9400)")" needs_review "R2 a payment after the counter sold the place waits"
q "begin; select vp566.login(); select public.cancel_invoice_recorded((select invoice_id from public.event_guests where name = 'R2 Last'), 'race', gen_random_uuid()); commit" >/dev/null
start_race; for i in 1 2 3 4 5 6; do sell "R2 Late $i" $((770 + i)); done; racer authenticated "select public.event_vip_order_invoice((vp566.o('r2-4')).id)->>'status';" 0.05; finish
check "$(said sold) sold, $(said invoiced) invoiced, $(full_n) refused, $(other) errors, $(q 'select vp566.left_over()') left" "0 sold, 1 invoiced, 6 refused, 0 errors, 0 left" "R2 the place comes free: 6 sales are refused, and the payment gets it"

# R3 two transfers in their time, confirmed at the same moment for the last place: the one that came first
q "update public.event_vip_orders set expires_at = now() where status = 'pending'; update public.event_vip_orders set status = 'dismissed' where status in ('recorded', 'needs_review')"
for t in 1 2 3; do d=$(echo '0/0 0.08/0 0/0.08' | cut -d' ' -f$t)
  q "select vp566.room(1); select vp566.transfer('r3-$t', array['Cat$t'])" >/dev/null; q "select vp566.transfer('r3-1$t', array['Dan$t'])" >/dev/null
  start_race; staff confirm "r3-$t" "${d%/*}"; staff confirm "r3-1$t" "${d#*/}"; finish
  check "$(says); $(q "select vp566.on_it('Cat$t %') || ' ' || vp566.on_it('Dan$t %') || ', ' || vp566.left_over() || ' left, ' || vp566.n() from (select 1) x" | sed 's/, [0-9/]* of [0-9]*$//')" "1 confirm invoiced, 1 confirm needs_review; 1 0, 0 left" "R3 two transfers confirmed at once ($t of 3): the first in line has the place"
  q "update public.event_vip_orders set status = 'dismissed', money_confirmed_at = null where status = 'needs_review'"
done

# R4 a transfer confirmed after its time, as the checkout that holds the last place is paid: the checkout has it
for t in 1 2 3; do d=$(echo '0/0 0.08/0 0/0.08' | cut -d' ' -f$t)
  q "select vp566.room(1); select vp566.transfer('r4-$t', array['Cat$((3 + t))'])" >/dev/null; q "select vp566.older('r4-$t', '25 hours'); select vp566.checkout('r4-1$t', array['Dan$((3 + t))'], '{}')" >/dev/null
  start_race; staff confirm "r4-$t" "${d%/*}"; web "paid('r4-1$t', array['Dan$((3 + t))'], '{}', 9400)" "${d#*/}"; finish
  check "$(says); $(q "select vp566.on_it('Cat$((3 + t)) %') || ' ' || vp566.on_it('Dan$((3 + t)) %') || ', ' || vp566.left_over() || ' left'"), $(errs) errors" "1 confirm needs_review, 1 invoiced; 0 1, 0 left, 0 errors" "R4 a transfer confirmed late, and the checkout ahead of it paid ($t of 3): the checkout has the place"
  q "update public.event_vip_orders set status = 'dismissed', money_confirmed_at = null where status = 'needs_review'"
done

# R5 a transfer being confirmed while 6 sales ask for the last place
for t in 1 2 3; do d=$(echo '0/0 0.08/0 0/0.08' | cut -d' ' -f$t)
  q "select vp566.room(1); select vp566.transfer('r5-$t', array['Eve$t'])" >/dev/null; [ $t = 2 ] && q "select vp566.older('r5-$t', '25 hours')" >/dev/null
  start_race; staff confirm "r5-$t" "${d%/*}"; for i in 1 2 3 4 5 6; do sell "R5 Guest $t$i" $((800 + 10 * t + i)) "${d#*/}"; done; finish
  check "$(( $(said sold) + $(said 'confirm invoiced') )) has it, $(other) errors, $(q "select vp566.left_over() || ' left, ' || (o.money_confirmed_at is not null) || ' ' || (o.status = 'invoiced' or o.review_reason ~ '^VIP is full') from vp566.o('r5-$t') o")" "1 has it, 0 errors, 0 left, true true" "R5 confirmed while 6 sales ask for the place ($t of 3): $(says)"
  q "update public.event_vip_orders set status = 'dismissed', money_confirmed_at = null where status = 'needs_review'"
done

# R6 confirmed and dismissed at once; and the same people's two messages at once
for t in 1 2 3; do d=$(echo '0/0 0.08/0 0/0.08' | cut -d' ' -f$t)
  q "select vp566.room(2); select vp566.transfer('r6-$t', array['Eve$((3 + t))'])" >/dev/null
  start_race; staff confirm "r6-$t" "${d%/*}"; staff dismiss "r6-$t" "${d#*/}"; finish
  check "$(q "select o.status || ' ' || (o.money_confirmed_at is not null) || ' ' || vp566.on_it('Eve$((3 + t)) %') from vp566.o('r6-$t') o" | sed 's/^invoiced true 1$/one/;s/^dismissed false 0$/one/'), $(errs 'waiting for its invoices|cannot be dismissed') errors, $(dead) deadlocks" "one, 0 errors, 0 deadlocks" "R6 confirmed and dismissed at once ($t of 3): one or the other ($(says))"
done
start_race; for i in 1 2 3 4; do web "transfer('r6-2$i', array['Eve8'])"; done; finish
check "$(q "select count(*) || ' kept, ' || (max(vip_held_until) <= min(created_at) + interval '24 hours 1 second') from public.event_vip_orders where order_id in (select vp566.bid('VIP', 'r6-2' || i) from generate_series(1, 4) i)"), $(errs) errors" "4 kept, true, 0 errors" "R6 four messages at once for one person: none holds the place longer than the first (they began within a second)"
check "$(q "select coalesce(vp566.wrong(), vp566.odd(), 'nothing')")" nothing "R1 to R6 left nothing wrong behind"

# R7 all of it at random, 6 connections for some seconds, and the guest list looked at all the while
q "update public.event_vip_orders set expires_at = now() where status = 'pending'; update public.event_vip_orders set status = 'dismissed', money_confirmed_at = null where status in ('recorded', 'needs_review'); select vp566.room(6)"
WATCH="do \$\$ declare w int := -999; n int := 0; d int; begin while not exists (select 1 from vp566.gate where gate.n = 7) loop
  select c.on_list - l.people_limit into d from public.event_vip_limits l, public.event_vip_held(l.event_id) c where l.event_id = vp566.x('ev')::uuid;
  w := greatest(w, d); n := n + 1; perform pg_sleep(0.004); end loop; insert into vp566.fx values ('over', greatest(w, 0)::text), ('looks', n::text); end \$\$"
rm -f "$T"/out.* "$T"/err.*; psql -X -q -v ON_ERROR_STOP=1 -c "$WATCH" & W=$!; PIDS=''
for s in 1 2 3 4 5 6; do ( i=0; while [ $i -lt "${OPS:-70}" ]; do i=$((i + 1)); echo "select vp566.op($s, $i);"; done | psql -X -q -At >"$T/out.$s" 2>"$T/err.$s" || true ) & PIDS="$PIDS $!"; done
finish; q "insert into vp566.gate values (7)"; wait $W
tally() { sort | uniq -c | sort -rn | sed -e 's/^ *//' | paste -s -d ',' - | sed -e 's/,/, /g'; }
echo "      R7 what was done: $(cat "$T"/out.* | grep -v '^$' | tally)"
echo "      R7 what was refused: $(cat "$T"/err.* | grep ERROR | sed -e 's/^ERROR: *//' -e 's/:.*//' -e 's/ (.*//' -e 's/,.*//' -e 's/[0-9][0-9]*/N/g' | tally)"
check "$(q "select vp566.x('over') || ' ' || (vp566.x('looks')::int > 200)")" "0 true" "R7 $(q "select vp566.x('looks')") looks at the guest list while all of it ran: never more VIP people than the limit"
check "$(cat "$T"/err.* | grep ERROR | grep -Evc 'VIP is full|^ERROR:  There are [0-9]+ VIP people already|Nothing to refund|already|waiting for its invoices|cannot be dismissed|not dismissed' || true) other errors, $(dead) deadlocks" "0 other errors, 0 deadlocks" "R7 whatever was refused was refused for the limit, and nothing locked up"
check "$(q "select coalesce(vp566.wrong(), vp566.odd(), 'nothing')")" nothing "R7 left nothing wrong behind: $(q 'select vp566.n()')"
[ "$FAILED" = 0 ] && echo "ALL PASSED" || { echo "FAILED"; exit 1; }
