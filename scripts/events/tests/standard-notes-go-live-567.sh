#!/bin/sh
# 567 put in, and taken out again, while guests are checked in at one seminar, and at another two tills let couples in free,
# make both VIP on one invoice, correct that invoice and cancel it, and people sign up, pay the entry fee and report VIP
# transfers on its website: nothing fails, nobody waits, and everybody is on the list as their tickets say.
#   L1 refused, with nothing changed: outside one transaction, without 566, a function it changes or relies on not
#      production's, and a second time; undo-566 while 567 is in
#   L2 somebody else is changing one of its functions at that moment: it gives up at once, and is run again
#   L3 put in with 2 door devices, 2 tills and 2 visitors who never pause
#   L4 the undo, at any time: everything is back as it was, and it can be put in again
# DISPOSABLE COPY ONLY, with 566 and without 567: this COMMITS invented rows (phones are ACMA's fictional +61 2 5550 ones).
# The connection comes from the usual PG* variables.
#   PGDATABASE=m566_live sh scripts/events/tests/standard-notes-go-live-567.sh
set -eu
HERE=$(cd "$(dirname "$0")/../../.." && pwd); FILE="$HERE/supabase/567_vip_people_and_the_standard_tickets_they_stand_on.sql"; UNDO="$HERE/scripts/events/undo-567.sql"
q() { psql -X -q -At -v ON_ERROR_STOP=1 -c "$1"; }
[ "$(q "select current_database() <> 'postgres' and to_regprocedure('public.event_hold_standard_tickets(uuid,uuid[])') is null and to_regprocedure('public.event_vip_held(uuid,uuid)') is not null")" = t ] || { echo "FAIL: use a copy with 566 and without 567"; exit 1; }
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
create schema gl567;
-- Two invoices of one instant ask for the same number, and the second is asked again: not what is tested here.
create sequence public.gl567_numbers start 500000;
create or replace function public.next_invoice_no() returns text language sql security definer set search_path to 'public', 'pg_temp' as
$$ select 'INV-' || to_char(now(), 'YYYY') || '-' || nextval('public.gl567_numbers') $$;
create table gl567.fx(k text primary key, v text); create table gl567.slow(n int, what text, ms numeric, at timestamptz default clock_timestamp());
create table gl567.gate(n int primary key); create table gl567.said(n int, i int, what text, v jsonb);
create function gl567.x(text) returns text language sql stable as $$ select v from gl567.fx where k = $1 $$;
-- The limit on a website's requests (120 in 10 minutes) is not what is tested here: on this copy none of them count.
alter table public.event_web_requests alter column received_at set default now() - interval '11 minutes';
do $$ declare u uuid := gen_random_uuid(); st uuid; e uuid; i int; x uuid; pm uuid[] := '{}'; n text; src uuid; v1 uuid; r jsonb; begin
  insert into auth.users(id, email) values (u, 'gl567@example.invalid');
  insert into public.profiles(id, full_name, email, role, is_active) values (u, 'GL567 Door', 'gl567@example.invalid', 'owner', true);
  perform set_config('request.jwt.claim.sub', u::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  insert into public.stores(name, code, country_code) values ('GL567 Hall', 'GL567H', 'SG') returning id into st;
  e := public.event_save(jsonb_build_object('name', 'GL567 Seminar today', 'days', jsonb_build_array(jsonb_build_object('day', public.sg_today()), jsonb_build_object('day', public.sg_today() + 1)),
    'store_ids', jsonb_build_array(st), 'options', jsonb_build_array(jsonb_build_object('name', '2 Day', 'days_count', 2, 'price', 94))));
  insert into gl567.fx values ('door', u::text), ('ev', e::text), ('store', st::text);
  for i in 1 .. 21 loop perform public.event_save_guest(jsonb_build_object('event_id', e, 'name', 'GL567 Guest ' || i, 'days', jsonb_build_array(public.sg_today(), public.sg_today() + 1))); end loop;
  -- The other seminar and its website, as the January one is today: entry S$10 and VIP, paid online.
  foreach n in array array['HitPay (online)', 'PayNow', 'Bank Transfer'] loop
    x := null; select id into x from public.payment_methods where lower(btrim(name)) = lower(n) and deleted_at is null order by created_at limit 1;
    if x is null then insert into public.payment_methods(name, is_active) values (n, true) returning id into x; else update public.payment_methods set is_active = true where id = x; end if;
    pm := pm || x;
  end loop;
  insert into public.customer_source_options(label, is_active, requires_details, sort_order) values ('GL567 site', true, true, 9999) returning id into src;
  insert into public.vouchers(name, code, voucher_kind, qty_type, selling_price, is_active) values ('GL567 3-in-1', 'GL567V', 'normal', 'unlimited', 216, true) returning id into v1;
  insert into public.voucher_store_prices(voucher_id, store_id, selling_price, available_at_store) values (v1, st, 216, true);
  e := public.event_save(jsonb_build_object('name', 'GL567 Seminar soon', 'days', jsonb_build_array(jsonb_build_object('day', public.sg_today() + 14), jsonb_build_object('day', public.sg_today() + 15)),
    'store_ids', jsonb_build_array(st), 'options', jsonb_build_array(jsonb_build_object('name', '2 Days', 'days_count', 2, 'price', 94))));
  insert into gl567.fx values ('web', e::text), ('vip', (select id::text from public.event_ticket_options where event_id = e));
  perform public.event_web_settings_save(e, jsonb_build_object('code', 'GL567-SITE', 'mode', 'live', 'venue', null, 'store_id', st, 'acting_profile_id', u, 'vip_option_id', gl567.x('vip'),
    'vip_voucher_ids', jsonb_build_array(v1), 'gift_product_ids', '[]'::jsonb, 'hitpay_payment_method_id', pm[1], 'paynow_payment_method_id', pm[2], 'bank_payment_method_id', pm[3], 'source_option_id', src,
    'source_details', 'GL567', 'sync_url', null));
  perform public.event_vip_limit_save(e, 1000);
  perform public.event_entry_save(e, true, 10, true);
  insert into gl567.fx select 'std', standard_option_id::text from public.event_paid_entry where event_id = e;
  insert into public.customers(full_name, phone) values ('GL567 Buyer', '+61255503999') returning id into x; insert into gl567.fx values ('buyer', x::text);
  r := public.event_web_key_create(e, 'live', 'GL567'); insert into gl567.fx values ('hash', encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
end $$;
-- One door device: the list, a check-in with a code, a staff note, an undo; each its own transaction, timed, until told to
-- stop. What fails is pressed once more, as staff do, and counted.
create function gl567.press(w text, g uuid, i int, again boolean default false) returns void language plpgsql as $$ begin
  case w when 'list' then perform public.event_guest_list((select v::uuid from gl567.fx where k = 'ev'));
         when 'in' then perform public.event_check_in(p_guest_id => g, p_day => public.sg_today(), p_attended => true, p_code => 'C' || i);
         when 'note' then perform public.event_staff_note_save(g, public.sg_today(), 'note ' || i, coalesce((select s.version from public.event_guest_staff_notes s where s.guest_id = g and s.day = public.sg_today()), 0));
         else perform public.event_check_in(p_guest_id => g, p_day => public.sg_today(), p_attended => false); end case;
exception when others then
  if again then raise; end if; insert into gl567.slow values (0, sqlerrm, 0); perform gl567.press(w, g, i, true); end $$;
create procedure gl567.door(n int) language plpgsql as $$ declare g uuid; t timestamptz; i int := 0; w text; begin
  while not exists (select 1 from gl567.gate where gate.n = 1) loop
    i := i + 1;
    select x.id into g from public.event_guests x where x.name = 'GL567 Guest ' || (door.n - 1) * 10 + 1 + (i % 10);
    foreach w in array array['list', 'in', 'note', 'undo'] loop
      perform set_config('request.jwt.claim.sub', (select v from gl567.fx where k = 'door'), true), set_config('request.jwt.claim.role', 'authenticated', true);
      t := clock_timestamp();
      perform gl567.press(w, g, i);
      insert into gl567.slow values (door.n, w, extract(epoch from clock_timestamp() - t) * 1000);
      commit;
      perform pg_sleep(0.02);
    end loop;
  end loop; end $$;
-- One visitor after another, on the website as it is live now: the page, signing up, their own page, a checkout of the entry
-- fee, one for VIP instead (it replaces the first), back to the first, HitPay's message for the entry fee, and then a transfer
-- for VIP; each its own transaction, timed, until told to stop. A request that fails is asked once more, as the website does, and counted.
create function gl567.web(typ text, body jsonb, again boolean default false) returns jsonb language plpgsql as $$ begin
  return public.event_web_call(gl567.x('hash'), case when typ in ('event_info', 'person', 'sync') then null else gen_random_uuid() end, typ, jsonb_build_object('type', typ, 'event', 'GL567-SITE') || body);
exception when others then
  if again then raise; end if; insert into gl567.slow values (0, sqlerrm, 0); return gl567.web(typ, body, true); end $$;
create function gl567.bid(p text, n int, i int) returns text language sql as $$ select p || '-' || to_char(public.sg_today(), 'YYYYMMDD') || '-' || upper(substr(md5(p || n || '/' || i), 1, 8)) $$;
create function gl567.uid(s text) returns text language sql as
$$ select substr(md5(s), 1, 8) || '-' || substr(md5(s), 9, 4) || '-4' || substr(md5(s), 14, 3) || '-a' || substr(md5(s), 18, 3) || '-' || substr(md5(s), 21, 12) $$;
create function gl567.form(who text, ph text, id text) returns jsonb language sql as $$
  select gl567.web('register', jsonb_build_object('registration', jsonb_build_object('registration_id', id, 'submitted_at', now(), 'referral_code', null, 'entry_price_cents', 1000, 'people',
    jsonb_build_array(jsonb_build_object('position', 1, 'first_name', who, 'last_name', 'Visitor', 'phone', ph, 'email', lower(who) || '@example.com', 'days', jsonb_build_array(public.sg_today() + 14), 'vip', false))))) $$;
create function gl567.checkout(id text, vip boolean, tok text) returns jsonb language sql as $$
  select gl567.web('vip_checkout', jsonb_build_object('order', jsonb_build_object('order_id', id, 'upgrade_tokens', case when vip then jsonb_build_array(tok) else '[]' end, 'entry_tokens', case when vip then '[]' else jsonb_build_array(tok) end,
    'payer', jsonb_build_object('name', 'Payer', 'email', 'gl567@example.com', 'phone', null), 'livemode', true, 'checkout_opened_at', now()))) $$;
create function gl567.transfer(id text, tok text) returns jsonb language sql as $$
  select gl567.web('vip_transfer', jsonb_build_object('order', jsonb_build_object('order_id', id, 'upgrade_tokens', jsonb_build_array(tok), 'entry_tokens', '[]'::jsonb, 'amount_cents', 8400,
    'payer', jsonb_build_object('name', 'Payer', 'email', 'gl567@example.com', 'phone', null), 'method', 'paynow', 'reference', 'GL567', 'paid_on', public.sg_today(), 'submitted_at', now()))) $$;
create function gl567.fee(id text, tok text, k text) returns jsonb language sql as $$
  select gl567.web('vip_paid', jsonb_build_object('payment', jsonb_build_object('order_id', id, 'provider', 'hitpay', 'upgrade_tokens', '[]'::jsonb, 'entry_tokens', jsonb_build_array(tok), 'payment_request_id', gl567.uid('r' || k),
    'payment_id', gl567.uid('p' || k), 'amount_cents', 1000, 'currency', 'SGD', 'livemode', true, 'paid_at', now(), 'payer', jsonb_build_object('name', 'Payer', 'email', 'gl567@example.com', 'phone', null)))) $$;
-- A till: one couple after another let in free; both VIP on one invoice, the second first; that invoice corrected; and cancelled.
create function gl567.sale(kind text, a text, b text, ph int) returns uuid language sql as $$
  select public.create_invoice_with_details(gl567.x('store')::uuid, gl567.x('buyer')::uuid, jsonb_build_array(jsonb_build_object('kind', 'event_ticket', 'event_ticket_option_id', gl567.x(kind), 'quantity', 2,
      'event_days', jsonb_build_array(public.sg_today() + 14, public.sg_today() + 15), 'attendees', jsonb_build_array(
         jsonb_build_object('name', a, 'phone', '+6125550' || ph) || case kind when 'std' then jsonb_build_object('days', jsonb_build_array(public.sg_today() + 14)) else '{}' end,
         jsonb_build_object('name', b, 'phone', '+6125550' || ph) || case kind when 'std' then jsonb_build_object('days', jsonb_build_array(public.sg_today() + 15)) else '{}' end))
      || case kind when 'std' then jsonb_build_object('foc_quantity', 2, 'foc_reason', 'GL567 guests of the house') else '{}' end),
    jsonb_build_object('business_date', public.sg_today(), 'manual_discount', 0, 'request_id', gen_random_uuid())) $$;
create function gl567.serve(w text, n int, i int, again boolean default false) returns void language plpgsql as $$
declare a text := 'Till ' || n || ' Ann ' || i; b text := 'Till ' || n || ' Bob ' || i; ph int := 3000 + n * 400 + i; inv uuid; l jsonb; begin
  if w = 'free' then perform gl567.sale('std', a, b, ph); return; end if;
  if w = 'vip' then perform gl567.sale('vip', b, a, ph); return; end if;
  select g.invoice_id into inv from public.event_guests g where g.event_id = gl567.x('web')::uuid and g.name = a and g.upgrade_of is not null;
  if w = 'cancel' then perform public.cancel_invoice_recorded(inv, 'GL567', gen_random_uuid()); return; end if;
  select jsonb_build_object('kind', 'event_ticket', 'invoice_item_id', it.id, 'unit_price', it.unit_price, 'event_ticket_option_id', it.event_ticket_option_id, 'event_days', to_jsonb(it.event_days), 'quantity', it.quantity,
      'attendees', (select jsonb_agg(jsonb_build_object('guest_id', g.id, 'name', g.name, 'phone', g.phone, 'customer_id', g.customer_id) order by g.line_position) from public.event_guests g where g.invoice_item_id = it.id))
    into l from public.invoice_items it where it.invoice_id = inv;
  perform public.correct_invoice(inv, jsonb_build_array(l), jsonb_build_object('notes', 'GL567 ' || i), 'GL567', gen_random_uuid());
exception when others then
  if again then raise; end if; insert into gl567.slow values (0, w || ': ' || sqlerrm, 0); perform gl567.serve(w, n, i, true); end $$;
create procedure gl567.till(n int) language plpgsql as $$ declare t timestamptz; i int := 0; w text; begin
  while not exists (select 1 from gl567.gate where gate.n = 1) loop
    i := i + 1;
    foreach w in array array['free', 'vip', 'correct', 'cancel'] loop
      perform set_config('request.jwt.claim.sub', gl567.x('door'), true), set_config('request.jwt.claim.role', 'authenticated', true);
      t := clock_timestamp();
      perform gl567.serve(w, till.n, i);
      insert into gl567.slow values (20 + till.n, w, extract(epoch from clock_timestamp() - t) * 1000);
      commit;
      perform pg_sleep(0.05);
    end loop;
  end loop; end $$;
create procedure gl567.visitor(n int) language plpgsql as $$ declare t timestamptz; i int := 0; w text; a jsonb; tok text; one text; begin
  while not exists (select 1 from gl567.gate where gate.n = 1) loop
    i := i + 1; one := gl567.bid('VIP', visitor.n, i);
    foreach w in array array['event_info', 'register', 'person', 'checkout', 'instead', 'back', 'vip_paid', 'vip_transfer', 'person'] loop
      t := clock_timestamp();
      case w when 'event_info' then a := gl567.web(w, '{}');
             when 'register' then a := gl567.form('V' || visitor.n || 'x' || i, '+6125550' || lpad((6000 + visitor.n * 1000 + i)::text, 4, '0'), gl567.bid('REG', visitor.n, i)); tok := a->'people'->0->>'upgrade_token';
             when 'person' then a := gl567.web(w, jsonb_build_object('upgrade_token', tok));
             when 'checkout' then a := gl567.checkout(one, false, tok);
             when 'instead' then a := gl567.checkout(gl567.bid('VIP', visitor.n + 10, i), true, tok);
             when 'back' then a := gl567.checkout(one, false, tok);
             when 'vip_paid' then a := gl567.fee(one, tok, visitor.n || '/' || i);
             else a := gl567.transfer(gl567.bid('VIP', visitor.n + 30, i), tok); end case;
      insert into gl567.slow values (10 + visitor.n, w, extract(epoch from clock_timestamp() - t) * 1000); insert into gl567.said values (visitor.n, i, w, a);
      commit;
      perform pg_sleep(0.02);
    end loop;
  end loop; end $$;
SQL
BEFORE=$(print_all)
same() { [ "$(print_all)" = "$BEFORE" ] && echo "as before" || echo "CHANGED"; }
now() { q "select clock_timestamp()"; }
slowest() { q "select coalesce(round(max(ms))::text, 'none') from gl567.slow where at between '$1' and '$2'::timestamptz + interval '3 seconds'"; }

# L1: what it refuses
R=$(psql -X -q -v ON_ERROR_STOP=1 -f "$FILE" 2>&1 | grep -m1 ERROR | sed -e 's/^.*ERROR: *//' || true)
check "$R $(same)" "567: run it in one transaction (begin; this file; commit;). Nothing was changed. as before" "L1 not in one transaction: refused"
check "$(in_one "$FILE" "alter function public.event_vip_held(uuid, uuid) rename to event_vip_held_x;") $(same)" "567: 566 is not in. Nothing was changed. as before" "L1 without 566: refused"
for f in 'event_vip_from_foc(uuid)' 'event_upgrade_problem(uuid,uuid)'; do
  check "$(in_one "$FILE" "alter function public.$f rename to gl567_other;") $(same)" "567: public.$f is not the one this was tested with. Nothing was changed. as before" "L1 ${f%%(*} not as tested: refused"
done

# 2 doors open, 2 tills and 2 visitors on the website, through all that follows
PIDS=''; for n in 1 2; do for who in door visitor till; do psql -X -q -v ON_ERROR_STOP=1 -c "call gl567.$who($n)" >"$T/$who.$n" 2>&1 & PIDS="$PIDS $!"; done; done
sleep 2; BASE=$(q "select round(max(ms)) from gl567.slow")
hold() { ( printf "begin;\n%s\nselect pg_sleep(1.6);\nrollback;\n" "$1" | psql -X -q -At >/dev/null 2>&1 ) & HOLD=$!; sleep 0.4; }
# in one transaction, and again while it gives up: at most 10 times, as the release does
put_in() { TRIES=0; A=$(now); while :; do TRIES=$((TRIES + 1)); R=$(in_one "$1"); [ "$R" != "canceling statement due to lock timeout" ] || [ $TRIES -ge 10 ] && break; sleep 0.3; done; B=$(now)
  TOOK=$(q "select round(extract(epoch from '$B'::timestamptz - '$A'::timestamptz) * 1000)"); }

# L2: somebody else changing one of its functions
hold "do \$\$ begin execute pg_get_functiondef('public.event_vip_from_foc(uuid)'::regprocedure); end \$\$;"
A=$(now); R=$(in_one "$FILE"); B=$(now)
check "$R $(same)" "canceling statement due to lock timeout as before" "L2 one of its functions being changed by somebody else: 567 gives up, with nothing changed"
D=$(q "select count(*) from gl567.slow where at between '$A' and '$B'"); M=$(slowest "$A" "$B")
check "$([ "$D" -gt 5 ] && [ "$M" -lt 1500 ] && echo yes || echo no)" "yes" "L2 the doors, the tills and the website carried on meanwhile ($D steps, the slowest $M ms)"

# L3: put in, begun while that is still going on
put_in "$FILE"; wait $HOLD || true; sleep 1; M=$(slowest "$A" "$B")
check "$R" "in" "L3 put in with 2 doors, 2 tills and 2 visitors who never pause (tries: $TRIES; $TOOK ms in all with starting psql)"
check "$([ "$M" -lt 2000 ] && echo yes || echo no), $(q "select count(*) from gl567.slow where n = 0") failed" "yes, 0 failed" "L3 and nobody waited for it: the slowest step was $M ms (before: $BASE ms), and no request had to be asked again"
IN=$(print_all)
check "$(in_one "$FILE") $([ "$(print_all)" = "$IN" ] && echo kept)" "567: it is in already. Nothing was changed. kept" "L1 a second time: refused"
R=$(in_one "$HERE/scripts/events/undo-566.sql"); check "$R $([ "$(print_all)" = "$IN" ] && echo kept)" "undo-566: 567 is in, and goes out first (undo-567.sql). Nothing was changed. kept" "L1 undo-566 while 567 is in: refused"

# L4: taken out, and put in again
check "$(psql -X -q -v ON_ERROR_STOP=1 -f "$UNDO" 2>&1 | grep -m1 ERROR | sed -e 's/^.*ERROR: *//' || true)" "undo-567: run it in one transaction (begin; this file; commit;). Nothing was changed." "L4 the undo outside one transaction: refused"
put_in "$UNDO"; check "$R, $(same)" "in, as before" "L4 the undo takes all of 567 out: every function, right, trigger, policy, table and column is as it was (tries: $TRIES; $TOOK ms)"
sleep 1; M=$(slowest "$A" "$B"); check "$([ "$M" -lt 2000 ] && echo yes || echo no)" "yes" "L4 and nobody waited: the slowest step around it was $M ms"
check "$(in_one "$UNDO")" "undo-567: 567 is not in. Nothing was changed." "L4 a second time: refused"
put_in "$FILE"; check "$R $([ "$(print_all)" = "$IN" ] && echo 'as the first time')" "in as the first time" "L4 and it can be put in again (tries: $TRIES)"
sleep 2; q "insert into gl567.gate values (1)"; for p in $PIDS; do wait "$p" || true; done
check "$(cat "$T"/door.* "$T"/visitor.* "$T"/till.* | grep -c ERROR || true) errors, $(q "select count(*) filter (where n = 0) || ' asked again, ' || count(distinct n) filter (where n > 0) || ' at work, ' || (count(*) > 200) from gl567.slow")" "0 errors, 0 asked again, 6 at work, true" \
  "L3, L4 $(q "select count(*) from gl567.slow") steps at the doors, at the tills and on the website in all, and none failed"
check "$(q "select count(*) filter (where v->>'status' is distinct from case what when 'register' then 'registered' when 'vip_paid' then 'invoiced' when 'vip_transfer' then 'recorded' else 'ok' end) || ' other answers, ' || (count(*) filter (where what = 'vip_transfer') > 15) from gl567.said")" "0 other answers, true" \
  "L3, L4 every answer is one the website expects, before, during and after"
W=$(q "select count(*) from gl567.slow where what = 'cancel'")
check "$([ "$W" -gt 10 ] && echo yes || echo "only $W"), $(q "select count(*) filter (where ok) - count(*) || ' wrong, ' || (count(*) = 2 * (select count(*) from gl567.slow where what = 'free')) from (
    select case count(v.id) filter (where v.invoice_id is not null) when 0 then f.status = 'registered'
                when 1 then f.status = 'registered' and max(v.status::text) = 'cancelled' and max(v.cancelled_reason) = 'Invoice cancelled or refunded' else false end
           or (count(v.id) = 1 and max(v.status::text) = 'registered' and f.cancelled_reason like 'Upgraded to VIP%') as ok
      from public.event_guests f left join public.event_guests v on v.upgrade_of = f.id where f.event_id = gl567.x('web')::uuid and f.name like 'Till %' and f.upgrade_of is null group by f.id) z")" "yes, 0 wrong, true" \
  "L3, L4 $(q "select count(*) from gl567.slow where what = 'free'") couples let in free at the tills, made VIP and back again: everyone is on the list once, by the ticket that stands"
q "select 'asked again: ' || what || ' (' || at::time(3) || ')' from gl567.slow where n = 0 order by at"; cat "$T"/door.* "$T"/visitor.* "$T"/till.* | grep -A3 ERROR || true
[ "$FAILED" = 0 ] && echo "ALL PASSED" || { echo "FAILED"; exit 1; }
