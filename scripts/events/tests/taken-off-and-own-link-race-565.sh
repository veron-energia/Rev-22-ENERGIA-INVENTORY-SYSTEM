#!/bin/sh
# Somebody staff took off the guest list signs up again on a website that takes the entry fee, at the very moment staff do
# something about them (565): nobody comes back on the list but by staff or by a ticket, nobody taken off or closed is asked
# to pay, nothing staff closed is opened again, and no deadlock.
#
# Each race is many connections that start together and each keep their transaction open for a moment, as a slow one would.
# Last, all of it at random for some seconds, with the guest list looked at all the while. In that part staff put nobody back,
# and close nobody, in the very moment that person signs up, pays or is made VIP. Two things are known there and left as they
# are: the two can wait for each other, and the database ends one of them (staff press again; the website sends its message
# again); and somebody who is off the list can be put back in the moment they are made VIP: neither waits, so they are on the
# list twice (two rows on the Guests page, one Free and one VIP) until staff take the free one off. Everything else may happen
# at once.
#
# DISPOSABLE COPY ONLY, with 565 in (and 567, for R9 and R10): this COMMITS invented rows (a login, a store, an event "TL565 Race ...", a website,
# registrations on ACMA's fictional +61 2 5550 phones) and leaves them; drop the copy after. The connection comes from
# the usual PG* variables. As in free-or-paid-entry-race-564.sh, invoice numbers come from a sequence on this copy.
#   PGDATABASE=m565_race sh scripts/events/tests/taken-off-and-own-link-race-565.sh
set -eu
q() { psql -X -q -At -v ON_ERROR_STOP=1 -c "$1"; }
[ "$(q "select current_database() <> 'postgres' and pg_get_functiondef('public.event_web_person_view(uuid)'::regprocedure) like '%other\\_record%'")" = t ] || { echo "FAIL: 565 is not in on this copy"; exit 1; }
[ "$(q "select count(*) from public.events where name like 'TL565 Race %'")" = 0 ] || { echo "FAIL: use a fresh copy"; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FAILED=0
check() { if [ "$1" = "$2" ]; then echo "PASS  $3"; else echo "FAIL  $3: expected '$2', got '$1'"; FAILED=1; fi; }

psql -X -q -v ON_ERROR_STOP=1 >/dev/null <<'SQL'
create schema tl565;
grant usage on schema tl565 to authenticated, service_role;
create table tl565.fx(k text primary key, v text);
create table tl565.gate(n int primary key);
create function tl565.x(text) returns text language sql stable security definer as $$ select v from tl565.fx where k = $1 $$;
create function tl565.ph(n int) returns text language sql as $$ select '+6125550' || lpad((4000 + n)::text, 4, '0') $$;
create function tl565.login() returns void language sql as $$ select set_config('request.jwt.claim.sub', tl565.x('owner'), true), set_config('request.jwt.claim.role', 'authenticated', true) $$;
create function tl565.bid(p text, tag text) returns text language sql security definer as $$ select p || '-' || to_char(public.sg_today(), 'YYYYMMDD') || '-' || upper(substr(md5(tl565.x('sfx') || p || tag), 1, 8)) $$;
create function tl565.uid(s text) returns text language sql as
$$ select substr(md5(s), 1, 8) || '-' || substr(md5(s), 9, 4) || '-4' || substr(md5(s), 14, 3) || '-a' || substr(md5(s), 18, 3) || '-' || substr(md5(s), 21, 12) $$;
-- A sale at the counter of one ticket ('std', 'up' or 'vip'), as the invoice form makes it; and its payment.
create function tl565.sell(opt text, nm text, n int) returns uuid language sql as $$
  select public.create_invoice_with_details(tl565.x('store')::uuid, tl565.x('buyer')::uuid, jsonb_build_array(jsonb_build_object('kind', 'event_ticket', 'event_ticket_option_id', tl565.x(opt), 'quantity', 1,
      'event_days', tl565.x('days')::jsonb, 'attendees', jsonb_build_array(jsonb_build_object('name', nm, 'phone', tl565.ph(n)) || case when opt = 'std' then jsonb_build_object('days', tl565.x('days')::jsonb - 1) else '{}' end))),
    jsonb_build_object('business_date', public.sg_today(), 'manual_discount', 0, 'request_id', gen_random_uuid())) $$;
create function tl565.pay(inv uuid) returns text language sql as $$
  select case when (public.record_invoice_settlement(inv, jsonb_build_object('arrangements', '[]'::jsonb, 'receipts', jsonb_build_array(jsonb_build_object('key', 'line-0', 'payment_method_id', tl565.x('cash'),
    'amount', (select total_amount from public.invoices where id = inv), 'payment_date', public.sg_today()))), gen_random_uuid())->>'remaining_due')::numeric = 0 then 'paid' else 'not paid' end $$;
-- The website's messages, as the edge function hands them in.
create function tl565.web(typ text, body jsonb) returns jsonb language sql security definer as $$
  select public.event_web_call(tl565.x('hash'), case when typ in ('event_info', 'person', 'sync') then null else gen_random_uuid() end, typ, jsonb_build_object('type', typ, 'event', tl565.x('code')) || body) $$;
create function tl565.toks(whos text[]) returns jsonb language sql security definer as $$ select coalesce(jsonb_agg(tl565.x('t:' || w) order by n), '[]') from unnest(whos) with ordinality u(w, n) $$;
-- One person signs up (id: the form's); what they are told. Their link is kept as fx('t:<who>').
create function tl565.reg(who text, n int, id text default null, later int default 0) returns text language plpgsql security definer as $$
declare v jsonb; begin
  v := tl565.web('register', jsonb_build_object('registration', jsonb_build_object('registration_id', tl565.bid('REG', coalesce(id, who)), 'submitted_at', now(), 'referral_code', null, 'entry_price_cents', 1000,
    'people', jsonb_build_array(jsonb_build_object('position', 1, 'first_name', who, 'last_name', 'Race', 'phone', tl565.ph(n), 'email', 'tl565r-' || lower(who) || '@example.com', 'days', jsonb_build_array(public.sg_today() + 14 + later), 'vip', false)))));
  if v->'people'->0->>'upgrade_token' is not null then insert into tl565.fx values ('t:' || who, v->'people'->0->>'upgrade_token') on conflict (k) do update set v = excluded.v; end if;
  return case when v->>'status' <> 'registered' then coalesce(v->>'reason', v->>'error', v::text) when (v->'people'->0->>'already_registered')::boolean then 'already' else v->'people'->0->>'entry' end;
end $$;
create function tl565.checkout(tag text, vips text[], entries text[]) returns text language sql as $$
  select coalesce(v->>'reason', v->>'error', v->>'status') from tl565.web('vip_checkout', jsonb_build_object('order', jsonb_build_object('order_id', tl565.bid('VIP', tag), 'upgrade_tokens', tl565.toks(vips), 'entry_tokens', tl565.toks(entries),
    'payer', jsonb_build_object('name', 'Payer', 'email', 'tl565r@example.com', 'phone', null), 'livemode', true, 'checkout_opened_at', now()))) v $$;
create function tl565.paid(tag text, vips text[], entries text[], cents int) returns text language sql as $$
  select coalesce(v->>'reason', v->>'error', v->>'status') from tl565.web('vip_paid', jsonb_build_object('payment', jsonb_build_object('order_id', tl565.bid('VIP', tag), 'provider', 'hitpay', 'upgrade_tokens', tl565.toks(vips), 'entry_tokens', tl565.toks(entries),
    'payment_request_id', tl565.uid('r' || tag || tl565.x('sfx')), 'payment_id', tl565.uid('p' || tag || tl565.x('sfx')), 'amount_cents', cents, 'currency', 'SGD', 'livemode', true, 'paid_at', now(),
    'payer', jsonb_build_object('name', 'Payer', 'email', 'tl565r@example.com', 'phone', null)))) v $$;
create function tl565.o(tag text) returns public.event_vip_orders language sql stable security definer as $$ select * from public.event_vip_orders where order_id = tl565.bid('VIP', tag) $$;
create function tl565.orders(pat text) returns text language sql stable security definer as $$
  select coalesce(string_agg(n || ' ' || s, ', ' order by s), 'none') from (select status || case when status = 'pending' and expires_at <= now() then ' (ran out)' else '' end as s, count(*) as n
    from public.event_vip_orders where payer_name = 'Payer' and order_id in (select tl565.bid('VIP', pat || i) from generate_series(1, 20) i) group by 1) x $$;
create function tl565.person(who text) returns uuid language sql stable security definer as $$ select id from public.event_registration_people where upgrade_token = tl565.x('t:' || who) $$;
-- How people stand on the guest list: each of their entries that is on it.
create function tl565.who(pat text) returns text language sql stable security definer as $$
  select coalesce(string_agg(g.name || ' ' || case when g.source = 'free' then 'free' when g.ticket_option_id::text = tl565.x('std') then 'Standard' when g.upgrade_of is not null then 'VIP by upgrade' else 'VIP' end, ', ' order by g.name, g.created_at), 'nobody')
    from public.event_guests g where g.event_id = tl565.x('ev')::uuid and g.status = 'registered' and g.name like pat $$;
create function tl565.room(n int) returns void language sql security definer as $$
  update public.event_vip_limits set people_limit = (select people from public.event_vip_count(tl565.x('ev')::uuid)) + n where event_id = tl565.x('ev')::uuid $$;
-- What must never be: more VIP than the limit; one person twice on the list (a Standard ticket or an upgrade, and another
-- entry beside it); someone on the list whose ticket is not paid; an order marked invoiced with somebody left out.
create function tl565.wrong() returns text language sql stable security definer as $$
  select nullif(concat_ws(', ', (select 'over the limit' from public.event_vip_limits l, public.event_vip_count(l.event_id) c where l.event_id = tl565.x('ev')::uuid and c.on_list > l.people_limit),
    (select 'twice: ' || min(g.name) from public.event_guests g where g.event_id = tl565.x('ev')::uuid and g.status = 'registered' group by lower(g.name), g.phone
      having count(*) > 1 and bool_or(g.source = 'free' or g.ticket_option_id::text = tl565.x('std') or g.upgrade_of is not null) limit 1),
    (select 'not paid: ' || min(g.name) from public.event_guests g join public.event_registration_people p on g.id in (p.free_guest_id, p.vip_guest_id) join public.invoices i on i.id = g.invoice_id
      where g.event_id = tl565.x('ev')::uuid and g.status = 'registered' and i.status <> 'paid'),
    (select 'left out: ' || min(o.order_id) from public.event_vip_orders o join public.event_vip_order_people op on op.order_ref = o.id where o.event_id = tl565.x('ev')::uuid and o.status = 'invoiced' and op.invoice_id is null)), '') $$;
do $$
declare s text := upper(substr(md5(random()::text), 1, 6)); u uuid := gen_random_uuid(); st uuid; x uuid; n text; pm uuid[] := '{}'; v1 uuid; src uuid; e uuid; r jsonb;
begin
  insert into tl565.fx values ('sfx', s), ('owner', u::text), ('code', 'TL565R-' || s), ('days', jsonb_build_array(public.sg_today() + 14, public.sg_today() + 15, public.sg_today() + 16)::text);
  insert into auth.users(id, email) values (u, 'tl565race-' || lower(s) || '@example.invalid');
  insert into public.profiles(id, full_name, email, role, is_active) values (u, 'TL565 Race Owner', 'tl565race-' || lower(s) || '@example.invalid', 'owner', true);
  insert into public.app_settings(id) values (true) on conflict (id) do nothing;
  perform set_config('request.jwt.claim.sub', u::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  insert into public.stores(name, code, country_code) values ('TL565 Race ' || s, 'TL565R' || s, 'SG') returning id into st;
  insert into public.payment_methods(name, is_active) values ('TL565 Race Cash ' || s, true) returning id into x; insert into tl565.fx values ('cash', x::text), ('store', st::text);
  foreach n in array array['HitPay (online)', 'PayNow', 'Bank Transfer'] loop
    x := null; select id into x from public.payment_methods where lower(btrim(name)) = lower(n) and deleted_at is null order by created_at limit 1;
    if x is null then insert into public.payment_methods(name, is_active) values (n, true) returning id into x; else update public.payment_methods set is_active = true where id = x; end if;
    pm := pm || x;
  end loop;
  insert into public.customer_source_options(label, is_active, requires_details, sort_order) values ('TL565 Race ' || s, true, true, 9999) returning id into src;
  insert into public.vouchers(name, code, voucher_kind, qty_type, selling_price, is_active) values ('TL565 Race 3-in-1 ' || s, 'TL565R' || s, 'normal', 'unlimited', 216, true) returning id into v1;
  insert into public.voucher_store_prices(voucher_id, store_id, selling_price, available_at_store) values (v1, st, 216, true);
  e := public.event_save(jsonb_build_object('name', 'TL565 Race ' || s, 'days', (select jsonb_agg(jsonb_build_object('day', d)) from jsonb_array_elements_text(tl565.x('days')::jsonb) d), 'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', '3 Days', 'days_count', 3, 'price', 94))));
  insert into tl565.fx values ('ev', e::text), ('vip', (select id::text from public.event_ticket_options where event_id = e));
  perform public.event_web_settings_save(e, jsonb_build_object('code', 'TL565R-' || s, 'mode', 'live', 'venue', null, 'store_id', st, 'acting_profile_id', u, 'vip_option_id', tl565.x('vip'),
    'vip_voucher_ids', jsonb_build_array(v1), 'gift_product_ids', '[]'::jsonb, 'hitpay_payment_method_id', pm[1], 'paynow_payment_method_id', pm[2], 'bank_payment_method_id', pm[3], 'source_option_id', src,
    'source_details', 'TL565 race', 'sync_url', null));
  perform public.event_entry_save(e, true, 10, true);
  insert into tl565.fx select k.k, case k.k when 'std' then q.standard_option_id else q.upgrade_option_id end::text from public.event_paid_entry q, (values ('std'), ('up')) k(k) where q.event_id = e;
  r := public.event_web_key_create(e, 'live', 'TL565 race'); insert into tl565.fx values ('hash', encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
  perform public.event_vip_limit_save(e, 100);
  insert into public.customers(full_name, phone) values ('Race Buyer', tl565.ph(0)) returning id into x; insert into tl565.fx values ('buyer', x::text);
end $$;
-- The limit on a website's requests (120 in 10 minutes) is not what is tested here: on this copy none of them count.
alter table public.event_web_requests alter column received_at set default now() - interval '11 minutes';
create sequence public.tl565_numbers start 500000;
create or replace function public.next_invoice_no() returns text language sql security definer set search_path to 'public', 'pg_temp' as
$$ select 'INV-' || to_char(now(), 'YYYY') || '-' || nextval('public.tl565_numbers') $$;
create sequence tl565.orders_no; grant usage on sequence tl565.orders_no to public;
-- What staff do about someone, by the first name of their sign-up: take them off the list, put them back, close it.
create function tl565.guest(who text) returns uuid language sql stable security definer as $$ select free_guest_id from public.event_registration_people where id = tl565.person(who) $$;
create function tl565.staff(what text, who text) returns text language plpgsql as $$ begin
  perform tl565.login();
  case what when 'off' then perform public.event_set_guest_cancelled(tl565.guest(who), true, 'race');
            when 'back' then perform public.event_set_guest_cancelled(tl565.guest(who), false, null);
            else perform public.event_registration_close(tl565.person(who), 'race'); end case;
  return 'staff ' || what; end $$;
-- How often they signed up, whether they wait for staff (and for which days: 1, 2, 3), and what their first link says.
create function tl565.stand(who text) returns text language sql stable security definer as $$
  select (select count(*) from public.event_registration_people x where x.first_name = who and x.last_name = 'Race') || ' sign-up, hold '
      || case when p.match = 'closed' then 'none (closed)' when p.signed_up_again_at is null then 'never' when p.signed_up_again_resolved_at is null then 'open' else 'done' end
      || coalesce(' ' || (select string_agg((d - public.sg_today() - 13)::text, '' order by d) from unnest(p.signed_up_again_days) d), '') || ', ' || tl565.who(who || ' %')
    from public.event_registration_people p where p.id = tl565.person(who) $$;
create function tl565.days(who text) returns text language sql stable security definer as $$ select string_agg((gd.day - public.sg_today() - 13)::text, '' order by gd.day) from public.event_guest_days gd join public.event_registration_people p on p.free_guest_id = gd.guest_id where p.id = tl565.person(who) $$;
create function tl565.says(who text) returns text language sql security definer as $$ select concat_ws(' ', v->>'entry', v->>'vip', coalesce(v->>'reason', 'open'), v->>'can_pay_entry') from (select tl565.web('person', jsonb_build_object('upgrade_token', tl565.x('t:' || who)))->'person' as v) x $$;
-- What else must never be: a new sign-up of somebody staff took off (their own one still there, not closed); a checkout
-- open for somebody whose registration staff closed.
create function tl565.back_in() returns text language sql stable security definer as $$
  select nullif(concat_ws(', ', (select 'signed up as new after being taken off: ' || min(b.full_name) from public.event_registration_people a join public.event_guests g on g.id = a.free_guest_id
      join public.event_registration_people b on b.event_id = a.event_id and b.id <> a.id and b.phone_norm = a.phone_norm and b.full_name = a.full_name and b.created_at > g.cancelled_at
     where a.event_id = tl565.x('ev')::uuid and a.match <> 'closed' and g.source = 'free' and g.status = 'cancelled'),
    (select 'open for somebody closed: ' || min(o.order_id) from public.event_vip_orders o join public.event_vip_order_people op on op.order_ref = o.id join public.event_registration_people p on p.id = op.person_id
      where o.event_id = tl565.x('ev')::uuid and p.match = 'closed' and o.status = 'pending' and o.expires_at > now())), '') $$;
create function tl565.fee(yes boolean) returns void language plpgsql as $$ begin perform tl565.login(); perform public.event_entry_save(tl565.x('ev')::uuid, true, 10, yes); end $$;
-- One thing at random, for one of 8 people who began free: signing up again, taken off, put back, closed, a checkout, money
-- for one, a ticket at the counter, that ticket cancelled, their page, the website's guest list.
create function tl565.op(s int, i int) returns text language plpgsql security definer as $$
declare r float := random(); k int := 1 + floor(random() * 8); w text := 'Z' || k; ev uuid := tl565.x('ev')::uuid; v jsonb; o record; tag text; inv uuid; did text; begin
  if r < 0.30 then perform pg_advisory_xact_lock_shared(567, k); did := 'signed up: ' || tl565.reg(w, 300 + k, 'z' || nextval('tl565.orders_no'), floor(random() * 3)::int);
  elsif r < 0.54 then if tl565.guest(w) is null or (r >= 0.44 and not pg_try_advisory_xact_lock(567, k)) then return 'nothing'; end if; did := tl565.staff(case when r < 0.44 then 'off' else 'back' end, w);
  elsif r < 0.60 then if not pg_try_advisory_xact_lock(567, k) then return 'nothing'; end if; did := tl565.staff('close', w);
  elsif r < 0.74 then
    v := (tl565.web('person', jsonb_build_object('upgrade_token', tl565.x('t:' || w))))->'person'; tag := 'z' || nextval('tl565.orders_no');
    did := 'checkout: ' || case when random() < 0.6 then tl565.checkout(tag, '{}', array[w]) else tl565.checkout(tag, array[w], '{}') end;
  elsif r < 0.84 then
    select x.order_id, x.id, x.amount_total_cents, array(select p.upgrade_token from public.event_vip_order_people op join public.event_registration_people p on p.id = op.person_id where op.order_ref = x.id and op.ticket <> 'standard' order by op.position) as vt,
           array(select p.upgrade_token from public.event_vip_order_people op join public.event_registration_people p on p.id = op.person_id where op.order_ref = x.id and op.ticket = 'standard' order by op.position) as et
      into o from public.event_vip_orders x where x.event_id = ev and x.provider = 'hitpay' and x.status in ('pending', 'dismissed') and x.amount_paid_cents is null
       and exists (select 1 from public.event_vip_order_people op join public.event_registration_people p on p.id = op.person_id where op.order_ref = x.id and p.first_name like 'Z%') order by x.created_at desc, random() limit 1;
    if o.id is null then return 'nothing'; end if;
    perform pg_advisory_xact_lock_shared(567, substr(p.first_name, 2)::int) from public.event_vip_order_people op join public.event_registration_people p on p.id = op.person_id where op.order_ref = o.id;
    v := tl565.web('vip_paid', jsonb_build_object('payment', jsonb_build_object('order_id', o.order_id, 'provider', 'hitpay', 'upgrade_tokens', to_jsonb(o.vt), 'entry_tokens', to_jsonb(o.et), 'payment_request_id', tl565.uid('r' || o.order_id),
      'payment_id', tl565.uid('p' || o.order_id), 'amount_cents', o.amount_total_cents, 'currency', 'SGD', 'livemode', true, 'paid_at', now(), 'payer', jsonb_build_object('name', 'Payer', 'email', 'tl565r@example.com', 'phone', null))));
    did := 'paid: ' || coalesce(v->>'reason', v->>'error', v->>'status');
  elsif r < 0.90 then perform tl565.login(); inv := tl565.sell('std', w || ' Race', 300 + k); perform tl565.pay(inv); did := 'counter';
  elsif r < 0.95 then
    select g.invoice_id into inv from public.event_guests g where g.event_id = ev and g.name = w || ' Race' and g.source = 'ticket' and g.status = 'registered' limit 1;
    if inv is null or not pg_try_advisory_xact_lock(565, hashtext(inv::text)) then return 'nothing'; end if;
    perform tl565.login(); perform public.cancel_invoice_recorded(inv, 'race', gen_random_uuid()); did := 'cancelled';
  elsif r < 0.98 then perform tl565.web('person', jsonb_build_object('upgrade_token', tl565.x('t:' || w))); did := 'page';
  else update public.event_web_settings set last_sync_at = null where event_id = ev; v := tl565.web('sync', '{}'); did := 'list'; end if;
  perform pg_sleep(random() * 0.03);
  return did; end $$;
SQL

# Each racer is a connection of its own; all start at the same moment, and each keeps its transaction open a moment.
start_race() { rm -f "$T"/out.* "$T"/err.*; PIDS=''; q "select tl565.web('event_info', '{}')" >/dev/null; AT=$(q "select clock_timestamp() + interval '1.2 seconds'"); N=0; }
racer() { # racer role sql [seconds after the others]
  N=$((N + 1))
  ( printf "select pg_sleep(greatest(0, extract(epoch from ('%s'::timestamptz - clock_timestamp()))) + %s) \\\\g /dev/null\nbegin;\nset local role %s;\n%s\n%s\nselect pg_sleep(0.2) \\\\g /dev/null\ncommit;\n\\\\echo DONE\n" \
      "$AT" "${3:-0}" "$1" "$([ "$1" = authenticated ] && echo 'select tl565.login() \g /dev/null')" "$2" \
    | psql -X -q -At -v ON_ERROR_STOP=1 >"$T/out.$N" 2>"$T/err.$N" || true ) &
  PIDS="$PIDS $!"
}
finish() { for p in $PIDS; do wait "$p" || true; done; }
errs() { cat "$T"/err.* | grep 'ERROR' | grep -Evc "${1:-nothing at all}" || true; }
dead() { cat "$T"/err.* | grep -c deadlock || true; }
says() { cat "$T"/out.* | grep -Ev '^(DONE)?$' | sort | uniq -c | sed -e 's/^ *//' | paste -s -d ',' - | sed -e 's/,/, /g'; }
web() { racer service_role "select tl565.$1;" "${2:-0}"; }
staff() { racer authenticated "select tl565.staff('$1', '$2');" "${3:-0}"; }
one_of() { R=$1; shift; for w in "$@"; do [ "$R" = "$w" ] && { echo fits; return; }; done; echo "$R"; }
# Each pair at once, and each a little later than the other.
DELAYS='0/0 0/0.08 0.08/0'
free() { q "select tl565.fee(false); $1; select tl565.fee(true)" >/dev/null; }

# Everybody of these races signs up free for day 1, before the website takes the fee; then it does.
free "$(for t in 1 2 3; do echo "select tl565.reg('Ann$t', $((10 + t))), tl565.reg('Cat$t', $((20 + t))), tl565.reg('Dee$t', $((30 + t))), tl565.reg('Eve$t', $((40 + t))), tl565.reg('Fay$t', $((50 + t)));"; done) select tl565.reg('Bob', 61); select tl565.reg('Z' || k, 300 + k) from generate_series(1, 8) k"

# R1 taken off as they sign up again
t=0; for d in $DELAYS; do t=$((t + 1))
  start_race; web "reg('Ann$t', $((10 + t)), 'ann$t-2', 1)" "${d%/*}"; staff off "Ann$t" "${d#*/}"; finish
  S=$(q "select tl565.stand('Ann$t')"); q "select tl565.reg('Ann$t', $((10 + t)), 'ann$t-3', 2)" >/dev/null
  check "$(one_of "$S" '1 sign-up, hold open 2, nobody' '1 sign-up, hold never, nobody'), $(says), $(errs) errors; next time $(q "select tl565.stand('Ann$t')" | sed 's/open 23/open/;s/open 3/open/')" "fits, 1 already, 1 staff off, 0 errors; next time 1 sign-up, hold open, nobody" "R1 taken off as they sign up again ($t of 3): off the list, never someone new (${S#*, })"
done

# R2 five sign-ups at once of somebody taken off
q "select tl565.staff('off', 'Bob')" >/dev/null
start_race; for i in 1 2 3 4 5; do web "reg('Bob', 61, 'bob-$i', $((i % 3)))"; done; finish
check "$(says), $(errs) errors, $(q "select tl565.stand('Bob') || ', ' || (select count(*) from public.audit_logs where action = 'event_guest_register_again_refused' and record_id = p.free_guest_id) || ' in the Audit Log' from public.event_registration_people p where p.id = tl565.person('Bob')")" \
  "5 already, 0 errors, 1 sign-up, hold open 123, nobody, 5 in the Audit Log" "R2 five sign-ups at once of somebody taken off: one hold, with every day asked, and each try in the Audit Log"

# R3 put back by staff as they sign up again
t=0; for d in $DELAYS; do t=$((t + 1)); q "select tl565.staff('off', 'Cat$t'); select tl565.reg('Cat$t', $((20 + t)), 'cat$t-2', 1)" >/dev/null
  start_race; web "reg('Cat$t', $((20 + t)), 'cat$t-3', 2)" "${d%/*}"; staff back "Cat$t" "${d#*/}"; finish
  check "$(says), $(errs) errors, $(q "select tl565.stand('Cat$t')" | sed 's/done 23*/done/'), days $(q "select tl565.days('Cat$t')")" "1 already, 1 staff back, 0 errors, 1 sign-up, hold done, Cat$t Race free, days 123" "R3 put back as they sign up again ($t of 3): on the list once, free, with every day asked"
done

# R4 a hold closed by staff as they sign up again
t=0; for d in $DELAYS; do t=$((t + 1)); q "select tl565.staff('off', 'Dee$t'); select tl565.reg('Dee$t', $((30 + t)), 'dee$t-2', 1)" >/dev/null
  start_race; web "reg('Dee$t', $((30 + t)), 'dee$t-3', 2)" "${d%/*}"; staff close "Dee$t" "${d#*/}"; finish; S=$(q "select tl565.stand('Dee$t')")
  check "$(one_of "$S" '1 sign-up, hold open 3, nobody' '1 sign-up, hold done 23, nobody'), $(says), $(errs) errors, $(q "select tl565.says('Dee$t')")" "fits, 1 already, 1 staff close, 0 errors, cancelled none cancelled false" "R4 their hold closed as they sign up again ($t of 3): off the list, nothing to pay (${S#*, })"
done

# R5 the registration itself closed (taken off, not signed up again yet) as they sign up again
t=0; for d in $DELAYS; do t=$((t + 1)); q "select tl565.staff('off', 'Eve$t'); insert into tl565.fx values ('t:Eve$t-1', tl565.x('t:Eve$t'))" >/dev/null
  start_race; web "reg('Eve$t', $((40 + t)), 'eve$t-2', 1)" "${d%/*}"; staff close "Eve$t" "${d#*/}"; finish
  S="$(says) $(q "select string_agg(case match when 'closed' then 'closed' else 'open' end || case when signed_up_again_at is null then '' when signed_up_again_resolved_at is null then ' held' else ' done' end, ', ' order by created_at) from public.event_registration_people where first_name = 'Eve$t'")"
  check "$(one_of "$S" '1 already, 1 staff close open done' '1 staff close, 1 unpaid closed, open'), $(q "select tl565.who('Eve$t %')"), $(errs) errors" "fits, nobody, 0 errors" "R5 the registration closed as they sign up again ($t of 3): the hold is closed with it, or they sign up as anyone and pay ($S)"
done

# R6 a ticket sold at the counter to somebody taken off, as they sign up again
t=0; for d in $DELAYS; do t=$((t + 1)); q "select tl565.staff('off', 'Fay$t')" >/dev/null
  start_race; web "reg('Fay$t', $((50 + t)), 'fay$t-2', 1)" "${d%/*}"; racer authenticated "select 'counter ' || tl565.pay(tl565.sell('std', 'Fay$t Race', $((50 + t))));" "${d#*/}"; finish; S=$(q "select tl565.stand('Fay$t')")
  check "$(one_of "$S" "1 sign-up, hold open 2, Fay$t Race Standard" "1 sign-up, hold never, Fay$t Race Standard"), $(says), $(errs) errors, $(q "select tl565.says('Fay$t')")" "fits, 1 already, 1 counter paid, 0 errors, free none other_record false" "R6 a ticket sold as they sign up again ($t of 3): on the list once, by that ticket, and their link says no more (${S#*, })"
done

# R7 their registration closed as they start a payment (a page left open)
t=0; for d in $DELAYS; do t=$((t + 1)); q "select tl565.reg('Gus$t', $((70 + t)))" >/dev/null
  start_race; web "checkout('gus$t', '{}', array['Gus$t'])" "${d%/*}"; staff close "Gus$t" "${d#*/}"; finish; S="$(says), $(q "select tl565.orders('gus')")"
  check "$(one_of "$(says)" '1 ok, 1 staff close' '1 person_cancelled, 1 staff close'), $(errs) errors, open for them: $(q "select count(*) from public.event_vip_orders where order_id = tl565.bid('VIP', 'gus$t') and status = 'pending'"), asked again $(q "select tl565.checkout('gus$t-b', '{}', array['Gus$t'])")" "fits, 0 errors, open for them: 0, asked again person_cancelled" "R7 closed by staff as they start to pay ($t of 3): nothing stays open to pay ($(says))"
done

# R8 a checkout closed by staff as the visitor goes back and forth between two
t=0; for d in $DELAYS; do t=$((t + 1)); q "select tl565.reg('Hal$t', $((80 + t))); select tl565.checkout('hal$t', '{}', array['Hal$t'])" >/dev/null
  start_race; web "checkout('hal$t-v', array['Hal$t'], '{}'); select tl565.checkout('hal$t', '{}', array['Hal$t'])" "${d%/*}"; racer authenticated "select 'closed ' || (public.event_vip_order_dismiss((tl565.o('hal$t')).id, 'replaced by mistake', true)->>'ok');" "${d#*/}"; finish
  S=$(q "select (o).status || coalesce(' ' || (o).reason_before_dismiss, '') from (select tl565.o('hal$t') as o) x"); C=$(cat "$T"/out.2 | grep -c '^closed true' || true)
  check "$(one_of "$C $S" '1 dismissed' '0 pending'), $(dead) deadlocks, asked again $(q "select tl565.checkout('hal$t', '{}', array['Hal$t'])" | sed "s/^$([ "$C" = 1 ] && echo id_reused || echo ok)\$/as it should/")" "fits, 0 deadlocks, asked again as it should" "R8 closed by staff as the visitor goes back to it ($t of 3): once staff closed it, it stays closed ($([ "$C" = 1 ] && echo closed || echo 'staff were told it had changed'))"
done
check "$(q "select coalesce(tl565.wrong(), tl565.back_in(), 'nothing')")" "nothing" "R1 to R8: nobody twice, nobody unpaid on the list, nobody back but by staff or a ticket"

# R9 taken off by staff as their VIP payment is made; and their free entry, some time later
t=0; for d in 0.08/0 0/0 0/0.08; do t=$((t + 1)); free "select tl565.reg('Ivy$t', $((90 + t))); select tl565.checkout('ivy$t', array['Ivy$t'], '{}')"
  start_race; web "paid('ivy$t', array['Ivy$t'], '{}', 9400)" "${d%/*}"; staff off "Ivy$t" "${d#*/}"; finish; S=$(q "select tl565.who('Ivy$t %')"); M=$(says)
  start_race; staff back "Ivy$t"; finish
  check "$(one_of "$M, $S" "1 invoiced, 1 staff off, Ivy$t Race VIP" "1 needs_review, 1 staff off, nobody"), $(q "select tl565.who('Ivy$t %')"), $(errs 'is a VIP guest: their VIP record is on the list') other errors" \
    "fits, $([ "$S" = nobody ] && echo "Ivy$t Race free" || echo "Ivy$t Race VIP"), 0 other errors" "R9 taken off as their VIP payment is made ($t of 3), and put back later: on the list once ($M)"
done

# R10 all of it at random for 8 people, 5 connections, and the guest list looked at all the while
WATCH="do \$\$ declare w text; n int := 0; begin while not exists (select 1 from tl565.gate where gate.n = 9) loop w := coalesce(w, tl565.wrong(), tl565.back_in()); n := n + 1; perform pg_sleep(0.01); end loop;
  insert into tl565.fx values ('wrong', coalesce(w, 'nothing')), ('looks', n::text); end \$\$"
rm -f "$T"/out.* "$T"/err.*; psql -X -q -v ON_ERROR_STOP=1 -c "$WATCH" & WP=$!; PIDS=''
for s in 1 2 3 4 5; do ( i=0; while [ $i -lt 70 ]; do i=$((i + 1)); echo "select tl565.op($s, $i);"; done | psql -X -q -At >"$T/out.$s" 2>"$T/err.$s" || true ) & PIDS="$PIDS $!"; done
finish; q "insert into tl565.gate values (9)"; wait $WP
tally() { sort | uniq -c | sort -rn | sed -e 's/^ *//' | paste -s -d ',' - | sed -e 's/,/, /g'; }
echo "      R10 what was done: $(cat "$T"/out.* | tally)"
echo "      R10 what was refused: $(cat "$T"/err.* | grep ERROR | sed -e 's/^ERROR: *//' -e 's/Z[0-9]* Race/Someone/g' -e 's/INV-[0-9]*-[0-9]*/INV/g' -e 's/[0-9][0-9]*/N/g' | cut -c1-90 | tally)"
check "$(q "select tl565.x('wrong') || ' ' || (tl565.x('looks')::int > 50)")" "nothing true" "R10 $(q "select tl565.x('looks')") looks at the guest list while all of it ran: never one person twice, never unpaid, never back but by staff or a ticket"
OK='VIP is full|is VIP already|has a Standard ticket already|on the guest list already|is already closed|is not waiting for staff any more|A ticket guest comes from an invoice|is a VIP guest: their VIP record|cancel or refund (their VIP|its) invoice instead|deal with it on Website orders first'
cat "$T"/err.* | grep ERROR | grep -Ev "$OK" | sort | uniq -c | head -5 || true
check "$(errs "$OK") other errors, $(dead) deadlocks" "0 other errors, 0 deadlocks" "R10 whatever was refused was refused for a reason staff can read, and nothing locked up"
check "$(q "select (select count(*) from public.event_vip_orders o where o.event_id = tl565.x('ev')::uuid and o.amount_paid_cents is not null and o.status not in ('invoiced', 'needs_review')) || ' payments lost, ' || (select count(*) from public.event_vip_orders o where o.event_id = tl565.x('ev')::uuid and o.status = 'needs_review' and o.review_reason is null) || ' waiting without a reason'")" \
  "0 payments lost, 0 waiting without a reason" "R10 and every payment is an invoice, or waits for a Manager and says why"
[ "$FAILED" = 0 ] && echo "ALL PASSED" || { echo "FAILED"; exit 1; }
