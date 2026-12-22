#!/bin/sh
# 561 put in, and taken out again, while guests are being checked in at another seminar: no check-in fails or waits.
#   L1 refused, with nothing changed: outside one transaction, a function it relies on not production's, the January
#      seminar not as expected; and a second time
#   L2 someone holding event_guests (a change not yet saved): it gives up in a second, and the doors carry on meanwhile
#   L3 put in with 4 door devices checking in, undoing and writing staff notes without a pause
#   L4 the undo: refused once a ticket is on an invoice, also a deleted one; before that, everything is back as it was
# DISPOSABLE COPY ONLY, with 560, without 561, and with the January seminar's twin (website code JANUARY-JAN27): this
# COMMITS invented rows. The connection comes from the usual PG* variables.
#   PGDATABASE=m560_live sh scripts/events/tests/standard-ticket-go-live-561.sh
set -eu
HERE=$(cd "$(dirname "$0")/../../.." && pwd); FILE="$HERE/supabase/561_a_paid_standard_ticket_and_its_vip_upgrade.sql"; UNDO="$HERE/scripts/events/undo-561.sql"
q() { psql -X -q -At -v ON_ERROR_STOP=1 -c "$1"; }
[ "$(q "select current_database() <> 'postgres' and to_regclass('public.event_vip_limits') is not null and to_regclass('public.event_paid_entry') is null and exists (select 1 from public.event_web_settings where code = 'JANUARY-JAN27')")" = t ] || { echo "FAIL: use a copy with 560, without 561, with the January twin"; exit 1; }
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
create schema gl561;
create table gl561.fx(k text primary key, v text); create table gl561.slow(n int, what text, ms numeric, at timestamptz default clock_timestamp());
create table gl561.gate(n int primary key);
do $$ declare u uuid := gen_random_uuid(); st uuid; e uuid; i int; begin
  insert into auth.users(id, email) values (u, 'gl561@example.invalid');
  insert into public.profiles(id, full_name, email, role, is_active) values (u, 'GL561 Door', 'gl561@example.invalid', 'owner', true);
  perform set_config('request.jwt.claim.sub', u::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  insert into public.stores(name, code, country_code) values ('GL561 Hall', 'GL561H', 'SG') returning id into st;
  e := public.event_save(jsonb_build_object('name', 'GL561 Seminar today', 'days', jsonb_build_array(jsonb_build_object('day', public.sg_today()), jsonb_build_object('day', public.sg_today() + 1)),
    'store_ids', jsonb_build_array(st), 'options', jsonb_build_array(jsonb_build_object('name', '2 Day', 'days_count', 2, 'price', 94))));
  insert into gl561.fx values ('door', u::text), ('ev', e::text);
  for i in 1 .. 41 loop perform public.event_save_guest(jsonb_build_object('event_id', e, 'name', 'GL561 Guest ' || i, 'days', jsonb_build_array(public.sg_today(), public.sg_today() + 1))); end loop;
end $$;
-- One door device: the list, a check-in with a code, a staff note, an undo; each its own transaction, timed, until told to stop.
create procedure gl561.door(n int) language plpgsql as $$ declare g uuid; t timestamptz; i int := 0; w text; begin
  while not exists (select 1 from gl561.gate where gate.n = 1) loop
    i := i + 1;
    select x.id into g from public.event_guests x where x.name = 'GL561 Guest ' || (door.n - 1) * 10 + 1 + (i % 10);
    foreach w in array array['list', 'in', 'note', 'undo'] loop
      perform set_config('request.jwt.claim.sub', (select v from gl561.fx where k = 'door'), true), set_config('request.jwt.claim.role', 'authenticated', true);
      t := clock_timestamp();
      case w when 'list' then perform public.event_guest_list((select v::uuid from gl561.fx where k = 'ev'));
             when 'in' then perform public.event_check_in(p_guest_id => g, p_day => public.sg_today(), p_attended => true, p_code => 'C' || i);
             when 'note' then perform public.event_staff_note_save(g, public.sg_today(), 'note ' || i, coalesce((select s.version from public.event_guest_staff_notes s where s.guest_id = g and s.day = public.sg_today()), 0));
             else perform public.event_check_in(p_guest_id => g, p_day => public.sg_today(), p_attended => false); end case;
      insert into gl561.slow values (door.n, w, extract(epoch from clock_timestamp() - t) * 1000);
      commit;
      perform pg_sleep(0.02);
    end loop;
  end loop; end $$;
SQL
BEFORE=$(print_all)
same() { [ "$(print_all)" = "$BEFORE" ] && echo "as before" || echo "CHANGED"; }
now() { q "select clock_timestamp()"; }
slowest() { q "select coalesce(round(max(ms))::text, 'none') from gl561.slow where at between '$1' and '$2'::timestamptz + interval '3 seconds'"; }

# L1: what it refuses
R=$(psql -X -q -v ON_ERROR_STOP=1 -f "$FILE" 2>&1 | grep -m1 ERROR | sed -e 's/^.*ERROR: *//' || true)
check "$R $(same)" "561: run it in one transaction (begin; this file; commit;). Nothing was changed. as before" "L1 not in one transaction: refused"
JAN="(select event_id from public.event_web_settings where code = 'JANUARY-JAN27')"
check "$(in_one "$FILE" "alter function public.event_ticket_line_refunded(uuid) rename to event_ticket_line_refunded_x;") $(same)" "561: public.event_ticket_line_refunded(uuid) is not the one this was tested with. Nothing was changed. as before" "L1 a function it relies on not as tested: refused"
check "$(in_one "$FILE" "update public.event_ticket_options set price = 90 where event_id = $JAN and is_active;") $(same)" "561: the January seminar's tickets are not as expected (a 3-day VIP ticket for S\$94, and none named Standard or VIP upgrade). Nothing was changed. as before" "L1 the VIP ticket at another price: refused"
check "$(in_one "$FILE" "insert into public.event_ticket_options (event_id, name, days_count, price, is_active, sort_order) select $JAN, 'standard ', 3, 30, true, 9;") $(same)" "561: the January seminar's tickets are not as expected (a 3-day VIP ticket for S\$94, and none named Standard or VIP upgrade). Nothing was changed. as before" "L1 a ticket named Standard there already: refused"
check "$(in_one "$FILE" "update public.event_days set day = day + 1 where event_id = $JAN and day = '2027-01-04';") $(same)" "561: the January seminar was not found as expected (0 found). Nothing was changed. as before" "L1 the January seminar on other days: refused"

# 4 doors open, and stay open through all that follows
PIDS=''; for n in 1 2 3 4; do psql -X -q -v ON_ERROR_STOP=1 -c "call gl561.door($n)" >"$T/door.$n" 2>&1 & PIDS="$PIDS $!"; done
sleep 2; BASE=$(q "select round(max(ms)) from gl561.slow")

# L2: someone holds event_guests
( printf "begin;\nupdate public.event_guests set notes = 'not saved yet' where name = 'GL561 Guest 41';\nselect pg_sleep(3);\nrollback;\n" | psql -X -q -At >/dev/null 2>&1 ) & HOLD=$!; sleep 0.5
A=$(now); R=$(in_one "$FILE"); B=$(now)
check "$R $(same)" "canceling statement due to lock timeout as before" "L2 event_guests held by someone else: 561 gives up, with nothing changed"
D=$(q "select count(*) from gl561.slow where at between '$A' and '$B'"); M=$(slowest "$A" "$B")
check "$([ "$D" -gt 20 ] && [ "$M" -lt 1500 ] && echo yes || echo no)" "yes" "L2 the doors carried on meanwhile ($D steps while it waited, the slowest $M ms)"
wait $HOLD || true

# L3: put in
A=$(now); R=$(in_one "$FILE"); B=$(now); sleep 1; M=$(slowest "$A" "$B"); TOOK=$(q "select round(extract(epoch from '$B'::timestamptz - '$A'::timestamptz) * 1000)")
check "$R, $(q "select string_agg(name || ' ' || price, ', ' order by sort_order) from public.event_ticket_options where event_id = $JAN and is_active")" "in, 3 Days 94.00, Standard 10.00, VIP upgrade 84.00" "L3 put in with 4 doors open (in $TOOK ms, with starting psql)"
check "$([ "$M" -lt 1000 ] && echo yes || echo no)" "yes" "L3 and no door waited: the slowest step was $M ms (before: $BASE ms)"
check "$(in_one "$FILE")" "561: it is in already. Nothing was changed." "L1 a second time: refused"

# L4: taken out
check "$(psql -X -q -v ON_ERROR_STOP=1 -f "$UNDO" 2>&1 | grep -m1 ERROR | sed -e 's/^.*ERROR: *//' || true)" "undo-561: run it in one transaction (begin; this file; commit;). Nothing was changed." "L4 the undo outside one transaction: refused"
A=$(now); TRIES=0; R=''; while [ "$R" != in ] && [ $TRIES -lt 20 ]; do TRIES=$((TRIES + 1)); R=$(in_one "$UNDO"); done; B=$(now)
check "$R, $(same)" "in, as before" "L4 the undo takes all of 561 out: every function, right, trigger, policy, table, column and ticket is as it was"
sleep 1; M=$(slowest "$A" "$B"); check "$([ "$M" -lt 2500 ] && echo yes || echo no)" "yes" "L4 (asked $TRIES time(s), the doors never pausing) the slowest step around it was $M ms"
check "$(in_one "$FILE"), $(q "select count(*) from public.event_paid_entry")" "in, 1" "L4 and it can be put in again"
q "do \$\$ declare s public.event_web_settings%rowtype; c uuid; v uuid; begin select * into s from public.event_web_settings where code = 'JANUARY-JAN27';
  perform set_config('request.jwt.claim.sub', s.acting_profile_id::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  insert into public.customers(full_name, phone) values ('GL561 Buyer', '+61255509901') returning id into c;
  v := public.create_invoice_with_details(s.store_id, c, jsonb_build_array(jsonb_build_object('kind', 'event_ticket', 'event_ticket_option_id', (select standard_option_id from public.event_paid_entry), 'quantity', 1, 'event_days', '[\"2027-01-02\",\"2027-01-03\",\"2027-01-04\"]'::jsonb,
    'attendees', jsonb_build_array(jsonb_build_object('name', 'GL561 Buyer', 'customer_id', c, 'days', '[\"2027-01-03\"]'::jsonb)))), jsonb_build_object('business_date', public.sg_today(), 'manual_discount', 0, 'request_id', gen_random_uuid()));
  insert into gl561.fx values ('sold', v::text), ('twinowner', s.acting_profile_id::text); end \$\$"
IN=$(print_all); check "$(in_one "$UNDO" | sed -e 's/INV-[0-9-]*/INV/') $([ "$(print_all)" = "$IN" ] && echo kept)" "undo-561: a Standard ticket or VIP upgrade is on an invoice (INV). Take both tickets off sale instead. Nothing was changed. kept" "L4 with a ticket sold, the undo is refused"
q "do \$\$ begin perform set_config('request.jwt.claim.sub', (select v from gl561.fx where k = 'twinowner'), true), set_config('request.jwt.claim.role', 'authenticated', true); perform public.delete_invoice((select v::uuid from gl561.fx where k = 'sold'), 'go-live test'); end \$\$"
check "$(in_one "$UNDO" | sed -e 's/INV-[0-9-]*/INV/' | cut -c1-66)" "undo-561: a Standard ticket or VIP upgrade is on an invoice (INV)." "L4 also once that invoice is deleted"
q "insert into gl561.gate values (1)"; for p in $PIDS; do wait "$p" || true; done
check "$(cat "$T"/door.* | grep -c ERROR || true) errors, $(q "select count(distinct n) || ' doors, ' || (count(*) > 200) from gl561.slow")" "0 errors, 4 doors, true" "L3 $(q "select count(*) from gl561.slow") steps at the doors in all, and none failed"
[ "$FAILED" = 0 ] && echo "ALL PASSED" || { echo "FAILED"; exit 1; }
