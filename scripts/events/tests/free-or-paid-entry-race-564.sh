#!/bin/sh
# Paying the entry fee on the website at the same moment (564): nobody ends up with two tickets, no payment is lost, only
# one checkout of a person stays open, the VIP limit holds, and no deadlock.
#
# Each race is many connections that start together and each keep their transaction open for a moment, as a slow one
# would: sign-ups, checkouts, HitPay's payment messages, sales at the counter, staff matching someone, closing a checkout,
# the setting changed. Last, all of it at random for some seconds, with the guest list looked at all the while.
#
# DISPOSABLE COPY ONLY, with 564 in: this COMMITS invented rows (a login, a store, an event "FP564 Race ...", a website,
# registrations on ACMA's fictional +61 2 5550 phones) and leaves them; drop the copy after. The connection comes from
# the usual PG* variables. As in standard-ticket-race-561.sh, invoice numbers come from a sequence on this copy.
#   PGDATABASE=m564_race sh scripts/events/tests/free-or-paid-entry-race-564.sh
set -eu
q() { psql -X -q -At -v ON_ERROR_STOP=1 -c "$1"; }
[ "$(q "select current_database() <> 'postgres' and to_regprocedure('public.event_web_takes_entry(uuid)') is not null")" = t ] || { echo "FAIL: 564 is not in on this copy"; exit 1; }
[ "$(q "select count(*) from public.events where name like 'FP564 Race %'")" = 0 ] || { echo "FAIL: use a fresh copy"; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FAILED=0
check() { if [ "$1" = "$2" ]; then echo "PASS  $3"; else echo "FAIL  $3: expected '$2', got '$1'"; FAILED=1; fi; }

psql -X -q -v ON_ERROR_STOP=1 >/dev/null <<'SQL'
create schema fp564;
grant usage on schema fp564 to authenticated, service_role;
create table fp564.fx(k text primary key, v text);
create table fp564.gate(n int primary key);
create function fp564.x(text) returns text language sql stable security definer as $$ select v from fp564.fx where k = $1 $$;
create function fp564.ph(n int) returns text language sql as $$ select '+6125550' || lpad((4000 + n)::text, 4, '0') $$;
create function fp564.login() returns void language sql as $$ select set_config('request.jwt.claim.sub', fp564.x('owner'), true), set_config('request.jwt.claim.role', 'authenticated', true) $$;
create function fp564.bid(p text, tag text) returns text language sql security definer as $$ select p || '-' || to_char(public.sg_today(), 'YYYYMMDD') || '-' || upper(substr(md5(fp564.x('sfx') || p || tag), 1, 8)) $$;
create function fp564.uid(s text) returns text language sql as
$$ select substr(md5(s), 1, 8) || '-' || substr(md5(s), 9, 4) || '-4' || substr(md5(s), 14, 3) || '-a' || substr(md5(s), 18, 3) || '-' || substr(md5(s), 21, 12) $$;
-- A sale at the counter of one ticket ('std', 'up' or 'vip'), as the invoice form makes it; and its payment.
create function fp564.sell(opt text, nm text, n int) returns uuid language sql as $$
  select public.create_invoice_with_details(fp564.x('store')::uuid, fp564.x('buyer')::uuid, jsonb_build_array(jsonb_build_object('kind', 'event_ticket', 'event_ticket_option_id', fp564.x(opt), 'quantity', 1,
      'event_days', fp564.x('days')::jsonb, 'attendees', jsonb_build_array(jsonb_build_object('name', nm, 'phone', fp564.ph(n)) || case when opt = 'std' then jsonb_build_object('days', fp564.x('days')::jsonb - 1) else '{}' end))),
    jsonb_build_object('business_date', public.sg_today(), 'manual_discount', 0, 'request_id', gen_random_uuid())) $$;
create function fp564.pay(inv uuid) returns text language sql as $$
  select case when (public.record_invoice_settlement(inv, jsonb_build_object('arrangements', '[]'::jsonb, 'receipts', jsonb_build_array(jsonb_build_object('key', 'line-0', 'payment_method_id', fp564.x('cash'),
    'amount', (select total_amount from public.invoices where id = inv), 'payment_date', public.sg_today()))), gen_random_uuid())->>'remaining_due')::numeric = 0 then 'paid' else 'not paid' end $$;
-- The website's messages, as the edge function hands them in.
create function fp564.web(typ text, body jsonb) returns jsonb language sql security definer as $$
  select public.event_web_call(fp564.x('hash'), case when typ in ('event_info', 'person', 'sync') then null else gen_random_uuid() end, typ, jsonb_build_object('type', typ, 'event', fp564.x('code')) || body) $$;
create function fp564.toks(whos text[]) returns jsonb language sql security definer as $$ select coalesce(jsonb_agg(fp564.x('t:' || w) order by n), '[]') from unnest(whos) with ordinality u(w, n) $$;
-- One person signs up (id: the form's); what they are told. Their link is kept as fx('t:<who>').
create function fp564.reg(who text, n int, id text default null) returns text language plpgsql security definer as $$
declare v jsonb; begin
  v := fp564.web('register', jsonb_build_object('registration', jsonb_build_object('registration_id', fp564.bid('REG', coalesce(id, who)), 'submitted_at', now(), 'referral_code', null, 'entry_price_cents', 1000,
    'people', jsonb_build_array(jsonb_build_object('position', 1, 'first_name', who, 'last_name', 'Race', 'phone', fp564.ph(n), 'email', 'fp564r-' || lower(who) || '@example.com', 'days', jsonb_build_array(public.sg_today() + 14), 'vip', false)))));
  if v->'people'->0->>'upgrade_token' is not null then insert into fp564.fx values ('t:' || who, v->'people'->0->>'upgrade_token') on conflict (k) do update set v = excluded.v; end if;
  return case when v->>'status' <> 'registered' then coalesce(v->>'reason', v->>'error', v::text) when (v->'people'->0->>'already_registered')::boolean then 'already' else v->'people'->0->>'entry' end;
end $$;
create function fp564.checkout(tag text, vips text[], entries text[]) returns text language sql as $$
  select coalesce(v->>'reason', v->>'error', v->>'status') from fp564.web('vip_checkout', jsonb_build_object('order', jsonb_build_object('order_id', fp564.bid('VIP', tag), 'upgrade_tokens', fp564.toks(vips), 'entry_tokens', fp564.toks(entries),
    'payer', jsonb_build_object('name', 'Payer', 'email', 'fp564r@example.com', 'phone', null), 'livemode', true, 'checkout_opened_at', now()))) v $$;
create function fp564.paid(tag text, vips text[], entries text[], cents int) returns text language sql as $$
  select coalesce(v->>'reason', v->>'error', v->>'status') from fp564.web('vip_paid', jsonb_build_object('payment', jsonb_build_object('order_id', fp564.bid('VIP', tag), 'provider', 'hitpay', 'upgrade_tokens', fp564.toks(vips), 'entry_tokens', fp564.toks(entries),
    'payment_request_id', fp564.uid('r' || tag || fp564.x('sfx')), 'payment_id', fp564.uid('p' || tag || fp564.x('sfx')), 'amount_cents', cents, 'currency', 'SGD', 'livemode', true, 'paid_at', now(),
    'payer', jsonb_build_object('name', 'Payer', 'email', 'fp564r@example.com', 'phone', null)))) v $$;
create function fp564.o(tag text) returns public.event_vip_orders language sql stable security definer as $$ select * from public.event_vip_orders where order_id = fp564.bid('VIP', tag) $$;
create function fp564.orders(pat text) returns text language sql stable security definer as $$
  select coalesce(string_agg(n || ' ' || s, ', ' order by s), 'none') from (select status || case when status = 'pending' and expires_at <= now() then ' (ran out)' else '' end as s, count(*) as n
    from public.event_vip_orders where payer_name = 'Payer' and order_id in (select fp564.bid('VIP', pat || i) from generate_series(1, 20) i) group by 1) x $$;
create function fp564.person(who text) returns uuid language sql stable security definer as $$ select id from public.event_registration_people where upgrade_token = fp564.x('t:' || who) $$;
-- How people stand on the guest list: each of their entries that is on it.
create function fp564.who(pat text) returns text language sql stable security definer as $$
  select coalesce(string_agg(g.name || ' ' || case when g.source = 'free' then 'free' when g.ticket_option_id::text = fp564.x('std') then 'Standard' when g.upgrade_of is not null then 'VIP by upgrade' else 'VIP' end, ', ' order by g.name, g.created_at), 'nobody')
    from public.event_guests g where g.event_id = fp564.x('ev')::uuid and g.status = 'registered' and g.name like pat $$;
-- (The checkouts still open run out first: since 566 they hold their places on the website only, so that n places are n at
-- the counter too.)
create function fp564.room(n int) returns void language sql security definer as $$
  update public.event_vip_orders set expires_at = now() where status = 'pending' and expires_at > now() and event_id = fp564.x('ev')::uuid;
  update public.event_vip_limits set people_limit = (select people from public.event_vip_count(fp564.x('ev')::uuid)) + n where event_id = fp564.x('ev')::uuid $$;
-- What must never be: more VIP than the limit; one person twice on the list (a Standard ticket or an upgrade, and another
-- entry beside it); someone on the list whose ticket is not paid; an order marked invoiced with somebody left out.
create function fp564.wrong() returns text language sql stable security definer as $$
  select nullif(concat_ws(', ', (select 'over the limit' from public.event_vip_limits l, public.event_vip_count(l.event_id) c where l.event_id = fp564.x('ev')::uuid and c.on_list > l.people_limit),
    (select 'twice: ' || min(g.name) from public.event_guests g where g.event_id = fp564.x('ev')::uuid and g.status = 'registered' group by lower(g.name), g.phone
      having count(*) > 1 and bool_or(g.source = 'free' or g.ticket_option_id::text = fp564.x('std') or g.upgrade_of is not null) limit 1),
    (select 'not paid: ' || min(g.name) from public.event_guests g join public.event_registration_people p on g.id in (p.free_guest_id, p.vip_guest_id) join public.invoices i on i.id = g.invoice_id
      where g.event_id = fp564.x('ev')::uuid and g.status = 'registered' and i.status <> 'paid'),
    (select 'left out: ' || min(o.order_id) from public.event_vip_orders o join public.event_vip_order_people op on op.order_ref = o.id where o.event_id = fp564.x('ev')::uuid and o.status = 'invoiced' and op.invoice_id is null)), '') $$;
do $$
declare s text := upper(substr(md5(random()::text), 1, 6)); u uuid := gen_random_uuid(); st uuid; x uuid; n text; pm uuid[] := '{}'; v1 uuid; src uuid; e uuid; r jsonb;
begin
  insert into fp564.fx values ('sfx', s), ('owner', u::text), ('code', 'FP564R-' || s), ('days', jsonb_build_array(public.sg_today() + 14, public.sg_today() + 15, public.sg_today() + 16)::text);
  insert into auth.users(id, email) values (u, 'fp564race-' || lower(s) || '@example.invalid');
  insert into public.profiles(id, full_name, email, role, is_active) values (u, 'FP564 Race Owner', 'fp564race-' || lower(s) || '@example.invalid', 'owner', true);
  insert into public.app_settings(id) values (true) on conflict (id) do nothing;
  perform set_config('request.jwt.claim.sub', u::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  insert into public.stores(name, code, country_code) values ('FP564 Race ' || s, 'FP564R' || s, 'SG') returning id into st;
  insert into public.payment_methods(name, is_active) values ('FP564 Race Cash ' || s, true) returning id into x; insert into fp564.fx values ('cash', x::text), ('store', st::text);
  foreach n in array array['HitPay (online)', 'PayNow', 'Bank Transfer'] loop
    x := null; select id into x from public.payment_methods where lower(btrim(name)) = lower(n) and deleted_at is null order by created_at limit 1;
    if x is null then insert into public.payment_methods(name, is_active) values (n, true) returning id into x; else update public.payment_methods set is_active = true where id = x; end if;
    pm := pm || x;
  end loop;
  insert into public.customer_source_options(label, is_active, requires_details, sort_order) values ('FP564 Race ' || s, true, true, 9999) returning id into src;
  insert into public.vouchers(name, code, voucher_kind, qty_type, selling_price, is_active) values ('FP564 Race 3-in-1 ' || s, 'FP564R' || s, 'normal', 'unlimited', 216, true) returning id into v1;
  insert into public.voucher_store_prices(voucher_id, store_id, selling_price, available_at_store) values (v1, st, 216, true);
  e := public.event_save(jsonb_build_object('name', 'FP564 Race ' || s, 'days', (select jsonb_agg(jsonb_build_object('day', d)) from jsonb_array_elements_text(fp564.x('days')::jsonb) d), 'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', '3 Days', 'days_count', 3, 'price', 94))));
  insert into fp564.fx values ('ev', e::text), ('vip', (select id::text from public.event_ticket_options where event_id = e));
  perform public.event_web_settings_save(e, jsonb_build_object('code', 'FP564R-' || s, 'mode', 'live', 'venue', null, 'store_id', st, 'acting_profile_id', u, 'vip_option_id', fp564.x('vip'),
    'vip_voucher_ids', jsonb_build_array(v1), 'gift_product_ids', '[]'::jsonb, 'hitpay_payment_method_id', pm[1], 'paynow_payment_method_id', pm[2], 'bank_payment_method_id', pm[3], 'source_option_id', src,
    'source_details', 'FP564 race', 'sync_url', null));
  perform public.event_entry_save(e, true, 10, true);
  insert into fp564.fx select k.k, case k.k when 'std' then q.standard_option_id else q.upgrade_option_id end::text from public.event_paid_entry q, (values ('std'), ('up')) k(k) where q.event_id = e;
  r := public.event_web_key_create(e, 'live', 'FP564 race'); insert into fp564.fx values ('hash', encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
  perform public.event_vip_limit_save(e, 100);
  insert into public.customers(full_name, phone) values ('Race Buyer', fp564.ph(0)) returning id into x; insert into fp564.fx values ('buyer', x::text);
end $$;
-- The limit on a website's requests (120 in 10 minutes) is not what is tested here: on this copy none of them count.
alter table public.event_web_requests alter column received_at set default now() - interval '11 minutes';
create sequence public.fp564_numbers start 500000;
create or replace function public.next_invoice_no() returns text language sql security definer set search_path to 'public', 'pg_temp' as
$$ select 'INV-' || to_char(now(), 'YYYY') || '-' || nextval('public.fp564_numbers') $$;
create sequence fp564.orders_no; grant usage on sequence fp564.orders_no to public;
-- One thing at random, for one of 8 people: signing up, a checkout of what they still need (for one or two people), money
-- for one of the orders of the last moments, a sale at the counter, an invoice cancelled, a checkout closed by staff,
-- their page, the website's guest list.
create function fp564.op(s int, i int) returns text language plpgsql security definer as $$
declare r float := random(); k int := 1 + floor(random() * 8); k2 int := 1 + floor(random() * 8); w text := 'Z' || k; w2 text := 'Z' || k2; ev uuid := fp564.x('ev')::uuid; v jsonb; o record; tag text; inv uuid; did text; begin
  if r < 0.12 or fp564.x('t:' || w) is null then did := 'signed up: ' || fp564.reg(w, 300 + k, 'z' || nextval('fp564.orders_no'));
  elsif r < 0.40 then
    v := (fp564.web('person', jsonb_build_object('upgrade_token', fp564.x('t:' || w))))->'person'; tag := 'z' || nextval('fp564.orders_no');
    did := 'checkout: ' || case when coalesce((v->>'can_pay_entry')::boolean, false) and random() < 0.6
             then fp564.checkout(tag, '{}', case when k2 <> k and random() < 0.5 and fp564.x('t:' || w2) is not null then array[w, w2] else array[w] end) else fp564.checkout(tag, array[w], '{}') end;
  elsif r < 0.68 then
    select x.order_id, x.id, x.amount_total_cents, x.hitpay_payment_request_id, array(select p.upgrade_token from public.event_vip_order_people op join public.event_registration_people p on p.id = op.person_id where op.order_ref = x.id and op.ticket <> 'standard' order by op.position) as vt,
           array(select p.upgrade_token from public.event_vip_order_people op join public.event_registration_people p on p.id = op.person_id where op.order_ref = x.id and op.ticket = 'standard' order by op.position) as et
      into o from public.event_vip_orders x where x.event_id = ev and x.provider = 'hitpay' and exists (select 1 from public.event_vip_order_people op join public.event_registration_people p on p.id = op.person_id where op.order_ref = x.id and p.last_name = 'Race' and p.first_name like 'Z%')
       and (x.status = 'pending' or random() < 0.2) order by x.created_at desc, random() limit 1;
    if o.id is null then return 'nothing'; end if;
    v := fp564.web('vip_paid', jsonb_build_object('payment', jsonb_build_object('order_id', o.order_id, 'provider', 'hitpay', 'upgrade_tokens', to_jsonb(o.vt), 'entry_tokens', to_jsonb(o.et), 'payment_request_id', coalesce(o.hitpay_payment_request_id, fp564.uid('r' || o.order_id)),
      'payment_id', fp564.uid('p' || o.order_id), 'amount_cents', o.amount_total_cents, 'currency', 'SGD', 'livemode', true, 'paid_at', now(), 'payer', jsonb_build_object('name', 'Payer', 'email', 'fp564r@example.com', 'phone', null))));
    did := 'paid: ' || coalesce(v->>'reason', v->>'error', v->>'status');
  elsif r < 0.76 then perform fp564.login(); inv := fp564.sell(case when random() < 0.6 then 'std' else 'up' end, w || ' Race', 300 + k); perform fp564.pay(inv); did := 'counter';
  elsif r < 0.84 then
    select g.invoice_id into inv from public.event_guests g where g.event_id = ev and g.name = w || ' Race' and g.source = 'ticket' and g.status = 'registered' limit 1;
    if inv is null or not pg_try_advisory_xact_lock(564, hashtext(inv::text)) then return 'nothing'; end if;
    perform fp564.login(); perform public.cancel_invoice_recorded(inv, 'race', gen_random_uuid()); did := 'cancelled';
  elsif r < 0.90 then
    select x.id into inv from public.event_vip_orders x where x.event_id = ev and x.status = 'pending' order by random() limit 1;
    if inv is null then return 'nothing'; end if; perform fp564.login(); perform public.event_vip_order_dismiss(inv, 'race', true); did := 'checkout closed';
  elsif r < 0.95 then perform fp564.web('person', jsonb_build_object('upgrade_token', fp564.x('t:' || w))); did := 'page';
  else update public.event_web_settings set last_sync_at = null where event_id = ev; v := fp564.web('sync', '{}'); did := 'list'; end if;
  perform pg_sleep(random() * 0.03);
  return did; end $$;
SQL

# Each racer is a connection of its own; all start at the same moment, and each keeps its transaction open a moment.
start_race() { rm -f "$T"/out.* "$T"/err.*; PIDS=''; q "select fp564.web('event_info', '{}')" >/dev/null; AT=$(q "select clock_timestamp() + interval '1.4 seconds'"); N=0; }
racer() { # racer role sql [seconds after the others]
  N=$((N + 1))
  ( printf "select pg_sleep(greatest(0, extract(epoch from ('%s'::timestamptz - clock_timestamp()))) + %s) \\\\g /dev/null\nbegin;\nset local role %s;\n%s\n%s\nselect pg_sleep(0.2) \\\\g /dev/null\ncommit;\n\\\\echo DONE\n" \
      "$AT" "${3:-0}" "$1" "$([ "$1" = authenticated ] && echo 'select fp564.login() \g /dev/null')" "$2" \
    | psql -X -q -At -v ON_ERROR_STOP=1 >"$T/out.$N" 2>"$T/err.$N" || true ) &
  PIDS="$PIDS $!"
}
finish() { for p in $PIDS; do wait "$p" || true; done; }
done_n() { cat "$T"/out.* | grep -c '^DONE' || true; }
errs() { cat "$T"/err.* | grep 'ERROR' | grep -Evc "${1:-nothing at all}" || true; }
dead() { cat "$T"/err.* | grep -c deadlock || true; }
says() { cat "$T"/out.* | grep -Ev '^(DONE)?$' | sort | uniq -c | sed -e 's/^ *//' | paste -s -d ',' - | sed -e 's/,/, /g'; }
web() { racer service_role "select fp564.$1;" "${2:-0}"; }

# P1 one form sent 5 times at once, then 4 checkouts of that person at once, then all of them paid at once
start_race; for i in 1 2 3 4 5; do web "reg('Amy', 11)"; done; finish
check "$(says); $(q "select count(*) from public.event_registration_people where first_name = 'Amy'") sign-up, on the list: $(q "select fp564.who('Amy %')"), $(errs) errors" "5 unpaid; 1 sign-up, on the list: nobody, 0 errors" "P1 one form sent 5 times at once: one sign-up, and nobody on the list before the fee is paid"
start_race; for i in 1 2 3 4; do web "checkout('amy$i', '{}', array['Amy'])"; done; finish
check "$(says); $(q "select fp564.orders('amy')"); $(errs) errors" "4 ok; 3 dismissed, 1 pending; 0 errors" "P1 four checkouts of one person at once: one stays open, it replaced the others"
start_race; for i in 1 2 3 4; do web "paid('amy$i', '{}', array['Amy'], 1000)"; done; finish
check "$(q "select count(*) || ' payments, ' || (count(*) filter (where status = 'invoiced') <= 1 and bool_and(status in ('invoiced', 'needs_review'))) from public.event_vip_orders where amount_paid_cents = 1000 and order_id in (select fp564.bid('VIP', 'amy' || i) from generate_series(1, 4) i)"), $(q "select count(*) from public.event_guests where name = 'Amy Race'") = $(q "select count(*) from public.event_vip_orders where status = 'invoiced' and order_id in (select fp564.bid('VIP', 'amy' || i) from generate_series(1, 4) i)"), $(errs) errors" \
  "4 payments, true, $(q "select count(*) from public.event_guests where name = 'Amy Race' and status = 'registered'") = $(q "select count(*) from public.event_guests where name = 'Amy Race' and status = 'registered'"), 0 errors" "P1 all four paid at once ($(says)): at most one becomes a ticket, and each of the others waits for a Manager"

# P2 one payment reported 5 times at once (HitPay's message and the visitor's own return)
q "select fp564.reg('Ben', 12); select fp564.checkout('ben1', '{}', array['Ben'])" >/dev/null
start_race; for i in 1 2 3 4 5; do web "paid('ben1', '{}', array['Ben'], 1000)"; done; finish
check "$(says); $(q "select fp564.who('Ben %')"); $(q "select count(*) || ' of S\$' || sum(i.paid_amount) from public.event_guests g join public.invoices i on i.id = g.invoice_id where g.name = 'Ben Race'"); $(errs) errors" "5 invoiced; Ben Race Standard; 1 of S\$10.00; 0 errors" "P2 one payment reported 5 times at once: one invoice, and everyone gets its answer"

# P3 the fee paid online while the counter sells the same person a ticket (at once, each a little later than the other, and
# the counter well before: a sale takes longer than a payment message)
t=0; for d in "0 0 std" "0 0.1 std" "0.1 0 std" "0 0 vip" "0.5 0 std" "0.5 0 vip"; do t=$((t + 1)); set -- $d
  q "select fp564.reg('Cat$t', $((20 + t))); select fp564.checkout('cat$t', '{}', array['Cat$t'])" >/dev/null
  start_race; web "paid('cat$t', '{}', array['Cat$t'], 1000)" "$1"; racer authenticated "select 'counter ' || fp564.pay(fp564.sell('$3', 'Cat$t Race', $((20 + t))));" "$2"; finish
  R="$(q "select (fp564.o('cat$t')).status") $(cat "$T/out.2" | grep -c '^DONE' || true)"; case "$R" in "invoiced 0"|"needs_review 1") F=fits;; *) F="$R";; esac  # DONE: the sale was saved (a second ticket is refused as it is saved)
  check "$F, $(q "select count(*) filter (where g.status = 'registered') || ' on the list, ' || count(*) filter (where i.status = 'paid') || ' paid invoice' from public.event_guests g left join public.invoices i on i.id = g.invoice_id where g.name = 'Cat$t Race'"), $(dead) deadlocks" "fits, 1 on the list, 1 paid invoice, 0 deadlocks" "P3 the fee online and a $3 ticket at the counter ($t of 6): one of them; the money online ${R% *}"
done
check "$(q "select string_agg((fp564.o('cat' || t)).status, ', ' order by t) from generate_series(5, 6) t")" "needs_review, needs_review" "P3 with the counter first, the money online waits for a Manager both times"

# P4 two orders for the same two people, asked in opposite order; then both paid at once
q "select fp564.reg('Dee', 31); select fp564.reg('Dot', 32)" >/dev/null
start_race; for i in 1 3; do web "checkout('duo$i', '{}', array['Dee', 'Dot'])"; web "checkout('duo$((i + 1))', array['Dot'], array['Dee'])"; done; finish
check "$(q "select fp564.orders('duo')"), $(errs) errors" "3 dismissed, 1 pending, 0 errors" "P4 four checkouts for the same two people, in opposite order: one stays open"
start_race; for i in 1 3; do web "paid('duo$i', '{}', array['Dee', 'Dot'], 2000)"; web "paid('duo$((i + 1))', array['Dot'], array['Dee'], 10400)"; done; finish
check "$(q "select coalesce(fp564.wrong(), 'nothing')") wrong, $(q "select count(*) from public.event_vip_orders where amount_paid_cents is not null and status in ('invoiced', 'needs_review') and order_id in (select fp564.bid('VIP', 'duo' || i) from generate_series(1, 4) i)") payments kept, $(errs) errors" "nothing wrong, 4 payments kept, 0 errors" "P4 and all four paid at once ($(says)): nobody twice, every payment kept"

# P5 the last VIP place: S$84 online for people who paid the fee, S$94 online for people who have not, S$84 at the counter
for i in 1 2 3; do q "select fp564.reg('Eva$i', $((40 + i))); select fp564.checkout('eva$i', '{}', array['Eva$i']); select fp564.paid('eva$i', '{}', array['Eva$i'], 1000); select fp564.reg('Fay$i', $((50 + i))); select fp564.reg('Gus$i', $((60 + i))); select fp564.checkout('gus$i', '{}', array['Gus$i']); select fp564.paid('gus$i', '{}', array['Gus$i'], 1000)" >/dev/null; done
q "select fp564.room(1)" >/dev/null; P=$(q "select on_list from public.event_vip_count(fp564.x('ev')::uuid)")
start_race; for i in 1 2 3; do web "checkout('eup$i', array['Eva$i'], '{}')"; web "checkout('fup$i', array['Fay$i'], '{}')"; racer authenticated "select 'counter ' || fp564.pay(fp564.sell('up', 'Gus$i Race', $((60 + i))));"; done; finish
check "$(q "select on_list - $P || ' more VIP, ' || case when people - paid <= 1 then 'at most one checkout' else 'more than one checkout' end from public.event_vip_count(fp564.x('ev')::uuid)"), $(errs 'VIP is full') other errors; $(q "select count(*) from public.event_guests where (name like 'Eva_ Race' or name like 'Gus_ Race') and status = 'registered'") of 6 with a place" "1 more VIP, at most one checkout, 0 other errors; 6 of 6 with a place" "P5 the last VIP place asked for by nine at once: one is sold it, with at most one checkout beside it (566: until it is paid, a checkout keeps no place at the counter; $(says)), and everyone who paid the fee keeps their place"
q "select fp564.room(100)" >/dev/null

# P6 staff match someone to a customer as their payment arrives (at once, and each a little later than the other)
t=0; for d in "0 0" "0 0.1" "0.1 0"; do t=$((t + 1)); set -- $d
  q "insert into public.customers(full_name, phone) values ('Somebody Else $t', fp564.ph($((70 + t))))"; q "select fp564.reg('Hal$t', $((70 + t))); select fp564.checkout('hal$t', '{}', array['Hal$t'])" >/dev/null
  H=$(q "select match from public.event_registration_people where id = fp564.person('Hal$t')")
  start_race; web "paid('hal$t', '{}', array['Hal$t'], 1000)" "$1"; racer authenticated "select 'staff ' || (public.event_registration_create_customer(fp564.person('Hal$t'), null)->>'ok');" "$2"; finish
  check "$H, then $(q "select (fp564.o('hal$t')).status"), $(q "select fp564.who('Hal$t %')"), $(errs) errors" "held, then invoiced, Hal$t Race Standard, 0 errors" "P6 matched while the payment arrives ($t of 3): the invoice is made, whoever is first"
done

# P7 the event made free again, or its price changed, while people check out
t=0; for d in "false, null, false" "true, 12, true" "true, 10, false"; do t=$((t + 1))
  for i in 1 2 3; do q "select fp564.reg('Ivy$t$i', $((80 + 10 * t + i)))" >/dev/null; done
  BEFORE=$(q "select coalesce(array_agg(id), '{}') from public.event_vip_orders where event_id = fp564.x('ev')::uuid and status = 'pending' and expires_at > now()")
  start_race; for i in 1 2 3; do web "checkout('ivy$t$i', '{}', array['Ivy$t$i'])" "0.0$((i * 2))"; done; racer authenticated "select 'set ' || (public.event_entry_save(fp564.x('ev')::uuid, $d)->>'paid_entry');" 0.05; finish
  check "$(q "select case when r.event_id is null and n = 0 then 'fits' when r.event_id is not null and not r.website and n >= 0 then 'fits' when r.website and same then 'fits' else 'free with ' || n || ' open' end
      from (select count(*) as n, coalesce(bool_and(op.amount_cents = 1000 and public.event_web_ticket_cents(o.event_id, 'standard') = 1000), true) as same from public.event_vip_orders o join public.event_vip_order_people op on op.order_ref = o.id
             where o.status = 'pending' and o.expires_at > now() and op.ticket = 'standard' and o.order_id in (select fp564.bid('VIP', 'ivy$t' || i) from generate_series(1, 3) i)) c left join public.event_paid_entry r on r.event_id = fp564.x('ev')::uuid"), $(dead) deadlocks" "fits, 0 deadlocks" \
    "P7 the setting changed to ($d) while three check out ($(says)$(cat "$T/err.4" | grep -q ERROR && echo ', refused')): either the order or the change"
  q "select fp564.login(); select 1 from public.event_entry_save(fp564.x('ev')::uuid, true, 10, true)" >/dev/null 2>&1 || true
done

# P8 staff close an unpaid checkout as HitPay reports its payment
t=0; for d in "0 0" "0 0.05" "0.05 0"; do t=$((t + 1)); set -- $d
  q "select fp564.reg('Jon$t', $((130 + t))); select fp564.checkout('jon$t', '{}', array['Jon$t'])" >/dev/null
  start_race; web "paid('jon$t', '{}', array['Jon$t'], 1000)" "$1"; racer authenticated "select 'closed ' || (public.event_vip_order_dismiss((fp564.o('jon$t')).id, 'race', true)->>'ok');" "$2"; finish
  R="$(q "select (fp564.o('jon$t')).status") $(cat "$T/out.2" | grep -c '^closed true' || true) $(q "select fp564.who('Jon$t %')")"; case "$R" in "invoiced 0 Jon$t Race Standard"|"needs_review 1 nobody") F=fits;; *) F="$R";; esac
  check "$F, $(dead) deadlocks" "fits, 0 deadlocks" "P8 closed by staff while it is paid ($t of 3): $R"
done

# P9 all of it at random for 8 people, 5 connections, and the guest list looked at all the while
q "select fp564.room(3)" >/dev/null
WATCH="do \$\$ declare w text; n int := 0; begin while not exists (select 1 from fp564.gate where gate.n = 9) loop w := coalesce(w, fp564.wrong()); n := n + 1; perform pg_sleep(0.01); end loop;
  insert into fp564.fx values ('p9wrong', coalesce(w, 'nothing')), ('p9looks', n::text); end \$\$"
rm -f "$T"/out.* "$T"/err.*; psql -X -q -v ON_ERROR_STOP=1 -c "$WATCH" & WP=$!; PIDS=''
for s in 1 2 3 4 5; do ( i=0; while [ $i -lt 60 ]; do i=$((i + 1)); echo "select fp564.op($s, $i);"; done | psql -X -q -At >"$T/out.$s" 2>"$T/err.$s" || true ) & PIDS="$PIDS $!"; done
finish; q "insert into fp564.gate values (9)"; wait $WP
tally() { sort | uniq -c | sort -rn | sed -e 's/^ *//' | paste -s -d ',' - | sed -e 's/,/, /g'; }
echo "      P9 what was done: $(cat "$T"/out.* | tally)"
echo "      P9 what was refused: $(cat "$T"/err.* | grep ERROR | sed -e 's/^ERROR: *//' -e 's/Z[0-9]* Race/Someone/g' -e 's/INV-[0-9]*-[0-9]*/INV/g' -e 's/[0-9][0-9]*/N/g' | cut -c1-80 | tally)"
check "$(q "select fp564.x('p9wrong') || ' ' || (fp564.x('p9looks')::int > 50)")" "nothing true" "P9 $(q "select fp564.x('p9looks')") looks at the guest list while all of it ran: never over the limit, never one person twice, never someone who has not paid"
OK='VIP is full|is VIP already|has a Standard ticket already|has no Standard ticket found|stands on this Standard ticket|already|HitPay reported a payment for this order|is not paid in full yet|no Standard ticket'
cat "$T"/err.* | grep ERROR | grep -Ev "$OK" | sort | uniq -c | head -5 || true
check "$(errs "$OK") other errors, $(dead) deadlocks" "0 other errors, 0 deadlocks" "P9 whatever was refused was refused for a reason staff can read, and nothing locked up"
check "$(q "select coalesce(fp564.wrong(), 'nothing') || ', ' || (select count(*) from public.event_vip_orders o where o.event_id = fp564.x('ev')::uuid and o.amount_paid_cents is not null and o.status not in ('invoiced', 'needs_review')) || ' payments lost, ' || (select count(*) from public.event_vip_orders o where o.event_id = fp564.x('ev')::uuid and o.status = 'needs_review' and o.review_reason is null) || ' waiting without a reason, '
  || (select count(*) from public.event_vip_orders o where o.event_id = fp564.x('ev')::uuid and o.status = 'invoiced' and o.amount_total_cents <> (select sum(i.total_amount) * 100 from public.event_vip_order_people op join public.invoices i on i.id = op.invoice_id where op.order_ref = o.id)) || ' invoiced for another amount'")" \
  "nothing, 0 payments lost, 0 waiting without a reason, 0 invoiced for another amount" "P9 and at the end every payment is an invoice of its amount, or waits for a Manager and says why"
[ "$FAILED" = 0 ] && echo "ALL PASSED" || { echo "FAILED"; exit 1; }
