#!/bin/sh
# 564 put in, and taken out again, while guests are checked in at one seminar and people sign up and pay for VIP on the
# website of another, as it does today: at the go-live nothing fails and nobody waits; at the undo a request that has begun
# and still names a column that goes can fail once, and is asked again.
#   L1 refused, with nothing changed: outside one transaction, without 561, a function it changes not production's; and a
#      second time
#   L2 a payment not yet saved holds the orders: it gives up in a second, and the doors and the website carry on meanwhile
#   L3 put in with 2 door devices and 2 visitors who never pause; what the website sells in that moment is what it asked
#   L4 the undo: refused while a website takes the fee, while somebody has signed up and not paid, once a website sold a
#      Standard ticket; before that, everything is back as it was
# DISPOSABLE COPY ONLY, with 561 and without 564: this COMMITS invented rows (phones are ACMA's fictional +61 2 5550 ones).
# The connection comes from the usual PG* variables.
#   PGDATABASE=m561_live sh scripts/events/tests/free-or-paid-entry-go-live-564.sh
set -eu
HERE=$(cd "$(dirname "$0")/../../.." && pwd); FILE="$HERE/supabase/564_free_or_paid_entry_and_the_website_takes_it.sql"; UNDO="$HERE/scripts/events/undo-564.sql"
q() { psql -X -q -At -v ON_ERROR_STOP=1 -c "$1"; }
[ "$(q "select current_database() <> 'postgres' and to_regclass('public.event_paid_entry') is not null and to_regprocedure('public.event_web_takes_entry(uuid)') is null")" = t ] || { echo "FAIL: use a copy with 561 and without 564"; exit 1; }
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
create schema gl564;
-- Two invoices of one instant ask for the same number, and the second is asked again: not what is tested here.
create sequence public.gl564_numbers start 500000;
create or replace function public.next_invoice_no() returns text language sql security definer set search_path to 'public', 'pg_temp' as
$$ select 'INV-' || to_char(now(), 'YYYY') || '-' || nextval('public.gl564_numbers') $$;
create table gl564.fx(k text primary key, v text); create table gl564.slow(n int, what text, ms numeric, at timestamptz default clock_timestamp());
create table gl564.gate(n int primary key); create table gl564.said(n int, i int, what text, v jsonb);
create function gl564.x(text) returns text language sql stable as $$ select v from gl564.fx where k = $1 $$;
-- The limit on a website's requests (120 in 10 minutes) is not what is tested here: on this copy none of them count.
alter table public.event_web_requests alter column received_at set default now() - interval '11 minutes';
do $$ declare u uuid := gen_random_uuid(); st uuid; e uuid; i int; x uuid; pm uuid[] := '{}'; n text; src uuid; v1 uuid; r jsonb; begin
  insert into auth.users(id, email) values (u, 'gl564@example.invalid');
  insert into public.profiles(id, full_name, email, role, is_active) values (u, 'GL564 Door', 'gl564@example.invalid', 'owner', true);
  perform set_config('request.jwt.claim.sub', u::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  insert into public.stores(name, code, country_code) values ('GL564 Hall', 'GL564H', 'SG') returning id into st;
  e := public.event_save(jsonb_build_object('name', 'GL564 Seminar today', 'days', jsonb_build_array(jsonb_build_object('day', public.sg_today()), jsonb_build_object('day', public.sg_today() + 1)),
    'store_ids', jsonb_build_array(st), 'options', jsonb_build_array(jsonb_build_object('name', '2 Day', 'days_count', 2, 'price', 94))));
  insert into gl564.fx values ('door', u::text), ('ev', e::text), ('store', st::text);
  for i in 1 .. 21 loop perform public.event_save_guest(jsonb_build_object('event_id', e, 'name', 'GL564 Guest ' || i, 'days', jsonb_build_array(public.sg_today(), public.sg_today() + 1))); end loop;
  -- The other seminar and its website, as the January one is today: free entry, VIP online.
  foreach n in array array['HitPay (online)', 'PayNow', 'Bank Transfer'] loop
    x := null; select id into x from public.payment_methods where lower(btrim(name)) = lower(n) and deleted_at is null order by created_at limit 1;
    if x is null then insert into public.payment_methods(name, is_active) values (n, true) returning id into x; else update public.payment_methods set is_active = true where id = x; end if;
    pm := pm || x;
  end loop;
  insert into public.customer_source_options(label, is_active, requires_details, sort_order) values ('GL564 site', true, true, 9999) returning id into src;
  insert into public.vouchers(name, code, voucher_kind, qty_type, selling_price, is_active) values ('GL564 3-in-1', 'GL564V', 'normal', 'unlimited', 216, true) returning id into v1;
  insert into public.voucher_store_prices(voucher_id, store_id, selling_price, available_at_store) values (v1, st, 216, true);
  e := public.event_save(jsonb_build_object('name', 'GL564 Seminar soon', 'days', jsonb_build_array(jsonb_build_object('day', public.sg_today() + 14), jsonb_build_object('day', public.sg_today() + 15)),
    'store_ids', jsonb_build_array(st), 'options', jsonb_build_array(jsonb_build_object('name', '2 Days', 'days_count', 2, 'price', 94))));
  insert into gl564.fx values ('web', e::text), ('vip', (select id::text from public.event_ticket_options where event_id = e));
  perform public.event_web_settings_save(e, jsonb_build_object('code', 'GL564-SITE', 'mode', 'live', 'venue', null, 'store_id', st, 'acting_profile_id', u, 'vip_option_id', gl564.x('vip'),
    'vip_voucher_ids', jsonb_build_array(v1), 'gift_product_ids', '[]'::jsonb, 'hitpay_payment_method_id', pm[1], 'paynow_payment_method_id', pm[2], 'bank_payment_method_id', pm[3], 'source_option_id', src,
    'source_details', 'GL564', 'sync_url', null));
  perform public.event_vip_limit_save(e, 1000);
  r := public.event_web_key_create(e, 'live', 'GL564'); insert into gl564.fx values ('hash', encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
end $$;
-- One door device: the list, a check-in with a code, a staff note, an undo; each its own transaction, timed, until told to
-- stop. What fails is pressed once more, as staff do, and counted.
create function gl564.press(w text, g uuid, i int, again boolean default false) returns void language plpgsql as $$ begin
  case w when 'list' then perform public.event_guest_list((select v::uuid from gl564.fx where k = 'ev'));
         when 'in' then perform public.event_check_in(p_guest_id => g, p_day => public.sg_today(), p_attended => true, p_code => 'C' || i);
         when 'note' then perform public.event_staff_note_save(g, public.sg_today(), 'note ' || i, coalesce((select s.version from public.event_guest_staff_notes s where s.guest_id = g and s.day = public.sg_today()), 0));
         else perform public.event_check_in(p_guest_id => g, p_day => public.sg_today(), p_attended => false); end case;
exception when others then
  if again then raise; end if; insert into gl564.slow values (0, sqlerrm, 0); perform gl564.press(w, g, i, true); end $$;
create procedure gl564.door(n int) language plpgsql as $$ declare g uuid; t timestamptz; i int := 0; w text; begin
  while not exists (select 1 from gl564.gate where gate.n = 1) loop
    i := i + 1;
    select x.id into g from public.event_guests x where x.name = 'GL564 Guest ' || (door.n - 1) * 10 + 1 + (i % 10);
    foreach w in array array['list', 'in', 'note', 'undo'] loop
      perform set_config('request.jwt.claim.sub', (select v from gl564.fx where k = 'door'), true), set_config('request.jwt.claim.role', 'authenticated', true);
      t := clock_timestamp();
      perform gl564.press(w, g, i);
      insert into gl564.slow values (door.n, w, extract(epoch from clock_timestamp() - t) * 1000);
      commit;
      perform pg_sleep(0.02);
    end loop;
  end loop; end $$;
-- One visitor after another, on the website as it is live now (it knows nothing of an entry fee): the page, a free sign-up,
-- their own page, a VIP checkout, HitPay's message; each its own transaction, timed, until told to stop.
-- A request that fails is asked once more, as the website does, and counted.
create function gl564.web(typ text, body jsonb, again boolean default false) returns jsonb language plpgsql as $$ begin
  return public.event_web_call(gl564.x('hash'), case when typ in ('event_info', 'person', 'sync') then null else gen_random_uuid() end, typ, jsonb_build_object('type', typ, 'event', 'GL564-SITE') || body);
exception when others then
  if again then raise; end if; insert into gl564.slow values (0, sqlerrm, 0); return gl564.web(typ, body, true); end $$;
create function gl564.bid(p text, n int, i int) returns text language sql as $$ select p || '-' || to_char(public.sg_today(), 'YYYYMMDD') || '-' || upper(substr(md5(p || n || '/' || i), 1, 8)) $$;
create function gl564.uid(s text) returns text language sql as
$$ select substr(md5(s), 1, 8) || '-' || substr(md5(s), 9, 4) || '-4' || substr(md5(s), 14, 3) || '-a' || substr(md5(s), 18, 3) || '-' || substr(md5(s), 21, 12) $$;
create function gl564.form(who text, ph text, id text, more jsonb default '{}') returns jsonb language sql as $$
  select gl564.web('register', jsonb_build_object('registration', jsonb_build_object('registration_id', id, 'submitted_at', now(), 'referral_code', null, 'people',
    jsonb_build_array(jsonb_build_object('position', 1, 'first_name', who, 'last_name', 'Visitor', 'phone', ph, 'email', lower(who) || '@example.com', 'days', jsonb_build_array(public.sg_today() + 14), 'vip', true))) || more)) $$;
create procedure gl564.visitor(n int) language plpgsql as $$ declare t timestamptz; i int := 0; w text; a jsonb; tok text; begin
  while not exists (select 1 from gl564.gate where gate.n = 1) loop
    i := i + 1;
    foreach w in array array['event_info', 'register', 'person', 'vip_checkout', 'vip_paid'] loop
      t := clock_timestamp();
      case w when 'event_info' then a := gl564.web(w, '{}');
             when 'register' then a := gl564.form('V' || visitor.n || 'x' || i, '+6125550' || lpad((6000 + visitor.n * 1000 + i)::text, 4, '0'), gl564.bid('REG', visitor.n, i)); tok := a->'people'->0->>'upgrade_token';
             when 'person' then a := gl564.web(w, jsonb_build_object('upgrade_token', tok));
             when 'vip_checkout' then a := gl564.web(w, jsonb_build_object('order', jsonb_build_object('order_id', gl564.bid('VIP', visitor.n, i), 'upgrade_tokens', jsonb_build_array(tok),
                    'payer', jsonb_build_object('name', 'Payer', 'email', 'gl564@example.com', 'phone', null), 'livemode', true, 'checkout_opened_at', now())));
             else a := gl564.web(w, jsonb_build_object('payment', jsonb_build_object('order_id', gl564.bid('VIP', visitor.n, i), 'provider', 'hitpay', 'upgrade_tokens', jsonb_build_array(tok), 'payment_request_id', gl564.uid('r' || visitor.n || '/' || i),
                    'payment_id', gl564.uid('p' || visitor.n || '/' || i), 'amount_cents', 9400, 'currency', 'SGD', 'livemode', true, 'paid_at', now(), 'payer', jsonb_build_object('name', 'Payer', 'email', 'gl564@example.com', 'phone', null)))); end case;
      insert into gl564.slow values (10 + visitor.n, w, extract(epoch from clock_timestamp() - t) * 1000); insert into gl564.said values (visitor.n, i, w, a);
      commit;
      perform pg_sleep(0.02);
    end loop;
  end loop; end $$;
SQL
BEFORE=$(print_all)
same() { [ "$(print_all)" = "$BEFORE" ] && echo "as before" || echo "CHANGED"; }
now() { q "select clock_timestamp()"; }
slowest() { q "select coalesce(round(max(ms))::text, 'none') from gl564.slow where at between '$1' and '$2'::timestamptz + interval '3 seconds'"; }

# L1: what it refuses
R=$(psql -X -q -v ON_ERROR_STOP=1 -f "$FILE" 2>&1 | grep -m1 ERROR | sed -e 's/^.*ERROR: *//' || true)
check "$R $(same)" "564: run it in one transaction (begin; this file; commit;). Nothing was changed. as before" "L1 not in one transaction: refused"
check "$(in_one "$FILE" "alter table public.event_paid_entry rename to event_paid_entry_x;") $(same)" "564: 561 is not in. Nothing was changed. as before" "L1 without 561: refused"
check "$(in_one "$FILE" "alter function public.event_web_order_answer(uuid) rename to event_web_order_answer_x;") $(same)" "564: public.event_web_order_answer(uuid) is not the one this was tested with. Nothing was changed. as before" "L1 a function it changes not as tested: refused"

# 2 doors open and 2 visitors on the website, through all that follows
PIDS=''; for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -c "call gl564.door($n)" >"$T/door.$n" 2>&1 & PIDS="$PIDS $!"; psql -X -q -v ON_ERROR_STOP=1 -c "call gl564.visitor($n)" >"$T/web.$n" 2>&1 & PIDS="$PIDS $!"; done
sleep 2; BASE=$(q "select round(max(ms)) from gl564.slow")

# L2: a payment not yet saved
( printf "begin;\nselect 1 from public.event_vip_orders where event_id = gl564.x('web')::uuid and status = 'invoiced' limit 1 for update;\nselect pg_sleep(3);\nrollback;\n" | psql -X -q -At >/dev/null 2>&1 ) & HOLD=$!; sleep 0.5
A=$(now); R=$(in_one "$FILE"); B=$(now)
check "$R $(same)" "canceling statement due to lock timeout as before" "L2 an order held by a payment not saved yet: 564 gives up, with nothing changed"
D=$(q "select count(*) from gl564.slow where at between '$A' and '$B'"); M=$(slowest "$A" "$B")
check "$([ "$D" -gt 10 ] && [ "$M" -lt 1500 ] && echo yes || echo no)" "yes" "L2 the doors and the website carried on meanwhile ($D steps while it waited, the slowest $M ms)"
wait $HOLD || true

# L3: put in
A=$(now); TRIES=0; R=''; while [ "$R" != in ] && [ $TRIES -lt 20 ]; do TRIES=$((TRIES + 1)); R=$(in_one "$FILE"); done; B=$(now); sleep 1; M=$(slowest "$A" "$B"); TOOK=$(q "select round(extract(epoch from '$B'::timestamptz - '$A'::timestamptz) * 1000)")
check "$R, $(q "select count(*) || ' with paid entry on the website, ' || (select count(*) from public.event_vip_order_people where ticket <> 'vip' or amount_cents is null and exists (select 1 from public.event_vip_orders o where o.id = order_ref and o.created_at > '$B')) || ' orders changed' from public.event_paid_entry where website")" \
  "in, 0 with paid entry on the website, 0 orders changed" "L3 put in with 2 doors and 2 visitors who never pause (asked $TRIES time(s), $TOOK ms with starting psql)"
check "$([ "$M" -lt 2000 ] && echo yes || echo no), $(q "select count(*) from gl564.slow where n = 0") failed" "yes, 0 failed" "L3 and nobody waited: the slowest step was $M ms (before: $BASE ms), and no request had to be asked again"
check "$(in_one "$FILE")" "564: it is in already. Nothing was changed." "L1 a second time: refused"

# L4: taken out
check "$(psql -X -q -v ON_ERROR_STOP=1 -f "$UNDO" 2>&1 | grep -m1 ERROR | sed -e 's/^.*ERROR: *//' || true)" "undo-564: run it in one transaction (begin; this file; commit;). Nothing was changed." "L4 the undo outside one transaction: refused"
A=$(now); TRIES=0; R=''; while [ "$R" != in ] && [ $TRIES -lt 20 ]; do TRIES=$((TRIES + 1)); R=$(in_one "$UNDO"); done; B=$(now)
check "$R, $(same)" "in, as before" "L4 the undo takes all of 564 out: every function, right, trigger, policy, table, column and ticket is as it was"
sleep 1; M=$(slowest "$A" "$B"); check "$([ "$M" -lt 2500 ] && [ "$(q "select count(*) <= 4 and coalesce(bool_and(what ~ '^column .* does not exist$'), true) from gl564.slow where n = 0")" = t ] && echo yes || echo no)" "yes" "L4 (asked $TRIES time(s), nobody pausing) the slowest step around it was $M ms; $(q "select count(*) from gl564.slow where n = 0") request(s) of that very moment had to be asked again"
q "insert into gl564.gate values (1)"; for p in $PIDS; do wait "$p" || true; done
check "$(cat "$T"/door.* "$T"/web.* | grep -c ERROR || true) errors, $(q "select count(distinct n) || ' at work, ' || (count(*) > 200) from gl564.slow where n > 0")" "0 errors, 4 at work, true" "L3 $(q "select count(*) from gl564.slow") steps at the doors and on the website in all, and none failed"
check "$(q "select count(*) filter (where v->>'status' is distinct from case what when 'register' then 'registered' when 'vip_paid' then 'invoiced' else 'ok' end) || ' other answers, ' || (count(*) filter (where what = 'vip_paid') > 20) || ', ' ||
    (select bool_and(i.status = 'paid' and i.total_amount = 94) and count(*) = (select count(*) from gl564.said where what = 'vip_paid') from public.event_vip_orders o join public.event_vip_order_people op on op.order_ref = o.id join public.invoices i on i.id = op.invoice_id where o.event_id = gl564.x('web')::uuid and o.status = 'invoiced') from gl564.said")" \
  "0 other answers, true, true" "L3 the website as it is today got every answer it expects, before, during and after: $(q "select count(*) from gl564.said where what = 'vip_paid'") visitors signed up free and paid S\$94 for VIP"
check "$(in_one "$FILE")" "in" "L4 and it can be put in again"
# one after the other: the fee on; signed up and not paid; paid
set_entry() { q "do \$\$ begin perform set_config('request.jwt.claim.sub', gl564.x('door'), true), set_config('request.jwt.claim.role', 'authenticated', true); perform public.event_entry_save(gl564.x('web')::uuid, true, 10, $1); end \$\$"; }
undo() { IN=$(print_all); R=$(in_one "$UNDO"); echo "$R $([ "$(print_all)" = "$IN" ] && echo kept)"; }
set_entry true; check "$(undo)" "undo-564: a website takes the entry fee. Untick it on the event's page first. Nothing was changed. kept" "L4 while a website takes the fee, the undo is refused"
q "insert into gl564.fx select 'late', gl564.form('Late', '+61255509901', gl564.bid('REG', 9, 1), '{\"entry_price_cents\": 1000}')->'people'->0->>'upgrade_token'"; set_entry false
check "$(undo)" "undo-564: somebody signed up on a website and has not paid the entry fee: they are on no guest list. Nothing was changed. kept" "L4 with somebody signed up and not paid, refused"
set_entry true; check "$(q "select gl564.web('vip_paid', jsonb_build_object('payment', jsonb_build_object('order_id', gl564.bid('VIP', 9, 1), 'provider', 'hitpay', 'upgrade_tokens', '[]'::jsonb, 'entry_tokens', jsonb_build_array(gl564.x('late')), 'payment_request_id', gl564.uid('late'),
    'payment_id', gl564.uid('late2'), 'amount_cents', 1000, 'currency', 'SGD', 'livemode', true, 'paid_at', now(), 'payer', jsonb_build_object('name', 'Payer', 'email', 'gl564@example.com', 'phone', null))))->>'status'")" "invoiced" "L4 they pay S\$10"; set_entry false
check "$(undo)" "undo-564: a website sold a Standard ticket or a VIP upgrade. Untick \"the website takes this payment\" instead. Nothing was changed. kept" "L4 once a website has sold a Standard ticket, the undo is refused"
# what was asked again, and what a door or a visitor stopped on, in the database's words
q "select 'asked again: ' || what || ' (' || at::time(3) || ')' from gl564.slow where n = 0 order by at"; cat "$T"/door.* "$T"/web.* | grep -A3 ERROR || true
[ "$FAILED" = 0 ] && echo "ALL PASSED" || { echo "FAILED"; exit 1; }
