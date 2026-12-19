#!/bin/sh
# A VIP ticket moved to another seminar (../move-vip-to-another-seminar.sql) at the moment the door checks that guest in:
# the guest is in and stays, or is moved and the door is told so. Never both, nobody's answer lost, no deadlock.
# DISPOSABLE COPY ONLY, with 560 in and none of the rehearsal's people yet: this COMMITS them (invented) and leaves them.
# The connection comes from the usual PG* variables.
#   PGDATABASE=m560_mvrace sh scripts/events/tests/move-vip-race.sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; FAILED=0
q() { psql -X -q -At -v ON_ERROR_STOP=1 -c "$1"; }
check() { if [ "$1" = "$2" ]; then echo "PASS  $3"; else echo "FAIL  $3: expected '$2', got '$1'"; FAILED=1; fi; }
psql -X -q -v throwaway=1 -v only_fixture=1 -f "$HERE/move-vip-to-another-seminar.sql" >"$T/fixture" 2>&1 || { echo "FAIL  the people could not be made"; tail -3 "$T/fixture"; exit 1; }
STAFF=$(q "select id from public.profiles where full_name = 'MV staff'"); OWNER=$(q "select id from public.profiles where full_name = 'MV owner'")
CODE=$(q "select s.code from public.event_web_settings s join public.events e on e.id = s.event_id where e.name like 'MV January %'")
guest() { G=$(q "select g.id from public.event_guests g join public.events e on e.id = g.event_id where g.name = '$1' and g.source = 'ticket' and e.name like 'MV Christmas %'"); }
door() { # door <in: true or false> <before> <held open for>
  printf "select pg_sleep(%s) \\\\g /dev/null\nbegin;\nselect set_config('request.jwt.claim.sub', '%s', true), set_config('request.jwt.claim.role', 'authenticated', true) \\\\g /dev/null\nset local role authenticated;\nselect 'IN' from public.event_check_in(p_guest_id => '%s', p_day => public.sg_today(), p_attended => %s);\nselect pg_sleep(%s) \\\\g /dev/null\ncommit;\n" "$2" "$STAFF" "$G" "$1" "$3" \
    | psql -X -q -At -v ON_ERROR_STOP=1 2>&1 | sed -e 's/^ERROR: *//' -e 's/ for [0-9][0-9] [A-Z].*$/ for that day/' | head -1; }
move() { # move <function call> <before> <held open for>
  { printf "select pg_sleep(%s) \\\\g /dev/null\nbegin;\nset local lock_timeout = '5s';\n" "$2"; cat "$HERE/../move-vip-to-another-seminar.sql"; printf "select 'MOVED' from %s;\nselect pg_sleep(%s) \\\\g /dev/null\ncommit;\n" "$1" "$3"; } \
    | psql -X -q -At -v ON_ERROR_STOP=1 2>&1 | grep -v '^CONTEXT' | sed -e 's/^ERROR: *//' | head -1; }
there() { move "pg_temp.vip_move('$G', '$CODE', '$OWNER', 'race: January instead')" "$1" "$2"; }
back() { move "pg_temp.vip_move_back('$G', '$OWNER', 'race: back')" 0 0; }
where() { q "select split_part(e.name, ' ', 2) || case when exists (select 1 from public.event_guest_days d where d.guest_id = g.id and d.attended_at is not null) then ', in' else ', not in' end from public.event_guests g join public.events e on e.id = g.event_id where g.id = '$G'"; }

for NAME in 'Petra Counter' 'Vera Online'; do
  guest "$NAME"
  door true 0 0.8 >"$T/door" & P=$!; there 0.25 0 >"$T/move"; wait $P
  check "$(cat "$T/door") / $(cat "$T/move") / $(where)" "IN / Not moved: the guest has checked in at the first seminar. Nothing was changed. / Christmas, in" "$NAME: checked in a moment before: in, and not moved"
  check "$(door false 0 0) / $(where)" "IN / Christmas, not in" "$NAME: the check-in undone"
  there 0 0.8 >"$T/move" & P=$!; door true 0.4 0 >"$T/door"; wait $P
  check "$(cat "$T/door") / $(cat "$T/move") / $(where)" "$NAME is not registered for that day / MOVED / January, not in" "$NAME: moved a moment before: the door waits, and is told so"
  check "$(back) / $(where)" "MOVED / Christmas, not in" "$NAME: moved back"
  I=0; M=0; N=0; while [ $N -lt 8 ]; do N=$((N + 1))
    door true 0.0$((N % 4 * 2)) 0.02 >"$T/door" & P=$!; there 0.00 0.02 >"$T/move"; wait $P
    case "$(cat "$T/door") / $(cat "$T/move") / $(where)" in
      "IN / Not moved: the guest has checked in at the first seminar. Nothing was changed. / Christmas, in") I=$((I + 1)); door false 0 0 >/dev/null ;;
      "$NAME is not registered for that day / MOVED / January, not in") M=$((M + 1)); back >/dev/null ;;
      *) check "$(cat "$T/door") / $(cat "$T/move") / $(where)" "one or the other" "$NAME: at the same moment (round $N)" ;; esac; done
  check "$((I + M)) of $N, $(where)" "$N of $N, Christmas, not in" "$NAME: at the same moment, $N times: in $I times, moved $M times, never both"
done
[ "$FAILED" = 0 ] && echo "ALL PASSED" || { echo "FAILED"; exit 1; }
