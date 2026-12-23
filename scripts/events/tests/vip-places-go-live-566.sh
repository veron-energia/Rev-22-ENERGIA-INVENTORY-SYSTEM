#!/bin/sh
# 566 put in, and taken out again, while guests are checked in at one seminar, VIP tickets of another are sold at the counter,
# and people sign up, pay the entry fee and report VIP transfers on its website, as they do today: nothing fails, nobody waits,
# and every answer is one the website knows.
#   L1 refused, with nothing changed: outside one transaction, without 565, a function it changes or relies on not
#      production's, and a second time; undo-565 while 566 is in
#   L2 somebody else is changing one of its functions at that moment, or has a payment not yet saved (it adds two columns to the
#      orders): it gives up in a second, and is run again
#   L3 put in with 2 door devices, a till and 2 visitors who never pause; the transfers from before it hold their places for
#      24 hours from when they were sent, one sent two days ago holds none, and VIP is sold at the counter ahead of them all
#   L4 the undo, at any time: everything is back as it was, and it can be put in again
# DISPOSABLE COPY ONLY, with 565 and without 566: this COMMITS invented rows (phones are ACMA's fictional +61 2 5550 ones).
# The connection comes from the usual PG* variables.
#   PGDATABASE=m565_live sh scripts/events/tests/vip-places-go-live-566.sh
set -eu
HERE=$(cd "$(dirname "$0")/../../.." && pwd); FILE="$HERE/supabase/566_vip_places_go_to_who_has_paid.sql"; UNDO="$HERE/scripts/events/undo-566.sql"
q() { psql -X -q -At -v ON_ERROR_STOP=1 -c "$1"; }
[ "$(q "select current_database() <> 'postgres' and to_regprocedure('public.event_vip_held(uuid,uuid)') is null and pg_get_functiondef('public.event_web_person_view(uuid)'::regprocedure) like '%other\\_record%'")" = t ] || { echo "FAIL: use a copy with 565 and without 566"; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FAILED=0
check() { if [ "$1" = "$2" ]; then echo "PASS  $3"; else echo "FAIL  $3: expected '$2', got '$1'"; FAILED=1; fi; }
# every function, right, policy, trigger, index, table and column of the app, and the events' tickets and settings, in one line
print_all() { q "select md5(string_agg(x, '|' order by x collate \"C\")) from (
  select 'f' || p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, '') as x from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
  union all select 't' || c.relname || c.relkind::text || c.relrowsecurity::text || coalesce(c.relacl::text, '') from pg_class c where c.relnamespace = 'public'::regnamespace
  union all select 'a' || a.attrelid::regclass::text || a.attname || a.atttypid::regtype::text || a.attnotnull::text from pg_attribute a join pg_class c on c.oid = a.attrelid where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and a.attnum > 0 and not a.attisdropped
  union all select 'c' || conrelid::regclass::text || conname || pg_get_constraintdef(oid) from pg_constraint where connamespace = 'public'::regnamespace
  union all select 'g' || pg_get_triggerdef(g.oid) from pg_trigger g join pg_class c on c.oid = g.tgrelid where c.relnamespace = 'public'::regnamespace and not g.tgisinternal
  union all select 'p' || pol.polname || pol.polrelid::regclass::text from pg_policy pol
  union all select 'o' || o::text from public.event_ticket_options o union all select 's' || s::text from public.event_web_settings s union all select 'l' || l::text from public.event_vip_limits l) s"; }
in_one() { printf 'begin;\n%s\n' "${2:-}" | cat - "$1" > "$T/run.sql"; echo "${3:-commit;}" >> "$T/run.sql"; psql -X -q -v ON_ERROR_STOP=1 -f "$T/run.sql" >"$T/run.out" 2>&1 && echo in || grep -m1 'ERROR' "$T/run.out" | sed -e 's/^.*ERROR: *//'; }

psql -X -q -v ON_ERROR_STOP=1 >/dev/null <<'SQL'
create schema gl566;
-- Two invoices of one instant ask for the same number, and the second is asked again: not what is tested here.
create sequence public.gl566_numbers start 500000;
create or replace function public.next_invoice_no() returns text language sql security definer set search_path to 'public', 'pg_temp' as
$$ select 'INV-' || to_char(now(), 'YYYY') || '-' || nextval('public.gl566_numbers') $$;
create table gl566.fx(k text primary key, v text); create table gl566.slow(n int, what text, ms numeric, at timestamptz default clock_timestamp());
create table gl566.gate(n int primary key); create table gl566.said(n int, i int, what text, v jsonb);
create function gl566.x(text) returns text language sql stable as $$ select v from gl566.fx where k = $1 $$;
-- The limit on a website's requests (120 in 10 minutes) is not what is tested here: on this copy none of them count.
alter table public.event_web_requests alter column received_at set default now() - interval '11 minutes';
do $$ declare u uuid := gen_random_uuid(); st uuid; e uuid; i int; x uuid; pm uuid[] := '{}'; n text; src uuid; v1 uuid; r jsonb; begin
  insert into auth.users(id, email) values (u, 'gl566@example.invalid');
  insert into public.profiles(id, full_name, email, role, is_active) values (u, 'GL566 Door', 'gl566@example.invalid', 'owner', true);
  perform set_config('request.jwt.claim.sub', u::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  insert into public.stores(name, code, country_code) values ('GL566 Hall', 'GL566H', 'SG') returning id into st;
  e := public.event_save(jsonb_build_object('name', 'GL566 Seminar today', 'days', jsonb_build_array(jsonb_build_object('day', public.sg_today()), jsonb_build_object('day', public.sg_today() + 1)),
    'store_ids', jsonb_build_array(st), 'options', jsonb_build_array(jsonb_build_object('name', '2 Day', 'days_count', 2, 'price', 94))));
  insert into gl566.fx values ('door', u::text), ('ev', e::text), ('store', st::text);
  for i in 1 .. 21 loop perform public.event_save_guest(jsonb_build_object('event_id', e, 'name', 'GL566 Guest ' || i, 'days', jsonb_build_array(public.sg_today(), public.sg_today() + 1))); end loop;
  -- The other seminar and its website, as the January one is today: entry S$10 and VIP, paid online.
  foreach n in array array['HitPay (online)', 'PayNow', 'Bank Transfer'] loop
    x := null; select id into x from public.payment_methods where lower(btrim(name)) = lower(n) and deleted_at is null order by created_at limit 1;
    if x is null then insert into public.payment_methods(name, is_active) values (n, true) returning id into x; else update public.payment_methods set is_active = true where id = x; end if;
    pm := pm || x;
  end loop;
  insert into public.customer_source_options(label, is_active, requires_details, sort_order) values ('GL566 site', true, true, 9999) returning id into src;
  insert into public.vouchers(name, code, voucher_kind, qty_type, selling_price, is_active) values ('GL566 3-in-1', 'GL566V', 'normal', 'unlimited', 216, true) returning id into v1;
  insert into public.voucher_store_prices(voucher_id, store_id, selling_price, available_at_store) values (v1, st, 216, true);
  e := public.event_save(jsonb_build_object('name', 'GL566 Seminar soon', 'days', jsonb_build_array(jsonb_build_object('day', public.sg_today() + 14), jsonb_build_object('day', public.sg_today() + 15)),
    'store_ids', jsonb_build_array(st), 'options', jsonb_build_array(jsonb_build_object('name', '2 Days', 'days_count', 2, 'price', 94))));
  insert into gl566.fx values ('web', e::text), ('vip', (select id::text from public.event_ticket_options where event_id = e));
  perform public.event_web_settings_save(e, jsonb_build_object('code', 'GL566-SITE', 'mode', 'live', 'venue', null, 'store_id', st, 'acting_profile_id', u, 'vip_option_id', gl566.x('vip'),
    'vip_voucher_ids', jsonb_build_array(v1), 'gift_product_ids', '[]'::jsonb, 'hitpay_payment_method_id', pm[1], 'paynow_payment_method_id', pm[2], 'bank_payment_method_id', pm[3], 'source_option_id', src,
    'source_details', 'GL566', 'sync_url', null));
  perform public.event_vip_limit_save(e, 1000);
  perform public.event_entry_save(e, true, 10, true);
  insert into public.customers(full_name, phone) values ('GL566 Buyer', '+61255503999') returning id into x; insert into gl566.fx values ('buyer', x::text);
  r := public.event_web_key_create(e, 'live', 'GL566'); insert into gl566.fx values ('hash', encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
end $$;
-- One door device: the list, a check-in with a code, a staff note, an undo; each its own transaction, timed, until told to
-- stop. What fails is pressed once more, as staff do, and counted.
create function gl566.press(w text, g uuid, i int, again boolean default false) returns void language plpgsql as $$ begin
  case w when 'list' then perform public.event_guest_list((select v::uuid from gl566.fx where k = 'ev'));
         when 'in' then perform public.event_check_in(p_guest_id => g, p_day => public.sg_today(), p_attended => true, p_code => 'C' || i);
         when 'note' then perform public.event_staff_note_save(g, public.sg_today(), 'note ' || i, coalesce((select s.version from public.event_guest_staff_notes s where s.guest_id = g and s.day = public.sg_today()), 0));
         else perform public.event_check_in(p_guest_id => g, p_day => public.sg_today(), p_attended => false); end case;
exception when others then
  if again then raise; end if; insert into gl566.slow values (0, sqlerrm, 0); perform gl566.press(w, g, i, true); end $$;
create procedure gl566.door(n int) language plpgsql as $$ declare g uuid; t timestamptz; i int := 0; w text; begin
  while not exists (select 1 from gl566.gate where gate.n = 1) loop
    i := i + 1;
    select x.id into g from public.event_guests x where x.name = 'GL566 Guest ' || (door.n - 1) * 10 + 1 + (i % 10);
    foreach w in array array['list', 'in', 'note', 'undo'] loop
      perform set_config('request.jwt.claim.sub', (select v from gl566.fx where k = 'door'), true), set_config('request.jwt.claim.role', 'authenticated', true);
      t := clock_timestamp();
      perform gl566.press(w, g, i);
      insert into gl566.slow values (door.n, w, extract(epoch from clock_timestamp() - t) * 1000);
      commit;
      perform pg_sleep(0.02);
    end loop;
  end loop; end $$;
-- One visitor after another, on the website as it is live now: the page, signing up, their own page, a checkout of the entry
-- fee, one for VIP instead (it replaces the first), back to the first, HitPay's message for the entry fee, and then a transfer
-- for VIP; each its own transaction, timed, until told to stop. A request that fails is asked once more, as the website does, and counted.
create function gl566.web(typ text, body jsonb, again boolean default false) returns jsonb language plpgsql as $$ begin
  return public.event_web_call(gl566.x('hash'), case when typ in ('event_info', 'person', 'sync') then null else gen_random_uuid() end, typ, jsonb_build_object('type', typ, 'event', 'GL566-SITE') || body);
exception when others then
  if again then raise; end if; insert into gl566.slow values (0, sqlerrm, 0); return gl566.web(typ, body, true); end $$;
create function gl566.bid(p text, n int, i int) returns text language sql as $$ select p || '-' || to_char(public.sg_today(), 'YYYYMMDD') || '-' || upper(substr(md5(p || n || '/' || i), 1, 8)) $$;
create function gl566.uid(s text) returns text language sql as
$$ select substr(md5(s), 1, 8) || '-' || substr(md5(s), 9, 4) || '-4' || substr(md5(s), 14, 3) || '-a' || substr(md5(s), 18, 3) || '-' || substr(md5(s), 21, 12) $$;
create function gl566.form(who text, ph text, id text) returns jsonb language sql as $$
  select gl566.web('register', jsonb_build_object('registration', jsonb_build_object('registration_id', id, 'submitted_at', now(), 'referral_code', null, 'entry_price_cents', 1000, 'people',
    jsonb_build_array(jsonb_build_object('position', 1, 'first_name', who, 'last_name', 'Visitor', 'phone', ph, 'email', lower(who) || '@example.com', 'days', jsonb_build_array(public.sg_today() + 14), 'vip', false))))) $$;
create function gl566.checkout(id text, vip boolean, tok text) returns jsonb language sql as $$
  select gl566.web('vip_checkout', jsonb_build_object('order', jsonb_build_object('order_id', id, 'upgrade_tokens', case when vip then jsonb_build_array(tok) else '[]' end, 'entry_tokens', case when vip then '[]' else jsonb_build_array(tok) end,
    'payer', jsonb_build_object('name', 'Payer', 'email', 'gl566@example.com', 'phone', null), 'livemode', true, 'checkout_opened_at', now()))) $$;
create function gl566.transfer(id text, tok text) returns jsonb language sql as $$
  select gl566.web('vip_transfer', jsonb_build_object('order', jsonb_build_object('order_id', id, 'upgrade_tokens', jsonb_build_array(tok), 'entry_tokens', '[]'::jsonb, 'amount_cents', 8400,
    'payer', jsonb_build_object('name', 'Payer', 'email', 'gl566@example.com', 'phone', null), 'method', 'paynow', 'reference', 'GL566', 'paid_on', public.sg_today(), 'submitted_at', now()))) $$;
create function gl566.fee(id text, tok text, k text) returns jsonb language sql as $$
  select gl566.web('vip_paid', jsonb_build_object('payment', jsonb_build_object('order_id', id, 'provider', 'hitpay', 'upgrade_tokens', '[]'::jsonb, 'entry_tokens', jsonb_build_array(tok), 'payment_request_id', gl566.uid('r' || k),
    'payment_id', gl566.uid('p' || k), 'amount_cents', 1000, 'currency', 'SGD', 'livemode', true, 'paid_at', now(), 'payer', jsonb_build_object('name', 'Payer', 'email', 'gl566@example.com', 'phone', null)))) $$;
-- Someone signed up, with the entry fee paid and a transfer for VIP reported.
create function gl566.early(who text) returns text language plpgsql as $$ declare k int := case who when 'Old' then 90 else 91 end; tok text; begin
  tok := gl566.form(who, '+6125550' || (5000 + k), gl566.bid('REG', k, 1))->'people'->0->>'upgrade_token';
  perform gl566.fee(gl566.bid('VIP', k, 2), tok, who); return gl566.transfer(gl566.bid('VIP', k, 1), tok)->>'status'; end $$;
-- The till: one VIP ticket after another sold at the counter.
create procedure gl566.till() language plpgsql as $$ declare t timestamptz; i int := 0; begin
  while not exists (select 1 from gl566.gate where gate.n = 1) loop
    i := i + 1; perform set_config('request.jwt.claim.sub', gl566.x('door'), true), set_config('request.jwt.claim.role', 'authenticated', true);
    t := clock_timestamp();
    perform public.create_invoice_with_details(gl566.x('store')::uuid, gl566.x('buyer')::uuid, jsonb_build_array(jsonb_build_object('kind', 'event_ticket', 'event_ticket_option_id', gl566.x('vip'), 'quantity', 1,
      'event_days', jsonb_build_array(public.sg_today() + 14, public.sg_today() + 15), 'attendees', jsonb_build_array(jsonb_build_object('name', 'Till Guest ' || i, 'phone', '+6125550' || (4000 + i))))),
      jsonb_build_object('business_date', public.sg_today(), 'manual_discount', 0, 'request_id', gen_random_uuid()));
    insert into gl566.slow values (20, 'till', extract(epoch from clock_timestamp() - t) * 1000);
    commit;
    perform pg_sleep(0.1);
  end loop; end $$;
create procedure gl566.visitor(n int) language plpgsql as $$ declare t timestamptz; i int := 0; w text; a jsonb; tok text; one text; begin
  while not exists (select 1 from gl566.gate where gate.n = 1) loop
    i := i + 1; one := gl566.bid('VIP', visitor.n, i);
    foreach w in array array['event_info', 'register', 'person', 'checkout', 'instead', 'back', 'vip_paid', 'vip_transfer', 'person'] loop
      t := clock_timestamp();
      case w when 'event_info' then a := gl566.web(w, '{}');
             when 'register' then a := gl566.form('V' || visitor.n || 'x' || i, '+6125550' || lpad((6000 + visitor.n * 1000 + i)::text, 4, '0'), gl566.bid('REG', visitor.n, i)); tok := a->'people'->0->>'upgrade_token';
             when 'person' then a := gl566.web(w, jsonb_build_object('upgrade_token', tok));
             when 'checkout' then a := gl566.checkout(one, false, tok);
             when 'instead' then a := gl566.checkout(gl566.bid('VIP', visitor.n + 10, i), true, tok);
             when 'back' then a := gl566.checkout(one, false, tok);
             when 'vip_paid' then a := gl566.fee(one, tok, visitor.n || '/' || i);
             else a := gl566.transfer(gl566.bid('VIP', visitor.n + 30, i), tok); end case;
      insert into gl566.slow values (10 + visitor.n, w, extract(epoch from clock_timestamp() - t) * 1000); insert into gl566.said values (visitor.n, i, w, a);
      commit;
      perform pg_sleep(0.02);
    end loop;
  end loop; end $$;
SQL
BEFORE=$(print_all)
same() { [ "$(print_all)" = "$BEFORE" ] && echo "as before" || echo "CHANGED"; }
now() { q "select clock_timestamp()"; }
slowest() { q "select coalesce(round(max(ms))::text, 'none') from gl566.slow where at between '$1' and '$2'::timestamptz + interval '3 seconds'"; }

# L1: what it refuses
R=$(psql -X -q -v ON_ERROR_STOP=1 -f "$FILE" 2>&1 | grep -m1 ERROR | sed -e 's/^.*ERROR: *//' || true)
check "$R $(same)" "566: run it in one transaction (begin; this file; commit;). Nothing was changed. as before" "L1 not in one transaction: refused"
check "$(in_one "$FILE" "alter function public.event_web_person_view(uuid) rename to event_web_person_view_x;") $(same)" "566: 565 is not in. Nothing was changed. as before" "L1 without 565: refused"
for f in 'event_vip_count(uuid,uuid)' 'event_vip_order_full(uuid)'; do
  check "$(in_one "$FILE" "alter function public.$f rename to gl566_other;") $(same)" "566: public.$f is not the one this was tested with. Nothing was changed. as before" "L1 ${f%%(*} not as tested: refused"
done

# A transfer sent two days ago, and one a moment ago, both for VIP and neither looked at yet
q "select gl566.early('Old'), gl566.early('New')" >/dev/null
q "update public.event_vip_orders set created_at = created_at - interval '2 days', checkout_opened_at = checkout_opened_at - interval '2 days', paid_received_at = paid_received_at - interval '2 days', paid_at = paid_at - interval '2 days' where order_id = gl566.bid('VIP', 90, 1)"
check "$(q "select string_agg(o.status || ' ' || o.amount_total_cents, ', ' order by o.created_at) from public.event_vip_orders o where o.event_id = gl566.x('web')::uuid and o.provider <> 'hitpay'")" "recorded 8400, recorded 8400" "L1 two transfers wait on Website orders, one of them from two days ago"
places() { q "select c.on_list || ' on the list, ' || c.people || ' in all' from public.event_vip_count(gl566.x('web')::uuid) c"; }
P0=$(places)

# 2 doors open, a till and 2 visitors on the website, through all that follows
PIDS=''; for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -c "call gl566.door($n)" >"$T/door.$n" 2>&1 & PIDS="$PIDS $!"; psql -X -q -v ON_ERROR_STOP=1 -c "call gl566.visitor($n)" >"$T/web.$n" 2>&1 & PIDS="$PIDS $!"; done
psql -X -q -v ON_ERROR_STOP=1 -c "call gl566.till()" >"$T/web.3" 2>&1 & PIDS="$PIDS $!"
sleep 2; BASE=$(q "select round(max(ms)) from gl566.slow")
hold() { ( printf "begin;\n%s\nselect pg_sleep(1.6);\nrollback;\n" "$1" | psql -X -q -At >/dev/null 2>&1 ) & HOLD=$!; sleep 0.4; }
# in one transaction, and again while it gives up: at most 10 times, as the release does
put_in() { TRIES=0; A=$(now); while :; do TRIES=$((TRIES + 1)); R=$(in_one "$1"); [ "$R" != "canceling statement due to lock timeout" ] || [ $TRIES -ge 10 ] && break; sleep 0.3; done; B=$(now)
  TOOK=$(q "select round(extract(epoch from '$B'::timestamptz - '$A'::timestamptz) * 1000)"); }

# L2: somebody else changing one of its functions; and a payment not yet saved
hold "do \$\$ begin execute pg_get_functiondef('public.event_vip_count(uuid,uuid)'::regprocedure); end \$\$;"
A=$(now); R=$(in_one "$FILE"); B=$(now)
check "$R $(same)" "canceling statement due to lock timeout as before" "L2 one of its functions being changed by somebody else: 566 gives up, with nothing changed"
wait $HOLD || true
hold "select 1 from public.event_vip_orders where event_id = gl566.x('web')::uuid and status = 'invoiced' limit 1 for update;"
R=$(in_one "$FILE"); B=$(now)
check "$R $(same)" "canceling statement due to lock timeout as before" "L2 a payment not saved yet: 566 gives up, with nothing changed"
D=$(q "select count(*) from gl566.slow where at between '$A' and '$B'"); M=$(slowest "$A" "$B")
check "$([ "$D" -gt 10 ] && [ "$M" -lt 1500 ] && echo yes || echo no)" "yes" "L2 the doors, the till and the website carried on meanwhile ($D steps, the slowest $M ms)"

# L3: put in, begun while that payment is still not saved
put_in "$FILE"; wait $HOLD || true; sleep 1; M=$(slowest "$A" "$B")
check "$R" "in" "L3 put in with 2 doors, a till and 2 visitors who never pause (tries: $TRIES; $TOOK ms in all with starting psql)"
check "$([ "$M" -lt 2000 ] && echo yes || echo no), $(q "select count(*) from gl566.slow where n = 0") failed" "yes, 0 failed" "L3 and nobody waited for it: the slowest step was $M ms (before: $BASE ms), and no request had to be asked again"
IN=$(print_all)
check "$(in_one "$FILE") $([ "$(print_all)" = "$IN" ] && echo kept)" "566: it is in already. Nothing was changed. kept" "L1 a second time: refused"
R=$(in_one "$HERE/scripts/events/undo-565.sql"); check "$(echo "$R" | grep -c '^undo-565: .*Nothing was changed.$') $([ "$(print_all)" = "$IN" ] && echo kept)" "1 kept" "L1 undo-565 while 566 is in: refused ($R)"
check "$(q "select string_agg((x->>'vip_hold_over') || ' ' || (((x->>'vip_held_until')::timestamptz - (select o.created_at from public.event_vip_orders o where o.order_id = x->>'order_id')) = interval '24 hours')::text, ', ' order by x->>'order_id' = gl566.bid('VIP', 91, 1))
    from (select set_config('request.jwt.claim.sub', gl566.x('door'), false), set_config('request.jwt.claim.role', 'authenticated', false)) s, jsonb_array_elements(public.event_vip_orders_list(gl566.x('web')::uuid)->'orders') x where x->>'order_id' in (gl566.bid('VIP', 90, 1), gl566.bid('VIP', 91, 1))")" \
  "true true, false true" "L3 the transfer from two days ago holds its place no more, the one of today does for 24 hours from when it was sent (before: $P0)"

# L4: taken out, and put in again
check "$(psql -X -q -v ON_ERROR_STOP=1 -f "$UNDO" 2>&1 | grep -m1 ERROR | sed -e 's/^.*ERROR: *//' || true)" "undo-566: run it in one transaction (begin; this file; commit;). Nothing was changed." "L4 the undo outside one transaction: refused"
put_in "$UNDO"; check "$R, $(same)" "in, as before" "L4 the undo takes all of 566 out: every function, right, trigger, policy, table and column is as it was (tries: $TRIES; $TOOK ms)"
sleep 1; M=$(slowest "$A" "$B"); check "$([ "$M" -lt 2000 ] && echo yes || echo no)" "yes" "L4 and nobody waited: the slowest step around it was $M ms"
check "$(in_one "$UNDO")" "undo-566: 566 is not in. Nothing was changed." "L4 a second time: refused"
put_in "$FILE"; check "$R $([ "$(print_all)" = "$IN" ] && echo 'as the first time')" "in as the first time" "L4 and it can be put in again (tries: $TRIES)"
sleep 2; q "insert into gl566.gate values (1)"; for p in $PIDS; do wait "$p" || true; done
check "$(cat "$T"/door.* "$T"/web.* | grep -c ERROR || true) errors, $(q "select count(*) filter (where n = 0) || ' asked again, ' || count(distinct n) filter (where n > 0) || ' at work, ' || (count(*) > 200) from gl566.slow")" "0 errors, 0 asked again, 5 at work, true" \
  "L3, L4 $(q "select count(*) from gl566.slow") steps at the doors, at the till and on the website in all, and none failed"
check "$(q "select count(*) filter (where v->>'status' is distinct from case what when 'register' then 'registered' when 'vip_paid' then 'invoiced' when 'vip_transfer' then 'recorded' else 'ok' end) || ' other answers, ' || (count(*) filter (where what = 'vip_transfer') > 15) from gl566.said")" "0 other answers, true" \
  "L3, L4 every answer is one the website expects, before, during and after"
check "$(q "select (count(*) = (select count(*) from gl566.said where what = 'vip_paid') + 2 and bool_and(i.status = 'paid' and i.total_amount = 10 and g.status = 'registered')) || ', ' || (select count(*) from public.event_vip_orders o where o.event_id = gl566.x('web')::uuid and o.status not in ('invoiced', 'dismissed', 'recorded'))
    from public.event_vip_orders o join public.event_vip_order_people op on op.order_ref = o.id join public.invoices i on i.id = op.invoice_id join public.event_registration_people p on p.id = op.person_id join public.event_guests g on g.id = p.free_guest_id
   where o.event_id = gl566.x('web')::uuid and o.status = 'invoiced'")" "true, 0" "L3, L4 everyone who paid S\$10 (the two from before and $(q "select count(*) from gl566.said where what = 'vip_paid'") visitors) has one paid invoice and is on the list"
check "$(q "select ((select count(*) from gl566.slow where what = 'till') = c.on_list) || ', ' || (c.paid - c.on_list) || ', ' || (c.people = c.on_list + (select count(*) from gl566.said where what = 'vip_transfer') + 1) from public.event_vip_count(gl566.x('web')::uuid) c")" \
  "true, $(q "select count(*) + 1 from gl566.said where what = 'vip_transfer'"), true" "L3, L4 every VIP sold at the till is on the list once ($(q "select count(*) from gl566.slow where what = 'till'")), and every transfer but the one from two days ago holds its place on the website"
q "select 'asked again: ' || what || ' (' || at::time(3) || ')' from gl566.slow where n = 0 order by at"; cat "$T"/door.* "$T"/web.* | grep -A3 ERROR || true
[ "$FAILED" = 0 ] && echo "ALL PASSED" || { echo "FAILED"; exit 1; }
