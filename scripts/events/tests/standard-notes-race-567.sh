#!/bin/sh
# People on one Standard line, some of them VIP by it, changed from both sides at the same moment (567): VIP sold to two of
# them, cancelled, reopened or corrected, while their Standard invoice is cancelled, corrected or its FOC taken off. One
# is answered after the other, with an answer staff can read, and never by a deadlock.
#
# Each race is two connections. The VIP side pauses between one person and the next (a trigger of this copy's own), so that
# the Standard side comes in between every time, and not only by luck. Last, all of it at random for some seconds.
#
# DISPOSABLE COPY ONLY, with 567 in: this COMMITS invented rows (a login, a store, an event "SN567 Race ...", a website,
# people on ACMA's fictional +61 2 5550 phones) and leaves them; drop the copy after. The connection comes from the usual PG*
# variables. As in standard-ticket-race-561.sh, invoice numbers come from a sequence on this copy.
#   PGDATABASE=m567_race sh scripts/events/tests/standard-notes-race-567.sh
set -eu
q() { psql -X -q -At -v ON_ERROR_STOP=1 -c "$1"; }
[ "$(q "select current_database() <> 'postgres' and to_regprocedure('public.event_hold_standard_tickets(uuid,uuid[])') is not null")" = t ] || { echo "FAIL: 567 is not in on this copy"; exit 1; }
[ "$(q "select count(*) from public.events where name like 'SN567 Race %'")" = 0 ] || { echo "FAIL: use a fresh copy"; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FAILED=0
check() { if [ "$1" = "$2" ]; then echo "PASS  $3"; else echo "FAIL  $3: expected '$2', got '$1'"; FAILED=1; fi; }

psql -X -q -v ON_ERROR_STOP=1 >/dev/null <<'SQL'
create schema sn567;
grant usage on schema sn567 to authenticated, service_role;
create table sn567.fx(k text primary key, v text);
create function sn567.x(text) returns text language sql stable security definer as $$ select v from sn567.fx where k = $1 $$;
create function sn567.ph(n int) returns text language sql as $$ select '+6125550' || lpad((2000 + n)::text, 4, '0') $$;
create function sn567.login() returns void language sql as $$ select set_config('request.jwt.claim.sub', sn567.x('owner'), true), set_config('request.jwt.claim.role', 'authenticated', true) $$;
-- A sale at the counter of one ticket ('std', 'up' or 'vip'; 'free' is a Standard ticket with FOC), as the invoice form makes it.
create function sn567.sell_line(opt text, nm text, n int, foc jsonb) returns uuid language sql as $$
  select public.create_invoice_with_details(sn567.x('store')::uuid, sn567.x('buyer')::uuid, jsonb_build_array(jsonb_build_object('kind', 'event_ticket', 'event_ticket_option_id', sn567.x(opt), 'quantity', 1,
      'event_days', sn567.x('days')::jsonb, 'attendees', jsonb_build_array(jsonb_build_object('name', nm, 'phone', sn567.ph(n)) || case when opt = 'std' then jsonb_build_object('days', sn567.x('days')::jsonb - 1) else '{}' end)) || foc),
    jsonb_build_object('business_date', public.sg_today(), 'manual_discount', 0, 'request_id', gen_random_uuid())) $$;
create function sn567.sell(kind text, nm text, n int) returns uuid language sql as $$
  select sn567.sell_line(case kind when 'free' then 'std' else kind end, nm, n, case kind when 'free' then '{"foc_quantity": 1, "foc_reason": "SN567 guest of the house"}'::jsonb else '{}' end) $$;
create function sn567.pay(inv uuid, req uuid default gen_random_uuid()) returns text language sql as $$
  select public.record_invoice_settlement(inv, jsonb_build_object('arrangements', '[]'::jsonb, 'receipts', jsonb_build_array(jsonb_build_object('key', 'line-0', 'payment_method_id', sn567.x('cash'),
    'amount', (select total_amount from public.invoices where id = inv), 'payment_date', public.sg_today()))), req)->>'status' $$;
-- Sold and paid, its invoice kept as tag.
create function sn567.have(tag text, opt text, nm text, n int) returns void language plpgsql security definer as $$
declare v uuid; begin perform sn567.login(); v := sn567.sell(opt, nm, n); if opt = 'free' then perform public.confirm_foc_invoice(v, null); else perform sn567.pay(v); end if;
  insert into sn567.fx values (tag, v::text); end $$;
create function sn567.bid(p text, tag text) returns text language sql security definer as $$ select p || '-' || to_char(public.sg_today(), 'YYYYMMDD') || '-' || upper(substr(md5(sn567.x('sfx') || p || tag), 1, 8)) $$;
create function sn567.web(typ text, body jsonb, req uuid default gen_random_uuid()) returns jsonb language sql security definer as $$
  select public.event_web_call(sn567.x('hash'), case when typ = 'event_info' then null else req end, typ, jsonb_build_object('type', typ, 'event', sn567.x('code')) || body) $$;
create function sn567.reg(who text, n int) returns text language plpgsql security definer as $$
declare v jsonb; begin
  v := sn567.web('register', jsonb_build_object('registration', jsonb_build_object('registration_id', sn567.bid('REG', who), 'submitted_at', now(), 'referral_code', null,
    'people', jsonb_build_array(jsonb_build_object('position', 1, 'first_name', who, 'last_name', 'Race', 'phone', sn567.ph(n), 'email', 'sn567r-' || lower(who) || '@example.com', 'days', jsonb_build_array(public.sg_today() + 14), 'vip', false)))));
  if v->'people'->0->>'upgrade_token' is not null then insert into sn567.fx values ('t:' || who, v->'people'->0->>'upgrade_token') on conflict do nothing; end if;
  return case when v->>'status' <> 'registered' then v::text when (v->'people'->0->>'already_registered')::boolean then 'already' else 'signed up' end;
end $$;
create function sn567.checkout(tag text, who text) returns jsonb language sql as $$
  select sn567.web('vip_checkout', jsonb_build_object('order', jsonb_build_object('order_id', sn567.bid('VIP', tag), 'upgrade_tokens', jsonb_build_array(sn567.x('t:' || who)),
    'payer', jsonb_build_object('name', 'Payer', 'email', 'sn567r@example.com', 'phone', null), 'livemode', true, 'checkout_opened_at', now()))) $$;
create function sn567.n() returns text language sql security definer as $$ select c.on_list || '/' || c.people || ' of ' || (select people_limit from public.event_vip_limits where event_id = sn567.x('ev')::uuid) from public.event_vip_count(sn567.x('ev')::uuid) c $$;
-- (The checkouts still open run out first: since 566 they hold their places on the website only, so that n places are n at
-- the counter too.)
create function sn567.room(n int) returns void language sql security definer as $$
  update public.event_vip_orders set expires_at = now() where status = 'pending' and expires_at > now() and event_id = sn567.x('ev')::uuid;
  update public.event_vip_limits set people_limit = (select people from public.event_vip_count(sn567.x('ev')::uuid)) + n where event_id = sn567.x('ev')::uuid $$;
-- Whether a VIP guest's ticket is the full S$94 one (an upgraded guest's record says VIP too; their invoice line says how).
create function sn567.full(gid uuid) returns boolean language sql security definer as $$
  select i.event_ticket_option_id::text = sn567.x('vip') from public.event_guests g join public.invoice_items i on i.id = g.invoice_item_id where g.id = gid $$;
-- How a person stands on the guest list: each of their entries that is on it.
create function sn567.who(pat text) returns text language sql security definer as $$
  select coalesce(string_agg(g.name || ' ' || case when g.source = 'free' then 'free' when g.ticket_option_id::text = sn567.x('std') then case when public.event_standard_foc(g.id) then 'Standard, FOC' else 'Standard' end when g.upgrade_of is not null and sn567.full(g.id) then 'VIP after a free ticket' when g.upgrade_of is not null then 'VIP by upgrade' else 'VIP' end, ', ' order by g.name, g.source, g.id), 'nobody')
    from public.event_guests g where g.event_id = sn567.x('ev')::uuid and g.status = 'registered' and g.name like pat $$;
-- What must never be: more VIP than the limit, one person with a Standard ticket or an upgrade and another ticket beside it
-- (two full-price VIP tickets for one person are possible, as before 561), an upgrade without its Standard ticket, or on
-- a free one, and the full price on top of a Standard ticket that was paid.
create function sn567.wrong() returns text language sql security definer as $$
  select nullif(concat_ws(', ', (select 'over the limit' from public.event_vip_limits l, public.event_vip_count(l.event_id) c where l.event_id = sn567.x('ev')::uuid and c.on_list > l.people_limit),
    (select 'twice: ' || min(g.name) from public.event_guests g where g.event_id = sn567.x('ev')::uuid and g.status = 'registered' group by lower(g.name), g.phone
      having count(*) > 1 and bool_or(g.ticket_option_id::text = sn567.x('std') or g.upgrade_of is not null) limit 1),
    (select 'an upgrade without its Standard ticket' from public.event_guests v join public.event_guests s on s.id = v.upgrade_of join public.invoices i on i.id = s.invoice_id
      where v.event_id = sn567.x('ev')::uuid and v.status = 'registered' and not sn567.full(v.id) and (s.status = 'registered' or s.cancelled_reason not like 'Upgraded to VIP%' or i.deleted_at is not null or i.status <> 'paid' or public.event_standard_foc(s.id)) limit 1),
    (select 'S$94 for someone who had paid S$10' from public.event_guests v where v.event_id = sn567.x('ev')::uuid and v.status = 'registered' and v.upgrade_of is not null and sn567.full(v.id) and not public.event_standard_foc(v.upgrade_of) limit 1)), '') $$;
do $$
declare s text := upper(substr(md5(random()::text), 1, 6)); u uuid := gen_random_uuid(); st uuid; x uuid; n text; pm uuid[] := '{}'; v1 uuid; src uuid; e uuid; r jsonb;
begin
  insert into sn567.fx values ('sfx', s), ('owner', u::text), ('code', 'SN567R-' || s), ('days', jsonb_build_array(public.sg_today() + 14, public.sg_today() + 15, public.sg_today() + 16)::text);
  insert into auth.users(id, email) values (u, 'sn567race-' || lower(s) || '@example.invalid');
  insert into public.profiles(id, full_name, email, role, is_active) values (u, 'SN567 Race Owner', 'sn567race-' || lower(s) || '@example.invalid', 'owner', true);
  insert into public.app_settings(id) values (true) on conflict (id) do nothing;
  perform set_config('request.jwt.claim.sub', u::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  insert into public.stores(name, code, country_code) values ('SN567 Race ' || s, 'SN567R' || s, 'SG') returning id into st;
  insert into public.payment_methods(name, is_active) values ('SN567 Race Cash ' || s, true) returning id into x; insert into sn567.fx values ('cash', x::text), ('store', st::text);
  foreach n in array array['HitPay (online)', 'PayNow', 'Bank Transfer'] loop
    x := null; select id into x from public.payment_methods where lower(btrim(name)) = lower(n) and deleted_at is null order by created_at limit 1;
    if x is null then insert into public.payment_methods(name, is_active) values (n, true) returning id into x; else update public.payment_methods set is_active = true where id = x; end if;
    pm := pm || x;
  end loop;
  insert into public.customer_source_options(label, is_active, requires_details, sort_order) values ('SN567 Race ' || s, true, true, 9999) returning id into src;
  insert into public.vouchers(name, code, voucher_kind, qty_type, selling_price, is_active) values ('SN567 Race 3-in-1 ' || s, 'SN567R' || s, 'normal', 'unlimited', 216, true) returning id into v1;
  insert into public.voucher_store_prices(voucher_id, store_id, selling_price, available_at_store) values (v1, st, 216, true);
  e := public.event_save(jsonb_build_object('name', 'SN567 Race ' || s, 'days', (select jsonb_agg(jsonb_build_object('day', d)) from jsonb_array_elements_text(sn567.x('days')::jsonb) d), 'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', '3 Days', 'days_count', 3, 'price', 94), jsonb_build_object('name', 'Standard', 'days_count', 3, 'price', 10), jsonb_build_object('name', 'VIP upgrade', 'days_count', 3, 'price', 84))));
  insert into sn567.fx values ('ev', e::text);
  insert into sn567.fx select case name when '3 Days' then 'vip' when 'Standard' then 'std' else 'up' end, id::text from public.event_ticket_options where event_id = e;
  perform public.event_web_settings_save(e, jsonb_build_object('code', 'SN567R-' || s, 'mode', 'live', 'venue', null, 'store_id', st, 'acting_profile_id', u, 'vip_option_id', sn567.x('vip'),
    'vip_voucher_ids', jsonb_build_array(v1), 'gift_product_ids', '[]'::jsonb, 'hitpay_payment_method_id', pm[1], 'paynow_payment_method_id', pm[2], 'bank_payment_method_id', pm[3], 'source_option_id', src,
    'source_details', 'SN567 race', 'sync_url', null));
  insert into public.event_paid_entry(event_id, standard_option_id, upgrade_option_id) values (e, sn567.x('std')::uuid, sn567.x('up')::uuid);
  r := public.event_web_key_create(e, 'live', 'SN567 race'); insert into sn567.fx values ('hash', encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
  perform public.event_vip_limit_save(e, 100);
  insert into public.customers(full_name, phone) values ('Race Buyer', sn567.ph(0)) returning id into x; insert into sn567.fx values ('buyer', x::text);
end $$;
-- A ticket line for several people, sold on one invoice; and the same people on the guest list, by name.
create function sn567.g(nm text) returns public.event_guests language sql stable security definer as $$
  select * from public.event_guests g where g.event_id = sn567.x('ev')::uuid and g.name = nm order by g.status = 'registered' desc, g.ticket_option_id::text = sn567.x('std') desc, g.created_at desc limit 1 $$;
create function sn567.std_of(nm text) returns uuid language sql stable security definer as $$
  select id from public.event_guests g where g.event_id = sn567.x('ev')::uuid and g.name = nm and g.ticket_option_id::text = sn567.x('std') order by g.status = 'registered' desc, g.cancelled_reason like 'Upgraded to VIP%' desc, g.created_at desc limit 1 $$;
create function sn567.sell_all(kind text, names text[], n int) returns uuid language sql as $$
  select public.create_invoice_with_details(sn567.x('store')::uuid, sn567.x('buyer')::uuid, jsonb_build_array(jsonb_build_object('kind', 'event_ticket',
      'event_ticket_option_id', sn567.x(case kind when 'free' then 'std' else kind end), 'quantity', cardinality(names), 'event_days', sn567.x('days')::jsonb,
      'attendees', (select jsonb_agg(jsonb_build_object('name', nm, 'phone', sn567.ph(n)) || case kind when 'up' then jsonb_build_object('upgrade_of', sn567.std_of(nm)) when 'vip' then '{}' else jsonb_build_object('days', sn567.x('days')::jsonb) end order by k)
                      from unnest(names) with ordinality u(nm, k)))
      || case kind when 'free' then jsonb_build_object('foc_quantity', cardinality(names), 'foc_reason', 'SN567 guests of the house') else '{}' end),
    jsonb_build_object('business_date', public.sg_today(), 'manual_discount', 0, 'request_id', gen_random_uuid())) $$;
-- Two people sold a Standard ticket on one line (paid, or free by FOC and not completed yet), kept as tag; and their names, by guest id.
create function sn567.pair(tag text, kind text, a text, b text, n int) returns void language plpgsql security definer as $$
declare v uuid; begin perform sn567.login(); v := sn567.sell_all(kind, array[a, b], n); if kind <> 'free' then perform sn567.pay(v); end if;
  insert into sn567.fx values (tag, v::text); end $$;
create function sn567.people(tag text, by_id text default 'last') returns text[] language sql stable security definer as $$
  select case by_id when 'last' then array_agg(name order by id desc) else array_agg(name order by id) end from public.event_guests where invoice_id = sn567.x(tag)::uuid $$;
-- Two people on one invoice, each on a Standard line of their own; whoever is on the first line has the later guest id.
create function sn567.pair_apart(tag text, a text, b text, n int, foc jsonb default '{}') returns void language plpgsql security definer as $$
declare v uuid; begin perform sn567.login();
  loop
    v := public.create_invoice_with_details(sn567.x('store')::uuid, sn567.x('buyer')::uuid, (select jsonb_agg(jsonb_build_object('kind', 'event_ticket', 'event_ticket_option_id', sn567.x('std'), 'quantity', 1,
        'event_days', sn567.x('days')::jsonb, 'attendees', jsonb_build_array(jsonb_build_object('name', nm, 'phone', sn567.ph(n), 'days', sn567.x('days')::jsonb))) || foc order by k) from unnest(array[a, b]) with ordinality u(nm, k)),
      jsonb_build_object('business_date', public.sg_today(), 'manual_discount', 0, 'request_id', gen_random_uuid()));
    exit when (select max(g.id::text) filter (where g.name = a) > max(g.id::text) filter (where g.name = b) from public.event_guests g where g.invoice_id = v);
    perform sn567.cancel(v);
  end loop;
  if foc = '{}' then perform sn567.pay(v); else perform public.confirm_foc_invoice(v, null); end if;
  insert into sn567.fx values (tag, v::text); end $$;
create function sn567.item(tag text) returns uuid language sql stable security definer as $$ select id from public.invoice_items where invoice_id = sn567.x(tag)::uuid and line_kind = 'event_ticket' $$;
-- The VIP side waits here after each person, for as long as its transaction asks: once it has the Standard record of someone
-- in hand (before their VIP record changes), and once it has changed that.
create function sn567.pause() returns trigger language plpgsql as $$ begin perform pg_sleep(coalesce(nullif(current_setting('sn567.pause', true), ''), '0')::float); return new; end $$;
create trigger zz_sn567_pause_first before update of status on public.event_guests for each row
  when (new.upgrade_of is not null and new.status is distinct from old.status) execute function sn567.pause();
create trigger zz_sn567_pause after update of status on public.event_guests for each row
  when ((coalesce(new.cancelled_reason, '') like 'Upgraded to VIP%') is distinct from (coalesce(old.cancelled_reason, '') like 'Upgraded to VIP%')) execute function sn567.pause();
-- And the Standard side, with one person in hand, before the next.
create function sn567.pause_std() returns trigger language plpgsql as $$ begin perform pg_sleep(coalesce(nullif(current_setting('sn567.pause_std', true), ''), '0')::float); return new; end $$;
create trigger zz_sn567_pause_std before update of status on public.event_guests for each row
  when (new.upgrade_of is null and old.status = 'registered' and new.cancelled_reason in ('Invoice cancelled or refunded', 'Ticket line removed from the invoice')) execute function sn567.pause_std();
create trigger zz_sn567_pause_foc before update on public.invoice_items for each row
  when (new.line_kind = 'event_ticket' and new.foc_quantity is distinct from old.foc_quantity) execute function sn567.pause_std();
-- What staff do to an invoice from its page (the page's own calls check who may; here an Owner does it).
create function sn567.cancel(inv uuid) returns text language plpgsql security definer as $$ begin perform public.cancel_invoice_recorded(inv, 'race', gen_random_uuid()); return 'cancelled'; end $$;
create function sn567.reopen(inv uuid) returns text language plpgsql security definer as $$ begin perform public.reopen_invoice(inv, 'race', gen_random_uuid());
  if (select status::text from public.invoices where id = inv) not in ('paid', 'completed_foc') and (select total_amount from public.invoices where id = inv) > 0 then perform sn567.pay(inv); end if; return 'reopened'; end $$;
create function sn567.foc_off(inv uuid) returns text language plpgsql security definer as $$ begin
  perform public.remove_line_foc((select id from public.invoice_items where invoice_id = inv and line_kind = 'event_ticket' order by id limit 1), 'race'); return 'FOC off'; end $$;
-- A correction. days: its people come on one day only, or on all again; one off: the last person is taken off the ticket; two off: all but the last are; all off:
-- the ticket is, for a voucher in its place.
create function sn567.fix(inv uuid, what text) returns text language plpgsql security definer as $$
declare l jsonb; d jsonb := case when random() < 0.5 then sn567.x('days')::jsonb else jsonb_build_array(sn567.x('days')::jsonb->0) end; begin
  select jsonb_build_object('kind', 'event_ticket', 'invoice_item_id', it.id, 'unit_price', it.unit_price, 'event_ticket_option_id', it.event_ticket_option_id, 'event_days', to_jsonb(it.event_days), 'quantity', it.quantity,
      'attendees', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('guest_id', g.id, 'name', g.name, 'phone', g.phone, 'customer_id', g.customer_id, 'upgrade_of', g.upgrade_of,
           'days', case when g.ticket_option_id::text = sn567.x('std') and g.status = 'registered' then d end)) order by g.line_position)
        from public.event_guests g where g.invoice_item_id = it.id and (g.status = 'registered' or g.cancelled_reason in ('Invoice cancelled or refunded', 'Ticket refunded') or g.cancelled_reason like 'Upgraded to VIP%')))
      || case when it.foc_quantity > 0 then jsonb_build_object('foc_quantity', it.foc_quantity, 'foc_reason', it.foc_reason) else '{}' end
    into l from public.invoice_items it where it.invoice_id = inv and it.line_kind = 'event_ticket' order by it.id limit 1;  -- (a second line comes off)
  if l is null then return 'nothing'; end if;
  l := case what when 'one off' then jsonb_set(l #- '{attendees,-1}', '{quantity}', to_jsonb(jsonb_array_length(l->'attendees') - 1))
                 when 'two off' then jsonb_set(jsonb_set(l, '{attendees}', jsonb_build_array(l->'attendees'->-1)), '{quantity}', '1')
                 when 'all off' then jsonb_build_object('kind', 'voucher', 'quantity', 1, 'voucher_id', (select id from public.vouchers where code = 'SN567R' || sn567.x('sfx'))) else l end;
  perform public.correct_invoice(inv, jsonb_build_array(l), '{}'::jsonb, 'race', gen_random_uuid());
  return what; end $$;
-- A correction that takes the FOC off every line of an invoice, by name.
create function sn567.all_paid(inv uuid) returns text language plpgsql security definer as $$ begin
  perform public.correct_invoice(inv, (select jsonb_agg(jsonb_build_object('kind', 'event_ticket', 'invoice_item_id', it.id, 'unit_price', it.unit_price, 'event_ticket_option_id', it.event_ticket_option_id,
      'event_days', to_jsonb(it.event_days), 'quantity', it.quantity, 'attendees', jsonb_build_array(jsonb_build_object('guest_id', g.id, 'name', g.name, 'phone', g.phone, 'customer_id', g.customer_id, 'days', sn567.x('days')::jsonb))) order by g.name)
    from public.invoice_items it join public.event_guests g on g.invoice_item_id = it.id where it.invoice_id = inv), '{}'::jsonb, 'race', gen_random_uuid());
  return 'FOC off'; end $$;
-- One thing at random for one of 8 families of two, each on a Standard line of its own. An invoice someone else has in hand is left.
create function sn567.op(s int, i int) returns text language plpgsql security definer as $$
declare r float := random(); k int := 1 + floor(random() * 8); two text[]; v uuid; free boolean; ev uuid := sn567.x('ev')::uuid; vip boolean; did text; begin
  perform sn567.login(); perform set_config('sn567.pause', '0.03', true);
  two := array['R Ann ' || k, 'R Bob ' || k]; if random() < 0.5 then two := array[two[2], two[1]]; end if;
  if r < 0.06 then perform sn567.pair_apart('r' || s || '/' || i, two[1], two[2], 200 + k); return 'sold Standard, two lines';
  elsif r < 0.20 then free := random() < 0.5; v := sn567.sell_all(case when free then 'free' else 'std' end, two, 200 + k); if not free then perform sn567.pay(v); end if; return 'sold Standard';
  elsif r < 0.50 then
    free := public.event_standard_foc(sn567.std_of(two[1])); if sn567.std_of(two[1]) is null then return 'nothing'; end if;
    if random() < 0.3 then two := two[1:1]; end if;
    v := sn567.sell_all(case when free then 'vip' else 'up' end, two, 200 + k); if random() < 0.8 then perform sn567.pay(v); end if; return 'sold VIP'; end if;
  vip := random() < 0.5;
  select g.invoice_id into v from public.event_guests g where g.event_id = ev and g.name = any (two) and (g.ticket_option_id::text <> sn567.x('std')) = vip
     and (g.status = 'registered' or not vip) order by g.status = 'registered' desc, random() limit 1;
  if r >= 0.70 and r < 0.80 then select g.invoice_id into v from public.event_guests g where g.event_id = ev and g.name = any (two) and g.cancelled_reason = 'Invoice cancelled or refunded' order by random() limit 1; end if;
  if v is null or not pg_try_advisory_xact_lock(567, hashtext(v::text)) then return 'nothing'; end if;
  if r < 0.70 then return sn567.cancel(v); elsif r < 0.80 then return sn567.reopen(v); elsif r < 0.84 then return sn567.foc_off(v); end if;
  return sn567.fix(v, case when not vip then 'days' when random() < 0.6 and (select quantity from public.invoice_items where invoice_id = v and line_kind = 'event_ticket') > 1 then 'one off' else 'all off' end);
end $$;
create sequence public.sn567_numbers start 500000;
create or replace function public.next_invoice_no() returns text language sql security definer set search_path to 'public', 'pg_temp' as
$$ select 'INV-' || to_char(now(), 'YYYY') || '-' || nextval('public.sn567_numbers') $$;
SQL

# Each racer is a connection of its own; all start at the same moment, and each keeps its transaction open a moment.
start_race() { rm -f "$T"/out.* "$T"/err.*; PIDS=''; q "select sn567.web('event_info', '{}')" >/dev/null; AT=$(q "select clock_timestamp() + interval '0.9 seconds'"); N=0; }
racer() { # racer role sql
  N=$((N + 1))
  ( printf "select pg_sleep(greatest(0, extract(epoch from ('%s'::timestamptz - clock_timestamp())))) \\\\g /dev/null\nbegin;\nset local role %s;\n%s\n%s\nselect pg_sleep(0.25) \\\\g /dev/null\ncommit;\n\\\\echo DONE\n" \
      "$AT" "$1" "$([ "$1" = authenticated ] && echo 'select sn567.login() \g /dev/null')" "$2" \
    | psql -X -q -At -v ON_ERROR_STOP=1 >"$T/out.$N" 2>"$T/err.$N" || true ) &
  PIDS="$PIDS $!"
}
finish() { for p in $PIDS; do wait "$p" || true; done; }
done_n() { cat "$T"/out.* | grep -c '^DONE' || true; }
said() { cat "$T"/err.* | grep 'ERROR' | grep -Ec "$1" || true; }
else_() { cat "$T"/err.* | grep 'ERROR' | grep -Evc "$1" || true; }
dead() { cat "$T"/err.* | grep -c 'deadlock' || true; }
# The VIP side stops for a moment at each person; the Standard side comes in after so many seconds.
vip_side() { racer authenticated "set local sn567.pause = '0.3';
select sn567.$1;"; }
std_side() { racer authenticated "select pg_sleep($1) \\g /dev/null
select sn567.$2;"; }
no() { cat "$T"/err.* | grep 'ERROR' | sed -e 's/^ERROR: *//' | grep -Evc "$1" || true; }
q "select sn567.room(60)"
AT_ALL='0.15 0.3'
have_vip() { # tag of the VIP invoice, kind, tag of the Standard one, how many of its people, phone, the first or the last guest id first
  q "do \$\$ declare v uuid; begin perform sn567.login(); v := sn567.sell_all('$2', (sn567.people('$3', '${6:-last}'))[1:$4]${7:-}, $5); perform sn567.pay(v); insert into sn567.fx values ('$1', v::text); end \$\$"; }

# N1 two people free on one line, sold VIP on one invoice (the later guest id first), while that line's FOC is taken off
n=0; for d in $AT_ALL; do n=$((n + 1)); q "select sn567.pair('n1$n', 'free', 'N1 Ann $n', 'N1 Bob $n', $((10 + n)))"
  start_race; vip_side "sell_all('vip', sn567.people('n1$n'), $((10 + n))) is not null"; std_side $d "foc_off(sn567.x('n1$n')::uuid)"; finish
  check "$(done_n) done, $(dead) deadlocks, $(no 'stays free .FOC., so that they do not pay twice') other answers; $(q "select sn567.who('N1 % $n')")" "1 done, 0 deadlocks, 0 other answers; N1 Ann $n VIP after a free ticket, N1 Bob $n VIP after a free ticket" "N1 VIP sold to two people free on one line, while its FOC is taken off ($d s in): the FOC stays, and staff read why"
done

# N2 two people upgraded on one invoice, while their Standard invoice is cancelled
n=0; for d in $AT_ALL; do n=$((n + 1)); q "select sn567.pair('n2$n', 'std', 'N2 Ann $n', 'N2 Bob $n', $((20 + n)))"
  start_race; vip_side "sell_all('up', sn567.people('n2$n'), $((20 + n))) is not null"; std_side $d "cancel(sn567.x('n2$n')::uuid)"; finish
  check "$(done_n) done, $(dead) deadlocks, $(no 'are VIP by an upgrade .+ that stands on this Standard ticket') other answers; $(q "select sn567.who('N2 % $n')")" "1 done, 0 deadlocks, 0 other answers; N2 Ann $n VIP by upgrade, N2 Bob $n VIP by upgrade" "N2 two people upgraded, while their Standard invoice is cancelled ($d s in): it stays, and staff read why"
done

# N3 one of two people on a Standard line is VIP: that is cancelled, and the Standard invoice too
n=0; for d in $AT_ALL; do n=$((n + 1)); q "select sn567.pair('n3$n', 'std', 'N3 Ann $n', 'N3 Bob $n', $((30 + n)))"; have_vip "n3v$n" up "n3$n" 1 $((30 + n))
  start_race; vip_side "cancel(sn567.x('n3v$n')::uuid)"; std_side $d "cancel(sn567.x('n3$n')::uuid)"; finish
  check "$(done_n) done, $(dead) deadlocks, $(no nothing) errors; $(q "select sn567.who('N3 % $n')")" "2 done, 0 deadlocks, 0 errors; nobody" "N3 an upgrade cancelled, and the Standard invoice of two people it stands on right after ($d s in): both are"
done

# N4, N5, N6: what holds two people in one go, in whichever order they stand; so each is done in both orders
n=0; for o in first last; do for d in $AT_ALL; do n=$((n + 1))
  # N4 an upgrade of two reopened, while their Standard invoice is cancelled
  q "select sn567.pair('n4$n', 'std', 'N4 Ann $n', 'N4 Bob $n', $((40 + n)))"; have_vip "n4v$n" up "n4$n" 2 $((40 + n)) $o; q "do \$\$ begin perform sn567.login(); perform sn567.cancel(sn567.x('n4v$n')::uuid); end \$\$"
  start_race; vip_side "reopen(sn567.x('n4v$n')::uuid)"; std_side $d "cancel(sn567.x('n4$n')::uuid)"; finish
  check "$(done_n) done, $(dead) deadlocks, $(no 'are VIP by an upgrade .+ that stands on this Standard ticket') other answers; $(q "select sn567.who('N4 % $n')")" "1 done, 0 deadlocks, 0 other answers; N4 Ann $n VIP by upgrade, N4 Bob $n VIP by upgrade" "N4 the upgrade of two people reopened, while their Standard invoice is cancelled ($o guest first, $d s in): it stays, and staff read why"
  # N5 the VIP ticket of two taken off its invoice (another item in its place), while their free one is cancelled
  q "select sn567.pair('n5$n', 'free', 'N5 Ann $n', 'N5 Bob $n', $((50 + n)))"; have_vip "n5v$n" vip "n5$n" 2 $((50 + n)) $o
  start_race; vip_side "fix(sn567.x('n5v$n')::uuid, 'all off')"; std_side $d "cancel(sn567.x('n5$n')::uuid)"; finish
  check "$(done_n) done, $(dead) deadlocks, $(no nothing) errors; $(q "select sn567.who('N5 % $n')")" "2 done, 0 deadlocks, 0 errors; nobody" "N5 the VIP ticket of two people taken off its invoice, while their free one is cancelled ($o guest first, $d s in): both are"
  # N6 two of the three people on a VIP ticket taken off it by a correction, while their free one is cancelled; and N8 the same with S$84 upgrades
  for k in 6 8; do kind=$([ $k = 6 ] && echo vip || echo up); std=$([ $k = 6 ] && echo free || echo std)
    q "select sn567.pair('n$k$n', '$std', 'N$k Ann $n', 'N$k Bob $n', $((10 * k + n)))"; [ $k = 6 ] || q "do \$\$ declare v uuid; begin perform sn567.login(); v := sn567.sell_all('std', array['N$k Cy $n'], $((10 * k + n))); perform sn567.pay(v); end \$\$"
    have_vip "n${k}v$n" $kind "n$k$n" 2 $((10 * k + n)) $o " || array['N$k Cy $n']"
    start_race; vip_side "fix(sn567.x('n${k}v$n')::uuid, 'two off')"; std_side $d "cancel(sn567.x('n$k$n')::uuid)"; finish
    check "$(done_n) done, $(dead) deadlocks, $(no nothing) errors; $(q "select sn567.who('N$k % $n')")" "2 done, 0 deadlocks, 0 errors; N$k Cy $n $([ $k = 6 ] && echo VIP || echo 'VIP by upgrade')" \
      "N$k two of the three people on $([ $k = 6 ] && echo 'a VIP ticket' || echo 'an upgrade') taken off it, while their $([ $k = 6 ] && echo free || echo Standard) ticket is cancelled ($o guest first, $d s in): both are"
  done
done; done

# N9, N10, N11: the Standard side is under way, and stops with one of the two in hand, when the VIP ticket of both is sold
std_first() { racer authenticated "set local sn567.pause_std = '0.4';
select sn567.$1;"; }
then_vip() { racer authenticated "select pg_sleep(0.2) \\g /dev/null
select sn567.sell_all('$1', array['$2', '$3'], $4) is not null;"; }
for n in 1 2; do
  q "select sn567.pair_apart('n9$n', 'N9 Ann $n', 'N9 Bob $n', $((90 + n)))"
  start_race; std_first "cancel(sn567.x('n9$n')::uuid)"; then_vip up "N9 Bob $n" "N9 Ann $n" $((90 + n)); finish
  check "$(done_n) done, $(dead) deadlocks, $(no 'is cancelled or refunded, so it cannot be upgraded') other answers; $(q "select sn567.who('N9 % $n')")" "1 done, 0 deadlocks, 0 other answers; nobody" "N9 an invoice with two Standard lines cancelled, while the two people are upgraded on one ($n of 2): it is, and staff read why the upgrade cannot be"
  q "select sn567.pair('n10$n', 'free', 'N10 Ann $n', 'N10 Bob $n', $((95 + n)))"
  start_race; std_first "fix(sn567.x('n10$n')::uuid, 'all off')"; then_vip vip "N10 Bob $n" "N10 Ann $n" $((95 + n)); finish
  check "$(done_n) done, $(dead) deadlocks, $(no nothing) errors; $(q "select sn567.who('N10 % $n')")" "2 done, 0 deadlocks, 0 errors; N10 Ann $n VIP, N10 Bob $n VIP" "N10 a free ticket of two people taken off its invoice, while both are sold VIP ($n of 2): both are, and they are VIP on their own"
  q "select sn567.pair_apart('n11$n', 'N11 Ann $n', 'N11 Bob $n', $((85 + n)), '{\"foc_quantity\": 1, \"foc_reason\": \"SN567 guest of the house\"}')"
  start_race; std_first "all_paid(sn567.x('n11$n')::uuid)"; then_vip vip "N11 Bob $n" "N11 Ann $n" $((85 + n)); finish
  check "$(done_n) done, $(dead) deadlocks, $(no 'has a Standard ticket already .+ once that Standard ticket is paid') other answers; $(q "select sn567.who('N11 % $n')")" "1 done, 0 deadlocks, 0 other answers; N11 Ann $n Standard, N11 Bob $n Standard" "N11 the FOC taken off both lines of an invoice for two people, while the two are sold VIP ($n of 2): it is, and staff read why the VIP sale cannot be"
done

# N7 all of it at random for 8 families of two, 5 connections
rm -f "$T"/out.* "$T"/err.*; PIDS=''
for s in 1 2 3 4 5; do ( i=0; while [ $i -lt 60 ]; do i=$((i + 1)); echo "select sn567.op($s, $i);"; done | psql -X -q -At >"$T/out.$s" 2>"$T/err.$s" || true ) & PIDS="$PIDS $!"; done
finish
tally() { sort | uniq -c | sort -rn | sed -e 's/^ *//' | paste -s -d ',' - | sed -e 's/,/, /g'; }
echo "      N7 what was done: $(cat "$T"/out.* | tally)"
echo "      N7 what was refused: $(cat "$T"/err.* | grep ERROR | sed -e 's/^ERROR: *//' -e 's/R \(Ann\|Bob\) [0-9]*/Someone/g' -e 's/R [AB][a-z]* [0-9]*/Someone/g' -e 's/INV-[0-9]*-[0-9]*/INV/g' | cut -c1-80 | tally)"
OK='VIP is full|came in free|stays free .FOC.|by a free .FOC. Standard ticket|FOC cannot be changed on|has no FOC|is not FOC|is VIP already|has a Standard ticket already|is cancelled or refunded, so it cannot be upgraded|stands on this Standard ticket|is not paid in full yet|It stays paid while they are|went from a Standard ticket to VIP|already|Only cancelled or refunded invoices can be reopened|cannot be corrected|Change their name or phone there|Nothing was changed'
cat "$T"/err.* | grep ERROR | grep -Ev "$OK" | sort | uniq -c | head -8 || true
check "$(cat "$T"/err.* | grep ERROR | grep -Evc "$OK" || true) other errors, $(dead) deadlocks, $(q "select coalesce(sn567.wrong(), 'nothing')") wrong" "0 other errors, 0 deadlocks, nothing wrong" "N7 whatever was refused was refused for a reason staff can read, nothing locked up, and the guest list is right"
check "$(q "select (bool_and(case when i.status in ('cancelled', 'refunded') then g.status = 'cancelled' else g.status = 'registered' or g.cancelled_reason like 'Upgraded to VIP%' or g.cancelled_reason in ('Taken off the ticket line', 'Ticket line removed from the invoice') end))::text from public.event_guests g join public.invoices i on i.id = g.invoice_id where g.event_id = sn567.x('ev')::uuid")" true "N7 and at the end every guest stands as their invoice does"
[ "$FAILED" = 0 ] && echo "ALL PASSED" || { echo "FAILED"; exit 1; }
