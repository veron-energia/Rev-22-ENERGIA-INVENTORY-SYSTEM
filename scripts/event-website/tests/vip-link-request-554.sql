-- "Already registered? Get VIP": a registered guest's own VIP link, emailed to the email they
-- registered with, asked for with their phone and email on the event's website (554; the owner,
-- 3 Dec 2026). The database side: event_web_vip_link_request.
--
--   G  Rights and pins: only the service role executes the function (SECURITY DEFINER, owner
--      postgres, search path public, pg_temp; 554's md5); no API role has any right on the two
--      tables, row level security on with no policy; the salt is one row of 64 hex characters;
--      without the salt the function raises and records nothing; the fingerprint after 554.
--   K  The key and the shape, as event_web_call: unknown, revoked, no website settings, a deleted
--      event (key left unrevoked): bad_key; another event's code: wrong_event; no request id;
--      a body outside the shape: invalid_request with the field's path. None is recorded.
--   M  A match: 'deliver' holds the email STORED on the registration (typed in another case, as a
--      Gmail variant with dots and a +tag, the phone with spaces), the person's own token, the
--      site and the event's title; the answer without 'deliver' is the public answer byte for
--      byte. A form of two on one phone and email: the one held (phone in use) gets no link until
--      staff make them a customer, then both links go in one email. At most 10 links.
--   N  No 'deliver', and the answer is the public answer byte for byte, for: a wrong email; a
--      wrong phone; an unreadable phone; another event's person; a test person with the live key
--      and a live person with the test key; a person closed by staff; one held under To match;
--      a paid VIP; a VIP payment waiting; a VIP refunded (VIP state not 'none'); taken off the
--      list; signed up again after being taken off (449); the event ended; the website Off; VIP
--      off sale; no Sync URL; a person with no email.
--   T  A test key: a test person gets 'deliver' (test: true) and no Audit Log row.
--   L  Limits, silent: the 4th try in an hour for a phone (tries that matched nothing count), and
--      for an email; the 6th in a day; the 31st email of a day for the event (tries that matched
--      nothing never count there); the key's 61st try in 10 minutes is too_many_requests with
--      retry_after_seconds and nothing recorded; another event's tries do not count.
--   R  The same request id again: one row, no second 'deliver'.
--   D  Records: the keys are the salted sha256 of the normalised phone and email; no column holds a
--      phone, an email or a token; person_ids only for an email; one Audit Log row per person for a
--      live email (as the acting profile, the store, no token, phone or email), none for a test key
--      or a try without an email; the caller's claims are as before; rows older than 30 days go.
--   U  scripts/event-website/undo-554.sql drops the function and both tables (fingerprint
--      80ed5418.../1489); a second undo refuses; 554 again makes the same.
--   B0, X (install mode) 554 refuses on other functions; 554 a second time refuses.
--
-- Disposable local database only; everything is rolled back. Every name is invented ("VL554 ..."),
-- emails @example.com (the one Gmail-shaped address, needed for the Gmail rule, is made up and
-- never sent to: nothing here sends email), phones the fictional +61 491 570 nnn. Run it on a copy
-- of production after 553 (it applies 554); with -v skip_install=1 where 554 is in (B0 and X
-- skipped).
--   psql -X -v ON_ERROR_STOP=1 -f scripts/event-website/tests/vip-link-request-554.sql
\set ON_ERROR_STOP on
begin;
-- 555 (a repeated registration gets no VIP link): where it is in, its UNDO goes first of all (this file
-- checks event_web_register's answers or md5s as they were before 555, or the function fingerprint).
select coalesce((select pg_get_functiondef(p.oid) like '%-- 555 (L24; the owner, 4 Dec 2026)%' from pg_proc p
                  where p.oid = to_regprocedure('public.event_web_register(uuid,jsonb)')), false) as t555_in \gset
\if :t555_in
\ir ../../event-website/undo-555.sql
\endif
set local lock_timeout = '10s';
set local statement_timeout = '600s';
create temp table failed(n serial, msg text);
create function pg_temp.check(ok boolean, msg text) returns void language plpgsql as
$$begin
  if ok is distinct from true then insert into failed(msg) values (msg); raise notice 'FAIL  %', msg;
  else raise notice 'PASS  %', msg; end if;
end$$;
create function pg_temp.fp() returns text language sql as
$$ select md5(string_agg(md5(pg_get_functiondef(p.oid)), '' order by p.oid::regprocedure::text)) || '/' || count(*)
     from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' $$;
create temp table fp0 as select pg_temp.fp() as f;
select to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)') is not null as had554 \gset
\if :{?skip_install}
\if :had554
\else
\echo 554 is not in: run without -v skip_install
select 1/0;
\endif
\set mode skip
\elif :had554
\echo 554 is already in: run with -v skip_install=1
select 1/0;
\else
\set mode install
\endif
select :'mode' = 'install' as by_us \gset

\if :by_us
-- ═════ B0 554 refuses on other functions ═════
savepoint b0;
create function public.t554_stray() returns int language sql as 'select 1';
\set ON_ERROR_STOP off
\ir ../../../supabase/554_already_registered_get_vip_link_by_email.sql
\set ON_ERROR_STOP on
rollback to savepoint b0;
select pg_temp.check(:'LAST_ERROR_MESSAGE' like '554: the functions are not production''s after 553%'
                     and to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)') is null
                     and to_regclass('public.event_vip_link_requests') is null,
  'B0 554 refuses on functions other than production''s after 553 and changes nothing: ' || :'LAST_ERROR_MESSAGE');
select pg_temp.check((select f from fp0) = '80ed54181bf73ddaf2b1d3c11cb2a0cf/1489',
  'B1 installed on production''s functions after 553 (80ed5418.../1489): ' || (select f from fp0));
\ir ../../../supabase/554_already_registered_get_vip_link_by_email.sql
\endif
set local search_path = public;

-- ═════ Helpers ═════
create temp table fx(k text primary key, v uuid);
create temp table tx(k text primary key, v text);
create function pg_temp.fx(key text) returns uuid language sql as $$ select v from fx where k = key $$;
create function pg_temp.tx(key text) returns text language sql as $$ select v from tx where k = key $$;
create function pg_temp.put(key text, val text) returns void language sql as
$$ insert into tx values (key, val) on conflict (k) do update set v = excluded.v $$;
create function pg_temp.putx(key text, val uuid) returns void language sql as
$$ insert into fx values (key, val) on conflict (k) do update set v = excluded.v $$;
create function pg_temp.as_user(key text) returns void language sql as
$$ select set_config('request.jwt.claim.sub', coalesce(pg_temp.fx(key)::text, ''), true),
          set_config('request.jwt.claim.role', 'authenticated', true) $$;
create function pg_temp.as_service() returns void language sql as
$$ select set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claim.role', 'service_role', true) $$;
create function pg_temp.err(q text) returns text language plpgsql as
$$begin execute q; return 'ok'; exception when others then return sqlstate || ' ' || sqlerrm; end$$;
create function pg_temp.d(n int) returns date language sql as $$ select public.sg_today() + n $$;
-- Fictional phones: +61 491 570 nnn, one block per run.
create function pg_temp.ph(n int) returns text language sql as
$$ select '+61491570' || lpad(((pg_temp.tx('phbase')::int + n) % 1000)::text, 3, '0') $$;
-- The same number as people type it: +61 491 570 nnn.
create function pg_temp.ph_spaced(n int) returns text language sql as
$$ select '+61 491 570 ' || lpad(((pg_temp.tx('phbase')::int + n) % 1000)::text, 3, '0') $$;
create function pg_temp.mail(tag text) returns text language sql as
$$ select 'vl554-' || lower(tag) || '-' || lower(pg_temp.tx('sfx')) || '@example.com' $$;
create function pg_temp.bid(prefix text, tag text) returns text language sql as
$$ select prefix || '-' || to_char(public.sg_today(), 'YYYYMMDD') || '-' || upper(substr(md5(pg_temp.tx('sfx') || prefix || tag), 1, 8)) $$;
create function pg_temp.person(pos int, first text, last text, phone text, email text) returns jsonb language sql as
$$ select jsonb_build_object('position', pos, 'first_name', first, 'last_name', last, 'phone', phone, 'email', email,
            'days', to_jsonb(array[pg_temp.d(7)]), 'vip', false) $$;
-- One website message through event_web_call (as the event-website function sends it).
create function pg_temp.call(key text, typ text, body jsonb, code_key text default 'code') returns jsonb
language plpgsql as $$
declare v jsonb; v_sub text := current_setting('request.jwt.claim.sub', true); v_role text := current_setting('request.jwt.claim.role', true);
begin
  perform pg_temp.as_service();
  v := public.event_web_call(pg_temp.tx('hash:' || key), case when typ in ('event_info','referral_info','person','sync') then null else gen_random_uuid() end,
                             typ, jsonb_build_object('type', typ, 'event', pg_temp.tx(code_key)) || body);
  perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
  perform set_config('request.jwt.claim.role', coalesce(v_role, ''), true);
  return v;
end $$;
-- One sign-up form; each person's id and token kept under <tag><position>.
create function pg_temp.reg(tag text, people jsonb, key text default 'live', code_key text default 'code') returns jsonb language plpgsql as $$
declare v jsonb; x jsonb;
begin
  v := pg_temp.call(key, 'register', jsonb_build_object('registration', jsonb_build_object(
         'registration_id', pg_temp.bid('REG', tag), 'submitted_at', now(), 'referral_code', null, 'people', people)), code_key);
  for x in select y from jsonb_array_elements(v->'people') y where y->>'person_id' is not null loop
    perform pg_temp.putx(tag || (x->>'position'), (x->>'person_id')::uuid);
    perform pg_temp.put('tok:' || tag || (x->>'position'), x->>'upgrade_token');
  end loop;
  return v;
end $$;
create function pg_temp.pp(tag text) returns public.event_registration_people language sql as
$$ select * from public.event_registration_people where id = pg_temp.fx(tag) $$;
create function pg_temp.checkout(tag text, person text) returns jsonb language sql as
$$ select pg_temp.call('live', 'vip_checkout', jsonb_build_object('order', jsonb_build_object(
     'order_id', pg_temp.bid('VIP', tag), 'upgrade_tokens', jsonb_build_array(pg_temp.tx('tok:' || person)),
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', pg_temp.mail('payer-' || tag), 'phone', null),
     'livemode', true, 'checkout_opened_at', now() - interval '3 minutes'))) $$;
create function pg_temp.paid(tag text, person text) returns jsonb language sql as
$$ select pg_temp.call('live', 'vip_paid', jsonb_build_object('payment', jsonb_build_object(
     'order_id', pg_temp.bid('VIP', tag), 'provider', 'hitpay',
     'payment_request_id', md5('rq' || tag || pg_temp.tx('sfx'))::uuid, 'payment_id', md5('py' || tag || pg_temp.tx('sfx'))::uuid,
     'amount_cents', 9400, 'currency', 'SGD', 'livemode', true, 'paid_at', now() - interval '1 minute',
     'upgrade_tokens', jsonb_build_array(pg_temp.tx('tok:' || person)),
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', pg_temp.mail('payer-' || tag), 'phone', null)))) $$;
-- THE CALL UNDER TEST, made as the edge function makes it: as the service role, by the key's hash,
-- with a request id. The key's hash and the code are read before the role changes.
create function pg_temp.vl(key text, phone text, email text, rid uuid default null, code_key text default 'code') returns jsonb
language plpgsql as $$
declare v jsonb; r uuid := coalesce(rid, gen_random_uuid()); h text := pg_temp.tx('hash:' || key); c text := pg_temp.tx(code_key);
  b jsonb;
begin
  perform pg_temp.put('rid', r::text);
  b := jsonb_build_object('type', 'vip_link_request', 'event', c,
         'request', jsonb_build_object('phone', phone, 'email', email, 'submitted_at', now()));
  execute 'set local role service_role';
  v := public.event_web_vip_link_request(h, r, b);
  execute 'reset role';
  return v;
end $$;
-- A raw call (any body, any request id), as the service role.
create function pg_temp.raw(key text, rid uuid, body jsonb) returns jsonb language plpgsql as $$
declare v jsonb; h text := pg_temp.tx('hash:' || key);
begin
  execute 'set local role service_role';
  v := public.event_web_vip_link_request(h, rid, body);
  execute 'reset role';
  return v;
end $$;
-- The row of the last call (by its request id).
create function pg_temp.last() returns public.event_vip_link_requests language sql as
$$ select * from public.event_vip_link_requests where request_id = pg_temp.tx('rid')::uuid $$;
create function pg_temp.n_rows() returns bigint language sql as $$ select count(*) from public.event_vip_link_requests $$;
create function pg_temp.pub(test boolean default false) returns jsonb language sql as
$$ select jsonb_build_object('ok', true, 'test', test, 'status', 'received') $$;
create function pg_temp.emailed(tag text) returns bigint language sql as
$$ select count(*) from public.audit_logs l where l.action = 'event_web_vip_link_emailed' and l.record_id = pg_temp.fx(tag) $$;
create function pg_temp.all_emailed() returns bigint language sql as
$$ select count(*) from public.audit_logs l where l.action = 'event_web_vip_link_emailed' $$;
-- Forget every try of an event (so a check's own limits start at nought).
create function pg_temp.forget(ev text default 'ev') returns void language sql as
$$ delete from public.event_vip_link_requests where event_id = pg_temp.fx(ev) $$;
-- A no-'deliver' case: answer, outcome and row in one string for the message.
create function pg_temp.said(v jsonb) returns text language sql as
$$ select coalesce(v::text, 'null') || ' / ' || coalesce((pg_temp.last()).outcome, 'no row') $$;

-- ═════ Fixtures ═════
do $$
declare sfx text := upper(substr(md5(random()::text || clock_timestamp()::text), 1, 6));
  u uuid; k text; st uuid; ev uuid; ev2 uuid; ev_bare uuid; src uuid; pm uuid; v1 uuid;
begin
  insert into tx values ('sfx', sfx), ('phbase', (floor(random() * 700))::int::text);
  foreach k in array array['owner', 'acting', 'manager'] loop
    u := gen_random_uuid();
    insert into auth.users(id, email) values (u, 'vl554-' || k || '-' || lower(sfx) || '@example.com');
    insert into profiles(id, full_name, email, role, is_active)
    values (u, 'VL554 ' || initcap(k) || ' ' || sfx, 'vl554-' || k || '-' || lower(sfx) || '@example.com',
            case k when 'manager' then 'manager' else 'owner' end::user_role, true);
    insert into fx values (k, u);
  end loop;
  insert into app_settings(id) values (true) on conflict (id) do nothing;
  perform set_config('request.jwt.claim.sub', pg_temp.fx('owner')::text, true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);
  insert into stores(name, code, country_code) values ('VL554 Van ' || sfx, 'VL554V' || sfx, 'SG') returning id into st;
  insert into fx values ('van', st);
  insert into user_store_assignments(user_id, store_id) values (pg_temp.fx('manager'), st);
  ev := public.event_save(jsonb_build_object('name', 'VL554 Christmas Seminar ' || sfx, 'daily_start', '09:00', 'daily_end', '19:00',
    'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(7)), jsonb_build_object('day', pg_temp.d(8))),
    'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', 'VIP', 'days_count', 2, 'price', 94))));
  ev2 := public.event_save(jsonb_build_object('name', 'VL554 Second Seminar ' || sfx, 'daily_start', '09:00', 'daily_end', '19:00',
    'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(7))), 'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', 'VIP', 'days_count', 1, 'price', 94))));
  ev_bare := public.event_save(jsonb_build_object('name', 'VL554 No Website ' || sfx, 'daily_start', '09:00', 'daily_end', '19:00',
    'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(7))), 'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', 'Entry', 'days_count', 1, 'price', 10))));
  insert into fx values ('ev', ev), ('ev2', ev2), ('ev_bare', ev_bare),
    ('vip', (select id from public.event_ticket_options where event_id = ev)),
    ('vip2', (select id from public.event_ticket_options where event_id = ev2));
  insert into customer_source_options(label, is_active, requires_details, sort_order)
  values ('VL554 Event ' || sfx, true, true, 9999) returning id into src;
  foreach k in array array['HitPay (online)', 'PayNow', 'Bank Transfer'] loop
    pm := null;
    select id into pm from public.payment_methods where lower(btrim(name)) = lower(k) and deleted_at is null order by created_at limit 1;
    if pm is null then insert into public.payment_methods(name, is_active) values (k, true) returning id into pm;
    else update public.payment_methods set is_active = true where id = pm; end if;
    insert into fx values (case k when 'PayNow' then 'paynow' when 'Bank Transfer' then 'bank' else 'hitpay' end, pm);
  end loop;
  insert into vouchers(name, code, voucher_kind, discount_amount, qty_type, selling_price, is_active)
  values ('VL554 $94 discount Voucher', 'VL554SAVE94' || sfx, 'fixed_discount', 94, 'unlimited', 94, true) returning id into v1;
  insert into voucher_store_prices(voucher_id, store_id, selling_price, available_at_store) values (v1, st, 94, true);
  perform public.event_web_settings_save(ev, jsonb_build_object('code', 'VL554-' || sfx, 'mode', 'live', 'venue', null,
     'store_id', st, 'acting_profile_id', pg_temp.fx('acting'), 'vip_option_id', pg_temp.fx('vip'),
     'vip_voucher_ids', jsonb_build_array(v1), 'gift_product_ids', '[]'::jsonb,
     'hitpay_payment_method_id', pg_temp.fx('hitpay'), 'paynow_payment_method_id', pg_temp.fx('paynow'),
     'bank_payment_method_id', pg_temp.fx('bank'), 'source_option_id', src,
     'source_details', 'Christmas Seminar (website)', 'sync_url', 'https://seminar.example.com/api/app/sync'));
  perform public.event_web_settings_save(ev2, jsonb_build_object('code', 'VL554B-' || sfx, 'mode', 'live', 'venue', null,
     'store_id', st, 'acting_profile_id', pg_temp.fx('acting'), 'vip_option_id', pg_temp.fx('vip2'),
     'vip_voucher_ids', jsonb_build_array(v1), 'gift_product_ids', '[]'::jsonb,
     'hitpay_payment_method_id', pg_temp.fx('hitpay'), 'paynow_payment_method_id', pg_temp.fx('paynow'),
     'bank_payment_method_id', pg_temp.fx('bank'), 'source_option_id', src,
     'source_details', 'Second Seminar (website)', 'sync_url', 'https://second.example.com/api/app/sync'));
  insert into tx values ('code', 'VL554-' || sfx), ('code2', 'VL554B-' || sfx);
  -- Customers whose phones the held people below share.
  insert into customers(full_name, phone, email) values ('Hilda Holder', pg_temp.ph(1), null) returning id into u;
  insert into fx values ('holder', u);
  insert into customers(full_name, phone, email) values ('Harold Holder', pg_temp.ph(2), null) returning id into u;
  insert into fx values ('holder2', u);
end $$;
do $$ declare r jsonb; begin
  perform pg_temp.as_user('owner');
  r := public.event_web_key_create(pg_temp.fx('ev'), 'live', 'Website production');
  insert into tx values ('hash:live', encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
  insert into fx values ('key:live', (r->>'key_id')::uuid);
  r := public.event_web_key_create(pg_temp.fx('ev'), 'live', 'Website second');
  insert into tx values ('hash:live2', encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
  insert into fx values ('key:live2', (r->>'key_id')::uuid);
  r := public.event_web_key_create(pg_temp.fx('ev'), 'test', 'Website preview');
  insert into tx values ('hash:test', encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
  insert into fx values ('key:test', (r->>'key_id')::uuid);
  r := public.event_web_key_create(pg_temp.fx('ev'), 'live', 'Revoked one');
  insert into tx values ('hash:revoked', encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
  perform public.event_web_key_revoke((r->>'key_id')::uuid, 'No longer used');
  r := public.event_web_key_create(pg_temp.fx('ev2'), 'live', 'Second website');
  insert into tx values ('hash:ev2', encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
  -- A key of an event with no website settings (only a hand-made row can be one).
  insert into tx values ('hash:bare', encode(extensions.digest('evk_live_' || md5(random()::text), 'sha256'), 'hex'));
  insert into public.event_web_keys(event_id, kind, key_hash, key_hint, label, created_by)
  values (pg_temp.fx('ev_bare'), 'live', pg_temp.tx('hash:bare'), 'evk_live_VL55…bare', 'No settings', pg_temp.fx('owner'));
  insert into tx values ('hash:unknown', encode(extensions.digest('evk_live_unknown_' || md5(random()::text), 'sha256'), 'hex'));
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claim.role', '', true);
end $$;
select pg_temp.check((pg_temp.call('live', 'event_info', '{}')->>'ok')::boolean
    and (pg_temp.call('live', 'event_info', '{}')->'event'->'vip'->>'on_sale')::boolean,
  'F the fixture event answers event_info, VIP on sale');

-- ═════ People ═════
select pg_temp.reg('fern', jsonb_build_array(pg_temp.person(1, 'Fern', 'Free', pg_temp.ph(10), pg_temp.mail('Fern'))));
select pg_temp.reg('gina', jsonb_build_array(pg_temp.person(1, 'Gina', 'Gmail', pg_temp.ph(11),
  'Vl554.Guest.' || lower(pg_temp.tx('sfx')) || '+seminar@gmail.com')));
-- A form of two on one phone and email: the second is held (the phone is the first one's now).
select pg_temp.reg('fam', jsonb_build_array(pg_temp.person(1, 'Mia', 'Family', pg_temp.ph(12), pg_temp.mail('fam')),
                                             pg_temp.person(2, 'Max', 'Family', pg_temp.ph(12), pg_temp.mail('fam'))));
select pg_temp.reg('otto', jsonb_build_array(pg_temp.person(1, 'Otto', 'Other', pg_temp.ph(13), pg_temp.mail('otto'))), 'ev2', 'code2');
select pg_temp.reg('tess', jsonb_build_array(pg_temp.person(1, 'Tess', 'Test', pg_temp.ph(14), pg_temp.mail('tess'))), 'test');
select pg_temp.reg('cleo', jsonb_build_array(pg_temp.person(1, 'Cleo', 'Closed', pg_temp.ph(1), pg_temp.mail('cleo'))));
select pg_temp.reg('hank', jsonb_build_array(pg_temp.person(1, 'Hank', 'Held', pg_temp.ph(2), pg_temp.mail('hank'))));
select pg_temp.reg('vera', jsonb_build_array(pg_temp.person(1, 'Vera', 'Vipson', pg_temp.ph(15), pg_temp.mail('vera'))));
select pg_temp.reg('pete', jsonb_build_array(pg_temp.person(1, 'Pete', 'Pending', pg_temp.ph(16), pg_temp.mail('pete'))));
select pg_temp.reg('rita', jsonb_build_array(pg_temp.person(1, 'Rita', 'Refunded', pg_temp.ph(17), pg_temp.mail('rita'))));
select pg_temp.reg('olga', jsonb_build_array(pg_temp.person(1, 'Olga', 'Off', pg_temp.ph(18), pg_temp.mail('olga'))));
select pg_temp.reg('sam', jsonb_build_array(pg_temp.person(1, 'Sam', 'Again', pg_temp.ph(19), pg_temp.mail('sam'))));
select pg_temp.reg('nell', jsonb_build_array(pg_temp.person(1, 'Nell', 'Noemail', pg_temp.ph(20), pg_temp.mail('nell'))));
select pg_temp.reg('evan', jsonb_build_array(pg_temp.person(1, 'Evan', 'Event', pg_temp.ph(21), pg_temp.mail('evan'))));
select pg_temp.as_user('owner');
select pg_temp.put('cleo_close', pg_temp.err(format('select public.event_registration_close(%L, %L)', pg_temp.fx('cleo1'), 'Not coming after all')));
select pg_temp.put('vera_co', pg_temp.checkout('v1', 'vera1')::text);
select pg_temp.put('vera_paid', pg_temp.paid('v1', 'vera1')::text);
select pg_temp.put('pete_co', pg_temp.checkout('p1', 'pete1')::text);
select pg_temp.put('rita_co', pg_temp.checkout('r1', 'rita1')::text);
select pg_temp.put('rita_paid', pg_temp.paid('r1', 'rita1')::text);
select pg_temp.as_user('manager');
select pg_temp.put('olga_off', pg_temp.err(format('select public.event_set_guest_cancelled(%L, true, %L)', (pg_temp.pp('olga1')).free_guest_id, 'Cannot come')));
select pg_temp.put('sam_off', pg_temp.err(format('select public.event_set_guest_cancelled(%L, true, %L)', (pg_temp.pp('sam1')).free_guest_id, 'Cannot come')));
select pg_temp.put('sam_again', pg_temp.reg('sam_again', jsonb_build_array(pg_temp.person(1, 'Sam', 'Again', pg_temp.ph(19), pg_temp.mail('sam'))))::text);
select set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claim.role', '', true);
-- Rita's VIP invoice refunded. Only the invoice's status is set here, as the refund flows leave it
-- (event_web_person_vip_state reads nothing else); the refund flows themselves are 450's.
update public.invoices i set status = 'refunded'
  from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
 where op.invoice_id = i.id and o.order_id = pg_temp.bid('VIP', 'r1');
-- Nell's registration keeps no email (an old row; the website always sends one).
update public.event_registration_people set email = null where id = pg_temp.fx('nell1');
select pg_temp.check((pg_temp.pp('fern1')).match <> 'closed' and public.event_web_person_vip_state(pg_temp.fx('fern1')) = 'none'
    and (pg_temp.pp('fam1')).match not in ('closed', 'held') and (pg_temp.pp('fam2')).match = 'held'
    and (pg_temp.pp('otto1')).event_id = pg_temp.fx('ev2') and (pg_temp.pp('tess1')).is_test and not (pg_temp.pp('fern1')).is_test
    and pg_temp.tx('cleo_close') = 'ok' and (pg_temp.pp('cleo1')).match = 'closed'
    and (pg_temp.pp('hank1')).match = 'held'
    and public.event_web_person_vip_state(pg_temp.fx('vera1')) = 'paid'
    and public.event_web_person_vip_state(pg_temp.fx('pete1')) = 'pending'
    and public.event_web_person_vip_state(pg_temp.fx('rita1')) = 'refunded'
    and (public.event_web_person_view(pg_temp.fx('rita1'))->>'can_upgrade')::boolean
    and pg_temp.tx('olga_off') = 'ok' and public.event_web_person_view(pg_temp.fx('olga1'))->>'reason' = 'cancelled'
    and pg_temp.tx('sam_off') = 'ok' and (pg_temp.pp('sam1')).signed_up_again_at is not null
    and (pg_temp.pp('sam1')).signed_up_again_resolved_at is null
    and (pg_temp.pp('nell1')).email is null
    and (public.event_web_person_view(pg_temp.fx('fern1'))->>'can_upgrade')::boolean,
  'P the people: Fern registered; Mia and Max on one form (Max held); Otto of the second event; Tess a test person; Cleo closed; '
  || 'Hank held; Vera paid VIP, Pete a payment waiting, Rita refunded (she could still upgrade); Olga taken off; Sam signed up again '
  || 'after being taken off (held); Nell with no email: ' || pg_temp.tx('vera_paid'));

-- ═════ G Rights and pins ═════
select pg_temp.check(has_function_privilege('service_role', 'public.event_web_vip_link_request(text,uuid,jsonb)', 'execute')
    and not has_function_privilege('authenticated', 'public.event_web_vip_link_request(text,uuid,jsonb)', 'execute')
    and not has_function_privilege('anon', 'public.event_web_vip_link_request(text,uuid,jsonb)', 'execute')
    and not exists (select 1 from pg_proc p, aclexplode(p.proacl) a
                     where p.oid = 'public.event_web_vip_link_request(text,uuid,jsonb)'::regprocedure and a.grantee = 0)
    and (select p.proacl::text from pg_proc p where p.oid = 'public.event_web_vip_link_request(text,uuid,jsonb)'::regprocedure)
        = '{postgres=X/postgres,service_role=X/postgres}',
  'G1 the function: the service role only (not signed-in logins, anon or PUBLIC)');
select pg_temp.check((select p.prosecdef and pg_get_userbyid(p.proowner) = 'postgres' and p.proconfig = array['search_path=public, pg_temp']
                        from pg_proc p where p.oid = 'public.event_web_vip_link_request(text,uuid,jsonb)'::regprocedure)
    and md5(pg_get_functiondef('public.event_web_vip_link_request(text,uuid,jsonb)'::regprocedure)) = '673e56356ebc96c2b2377b24076627c9'
    and (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'event_web_vip_link_request') = 1,
  'G2 SECURITY DEFINER, owner postgres, search path public, pg_temp; 554''s md5; one of its name');
select pg_temp.check(not has_table_privilege(g, ('public.' || t)::regclass, p), 'G3 ' || t || ': ' || g || ' has no ' || p)
  from unnest(array['event_vip_link_requests', 'event_vip_link_salt']) t, unnest(array['anon', 'authenticated', 'service_role']) g,
       unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN']) p;
select pg_temp.check((select bool_and(c.relrowsecurity) and count(*) = 2 from pg_class c
                       where c.oid in ('public.event_vip_link_requests'::regclass, 'public.event_vip_link_salt'::regclass))
    and not exists (select 1 from pg_policy p where p.polrelid in ('public.event_vip_link_requests'::regclass, 'public.event_vip_link_salt'::regclass))
    and (select string_agg(c.relacl::text, ',') from pg_class c
          where c.oid in ('public.event_vip_link_requests'::regclass, 'public.event_vip_link_salt'::regclass)) = '{postgres=arwdDxtm/postgres},{postgres=arwdDxtm/postgres}',
  'G4 both tables: row level security on, no policy, the owner''s alone');
select pg_temp.check((select count(*) from public.event_vip_link_salt) = 1
    and (select bool_and(x.id and x.salt ~ '^[0-9a-f]{64}$') from public.event_vip_link_salt x),
  'G5 the salt: one row, 64 hex characters');
create function pg_temp.read_as(r text, t text) returns text language plpgsql as $$
declare s text; m text;
begin
  begin
    execute format('set local role %I', r);
    execute format('select count(*) from public.%I', t);
    execute 'reset role';
    return 'ok';
  exception when others then
    get stacked diagnostics s = returned_sqlstate, m = message_text;
    execute 'reset role';
    return s || ' ' || m;
  end;
end $$;
select pg_temp.put('g6_anon', pg_temp.read_as('anon', 'event_vip_link_requests'));
select pg_temp.put('g6_auth', pg_temp.read_as('authenticated', 'event_vip_link_salt'));
select pg_temp.put('g6_svc', pg_temp.read_as('service_role', 'event_vip_link_requests'));
select pg_temp.check(pg_temp.tx('g6_anon') like '42501 %' and pg_temp.tx('g6_auth') like '42501 %' and pg_temp.tx('g6_svc') like '42501 %',
  'G6 reading the tables as anon, a signed-in login or the service role: 42501 ('
  || pg_temp.tx('g6_anon') || ' | ' || pg_temp.tx('g6_auth') || ' | ' || pg_temp.tx('g6_svc') || ')');
select pg_temp.check(pg_temp.fp() = 'ca25c4d6f2dcf902f527dfc582768b70/1490', 'G7 the function fingerprint after 554: ' || pg_temp.fp());
-- Without the salt the function raises (the edge function answers 503) and records nothing.
savepoint g8;
delete from public.event_vip_link_salt;
\set ON_ERROR_STOP off
select pg_temp.vl('live', pg_temp.ph(10), pg_temp.mail('Fern'));
\set ON_ERROR_STOP on
rollback to savepoint g8;
select :'LAST_ERROR_MESSAGE' as g8_err \gset
select pg_temp.check(:'g8_err' = '554: the salt (public.event_vip_link_salt) is missing, so no try can be counted'
    and pg_temp.n_rows() = 0 and (select count(*) from public.event_vip_link_salt) = 1,
  'G8 without the salt it raises and records nothing: ' || :'g8_err');

-- ═════ K The key and the shape ═════
select pg_temp.put('k_rid', gen_random_uuid()::text);
select pg_temp.check(pg_temp.vl('unknown', pg_temp.ph(10), pg_temp.mail('Fern')) = '{"ok": false, "error": "bad_key"}'::jsonb
    and pg_temp.vl('revoked', pg_temp.ph(10), pg_temp.mail('Fern')) = '{"ok": false, "error": "bad_key"}'::jsonb
    and pg_temp.vl('bare', pg_temp.ph(10), pg_temp.mail('Fern')) = '{"ok": false, "error": "bad_key"}'::jsonb
    and pg_temp.raw('unknown', gen_random_uuid(), 'null'::jsonb) = '{"ok": false, "error": "invalid_request", "field": "body"}'::jsonb
    and pg_temp.n_rows() = 0,
  'K1 an unknown key, a revoked one, a key of an event with no website settings: bad_key; nothing recorded');
-- A deleted event, its key left unrevoked (deleting the event revokes its keys: one is unrevoked by
-- hand, so the deleted event alone refuses it). Its website is switched Off first, as deleting asks.
select pg_temp.as_user('owner');
update public.event_web_settings set mode = 'off' where event_id = pg_temp.fx('ev2');
update public.events set deleted_at = now() where id = pg_temp.fx('ev2');
select set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claim.role', '', true);
update public.event_web_keys set revoked_at = null, revoked_by = null, revoked_reason = null where key_hash = pg_temp.tx('hash:ev2');
select pg_temp.put('k2', pg_temp.vl('ev2', pg_temp.ph(13), pg_temp.mail('otto'), null, 'code2')::text);
update public.events set deleted_at = null where id = pg_temp.fx('ev2');
update public.event_web_settings set mode = 'live' where event_id = pg_temp.fx('ev2');
select pg_temp.check(pg_temp.tx('k2')::jsonb = '{"ok": false, "error": "bad_key"}'::jsonb
    and (select revoked_at is null from public.event_web_keys where key_hash = pg_temp.tx('hash:ev2')) and pg_temp.n_rows() = 0,
  'K2 a key of a deleted event (left unrevoked): bad_key');
select pg_temp.check(pg_temp.vl('live', pg_temp.ph(10), pg_temp.mail('Fern'), null, 'code2') = '{"ok": false, "error": "wrong_event"}'::jsonb
    and pg_temp.n_rows() = 0,
  'K3 another event''s code with this key: wrong_event');
select pg_temp.check(pg_temp.raw('live', null, jsonb_build_object('type', 'vip_link_request', 'event', pg_temp.tx('code'),
                       'request', jsonb_build_object('phone', pg_temp.ph(10), 'email', pg_temp.mail('Fern'), 'submitted_at', now())))
                     = '{"ok": false, "error": "invalid_request", "field": "x-energia-request-id"}'::jsonb
    and pg_temp.n_rows() = 0,
  'K4 no request id: invalid_request, x-energia-request-id');
select pg_temp.check(x.answer = jsonb_build_object('ok', false, 'error', 'invalid_request', 'field', x.field), 'K5 ' || x.what || ': ' || x.answer::text)
  from (select v.what, v.field, pg_temp.raw('live', gen_random_uuid(), v.body) as answer
          from (values
            ('an array body', 'body', '[]'::jsonb),
            ('another type', 'type', jsonb_build_object('type', 'register', 'event', pg_temp.tx('code'), 'request', '{}'::jsonb)),
            ('no request', 'request', jsonb_build_object('type', 'vip_link_request', 'event', pg_temp.tx('code'))),
            ('a phone of letters', 'request.phone', jsonb_build_object('type', 'vip_link_request', 'event', pg_temp.tx('code'),
               'request', jsonb_build_object('phone', 'call me', 'email', pg_temp.mail('Fern')))),
            ('a phone as a number', 'request.phone', jsonb_build_object('type', 'vip_link_request', 'event', pg_temp.tx('code'),
               'request', jsonb_build_object('phone', 61491570000, 'email', pg_temp.mail('Fern')))),
            ('a phone too long', 'request.phone', jsonb_build_object('type', 'vip_link_request', 'event', pg_temp.tx('code'),
               'request', jsonb_build_object('phone', '+61 491 570 000 000 000', 'email', pg_temp.mail('Fern')))),
            ('an email without @', 'request.email', jsonb_build_object('type', 'vip_link_request', 'event', pg_temp.tx('code'),
               'request', jsonb_build_object('phone', pg_temp.ph(10), 'email', 'fern.example.com'))),
            ('no email', 'request.email', jsonb_build_object('type', 'vip_link_request', 'event', pg_temp.tx('code'),
               'request', jsonb_build_object('phone', pg_temp.ph(10))))) v(what, field, body)) x;
select pg_temp.check(pg_temp.n_rows() = 0, 'K6 none of K1-K5 recorded a try');
update public.event_web_keys set last_used_at = null where id = pg_temp.fx('key:live');
select pg_temp.vl('live', pg_temp.ph(99), pg_temp.mail('nobody'));
select pg_temp.check((select last_used_at is not null from public.event_web_keys where id = pg_temp.fx('key:live')),
  'K7 the key''s last use is noted, as event_web_call notes it');
select pg_temp.forget();

-- ═════ M A match ═════
select pg_temp.put('m1', pg_temp.vl('live', pg_temp.ph(10), pg_temp.mail('Fern'))::text);
select pg_temp.put('m1_rid', pg_temp.tx('rid'));
select pg_temp.check((pg_temp.tx('m1')::jsonb) - 'deliver' = pg_temp.pub()
    and ((pg_temp.tx('m1')::jsonb) - 'deliver')::text = '{"ok": true, "test": false, "status": "received"}'
    and (pg_temp.tx('m1')::jsonb)->'deliver' = jsonb_build_object('id', (pg_temp.last()).id, 'to', (pg_temp.pp('fern1')).email,
          'site_url', 'https://seminar.example.com', 'event_title', (select name from public.events where id = pg_temp.fx('ev')),
          'tokens', jsonb_build_array(pg_temp.tx('tok:fern1')))
    and (pg_temp.last()).outcome = 'queued' and (pg_temp.last()).person_ids = array[pg_temp.fx('fern1')]
    and not (pg_temp.last()).is_test and (pg_temp.last()).key_id = pg_temp.fx('key:live') and (pg_temp.last()).event_id = pg_temp.fx('ev'),
  'M1 Fern''s phone and email: deliver (her row''s id, her stored email, the site, the title, her own token); without it the public answer: '
  || pg_temp.tx('m1'));
select pg_temp.put('m2', pg_temp.vl('live', pg_temp.ph_spaced(10), upper(pg_temp.mail('Fern')))::text);
select pg_temp.check((pg_temp.tx('m2')::jsonb)->'deliver'->>'to' = (pg_temp.pp('fern1')).email
    and (pg_temp.pp('fern1')).email <> upper(pg_temp.mail('Fern'))
    and (pg_temp.tx('m2')::jsonb)->'deliver'->'tokens' = jsonb_build_array(pg_temp.tx('tok:fern1'))
    and (pg_temp.last()).outcome = 'queued',
  'M2 the phone typed with spaces and the email in capitals: a match, and the email goes to the STORED address ('
  || (pg_temp.pp('fern1')).email || '), not the typed one');
select pg_temp.put('m3', pg_temp.vl('live', pg_temp.ph(11), 'VL554GUEST' || upper(pg_temp.tx('sfx')) || '@googlemail.com')::text);
select pg_temp.check((pg_temp.tx('m3')::jsonb)->'deliver'->>'to' = (pg_temp.pp('gina1')).email
    and (pg_temp.pp('gina1')).email ilike 'vl554.guest.%+seminar@gmail.com'
    and (pg_temp.tx('m3')::jsonb)->'deliver'->'tokens' = jsonb_build_array(pg_temp.tx('tok:gina1')),
  'M3 a Gmail address typed without its dots and +tag, in capitals, as googlemail.com: the same inbox, and the link goes to the stored address ('
  || coalesce((pg_temp.pp('gina1')).email, '-') || '): ' || pg_temp.tx('m3'));
select pg_temp.put('m4', pg_temp.vl('live', pg_temp.ph(12), pg_temp.mail('fam'))::text);
select pg_temp.check((pg_temp.tx('m4')::jsonb)->'deliver'->'tokens' = jsonb_build_array(pg_temp.tx('tok:fam1'))
    and (pg_temp.last()).person_ids = array[pg_temp.fx('fam1')],
  'M4 a form of two on one phone and email: only Mia''s link while Max is held (phone in use): ' || pg_temp.tx('m4'));
select pg_temp.as_user('owner');
select pg_temp.put('m5_make', pg_temp.err(format('select public.event_registration_create_customer(%L, %L)', pg_temp.fx('fam2'), 'Her brother, same phone')));
select set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claim.role', '', true);
select pg_temp.put('m5', pg_temp.vl('live', pg_temp.ph(12), pg_temp.mail('fam'))::text);
select pg_temp.check(pg_temp.tx('m5_make') = 'ok' and (pg_temp.pp('fam2')).match not in ('closed', 'held')
    and (pg_temp.tx('m5')::jsonb)->'deliver'->'tokens' = jsonb_build_array(pg_temp.tx('tok:fam1'), pg_temp.tx('tok:fam2'))
    and (pg_temp.tx('m5')::jsonb)->'deliver'->>'to' = (pg_temp.pp('fam1')).email
    and (pg_temp.last()).person_ids = array[pg_temp.fx('fam1'), pg_temp.fx('fam2')],
  'M5 once staff made Max a customer: both links in one email, in the form''s order: ' || pg_temp.tx('m5_make'));
-- Eleven people on one phone and email (two forms): ten links at most.
select pg_temp.reg('big', (select jsonb_agg(pg_temp.person(i, 'Big' || chr(64 + i), 'Group', pg_temp.ph(30), pg_temp.mail('big')) order by i)
                             from generate_series(1, 10) i));
select pg_temp.reg('big_b', jsonb_build_array(pg_temp.person(1, 'Bigk', 'Group', pg_temp.ph(30), pg_temp.mail('big'))));
-- None waits under To match: the held ones are set as attached by staff (only the match is read here; a
-- phone may belong to 3 customers at most, so staff could not make all eleven customers).
update public.event_registration_people p set match = 'staff_attached', hold_reason = null
 where p.event_id = pg_temp.fx('ev') and p.phone_norm = pg_temp.ph(30) and p.match = 'held';
select pg_temp.put('m6', pg_temp.vl('live', pg_temp.ph(30), pg_temp.mail('big'))::text);
select pg_temp.check((select count(*) from public.event_registration_people p where p.event_id = pg_temp.fx('ev') and p.phone_norm = pg_temp.ph(30)
                        and p.match not in ('closed', 'held')) = 11
    and jsonb_array_length((pg_temp.tx('m6')::jsonb)->'deliver'->'tokens') = 10
    and cardinality((pg_temp.last()).person_ids) = 10
    and (select bool_and(t #>> '{}' in (select upgrade_token from public.event_registration_people where phone_norm = pg_temp.ph(30)))
           from jsonb_array_elements((pg_temp.tx('m6')::jsonb)->'deliver'->'tokens') t),
  'M6 eleven people on one phone and email: ten links, all theirs');

-- ═════ N No deliver: the public answer, byte for byte ═════
select pg_temp.forget();
create temp table n_cases(n serial, what text, outcome text, answer jsonb, row_outcome text, people uuid[]);
create function pg_temp.n_case(what text, expect text, key text, phone text, email text) returns void language plpgsql as $$
declare v jsonb;
begin
  v := pg_temp.vl(key, phone, email);
  insert into n_cases(what, outcome, answer, row_outcome, people) values (what, expect, v, (pg_temp.last()).outcome, (pg_temp.last()).person_ids);
end $$;
select pg_temp.n_case('N1 Fern''s phone with another email', 'no_match', 'live', pg_temp.ph(10), pg_temp.mail('Fern-other'));
select pg_temp.n_case('N2 Fern''s email with another phone', 'no_match', 'live', pg_temp.ph(98), pg_temp.mail('Fern'));
select pg_temp.n_case('N3 Fern''s number without its country code (unreadable)', 'no_match', 'live',
  '0' || substr(pg_temp.ph(10), 4), pg_temp.mail('Fern'));
select pg_temp.n_case('N4 Otto of the second event, with this event''s key', 'no_match', 'live', pg_temp.ph(13), pg_temp.mail('otto'));
select pg_temp.n_case('N5 Tess (a test person) with the live key', 'no_match', 'live', pg_temp.ph(14), pg_temp.mail('tess'));
select pg_temp.n_case('N6 Cleo, closed by staff', 'not_available', 'live', pg_temp.ph(1), pg_temp.mail('cleo'));
select pg_temp.n_case('N7 Hank, held under To match', 'not_available', 'live', pg_temp.ph(2), pg_temp.mail('hank'));
select pg_temp.n_case('N8 Vera, a paid VIP', 'not_available', 'live', pg_temp.ph(15), pg_temp.mail('vera'));
select pg_temp.n_case('N9 Pete, a VIP payment waiting', 'not_available', 'live', pg_temp.ph(16), pg_temp.mail('pete'));
select pg_temp.n_case('N10 Rita, VIP refunded (state not none, though her page would offer VIP)', 'not_available', 'live',
  pg_temp.ph(17), pg_temp.mail('rita'));
select pg_temp.n_case('N11 Olga, taken off the list', 'not_available', 'live', pg_temp.ph(18), pg_temp.mail('olga'));
select pg_temp.n_case('N12 Sam, signed up again after being taken off (449)', 'not_available', 'live', pg_temp.ph(19), pg_temp.mail('sam'));
select pg_temp.n_case('N13 Nell, whose registration keeps no email', 'no_match', 'live', pg_temp.ph(20), pg_temp.mail('nell'));
select pg_temp.n_case('N14 Fern with the test key', 'no_match', 'test', pg_temp.ph(10), pg_temp.mail('Fern'));
-- The event: website Off, VIP off sale, ended, no Sync URL (each put back after).
update public.event_web_settings set mode = 'off' where event_id = pg_temp.fx('ev');
select pg_temp.n_case('N15 Evan, the website switched Off', 'not_available', 'live', pg_temp.ph(21), pg_temp.mail('evan'));
update public.event_web_settings set mode = 'live' where event_id = pg_temp.fx('ev');
update public.event_ticket_options set is_active = false where id = pg_temp.fx('vip');
select pg_temp.forget();
select pg_temp.n_case('N16 Evan, the VIP ticket off sale', 'not_available', 'live', pg_temp.ph(21), pg_temp.mail('evan'));
update public.event_ticket_options set is_active = true where id = pg_temp.fx('vip');
update public.events set is_active = false where id = pg_temp.fx('ev');
select pg_temp.n_case('N17 Evan, the event off sale', 'not_available', 'live', pg_temp.ph(21), pg_temp.mail('evan'));
update public.events set is_active = true where id = pg_temp.fx('ev');
update public.event_days set day = day - 30 where event_id = pg_temp.fx('ev');
select pg_temp.forget();
select pg_temp.n_case('N18 Evan, the event ended', 'not_available', 'live', pg_temp.ph(21), pg_temp.mail('evan'));
update public.event_days set day = day + 30 where event_id = pg_temp.fx('ev');
update public.event_web_settings set sync_url = null where event_id = pg_temp.fx('ev');
select pg_temp.n_case('N19 Evan, no Sync URL (nowhere to link to)', 'no_site', 'live', pg_temp.ph(21), pg_temp.mail('evan'));
update public.event_web_settings set sync_url = 'https://seminar.example.com/api/app/sync' where event_id = pg_temp.fx('ev');
select pg_temp.check(c.answer::text = '{"ok": true, "test": ' || case when c.what like 'N14%' then 'true' else 'false' end || ', "status": "received"}'
    and c.row_outcome = c.outcome and c.people = '{}',
  c.what || ': the public answer, nothing more (recorded ' || coalesce(c.row_outcome, 'nothing') || '): ' || c.answer::text)
  from n_cases c order by c.n;
select pg_temp.forget();
select pg_temp.check((pg_temp.vl('live', pg_temp.ph(21), pg_temp.mail('evan'))->'deliver'->'tokens') = jsonb_build_array(pg_temp.tx('tok:evan1')),
  'N20 Evan, with everything put back: his link (so N15-N19 were the event''s state alone)');

-- ═════ T A test key ═════
select pg_temp.put('t_audit0', pg_temp.all_emailed()::text);
select pg_temp.put('t1', pg_temp.vl('test', pg_temp.ph(14), pg_temp.mail('tess'))::text);
select pg_temp.check((pg_temp.tx('t1')::jsonb) - 'deliver' = pg_temp.pub(true)
    and (pg_temp.tx('t1')::jsonb)->'deliver'->'tokens' = jsonb_build_array(pg_temp.tx('tok:tess1'))
    and (pg_temp.tx('t1')::jsonb)->'deliver'->>'to' = (pg_temp.pp('tess1')).email
    and (pg_temp.last()).is_test and (pg_temp.last()).key_id = pg_temp.fx('key:test') and (pg_temp.last()).outcome = 'queued'
    and pg_temp.all_emailed() = pg_temp.tx('t_audit0')::bigint,
  'T1 a test key and a test person: deliver (test: true) to her stored email; recorded as a test; no Audit Log row: ' || pg_temp.tx('t1'));

-- ═════ L Limits, silent ═════
select pg_temp.forget();
-- L1 a phone: three tries in an hour (none matched anything), then the right pair.
select pg_temp.vl('live', pg_temp.ph(10), pg_temp.mail('l1-' || i)) from generate_series(1, 3) i;
select pg_temp.put('l1', pg_temp.vl('live', pg_temp.ph(10), pg_temp.mail('Fern'))::text);
select pg_temp.check(pg_temp.tx('l1')::jsonb = pg_temp.pub() and (pg_temp.last()).outcome = 'phone_limit'
    and (select count(*) filter (where outcome = 'no_match') from public.event_vip_link_requests where event_id = pg_temp.fx('ev')) = 3,
  'L1 the 4th try in an hour for a phone (three that matched nothing before it): no deliver, the public answer (phone_limit): ' || pg_temp.tx('l1'));
select pg_temp.forget();
select pg_temp.vl('live', pg_temp.ph(900 + i), pg_temp.mail('Fern')) from generate_series(1, 3) i;
select pg_temp.put('l2', pg_temp.vl('live', pg_temp.ph(10), pg_temp.mail('Fern'))::text);
select pg_temp.check(pg_temp.tx('l2')::jsonb = pg_temp.pub() and (pg_temp.last()).outcome = 'email_limit',
  'L2 the 4th try in an hour for an email: no deliver (email_limit): ' || pg_temp.tx('l2'));
select pg_temp.forget();
-- L3 a day: three tries 2 hours ago, two now (allowed), the 6th refused.
select pg_temp.vl('live', pg_temp.ph(10), pg_temp.mail('l3-' || i)) from generate_series(1, 3) i;
update public.event_vip_link_requests set created_at = created_at - interval '2 hours' where event_id = pg_temp.fx('ev');
select pg_temp.put('l3a', pg_temp.vl('live', pg_temp.ph(10), pg_temp.mail('Fern'))::text);
select pg_temp.put('l3b', pg_temp.vl('live', pg_temp.ph(10), pg_temp.mail('l3-4'))::text);
select pg_temp.put('l3c', pg_temp.vl('live', pg_temp.ph(10), pg_temp.mail('Fern'))::text);
select pg_temp.check((pg_temp.tx('l3a')::jsonb) ? 'deliver' and pg_temp.tx('l3c')::jsonb = pg_temp.pub()
    and (pg_temp.last()).outcome = 'phone_limit',
  'L3 the 6th try in a day for a phone (3 two hours ago, 2 since): no deliver; the 4th, within the hour''s 3, went: ' || pg_temp.tx('l3c'));
select pg_temp.forget();
-- L4 the day's emails for the event: 40 tries that matched nothing do not count; 30 emails do.
insert into public.event_vip_link_requests(event_id, key_id, request_id, is_test, phone_key, email_key, outcome)
select pg_temp.fx('ev'), pg_temp.fx('key:live'), gen_random_uuid(), false, md5('p' || i) || md5('q' || i), md5('e' || i) || md5('f' || i), 'no_match'
  from generate_series(1, 40) i;
select pg_temp.put('l4a', pg_temp.vl('live', pg_temp.ph(10), pg_temp.mail('Fern'))::text);
insert into public.event_vip_link_requests(event_id, key_id, request_id, is_test, phone_key, email_key, outcome, person_ids, created_at)
select pg_temp.fx('ev'), pg_temp.fx('key:test'), gen_random_uuid(), true, md5('p' || i) || md5('r' || i), md5('e' || i) || md5('g' || i), 'queued',
       array[pg_temp.fx('tess1')], now() - interval '23 hours'
  from generate_series(1, 29) i;
select pg_temp.put('l4b', pg_temp.vl('live', pg_temp.ph(21), pg_temp.mail('evan'))::text);
select pg_temp.check((pg_temp.tx('l4a')::jsonb) ? 'deliver' and pg_temp.tx('l4b')::jsonb = pg_temp.pub()
    and (pg_temp.last()).outcome = 'day_limit',
  'L4 the 31st email of a day for the event (test and live alike) is not sent (day_limit); 40 tries that matched nothing did not count: '
  || pg_temp.tx('l4b'));
update public.event_vip_link_requests set created_at = now() - interval '25 hours' where event_id = pg_temp.fx('ev') and outcome = 'queued' and is_test;
select pg_temp.check(pg_temp.vl('live', pg_temp.ph(21), pg_temp.mail('evan')) ? 'deliver',
  'L5 a day later (the 29 older than 24 hours): Evan''s link goes');
select pg_temp.forget();
-- L6 the key's budget: 60 tries in 10 minutes from one key.
insert into public.event_vip_link_requests(event_id, key_id, request_id, is_test, phone_key, email_key, outcome, created_at)
select pg_temp.fx('ev'), pg_temp.fx('key:live2'), gen_random_uuid(), false, md5('k' || i) || md5('l' || i), md5('m' || i) || md5('n' || i), 'no_match',
       now() - interval '2 minutes'
  from generate_series(1, 60) i;
select pg_temp.put('l6_n', pg_temp.n_rows()::text);
select pg_temp.put('l6', pg_temp.vl('live2', pg_temp.ph(10), pg_temp.mail('Fern'))::text);
select pg_temp.check((pg_temp.tx('l6')::jsonb) - 'retry_after_seconds' = '{"ok": false, "error": "too_many_requests"}'::jsonb
    and ((pg_temp.tx('l6')::jsonb)->>'retry_after_seconds')::int between 470 and 485
    and pg_temp.n_rows() = pg_temp.tx('l6_n')::bigint and pg_temp.last() is null,
  'L6 the key''s 61st try in 10 minutes: too_many_requests, retry after ~8 minutes, nothing recorded: ' || pg_temp.tx('l6'));
select pg_temp.check(pg_temp.vl('live', pg_temp.ph(10), pg_temp.mail('Fern')) ? 'deliver',
  'L7 another key of the same event has its own budget');
update public.event_vip_link_requests set created_at = now() - interval '11 minutes' where key_id = pg_temp.fx('key:live2');
select pg_temp.check(pg_temp.vl('live2', pg_temp.ph(21), pg_temp.mail('evan')) ? 'deliver',
  'L8 the 60 older than 10 minutes: the key answers again');
select pg_temp.forget();
-- L9 another event's tries with the same phone and email do not count here.
select pg_temp.vl('ev2', pg_temp.ph(10), pg_temp.mail('Fern'), null, 'code2') from generate_series(1, 5);
select pg_temp.check(pg_temp.vl('live', pg_temp.ph(10), pg_temp.mail('Fern')) ? 'deliver'
    and (select count(*) from public.event_vip_link_requests where event_id = pg_temp.fx('ev2')) = 5,
  'L9 five tries for the same phone and email on another event: this event''s link still goes');
select pg_temp.forget(); select pg_temp.forget('ev2');

-- ═════ R The same request again ═════
select pg_temp.put('r_rid', gen_random_uuid()::text);
select pg_temp.put('r1', pg_temp.vl('live', pg_temp.ph(10), pg_temp.mail('Fern'), pg_temp.tx('r_rid')::uuid)::text);
select pg_temp.put('r2', pg_temp.vl('live', pg_temp.ph(10), pg_temp.mail('Fern'), pg_temp.tx('r_rid')::uuid)::text);
select pg_temp.put('r3', pg_temp.vl('live', pg_temp.ph(21), pg_temp.mail('evan'), pg_temp.tx('r_rid')::uuid)::text);
select pg_temp.check((pg_temp.tx('r1')::jsonb) ? 'deliver' and pg_temp.tx('r2')::jsonb = pg_temp.pub() and pg_temp.tx('r3')::jsonb = pg_temp.pub()
    and (select count(*) from public.event_vip_link_requests where request_id = pg_temp.tx('r_rid')::uuid) = 1,
  'R1 the same request id again (a retry of one press), even with another body: one row, no second deliver');
select pg_temp.check((pg_temp.vl('live2', pg_temp.ph(21), pg_temp.mail('evan'), pg_temp.tx('r_rid')::uuid)) ? 'deliver',
  'R2 the same request id from another key is that key''s own request');
select pg_temp.forget();

-- ═════ D Records ═════
select pg_temp.put('d_audit0', pg_temp.all_emailed()::text);
select pg_temp.put('d_sub', 'd0d0d0d0-1111-4222-8333-944445555666');
select set_config('request.jwt.claim.sub', pg_temp.tx('d_sub'), true);
select pg_temp.put('d1', pg_temp.vl('live', pg_temp.ph(10), pg_temp.mail('Fern'))::text);
select pg_temp.check(current_setting('request.jwt.claim.sub', true) = pg_temp.tx('d_sub'),
  'D1 the caller''s claims are as they were after the Audit Log row (written as the acting profile)');
select set_config('request.jwt.claim.sub', '', true);
select pg_temp.check((select l.changed_by = pg_temp.fx('acting') and l.table_name = 'event_registration_people' and l.module = 'events'
                             and l.store_id = pg_temp.fx('van') and l.old_data is null
                             and l.new_data = jsonb_build_object('event_id', pg_temp.fx('ev'), 'person_id', pg_temp.fx('fern1'),
                                   'free_guest_id', (pg_temp.pp('fern1')).free_guest_id, 'vip_guest_id', null, 'position', 1,
                                   'request', (pg_temp.last()).id)
                             and position(pg_temp.tx('tok:fern1') in l::text) = 0 and l::text !~ 'vip_[a-z2-7]{26}'
                             and position(substr(pg_temp.ph(10), 2) in l::text) = 0 and position('@' in l::text) = 0
                        from public.audit_logs l where l.action = 'event_web_vip_link_emailed' and l.new_data->>'request' = (pg_temp.last()).id::text)
    and pg_temp.all_emailed() - pg_temp.tx('d_audit0')::bigint = 1,
  'D2 a live email: one Audit Log row (as the acting profile, the store, the person, her guest record, the request); no token, phone or email');
select pg_temp.put('d3_audit', pg_temp.all_emailed()::text);
select pg_temp.vl('live', pg_temp.ph(21), pg_temp.mail('nobody-d3'));
select pg_temp.vl('test', pg_temp.ph(14), pg_temp.mail('tess'));
select pg_temp.vl('live', pg_temp.ph(12), pg_temp.mail('fam'));
select pg_temp.check(pg_temp.all_emailed() - pg_temp.tx('d3_audit')::bigint = 2
    and (select count(*) from public.audit_logs l where l.action = 'event_web_vip_link_emailed' and l.new_data->>'request' = (pg_temp.last()).id::text) = 2,
  'D3 no Audit Log row for a try that matched nothing or for a test key; one per person for the family''s email (two)');
-- Everything this file recorded: no phone, email, name or token, in any form.
select pg_temp.check(not exists (
    select 1 from public.event_vip_link_requests q, (values (substr(pg_temp.ph(10), 2)), (substr(pg_temp.ph(14), 2)), (pg_temp.mail('Fern')),
                                                            ('@'), ('Fern'), ('vip_')) v(s)
     where position(lower(v.s) in lower(row_to_json(q)::text)) > 0)
    and (select bool_and(q.phone_key ~ '^[0-9a-f]{64}$' and q.email_key ~ '^[0-9a-f]{64}$') from public.event_vip_link_requests q)
    and (select count(*) from public.event_vip_link_requests) > 0,
  'D4 no row holds a phone, an email, a name or a token; the keys are 64 hex');
select pg_temp.check((select bool_and(q.phone_key = encode(sha256(convert_to(s.salt || '|phone|' || pg_temp.ph(10), 'UTF8')), 'hex')
                                      and q.email_key = encode(sha256(convert_to(s.salt || '|email|' || public.customer_email_match_key(pg_temp.mail('Fern')), 'UTF8')), 'hex'))
                        from public.event_vip_link_requests q, public.event_vip_link_salt s
                       where q.request_id = (select request_id from public.event_vip_link_requests x
                                              where x.event_id = pg_temp.fx('ev') and x.person_ids = array[pg_temp.fx('fern1')] limit 1))
    and (select count(distinct phone_key) from public.event_vip_link_requests where event_id = pg_temp.fx('ev')) >= 2,
  'D5 the keys are the salted sha256 of the normalised phone and email (not the bare value''s)');
select pg_temp.check((select bool_and((q.outcome = 'queued') = (cardinality(q.person_ids) >= 1)) from public.event_vip_link_requests q),
  'D6 person ids only on a row that sent an email');
insert into public.event_vip_link_requests(event_id, key_id, request_id, is_test, phone_key, email_key, outcome, created_at)
select pg_temp.fx('ev'), pg_temp.fx('key:live'), gen_random_uuid(), false, md5('o' || i) || md5('p' || i), md5('o' || i) || md5('q' || i), 'no_match',
       now() - interval '31 days'
  from generate_series(1, 5) i;
select pg_temp.vl('live', pg_temp.ph(97), pg_temp.mail('d7'));
select pg_temp.check((select count(*) from public.event_vip_link_requests where created_at < now() - interval '30 days') = 0,
  'D7 rows older than 30 days go at the next try');

-- ═════ U Undo, and 554 again ═════
-- (Results are kept in psql variables: rolling back to u0 also takes back rows written after it.)
-- pg_temp.last() returns the table's row type, so the undo would refuse while it is there (U0).
savepoint u_dep;
\set ON_ERROR_STOP off
\ir ../undo-554.sql
\set ON_ERROR_STOP on
rollback to savepoint u_dep;
select pg_temp.check(:'LAST_ERROR_MESSAGE' = 'undo 554: something else depends on the two tables; re-read them first. Nothing was changed.'
    and to_regclass('public.event_vip_link_requests') is not null,
  'U0 the undo refuses while something depends on a table (here a function returning its row type): ' || :'LAST_ERROR_MESSAGE');
drop function pg_temp.said(jsonb);
drop function pg_temp.last();
savepoint u0;
\ir ../undo-554.sql
select to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)') is null
       and to_regclass('public.event_vip_link_requests') is null and to_regclass('public.event_vip_link_salt') is null
       and pg_temp.fp() = '80ed54181bf73ddaf2b1d3c11cb2a0cf/1489' as u1_ok, pg_temp.fp() as u1_fp \gset
savepoint u1;
\set ON_ERROR_STOP off
\ir ../undo-554.sql
\set ON_ERROR_STOP on
rollback to savepoint u1;
select :'LAST_ERROR_MESSAGE' as u2_err \gset
\ir ../../../supabase/554_already_registered_get_vip_link_by_email.sql
select pg_temp.fp() = 'ca25c4d6f2dcf902f527dfc582768b70/1490'
       and (select count(*) from public.event_vip_link_salt) = 1 and pg_temp.n_rows() = 0 as u3_ok \gset
rollback to savepoint u0;
select pg_temp.check(:'u1_ok'::boolean,
  'U1 undo-554 drops the function and both tables; the fingerprint is production''s after 553: ' || :'u1_fp');
select pg_temp.check(:'u2_err' like 'undo 554: 554 is not in on this database%', 'U2 a second undo refuses: ' || :'u2_err');
select pg_temp.check(:'u3_ok'::boolean, 'U3 554 after the undo makes the same again (a new salt, no rows)');
select pg_temp.check(pg_temp.n_rows() > 0 and to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)') is not null,
  'U4 (rolled back to before the undo)');

\if :by_us
-- ═════ X 554 a second time ═════
savepoint x1;
\set ON_ERROR_STOP off
\ir ../../../supabase/554_already_registered_get_vip_link_by_email.sql
\set ON_ERROR_STOP on
rollback to savepoint x1;
select pg_temp.check(:'LAST_ERROR_MESSAGE' = '554 is already in on this database; nothing was changed.', 'X1 554 a second time refuses: ' || :'LAST_ERROR_MESSAGE');
\else
\echo NOTE  B0, B1 and X are skipped (554 was not installed by this file)
\endif

do $$ declare v_failed int; begin
  select count(*) into v_failed from failed;
  if v_failed > 0 then raise exception '% check(s) failed: %', v_failed, (select string_agg(msg, '; ' order by n) from failed); end if;
  raise notice 'All 554 checks passed.';
end $$;
rollback;
