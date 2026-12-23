-- 560: an event's VIP limit: the most VIP people it takes in all, on every way of selling VIP.
--   A who sets it, what refuses a limit, the audit log, and what is closed to everyone
--   B who is counted: a person once whatever days, the same person once, unsure is two (one phone and a note in
--     brackets, or two customers); free, cancelled, refunded, run out, dismissed and test ones not
--   C the counter: the last place, people added, a ticket moved from another event, an invoice reopened, names put
--     right, one person in place of another, refused with nothing kept
--   D the website: the last places, a group too big, the same checkout again, a hold that ran out, one that had run
--     out before it came, paid late, paid twice, transfers, a match found later, Create invoices, the test key; a
--     payment is never lost
--   E what stays as it was: free registration, events without a limit, check-in, prices, no message sent
--   F the January seminar's own 10, set by 560
-- Each statement is its own transaction, as each press in the app is, so the limit's check at the end of one runs as
-- it does in production. The last place asked for at the same moment is vip-limit-race-560.sh.
-- It COMMITS what it makes (every person invented, ACMA's fictional +61 2 5550 phones): throwaway copy only, with 560 in.
--   psql -X -v throwaway=1 -f scripts/events/tests/vip-limit-560.sql
\set ON_ERROR_STOP on
\if :{?throwaway}
\else
do $$ begin raise exception 'not run: this file commits what it makes. Use a throwaway copy, with -v throwaway=1'; end $$;
\endif
select current_database() = 'postgres' as on_hosted \gset
\if :on_hosted
do $$ begin raise exception 'not run: a database named postgres may be a hosted project''s'; end $$;
\endif
\o /dev/null
set lock_timeout = '10s';
set statement_timeout = '120s';
create temp table failed(n serial, msg text);
create function pg_temp.check(ok boolean, msg text) returns void language plpgsql as
$$begin if ok is distinct from true then insert into failed(msg) values (msg); raise notice 'FAIL  %', msg; else raise notice 'PASS  %', msg; end if; end$$;
create temp table fx(k text primary key, v uuid);
create temp table tx(k text primary key, v text);
create function pg_temp.fx(key text) returns uuid language sql as $$ select v from fx where k = key $$;
create function pg_temp.tx(key text) returns text language sql as $$ select v from tx where k = key $$;
create function pg_temp.putx(key text, val uuid) returns uuid language sql as
$$ insert into fx values (key, val) on conflict (k) do update set v = excluded.v returning v $$;
create function pg_temp.put(key text, val text) returns text language sql as
$$ insert into tx values (key, val) on conflict (k) do update set v = excluded.v returning v $$;
create function pg_temp.d(n int) returns date language sql as $$ select public.sg_today() + n $$;
create function pg_temp.ph(n int) returns text language sql as $$ select '+6125550' || lpad(((pg_temp.tx('phbase')::int + n) % 10000)::text, 4, '0') $$;

-- q as that login, the way a page reaches it, with the checks a commit makes; its answer, or { err: SQLSTATE, msg }.
create function pg_temp.call(key text, q text) returns jsonb language plpgsql as
$$declare v jsonb; st text; m text; r text := case when key in ('anon', 'service') then case key when 'anon' then 'anon' else 'service_role' end else 'authenticated' end;
begin
  perform set_config('request.jwt.claim.sub', coalesce(pg_temp.fx(key)::text, ''), true), set_config('request.jwt.claim.role', r, true),
          set_config('request.jwt.claims', json_build_object('sub', pg_temp.fx(key), 'role', r)::text, true);
  begin
    execute 'set local role ' || r;
    execute q into v;
    execute 'reset role';
    set constraints all immediate;
    set constraints all deferred;
    return coalesce(v, 'null'::jsonb);
  exception when others then
    get stacked diagnostics st = returned_sqlstate, m = message_text;
    return jsonb_build_object('err', st, 'msg', m);
  end;
end$$;
-- A read in its own right: one written into the statement that made the change would see what was there before it.
create function pg_temp.val(q text) returns text language plpgsql as $$declare v text; begin execute q into v; return v; end$$;
create function pg_temp.limit_is(ev text) returns integer language sql as $$ select people_limit from public.event_vip_limits where event_id = pg_temp.fx(ev) $$;
create function pg_temp.set_limit(key text, ev text, n int) returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.event_vip_limit_save(p_event_id => %L, p_limit => %L)', pg_temp.fx(ev), n)) $$;
create function pg_temp.places(key text, ev text) returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.event_vip_places(p_event_id => %L)', pg_temp.fx(ev))) $$;
-- On the list / with payments waiting / with open checkouts.
create function pg_temp.n(ev text) returns text language sql as $$ select on_list || '/' || paid || '/' || people from public.event_vip_count(pg_temp.fx(ev)) $$;
-- What stands on an event and its money, in one fingerprint: a refusal must change none of it.
create function pg_temp.state() returns text language sql as $$
  select md5(coalesce((select string_agg(to_jsonb(g)::text, '|' order by g.id) from public.event_guests g), '')
    || coalesce((select string_agg(to_jsonb(d)::text, '|' order by d.guest_id, d.day) from public.event_guest_days d), '')
    || coalesce((select string_agg(to_jsonb(i)::text, '|' order by i.id) from public.invoices i), '')
    || coalesce((select string_agg(to_jsonb(i)::text, '|' order by i.id) from public.invoice_items i), '')
    || (select count(*) from public.invoice_payments) || '/' || (select count(*) from public.invoice_revisions) || '/' || (select count(*) from public.audit_logs)
    || coalesce((select string_agg(to_jsonb(o)::text, '|' order by o.id) from public.event_vip_orders o), '')) $$;
create function pg_temp.person(nm text, ph int default null, cust uuid default null, guest uuid default null) returns jsonb language sql as
$$ select jsonb_strip_nulls(jsonb_build_object('name', nm, 'phone', case when ph is not null then pg_temp.ph(ph) end, 'customer_id', cust, 'guest_id', guest)) $$;
create function pg_temp.days_of(opt text) returns jsonb language sql as
$$ select to_jsonb(array(select d.day from public.event_days d join public.event_ticket_options o on o.event_id = d.event_id where o.id = pg_temp.fx(opt) order by d.day limit (select days_count from public.event_ticket_options where id = pg_temp.fx(opt)))) $$;
create function pg_temp.line(opt text, people jsonb) returns jsonb language sql as
$$ select jsonb_build_object('kind', 'event_ticket', 'event_ticket_option_id', pg_temp.fx(opt), 'quantity', jsonb_array_length(people), 'event_days', pg_temp.days_of(opt), 'attendees', people) $$;
-- A sale at the counter by that login; the invoice is kept as fx(tag).
create function pg_temp.sell(key text, tag text, opt text, people jsonb, cust uuid default null) returns jsonb language plpgsql as
$$declare v jsonb; begin
  v := pg_temp.call(key, format('select to_jsonb(public.create_invoice_with_details(%L, %L, %L::jsonb, %L::jsonb))', pg_temp.fx('store'), coalesce(cust, pg_temp.fx('buyer')),
         jsonb_build_array(pg_temp.line(opt, people)), jsonb_build_object('business_date', public.sg_today(), 'manual_discount', 0, 'request_id', gen_random_uuid())));
  if jsonb_typeof(v) = 'string' then perform pg_temp.putx(tag, (v #>> '{}')::uuid); end if;
  return v;
end$$;
create function pg_temp.pay(key text, tag text) returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.record_invoice_settlement(%L, %L::jsonb, %L)', pg_temp.fx(tag),
     jsonb_build_object('arrangements', '[]'::jsonb, 'receipts', jsonb_build_array(jsonb_build_object('key', 'line-0', 'payment_method_id', pg_temp.fx('cash'),
       'amount', (select total_amount from public.invoices where id = pg_temp.fx(tag)), 'payment_date', public.sg_today()))), gen_random_uuid())) $$;
-- The invoice's ticket line as a correction sends it back, with the people given (or its own).
create function pg_temp.back(tag text, opt text default null, people jsonb default null) returns jsonb language sql as
$$ select jsonb_build_array(jsonb_build_object('kind', 'event_ticket', 'invoice_item_id', it.id, 'unit_price', it.unit_price,
      'event_ticket_option_id', coalesce(pg_temp.fx(opt), it.event_ticket_option_id),
      'event_days', case when opt is null then to_jsonb(it.event_days) else pg_temp.days_of(opt) end,
      'quantity', jsonb_array_length(p.x), 'attendees', p.x))
     from public.invoice_items it
     cross join lateral (select coalesce(people, (select jsonb_agg(jsonb_build_object('guest_id', g.id, 'name', g.name, 'phone', g.phone, 'customer_id', g.customer_id) order by g.line_position)
                                                    from public.event_guests g where g.invoice_item_id = it.id and g.status = 'registered')) as x) p
    where it.invoice_id = pg_temp.fx(tag) and it.line_kind = 'event_ticket' $$;
create function pg_temp.correct(key text, tag text, items jsonb) returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.correct_invoice(%L, %L::jsonb, %L::jsonb, %L, %L)', pg_temp.fx(tag), items, '{}', 'VL560 correction', gen_random_uuid())) $$;
-- Cancel as the app does it: staff ask, an Owner or Manager allows it, and any money is recorded as paid back.
create function pg_temp.cancel(key text, tag text, act text default 'cancel') returns jsonb language plpgsql as
$$declare r jsonb; begin
  r := pg_temp.call('staff', format('select public.request_invoice_action_v2(%L, %L, %L::jsonb, %L, null, %L)', pg_temp.fx(tag), act, '[]', 'VL560 cancel', gen_random_uuid()));
  if r ? 'err' then return r; end if;
  return pg_temp.call(key, format('select public.resolve_invoice_action_v2(%L, true, %L, %L, %L::jsonb, null, %L)', r->>'request_id', 'VL560 cancelled', r->'plan'->>'plan_hash', '[]',
    (select paid_amount > 0 from public.invoices where id = pg_temp.fx(tag))));
end$$;
create function pg_temp.reopen(key text, tag text) returns jsonb language sql as
$$ select pg_temp.call(key, format('select to_jsonb(public.reopen_invoice(%L, %L, %L))', pg_temp.fx(tag), 'VL560 reopen', gen_random_uuid())) $$;
create function pg_temp.guest(tag text, nm text) returns uuid language sql as $$ select id from public.event_guests where invoice_id = pg_temp.fx(tag) and name = nm $$;

-- The event's website: one message, as the edge function hands it in.
create function pg_temp.web(key text, typ text, body jsonb) returns jsonb language sql as
$$ select pg_temp.call('service', format('select public.event_web_call(%L, %L, %L, %L::jsonb)', pg_temp.tx('hash:' || key),
     case when typ in ('event_info', 'person', 'sync') then null else gen_random_uuid() end, typ,
     jsonb_build_object('type', typ, 'event', pg_temp.tx('code')) || body)) $$;
create function pg_temp.bid(prefix text, tag text) returns text language sql as
$$ select prefix || '-' || to_char(public.sg_today(), 'YYYYMMDD') || '-' || upper(substr(md5(pg_temp.tx('sfx') || prefix || tag), 1, 8)) $$;
-- Registers one person (free); their token is kept as tx('t:<first name>').
create function pg_temp.reg(key text, first text, ph int) returns jsonb language plpgsql as
$$declare v jsonb; begin
  v := pg_temp.web(key, 'register', jsonb_build_object('registration', jsonb_build_object('registration_id', pg_temp.bid('REG', key || first),
    'submitted_at', now(), 'referral_code', null, 'people', jsonb_build_array(jsonb_build_object('position', 1, 'first_name', first, 'last_name', 'Vlimit',
      'phone', pg_temp.ph(ph), 'email', 'vl560-' || lower(first) || '-' || lower(pg_temp.tx('sfx')) || '@example.com', 'days', jsonb_build_array(pg_temp.d(14)), 'vip', false)))));
  perform pg_temp.put('t:' || first, v->'people'->0->>'upgrade_token');
  return v;
end$$;
create function pg_temp.person_of(first text) returns public.event_registration_people language sql as
$$ select * from public.event_registration_people where upgrade_token = pg_temp.tx('t:' || first) $$;
create function pg_temp.toks(firsts text[]) returns jsonb language sql as $$ select jsonb_agg(pg_temp.tx('t:' || f) order by n) from unnest(firsts) with ordinality u(f, n) $$;
create function pg_temp.checkout(tag text, firsts text[], key text default 'live', ago interval default '0') returns jsonb language sql as
$$ select pg_temp.web(key, 'vip_checkout', jsonb_build_object('order', jsonb_build_object('order_id', pg_temp.bid('VIP', tag), 'upgrade_tokens', pg_temp.toks(firsts),
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', 'vl560-payer@example.com', 'phone', null), 'livemode', key = 'live', 'checkout_opened_at', now() - ago))) $$;
create function pg_temp.uid(s text) returns text language sql as
$$ select substr(md5(s), 1, 8) || '-' || substr(md5(s), 9, 4) || '-4' || substr(md5(s), 14, 3) || '-a' || substr(md5(s), 18, 3) || '-' || substr(md5(s), 21, 12) $$;
create function pg_temp.paid(tag text, firsts text[], key text default 'live') returns jsonb language sql as
$$ select pg_temp.web(key, 'vip_paid', jsonb_build_object('payment', jsonb_build_object('order_id', pg_temp.bid('VIP', tag), 'provider', 'hitpay',
     'payment_request_id', pg_temp.uid('r' || tag || pg_temp.tx('sfx')), 'payment_id', pg_temp.uid('p' || tag || pg_temp.tx('sfx')), 'amount_cents', 9400 * cardinality(firsts),
     'currency', 'SGD', 'livemode', key = 'live', 'paid_at', now(), 'upgrade_tokens', pg_temp.toks(firsts),
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', 'vl560-payer@example.com', 'phone', null)))) $$;
create function pg_temp.transfer(tag text, firsts text[]) returns jsonb language sql as
$$ select pg_temp.web('live', 'vip_transfer', jsonb_build_object('order', jsonb_build_object('order_id', pg_temp.bid('VIP', tag), 'upgrade_tokens', pg_temp.toks(firsts),
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', 'vl560-payer@example.com', 'phone', pg_temp.ph(8000 + length(tag))), 'method', 'paynow', 'reference', 'REF ' || tag,
     'paid_on', public.sg_today(), 'amount_cents', 9400 * cardinality(firsts), 'submitted_at', now()))) $$;
create function pg_temp.o(tag text) returns public.event_vip_orders language sql as $$ select * from public.event_vip_orders where order_id = pg_temp.bid('VIP', tag) $$;
create function pg_temp.invoices_of(tag text) returns bigint language sql as
$$ select count(*) from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref where o.order_id = pg_temp.bid('VIP', tag) and op.invoice_id is not null $$;
create function pg_temp.make(key text, tag text) returns jsonb language sql as $$ select pg_temp.call(key, format('select public.event_vip_order_invoice(%L)', (pg_temp.o(tag)).id)) $$;
-- The checkout opened longer ago than it lasts (70 minutes).
create function pg_temp.run_out(tag text) returns void language sql as
$$ update public.event_vip_orders set created_at = created_at - interval '71 minutes', checkout_opened_at = checkout_opened_at - interval '71 minutes',
          expires_at = expires_at - interval '71 minutes' where order_id = pg_temp.bid('VIP', tag) $$;
create function pg_temp.sale() returns text language sql as $$ select (pg_temp.web('live', 'event_info', '{}')->'event'->'vip'->>'on_sale') $$;

-- ═════ Fixtures ═════
do $$
declare sfx text := upper(substr(md5(random()::text || clock_timestamp()::text), 1, 6)); u uuid; k text; st uuid; st2 uuid; x uuid; n text; pm uuid[] := '{}'; v1 uuid; v2 uuid; src uuid; e uuid; r jsonb;
begin
  if not exists (select 1 from pg_trigger where tgname = 'event_guests_vip_limit') then raise exception '560 is not in on this database'; end if;
  insert into tx values ('sfx', sfx), ('phbase', (floor(random() * 1500))::int::text);
  foreach k in array array['owner', 'manager', 'admin', 'staff', 'stock', 'elsewhere', 'left', 'customer'] loop
    u := gen_random_uuid();
    insert into auth.users(id, email) values (u, 'vl560-' || k || '-' || lower(sfx) || '@example.invalid');
    insert into fx values (k, u);
  end loop;
  insert into public.profiles(id, full_name, email, role, is_active)
  select f.v, 'VL560 ' || f.k, 'vl560-' || f.k || '-' || lower(sfx) || '@example.invalid',
         case f.k when 'stock' then 'inventory_manager' when 'elsewhere' then 'manager' when 'left' then 'owner' else f.k end::public.user_role, f.k <> 'left' from fx f where f.k <> 'customer';
  insert into public.app_settings(id) values (true) on conflict (id) do nothing;
  perform set_config('request.jwt.claim.sub', pg_temp.fx('owner')::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  insert into public.stores(name, code, country_code) values ('VL560 Hall ' || sfx, 'VL560H' || sfx, 'SG') returning id into st;
  insert into public.stores(name, code, country_code) values ('VL560 Shop ' || sfx, 'VL560S' || sfx, 'SG') returning id into st2;
  insert into fx values ('store', st), ('shop', st2);
  insert into public.user_store_assignments(user_id, store_id) select pg_temp.fx(q), st from unnest(array['manager', 'staff', 'stock', 'left']) q union all select pg_temp.fx('elsewhere'), st2;
  insert into public.payment_methods(name, is_active) values ('VL560 Cash ' || sfx, true) returning id into x; insert into fx values ('cash', x);
  foreach n in array array['HitPay (online)', 'PayNow', 'Bank Transfer'] loop
    x := null;
    select id into x from public.payment_methods where lower(btrim(name)) = lower(n) and deleted_at is null order by created_at limit 1;
    if x is null then insert into public.payment_methods(name, is_active) values (n, true) returning id into x; else update public.payment_methods set is_active = true where id = x; end if;
    pm := pm || x;
  end loop;
  insert into public.customer_source_options(label, is_active, requires_details, sort_order) values ('VL560 ' || sfx, true, true, 9999) returning id into src;
  insert into public.vouchers(name, code, voucher_kind, qty_type, selling_price, is_active) values ('VL560 3-in-1 ' || sfx, 'VL5603IN1' || sfx, 'normal', 'unlimited', 216, true) returning id into v1;
  insert into public.voucher_store_prices(voucher_id, store_id, selling_price, available_at_store) values (v1, st, 216, true);
  insert into fx values ('three', v1);
  -- The seminar with the limit (three days, VIP covers all; one free day too), another seminar, and one with no website.
  e := public.event_save(jsonb_build_object('name', 'VL560 Winter ' || sfx, 'daily_start', '10:00', 'daily_end', '19:00',
    'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(14)), jsonb_build_object('day', pg_temp.d(15)), jsonb_build_object('day', pg_temp.d(16))), 'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', '3 Days', 'days_count', 3, 'price', 94), jsonb_build_object('name', '1 Day', 'days_count', 1, 'price', 61))));
  insert into fx values ('ev', e);
  insert into fx select case name when '3 Days' then 'vip' else 'one' end, id from public.event_ticket_options where event_id = e;
  perform public.event_web_settings_save(e, jsonb_build_object('code', 'VL560-' || sfx, 'mode', 'live', 'venue', null, 'store_id', st, 'acting_profile_id', pg_temp.fx('owner'),
    'vip_option_id', pg_temp.fx('vip'), 'vip_voucher_ids', jsonb_build_array(v1), 'gift_product_ids', '[]'::jsonb, 'hitpay_payment_method_id', pm[1],
    'paynow_payment_method_id', pm[2], 'bank_payment_method_id', pm[3], 'source_option_id', src, 'source_details', 'VL560 (website)', 'sync_url', null));
  insert into tx values ('code', 'VL560-' || sfx);
  foreach k in array array['live', 'test'] loop
    r := public.event_web_key_create(e, k, 'VL560 ' || k);
    insert into tx values ('hash:' || k, encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
  end loop;
  e := public.event_save(jsonb_build_object('name', 'VL560 Autumn ' || sfx, 'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(0)), jsonb_build_object('day', pg_temp.d(1))), 'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', '2 Day', 'days_count', 2, 'price', 94))));
  insert into fx values ('other', e); insert into fx select 'other_vip', id from public.event_ticket_options where event_id = e;
  insert into public.customers(full_name, phone) values ('Vlimit Buyer', pg_temp.ph(1)) returning id into x; insert into fx values ('buyer', x);
  insert into public.customers(full_name, phone) values ('Ana Vlimit', pg_temp.ph(2)) returning id into x; insert into fx values ('ana', x);
  insert into public.customers(full_name, phone) values ('Ana Vlimit', pg_temp.ph(3)) returning id into x; insert into fx values ('ana_other', x);
  -- 526's and 555's website flows ask for no more here; the message tables as they are now:
  insert into tx values ('messages', (select (select count(*) from public.affiliate_whatsapp_outbox) || '/' || (select count(*) from public.auth_email_deliveries) || '/' || (select count(*) from public.affiliate_email_codes)
                                            || '/' || (select count(*) from net.http_request_queue)));
end $$;

-- ═════ A Who sets it ═════
select pg_temp.check(pg_temp.places('owner', 'ev') @> '{"limit": null, "people": 0, "can_edit": true}' and pg_temp.places('manager', 'ev') @> '{"can_edit": true}', 'A1 an event has no limit until one is set; an Owner and a Manager may set it');
select pg_temp.check(pg_temp.places(k, 'ev') @> '{"limit": null, "can_edit": false}', 'A1 reads it, and may not set it: ' || k) from unnest(array['admin', 'staff']) k;
select pg_temp.check(pg_temp.places(k, 'ev')->>'err' = '42501', 'A1 may not read it: ' || k) from unnest(array['stock', 'elsewhere', 'left', 'customer', 'anon']) k;
select pg_temp.check(pg_temp.set_limit(k, 'ev', 5)->>'err' = '42501' and pg_temp.limit_is('ev') is null, 'A2 may not set it: ' || k) from unnest(array['admin', 'staff', 'stock', 'elsewhere', 'left', 'customer', 'anon']) k;
select pg_temp.check(pg_temp.set_limit('manager', 'ev', 5) @> '{"limit": 5, "people": 0, "left": 5}' and pg_temp.limit_is('ev') = 5, 'A2 a Manager sets it');
select pg_temp.check(pg_temp.set_limit('owner', 'ev', 4) @> '{"limit": 4, "left": 4}' and pg_temp.limit_is('ev') = 4, 'A2 an Owner changes it');
select pg_temp.check(pg_temp.set_limit(k, 'ev', null)->>'err' = '42501' and pg_temp.limit_is('ev') = 4, 'A2 may not clear it: ' || k) from unnest(array['admin', 'staff', 'elsewhere', 'anon']) k;
select pg_temp.check(pg_temp.limit_is('other') is null, 'A2 another event has none: it is each event''s own');
select pg_temp.check(pg_temp.set_limit('owner', 'ev', x)->>'msg' ~ 'whole number of people' and pg_temp.limit_is('ev') = 4, 'A3 refused: ' || x) from unnest(array[0, -1, 10001]) x;
select pg_temp.check(pg_temp.call('owner', format('select public.event_vip_limit_save(%L, 5)', gen_random_uuid()))->>'err' = '42501', 'A3 an event that does not exist');
select pg_temp.check((select array_agg(a.new_data->>'vip_limit' || ' from ' || coalesce(a.old_data->>'vip_limit', 'none') order by a.created_at) = array['5 from none', '4 from 5']
    and array_agg(a.changed_by order by a.created_at) = array[pg_temp.fx('manager'), pg_temp.fx('owner')] from public.audit_logs a where a.record_id = pg_temp.fx('ev') and a.action = 'event_vip_limit_set'), 'A4 the audit log has each change, by whom, from what to what');
select pg_temp.check(pg_temp.set_limit('owner', 'ev', 4) @> '{"limit": 4}' and pg_temp.val(format('select count(*) from public.audit_logs where record_id = %L and action = ''event_vip_limit_set''', pg_temp.fx('ev'))) = '2', 'A4 the same limit again changes nothing');
select pg_temp.check(pg_temp.call(k, 'select to_jsonb(count(*)) from public.event_vip_limits')->>'err' = '42501'
    and pg_temp.call(k, format('with u as (update public.event_vip_limits set people_limit = 99 where event_id = %L returning 1) select to_jsonb(count(*)) from u', pg_temp.fx('ev')))->>'err' = '42501'
    and pg_temp.call(k, format('select to_jsonb(public.event_vip_no_room(%L))', pg_temp.fx('ev')))->>'err' = '42501'
    and pg_temp.call(k, format('select to_jsonb(public.event_vip_order_full(%L))', pg_temp.fx('ev')))->>'err' = '42501'
    and pg_temp.call(k, format('select to_jsonb(c) from public.event_vip_count(%L) c', pg_temp.fx('ev')))->>'err' = '42501', 'A5 the table and the server''s own functions are closed to ' || k)
  from unnest(array['owner', 'staff', 'customer', 'anon']) k;
do $$ declare st uuid := pg_temp.fx('store'); u uuid := pg_temp.fx('owner'); e uuid; begin
  perform set_config('request.jwt.claim.sub', u::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  e := public.event_save(jsonb_build_object('name', 'VL560 Old page ' || pg_temp.tx('sfx'), 'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(5))), 'store_ids', jsonb_build_array(st),
         'options', jsonb_build_array(jsonb_build_object('name', '1 Day', 'days_count', 1, 'price', 61))));
  insert into fx values ('old', e);
  insert into public.web_order_channels (key, event_id, ticket_map, store_id, acting_profile_id, payment_method_id)
  select 'vl560-' || lower(pg_temp.tx('sfx')), e, jsonb_build_object('one', o.id), st, u, pg_temp.fx('cash') from public.event_ticket_options o where o.event_id = e;
end $$;
select pg_temp.check(pg_temp.set_limit('owner', 'old', 5)->>'msg' ~ 'older website order page' and pg_temp.places('owner', 'old') @> '{"can_edit": false}' and pg_temp.limit_is('old') is null, 'A6 an event sold through the older website order page cannot have a limit');

-- ═════ B Who is counted ═════
select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 'i_ana', 'vip', jsonb_build_array(pg_temp.person('Ana Vlimit', 2, pg_temp.fx('ana'))), pg_temp.fx('ana'))) = 'string' and pg_temp.n('ev') = '1/1/1', 'B1 a VIP for three days is one person (an invoice not paid yet counts)');
select pg_temp.check(not pg_temp.pay('staff', 'i_ana') ? 'err' and pg_temp.n('ev') = '1/1/1' and pg_temp.val(format('select count(*) from public.event_guest_days where guest_id = %L', pg_temp.guest('i_ana', 'Ana Vlimit'))) = '3', 'B1 paid: still one, on three days');
select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 'i_ana2', 'one', jsonb_build_array(pg_temp.person('VLIMIT, Ana', null, pg_temp.fx('ana'))), pg_temp.fx('ana'))) = 'string' and pg_temp.n('ev') = '1/1/1', 'B2 a second ticket of hers (the same customer, her name in other words) is the same person');
select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 'i_ana3', 'one', jsonb_build_array(pg_temp.person('ana vlimit', 2)))) = 'string' and pg_temp.n('ev') = '1/1/1', 'B2 and one typed with her name and phone, on someone else''s invoice');
select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 'i_bo', 'vip', jsonb_build_array(pg_temp.person('Bo Vlimit', 2)))) = 'string' and pg_temp.n('ev') = '2/2/2', 'B3 someone else on her phone is another person');
-- A note in brackets is part of the name here, and another customer's record is another person: never one place for two.
select pg_temp.check(pg_temp.set_limit('owner', 'ev', 5) @> '{"left": 3}' and jsonb_typeof(pg_temp.sell('staff', 'i_br1', 'vip', jsonb_build_array(pg_temp.person('Ana Vlimit (friend)', 2)))) = 'string' and pg_temp.n('ev') = '3/3/3', 'B3 "Ana Vlimit (friend)" on her phone, on another invoice, is another person');
select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 'i_br2', 'vip', jsonb_build_array(pg_temp.person('Ana (Husband) Vlimit', 2)))) = 'string' and pg_temp.n('ev') = '4/4/4', 'B3 and "Ana (Husband) Vlimit" one more');
select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 'i_br3', 'one', jsonb_build_array(pg_temp.person('ANA VLIMIT - Friend', 2)))) = 'string' and pg_temp.n('ev') = '4/4/4', 'B3 the friend''s own second ticket, the note written another way, is the same person');
select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 'i_br4', 'vip', jsonb_build_array(pg_temp.person('Ana Vlimit', 2, pg_temp.fx('ana_other'))), pg_temp.fx('ana_other'))) = 'string' and pg_temp.n('ev') = '5/5/5', 'B3 her name and phone on another customer''s record are another person');
select pg_temp.check(pg_temp.sell('staff', 'x', 'one', jsonb_build_array(pg_temp.person('Ana Vlimit (sister)', 2)))->>'msg' ~ 'takes 5 VIP people in all, and this would make 6', 'B3 and with those five the event is full for "Ana Vlimit (sister)"');
select pg_temp.check((select bool_and(not (pg_temp.cancel('manager', k) ? 'err')) from unnest(array['i_br1', 'i_br2', 'i_br3', 'i_br4']) k) and pg_temp.n('ev') = '2/2/2', 'B3 those four cancelled');
select pg_temp.check(not pg_temp.cancel('manager', 'i_bo') ? 'err' and pg_temp.n('ev') = '1/1/1', 'B4 a cancelled ticket is not counted');
select pg_temp.check(not (pg_temp.call('staff', format('select public.event_save_guest(%L::jsonb)', jsonb_build_object('event_id', pg_temp.fx('ev'), 'name', 'Free Vlimit', 'days', jsonb_build_array(pg_temp.d(14), pg_temp.d(15), pg_temp.d(16))))) ? 'err') and pg_temp.n('ev') = '1/1/1', 'B4 a free guest is not counted');
select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 'i_two', 'vip', jsonb_build_array(pg_temp.person('Kim Vlimit', 7), pg_temp.person('Kim Vlimit', 7)))) = 'string' and pg_temp.n('ev') = '3/3/3', 'B5 two seats on one invoice are two people, also under one name and phone');
select pg_temp.check(not (pg_temp.cancel('manager', 'i_two') ? 'err') and not (pg_temp.cancel('manager', 'i_ana2') ? 'err') and not (pg_temp.cancel('manager', 'i_ana3') ? 'err') and pg_temp.n('ev') = '1/1/1', 'B5 all cancelled but her first');

-- ═════ C The counter ═════
select pg_temp.check(pg_temp.set_limit('owner', 'ev', 3) @> '{"limit": 3, "people": 1, "left": 2}', 'C0 the limit is 3, with 1 VIP');
select pg_temp.put('s', pg_temp.state());
select pg_temp.check(pg_temp.sell('staff', 'x', 'vip', jsonb_build_array(pg_temp.person('C One', 11), pg_temp.person('C Two', 12), pg_temp.person('C Three', 13)))->>'msg'
    ~ '^VIP is full: "VL560 Winter .*" takes 3 VIP people in all, and this would make 4\. Cancel a VIP first, or an Owner or Manager can raise the limit', 'C1 three people with two places left are refused, saying why');
select pg_temp.check(pg_temp.state() = pg_temp.tx('s'), 'C1 and nothing of it is kept: no invoice, guest or audit row');
select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 'i_c', 'vip', jsonb_build_array(pg_temp.person('C One', 11), pg_temp.person('C Two', 12)))) = 'string' and pg_temp.n('ev') = '3/3/3' and pg_temp.places('staff', 'ev') @> '{"left": 0, "people": 3}', 'C1 two people fill it');
select pg_temp.check(pg_temp.sell(k, 'x', o, jsonb_build_array(pg_temp.person('C Four', 14)))->>'msg' ~ 'VIP is full' and pg_temp.n('ev') = '3/3/3', 'C2 nobody sells past it: ' || k || ', ' || o) from unnest(array['staff', 'admin', 'manager', 'owner']) k, unnest(array['vip', 'one']) o;
select pg_temp.check(pg_temp.correct('manager', 'i_c', pg_temp.back('i_c', null, (pg_temp.back('i_c')->0->'attendees') || jsonb_build_array(pg_temp.person('C Four', 14))))->>'msg' ~ 'VIP is full' and pg_temp.n('ev') = '3/3/3'
    and pg_temp.val(format('select quantity from public.invoice_items where invoice_id = %L', pg_temp.fx('i_c'))) = '2', 'C3 a person added to a ticket already sold is refused, and the ticket stays as it was');
select pg_temp.check(not (pg_temp.correct('manager', 'i_c', pg_temp.back('i_c', null, jsonb_build_array(pg_temp.back('i_c')->0->'attendees'->0, pg_temp.person('C Swap', 15)))) ? 'err')
    and pg_temp.n('ev') = '3/3/3' and pg_temp.val(format('select string_agg(name, '','' order by name) from public.event_guests where invoice_id = %L and status = ''registered''', pg_temp.fx('i_c'))) = 'C One,C Swap', 'C4 one person in place of another goes, with the event full');
select pg_temp.check(not (pg_temp.correct('staff', 'i_ana', jsonb_set(pg_temp.back('i_ana'), '{0,attendees,0,name}', '"Anna Vlimit"')) ? 'err') and pg_temp.n('ev') = '3/3/3' and pg_temp.guest('i_ana', 'Anna Vlimit') is not null, 'C4 a name put right goes, with the event full');
select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 'i_oth', 'other_vip', jsonb_build_array(pg_temp.person('O One', 21)))) = 'string' and not (pg_temp.pay('staff', 'i_oth') ? 'err'), 'C5 another seminar sells its VIP as before');
select pg_temp.put('s', pg_temp.state());
select pg_temp.check(pg_temp.correct('manager', 'i_oth', pg_temp.back('i_oth', 'vip'))->>'msg' ~ 'VIP is full' and pg_temp.state() = pg_temp.tx('s'), 'C5 its VIP moved to the full one is refused, and stays where it was, paid');
select pg_temp.check(not (pg_temp.cancel('manager', 'i_c') ? 'err') and pg_temp.n('ev') = '1/1/1', 'C6 a cancelled invoice frees its two places');
select pg_temp.check(not (pg_temp.correct('manager', 'i_oth', pg_temp.back('i_oth', 'vip')) ? 'err') and pg_temp.n('ev') = '2/2/2' and pg_temp.n('other') = '0/0/0'
    and pg_temp.val(format('select status || ''/'' || total_amount || ''/'' || paid_amount || ''/'' || (select count(*) from public.invoice_payments where invoice_id = i.id) from public.invoices i where id = %L', pg_temp.fx('i_oth'))) = 'paid/94.00/94.00/1', 'C6 and the VIP from the other seminar can move in: one person more here, one less there, the same payment');
select pg_temp.check(pg_temp.reopen('manager', 'i_c')->>'msg' ~ 'VIP is full' and pg_temp.n('ev') = '2/2/2' and pg_temp.val(format('select status from public.invoices where id = %L', pg_temp.fx('i_c'))) = 'cancelled', 'C7 an invoice for two is not reopened into one place');
select pg_temp.check(pg_temp.set_limit('manager', 'ev', 4) @> '{"left": 2}' and not (pg_temp.reopen('manager', 'i_c') ? 'err') and pg_temp.n('ev') = '4/4/4', 'C7 with the limit raised it is, and its people are back');
select pg_temp.check(pg_temp.set_limit('owner', 'ev', 3)->>'msg' = 'There are 4 VIP people already, so the limit cannot be 3' and pg_temp.limit_is('ev') = 4, 'C8 the limit is not set below the VIP people there are');
-- One person with two tickets is one place; the second put in another name is one more person.
select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 'i_dup', 'one', jsonb_build_array(pg_temp.person('C One', 11)))) = 'string' and pg_temp.n('ev') = '4/4/4', 'C9 a second ticket for someone who is VIP already takes no place');
select pg_temp.check(pg_temp.correct('manager', 'i_dup', jsonb_set(pg_temp.back('i_dup'), '{0,attendees,0}', pg_temp.person('Someone Else', 16, null, pg_temp.guest('i_dup', 'C One'))))->>'msg' ~ 'VIP is full' and pg_temp.n('ev') = '4/4/4', 'C9 and it cannot be put in someone else''s name once VIP is full');
select pg_temp.check(not (pg_temp.cancel('manager', 'i_dup') ? 'err') and pg_temp.n('ev') = '4/4/4', 'C9 cancelled: still four people');
select pg_temp.check(not (pg_temp.cancel('manager', 'i_c') ? 'err') and not (pg_temp.cancel('manager', 'i_oth') ? 'err') and pg_temp.n('ev') = '1/1/1', 'C9 back to one');

select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 'i_del', 'vip', jsonb_build_array(pg_temp.person('C Del', 17), pg_temp.person('C Del Two', 18)))) = 'string' and pg_temp.n('ev') = '3/3/3'
    and not (pg_temp.call('staff', format('select to_jsonb(public.delete_invoice(%L, %L)::text)', pg_temp.fx('i_del'), 'VL560 made by mistake')) ? 'err') and pg_temp.n('ev') = '1/1/1', 'C10 an unpaid invoice deleted frees its places');
select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 'i_ref', 'vip', jsonb_build_array(pg_temp.person('C Ref', 19)))) = 'string' and not (pg_temp.pay('staff', 'i_ref') ? 'err') and pg_temp.n('ev') = '2/2/2'
    and not (pg_temp.cancel('manager', 'i_ref', 'refund_full') ? 'err') and pg_temp.n('ev') = '1/1/1' and pg_temp.val(format('select status from public.invoices where id = %L', pg_temp.fx('i_ref'))) = 'refunded', 'C10 a VIP refunded in full frees the place');

-- ═════ D The website ═════
select pg_temp.check(pg_temp.reg('live', f, 100 + n::int) @> '{"ok": true}', 'D0 registers free: ' || f) from unnest(array['Wa', 'Wb', 'Wc', 'Wd', 'We', 'Wf', 'Wg', 'Wh']) with ordinality u(f, n);
select pg_temp.check(pg_temp.n('ev') = '1/1/1' and pg_temp.set_limit('owner', 'ev', 3) @> '{"left": 2}' and pg_temp.sale() = 'true', 'D0 free registrations take no VIP place; the limit is 3, 2 left, and VIP is on sale');
select pg_temp.check(pg_temp.checkout('o1', array['Wa', 'Wb', 'Wc']) @> '{"ok": true, "status": "refused", "reason": "vip_off_sale", "person_ids": []}' and (pg_temp.o('o1')).id is null and pg_temp.n('ev') = '1/1/1', 'D1 a checkout for three with two places left is refused before anyone pays, and nothing is kept');
select pg_temp.check(pg_temp.checkout('o2', array['Wa', 'Wb']) @> '{"status": "ok", "total_cents": 18800}' and pg_temp.n('ev') = '1/1/3', 'D2 one for two opens, and holds both places');
select pg_temp.check(pg_temp.checkout('o2', array['Wa', 'Wb']) @> '{"status": "ok", "total_cents": 18800}' and pg_temp.n('ev') = '1/1/3' and pg_temp.val(format('select count(*) from public.event_vip_orders where event_id = %L', pg_temp.fx('ev'))) = '1', 'D2 the same checkout again answers the same, with one order');
select pg_temp.check(pg_temp.checkout('o3', array['Wc'])->>'reason' = 'vip_off_sale' and (pg_temp.o('o3')).id is null, 'D3 while they pay, nobody else gets the last place on the website');
-- 566 (the owner, 22 Dec 2026: "Change it"): until 566 the counter was refused too.
select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 'i_d3', 'vip', jsonb_build_array(pg_temp.person('D Walk', 30)))) = 'string' and pg_temp.n('ev') = '2/2/4', 'D3 the counter sells it all the same: nobody has paid for it yet (566)');
select pg_temp.check(not (pg_temp.cancel('manager', 'i_d3') ? 'err') and pg_temp.n('ev') = '1/1/3', 'D3 and takes it back');
select pg_temp.check(pg_temp.sale() = 'true' and pg_temp.web('live', 'person', jsonb_build_object('upgrade_token', pg_temp.tx('t:Wa'))) @> '{"ok": true}', 'D3 VIP still shows on the website, so whoever is paying can go back and finish');
select pg_temp.check(pg_temp.paid('o2', array['Wa', 'Wb']) @> '{"status": "invoiced"}' and pg_temp.n('ev') = '3/3/3' and pg_temp.invoices_of('o2') = 2, 'D4 paid: two invoices, three VIP people');
select pg_temp.check(pg_temp.paid('o2', array['Wa', 'Wb']) @> '{"status": "invoiced"}' and pg_temp.invoices_of('o2') = 2 and pg_temp.n('ev') = '3/3/3'
    and pg_temp.val(format('select count(distinct g.invoice_id) || ''/'' || count(*) from public.event_guests g join public.event_registration_people p on p.vip_guest_id = g.id where g.event_id = %L and g.status = ''registered''', pg_temp.fx('ev'))) = '2/2', 'D4 HitPay telling of the payment again makes nothing more');
select pg_temp.check(pg_temp.sale() = 'false' and pg_temp.web('live', 'event_info', '{}')->'event' @> '{"registration_open": true}' and not (pg_temp.web('live', 'event_info', '{}')::text ~ 'vip_full|limit|capacity'), 'D5 at the limit VIP is off sale on the website, free registration is open, and no answer says how many');
select pg_temp.check(pg_temp.checkout('o4', array['Wc']) @> '{"status": "refused", "reason": "vip_off_sale"}' and pg_temp.reg('live', 'Wi', 120) @> '{"ok": true}', 'D5 a checkout is refused; another free registration goes');
-- Paid after its checkout ran out, with its place taken meanwhile.
select pg_temp.check(pg_temp.set_limit('owner', 'ev', 4) @> '{"left": 1}' and pg_temp.checkout('o5', array['Wc']) @> '{"status": "ok"}' and pg_temp.n('ev') = '3/3/4', 'D6 one more place, held by a checkout');
select pg_temp.run_out('o5');
select pg_temp.check(pg_temp.n('ev') = '3/3/3' and pg_temp.checkout('o6', array['Wd']) @> '{"status": "ok"}' and pg_temp.n('ev') = '3/3/4', 'D6 once it runs out the place is free again, and someone else''s checkout takes it');
select pg_temp.check(pg_temp.checkout('o5', array['Wc']) @> '{"status": "refused", "reason": "vip_off_sale"}' and (pg_temp.o('o5')).status = 'pending', 'D6 the first cannot open its checkout again: its place is gone');
select pg_temp.check(pg_temp.paid('o5', array['Wc']) @> '{"status": "needs_review"}' and (pg_temp.o('o5')).review_reason ~ '^VIP is full' and (pg_temp.o('o5')).amount_paid_cents = 9400 and pg_temp.invoices_of('o5') = 0 and (pg_temp.person_of('Wc')).vip_guest_id is null, 'D7 paid all the same, too late: kept for a Manager with the reason and the amount, no invoice');
select pg_temp.check(not ((pg_temp.o('o5')).review_reason ~ '[0-9]'), 'D7 the reason, which the website gets too, carries no number');
select pg_temp.check(pg_temp.paid('o6', array['Wd']) @> '{"status": "invoiced"}' and pg_temp.n('ev') = '4/5/5', 'D7 the checkout that had the place gets it: 4 VIPs of 4, and one payment waiting');
select pg_temp.check(pg_temp.call('manager', format('select public.event_vip_order_dismiss(%L, %L, true)', (pg_temp.o('o5')).id, 'VL560 put aside')) is not null and pg_temp.call('manager', format('select public.event_vip_order_dismiss(%L, %L, false)', (pg_temp.o('o5')).id, 'VL560 back')) is not null
    and (pg_temp.o('o5')).status = 'needs_review' and pg_temp.n('ev') = '4/5/5', 'D8 a payment from HitPay cannot be put aside by mistake: it stays waiting');
select pg_temp.check(pg_temp.make('manager', 'o5') @> '{"status": "needs_review"}' and (pg_temp.o('o5')).review_reason ~ '^VIP is full' and pg_temp.invoices_of('o5') = 0, 'D8 Create invoices is refused while VIP is full, and says so');
select pg_temp.check(not (pg_temp.correct('staff', 'i_ana', jsonb_set(pg_temp.back('i_ana'), '{0,attendees,0,name}', '"Ana Vlimit"')) ? 'err'), 'D8 with a payment waiting past the limit, a name is still put right');
select pg_temp.check(pg_temp.sell('staff', 'x', 'vip', jsonb_build_array(pg_temp.person('D Walk', 30)))->>'msg' ~ 'VIP is full' and pg_temp.set_limit('owner', 'ev', 3)->>'msg' ~ '^There are 5 VIP people already \(4 on the guest list, 1 with a website payment received\)', 'D8 nobody new is sold a place, and the limit does not go down');
select pg_temp.check(not (pg_temp.cancel('manager', 'i_ana') ? 'err') and pg_temp.n('ev') = '3/4/4' and pg_temp.checkout('o7', array['We'])->>'reason' = 'vip_off_sale', 'D9 a VIP cancels: the place is the waiting payment''s, not the next checkout''s');
select pg_temp.check(pg_temp.make('manager', 'o5') @> '{"status": "invoiced"}' and pg_temp.n('ev') = '4/4/4' and pg_temp.invoices_of('o5') = 1, 'D9 and Create invoices goes through now');
select pg_temp.check(pg_temp.set_limit('owner', 'ev', 5) @> '{"left": 1}' and pg_temp.checkout('o8', array['We']) @> '{"status": "ok"}', 'D10 one place, held by a checkout');
select pg_temp.run_out('o8');
select pg_temp.check(pg_temp.checkout('o8', array['We']) @> '{"status": "ok"}' and (pg_temp.o('o8')).expires_at > now() + interval '69 minutes' and pg_temp.n('ev') = '4/4/5', 'D10 run out, and opened again while its place is free: it holds it again');
select pg_temp.check(pg_temp.checkout('o9', array['Wf'])->>'reason' = 'vip_off_sale', 'D10 so nobody else gets it');
-- A checkout whose 70 minutes were over before its message came (a slow or repeated one).
select pg_temp.check(pg_temp.checkout('late', array['Wi'], 'live', '71 minutes') @> '{"status": "refused", "reason": "vip_off_sale"}' and (pg_temp.o('late')).id is null and pg_temp.n('ev') = '4/4/5', 'D10 a checkout that had run out before it came is refused too, with the last place held, and nothing is kept');
select pg_temp.run_out('o8');
select pg_temp.check(pg_temp.n('ev') = '4/4/4', 'D10 run out again');
select pg_temp.check(pg_temp.checkout('late', array['Wi'], 'live', '71 minutes') @> '{"status": "ok"}' and (pg_temp.o('late')).expires_at > now() + interval '69 minutes' and pg_temp.n('ev') = '4/4/5'
    and pg_temp.checkout('o9', array['Wf'])->>'reason' = 'vip_off_sale', 'D10 with the place free it opens, and holds it from then on');
select pg_temp.run_out('late');
select pg_temp.check(pg_temp.n('ev') = '4/4/4', 'D10 and runs out in its turn');
-- A payment whose checkout the app never heard of (its message was lost).
select pg_temp.check(pg_temp.paid('lost', array['Wf']) @> '{"status": "invoiced"}' and pg_temp.n('ev') = '5/5/5', 'D11 a payment whose checkout message was lost gets a place while there is one');
select pg_temp.check(pg_temp.paid('lost2', array['Wg', 'Wh']) @> '{"status": "needs_review"}' and (pg_temp.o('lost2')).review_reason ~ 'VIP is full' and pg_temp.invoices_of('lost2') = 0 and pg_temp.n('ev') = '5/7/7', 'D11 and for two people when there is none, is kept whole for a Manager');
select pg_temp.check(not (pg_temp.call('owner', format('select public.event_vip_order_close_refunded(%L, %L, true)', (pg_temp.o('lost2')).id, 'VL560 refunded')) ? 'err') and pg_temp.n('ev') = '5/5/5', 'D11 closed as refunded, it holds no place');
-- PayNow and bank transfers: the money may be on its way, so they are kept.
select pg_temp.check(pg_temp.transfer('tr1', array['Wg']) @> '{"status": "needs_review"}' and (pg_temp.o('tr1')).review_reason ~ '^VIP is full' and not ((pg_temp.o('tr1')).review_reason ~ 'off sale') and pg_temp.n('ev') = '5/6/6', 'D12 a transfer reported when VIP is full is kept, and says VIP is full');
select pg_temp.check(pg_temp.make('manager', 'tr1') @> '{"status": "needs_review"}' and pg_temp.invoices_of('tr1') = 0, 'D12 no invoice is made for it');
select pg_temp.check(pg_temp.set_limit('manager', 'ev', 6) @> '{"people": 6, "left": 0}' and pg_temp.make('manager', 'tr1') @> '{"status": "invoiced"}' and pg_temp.n('ev') = '6/6/6', 'D12 with the limit raised it is invoiced');
select pg_temp.check(pg_temp.set_limit('manager', 'ev', 7) @> '{"left": 1}' and pg_temp.transfer('tr2', array['Wh']) @> '{"status": "recorded"}' and pg_temp.n('ev') = '6/7/7' and pg_temp.sale() = 'false', 'D13 a transfer waiting to be confirmed holds its place, and the website stops selling');
select pg_temp.check(not (pg_temp.call('manager', format('select public.event_vip_order_dismiss(%L, %L, true)', (pg_temp.o('tr2')).id, 'VL560 no money came')) ? 'err') and pg_temp.n('ev') = '6/6/6' and pg_temp.sale() = 'true', 'D13 dismissed, the place is free and VIP is on sale again');
-- A VIP cancelled on the website side frees the place and brings the free registration back.
select pg_temp.put('inv_d', (select i.id::text from public.invoices i join public.event_vip_order_people op on op.invoice_id = i.id where op.order_ref = (pg_temp.o('o6')).id));
select pg_temp.putx('i_d', pg_temp.tx('inv_d')::uuid);
select pg_temp.check(not (pg_temp.cancel('manager', 'i_d') ? 'err') and pg_temp.n('ev') = '5/5/5' and pg_temp.val(format('select source || ''/'' || status from public.event_guests where id = %L', (pg_temp.person_of('Wd')).free_guest_id)) = 'free/registered', 'D14 a website VIP cancelled frees the place, and their free registration is back');
-- Someone held for staff to match, paid meanwhile: their place is kept, and used once matched.
select pg_temp.check(pg_temp.set_limit('owner', 'ev', 6) @> '{"left": 1}' and pg_temp.reg('live', 'Wj', 2) @> '{"ok": true}' and (pg_temp.person_of('Wj')).match = 'held', 'D15 someone on another customer''s phone waits for staff to match them');
select pg_temp.check(pg_temp.checkout('o10', array['Wj']) @> '{"status": "ok"}' and pg_temp.paid('o10', array['Wj']) @> '{"status": "needs_review"}' and (pg_temp.o('o10')).waiting_for_match and pg_temp.n('ev') = '5/6/6', 'D15 paid before that, the payment waits and holds the place');
select pg_temp.check(not (pg_temp.call('manager', format('select public.event_registration_create_customer(%L, %L)', (pg_temp.person_of('Wj')).id, 'VL560 a different person')) ? 'err') and (pg_temp.o('o10')).status = 'invoiced' and pg_temp.n('ev') = '6/6/6', 'D15 made a customer, they are VIP in the place kept for them');
-- The same, while another payment waits past the limit: the one ahead is made VIP, and the one behind keeps waiting.
select pg_temp.check(pg_temp.set_limit('owner', 'ev', 7) @> '{"left": 1}' and pg_temp.reg('live', 'Wk', 2) @> '{"ok": true}' and pg_temp.reg('live', 'Wl', 121) @> '{"ok": true}' and pg_temp.paid('o11', array['Wk']) @> '{"status": "needs_review"}' and (pg_temp.o('o11')).waiting_for_match, 'D15 one place, and a payment for it that waits for a match');
select pg_temp.check(pg_temp.paid('o12', array['Wl']) @> '{"status": "needs_review"}' and (pg_temp.o('o12')).review_reason ~ '^VIP is full' and pg_temp.n('ev') = '6/8/8', 'D15 a second payment, a moment later, waits behind the first');
select pg_temp.check(pg_temp.make('manager', 'o12') @> '{"status": "needs_review"}' and pg_temp.invoices_of('o12') = 0, 'D15 the second does not get the first one''s place');
select pg_temp.check(not (pg_temp.call('manager', format('select public.event_registration_create_customer(%L, %L)', (pg_temp.person_of('Wk')).id, 'VL560 a different person')) ? 'err') and (pg_temp.o('o11')).status = 'invoiced' and pg_temp.n('ev') = '7/8/8', 'D15 the first is matched and is VIP, with the second still waiting');
select pg_temp.check(not (pg_temp.call('owner', format('select public.event_vip_order_close_refunded(%L, %L, true)', (pg_temp.o('o12')).id, 'VL560 refunded')) ? 'err') and pg_temp.n('ev') = '7/7/7', 'D15 the second is refunded');
select pg_temp.check(not (pg_temp.call('owner', format('select public.event_vip_order_close_refunded(%L, %L, false)', (pg_temp.o('o12')).id, 'VL560 not refunded after all')) ? 'err') and pg_temp.n('ev') = '7/8/8' and pg_temp.make('owner', 'o12') @> '{"status": "needs_review"}'
    and not (pg_temp.call('owner', format('select public.event_vip_order_close_refunded(%L, %L, true)', (pg_temp.o('o12')).id, 'VL560 refunded')) ? 'err') and pg_temp.n('ev') = '7/7/7', 'D15 opened again by mistake it waits again, and makes no invoice past the limit');
select pg_temp.putx('i_k', (select op.invoice_id from public.event_vip_order_people op where op.order_ref = (pg_temp.o('o11')).id));
select pg_temp.check(not (pg_temp.cancel('manager', 'i_k') ? 'err') and pg_temp.n('ev') = '6/6/6' and pg_temp.set_limit('owner', 'ev', 6) @> '{"left": 0}', 'D15 tidied');
-- The test key: the same answers, and nothing counted.
select pg_temp.check(pg_temp.reg('test', 'Ta', 301) @> '{"ok": true, "test": true}' and pg_temp.reg('test', 'Tb', 302) @> '{"ok": true}' and pg_temp.checkout('t1', array['Ta'], 'test') @> '{"status": "refused", "reason": "vip_off_sale", "test": true}', 'D16 with the test key a checkout at the limit is refused as a live one');
select pg_temp.check(pg_temp.set_limit('owner', 'ev', 7) @> '{"left": 1}' and pg_temp.checkout('t2', array['Ta', 'Tb'], 'test')->>'reason' = 'vip_off_sale' and pg_temp.checkout('t3', array['Ta'], 'test') @> '{"status": "ok", "test": true}' and pg_temp.n('ev') = '6/6/6', 'D16 two in one place are refused, one goes, and a test order takes no place');
-- Off sale, as before.
update public.event_ticket_options set is_active = false where id = pg_temp.fx('vip');
select pg_temp.check(pg_temp.sale() = 'false' and pg_temp.transfer('tr3', array['Wh']) @> '{"status": "needs_review"}' and (pg_temp.o('tr3')).review_reason = 'VIP is off sale', 'D17 a VIP ticket taken off sale reads as before, with places left');
update public.event_ticket_options set is_active = true where id = pg_temp.fx('vip');
select pg_temp.check(not (pg_temp.call('manager', format('select public.event_vip_order_dismiss(%L, %L, true)', (pg_temp.o('tr3')).id, 'VL560 tidy')) ? 'err'), 'D17 tidied');

-- ═════ E What stays as it was ═════
select pg_temp.check(pg_temp.n('ev') = '6/6/6' and jsonb_typeof(pg_temp.sell('staff', 'i_e', 'vip', jsonb_build_array(pg_temp.person('E Guest', 41)))) = 'string' and not (pg_temp.pay('staff', 'i_e') ? 'err')
    and pg_temp.n('ev') = '7/7/7' and pg_temp.places('owner', 'ev') @> '{"limit": 7, "left": 0}', 'E0 full again, the last one sold and paid at the counter');
select pg_temp.check((pg_temp.call('staff', format('select public.event_check_in(p_guest_id => %L, p_day => %L, p_attended => true, p_code => %L)', (pg_temp.person_of('Wa')).vip_guest_id, pg_temp.d(14), 'K7'))->>'check_in_code') = 'K7' and pg_temp.n('ev') = '7/7/7', 'E1 check-in works with the event full');
select pg_temp.check(not (pg_temp.correct('staff', 'i_e', jsonb_set(pg_temp.back('i_e'), '{0,attendees,0,phone}', to_jsonb(pg_temp.ph(42)))) ? 'err') and pg_temp.n('ev') = '7/7/7'
    and pg_temp.val(format('select g.phone || ''/'' || i.status || ''/'' || i.paid_amount from public.event_guests g join public.invoices i on i.id = g.invoice_id where g.id = %L', pg_temp.guest('i_e', 'E Guest'))) = pg_temp.ph(42) || '/paid/94.00', 'E1 a paid VIP invoice is corrected (a phone) with the event full');
select pg_temp.check(not (pg_temp.call('staff', format('select public.event_save_guest(%L::jsonb)', jsonb_build_object('event_id', pg_temp.fx('ev'), 'name', 'Free Again', 'days', jsonb_build_array(pg_temp.d(15))))) ? 'err'), 'E1 staff add a free guest with VIP full');
select pg_temp.check((select bool_and(jsonb_typeof(pg_temp.sell('staff', 'i_many' || n, 'other_vip', jsonb_build_array(pg_temp.person('Many ' || n, 200 + n), pg_temp.person('More ' || n, 230 + n)))) = 'string') from generate_series(1, 8) n) and pg_temp.n('other') = '16/16/16', 'E2 an event without a limit sells 16 VIPs, past any other event''s number');
select pg_temp.check(pg_temp.places('staff', 'other') @> '{"limit": null, "left": null, "people": 16}', 'E2 and shows none');
select pg_temp.check(pg_temp.set_limit('owner', 'ev', null) @> '{"limit": null}' and pg_temp.limit_is('ev') is null and pg_temp.sale() = 'true' and jsonb_typeof(pg_temp.sell('staff', 'i_after', 'vip', jsonb_build_array(pg_temp.person('E After', 40)))) = 'string' and pg_temp.n('ev') = '8/8/8', 'E3 the limit cleared, VIP sells as before');
select pg_temp.check(pg_temp.checkout('late2', array['Wi'], 'live', '71 minutes') @> '{"status": "ok"}' and (pg_temp.o('late2')).expires_at between now() - interval '2 minutes' and now(), 'E3 and a checkout that came late is answered as it was before 560: open, and over');
select pg_temp.check((select (select count(*) from public.affiliate_whatsapp_outbox) || '/' || (select count(*) from public.auth_email_deliveries) || '/' || (select count(*) from public.affiliate_email_codes) || '/' || (select count(*) from net.http_request_queue)) = pg_temp.tx('messages'), 'E4 nothing here sent or queued a message');
select pg_temp.check((select count(*) = 0 from public.event_vip_orders o where o.event_id = pg_temp.fx('ev') and not o.is_test and o.paid_at is not null and o.status not in ('invoiced', 'needs_review', 'dismissed')), 'E5 every payment taken has its invoices, or waits for a Manager, or was closed by one');

-- ═════ F The January seminar's own 10 (560 set it) ═════
select pg_temp.putx('jan', s.event_id) from public.event_web_settings s where s.code = 'JANUARY-JAN27';
select pg_temp.putx('jan_vip', s.vip_option_id), pg_temp.putx('jan_store', s.store_id) from public.event_web_settings s where s.code = 'JANUARY-JAN27';
select pg_temp.check(pg_temp.limit_is('jan') = 10, 'F1 the January seminar''s limit is 10');
update fx set v = pg_temp.fx('jan_store') where k = 'store';
select pg_temp.check((select bool_and(jsonb_typeof(pg_temp.sell('owner', 'j' || n, 'jan_vip', jsonb_build_array(pg_temp.person('Jan ' || chr(64 + n), 400 + n)))) = 'string')
    from generate_series(1, 10 - (select people from public.event_vip_count(pg_temp.fx('jan')))) n) and pg_temp.n('jan') = '10/10/10', 'F2 it takes 10 people, each on all three days');
select pg_temp.check((select count(distinct d.day) = 3 and count(*) = 30 from public.event_guest_days d join public.event_guests g on g.id = d.guest_id where g.event_id = pg_temp.fx('jan') and g.status = 'registered' and g.source = 'ticket'), 'F2 10 people are 30 seat-days: days are not what is counted');
select pg_temp.check(pg_temp.sell('owner', 'x', 'jan_vip', jsonb_build_array(pg_temp.person('Jan Eleven', 450)))->>'msg' ~ 'takes 10 VIP people in all, and this would make 11', 'F3 the 11th is refused');
select pg_temp.check(pg_temp.sell('owner', 'x', 'jan_vip', jsonb_build_array(pg_temp.person('Jan A (friend)', 401)))->>'msg' ~ 'this would make 11' and pg_temp.n('jan') = '10/10/10', 'F3 also on the phone of one of the 10, under the same name with a note in brackets');
select pg_temp.check(jsonb_typeof(pg_temp.sell('owner', 'j_again', 'jan_vip', jsonb_build_array(pg_temp.person('Jan A', 401)))) = 'string' and pg_temp.n('jan') = '10/10/10', 'F3 while a second ticket for one of the 10 is the same person');

\o
select case when count(*) = 0 then 'ALL PASSED' else 'FAILED: ' || string_agg(msg, ' ;; ' order by n) end as vip_limit_560 from failed;
do $$ begin if exists (select 1 from failed) then raise exception '% check(s) failed', (select count(*) from failed); end if; end $$;
