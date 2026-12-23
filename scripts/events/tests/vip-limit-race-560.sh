#!/bin/sh
# The last VIP places, asked for at the same moment (560): never more VIP people than the event's limit, no payment
# lost, nothing left behind by whoever is refused, and no deadlock.
#
# Each race is many connections that start together and each keep their transaction open for a moment, as a slow one
# would: sales at the counter, website checkouts, HitPay's payment notices, VIPs moved from another event, an invoice
# reopened, the limit lowered. Without the event's lock and the check at the end of each transaction they would all
# count the same people and all go through. Last, all of it at random for some seconds, with the guest list looked at
# all the while: at no moment does it have more VIP people than the limit.
#
# DISPOSABLE COPY ONLY, with 560 in: this COMMITS invented rows (a login, a store, two events "VL560 Race ...", a
# website, registrations on ACMA's fictional +61 2 5550 phones) and leaves them; drop the copy after. The connection
# comes from the usual PG* variables.
# Two invoices made in the same instant ask for the same number, and the app has the second try again: that alone would
# put the sales here in a queue. So on this copy the numbers come from a sequence, and the sales really overlap.
#   PGDATABASE=m560_race sh scripts/events/tests/vip-limit-race-560.sh
set -eu
q() { psql -X -q -At -v ON_ERROR_STOP=1 -c "$1"; }
[ "$(q "select current_database() <> 'postgres' and to_regclass('public.event_vip_limits') is not null")" = t ] || { echo "FAIL: 560 is not in on this copy"; exit 1; }
[ "$(q "select count(*) from public.events where name like 'VL560 Race %'")" = 0 ] || { echo "FAIL: use a fresh copy"; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FAILED=0
check() { if [ "$1" = "$2" ]; then echo "PASS  $3"; else echo "FAIL  $3: expected '$2', got '$1'"; FAILED=1; fi; }

# ---- helpers kept in a schema of their own, and the fixture ----
psql -X -q -v ON_ERROR_STOP=1 >/dev/null <<'SQL'
create schema vl560;
grant usage on schema vl560 to authenticated, service_role;
create table vl560.fx(k text primary key, v text);
create function vl560.x(text) returns text language sql stable security definer as $$ select v from vl560.fx where k = $1 $$;
create function vl560.ph(n int) returns text language sql as $$ select '+6125550' || lpad((2000 + n)::text, 4, '0') $$;
create function vl560.login() returns void language sql as $$ select set_config('request.jwt.claim.sub', vl560.x('owner'), true), set_config('request.jwt.claim.role', 'authenticated', true) $$;
create function vl560.line(opt text, names text[], n int) returns jsonb language sql security definer as $$
  select jsonb_build_array(jsonb_build_object('kind', 'event_ticket', 'event_ticket_option_id', vl560.x(opt), 'quantity', cardinality(names),
    'event_days', (select jsonb_agg(d.day order by d.day) from public.event_days d join public.event_ticket_options o on o.event_id = d.event_id where o.id = vl560.x(opt)::uuid),
    'attendees', (select jsonb_agg(jsonb_build_object('name', u.nm, 'phone', vl560.ph(n + u.i::int)) order by u.i) from unnest(names) with ordinality u(nm, i)))) $$;
-- A sale at the counter of one VIP, as the invoice form makes it.
create function vl560.sell(opt text, nm text, n int) returns uuid language sql as $$
  select public.create_invoice_with_details(vl560.x('store')::uuid, vl560.x('buyer')::uuid, vl560.line(opt, array[nm], n),
    jsonb_build_object('business_date', public.sg_today(), 'manual_discount', 0, 'request_id', gen_random_uuid())) $$;
create function vl560.bid(p text, tag text) returns text language sql security definer as $$ select p || '-' || to_char(public.sg_today(), 'YYYYMMDD') || '-' || upper(substr(md5(vl560.x('sfx') || p || tag), 1, 8)) $$;
create function vl560.uid(s text) returns text language sql as $$ select substr(md5(s), 1, 8) || '-' || substr(md5(s), 9, 4) || '-4' || substr(md5(s), 14, 3) || '-a' || substr(md5(s), 18, 3) || '-' || substr(md5(s), 21, 12) $$;
create function vl560.web(typ text, body jsonb, req uuid default gen_random_uuid()) returns jsonb language sql security definer as $$
  select public.event_web_call(vl560.x('hash'), case when typ = 'event_info' then null else req end, typ, jsonb_build_object('type', typ, 'event', vl560.x('code')) || body) $$;
create function vl560.reg(who text, n int) returns void language plpgsql security definer as $$
declare v jsonb; begin
  v := vl560.web('register', jsonb_build_object('registration', jsonb_build_object('registration_id', vl560.bid('REG', who), 'submitted_at', now(), 'referral_code', null,
    'people', jsonb_build_array(jsonb_build_object('position', 1, 'first_name', who, 'last_name', 'Race', 'phone', vl560.ph(n), 'email', 'vl560r-' || lower(who) || '@example.com', 'days', jsonb_build_array(public.sg_today() + 14), 'vip', false)))));
  insert into vl560.fx values ('t:' || who, v->'people'->0->>'upgrade_token');
end $$;
create function vl560.checkout(tag text, who text) returns jsonb language sql as $$
  select vl560.web('vip_checkout', jsonb_build_object('order', jsonb_build_object('order_id', vl560.bid('VIP', tag), 'upgrade_tokens', jsonb_build_array(vl560.x('t:' || who)),
    'payer', jsonb_build_object('name', 'Payer', 'email', 'vl560r@example.com', 'phone', null), 'livemode', true, 'checkout_opened_at', now()))) $$;
create function vl560.paid(tag text, who text, req uuid default gen_random_uuid(), at timestamptz default now()) returns jsonb language sql as $$
  select vl560.web('vip_paid', jsonb_build_object('payment', jsonb_build_object('order_id', vl560.bid('VIP', tag), 'provider', 'hitpay', 'payment_request_id', vl560.uid('r' || tag || vl560.x('sfx')),
    'payment_id', vl560.uid('p' || tag || vl560.x('sfx')), 'amount_cents', 9400, 'currency', 'SGD', 'livemode', true, 'paid_at', at,
    'upgrade_tokens', jsonb_build_array(vl560.x('t:' || who)), 'payer', jsonb_build_object('name', 'Payer', 'email', 'vl560r@example.com', 'phone', null))), req) $$;
-- on the list / with payments waiting / with open checkouts, of the limit
create function vl560.n() returns text language sql security definer as $$ select c.on_list || '/' || c.paid || '/' || c.people || ' of ' || coalesce((select people_limit::text from public.event_vip_limits where event_id = vl560.x('ev')::uuid), '-')
  from public.event_vip_count(vl560.x('ev')::uuid) c $$;
-- The limit set to the VIP people there are plus n.
-- (The checkouts still open run out first: since 566 they hold their places on the website only, so that n places are n at
-- the counter too.)
create function vl560.room(n int) returns void language sql security definer as $$
  update public.event_vip_orders set expires_at = now() where status = 'pending' and expires_at > now() and event_id = vl560.x('ev')::uuid;
  update public.event_vip_limits set people_limit = (select people from public.event_vip_count(vl560.x('ev')::uuid)) + n where event_id = vl560.x('ev')::uuid $$;
do $$
declare s text := upper(substr(md5(random()::text), 1, 6)); u uuid := gen_random_uuid(); st uuid; x uuid; n text; pm uuid[] := '{}'; v1 uuid; src uuid; e uuid; r jsonb;
begin
  insert into vl560.fx values ('sfx', s), ('owner', u::text), ('code', 'VL560R-' || s);
  insert into auth.users(id, email) values (u, 'vl560race-' || lower(s) || '@example.invalid');
  insert into public.profiles(id, full_name, email, role, is_active) values (u, 'VL560 Race Owner', 'vl560race-' || lower(s) || '@example.invalid', 'owner', true);
  insert into public.app_settings(id) values (true) on conflict (id) do nothing;
  perform set_config('request.jwt.claim.sub', u::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  insert into public.stores(name, code, country_code) values ('VL560 Race ' || s, 'VL560R' || s, 'SG') returning id into st;
  insert into public.payment_methods(name, is_active) values ('VL560 Race Cash ' || s, true) returning id into x; insert into vl560.fx values ('cash', x::text), ('store', st::text);
  foreach n in array array['HitPay (online)', 'PayNow', 'Bank Transfer'] loop
    x := null; select id into x from public.payment_methods where lower(btrim(name)) = lower(n) and deleted_at is null order by created_at limit 1;
    if x is null then insert into public.payment_methods(name, is_active) values (n, true) returning id into x; else update public.payment_methods set is_active = true where id = x; end if;
    pm := pm || x;
  end loop;
  insert into public.customer_source_options(label, is_active, requires_details, sort_order) values ('VL560 Race ' || s, true, true, 9999) returning id into src;
  insert into public.vouchers(name, code, voucher_kind, qty_type, selling_price, is_active) values ('VL560 Race 3-in-1 ' || s, 'VL560R' || s, 'normal', 'unlimited', 216, true) returning id into v1;
  insert into public.voucher_store_prices(voucher_id, store_id, selling_price, available_at_store) values (v1, st, 216, true);
  e := public.event_save(jsonb_build_object('name', 'VL560 Race ' || s, 'days', jsonb_build_array(jsonb_build_object('day', public.sg_today() + 14), jsonb_build_object('day', public.sg_today() + 15)),
    'store_ids', jsonb_build_array(st), 'options', jsonb_build_array(jsonb_build_object('name', '2 Days', 'days_count', 2, 'price', 94))));
  insert into vl560.fx select 'vip', id::text from public.event_ticket_options where event_id = e; insert into vl560.fx values ('ev', e::text);
  perform public.event_web_settings_save(e, jsonb_build_object('code', 'VL560R-' || s, 'mode', 'live', 'venue', null, 'store_id', st, 'acting_profile_id', u, 'vip_option_id', vl560.x('vip'),
    'vip_voucher_ids', jsonb_build_array(v1), 'gift_product_ids', '[]'::jsonb, 'hitpay_payment_method_id', pm[1], 'paynow_payment_method_id', pm[2], 'bank_payment_method_id', pm[3], 'source_option_id', src,
    'source_details', 'VL560 race', 'sync_url', null));
  r := public.event_web_key_create(e, 'live', 'VL560 race'); insert into vl560.fx values ('hash', encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
  perform public.event_vip_limit_save(e, 100);
  e := public.event_save(jsonb_build_object('name', 'VL560 Race Other ' || s, 'days', jsonb_build_array(jsonb_build_object('day', public.sg_today()), jsonb_build_object('day', public.sg_today() + 1)),
    'store_ids', jsonb_build_array(st), 'options', jsonb_build_array(jsonb_build_object('name', '2 Day', 'days_count', 2, 'price', 94))));
  insert into vl560.fx select 'other_vip', id::text from public.event_ticket_options where event_id = e; insert into vl560.fx values ('other', e::text);
  insert into public.customers(full_name, phone) values ('Race Buyer', vl560.ph(0)) returning id into x; insert into vl560.fx values ('buyer', x::text);
end $$;
do $$ begin for i in 1 .. 60 loop perform vl560.reg('W' || i, 100 + i); end loop; end $$;
-- A transaction kept open until told (gate n), and knowing that it has got there.
create table vl560.gate(n int primary key);
create function vl560.hold(p int) returns void language plpgsql security definer as $$ begin
  perform pg_advisory_xact_lock(560, p);
  for i in 1 .. 600 loop exit when exists (select 1 from vl560.gate where n = p); perform pg_sleep(0.05); end loop; end $$;
create function vl560.held(p int) returns boolean language plpgsql as $$ begin
  for i in 1 .. 600 loop
    if exists (select 1 from pg_locks l where l.locktype = 'advisory' and l.classid = 560 and l.objid = p and l.objsubid = 2 and l.granted) then return true; end if;
    perform pg_sleep(0.05); end loop;
  return false; end $$;
-- One thing at random, as an Owner's press in the app: sell, cancel, reopen, a name changed, a website payment, one
-- closed as refunded, the limit lowered to the people there are, or raised. An invoice someone else has in hand is left.
create function vl560.op(s int, i int) returns text language plpgsql security definer as $$
declare r float := random(); v uuid; ev uuid := vl560.x('ev')::uuid; did text; begin
  perform vl560.login();
  if r < 0.30 then perform vl560.sell('vip', 'R11 ' || s || ' ' || i, 1000 + s * 100 + i); did := 'sold';
  elsif r < 0.66 then
    select g.invoice_id into v from public.event_guests g where g.event_id = ev and g.name like 'R11 %' and g.status = case when r < 0.48 then 'registered' else 'cancelled' end order by random() limit 1;
    if v is null or not pg_try_advisory_xact_lock(561, hashtext(v::text)) then return 'nothing'; end if;
    if r < 0.48 then perform public.cancel_invoice_recorded(v, 'race', gen_random_uuid()); did := 'cancelled';
    else perform public.reopen_invoice(v, 'race', gen_random_uuid()); did := 'reopened'; end if;
  elsif r < 0.70 then
    select g.invoice_id into v from public.event_guests g where g.event_id = ev and g.name like 'R11 %' and g.status = 'registered' order by random() limit 1;
    if v is null or not pg_try_advisory_xact_lock(561, hashtext(v::text)) then return 'nothing'; end if;
    update public.event_guests set name = 'R11 renamed ' || s || ' ' || i where invoice_id = v and status = 'registered'; did := 'renamed';
  elsif r < 0.78 then did := 'website ' || (vl560.paid('r11-' || s || '-' || i, 'W' || (33 + floor(random() * 27)::int))->>'status');
  elsif r < 0.84 then
    select o.id into v from public.event_vip_orders o where o.event_id = ev and o.status = 'needs_review' order by random() limit 1;
    if v is null or not pg_try_advisory_xact_lock(561, hashtext(v::text)) then return 'nothing'; end if;
    perform public.event_vip_order_close_refunded(v, 'race tidied', true); did := 'refunded';
  elsif r < 0.94 then perform public.event_vip_limit_save(ev, (select greatest(people, 1) from public.event_vip_count(ev))); did := 'lowered';
  else perform public.event_vip_limit_save(ev, (select people_limit + 1 from public.event_vip_limits where event_id = ev)); did := 'raised'; end if;
  perform pg_sleep(random() * 0.04);
  return did; end $$;
create sequence public.vl560_numbers start 500000;
create or replace function public.next_invoice_no() returns text language sql security definer set search_path to 'public', 'pg_temp' as
$$ select 'INV-' || to_char(now(), 'YYYY') || '-' || nextval('public.vl560_numbers') $$;
SQL

# race "<sql with {i}>" from to: each number its own connection, all starting at the same moment, its transaction kept
# open for a moment before it ends. An answer is one line in $T/out.
start_race() { rm -f "$T"/out.* "$T"/err.*; PIDS=''; q "select vl560.web('event_info', '{}')" >/dev/null; AT=$(q "select clock_timestamp() + interval '2.5 seconds'"); N=0; }
racer() { # racer role sql
  N=$((N + 1))
  ( printf "select pg_sleep(greatest(0, extract(epoch from ('%s'::timestamptz - clock_timestamp())))) \\\\g /dev/null\nbegin;\nset local role %s;\n%s\n%s\nselect pg_sleep(0.3) \\\\g /dev/null\ncommit;\n\\\\echo DONE\n" \
      "$AT" "$1" "$([ "$1" = authenticated ] && echo 'select vl560.login() \g /dev/null')" "$2" \
    | psql -X -q -At -v ON_ERROR_STOP=1 >"$T/out.$N" 2>"$T/err.$N" || true ) &
  PIDS="$PIDS $!"
}
finish() { for p in $PIDS; do wait "$p" || true; done; }
done_n() { cat "$T"/out.* | grep -c '^DONE' || true; }
full_n() { cat "$T"/err.* | grep -c 'VIP is full' || true; }
other_errors() { cat "$T"/err.* | grep 'ERROR' | grep -vc 'VIP is full' || true; }
sell() { racer authenticated "select vl560.sell('vip', '$1', $2);"; }

# R1: 12 sales at the counter for 3 places
q "select vl560.room(3)"; B=$(q "select count(*) from public.invoices")
start_race; for i in 1 2 3 4 5 6 7 8 9 10 11 12; do sell "R1 Guest $i" $((300 + i)); done; finish
check "$(done_n) sold, $(full_n) told VIP is full, $(other_errors) other errors; $(q 'select vl560.n()')" "3 sold, 9 told VIP is full, 0 other errors; 3/3/3 of 3" "R1 12 sales at once for 3 places: 3 go through"
check "$(q "select (count(*) - $B) || ' ' || (select count(*) from public.event_guests where name like 'R1 %') from public.invoices")" "3 3" "R1 the 9 refused leave no invoice and no guest behind"

# R2: 8 website checkouts for the last place
q "select vl560.room(1)"
start_race; for i in 1 2 3 4 5 6 7 8; do racer service_role "select vl560.checkout('r2-$i', 'W$i')->>'status';"; done; finish
check "$(cat "$T"/out.* | grep -c '^ok$') open, $(cat "$T"/out.* | grep -c '^refused$') refused, $(other_errors) errors; $(q 'select vl560.n()')" "1 open, 7 refused, 0 errors; 3/3/4 of 4" "R2 8 website checkouts at once for the last place: 1 opens"
check "$(q "select count(*) from public.event_vip_orders where event_id = vl560.x('ev')::uuid")" "1" "R2 the 7 refused leave no order behind"

# R3: 6 sales at the counter and 6 website checkouts for the last place
q "select vl560.room(1)"; O=$(q "select count(*) from public.event_vip_orders"); G=$(q "select count(*) from public.event_guests where source = 'ticket'")
start_race; for i in 1 2 3 4 5 6; do sell "R3 Guest $i" $((320 + i)); racer service_role "select vl560.checkout('r3-$i', 'W1$i')->>'status';"; done; finish
check "$(q "select (select count(*) from public.event_guests where source = 'ticket') - $G || ' sold, ' || case when (select count(*) from public.event_vip_orders) - $O <= 1 then 'at most one checkout' else 'more than one checkout' end"), $(other_errors) errors; the guest list is at the limit: $(q "select on_list = (select people_limit from public.event_vip_limits where event_id = vl560.x('ev')::uuid) from public.event_vip_count(vl560.x('ev')::uuid)")" \
  "1 sold, at most one checkout, 0 errors; the guest list is at the limit: t" "R3 6 sales and 6 checkouts at once for the last place: one sale, and at most one checkout beside it (566: until it is paid, a checkout keeps no place at the counter)"

# R4: 4 payments whose checkout messages were lost, for the last place
q "select vl560.room(1)"
start_race; for i in 1 2 3 4; do racer service_role "select vl560.paid('r4-$i', 'W2$i')->>'status';"; done; finish
check "$(cat "$T"/out.* | grep -c '^invoiced$') invoiced, $(cat "$T"/out.* | grep -c '^needs_review$') kept for a Manager, $(other_errors) errors" "1 invoiced, 3 kept for a Manager, 0 errors" "R4 4 payments at once for the last place: 1 is VIP, 3 wait"
check "$(q "select count(*) || ' ' || count(*) filter (where o.amount_paid_cents = 9400) || ' ' || count(*) filter (where o.review_reason like 'VIP is full%') || ' ' || count(op.invoice_id) from public.event_vip_orders o join public.event_vip_order_people op on op.order_ref = o.id where o.order_id in (select vl560.bid('VIP', 'r4-' || i) from generate_series(1, 4) i)")" \
  "4 4 3 1" "R4 every payment is on record with its amount, and the 3 say VIP is full"
q "do \$\$ declare r record; begin perform vl560.login(); for r in select id from public.event_vip_orders where status = 'needs_review' and event_id = vl560.x('ev')::uuid loop perform public.event_vip_order_close_refunded(r.id, 'race tidied', true); end loop; end \$\$"

# R5: the checkout that holds the last place on the website is paid while 6 sales ask for it
q "select vl560.room(1)"; q "select vl560.checkout('r5', 'W31')->>'status'" >/dev/null
start_race; racer service_role "select vl560.paid('r5', 'W31')->>'status';"; for i in 1 2 3 4 5 6; do sell "R5 Guest $i" $((340 + i)); done; finish
check "$(($(cat "$T"/out.* | grep -c '^invoiced$') + $(done_n) - 1)) has it, $(($(full_n) + $(cat "$T"/out.* | grep -c '^needs_review$'))) do not, $(other_errors) errors" "1 has it, 6 do not, 0 errors" "R5 paid while 6 sales ask for the last place: one of the seven has it, and a payment that came second is kept for a Manager (566; $(cat "$T"/out.* | grep -E '^(invoiced|needs_review)$'))"
q "do \$\$ declare r record; begin perform vl560.login(); for r in select id from public.event_vip_orders where status = 'needs_review' and event_id = vl560.x('ev')::uuid loop perform public.event_vip_order_close_refunded(r.id, 'race tidied', true); end loop; end \$\$"

# R6: one payment told of 5 times at once (and twice under one request id)
q "select vl560.room(2)"; RID=$(q "select gen_random_uuid()"); PAID=$(q "select now()")
start_race; for i in 1 2 3 4 5; do racer service_role "select vl560.paid('r6', 'W32')->>'status';"; done; for i in 6 7; do racer service_role "select vl560.paid('r6', 'W32', '$RID', '$PAID')->>'status';"; done; finish
check "$(cat "$T"/out.* | grep -c '^invoiced$') answers, $(other_errors) errors, $(q "select count(*) || ' order, ' || count(distinct op.invoice_id) || ' invoice' from public.event_vip_orders o join public.event_vip_order_people op on op.order_ref = o.id where o.order_id = vl560.bid('VIP', 'r6')"), $(q "select count(*) from public.event_guests g join public.event_registration_people p on p.vip_guest_id = g.id where p.first_name = 'W32' and g.status = 'registered'") VIP" \
  "7 answers, 0 errors, 1 order, 1 invoice, 1 VIP" "R6 the same payment told of 7 times at once is one invoice and one VIP"

# R7: 4 VIPs of another event moved here for the last place
q "do \$\$ declare v uuid; begin perform vl560.login(); for i in 1 .. 4 loop v := vl560.sell('other_vip', 'R7 Guest ' || i, 360 + i); insert into vl560.fx values ('m' || i, v::text);
  perform public.record_invoice_settlement(v, jsonb_build_object('arrangements', '[]'::jsonb, 'receipts', jsonb_build_array(jsonb_build_object('key', 'line-0', 'payment_method_id', vl560.x('cash'), 'amount', 94, 'payment_date', public.sg_today()))), gen_random_uuid()); end loop; end \$\$"
psql -X -q -v ON_ERROR_STOP=1 >/dev/null <<'SQL'
create function vl560.move(i int) returns text language sql security definer as $$
  select public.correct_invoice(vl560.x('m' || i)::uuid, (select jsonb_build_array((vl560.line('vip', array['x'], 0)->0) || jsonb_build_object('invoice_item_id', it.id, 'unit_price', it.unit_price,
    'attendees', (select jsonb_agg(jsonb_build_object('guest_id', g.id, 'name', g.name, 'phone', g.phone, 'customer_id', g.customer_id)) from public.event_guests g where g.invoice_item_id = it.id)))
    from public.invoice_items it where it.invoice_id = vl560.x('m' || i)::uuid), '{}'::jsonb, 'VL560 race', gen_random_uuid())->>'status' $$;
SQL
q "select vl560.room(1)"
start_race; for i in 1 2 3 4; do racer authenticated "select vl560.move($i);"; done; finish
check "$(done_n) moved, $(full_n) refused, $(other_errors) errors; $(q "select count(*) filter (where g.event_id = vl560.x('ev')::uuid) || ' here, ' || count(*) filter (where g.event_id = vl560.x('other')::uuid) || ' there, ' || count(distinct g.id) || ' people' from public.event_guests g where g.name like 'R7 %' and g.status = 'registered'")" \
  "1 moved, 3 refused, 0 errors; 1 here, 3 there, 4 people" "R7 4 VIPs moved in at once for the last place: 1 moves, 3 stay where they were"
check "$(q "select string_agg(i.status || ' ' || i.paid_amount || ' ' || (select count(*) from public.invoice_payments p where p.invoice_id = i.id), ', ') from public.invoices i where i.id in (select v::uuid from vl560.fx where k in ('m1', 'm2', 'm3', 'm4'))")" \
  "paid 94.00 1, paid 94.00 1, paid 94.00 1, paid 94.00 1" "R7 all 4 still paid, each by its one payment"

# R8: the limit lowered to the people there are, while a sale asks for the place
for t in 1 2 3; do
  q "select vl560.room(1)"; P=$(q "select people from public.event_vip_count(vl560.x('ev')::uuid)")
  start_race; sell "R8 Guest $t" $((380 + t)); racer authenticated "select public.event_vip_limit_save(vl560.x('ev')::uuid, $P)->>'limit';"; finish
  check "$(done_n) of 2 went; within the limit: $(q "select c.people <= l.people_limit from public.event_vip_limits l, public.event_vip_count(l.event_id) c where l.event_id = vl560.x('ev')::uuid"); deadlocks: $(cat "$T"/err.* | grep -c deadlock || true)" \
    "1 of 2 went; within the limit: t; deadlocks: 0" "R8 the limit lowered while a sale is made ($t of 3): one or the other"
done

# R9: a cancelled invoice reopened while a sale asks for its place
q "select vl560.room(1)"; q "do \$\$ declare v uuid; r jsonb; begin perform vl560.login(); v := vl560.sell('vip', 'R9 Guest', 390); insert into vl560.fx values ('r9', v::text);
  perform public.cancel_invoice_recorded(v, 'race', gen_random_uuid()); end \$\$"
start_race; racer authenticated "select public.reopen_invoice(vl560.x('r9')::uuid, 'race', gen_random_uuid());"; sell "R9 Other" 391; finish
check "$(done_n) of 2 went, $(full_n) refused, $(other_errors) errors; within the limit: $(q "select c.people = l.people_limit from public.event_vip_limits l, public.event_vip_count(l.event_id) c where l.event_id = vl560.x('ev')::uuid")" \
  "1 of 2 went, 1 refused, 0 errors; within the limit: t" "R9 an invoice reopened while its place is sold: one or the other"

# R10: while an invoice is being reopened, another VIP leaves the list and the limit is lowered to the people left. What
# there was when the reopening began does not let it past the limit of now. (A cancellation in the app waits for the
# reopening: both hold the commission lock. So the other guest is taken off directly here, as by a way that does not.)
leaves() { q "update public.event_guests set status = 'cancelled', cancelled_reason = 'race', cancelled_at = now() where invoice_id = vl560.x('$1')::uuid"; }
owner() { printf "begin;\nset local role authenticated;\nselect vl560.login() \\\\g /dev/null\n%s;\ncommit;\n" "$1" | psql -X -q -At -v ON_ERROR_STOP=1 2>&1 || true; }
reopening() { # reopening tag gate: the invoice brought back, its transaction kept open
  ( printf "begin;\nset local role authenticated;\nselect vl560.login() \\\\g /dev/null\nselect public.reopen_invoice(vl560.x('%s')::uuid, 'race', gen_random_uuid()) \\\\g /dev/null\nselect vl560.hold(%s) \\\\g /dev/null\ncommit;\n\\\\echo DONE\n" "$1" "$2" \
    | psql -X -q -At -v ON_ERROR_STOP=1 >"$T/out.1" 2>"$T/err.1" || true ) &
  PIDS=$!; [ "$(q "select vl560.held($2)")" = t ] || echo "FAIL  the reopening did not start"; }
q "select vl560.room(100)"; q "do \$\$ declare v uuid; t text; begin perform vl560.login(); foreach t in array array['back', 'leaves', 'back2', 'leaves2'] loop
  v := vl560.sell('vip', 'R10 ' || t, 392 + length(t) + ascii(t)); insert into vl560.fx values ('r10' || t, v::text); if t like 'back%' then perform public.cancel_invoice_recorded(v, 'race', gen_random_uuid()); end if; end loop; end \$\$"
q "update public.event_vip_orders set expires_at = now() where status = 'pending' and event_id = vl560.x('ev')::uuid"  # the checkouts above ran out
q "select vl560.room(0)"; P=$(q "select on_list from public.event_vip_count(vl560.x('ev')::uuid)")
rm -f "$T"/out.* "$T"/err.*; reopening r10back 10
leaves r10leaves
L=$(owner "select public.event_vip_limit_save(vl560.x('ev')::uuid, $((P - 1)))->>'limit'"); q "insert into vl560.gate values (10)"; finish
check "lowered to $L; $(done_n) reopened, $(full_n) refused; $(q "select on_list || ' of ' || (select people_limit from public.event_vip_limits where event_id = vl560.x('ev')::uuid) from public.event_vip_count(vl560.x('ev')::uuid)"); its invoice $(q "select status from public.invoices where id = vl560.x('r10back')::uuid")" \
  "lowered to $((P - 1)); 0 reopened, 1 refused; $((P - 1)) of $((P - 1)); its invoice cancelled" "R10 an invoice reopened while another VIP leaves and the limit is lowered: refused, and never one more than the limit"
# The same with a website checkout holding a place: not paid yet, it does not keep the invoice from being reopened (566);
# never one more than the limit all the same, and the payment that comes after waits for a Manager.
q "select vl560.room(1)"; q "select vl560.checkout('r10', 'W33')->>'status'" >/dev/null; P=$(q "select people from public.event_vip_count(vl560.x('ev')::uuid)")
rm -f "$T"/out.* "$T"/err.*; reopening r10back2 12
leaves r10leaves2
L=$(owner "select public.event_vip_limit_save(vl560.x('ev')::uuid, $((P - 1)))->>'limit'"); q "insert into vl560.gate values (12)"; finish
check "lowered to $L; $(done_n) reopened, $(full_n) refused; paid: $(q "select vl560.paid('r10', 'W33')->>'status'"), $(q "select on_list || ' of ' || (select people_limit from public.event_vip_limits where event_id = vl560.x('ev')::uuid) from public.event_vip_count(vl560.x('ev')::uuid)")" \
  "lowered to $((P - 1)); 1 reopened, 0 refused; paid: needs_review, $((P - 1)) of $((P - 1))" "R10 with a guest still paying on the website it goes ahead of them, and their payment is kept for a Manager"

# R11: all of it at random, 7 connections for some seconds, and the guest list looked at all the while
q "select vl560.room(3)"
WATCH="do \$\$ declare w int := -999; n int := 0; d int; begin while not exists (select 1 from vl560.gate where gate.n = 11) loop
  select c.on_list - l.people_limit into d from public.event_vip_limits l, public.event_vip_count(l.event_id) c where l.event_id = vl560.x('ev')::uuid;
  w := greatest(w, d); n := n + 1; perform pg_sleep(0.004); end loop; insert into vl560.fx values ('r11over', greatest(w, 0)::text), ('r11looks', n::text); end \$\$"
rm -f "$T"/out.* "$T"/err.*; psql -X -q -v ON_ERROR_STOP=1 -c "$WATCH" & W=$!; PIDS=''
for s in 1 2 3 4 5 6 7; do ( i=0; while [ $i -lt 60 ]; do i=$((i + 1)); echo "select vl560.op($s, $i);"; done | psql -X -q -At >"$T/out.$s" 2>"$T/err.$s" || true ) & PIDS="$PIDS $!"; done
finish; q "insert into vl560.gate values (11)"; wait $W
tally() { sort | uniq -c | sort -rn | sed -e 's/^ *//' | paste -s -d ',' - | sed -e 's/,/, /g'; }
DID=$(cat "$T"/out.* | tally); echo "      R11 what was done: $DID"
WHY=$(cat "$T"/err.* | grep ERROR | sed -e 's/^ERROR: *//' -e 's/:.*//' -e 's/ (.*//' -e 's/,.*//' -e 's/[0-9][0-9]*/N/g' | tally); echo "      R11 what was refused: $WHY"
check "$(q "select vl560.x('r11over') || ' ' || (vl560.x('r11looks')::int > 200)")" "0 true" "R11 $(q "select vl560.x('r11looks')") looks at the guest list while all of it ran: never more VIP people than the limit"
check "$(cat "$T"/err.* | grep ERROR | grep -Evc 'VIP is full|^ERROR:  There are [0-9]+ VIP people already|Nothing to refund|already' || true) other errors, $(cat "$T"/err.* | grep -c deadlock || true) deadlocks" "0 other errors, 0 deadlocks" "R11 whatever was refused was refused for the limit, and nothing locked up"
check "$(q "select bool_and(case when i.status in ('cancelled', 'refunded') then g.status = 'cancelled' else g.status = 'registered' end) from public.event_guests g join public.invoices i on i.id = g.invoice_id where g.event_id = vl560.x('ev')::uuid and g.name not like 'R10 leaves%'")" "t" "R11 every guest stands as their invoice does (but the two R10 took off the list directly)"

# R12: 10 sales on an event without a limit are not held up by one another
q "delete from public.event_vip_limits where event_id = vl560.x('ev')::uuid"
start_race; for i in 1 2 3 4 5 6 7 8 9 10; do sell "R12 Guest $i" $((400 + i)); done; finish
check "$(done_n) sold, $(other_errors) errors" "10 sold, 0 errors" "R12 without a limit all 10 go through"
[ "$FAILED" = 0 ] && echo "ALL PASSED" || { echo "FAILED"; exit 1; }
