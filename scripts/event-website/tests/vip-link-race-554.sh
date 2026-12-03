#!/bin/sh
# Twenty presses at once for one registered phone and email give exactly 3 emails (554; the owner,
# 3 Dec 2026: 3 tries an hour per phone and per email).
#
# Twenty connections call event_web_vip_link_request at the same moment with the right phone and
# email (each its own request id), each holding its transaction open for half a second. The
# function's per-event advisory lock makes each wait for the one before to commit, so exactly 3
# are queued (3 emails) and 17 refused (phone_limit). Without the lock all twenty would count 0
# earlier tries and all queue.
#
# DISPOSABLE COPY ONLY (a copy of production with 554 in): this COMMITS fictional rows (a login
# and profile vl554race-*@example.invalid, a store, a source option, a voucher, an event "VL554 Race
# ...", its website settings and key, one registration with the phone +61 491 570 696, and may
# activate the HitPay, PayNow and Bank Transfer payment methods) and leaves them; drop the copy after.
# The connection comes from the usual PG* variables.
#   PGDATABASE=m554_race sh scripts/event-website/tests/vip-link-race-554.sh
set -eu
q() { psql -X -q -At -v ON_ERROR_STOP=1 -c "$1"; }

if [ "$(q "select to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)') is not null")" != t ]; then
  echo "FAIL: 554 is not in on $PGDATABASE"; exit 1; fi
if [ "$(q "select count(*) from public.events where name like 'VL554 Race %'")" != 0 ]; then
  echo "FAIL: $PGDATABASE already has a VL554 Race event: use a fresh copy"; exit 1; fi

SFX=$(q "select upper(substr(md5(random()::text), 1, 6))")
PHONE='+61491570696'
EMAIL="vl554race-guest-$(echo "$SFX" | tr 'A-Z' 'a-z')@example.invalid"
q "do \$\$
declare u uuid := gen_random_uuid(); st uuid; ev uuid; r jsonb; k text; src uuid; v1 uuid; pm uuid[] := '{}'; x uuid; n text;
begin
  insert into auth.users(id, email) values (u, 'vl554race-owner-$SFX@example.invalid');
  insert into public.profiles(id, full_name, email, role, is_active) values (u, 'VL554 Race Owner $SFX', 'vl554race-owner-$SFX@example.invalid', 'owner', true);
  insert into public.app_settings(id) values (true) on conflict (id) do nothing;
  perform set_config('request.jwt.claim.sub', u::text, true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);
  insert into public.stores(name, code, country_code) values ('VL554 Race $SFX', 'VL554R$SFX', 'SG') returning id into st;
  foreach n in array array['HitPay (online)', 'PayNow', 'Bank Transfer'] loop
    x := null;
    select id into x from public.payment_methods where lower(btrim(name)) = lower(n) and deleted_at is null order by created_at limit 1;
    if x is null then insert into public.payment_methods(name, is_active) values (n, true) returning id into x;
    else update public.payment_methods set is_active = true where id = x; end if;
    pm := pm || x;
  end loop;
  insert into public.customer_source_options(label, is_active, requires_details, sort_order)
  values ('VL554 Race $SFX', true, true, 9999) returning id into src;
  insert into public.vouchers(name, code, voucher_kind, discount_amount, qty_type, selling_price, is_active)
  values ('VL554 Race Voucher $SFX', 'VL554RACE$SFX', 'fixed_discount', 94, 'unlimited', 94, true) returning id into v1;
  insert into public.voucher_store_prices(voucher_id, store_id, selling_price, available_at_store) values (v1, st, 94, true);
  ev := public.event_save(jsonb_build_object('name', 'VL554 Race $SFX', 'daily_start', '09:00', 'daily_end', '19:00',
    'days', jsonb_build_array(jsonb_build_object('day', public.sg_today() + 7)), 'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', 'VIP', 'days_count', 1, 'price', 94))));
  perform public.event_web_settings_save(ev, jsonb_build_object('code', 'VL554R-$SFX', 'mode', 'record_only', 'venue', null,
     'store_id', st, 'acting_profile_id', u, 'vip_option_id', (select id from public.event_ticket_options where event_id = ev),
     'vip_voucher_ids', jsonb_build_array(v1), 'gift_product_ids', '[]'::jsonb,
     'hitpay_payment_method_id', pm[1], 'paynow_payment_method_id', pm[2], 'bank_payment_method_id', pm[3],
     'source_option_id', src, 'source_details', 'VL554 race (website)', 'sync_url', 'https://race.example.com/api/app/sync'));
  r := public.event_web_key_create(ev, 'live', 'VL554 race');
  k := encode(extensions.digest(r->>'key', 'sha256'), 'hex');
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claim.role', 'service_role', true);
  r := public.event_web_call(k, gen_random_uuid(), 'register', jsonb_build_object('type', 'register', 'event', 'VL554R-$SFX',
    'registration', jsonb_build_object('registration_id', 'REG-' || to_char(public.sg_today(), 'YYYYMMDD') || '-$SFX' || '00',
      'submitted_at', now(), 'referral_code', null, 'people', jsonb_build_array(jsonb_build_object('position', 1,
      'first_name', 'Rae', 'last_name', 'Race', 'phone', '$PHONE', 'email', '$EMAIL',
      'days', jsonb_build_array(public.sg_today() + 7), 'vip', false)))));
  if r->>'status' is distinct from 'registered' then raise exception 'race fixture: the registration was not taken: %', r; end if;
end \$\$;"
HASH=$(q "select k.key_hash from public.event_web_keys k join public.events e on e.id = k.event_id where e.name = 'VL554 Race $SFX'")

press() {
  psql -X -q -At -v ON_ERROR_STOP=1 >/dev/null <<EOF
begin;
set local role service_role;
select public.event_web_vip_link_request('$HASH', gen_random_uuid(),
  jsonb_build_object('type', 'vip_link_request', 'event', 'VL554R-$SFX',
    'request', jsonb_build_object('phone', '$PHONE', 'email', '$EMAIL', 'submitted_at', now())));
select pg_sleep(0.5);
commit;
EOF
}
pids=''
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  press & pids="$pids $!"
done
for p in $pids; do wait "$p"; done

res=$(q "select count(*) filter (where q.outcome = 'queued') || ' ' || count(*) filter (where q.outcome = 'phone_limit') || ' ' || count(*)
           from public.event_vip_link_requests q join public.events e on e.id = q.event_id where e.name = 'VL554 Race $SFX'")
echo "queued, phone_limit, all: $res"
if [ "$res" = "3 17 20" ]; then
  echo "PASS  twenty presses at once for one phone and email: exactly 3 emails, 17 refused (phone_limit)"
else
  echo "FAIL  expected '3 17 20'"; exit 1
fi
