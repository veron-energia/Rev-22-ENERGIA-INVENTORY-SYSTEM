#!/bin/sh
# 565 put in, and taken out again, while guests are checked in at one seminar and people sign up and pay the entry fee on the
# website of another, as they do today: nothing fails, nobody waits, and every answer is one the website knows.
#   L1 refused, with nothing changed: outside one transaction, without 564, a function it changes or relies on not
#      production's, and a second time; undo-564 while 565 is in
#   L2 somebody else is changing one of its functions at that moment: it gives up in a second; a payment not yet saved holds
#      the orders: it goes in all the same (it waits for no table)
#   L3 put in with 2 door devices and 2 visitors who never pause: signing up, a checkout, another one that replaces it, back to
#      the first, paying. A checkout replaced before 565 cannot be told from one staff closed, so going back to that one starts a
#      new order: once per visitor at the most
#   L4 the undo, at any time: everything is back as it was, and it can be put in again
# DISPOSABLE COPY ONLY, with 564 and without 565: this COMMITS invented rows (phones are ACMA's fictional +61 2 5550 ones).
# The connection comes from the usual PG* variables.
#   PGDATABASE=m564_live sh scripts/events/tests/taken-off-and-own-link-go-live-565.sh
set -eu
HERE=$(cd "$(dirname "$0")/../../.." && pwd); FILE="$HERE/supabase/565_taken_off_waits_for_staff_and_a_link_tells_only_its_own.sql"; UNDO="$HERE/scripts/events/undo-565.sql"
q() { psql -X -q -At -v ON_ERROR_STOP=1 -c "$1"; }
[ "$(q "select current_database() <> 'postgres' and to_regprocedure('public.event_web_takes_entry(uuid)') is not null and pg_get_functiondef('public.event_web_person_view(uuid)'::regprocedure) not like '%other\\_record%'")" = t ] || { echo "FAIL: use a copy with 564 and without 565"; exit 1; }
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
create schema gl565;
-- Two invoices of one instant ask for the same number, and the second is asked again: not what is tested here.
create sequence public.gl565_numbers start 500000;
create or replace function public.next_invoice_no() returns text language sql security definer set search_path to 'public', 'pg_temp' as
$$ select 'INV-' || to_char(now(), 'YYYY') || '-' || nextval('public.gl565_numbers') $$;
create table gl565.fx(k text primary key, v text); create table gl565.slow(n int, what text, ms numeric, at timestamptz default clock_timestamp());
create table gl565.gate(n int primary key); create table gl565.said(n int, i int, what text, v jsonb);
create function gl565.x(text) returns text language sql stable as $$ select v from gl565.fx where k = $1 $$;
-- The limit on a website's requests (120 in 10 minutes) is not what is tested here: on this copy none of them count.
alter table public.event_web_requests alter column received_at set default now() - interval '11 minutes';
do $$ declare u uuid := gen_random_uuid(); st uuid; e uuid; i int; x uuid; pm uuid[] := '{}'; n text; src uuid; v1 uuid; r jsonb; begin
  insert into auth.users(id, email) values (u, 'gl565@example.invalid');
  insert into public.profiles(id, full_name, email, role, is_active) values (u, 'GL565 Door', 'gl565@example.invalid', 'owner', true);
  perform set_config('request.jwt.claim.sub', u::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  insert into public.stores(name, code, country_code) values ('GL565 Hall', 'GL565H', 'SG') returning id into st;
  e := public.event_save(jsonb_build_object('name', 'GL565 Seminar today', 'days', jsonb_build_array(jsonb_build_object('day', public.sg_today()), jsonb_build_object('day', public.sg_today() + 1)),
    'store_ids', jsonb_build_array(st), 'options', jsonb_build_array(jsonb_build_object('name', '2 Day', 'days_count', 2, 'price', 94))));
  insert into gl565.fx values ('door', u::text), ('ev', e::text), ('store', st::text);
  for i in 1 .. 21 loop perform public.event_save_guest(jsonb_build_object('event_id', e, 'name', 'GL565 Guest ' || i, 'days', jsonb_build_array(public.sg_today(), public.sg_today() + 1))); end loop;
  -- The other seminar and its website, as the January one is today: entry S$10 and VIP, paid online.
  foreach n in array array['HitPay (online)', 'PayNow', 'Bank Transfer'] loop
    x := null; select id into x from public.payment_methods where lower(btrim(name)) = lower(n) and deleted_at is null order by created_at limit 1;
    if x is null then insert into public.payment_methods(name, is_active) values (n, true) returning id into x; else update public.payment_methods set is_active = true where id = x; end if;
    pm := pm || x;
  end loop;
  insert into public.customer_source_options(label, is_active, requires_details, sort_order) values ('GL565 site', true, true, 9999) returning id into src;
  insert into public.vouchers(name, code, voucher_kind, qty_type, selling_price, is_active) values ('GL565 3-in-1', 'GL565V', 'normal', 'unlimited', 216, true) returning id into v1;
  insert into public.voucher_store_prices(voucher_id, store_id, selling_price, available_at_store) values (v1, st, 216, true);
  e := public.event_save(jsonb_build_object('name', 'GL565 Seminar soon', 'days', jsonb_build_array(jsonb_build_object('day', public.sg_today() + 14), jsonb_build_object('day', public.sg_today() + 15)),
    'store_ids', jsonb_build_array(st), 'options', jsonb_build_array(jsonb_build_object('name', '2 Days', 'days_count', 2, 'price', 94))));
  insert into gl565.fx values ('web', e::text), ('vip', (select id::text from public.event_ticket_options where event_id = e));
  perform public.event_web_settings_save(e, jsonb_build_object('code', 'GL565-SITE', 'mode', 'live', 'venue', null, 'store_id', st, 'acting_profile_id', u, 'vip_option_id', gl565.x('vip'),
    'vip_voucher_ids', jsonb_build_array(v1), 'gift_product_ids', '[]'::jsonb, 'hitpay_payment_method_id', pm[1], 'paynow_payment_method_id', pm[2], 'bank_payment_method_id', pm[3], 'source_option_id', src,
    'source_details', 'GL565', 'sync_url', null));
  perform public.event_vip_limit_save(e, 1000);
  perform public.event_entry_save(e, true, 10, true);
  r := public.event_web_key_create(e, 'live', 'GL565'); insert into gl565.fx values ('hash', encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
end $$;
-- One door device: the list, a check-in with a code, a staff note, an undo; each its own transaction, timed, until told to
-- stop. What fails is pressed once more, as staff do, and counted.
create function gl565.press(w text, g uuid, i int, again boolean default false) returns void language plpgsql as $$ begin
  case w when 'list' then perform public.event_guest_list((select v::uuid from gl565.fx where k = 'ev'));
         when 'in' then perform public.event_check_in(p_guest_id => g, p_day => public.sg_today(), p_attended => true, p_code => 'C' || i);
         when 'note' then perform public.event_staff_note_save(g, public.sg_today(), 'note ' || i, coalesce((select s.version from public.event_guest_staff_notes s where s.guest_id = g and s.day = public.sg_today()), 0));
         else perform public.event_check_in(p_guest_id => g, p_day => public.sg_today(), p_attended => false); end case;
exception when others then
  if again then raise; end if; insert into gl565.slow values (0, sqlerrm, 0); perform gl565.press(w, g, i, true); end $$;
create procedure gl565.door(n int) language plpgsql as $$ declare g uuid; t timestamptz; i int := 0; w text; begin
  while not exists (select 1 from gl565.gate where gate.n = 1) loop
    i := i + 1;
    select x.id into g from public.event_guests x where x.name = 'GL565 Guest ' || (door.n - 1) * 10 + 1 + (i % 10);
    foreach w in array array['list', 'in', 'note', 'undo'] loop
      perform set_config('request.jwt.claim.sub', (select v from gl565.fx where k = 'door'), true), set_config('request.jwt.claim.role', 'authenticated', true);
      t := clock_timestamp();
      perform gl565.press(w, g, i);
      insert into gl565.slow values (door.n, w, extract(epoch from clock_timestamp() - t) * 1000);
      commit;
      perform pg_sleep(0.02);
    end loop;
  end loop; end $$;
-- One visitor after another, on the website as it is live now: the page, signing up, their own page, a checkout of the entry
-- fee, one for VIP instead (it replaces the first), back to the first, HitPay's message; each its own transaction, timed, until
-- told to stop. A request that fails is asked once more, as the website does, and counted.
create function gl565.web(typ text, body jsonb, again boolean default false) returns jsonb language plpgsql as $$ begin
  return public.event_web_call(gl565.x('hash'), case when typ in ('event_info', 'person', 'sync') then null else gen_random_uuid() end, typ, jsonb_build_object('type', typ, 'event', 'GL565-SITE') || body);
exception when others then
  if again then raise; end if; insert into gl565.slow values (0, sqlerrm, 0); return gl565.web(typ, body, true); end $$;
create function gl565.bid(p text, n int, i int) returns text language sql as $$ select p || '-' || to_char(public.sg_today(), 'YYYYMMDD') || '-' || upper(substr(md5(p || n || '/' || i), 1, 8)) $$;
create function gl565.uid(s text) returns text language sql as
$$ select substr(md5(s), 1, 8) || '-' || substr(md5(s), 9, 4) || '-4' || substr(md5(s), 14, 3) || '-a' || substr(md5(s), 18, 3) || '-' || substr(md5(s), 21, 12) $$;
create function gl565.form(who text, ph text, id text) returns jsonb language sql as $$
  select gl565.web('register', jsonb_build_object('registration', jsonb_build_object('registration_id', id, 'submitted_at', now(), 'referral_code', null, 'entry_price_cents', 1000, 'people',
    jsonb_build_array(jsonb_build_object('position', 1, 'first_name', who, 'last_name', 'Visitor', 'phone', ph, 'email', lower(who) || '@example.com', 'days', jsonb_build_array(public.sg_today() + 14), 'vip', false))))) $$;
create function gl565.checkout(id text, vip boolean, tok text) returns jsonb language sql as $$
  select gl565.web('vip_checkout', jsonb_build_object('order', jsonb_build_object('order_id', id, 'upgrade_tokens', case when vip then jsonb_build_array(tok) else '[]' end, 'entry_tokens', case when vip then '[]' else jsonb_build_array(tok) end,
    'payer', jsonb_build_object('name', 'Payer', 'email', 'gl565@example.com', 'phone', null), 'livemode', true, 'checkout_opened_at', now()))) $$;
create procedure gl565.visitor(n int) language plpgsql as $$ declare t timestamptz; i int := 0; w text; a jsonb; tok text; one text; gone boolean; begin
  while not exists (select 1 from gl565.gate where gate.n = 1) loop
    i := i + 1; one := gl565.bid('VIP', visitor.n, i);
    foreach w in array array['event_info', 'register', 'person', 'checkout', 'instead', 'back', 'vip_paid', 'person'] loop
      t := clock_timestamp();
      case w when 'event_info' then a := gl565.web(w, '{}');
             when 'register' then a := gl565.form('V' || visitor.n || 'x' || i, '+6125550' || lpad((6000 + visitor.n * 1000 + i)::text, 4, '0'), gl565.bid('REG', visitor.n, i)); tok := a->'people'->0->>'upgrade_token';
             when 'person' then a := gl565.web(w, jsonb_build_object('upgrade_token', tok));
             when 'checkout' then a := gl565.checkout(one, false, tok);
             when 'instead' then a := gl565.checkout(gl565.bid('VIP', visitor.n + 10, i), true, tok);
             when 'back' then a := gl565.checkout(one, false, tok); gone := a->>'reason' is not distinct from 'id_reused';
             else if gone then one := gl565.bid('VIP', visitor.n + 20, i); perform gl565.checkout(one, false, tok); end if;
                  a := gl565.web(w, jsonb_build_object('payment', jsonb_build_object('order_id', one, 'provider', 'hitpay', 'upgrade_tokens', '[]'::jsonb, 'entry_tokens', jsonb_build_array(tok), 'payment_request_id', gl565.uid('r' || visitor.n || '/' || i),
                    'payment_id', gl565.uid('p' || visitor.n || '/' || i), 'amount_cents', 1000, 'currency', 'SGD', 'livemode', true, 'paid_at', now(), 'payer', jsonb_build_object('name', 'Payer', 'email', 'gl565@example.com', 'phone', null)))); end case;
      insert into gl565.slow values (10 + visitor.n, w, extract(epoch from clock_timestamp() - t) * 1000); insert into gl565.said values (visitor.n, i, w, a);
      commit;
      perform pg_sleep(0.02);
    end loop;
  end loop; end $$;
SQL
BEFORE=$(print_all)
same() { [ "$(print_all)" = "$BEFORE" ] && echo "as before" || echo "CHANGED"; }
now() { q "select clock_timestamp()"; }
slowest() { q "select coalesce(round(max(ms))::text, 'none') from gl565.slow where at between '$1' and '$2'::timestamptz + interval '3 seconds'"; }

# L1: what it refuses
R=$(psql -X -q -v ON_ERROR_STOP=1 -f "$FILE" 2>&1 | grep -m1 ERROR | sed -e 's/^.*ERROR: *//' || true)
check "$R $(same)" "565: run it in one transaction (begin; this file; commit;). Nothing was changed. as before" "L1 not in one transaction: refused"
check "$(in_one "$FILE" "alter function public.event_web_person_entry(uuid) rename to event_web_person_entry_x;") $(same)" "565: 564 is not in. Nothing was changed. as before" "L1 without 564: refused"
for f in 'event_web_replace_checkouts(uuid[],uuid[],text)' 'event_web_place(uuid)'; do
  check "$(in_one "$FILE" "alter function public.$f rename to gl565_other;") $(same)" "565: public.$f is not the one this was tested with. Nothing was changed. as before" "L1 ${f%%(*} not as tested: refused"
done

# 2 doors open and 2 visitors on the website, through all that follows
PIDS=''; for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -c "call gl565.door($n)" >"$T/door.$n" 2>&1 & PIDS="$PIDS $!"; psql -X -q -v ON_ERROR_STOP=1 -c "call gl565.visitor($n)" >"$T/web.$n" 2>&1 & PIDS="$PIDS $!"; done
sleep 2; BASE=$(q "select round(max(ms)) from gl565.slow")
hold() { ( printf "begin;\n%s\nselect pg_sleep(2.5);\nrollback;\n" "$1" | psql -X -q -At >/dev/null 2>&1 ) & HOLD=$!; sleep 0.4; }

# L2: somebody else changing one of its functions; and a payment not yet saved
hold "do \$\$ begin execute pg_get_functiondef('public.event_web_person_view(uuid)'::regprocedure); end \$\$;"
A=$(now); R=$(in_one "$FILE"); B=$(now)
check "$R $(same)" "canceling statement due to lock timeout as before" "L2 one of its functions being changed by somebody else: 565 gives up, with nothing changed"
D=$(q "select count(*) from gl565.slow where at between '$A' and '$B'"); M=$(slowest "$A" "$B")
check "$([ "$D" -gt 5 ] && [ "$M" -lt 1500 ] && echo yes || echo no)" "yes" "L2 the doors and the website carried on meanwhile ($D steps while it waited, the slowest $M ms)"
wait $HOLD || true
put_in() { A=$(now); R=$(in_one "$1"); B=$(now); TOOK=$(q "select round(extract(epoch from '$B'::timestamptz - '$A'::timestamptz) * 1000)"); }
hold "select 1 from public.event_vip_orders where event_id = gl565.x('web')::uuid and status = 'invoiced' limit 1 for update;"

# L3: put in
put_in "$FILE"; wait $HOLD || true; sleep 1; M=$(slowest "$A" "$B")
check "$R" "in" "L3 put in at the first try with 2 doors and 2 visitors who never pause, and a payment not saved yet ($TOOK ms with starting psql)"
check "$([ "$M" -lt 2000 ] && echo yes || echo no), $(q "select count(*) from gl565.slow where n = 0") failed" "yes, 0 failed" "L3 and nobody waited for it: the slowest step was $M ms (before: $BASE ms), and no request had to be asked again"
IN=$(print_all)
check "$(in_one "$FILE") $([ "$(print_all)" = "$IN" ] && echo kept)" "565: it is in already. Nothing was changed. kept" "L1 a second time: refused"
R=$(in_one "$HERE/scripts/events/undo-564.sql"); check "$(echo "$R" | grep -c '^undo-564: .*Nothing was changed.$') $([ "$(print_all)" = "$IN" ] && echo kept)" "1 kept" "L1 undo-564 while 565 is in: refused ($R)"

# L4: taken out, and put in again
check "$(psql -X -q -v ON_ERROR_STOP=1 -f "$UNDO" 2>&1 | grep -m1 ERROR | sed -e 's/^.*ERROR: *//' || true)" "undo-565: run it in one transaction (begin; this file; commit;). Nothing was changed." "L4 the undo outside one transaction: refused"
put_in "$UNDO"; check "$R, $(same)" "in, as before" "L4 the undo takes all of 565 out: every function, right, trigger, policy, table and column is as it was ($TOOK ms)"
sleep 1; M=$(slowest "$A" "$B"); check "$([ "$M" -lt 2000 ] && echo yes || echo no)" "yes" "L4 and nobody waited: the slowest step around it was $M ms"
check "$(in_one "$UNDO")" "undo-565: 565 is not in. Nothing was changed." "L4 a second time: refused"
put_in "$FILE"; check "$R $([ "$(print_all)" = "$IN" ] && echo 'as the first time')" "in as the first time" "L4 and it can be put in again"
sleep 2; q "insert into gl565.gate values (1)"; for p in $PIDS; do wait "$p" || true; done
check "$(cat "$T"/door.* "$T"/web.* | grep -c ERROR || true) errors, $(q "select count(*) filter (where n = 0) || ' asked again, ' || count(distinct n) filter (where n > 0) || ' at work, ' || (count(*) > 200) from gl565.slow")" "0 errors, 0 asked again, 4 at work, true" \
  "L3, L4 $(q "select count(*) from gl565.slow") steps at the doors and on the website in all, and none failed"
check "$(q "select count(*) filter (where v->>'status' is distinct from case what when 'register' then 'registered' when 'vip_paid' then 'invoiced' else 'ok' end and v->>'reason' is distinct from 'id_reused') || ' other answers, '
    || (count(*) filter (where v->>'reason' = 'id_reused' and what = 'back') <= 4 and count(*) filter (where v->>'reason' = 'id_reused' and what <> 'back') = 0) || ', ' || (count(*) filter (where what = 'vip_paid') > 20) from gl565.said")" "0 other answers, true, true" \
  "L3, L4 every answer is one the website expects, before, during and after; $(q "select count(*) from gl565.said where v->>'reason' = 'id_reused'") time(s) a visitor went back to a checkout replaced a moment before the change, and a new one was started"
check "$(q "select (count(*) = (select count(*) from gl565.said where what = 'vip_paid') and bool_and(i.status = 'paid' and i.total_amount = 10 and g.status = 'registered')) || ', ' || (select count(*) from public.event_vip_orders o where o.event_id = gl565.x('web')::uuid and o.status not in ('invoiced', 'dismissed', 'pending'))
    from public.event_vip_orders o join public.event_vip_order_people op on op.order_ref = o.id join public.invoices i on i.id = op.invoice_id join public.event_registration_people p on p.id = op.person_id join public.event_guests g on g.id = p.free_guest_id
   where o.event_id = gl565.x('web')::uuid and o.status = 'invoiced'")" "true, 0" "L3, L4 everyone who paid S\$10 ($(q "select count(*) from gl565.said where what = 'vip_paid'") visitors) has one paid invoice and is on the list, and nothing waits for staff"
q "select 'asked again: ' || what || ' (' || at::time(3) || ')' from gl565.slow where n = 0 order by at"; cat "$T"/door.* "$T"/web.* | grep -A3 ERROR || true
[ "$FAILED" = 0 ] && echo "ALL PASSED" || { echo "FAILED"; exit 1; }
