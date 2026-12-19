#!/bin/sh
# 560 put in, and taken out again, while guests are being checked in at another seminar: no check-in fails or waits.
#   L1 put in with 6 door devices checking in, undoing and writing staff notes without a pause, and a desk adding walk-ins
#   L2 someone holding event_guests (a change not yet saved): 560 gives up in a second with nothing changed, and the
#      doors carry on meanwhile
#   L3 run outside one transaction, run twice, or with the January seminar not as expected: refused, nothing changed
#   L4 the undo: refused while an event has a limit, and then, told to, everything is back as it was, and no request of
#      the doors was ended by it
# DISPOSABLE COPY ONLY, without 560 and with the January seminar's twin (website code JANUARY-JAN27): this COMMITS
# invented rows. The connection comes from the usual PG* variables.
#   PGDATABASE=m560_live sh scripts/events/tests/vip-limit-go-live-560.sh
set -eu
HERE=$(cd "$(dirname "$0")/../../.." && pwd); FILE="$HERE/supabase/560_an_event_can_have_a_vip_limit.sql"; UNDO="$HERE/scripts/events/undo-560.sql"
q() { psql -X -q -At -v ON_ERROR_STOP=1 -c "$1"; }
[ "$(q "select current_database() <> 'postgres' and to_regclass('public.event_vip_limits') is null and exists (select 1 from public.event_web_settings where code = 'JANUARY-JAN27')")" = t ] || { echo "FAIL: use a copy without 560, with the January twin"; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FAILED=0
check() { if [ "$1" = "$2" ]; then echo "PASS  $3"; else echo "FAIL  $3: expected '$2', got '$1'"; FAILED=1; fi; }
# every function, right, policy, trigger, table and column of the app, in one line
print_all() { q "select md5(string_agg(x, '|' order by x collate \"C\")) from (
  select 'f' || p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, '') as x from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
  union all select 't' || c.relname || c.relkind::text || c.relrowsecurity::text || coalesce(c.relacl::text, '') from pg_class c where c.relnamespace = 'public'::regnamespace
  union all select 'a' || a.attrelid::regclass::text || a.attname || a.atttypid::regtype::text || a.attnotnull::text from pg_attribute a join pg_class c on c.oid = a.attrelid where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and a.attnum > 0 and not a.attisdropped
  union all select 'g' || pg_get_triggerdef(g.oid) from pg_trigger g join pg_class c on c.oid = g.tgrelid where c.relnamespace = 'public'::regnamespace and not g.tgisinternal
  union all select 'p' || pol.polname || pol.polrelid::regclass::text from pg_policy pol) s"; }
in_one() { printf 'begin;\n%s\n' "${2:-}" | cat - "$1" > "$T/run.sql"; echo 'commit;' >> "$T/run.sql"; psql -X -q -v ON_ERROR_STOP=1 -f "$T/run.sql" >"$T/run.out" 2>&1 && echo in || grep -m1 'ERROR' "$T/run.out" | sed -e 's/^.*ERROR: *//'; }

psql -X -q -v ON_ERROR_STOP=1 >/dev/null <<'SQL'
create schema gl560;
create table gl560.fx(k text primary key, v text); create table gl560.slow(n int, what text, ms numeric, at timestamptz default clock_timestamp());
create table gl560.gate(n int primary key);
do $$ declare u uuid := gen_random_uuid(); st uuid; e uuid; i int; begin
  insert into auth.users(id, email) values (u, 'gl560@example.invalid');
  insert into public.profiles(id, full_name, email, role, is_active) values (u, 'GL560 Door', 'gl560@example.invalid', 'owner', true);
  perform set_config('request.jwt.claim.sub', u::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  insert into public.stores(name, code, country_code) values ('GL560 Hall', 'GL560H', 'SG') returning id into st;
  e := public.event_save(jsonb_build_object('name', 'GL560 Seminar today', 'days', jsonb_build_array(jsonb_build_object('day', public.sg_today()), jsonb_build_object('day', public.sg_today() + 1)),
    'store_ids', jsonb_build_array(st), 'options', jsonb_build_array(jsonb_build_object('name', '2 Day', 'days_count', 2, 'price', 94))));
  insert into gl560.fx values ('door', u::text), ('ev', e::text);
  for i in 1 .. 61 loop perform public.event_save_guest(jsonb_build_object('event_id', e, 'name', 'GL560 Guest ' || i, 'days', jsonb_build_array(public.sg_today(), public.sg_today() + 1))); end loop;
end $$;
-- One door device: the list, a check-in with a code, a staff note, an undo; each its own transaction, timed, until told to stop.
create procedure gl560.door(n int) language plpgsql as $$ declare g uuid; t timestamptz; i int := 0; w text; begin
  while not exists (select 1 from gl560.gate where gate.n = 1) loop
    i := i + 1;
    select x.id into g from public.event_guests x where x.name = 'GL560 Guest ' || (door.n - 1) * 10 + 1 + (i % 10);
    foreach w in array array['list', 'in', 'note', 'undo'] loop
      perform set_config('request.jwt.claim.sub', (select v from gl560.fx where k = 'door'), true), set_config('request.jwt.claim.role', 'authenticated', true);
      t := clock_timestamp();
      case w when 'list' then perform public.event_guest_list((select v::uuid from gl560.fx where k = 'ev'));
             when 'in' then perform public.event_check_in(p_guest_id => g, p_day => public.sg_today(), p_attended => true, p_code => 'C' || i);
             when 'note' then perform public.event_staff_note_save(g, public.sg_today(), 'note ' || i, coalesce((select s.version from public.event_guest_staff_notes s where s.guest_id = g and s.day = public.sg_today()), 0));
             else perform public.event_check_in(p_guest_id => g, p_day => public.sg_today(), p_attended => false); end case;
      insert into gl560.slow values (door.n, w, extract(epoch from clock_timestamp() - t) * 1000);
      commit;
    end loop;
  end loop; end $$;
-- The desk: a walk-in guest added about 5 times a second (a new row in event_guests).
create procedure gl560.desk() language plpgsql as $$ declare t timestamptz; i int := 0; begin
  while not exists (select 1 from gl560.gate where gate.n = 1) loop
    i := i + 1;
    perform set_config('request.jwt.claim.sub', (select v from gl560.fx where k = 'door'), true), set_config('request.jwt.claim.role', 'authenticated', true);
    t := clock_timestamp();
    perform public.event_save_guest(jsonb_build_object('event_id', (select v from gl560.fx where k = 'ev'), 'name', 'GL560 Walk-in ' || i, 'days', jsonb_build_array(public.sg_today())));
    insert into gl560.slow values (7, 'walk-in', extract(epoch from clock_timestamp() - t) * 1000);
    commit;
    perform pg_sleep(0.15);
  end loop; end $$;
SQL

BEFORE=$(print_all)
same() { [ "$(print_all)" = "$BEFORE" ] && echo "as before" || echo "CHANGED"; }
now() { q "select clock_timestamp()"; }
slowest() { q "select coalesce(round(max(ms))::text, 'none') from gl560.slow where $3 and at between '$1' and '$2'::timestamptz + interval '3 seconds'"; }
DOOR="what <> 'walk-in'"; DESK="what = 'walk-in'"

# L3: what it refuses
R=$(psql -X -q -v ON_ERROR_STOP=1 -f "$FILE" 2>&1 | grep -m1 ERROR | sed -e 's/^.*ERROR: *//' || true)
check "$R $(same)" "560: run it in one transaction (begin; this file; commit;). Nothing was changed. as before" "L3 not in one transaction: refused"
q "insert into public.event_ticket_options (event_id, name, days_count, price, is_active, sort_order) select event_id, 'Standard, paid', 3, 30, true, 9 from public.event_web_settings where code = 'JANUARY-JAN27'"
check "$(in_one "$FILE") $(same)" "560: the January seminar sells something else than its 3-day VIP ticket, and every ticket counts as VIP. Nothing was changed. as before" "L3 the January seminar selling another paid ticket: refused"
q "delete from public.event_ticket_options where name = 'Standard, paid'"
q "do \$\$ declare s public.event_web_settings%rowtype; c uuid; v uuid; begin select * into s from public.event_web_settings where code = 'JANUARY-JAN27';
  perform set_config('request.jwt.claim.sub', s.acting_profile_id::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  insert into public.customers(full_name, phone) values ('GL560 Buyer', '+61255509901') returning id into c;
  v := public.create_invoice_with_details(s.store_id, c, jsonb_build_array(jsonb_build_object('kind', 'event_ticket', 'event_ticket_option_id', s.vip_option_id, 'quantity', 11, 'event_days', '[\"2027-01-02\",\"2027-01-03\",\"2027-01-04\"]'::jsonb,
    'attendees', (select jsonb_agg(jsonb_build_object('name', 'GL560 Vip ' || n)) from generate_series(1, 11) n))), jsonb_build_object('business_date', public.sg_today(), 'manual_discount', 0, 'request_id', gen_random_uuid()));
  insert into gl560.fx values ('eleven', v::text), ('twinowner', s.acting_profile_id::text); end \$\$"
check "$(in_one "$FILE") $(same)" "560: the January seminar has 11 VIP people already, more than 10. Nothing was changed. as before" "L3 the January seminar with 11 VIP people: refused"
q "do \$\$ begin perform set_config('request.jwt.claim.sub', (select v from gl560.fx where k = 'twinowner'), true), set_config('request.jwt.claim.role', 'authenticated', true);
  perform public.delete_invoice((select v::uuid from gl560.fx where k = 'eleven'), 'go-live test'); end \$\$"

# 6 doors and a desk open, and stay open through all that follows
psql -X -q -v ON_ERROR_STOP=1 -c "call gl560.desk()" >"$T/door.7" 2>&1 & PIDS=$!; for n in 1 2 3 4 5 6; do psql -X -q -v ON_ERROR_STOP=1 -c "call gl560.door($n)" >"$T/door.$n" 2>&1 & PIDS="$PIDS $!"; done
sleep 2; A=$(now); BASE=$(q "select round(max(ms)) from gl560.slow where $DOOR")

# L2: someone holds event_guests
( printf "begin;\nupdate public.event_guests set notes = 'not saved yet' where name = 'GL560 Guest 61';\nselect pg_sleep(4);\nrollback;\n" | psql -X -q -At >/dev/null 2>&1 ) & HOLD=$!; sleep 0.5
A=$(now); R=$(in_one "$FILE"); B=$(now)
check "$R $(same)" "canceling statement due to lock timeout as before" "L2 event_guests held by someone else: 560 gives up, with nothing changed"
D=$(q "select count(*) from gl560.slow where $DOOR and at between '$A' and '$B'"); M=$(slowest "$A" "$B" "$DOOR"); K=$(slowest "$A" "$B" "$DESK")
check "$([ "$D" -gt 40 ] && [ "$M" -lt 750 ] && echo yes || echo no)" "yes" "L2 the doors carried on meanwhile ($D steps while it waited, the slowest $M ms)"
check "$([ "$K" -lt 2500 ] && echo yes || echo no)" "yes" "L2 a walk-in guest waited $K ms at most"
wait $HOLD || true

# L1: put in
A=$(now); R=$(in_one "$FILE"); B=$(now); sleep 1; M=$(slowest "$A" "$B" "$DOOR"); K=$(slowest "$A" "$B" "$DESK"); TOOK=$(q "select round(extract(epoch from '$B'::timestamptz - '$A'::timestamptz) * 1000)")
check "$R, $(q "select people_limit from public.event_vip_limits")" "in, 10" "L1 put in with 6 doors open (in $TOOK ms, with starting psql)"
check "$([ "$M" -lt 750 ] && echo yes || echo no)" "yes" "L1 and no door waited: the slowest step was $M ms (before: $BASE ms)"
check "$([ "$K" -lt 2000 ] && echo yes || echo no)" "yes" "L1 a walk-in guest waited $K ms at most"
check "$(in_one "$FILE")" "560: it is in already. Nothing was changed." "L3 a second time: refused"

# L4: taken out
check "$(in_one "$UNDO"), $(q "select count(*) from public.event_vip_limits") limit" "undo-560: an event has a VIP limit, and this ends it. Nothing was changed., 1 limit" "L4 the undo is refused while an event has a limit"
A=$(now); TRIES=0; R=''; while [ "$R" != in ] && [ $TRIES -lt 20 ]; do TRIES=$((TRIES + 1)); R=$(in_one "$UNDO" "select set_config('energia.undo560_drop_limits', 'on', true);"); done; B=$(now)
check "$R, $(same)" "in, as before" "L4 told to, it takes all of 560 out: every function, right, trigger, policy, table and column is as it was"
sleep 1; M=$(slowest "$A" "$B" true); check "$([ "$M" -lt 2500 ] && echo yes || echo no)" "yes" "L4 (asked $TRIES time(s), the doors never pausing) the slowest step around it was $M ms"
q "insert into gl560.gate values (1)"; for p in $PIDS; do wait "$p" || true; done
check "$(cat "$T"/door.* | grep -c ERROR || true) errors, $(q "select count(distinct n) || ' doors, ' || (count(*) > 1000) from gl560.slow")" "0 errors, 7 doors, true" "L1 $(q "select count(*) from gl560.slow") steps at the doors and the desk in all, and none failed"
check "$(in_one "$FILE"), $(q "select people_limit from public.event_vip_limits")" "in, 10" "L4 and it can be put in again"
[ "$FAILED" = 0 ] && echo "ALL PASSED" || { echo "FAILED"; exit 1; }
