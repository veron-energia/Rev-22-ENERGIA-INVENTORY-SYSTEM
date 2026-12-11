-- A repeated registration on the event website gets back no VIP link and nothing else of the person
-- (555; audit finding L24; the owner, 4 Dec 2026). The database side: event_web_register, called as
-- the event-website edge function calls it (event_web_call, as the service role, by the key's hash,
-- with a request id).
--
--   A  A live key. Ann registers (her own person_id, token, days, VIP state 'none'). The same phone,
--      the same name words and the email she registered with (typed in another case) again, asking
--      another day: already_registered, and the row is exactly { position, person_id: null,
--      upgrade_token: null, days: null, already_registered: true, vip: null }; her days are added
--      (and her free guest's days); no second record, no second guest. With another email: the same
--      row, and no day added. The two rows are equal. A form of two (Ann again, Bob new): Ann's row
--      as above, Bob his own person_id, token, days and VIP state 'none'.
--   H  449's hold: Olga taken off the list signs up again with her email: the row as above, the hold
--      opens (signed_up_again_at, the days asked, the audit row 'opened'); again while held: the row
--      as above, the same hold with the days added (the audit row 'updated').
--   V  A paid VIP signs up again with her email: the row as above (no VIP state either), her days
--      added.
--   C  Someone closed by staff signs up again: a new person with their own person_id and token, as
--      before (not already registered).
--   T  A test key: the same for a test person (the row as above, the days added; another email the
--      same row); a new test person gets their own token; the live key does not see test people.
--   R  The same request id again answers the same; the same form under a new request id answers its
--      stored answer: the row as above.
--   S  Stored: for every repeated registration made here after 555, event_registrations.answer and
--      event_web_requests.response are the answer returned, hold no token, person_id, days or VIP
--      state for an already registered person, and no token or id of anyone registered before it.
--   O  Old answers are not rewritten: a repeat answered before 555 (undo-555 in a savepoint) keeps
--      its token in both places after 555 is installed again, and a resend of that old form
--      answers what it answered then.
--   Y  Byte for byte: the same repeated registrations (live and test keys, with the email registered
--      with and another, a hold opened and updated, a paid VIP, a closed person, a form of two) leave
--      the same rows, guest days and audit entries with 555 as without it (undo-555 in a savepoint),
--      and the same answers apart from the four fields 555 empties.
--   G  event_web_register's grants as before (the service role alone), SECURITY DEFINER, owner
--      postgres, search path public, pg_temp; 555's AFTER md5; the fingerprint after 555.
--   B0 (install mode) 555 refuses on functions other than production's after 554.
--   U  (install mode) the undo refuses an event_web_register that is not 555's, puts it back
--      (fingerprint ca25c4d6.../1490); a second undo refuses; 555 again makes the same.
--   X  (install mode) 555 a second time refuses.
--
-- Disposable local database only; everything is rolled back. Every name is invented ("RR555 ..."),
-- emails @example.com, phones the fictional +61 491 570 nnn. Run it on a copy of production after
-- 554 (it applies 555); with -v skip_install=1 where 555 is in (B0, U and X skipped).
--   psql -X -v ON_ERROR_STOP=1 -f scripts/event-website/tests/repeat-registration-no-link-555.sql
\set ON_ERROR_STOP on
begin;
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
select pg_get_functiondef('public.event_web_register(uuid,jsonb)'::regprocedure) like '%-- 555 (L24; the owner, 4 Dec 2026)%' as had555 \gset
\if :{?skip_install}
\if :had555
\else
\echo 555 is not in: run without -v skip_install
select 1/0;
\endif
\set mode skip
\elif :had555
\echo 555 is already in: run with -v skip_install=1
select 1/0;
\else
\set mode install
\endif
select :'mode' = 'install' as by_us \gset

\if :by_us
-- ═════ B0 555 refuses on other functions ═════
savepoint b0;
create function public.t555_stray() returns int language sql as 'select 1';
\set ON_ERROR_STOP off
\ir ../../../supabase/555_a_repeated_registration_gets_no_vip_link.sql
\set ON_ERROR_STOP on
rollback to savepoint b0;
select pg_temp.check(:'LAST_ERROR_MESSAGE' like '555: the functions are not production''s after 554%'
                     and md5(pg_get_functiondef('public.event_web_register(uuid,jsonb)'::regprocedure)) = 'b6a5f51e29f10d60d24a9c35c9f893b8',
  'B0 555 refuses on functions other than production''s after 554 and changes nothing: ' || :'LAST_ERROR_MESSAGE');
select pg_temp.check((select f from fp0) = 'ca25c4d6f2dcf902f527dfc582768b70/1490',
  'B1 installed on production''s functions after 554 (ca25c4d6.../1490): ' || (select f from fp0));
\ir ../../../supabase/555_a_repeated_registration_gets_no_vip_link.sql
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
create function pg_temp.dd(variadic n int[]) returns jsonb language sql as
$$ select jsonb_agg(to_jsonb(public.sg_today() + x) order by x) from unnest(n) x $$;
-- Fictional phones: +61 491 570 nnn, one block per run.
create function pg_temp.ph(n int) returns text language sql as
$$ select '+61491570' || lpad(((pg_temp.tx('phbase')::int + n) % 1000)::text, 3, '0') $$;
create function pg_temp.mail(tag text) returns text language sql as
$$ select 'rr555-' || lower(tag) || '-' || lower(pg_temp.tx('sfx')) || '@example.com' $$;
create function pg_temp.bid(prefix text, tag text) returns text language sql as
$$ select prefix || '-' || to_char(public.sg_today(), 'YYYYMMDD') || '-' || upper(substr(md5(pg_temp.tx('sfx') || prefix || tag), 1, 8)) $$;
create function pg_temp.person(pos int, first text, last text, phone text, email text, days jsonb default null) returns jsonb language sql as
$$ select jsonb_build_object('position', pos, 'first_name', first, 'last_name', last, 'phone', phone, 'email', email,
            'days', coalesce(days, to_jsonb(array[pg_temp.d(7)])), 'vip', false) $$;
-- The row 555 answers for an already registered person (as 436 always answered under another email).
create function pg_temp.bare(pos int) returns jsonb language sql as
$$ select jsonb_build_object('position', pos, 'person_id', null, 'upgrade_token', null, 'days', null,
                             'already_registered', true, 'vip', null) $$;
-- A raw register message through event_web_call, as the service role (any request id, form id, time).
create function pg_temp.call_reg(key text, rid uuid, regtag text, submitted timestamptz, people jsonb) returns jsonb language plpgsql as $$
declare v jsonb;
  v_sub text := current_setting('request.jwt.claim.sub', true); v_role text := current_setting('request.jwt.claim.role', true);
begin
  perform pg_temp.as_service();
  v := public.event_web_call(pg_temp.tx('hash:' || key), rid, 'register', jsonb_build_object('type', 'register', 'event', pg_temp.tx('code'),
         'registration', jsonb_build_object('registration_id', pg_temp.bid('REG', regtag), 'submitted_at', submitted,
                                            'referral_code', null, 'people', people)));
  perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
  perform set_config('request.jwt.claim.role', coalesce(v_role, ''), true);
  return v;
end $$;
-- One sign-up form through event_web_call, as the edge function sends it; its request id is kept under
-- rid:<tag>, each NEW person's id and token under <tag><position>.
create function pg_temp.reg(tag text, people jsonb, key text default 'live', rid uuid default null) returns jsonb language plpgsql as $$
declare v jsonb; x jsonb; r uuid := coalesce(rid, gen_random_uuid());
begin
  perform pg_temp.put('rid:' || tag, r::text);
  v := pg_temp.call_reg(key, r, tag, date_trunc('day', now()), people);
  for x in select y from jsonb_array_elements(v->'people') y where y->>'person_id' is not null loop
    perform pg_temp.putx(tag || (x->>'position'), (x->>'person_id')::uuid);
    perform pg_temp.put('tok:' || tag || (x->>'position'), x->>'upgrade_token');
  end loop;
  perform pg_temp.put('ans:' || tag, v::text);
  return v;
end $$;
create function pg_temp.ans(tag text) returns jsonb language sql as $$ select pg_temp.tx('ans:' || tag)::jsonb $$;
create function pg_temp.row1(tag text, pos int default 1) returns jsonb language sql as
$$ select y from jsonb_array_elements(pg_temp.ans(tag)->'people') y where (y->>'position')::int = pos $$;
create function pg_temp.pp(tag text) returns public.event_registration_people language sql as
$$ select * from public.event_registration_people where id = pg_temp.fx(tag) $$;
create function pg_temp.gdays(tag text) returns jsonb language sql as
$$ select coalesce(jsonb_agg(to_jsonb(gd.day) order by gd.day), '[]') from public.event_guest_days gd
    where gd.guest_id = (pg_temp.pp(tag)).free_guest_id $$;
create function pg_temp.n_people(p_phone text, p_test boolean default false) returns bigint language sql as
$$ select count(*) from public.event_registration_people p where p.event_id = pg_temp.fx('ev') and p.phone_norm = p_phone and p.is_test = p_test $$;
create function pg_temp.stored(tag text) returns jsonb language sql as
$$ select answer from public.event_registrations where event_id = pg_temp.fx('ev') and registration_id = pg_temp.bid('REG', tag) $$;
create function pg_temp.kept(tag text, key text default 'live') returns jsonb language sql as
$$ select response from public.event_web_requests where key_id = pg_temp.fx('key:' || key) and request_id = pg_temp.tx('rid:' || tag)::uuid $$;
create function pg_temp.checkout(tag text, person text) returns jsonb language plpgsql as $$
declare v jsonb; begin
  perform pg_temp.as_service();
  v := public.event_web_call(pg_temp.tx('hash:live'), gen_random_uuid(), 'vip_checkout', jsonb_build_object('type', 'vip_checkout',
     'event', pg_temp.tx('code'), 'order', jsonb_build_object(
     'order_id', pg_temp.bid('VIP', tag), 'upgrade_tokens', jsonb_build_array(pg_temp.tx('tok:' || person)),
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', pg_temp.mail('payer-' || tag), 'phone', null),
     'livemode', true, 'checkout_opened_at', now() - interval '3 minutes')));
  return v;
end $$;
create function pg_temp.paid(tag text, person text) returns jsonb language plpgsql as $$
declare v jsonb; begin
  perform pg_temp.as_service();
  v := public.event_web_call(pg_temp.tx('hash:live'), gen_random_uuid(), 'vip_paid', jsonb_build_object('type', 'vip_paid',
     'event', pg_temp.tx('code'), 'payment', jsonb_build_object(
     'order_id', pg_temp.bid('VIP', tag), 'provider', 'hitpay',
     'payment_request_id', md5('rq' || tag || pg_temp.tx('sfx'))::uuid, 'payment_id', md5('py' || tag || pg_temp.tx('sfx'))::uuid,
     'amount_cents', 9400, 'currency', 'SGD', 'livemode', true, 'paid_at', now() - interval '1 minute',
     'upgrade_tokens', jsonb_build_array(pg_temp.tx('tok:' || person)),
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', pg_temp.mail('payer-' || tag), 'phone', null))));
  return v;
end $$;
create function pg_temp.take_off(tag text) returns text language plpgsql as $$
declare v text; begin
  perform pg_temp.as_user('manager');
  v := pg_temp.err(format('select public.event_set_guest_cancelled(%L, true, %L)', (pg_temp.pp(tag)).free_guest_id, 'Cannot come'));
  perform set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claim.role', '', true);
  return v;
end $$;
create function pg_temp.close_reg(tag text) returns text language plpgsql as $$
declare v text; begin
  perform pg_temp.as_user('owner');
  v := pg_temp.err(format('select public.event_registration_close(%L, %L)', pg_temp.fx(tag), 'Not coming after all'));
  perform set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claim.role', '', true);
  return v;
end $$;
create function pg_temp.hold_audits(tag text) returns jsonb language sql as
$$ select coalesce(jsonb_agg(jsonb_build_object('hold', l.new_data->>'hold', 'days', l.new_data->'days',
                                                'same_person', (l.new_data->>'person_id')::uuid = pg_temp.fx(tag))
                                     order by l.new_data->>'hold', l.new_data->>'registration_id'), '[]')
     from public.audit_logs l where l.action = 'event_guest_register_again_refused' and l.record_id = (pg_temp.pp(tag)).free_guest_id $$;

-- ═════ Fixtures ═════
do $$
declare sfx text := upper(substr(md5(random()::text || clock_timestamp()::text), 1, 6));
  u uuid; k text; st uuid; ev uuid; src uuid; pm uuid; v1 uuid;
begin
  insert into tx values ('sfx', sfx), ('phbase', (floor(random() * 700))::int::text);
  foreach k in array array['owner', 'acting', 'manager'] loop
    u := gen_random_uuid();
    insert into auth.users(id, email) values (u, 'rr555-' || k || '-' || lower(sfx) || '@example.com');
    insert into profiles(id, full_name, email, role, is_active)
    values (u, 'RR555 ' || initcap(k) || ' ' || sfx, 'rr555-' || k || '-' || lower(sfx) || '@example.com',
            case k when 'manager' then 'manager' else 'owner' end::user_role, true);
    insert into fx values (k, u);
  end loop;
  insert into app_settings(id) values (true) on conflict (id) do nothing;
  perform set_config('request.jwt.claim.sub', pg_temp.fx('owner')::text, true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);
  insert into stores(name, code, country_code) values ('RR555 Van ' || sfx, 'RR555V' || sfx, 'SG') returning id into st;
  insert into fx values ('van', st);
  insert into user_store_assignments(user_id, store_id) values (pg_temp.fx('manager'), st);
  ev := public.event_save(jsonb_build_object('name', 'RR555 Christmas Seminar ' || sfx, 'daily_start', '09:00', 'daily_end', '19:00',
    'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(7)), jsonb_build_object('day', pg_temp.d(8)),
                              jsonb_build_object('day', pg_temp.d(9))),
    'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', 'VIP', 'days_count', 3, 'price', 94))));
  insert into fx values ('ev', ev), ('vip', (select id from public.event_ticket_options where event_id = ev));
  insert into customer_source_options(label, is_active, requires_details, sort_order)
  values ('RR555 Event ' || sfx, true, true, 9999) returning id into src;
  foreach k in array array['HitPay (online)', 'PayNow', 'Bank Transfer'] loop
    pm := null;
    select id into pm from public.payment_methods where lower(btrim(name)) = lower(k) and deleted_at is null order by created_at limit 1;
    if pm is null then insert into public.payment_methods(name, is_active) values (k, true) returning id into pm;
    else update public.payment_methods set is_active = true where id = pm; end if;
    insert into fx values (case k when 'PayNow' then 'paynow' when 'Bank Transfer' then 'bank' else 'hitpay' end, pm);
  end loop;
  insert into vouchers(name, code, voucher_kind, discount_amount, qty_type, selling_price, is_active)
  values ('RR555 $94 discount Voucher', 'RR555SAVE94' || sfx, 'fixed_discount', 94, 'unlimited', 94, true) returning id into v1;
  insert into voucher_store_prices(voucher_id, store_id, selling_price, available_at_store) values (v1, st, 94, true);
  perform public.event_web_settings_save(ev, jsonb_build_object('code', 'RR555-' || sfx, 'mode', 'live', 'venue', null,
     'store_id', st, 'acting_profile_id', pg_temp.fx('acting'), 'vip_option_id', pg_temp.fx('vip'),
     'vip_voucher_ids', jsonb_build_array(v1), 'gift_product_ids', '[]'::jsonb,
     'hitpay_payment_method_id', pg_temp.fx('hitpay'), 'paynow_payment_method_id', pg_temp.fx('paynow'),
     'bank_payment_method_id', pg_temp.fx('bank'), 'source_option_id', src,
     'source_details', 'Christmas Seminar (website)', 'sync_url', 'https://seminar.example.com/api/app/sync'));
  insert into tx values ('code', 'RR555-' || sfx);
end $$;
do $$ declare r jsonb; begin
  perform pg_temp.as_user('owner');
  r := public.event_web_key_create(pg_temp.fx('ev'), 'live', 'Website production');
  insert into tx values ('hash:live', encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
  insert into fx values ('key:live', (r->>'key_id')::uuid);
  r := public.event_web_key_create(pg_temp.fx('ev'), 'test', 'Website preview');
  insert into tx values ('hash:test', encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
  insert into fx values ('key:test', (r->>'key_id')::uuid);
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claim.role', '', true);
end $$;

-- ═════ People ═════
select pg_temp.reg('ann', jsonb_build_array(pg_temp.person(1, 'Ann', 'Again', pg_temp.ph(10), pg_temp.mail('ann'))));
select pg_temp.reg('olga', jsonb_build_array(pg_temp.person(1, 'Olga', 'Off', pg_temp.ph(11), pg_temp.mail('olga'))));
select pg_temp.reg('vera', jsonb_build_array(pg_temp.person(1, 'Vera', 'Vipson', pg_temp.ph(12), pg_temp.mail('vera'))));
select pg_temp.reg('cleo', jsonb_build_array(pg_temp.person(1, 'Cleo', 'Closed', pg_temp.ph(13), pg_temp.mail('cleo'))));
select pg_temp.reg('tess', jsonb_build_array(pg_temp.person(1, 'Tess', 'Test', pg_temp.ph(14), pg_temp.mail('tess'))), 'test');
select pg_temp.put('olga_off', pg_temp.take_off('olga1'));
select pg_temp.put('vera_co', pg_temp.checkout('v1', 'vera1')::text);
select pg_temp.put('vera_paid', pg_temp.paid('v1', 'vera1')::text);
select pg_temp.put('cleo_close', pg_temp.close_reg('cleo1'));
select pg_temp.check(
    pg_temp.row1('ann') = jsonb_build_object('position', 1, 'person_id', pg_temp.fx('ann1'), 'upgrade_token', pg_temp.tx('tok:ann1'),
                                             'days', pg_temp.dd(7), 'already_registered', false, 'vip', 'none')
    and pg_temp.tx('tok:ann1') is not null and pg_temp.tx('tok:ann1') = (pg_temp.pp('ann1')).upgrade_token
    and pg_temp.tx('olga_off') = 'ok' and public.event_web_person_view(pg_temp.fx('olga1'))->>'reason' = 'cancelled'
    and public.event_web_person_vip_state(pg_temp.fx('vera1')) = 'paid'
    and pg_temp.tx('cleo_close') = 'ok' and (pg_temp.pp('cleo1')).match = 'closed'
    and (pg_temp.pp('tess1')).is_test and pg_temp.row1('tess')->>'upgrade_token' = (pg_temp.pp('tess1')).upgrade_token,
  'P the people: Ann registered (her own id, token, days and VIP state none); Olga taken off; Vera a paid VIP; Cleo closed; '
  || 'Tess a test person: ' || pg_temp.tx('ans:ann') || ' / ' || pg_temp.tx('vera_paid'));

-- ═════ A A live key ═════
select pg_temp.reg('ann_same', jsonb_build_array(pg_temp.person(1, 'ann', 'AGAIN', pg_temp.ph(10), upper(pg_temp.mail('ann')), pg_temp.dd(8))));
select pg_temp.check(pg_temp.row1('ann_same') = pg_temp.bare(1)
    and pg_temp.ans('ann_same') = jsonb_build_object('ok', true, 'test', false, 'status', 'registered',
                                                     'registration_id', pg_temp.bid('REG', 'ann_same'), 'people', jsonb_build_array(pg_temp.bare(1))),
  'A1 the same phone, name words and email registered with (another case), another day: already registered, and the row has no '
  || 'person_id, token, days or VIP state: ' || pg_temp.tx('ans:ann_same'));
select pg_temp.check(pg_temp.tx('ans:ann_same') not like '%' || pg_temp.tx('tok:ann1') || '%'
    and pg_temp.tx('ans:ann_same') not like '%' || pg_temp.fx('ann1') || '%',
  'A2 her token and her id appear nowhere in the answer');
select pg_temp.check(to_jsonb((pg_temp.pp('ann1')).days) = pg_temp.dd(7, 8) and pg_temp.gdays('ann1') = pg_temp.dd(7, 8)
    and pg_temp.n_people(pg_temp.ph(10)) = 1
    and (select count(*) from public.event_guests g where g.event_id = pg_temp.fx('ev') and g.id = (pg_temp.pp('ann1')).free_guest_id) = 1
    and (select count(*) from public.event_guests g join public.event_registration_people p on p.free_guest_id = g.id
          where p.event_id = pg_temp.fx('ev') and p.phone_norm = pg_temp.ph(10)) = 1,
  'A3 her day is added to her record and to her free guest''s days; no second record, no second guest: '
  || (pg_temp.pp('ann1')).days::text || ' / ' || pg_temp.gdays('ann1')::text);
select pg_temp.reg('ann_other', jsonb_build_array(pg_temp.person(1, 'Ann', 'Again', pg_temp.ph(10), pg_temp.mail('someone-else'), pg_temp.dd(9))));
select pg_temp.check(pg_temp.row1('ann_other') = pg_temp.bare(1) and pg_temp.row1('ann_other') = pg_temp.row1('ann_same')
    and to_jsonb((pg_temp.pp('ann1')).days) = pg_temp.dd(7, 8) and pg_temp.n_people(pg_temp.ph(10)) = 1,
  'A4 with another email: the same row as with her own email (equal), and no day added: ' || pg_temp.tx('ans:ann_other'));
select pg_temp.reg('pair', jsonb_build_array(pg_temp.person(1, 'Ann', 'Again', pg_temp.ph(10), pg_temp.mail('ann'), pg_temp.dd(9)),
                                              pg_temp.person(2, 'Bob', 'Brandnew', pg_temp.ph(15), pg_temp.mail('bob'))));
select pg_temp.check(pg_temp.row1('pair', 1) = pg_temp.bare(1)
    and pg_temp.row1('pair', 2) = jsonb_build_object('position', 2, 'person_id', pg_temp.fx('pair2'), 'upgrade_token', (pg_temp.pp('pair2')).upgrade_token,
                                                     'days', pg_temp.dd(7), 'already_registered', false, 'vip', 'none')
    and pg_temp.fx('pair2') is distinct from pg_temp.fx('ann1') and pg_temp.tx('tok:pair2') is distinct from pg_temp.tx('tok:ann1')
    and pg_temp.tx('tok:pair2') ~ '^vip_[a-z0-9]{20,}$'
    and to_jsonb((pg_temp.pp('ann1')).days) = pg_temp.dd(7, 8, 9) and pg_temp.tx('ans:pair') not like '%' || pg_temp.tx('tok:ann1') || '%',
  'A5 a form of two: Ann (her email) gets the bare row and her day added; Bob, new, his own person_id, token, days and VIP state none: '
  || pg_temp.tx('ans:pair'));

-- ═════ H 449's hold ═════
select pg_temp.reg('olga_again', jsonb_build_array(pg_temp.person(1, 'Olga', 'Off', pg_temp.ph(11), pg_temp.mail('olga'), pg_temp.dd(8))));
select pg_temp.check(pg_temp.row1('olga_again') = pg_temp.bare(1)
    and (pg_temp.pp('olga1')).signed_up_again_at is not null and (pg_temp.pp('olga1')).signed_up_again_resolved_at is null
    and to_jsonb((pg_temp.pp('olga1')).signed_up_again_days) = pg_temp.dd(8)
    and to_jsonb((pg_temp.pp('olga1')).days) = pg_temp.dd(7)
    and pg_temp.hold_audits('olga1') = jsonb_build_array(jsonb_build_object('hold', 'opened', 'days', pg_temp.dd(8), 'same_person', true))
    and (select status from public.event_guests where id = (pg_temp.pp('olga1')).free_guest_id) = 'cancelled'
    and pg_temp.n_people(pg_temp.ph(11)) = 1,
  'H1 taken off the list, Olga signs up again with her email: the bare row; 449''s hold opens (the day asked, one audit row "opened"), '
  || 'she stays off the list: ' || pg_temp.tx('ans:olga_again') || ' / ' || pg_temp.hold_audits('olga1')::text);
select pg_temp.put('olga_held_at', (pg_temp.pp('olga1')).signed_up_again_at::text);
select pg_temp.reg('olga_again2', jsonb_build_array(pg_temp.person(1, 'Olga', 'Off', pg_temp.ph(11), pg_temp.mail('olga'), pg_temp.dd(9))));
select pg_temp.check(pg_temp.row1('olga_again2') = pg_temp.bare(1)
    and (pg_temp.pp('olga1')).signed_up_again_at::text = pg_temp.tx('olga_held_at')
    and to_jsonb((pg_temp.pp('olga1')).signed_up_again_days) = pg_temp.dd(8, 9)
    and pg_temp.hold_audits('olga1') = jsonb_build_array(jsonb_build_object('hold', 'opened', 'days', pg_temp.dd(8), 'same_person', true),
                                                         jsonb_build_object('hold', 'updated', 'days', pg_temp.dd(9), 'same_person', true)),
  'H2 again while held: the bare row; the same hold (its start kept, the day added), one more audit row "updated": '
  || pg_temp.tx('ans:olga_again2'));

-- ═════ V A paid VIP ═════
select pg_temp.reg('vera_again', jsonb_build_array(pg_temp.person(1, 'Vera', 'Vipson', pg_temp.ph(12), pg_temp.mail('vera'), pg_temp.dd(9))));
select pg_temp.check(pg_temp.row1('vera_again') = pg_temp.bare(1)
    and to_jsonb((pg_temp.pp('vera1')).days) = pg_temp.dd(7, 9) and public.event_web_person_vip_state(pg_temp.fx('vera1')) = 'paid'
    and pg_temp.tx('ans:vera_again') not like '%' || pg_temp.tx('tok:vera1') || '%' and pg_temp.n_people(pg_temp.ph(12)) = 1,
  'V1 a paid VIP signs up again with her email: the bare row (no VIP state either), her day added: ' || pg_temp.tx('ans:vera_again'));

-- ═════ C Closed by staff ═════
select pg_temp.reg('cleo_again', jsonb_build_array(pg_temp.person(1, 'Cleo', 'Closed', pg_temp.ph(13), pg_temp.mail('cleo'))));
select pg_temp.check(pg_temp.row1('cleo_again') = jsonb_build_object('position', 1, 'person_id', pg_temp.fx('cleo_again1'),
                                                    'upgrade_token', (pg_temp.pp('cleo_again1')).upgrade_token, 'days', pg_temp.dd(7),
                                                    'already_registered', false, 'vip', 'none')
    and pg_temp.fx('cleo_again1') is distinct from pg_temp.fx('cleo1') and pg_temp.tx('tok:cleo_again1') is distinct from pg_temp.tx('tok:cleo1')
    and pg_temp.n_people(pg_temp.ph(13)) = 2,
  'C1 closed by staff, Cleo signs up again: a new person with her own new id and token, as before: ' || pg_temp.tx('ans:cleo_again'));

-- ═════ T A test key ═════
select pg_temp.reg('tess_same', jsonb_build_array(pg_temp.person(1, 'Tess', 'Test', pg_temp.ph(14), pg_temp.mail('tess'), pg_temp.dd(8))), 'test');
select pg_temp.reg('tess_other', jsonb_build_array(pg_temp.person(1, 'Tess', 'Test', pg_temp.ph(14), pg_temp.mail('not-tess'), pg_temp.dd(9))), 'test');
select pg_temp.check(pg_temp.row1('tess_same') = pg_temp.bare(1) and pg_temp.row1('tess_other') = pg_temp.bare(1)
    and (pg_temp.ans('tess_same')->>'test')::boolean
    and to_jsonb((pg_temp.pp('tess1')).days) = pg_temp.dd(7, 8) and pg_temp.n_people(pg_temp.ph(14), true) = 1
    and pg_temp.tx('ans:tess_same') not like '%' || pg_temp.tx('tok:tess1') || '%',
  'T1 a test key: the same phone, name and email again: the bare row, her day added; another email: the bare row, no day: '
  || pg_temp.tx('ans:tess_same') || ' / ' || pg_temp.tx('ans:tess_other'));
select pg_temp.reg('tina', jsonb_build_array(pg_temp.person(1, 'Tina', 'Testnew', pg_temp.ph(16), pg_temp.mail('tina'))), 'test');
select pg_temp.check(pg_temp.row1('tina') = jsonb_build_object('position', 1, 'person_id', pg_temp.fx('tina1'),
                                              'upgrade_token', (pg_temp.pp('tina1')).upgrade_token, 'days', pg_temp.dd(7),
                                              'already_registered', false, 'vip', 'none')
    and pg_temp.tx('tok:tina1') is not null and (pg_temp.pp('tina1')).is_test,
  'T2 a new test person gets her own person_id and token: ' || pg_temp.tx('ans:tina'));
select pg_temp.reg('tess_live', jsonb_build_array(pg_temp.person(1, 'Tess', 'Test', pg_temp.ph(14), pg_temp.mail('tess'))));
select pg_temp.check((pg_temp.row1('tess_live')->>'already_registered')::boolean = false
    and pg_temp.fx('tess_live1') is not null and pg_temp.fx('tess_live1') is distinct from pg_temp.fx('tess1')
    and not (pg_temp.pp('tess_live1')).is_test,
  'T3 the live key does not see test people: Tess with the live key is a new live person, as before');

-- ═════ R The same request again ═════
select pg_temp.put('r1', pg_temp.call_reg('live', pg_temp.tx('rid:ann_same')::uuid, 'ann_same', date_trunc('day', now()),
  jsonb_build_array(pg_temp.person(1, 'ann', 'AGAIN', pg_temp.ph(10), upper(pg_temp.mail('ann')), pg_temp.dd(8))))::text);
select pg_temp.reg('ann_same_resend', jsonb_build_array(pg_temp.person(1, 'ann', 'AGAIN', pg_temp.ph(10), upper(pg_temp.mail('ann')), pg_temp.dd(8))));
select pg_temp.check(pg_temp.tx('r1')::jsonb = pg_temp.ans('ann_same')
    and pg_temp.row1('ann_same_resend') = pg_temp.bare(1),
  'R1 the same request id again answers the same; the same people under a new request id and form answer the bare row: '
  || pg_temp.tx('r1'));
-- The same form (its registration id and people) under a new request id: its stored answer.
select pg_temp.put('r2', pg_temp.call_reg('live', gen_random_uuid(), 'ann_same', date_trunc('day', now()) + interval '1 minute',
  jsonb_build_array(pg_temp.person(1, 'ann', 'AGAIN', pg_temp.ph(10), upper(pg_temp.mail('ann')), pg_temp.dd(8))))::text);
select pg_temp.check(pg_temp.tx('r2')::jsonb = pg_temp.ans('ann_same'),
  'R2 the same form under a new request id answers its stored answer (the bare row): ' || pg_temp.tx('r2'));

-- ═════ S Stored answers after 555 ═════
create temp table repeats(tag text, key text);
insert into repeats values ('ann_same', 'live'), ('ann_other', 'live'), ('pair', 'live'), ('olga_again', 'live'), ('olga_again2', 'live'),
  ('vera_again', 'live'), ('tess_same', 'test'), ('tess_other', 'test'), ('ann_same_resend', 'live');
select pg_temp.check(pg_temp.stored(r.tag) = pg_temp.ans(r.tag) and pg_temp.kept(r.tag, r.key) = pg_temp.ans(r.tag),
  'S1 ' || r.tag || ': event_registrations.answer and event_web_requests.response are the answer returned')
  from repeats r;
select pg_temp.check(not exists (
    select 1 from jsonb_array_elements(pg_temp.stored(r.tag)->'people') y
     where (y->>'already_registered')::boolean
       and (y->'person_id' <> 'null' or y->'upgrade_token' <> 'null' or y->'days' <> 'null' or y->'vip' <> 'null'
            or not (y ?& array['person_id', 'upgrade_token', 'days', 'vip'])))
    and not exists (
    select 1 from jsonb_array_elements(pg_temp.kept(r.tag, r.key)->'people') y
     where (y->>'already_registered')::boolean
       and (y->'person_id' <> 'null' or y->'upgrade_token' <> 'null' or y->'days' <> 'null' or y->'vip' <> 'null')),
  'S2 ' || r.tag || ': stored, an already registered person has no token, person_id, days or VIP state')
  from repeats r;
select pg_temp.check(not exists (
    select 1 from public.event_registration_people p
     where p.event_id = pg_temp.fx('ev')
       and p.registration_ref <> (select id from public.event_registrations where event_id = pg_temp.fx('ev') and registration_id = pg_temp.bid('REG', r.tag))
       and (pg_temp.stored(r.tag)::text like '%' || p.upgrade_token || '%' or pg_temp.stored(r.tag)::text like '%' || p.id || '%'
            or pg_temp.kept(r.tag, r.key)::text like '%' || p.upgrade_token || '%' or pg_temp.kept(r.tag, r.key)::text like '%' || p.id || '%')),
  'S3 ' || r.tag || ': no token or id of anyone registered before it, in either place')
  from repeats r;

-- ═════ G Rights and pins ═════
select pg_temp.check((select p.proacl::text from pg_proc p where p.oid = 'public.event_web_register(uuid,jsonb)'::regprocedure)
        = '{postgres=X/postgres,service_role=X/postgres}'
    and not has_function_privilege('anon', 'public.event_web_register(uuid,jsonb)', 'execute')
    and not has_function_privilege('authenticated', 'public.event_web_register(uuid,jsonb)', 'execute'),
  'G1 event_web_register: the service role alone, as before');
select pg_temp.check((select p.prosecdef and pg_get_userbyid(p.proowner) = 'postgres' and p.proconfig = array['search_path=public, pg_temp']
                        from pg_proc p where p.oid = 'public.event_web_register(uuid,jsonb)'::regprocedure)
    and (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'event_web_register') = 1,
  'G2 SECURITY DEFINER, owner postgres, search path public, pg_temp; one of its name');
select pg_temp.check(md5(pg_get_functiondef('public.event_web_register(uuid,jsonb)'::regprocedure)) = 'e67e2986784f43e12b0c8fa75c4d3d3c',
  'G3 555''s AFTER md5: ' || md5(pg_get_functiondef('public.event_web_register(uuid,jsonb)'::regprocedure)));
select pg_temp.check((select f from fp0) = case when :'mode' = 'install' then 'ca25c4d6f2dcf902f527dfc582768b70/1490' else '2ddcdcb1777cf8e3e34d07eaa0164f79/1490' end,
  'G4 the function fingerprint where this ran: ' || (select f from fp0));
select pg_temp.check(pg_temp.fp() = '2ddcdcb1777cf8e3e34d07eaa0164f79/1490', 'G5 the function fingerprint with 555: ' || pg_temp.fp());

-- ═════ O Old answers are not rewritten ═════
\set o_undone false
savepoint o0;
\set ON_ERROR_STOP off
\ir ../undo-555.sql
select true as o_undone \gset
\set ON_ERROR_STOP on
\if :o_undone
select pg_temp.reg('ann_old', jsonb_build_array(pg_temp.person(1, 'Ann', 'Again', pg_temp.ph(10), pg_temp.mail('ann'), pg_temp.dd(9)))) \g /dev/null
select pg_temp.tx('ans:ann_old') as o_answer, pg_temp.tx('rid:ann_old') as o_rid \gset
\ir ../../../supabase/555_a_repeated_registration_gets_no_vip_link.sql
select pg_temp.stored('ann_old')::text as o_stored, pg_temp.kept('ann_old')::text as o_kept,
       md5(pg_get_functiondef('public.event_web_register(uuid,jsonb)'::regprocedure)) as o_md5,
       pg_temp.call_reg('live', gen_random_uuid(), 'ann_old', date_trunc('day', now()) + interval '2 minutes',
         jsonb_build_array(pg_temp.person(1, 'Ann', 'Again', pg_temp.ph(10), pg_temp.mail('ann'), pg_temp.dd(9))))::text as o_resend \gset
\else
\set o_answer 'the undo refused'
\endif
rollback to savepoint o0;
select pg_temp.check(:'o_answer' <> 'the undo refused', 'O0 555''s undo runs here (event_web_register is 555''s)');
\if :o_undone
select pg_temp.check((:'o_answer'::jsonb)->'people'->0->>'upgrade_token' = pg_temp.tx('tok:ann1')
    and ((:'o_answer'::jsonb)->'people'->0->>'person_id')::uuid = pg_temp.fx('ann1'),
  'O1 before 555 the same repeat answered her token and id (the finding): ' || :'o_answer');
select pg_temp.check(:'o_stored'::jsonb = :'o_answer'::jsonb and :'o_kept'::jsonb = :'o_answer'::jsonb
    and :'o_md5' = 'e67e2986784f43e12b0c8fa75c4d3d3c',
  'O2 installing 555 rewrites neither the stored answer nor the kept response of a repeat answered before it');
select pg_temp.check(:'o_resend'::jsonb = :'o_answer'::jsonb,
  'O3 a resend of that old form (same registration id and people, new request id) answers what it answered then');
\endif

-- ═════ Y The same with 555 as without it, apart from the four fields ═════
-- Each run makes its own people (phones 40..), so the two runs start alike; ids and tokens are read as
-- "present" and "their own", times as "set".
create function pg_temp.yrun() returns text language plpgsql as $$
declare t text; v jsonb; a jsonb := '[]'; tag text;
begin
  perform pg_temp.reg('ya', jsonb_build_array(pg_temp.person(1, 'Yan', 'Ya', pg_temp.ph(40), pg_temp.mail('ya'))));
  perform pg_temp.reg('yb', jsonb_build_array(pg_temp.person(1, 'Yolanda', 'Yb', pg_temp.ph(41), pg_temp.mail('yb'))));
  perform pg_temp.reg('yc', jsonb_build_array(pg_temp.person(1, 'Yusuf', 'Yc', pg_temp.ph(42), pg_temp.mail('yc'))));
  perform pg_temp.reg('yd', jsonb_build_array(pg_temp.person(1, 'Yara', 'Yd', pg_temp.ph(43), pg_temp.mail('yd'))));
  perform pg_temp.reg('yt', jsonb_build_array(pg_temp.person(1, 'Yvette', 'Yt', pg_temp.ph(44), pg_temp.mail('yt'))), 'test');
  perform pg_temp.take_off('yb1');
  perform pg_temp.checkout('yc', 'yc1'); perform pg_temp.paid('yc', 'yc1');
  perform pg_temp.close_reg('yd1');
  perform pg_temp.reg('ya2', jsonb_build_array(pg_temp.person(1, 'yan', 'YA', pg_temp.ph(40), upper(pg_temp.mail('ya')), pg_temp.dd(8))));
  perform pg_temp.reg('ya3', jsonb_build_array(pg_temp.person(1, 'Yan', 'Ya', pg_temp.ph(40), pg_temp.mail('ya-other'), pg_temp.dd(9))));
  perform pg_temp.reg('ya4', jsonb_build_array(pg_temp.person(1, 'Ya', 'Yan', pg_temp.ph(40), pg_temp.mail('ya'), pg_temp.dd(9)),
                                                 pg_temp.person(2, 'Yorick', 'Ye', pg_temp.ph(45), pg_temp.mail('ye'), pg_temp.dd(8))));
  perform pg_temp.reg('yb2', jsonb_build_array(pg_temp.person(1, 'Yolanda', 'Yb', pg_temp.ph(41), pg_temp.mail('yb'), pg_temp.dd(8))));
  perform pg_temp.reg('yb3', jsonb_build_array(pg_temp.person(1, 'Yolanda', 'Yb', pg_temp.ph(41), pg_temp.mail('yb'), pg_temp.dd(9))));
  perform pg_temp.reg('yc2', jsonb_build_array(pg_temp.person(1, 'Yusuf', 'Yc', pg_temp.ph(42), pg_temp.mail('yc'), pg_temp.dd(8))));
  perform pg_temp.reg('yd2', jsonb_build_array(pg_temp.person(1, 'Yara', 'Yd', pg_temp.ph(43), pg_temp.mail('yd'), pg_temp.dd(8))));
  perform pg_temp.reg('yt2', jsonb_build_array(pg_temp.person(1, 'Yvette', 'Yt', pg_temp.ph(44), pg_temp.mail('yt'), pg_temp.dd(9))), 'test');
  perform pg_temp.reg('yt3', jsonb_build_array(pg_temp.person(1, 'Yvette', 'Yt', pg_temp.ph(44), pg_temp.mail('yt-other'), pg_temp.dd(8))), 'test');
  foreach tag in array array['ya', 'yb', 'yc', 'yd', 'yt', 'ya2', 'ya3', 'ya4', 'yb2', 'yb3', 'yc2', 'yd2', 'yt2', 'yt3'] loop
    v := pg_temp.ans(tag);
    a := a || jsonb_build_object('tag', tag, 'status', v->>'status', 'test', v->'test',
      'stored_same', pg_temp.stored(tag) = v, 'kept_same', pg_temp.kept(tag, case when tag like 'yt%' then 'test' else 'live' end) = v,
      'people', (select jsonb_agg(case when (y->>'already_registered')::boolean
                                       then y - 'person_id' - 'upgrade_token' - 'days' - 'vip'
                                       else (y - 'person_id' - 'upgrade_token')
                                            || jsonb_build_object('own_id', (select p.registration_ref = (select id from public.event_registrations
                                                                                where registration_id = pg_temp.bid('REG', tag))
                                                                               and p.upgrade_token = y->>'upgrade_token'
                                                                    from public.event_registration_people p where p.id = (y->>'person_id')::uuid)) end
                                  order by (y->>'position')::int) from jsonb_array_elements(v->'people') y));
  end loop;
  select jsonb_build_object('answers', a,
    'people', (select jsonb_agg(jsonb_build_object('phone', right(p.phone_norm, 2), 'test', p.is_test, 'name', p.full_name, 'days', p.days,
                 'match', p.match, 'vip_requested', p.vip_requested, 'held_at_set', p.signed_up_again_at is not null,
                 'held_days', p.signed_up_again_days, 'resolved_set', p.signed_up_again_resolved_at is not null,
                 'guest', (select jsonb_build_object('status', g.status, 'reason', g.cancelled_reason,
                                                     'days', (select jsonb_agg(gd.day order by gd.day) from public.event_guest_days gd where gd.guest_id = g.id))
                             from public.event_guests g where g.id = p.free_guest_id),
                 'vip_state', public.event_web_person_vip_state(p.id),
                 'audits', (select jsonb_agg(jsonb_build_object('action', l.action, 'hold', l.new_data->>'hold', 'days', l.new_data->'days',
                                                                'source', l.new_data->>'source', 'same', (l.new_data->>'person_id')::uuid = p.id)
                                             order by l.new_data->>'hold', l.new_data->>'registration_id')
                              from public.audit_logs l where l.record_id = p.free_guest_id and l.action = 'event_guest_register_again_refused'))
               order by p.phone_norm, p.is_test, (p.match = 'closed') desc, p.position)
                 from public.event_registration_people p
                where p.event_id = pg_temp.fx('ev') and right(p.phone_norm, 3)::int between (pg_temp.tx('phbase')::int + 40) % 1000
                                                                                     and (pg_temp.tx('phbase')::int + 45) % 1000),
    'n_guests', (select count(*) from public.event_guests g where g.event_id = pg_temp.fx('ev'))) into t;
  return t;
end $$;
\set y_undone false
savepoint y0;
\set ON_ERROR_STOP off
\ir ../undo-555.sql
select true as y_undone \gset
\set ON_ERROR_STOP on
\if :y_undone
select pg_temp.yrun() as y_before \gset
\else
\set y_before 'the undo refused'
\endif
rollback to savepoint y0;
savepoint y1;
select pg_temp.yrun() as y_after \gset
select (select count(*) from jsonb_array_elements(pg_temp.ans(t)->'people') y
         where (y->>'already_registered')::boolean and y <> pg_temp.bare((y->>'position')::int)) as y_not_bare
  from unnest(array['ya2', 'ya3', 'ya4', 'yb2', 'yb3', 'yc2', 'yt2', 'yt3']) t order by 1 desc limit 1 \gset
rollback to savepoint y1;
select pg_temp.check(:'y_before' <> 'the undo refused', 'Y0 555''s undo runs here (event_web_register is 555''s)');
select pg_temp.check(:'y_before' = 'the undo refused' or :'y_before' = :'y_after',
  'Y1 the same repeated registrations (live and test keys, the email registered with and another, a hold opened and updated, a paid '
  || 'VIP, a closed person, a form of two) leave the same rows, guest days and audit entries with 555 as without it, and the same '
  || 'answers apart from the four fields 555 empties');
select pg_temp.check(:'y_not_bare' = '0' and :'y_after' not like '%"stored_same": false%' and :'y_after' not like '%"kept_same": false%'
    and :'y_after' not like '%"own_id": false%' and :'y_after' not like '%"own_id": null%',
  'Y2 with 555 every already registered row of the run is the bare row; every new person''s id and token are their own; stored and '
  || 'kept answers are the answers returned');
\if :{?verbose}
\echo :y_before
\echo :y_after
\endif

\if :by_us
-- ═════ U The undo ═════
savepoint u0;
create or replace function public.event_web_register(p_key_id uuid, p_body jsonb)
  returns jsonb language plpgsql security definer set search_path = public, pg_temp as $f$ begin return '{}'::jsonb; end $f$;
\set ON_ERROR_STOP off
\ir ../undo-555.sql
\set ON_ERROR_STOP on
rollback to savepoint u0;
select pg_temp.check(:'LAST_ERROR_MESSAGE' like 'undo 555: 555 is not in on this database%', 'U0 the undo refuses an event_web_register that is not 555''s: ' || :'LAST_ERROR_MESSAGE');
savepoint u1;
\ir ../undo-555.sql
select pg_temp.check(pg_temp.fp() = 'ca25c4d6f2dcf902f527dfc582768b70/1490'
    and md5(pg_get_functiondef('public.event_web_register(uuid,jsonb)'::regprocedure)) = 'b6a5f51e29f10d60d24a9c35c9f893b8'
    and (select p.proacl::text from pg_proc p where p.oid = 'public.event_web_register(uuid,jsonb)'::regprocedure) = '{postgres=X/postgres,service_role=X/postgres}',
  'U1 the undo puts event_web_register back exactly, its grants as they were (fingerprint ca25c4d6.../1490): ' || pg_temp.fp());
savepoint u2;
\set ON_ERROR_STOP off
\ir ../undo-555.sql
\set ON_ERROR_STOP on
rollback to savepoint u2;
select pg_temp.check(:'LAST_ERROR_MESSAGE' like 'undo 555: 555 is not in on this database%', 'U2 a second undo refuses: ' || :'LAST_ERROR_MESSAGE');
\ir ../../../supabase/555_a_repeated_registration_gets_no_vip_link.sql
select pg_temp.check(pg_temp.fp() = '2ddcdcb1777cf8e3e34d07eaa0164f79/1490', 'U3 555 after the undo makes the same again');
rollback to savepoint u1;
-- ═════ X 555 a second time ═════
savepoint x1;
\set ON_ERROR_STOP off
\ir ../../../supabase/555_a_repeated_registration_gets_no_vip_link.sql
\set ON_ERROR_STOP on
rollback to savepoint x1;
select pg_temp.check(:'LAST_ERROR_MESSAGE' like '555 is already in on this database%', 'X1 555 a second time refuses: ' || :'LAST_ERROR_MESSAGE');
\else
\echo NOTE  B0, B1, U and X are skipped (555 was not installed by this file)
\endif

do $$ declare v_failed bigint; v_rows bigint; begin
  select case when is_called then last_value else 0 end into v_failed from pg_temp.failed_n_seq;
  select count(*) into v_rows from failed;
  if v_failed > 0 then raise exception '% check(s) failed. Still recorded: %. %', v_failed, coalesce((select string_agg(msg, '; ' order by n) from failed), '(none)'), case when v_failed > v_rows then format('%s failure(s) were undone by a rollback to savepoint; see the FAIL lines printed above.', v_failed - v_rows) else '' end; end if;
  raise notice 'All 555 checks passed.';
end $$;
rollback;
