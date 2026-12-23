#!/bin/sh
# Paid entry at the same moment (561): nobody is sold two Standard tickets, no Standard ticket is upgraded twice, an
# upgrade never takes a VIP place there is not, nothing is left behind by whoever is refused, and no deadlock.
#
# Each race is many connections that start together and each keep their transaction open for a moment, as a slow one
# would: sales at the counter, free (FOC) tickets, upgrades, full-price VIP, website sign-ups and checkouts,
# cancellations. Last, all of it at random for some seconds, with the guest list looked at all the while.
#
# DISPOSABLE COPY ONLY, with 561 in: this COMMITS invented rows (a login, a store, an event "ST561 Race ...", a website,
# registrations on ACMA's fictional +61 2 5550 phones) and leaves them; drop the copy after. The connection comes from
# the usual PG* variables. Two invoices made in the same instant ask for the same number, and the app has the second try
# again: that alone would put the sales here in a queue. So on this copy the numbers come from a sequence.
#   PGDATABASE=m561_race sh scripts/events/tests/standard-ticket-race-561.sh
set -eu
q() { psql -X -q -At -v ON_ERROR_STOP=1 -c "$1"; }
[ "$(q "select current_database() <> 'postgres' and to_regclass('public.event_paid_entry') is not null")" = t ] || { echo "FAIL: 561 is not in on this copy"; exit 1; }
[ "$(q "select count(*) from public.events where name like 'ST561 Race %'")" = 0 ] || { echo "FAIL: use a fresh copy"; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FAILED=0
check() { if [ "$1" = "$2" ]; then echo "PASS  $3"; else echo "FAIL  $3: expected '$2', got '$1'"; FAILED=1; fi; }

psql -X -q -v ON_ERROR_STOP=1 >/dev/null <<'SQL'
create schema st561;
grant usage on schema st561 to authenticated, service_role;
create table st561.fx(k text primary key, v text);
create function st561.x(text) returns text language sql stable security definer as $$ select v from st561.fx where k = $1 $$;
create function st561.ph(n int) returns text language sql as $$ select '+6125550' || lpad((2000 + n)::text, 4, '0') $$;
create function st561.login() returns void language sql as $$ select set_config('request.jwt.claim.sub', st561.x('owner'), true), set_config('request.jwt.claim.role', 'authenticated', true) $$;
-- A sale at the counter of one ticket ('std', 'up' or 'vip'; 'free' is a Standard ticket with FOC), as the invoice form makes it.
create function st561.sell_line(opt text, nm text, n int, foc jsonb) returns uuid language sql as $$
  select public.create_invoice_with_details(st561.x('store')::uuid, st561.x('buyer')::uuid, jsonb_build_array(jsonb_build_object('kind', 'event_ticket', 'event_ticket_option_id', st561.x(opt), 'quantity', 1,
      'event_days', st561.x('days')::jsonb, 'attendees', jsonb_build_array(jsonb_build_object('name', nm, 'phone', st561.ph(n)) || case when opt = 'std' then jsonb_build_object('days', st561.x('days')::jsonb - 1) else '{}' end)) || foc),
    jsonb_build_object('business_date', public.sg_today(), 'manual_discount', 0, 'request_id', gen_random_uuid())) $$;
create function st561.sell(kind text, nm text, n int) returns uuid language sql as $$
  select st561.sell_line(case kind when 'free' then 'std' else kind end, nm, n, case kind when 'free' then '{"foc_quantity": 1, "foc_reason": "ST561 guest of the house"}'::jsonb else '{}' end) $$;
create function st561.pay(inv uuid, req uuid default gen_random_uuid()) returns text language sql as $$
  select public.record_invoice_settlement(inv, jsonb_build_object('arrangements', '[]'::jsonb, 'receipts', jsonb_build_array(jsonb_build_object('key', 'line-0', 'payment_method_id', st561.x('cash'),
    'amount', (select total_amount from public.invoices where id = inv), 'payment_date', public.sg_today()))), req)->>'status' $$;
-- Sold and paid, its invoice kept as tag.
create function st561.have(tag text, opt text, nm text, n int) returns void language plpgsql security definer as $$
declare v uuid; begin perform st561.login(); v := st561.sell(opt, nm, n); if opt = 'free' then perform public.confirm_foc_invoice(v, null); else perform st561.pay(v); end if;
  insert into st561.fx values (tag, v::text); end $$;
create function st561.bid(p text, tag text) returns text language sql security definer as $$ select p || '-' || to_char(public.sg_today(), 'YYYYMMDD') || '-' || upper(substr(md5(st561.x('sfx') || p || tag), 1, 8)) $$;
create function st561.web(typ text, body jsonb, req uuid default gen_random_uuid()) returns jsonb language sql security definer as $$
  select public.event_web_call(st561.x('hash'), case when typ = 'event_info' then null else req end, typ, jsonb_build_object('type', typ, 'event', st561.x('code')) || body) $$;
create function st561.reg(who text, n int) returns text language plpgsql security definer as $$
declare v jsonb; begin
  v := st561.web('register', jsonb_build_object('registration', jsonb_build_object('registration_id', st561.bid('REG', who), 'submitted_at', now(), 'referral_code', null,
    'people', jsonb_build_array(jsonb_build_object('position', 1, 'first_name', who, 'last_name', 'Race', 'phone', st561.ph(n), 'email', 'st561r-' || lower(who) || '@example.com', 'days', jsonb_build_array(public.sg_today() + 14), 'vip', false)))));
  if v->'people'->0->>'upgrade_token' is not null then insert into st561.fx values ('t:' || who, v->'people'->0->>'upgrade_token') on conflict do nothing; end if;
  return case when v->>'status' <> 'registered' then v::text when (v->'people'->0->>'already_registered')::boolean then 'already' else 'signed up' end;
end $$;
create function st561.checkout(tag text, who text) returns jsonb language sql as $$
  select st561.web('vip_checkout', jsonb_build_object('order', jsonb_build_object('order_id', st561.bid('VIP', tag), 'upgrade_tokens', jsonb_build_array(st561.x('t:' || who)),
    'payer', jsonb_build_object('name', 'Payer', 'email', 'st561r@example.com', 'phone', null), 'livemode', true, 'checkout_opened_at', now()))) $$;
create function st561.n() returns text language sql security definer as $$ select c.on_list || '/' || c.people || ' of ' || (select people_limit from public.event_vip_limits where event_id = st561.x('ev')::uuid) from public.event_vip_count(st561.x('ev')::uuid) c $$;
-- (The checkouts still open run out first: since 566 they hold their places on the website only, so that n places are n at
-- the counter too.)
create function st561.room(n int) returns void language sql security definer as $$
  update public.event_vip_orders set expires_at = now() where status = 'pending' and expires_at > now() and event_id = st561.x('ev')::uuid;
  update public.event_vip_limits set people_limit = (select people from public.event_vip_count(st561.x('ev')::uuid)) + n where event_id = st561.x('ev')::uuid $$;
-- Whether a VIP guest's ticket is the full S$94 one (an upgraded guest's record says VIP too; their invoice line says how).
create function st561.full(gid uuid) returns boolean language sql security definer as $$
  select i.event_ticket_option_id::text = st561.x('vip') from public.event_guests g join public.invoice_items i on i.id = g.invoice_item_id where g.id = gid $$;
-- How a person stands on the guest list: each of their entries that is on it.
create function st561.who(pat text) returns text language sql security definer as $$
  select coalesce(string_agg(g.name || ' ' || case when g.source = 'free' then 'free' when g.ticket_option_id::text = st561.x('std') then case when public.event_standard_foc(g.id) then 'Standard, FOC' else 'Standard' end when g.upgrade_of is not null and st561.full(g.id) then 'VIP after a free ticket' when g.upgrade_of is not null then 'VIP by upgrade' else 'VIP' end, ', ' order by g.name, g.source, g.id), 'nobody')
    from public.event_guests g where g.event_id = st561.x('ev')::uuid and g.status = 'registered' and g.name like pat $$;
-- What must never be: more VIP than the limit, one person with a Standard ticket or an upgrade and another ticket beside it
-- (two full-price VIP tickets for one person are possible, as before 561), an upgrade without its Standard ticket, or on
-- a free one, and the full price on top of a Standard ticket that was paid.
create function st561.wrong() returns text language sql security definer as $$
  select nullif(concat_ws(', ', (select 'over the limit' from public.event_vip_limits l, public.event_vip_count(l.event_id) c where l.event_id = st561.x('ev')::uuid and c.on_list > l.people_limit),
    (select 'twice: ' || min(g.name) from public.event_guests g where g.event_id = st561.x('ev')::uuid and g.status = 'registered' group by lower(g.name), g.phone
      having count(*) > 1 and bool_or(g.ticket_option_id::text = st561.x('std') or g.upgrade_of is not null) limit 1),
    (select 'an upgrade without its Standard ticket' from public.event_guests v join public.event_guests s on s.id = v.upgrade_of join public.invoices i on i.id = s.invoice_id
      where v.event_id = st561.x('ev')::uuid and v.status = 'registered' and not st561.full(v.id) and (s.status = 'registered' or s.cancelled_reason not like 'Upgraded to VIP%' or i.deleted_at is not null or i.status <> 'paid' or public.event_standard_foc(s.id)) limit 1),
    (select 'S$94 for someone who had paid S$10' from public.event_guests v where v.event_id = st561.x('ev')::uuid and v.status = 'registered' and v.upgrade_of is not null and st561.full(v.id) and not public.event_standard_foc(v.upgrade_of) limit 1)), '') $$;
do $$
declare s text := upper(substr(md5(random()::text), 1, 6)); u uuid := gen_random_uuid(); st uuid; x uuid; n text; pm uuid[] := '{}'; v1 uuid; src uuid; e uuid; r jsonb;
begin
  insert into st561.fx values ('sfx', s), ('owner', u::text), ('code', 'ST561R-' || s), ('days', jsonb_build_array(public.sg_today() + 14, public.sg_today() + 15, public.sg_today() + 16)::text);
  insert into auth.users(id, email) values (u, 'st561race-' || lower(s) || '@example.invalid');
  insert into public.profiles(id, full_name, email, role, is_active) values (u, 'ST561 Race Owner', 'st561race-' || lower(s) || '@example.invalid', 'owner', true);
  insert into public.app_settings(id) values (true) on conflict (id) do nothing;
  perform set_config('request.jwt.claim.sub', u::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  insert into public.stores(name, code, country_code) values ('ST561 Race ' || s, 'ST561R' || s, 'SG') returning id into st;
  insert into public.payment_methods(name, is_active) values ('ST561 Race Cash ' || s, true) returning id into x; insert into st561.fx values ('cash', x::text), ('store', st::text);
  foreach n in array array['HitPay (online)', 'PayNow', 'Bank Transfer'] loop
    x := null; select id into x from public.payment_methods where lower(btrim(name)) = lower(n) and deleted_at is null order by created_at limit 1;
    if x is null then insert into public.payment_methods(name, is_active) values (n, true) returning id into x; else update public.payment_methods set is_active = true where id = x; end if;
    pm := pm || x;
  end loop;
  insert into public.customer_source_options(label, is_active, requires_details, sort_order) values ('ST561 Race ' || s, true, true, 9999) returning id into src;
  insert into public.vouchers(name, code, voucher_kind, qty_type, selling_price, is_active) values ('ST561 Race 3-in-1 ' || s, 'ST561R' || s, 'normal', 'unlimited', 216, true) returning id into v1;
  insert into public.voucher_store_prices(voucher_id, store_id, selling_price, available_at_store) values (v1, st, 216, true);
  e := public.event_save(jsonb_build_object('name', 'ST561 Race ' || s, 'days', (select jsonb_agg(jsonb_build_object('day', d)) from jsonb_array_elements_text(st561.x('days')::jsonb) d), 'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', '3 Days', 'days_count', 3, 'price', 94), jsonb_build_object('name', 'Standard', 'days_count', 3, 'price', 10), jsonb_build_object('name', 'VIP upgrade', 'days_count', 3, 'price', 84))));
  insert into st561.fx values ('ev', e::text);
  insert into st561.fx select case name when '3 Days' then 'vip' when 'Standard' then 'std' else 'up' end, id::text from public.event_ticket_options where event_id = e;
  perform public.event_web_settings_save(e, jsonb_build_object('code', 'ST561R-' || s, 'mode', 'live', 'venue', null, 'store_id', st, 'acting_profile_id', u, 'vip_option_id', st561.x('vip'),
    'vip_voucher_ids', jsonb_build_array(v1), 'gift_product_ids', '[]'::jsonb, 'hitpay_payment_method_id', pm[1], 'paynow_payment_method_id', pm[2], 'bank_payment_method_id', pm[3], 'source_option_id', src,
    'source_details', 'ST561 race', 'sync_url', null));
  insert into public.event_paid_entry(event_id, standard_option_id, upgrade_option_id) values (e, st561.x('std')::uuid, st561.x('up')::uuid);
  r := public.event_web_key_create(e, 'live', 'ST561 race'); insert into st561.fx values ('hash', encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
  perform public.event_vip_limit_save(e, 100);
  insert into public.customers(full_name, phone) values ('Race Buyer', st561.ph(0)) returning id into x; insert into st561.fx values ('buyer', x::text);
end $$;
-- One thing at random, as an Owner's press in the app, for one of 12 people. An invoice someone else has in hand is left.
create table st561.gate(n int primary key);
create function st561.op(s int, i int) returns text language plpgsql security definer as $$
declare r float := random(); k int := 1 + floor(random() * 12); nm text := 'R9 Person ' || k; v uuid; ev uuid := st561.x('ev')::uuid; did text; begin
  perform st561.login();
  if r < 0.08 then v := st561.sell('free', nm, 200 + k); perform public.confirm_foc_invoice(v, null); did := 'free';
  elsif r < 0.24 then v := st561.sell('std', nm, 200 + k); perform st561.pay(v); did := 'Standard';
  elsif r < 0.27 then select g.invoice_item_id into v from public.event_guests g join public.invoices n on n.id = g.invoice_id and n.status = 'completed_foc' where g.event_id = ev and g.name = nm and g.ticket_option_id::text = st561.x('std') limit 1;
    if v is null then return 'nothing'; end if; perform public.remove_line_foc(v, 'race'); did := 'FOC off';
  elsif r < 0.47 then v := st561.sell('up', nm, 200 + k); perform st561.pay(v); did := 'upgrade';
  elsif r < 0.57 then v := st561.sell('vip', nm, 200 + k); perform st561.pay(v); did := 'VIP';
  elsif r < 0.88 then
    select g.invoice_id into v from public.event_guests g where g.event_id = ev and g.name = nm and g.source = 'ticket' and g.status = case when r < 0.74 then 'registered' else 'cancelled' end order by random() limit 1;
    if v is null or not pg_try_advisory_xact_lock(561, hashtext(v::text)) then return 'nothing'; end if;
    if r < 0.74 then perform public.cancel_invoice_recorded(v, 'race', gen_random_uuid()); did := 'cancelled'; else perform public.reopen_invoice(v, 'race', gen_random_uuid());
      if (select status::text from public.invoices where id = v) not in ('paid', 'completed_foc') then perform st561.pay(v); end if; did := 'reopened'; end if;
  elsif r < 0.94 then
    select g.id into v from public.event_guests g where g.event_id = ev and g.name = nm and g.ticket_option_id::text = st561.x('std') and g.status = 'registered' limit 1; if v is null then return 'nothing'; end if;
    perform public.event_save_guest(jsonb_build_object('id', v, 'event_id', ev, 'name', nm, 'phone', st561.ph(200 + k), 'days', jsonb_build_array(public.sg_today() + 14 + floor(random() * 3)::int))); did := 'days';
  else perform public.event_vip_limit_save(ev, (select greatest(people, 1) + floor(random() * 3)::int from public.event_vip_count(ev))); did := 'limit'; end if;
  perform pg_sleep(random() * 0.03);
  return did; end $$;
create sequence public.st561_numbers start 500000;
create or replace function public.next_invoice_no() returns text language sql security definer set search_path to 'public', 'pg_temp' as
$$ select 'INV-' || to_char(now(), 'YYYY') || '-' || nextval('public.st561_numbers') $$;
SQL

# Each racer is a connection of its own; all start at the same moment, and each keeps its transaction open a moment.
start_race() { rm -f "$T"/out.* "$T"/err.*; PIDS=''; q "select st561.web('event_info', '{}')" >/dev/null; AT=$(q "select clock_timestamp() + interval '1.6 seconds'"); N=0; }
racer() { # racer role sql
  N=$((N + 1))
  ( printf "select pg_sleep(greatest(0, extract(epoch from ('%s'::timestamptz - clock_timestamp())))) \\\\g /dev/null\nbegin;\nset local role %s;\n%s\n%s\nselect pg_sleep(0.25) \\\\g /dev/null\ncommit;\n\\\\echo DONE\n" \
      "$AT" "$1" "$([ "$1" = authenticated ] && echo 'select st561.login() \g /dev/null')" "$2" \
    | psql -X -q -At -v ON_ERROR_STOP=1 >"$T/out.$N" 2>"$T/err.$N" || true ) &
  PIDS="$PIDS $!"
}
finish() { for p in $PIDS; do wait "$p" || true; done; }
done_n() { cat "$T"/out.* | grep -c '^DONE' || true; }
said() { cat "$T"/err.* | grep 'ERROR' | grep -Ec "$1" || true; }
else_() { cat "$T"/err.* | grep 'ERROR' | grep -Evc "$1" || true; }
sell() { racer authenticated "select st561.sell('$1', '$2', $3);"; }
left() { q "select (select count(*) from public.invoices) || '/' || (select count(*) from public.event_guests)"; }

# R1 one person, 8 sales at once
B=$(q "select count(*) from public.invoices"); start_race; for i in 1 2 3 4 5 6 7 8; do sell std 'R1 Ann' 10; done; finish
M='R1 Ann has a Standard ticket already'
check "$(done_n) sold, $(said "$M") told so, $(else_ "$M") other errors; $(q "select st561.who('R1 %')"); $(q "select count(*) - $B from public.invoices") invoice" "1 sold, 7 told so, 0 other errors; R1 Ann Standard; 1 invoice" "R1 the same person sold a Standard ticket 8 times at once: one ticket, one invoice"

# R2 8 people at once
start_race; for i in 1 2 3 4 5 6 7 8; do sell std "R2 Person $i" $((20 + i)); done; finish
check "$(done_n) sold, $(else_ 'nothing') errors" "8 sold, 0 errors" "R2 8 different people at once: all are sold theirs"

# R3 one Standard ticket upgraded 6 times at once
q "select st561.have('r3', 'std', 'R3 Bea', 30)" >/dev/null; q "select st561.room(5)"; L=$(left)
start_race; for i in 1 2 3 4 5 6; do sell up 'R3 Bea' 30; done; finish
M='R3 Bea (is VIP already|has no Standard ticket found)|event_guests_one_upgrade'
check "$(done_n) upgraded, $(said "$M") refused, $(else_ "$M") other errors; $(q "select st561.who('R3 %')")" "1 upgraded, 5 refused, 0 other errors; R3 Bea VIP by upgrade" "R3 one Standard ticket upgraded 6 times at once: one upgrade, one VIP, on the list once"
check "$(left)" "$((${L%/*} + 1))/$((${L#*/} + 1))" "R3 and the refused ones leave nothing behind"

# R4 the last VIP place: upgrades, full-price VIP and website checkouts
for i in 1 2 3 4; do q "select st561.have('r4$i', 'std', 'R4 Std $i', $((40 + i)))" >/dev/null; q "select st561.reg('W4$i', $((50 + i)))" >/dev/null; done
q "select st561.room(1)"; P=$(q "select on_list from public.event_vip_count(st561.x('ev')::uuid)")
start_race; for i in 1 2 3 4; do sell up "R4 Std $i" $((40 + i)); sell vip "R4 Vip $i" $((60 + i)); racer service_role "select st561.checkout('r4-$i', 'W4$i')->>'status';"; done; finish
check "$(q "select on_list - $P || ' more VIP, ' || (select people_limit from public.event_vip_limits where event_id = st561.x('ev')::uuid) - paid || ' left, ' || case when people - paid <= 1 then 'at most one checkout' else 'more than one checkout' end from public.event_vip_count(st561.x('ev')::uuid)"), $(else_ 'VIP is full') other errors" "1 more VIP, 0 left, at most one checkout, 0 other errors" "R4 4 upgrades, 4 VIP sales and 4 website checkouts at once for the last place: one sold, and at most one checkout beside it (566: until it is paid, a checkout keeps no place at the counter)"
check "$(q "select count(*) from public.event_guests g where g.name like 'R4 Std %' and g.status = 'registered'")" "4" "R4 and whoever was not upgraded keeps their Standard place"

# R5 a person signs up free on the website while the counter sells them a ticket (the sign-up at once, then a little later)
for t in 1 2 3; do
  start_race; racer service_role "select pg_sleep($((t - 1)) * 0.2) \\g /dev/null
select st561.reg('W5$t', $((70 + t)));"; sell std "W5$t Race" $((70 + t)); finish
  R="$(cat "$T"/out.* | grep -E '^(signed up|already)$'), $(grep -c '^DONE' "$T/out.2" || true) sold"; G=$(q "select st561.who('W5$t %')")
  case "$R/$G" in "signed up, 0 sold/W5$t Race free"|"already, 1 sold/W5$t Race Standard") S=once;; *) S="$R/$G";; esac
  check "$S $(cat "$T"/err.* | grep -c deadlock || true)" "once 0" "R5 a website sign-up and a sale to the same person at once ($t of 3): on the list once ($R)"
done

# R6 the upgrade sold while the Standard ticket is cancelled
for t in 1 2 3; do
  q "select st561.have('r6$t', 'std', 'R6 Cam $t', $((80 + t)))" >/dev/null; q "select st561.room(3)"
  start_race; sell up "R6 Cam $t" $((80 + t)); racer authenticated "select public.cancel_invoice_recorded(st561.x('r6$t')::uuid, 'race', gen_random_uuid()) is not null;"; finish
  G=$(q "select st561.who('R6 Cam $t')"); S=$(q "select status from public.invoices where id = st561.x('r6$t')::uuid")
  case "$S/$G" in "paid/R6 Cam $t VIP by upgrade"|"cancelled/nobody") F=fits;; *) F="$S/$G";; esac
  check "$(done_n) of 2: $F, $(cat "$T"/err.* | grep -c deadlock || true) deadlocks" "1 of 2: fits, 0 deadlocks" "R6 an upgrade while its Standard ticket is cancelled ($t of 3): one or the other (the S\$10 $S)"
done

# R7 a Standard ticket and a full-price VIP ticket sold to one person at once
for t in 1 2; do
  start_race; sell std "R7 Dan $t" $((90 + t)); sell vip "R7 Dan $t" $((90 + t)); finish
  check "$(done_n) sold, $(q "select count(*) from public.event_guests where name = 'R7 Dan $t' and status = 'registered'") on the list, $(else_ 'is VIP already|has a Standard ticket already') other errors" "1 sold, 1 on the list, 0 other errors" "R7 Standard and VIP sold to one person at once ($t of 2): one of them"
done

# R8 one payment pressed 5 times (the same press, sent again)
q "do \$\$ declare v uuid; begin perform st561.login(); v := st561.sell('std', 'R8 Eve', 99); insert into st561.fx values ('r8', v::text); end \$\$"; RID=$(q "select gen_random_uuid()")
start_race; for i in 1 2 3 4 5; do racer authenticated "select st561.pay(st561.x('r8')::uuid, '$RID');"; done; finish
check "$(q "select status || ' ' || paid_amount || ' ' || (select count(*) from public.invoice_payments p where p.invoice_id = i.id) from public.invoices i where id = st561.x('r8')::uuid"), $(cat "$T"/err.* | grep -c deadlock || true) deadlocks" "paid 10.00 1, 0 deadlocks" "R8 one payment sent 5 times at once is recorded once"

# R10 someone let in free is sold the S$94 VIP ticket 6 times at once, and once while the FOC is taken off theirs
q "select st561.room(8)"; q "select st561.have('r10', 'free', 'R10 Fay', 110)" >/dev/null; L=$(left)
start_race; for i in 1 2 3 4 5 6; do sell vip 'R10 Fay' 110; done; finish
M='R10 Fay is VIP already'
check "$(done_n) sold, $(said "$M") told so, $(else_ "$M") other errors; $(q "select st561.who('R10 %')"); $(left)" "1 sold, 5 told so, 0 other errors; R10 Fay VIP after a free ticket; $((${L%/*} + 1))/$((${L#*/} + 1))" "R10 VIP sold 6 times at once to someone let in free: one ticket, on the list once"
for t in 1 2 3; do
  q "do \$\$ declare v uuid; begin perform st561.login(); v := st561.sell('free', 'R11 Gus $t', $((110 + t))); insert into st561.fx values ('r11$t', v::text); end \$\$"
  start_race; sell vip "R11 Gus $t" $((110 + t)); racer authenticated "select pg_sleep($((t - 1)) * 0.2) \\g /dev/null
select public.remove_line_foc((select id from public.invoice_items where invoice_id = st561.x('r11$t')::uuid), 'race') is null;"; finish
  G=$(q "select st561.who('R11 Gus $t')"); S=$(q "select total_amount from public.invoices where id = st561.x('r11$t')::uuid")
  case "$S/$G" in "0.00/R11 Gus $t VIP after a free ticket"|"10.00/R11 Gus $t Standard") F=fits;; *) F="$S/$G";; esac
  check "$(done_n) of 2: $F, $(cat "$T"/err.* | grep -c deadlock || true) deadlocks" "1 of 2: fits, 0 deadlocks" "R11 VIP at S\$94 while the FOC is taken off their Standard ticket ($t of 3): one or the other (S\$$S)"
done
for t in 1 2; do
  start_race; sell free "R12 Hal $t" $((115 + t)); sell std "R12 Hal $t" $((115 + t)); sell vip "R12 Hal $t" $((115 + t)); finish
  G=$(q "select st561.who('R12 Hal $t')"); case "$(done_n) $G" in "1 R12 Hal $t Standard"|"1 R12 Hal $t Standard, FOC"|"1 R12 Hal $t VIP"|"2 R12 Hal $t VIP after a free ticket") F=once;; *) F="$(done_n) $G";; esac
  check "$F, $(else_ 'is VIP already|has a Standard ticket already|on the guest list already, by a free .FOC. Standard ticket') other errors" "once, 0 other errors" "R12 one person sold a free, a paid and a VIP ticket at once ($t of 2): on the list once ($G)"
done

# R9 all of it at random for 12 people, 5 connections, and the guest list looked at all the while
q "select st561.room(4)"
q "analyze public.event_guests, public.invoices, public.invoice_items"  # or a look takes long, by luck: 25 looks in one run, 120 in another
WATCH="do \$\$ declare w text; n int := 0; begin while not exists (select 1 from st561.gate where gate.n = 9) loop w := coalesce(w, st561.wrong()); n := n + 1; perform pg_sleep(0.01); end loop;
  insert into st561.fx values ('r9wrong', coalesce(w, 'nothing')), ('r9looks', n::text); end \$\$"
rm -f "$T"/out.* "$T"/err.*; psql -X -q -v ON_ERROR_STOP=1 -c "$WATCH" & WP=$!; PIDS=''
for s in 1 2 3 4 5; do ( i=0; while [ $i -lt 50 ]; do i=$((i + 1)); echo "select st561.op($s, $i);"; done | psql -X -q -At >"$T/out.$s" 2>"$T/err.$s" || true ) & PIDS="$PIDS $!"; done
finish; q "insert into st561.gate values (9)"; wait $WP
tally() { sort | uniq -c | sort -rn | sed -e 's/^ *//' | paste -s -d ',' - | sed -e 's/,/, /g'; }
echo "      R9 what was done: $(cat "$T"/out.* | tally)"
echo "      R9 what was refused: $(cat "$T"/err.* | grep ERROR | sed -e 's/^ERROR: *//' -e 's/R9 Person [0-9]*/Someone/g' -e 's/INV-[0-9]*-[0-9]*/INV/g' -e 's/[0-9][0-9]*/N/g' | cut -c1-70 | tally)"
check "$(q "select st561.x('r9wrong') || ' ' || (st561.x('r9looks')::int > 50)")" "nothing true" "R9 $(q "select st561.x('r9looks')") looks at the guest list while all of it ran: never over the limit, never one person twice, never an upgrade without its Standard ticket"
OK='VIP is full|came in free|This Standard ticket stays free|by a free .FOC. Standard ticket|FOC cannot be changed on|is VIP already|has a Standard ticket already|has no Standard ticket found|is cancelled or refunded, so it cannot be upgraded|stands on this Standard ticket|There are [0-9]+ VIP people already|already|waiting for a decision|is not paid in full yet|Only cancelled or refunded invoices can be reopened|is not on the guest list now, so its days cannot change'
cat "$T"/err.* | grep ERROR | grep -Ev "$OK" | sort | uniq -c | head -5 || true
check "$(cat "$T"/err.* | grep ERROR | grep -Evc "$OK" || true) other errors, $(cat "$T"/err.* | grep -c deadlock || true) deadlocks" "0 other errors, 0 deadlocks" "R9 whatever was refused was refused for a reason staff can read, and nothing locked up"
check "$(q "select coalesce(st561.wrong(), 'nothing') || ' ' || bool_and(case when i.status in ('cancelled', 'refunded') then g.status = 'cancelled' else g.status = 'registered' or g.cancelled_reason like 'Upgraded to VIP%' end) from public.event_guests g join public.invoices i on i.id = g.invoice_id where g.event_id = st561.x('ev')::uuid")" "nothing true" "R9 and at the end every guest stands as their invoice does"
[ "$FAILED" = 0 ] && echo "ALL PASSED" || { echo "FAILED"; exit 1; }
