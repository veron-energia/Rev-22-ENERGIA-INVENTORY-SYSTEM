-- The affiliate leaderboards (550; the Owner, 2 Dec 2026): commission and friends invited, each for
-- a calendar month (Singapore) and for all time, in the affiliate portal and for Owners and Managers.
--
-- Every portal call is made as the page makes it: a signed-in affiliate login (authenticated, its
-- auth user id in the JWT), through public.affiliate_portal_leaderboard(month).
--
--   N  The short name (rule 6): first word of first_name (else full_name), the first letter of
--      last_name (else full_name's second word) in capitals and a full stop; one word alone; a name
--      in another script is one word; 'Affiliate' when empty.
--   E  Eligibility (rule 5): an unverified login, no login, a verified login that is 'disabled' (it
--      counts as no login), an inactive or deleted affiliate, an active affiliate whose customer is
--      deleted (not active) and one hidden by an Owner or Manager are on no board, whatever their
--      figures.
--   C  Commission: earned and paid, Tier 1 and Tier 2, reversed and blocked left out; a row with no
--      paid date by its created date; equal to affiliate_portal_earnings (summary lifetime and the
--      by_month total) for every fixture login, this month and last.
--   K  The monthly minimums (rule 4): S$299.99 below_minimum (needed 0.01), S$300.00 ranked; 2
--      friends below_minimum (needed 1), 3 ranked; the lifetime boards rank anything above 0.
--   T  Ranking (rule 7): 1, 2, 3, 3, 5, ...; ties by short name (not by the hidden key), identical
--      short names by the hidden key; the top ends at rank 10 with every tie at 10 (11 rows);
--      "ranked" counts the whole board; rank 12 and 13 are not in the top but the viewer gets theirs.
--   F  Friends (rule 3): counted once, in the month of the first visit for the promotion; a past
--      customer (money taken before the month) not, a cancelled invoice does not make one, money
--      taken in the month does not stop it; a pending check not, a different-person check yes, a
--      same-person one never; referred after the month not; deleted, never visited, or a visit not
--      written on by staff not.
--   Q  Equal, friend by friend and per referrer, to referral_campaign_friends for every promotion
--      of exactly one calendar month in the database (the fixture adds this month's and last's).
--   L  Lifetime friends = the sum of the 12 months' counts for every fixture affiliate.
--   V  The viewer: ranked, below_minimum, none, hidden, inactive; can_view false (boards {}) for an
--      unverified login and for a login whose link is not proven (short_name null); a login that is
--      not an affiliate's refused 'Not an affiliate account'; anon refused (42501).
--   P  Privacy (rule 6): the portal's answer has no customer id, full name, phone or email of
--      anyone, and no other affiliate's money (checked on its text and its structure); exactly the
--      contract's keys.
--   M  The month: null = the current Singapore month; one of the 12 months; anything else 22023, for
--      the portal and the staff function.
--   S  affiliate_leaderboard_staff: Owners and Managers; every affiliate not deleted, by full name,
--      with the contract's keys, flags, figures and ranks; Staff, Admin, Inventory Manager, an
--      affiliate, a login with no profile and anon refused 42501.
--   H  set_affiliate_leaderboard_hidden: hide, the same again (nothing written), another reason (one
--      entry), show, show again (nothing); one write_audit_ex entry per real change; an unknown or
--      deleted affiliate P0002; a missing argument or a long reason 22023; other roles 42501 and
--      nothing written.
--   R  Rights: the portal and staff functions callable by signed-in logins and the service role,
--      not anon or PUBLIC; the internal ones by neither; the table the owner's alone (RLS on, no
--      policy, 42501 for a login); owner postgres, SECURITY DEFINER, search_path public, pg_temp;
--      550's AFTER md5s.
--   B0 (install mode) 550 refuses on a database whose functions are not production's after 548.
--   U  (install mode) scripts/affiliate-leaderboard/undo-550.sql drops everything and puts the
--      function fingerprint back; it refuses when a function is not 550's; a second undo refuses;
--      550 again makes the same.
--   X  (install mode) 550 a second time refuses.
--
-- Disposable local database only; everything is rolled back. Every name is invented ("Testing..."),
-- emails @example.invalid, phones +61 491 570 7nn / 8nn. Other affiliates already in the database
-- are hidden from the boards inside this transaction, so the boards hold the fixture alone. Run it
-- on a copy of production after 548 (it applies 550, then again); with -v skip_install=1 where 550
-- is in (B0, U and X skipped).
--   psql -X -v ON_ERROR_STOP=1 -f scripts/affiliate-leaderboard/tests/leaderboard-550.sql
\set ON_ERROR_STOP on
begin;
-- 555 (a repeated registration gets no VIP link): where it is in, its UNDO goes first of all, before
-- 554's (it changes event_web_register, and an older UNDO may check the function fingerprint).
select coalesce((select pg_get_functiondef(p.oid) like '%-- 555 (L24; the owner, 4 Dec 2026)%' from pg_proc p
                  where p.oid = to_regprocedure('public.event_web_register(uuid,jsonb)')), false) as t555_in \gset
\if :t555_in
\ir ../../event-website/undo-555.sql
\endif
-- 554 ("Already registered? Get VIP"): where it is in, its UNDO goes first of all, before 553's
-- (it adds a function, and an older UNDO may check the function fingerprint).
select to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)') is not null as t554_in \gset
\if :t554_in
\ir ../../event-website/undo-554.sql
\endif
-- 553 (only an Owner changes a product's commission settings): where it is in, its UNDO goes first of
-- all, before 552's (552's UNDO, and the older ones, check that the functions they changed are theirs).
select coalesce((select md5(pg_get_functiondef(p.oid)) from pg_proc p
                  where p.oid = to_regprocedure('public.save_product(uuid,jsonb,uuid[],uuid[])')), '') = 'aea7a7664a18830f93f3fad99ec1c949' as t553_in \gset
\if :t553_in
\ir ../../products/undo-553.sql
\endif
-- 552 (the Owner's repair keeps rates; the leaderboards need a proven login): where it is in, its
-- UNDO goes first of all, before 551's and 550's (they check that the functions they changed are theirs).
select coalesce((select md5(pg_get_functiondef(p.oid)) from pg_proc p
                  where p.oid = to_regprocedure('public.affiliate_leaderboard_rows(text,uuid)')), '') = '761bbe811ba7599ceb96f18ee324ac19' as t552_in \gset
\if :t552_in
\ir ../../commissions/undo-552.sql
\endif
set local lock_timeout = '10s';
set local statement_timeout = '300s';
create temp table failed(n serial, msg text);
create function pg_temp.check(ok boolean, msg text) returns void language plpgsql as
$$begin
  if ok is distinct from true then insert into failed(msg) values (msg); raise notice 'FAIL  %', msg;
  else raise notice 'PASS  %', msg; end if;
end$$;
create function pg_temp.fp() returns text language sql as
$$ select md5(string_agg(md5(pg_get_functiondef(p.oid)), '' order by p.oid::regprocedure::text)) || '/' || count(*)
     from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' $$;
set local search_path = public;
create temp table fp0 as select pg_temp.fp() as f;
select to_regprocedure('public.affiliate_portal_leaderboard(text)') is not null as had550 \gset
\if :{?skip_install}
\if :had550
\else
\echo 550 is not in: run without -v skip_install
select 1/0;
\endif
\set mode skip
\elif :had550
\echo 550 is already in: run with -v skip_install=1
select 1/0;
\else
\set mode install
\endif
select :'mode' = 'install' as by_us \gset

\if :by_us
-- ═════ B0 550 refuses on other functions ═════
savepoint b0;
create function public.t550_stray() returns int language sql as 'select 1';
\set ON_ERROR_STOP off
\ir ../../../supabase/550_affiliate_leaderboard.sql
\set ON_ERROR_STOP on
rollback to savepoint b0;
select pg_temp.check(:'LAST_ERROR_MESSAGE' like '550: the functions are not production''s after 548%'
                     and to_regprocedure('public.affiliate_portal_leaderboard(text)') is null
                     and to_regclass('public.affiliate_leaderboard_hidden') is null,
  'B0 550 refuses on functions other than production''s after 548 and makes nothing: ' || :'LAST_ERROR_MESSAGE');
select pg_temp.check((select f from fp0) = '96989a5a4588db9a5b1e17d7d828c61f/1481',
  'B1 installed on production''s functions after 548 (96989a5a.../1481): ' || (select f from fp0));
\ir ../../../supabase/550_affiliate_leaderboard.sql
\endif
set local search_path = public;

-- ═════ Helpers ═════
create temp table tx(k text primary key, v text);
create temp table fx(k text primary key, id uuid not null);
create temp table fixture_people(id uuid primary key);
create function pg_temp.tx(key text) returns text language sql as $$ select v from tx where k = key $$;
create function pg_temp.fx(key text) returns uuid language sql as $$ select id from fx where k = key $$;
create function pg_temp.put(key text, val text) returns void language sql as
$$ insert into tx values (key, val) on conflict (k) do update set v = excluded.v $$;
-- A kept answer as jsonb, or null when it was an error.
create function pg_temp.js(key text) returns jsonb language sql as
$$ select case when v like '{%' then v::jsonb end from tx where k = key $$;
create function pg_temp.mail(key text) returns text language sql as
$$ select 't550-' || lower(key) || '-' || pg_temp.tx('sfx') || '@example.invalid' $$;
-- A fresh made-up phone for every person: +61 491 570 700..899.
create function pg_temp.next_phone() returns text language plpgsql as
$$declare n int; begin
  n := coalesce(pg_temp.tx('phone')::int, 700) + 1;
  perform pg_temp.put('phone', n::text);
  if n > 899 then raise exception 'out of test phones'; end if;
  return '+61491570' || n::text;
end$$;
create function pg_temp.sg(d date, t time) returns timestamptz language sql as $$ select (d + t) at time zone 'Asia/Singapore' $$;
-- One statement as a login (a fx key of an auth user, 'anon', or null for the owner of the database):
-- its first column as text, or 'ERR <sqlstate> <message>'.
create function pg_temp.as_login(p_who text, q text) returns text language plpgsql as $f$
declare v text; s text; m text; u uuid := pg_temp.fx('u:' || p_who);
begin
  perform set_config('request.headers', '', true);
  if p_who = 'anon' then
    perform set_config('request.jwt.claim.sub', '', true);
    perform set_config('request.jwt.claim.role', 'anon', true);
    perform set_config('request.jwt.claims', '{"role":"anon"}', true);
    execute 'set local role anon';
  else
    perform set_config('request.jwt.claim.sub', u::text, true);
    perform set_config('request.jwt.claim.role', 'authenticated', true);
    perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
    execute 'set local role authenticated';
  end if;
  begin
    execute q into v;
  exception when others then
    get stacked diagnostics s = returned_sqlstate, m = message_text;
    v := 'ERR ' || s || ' ' || m;
  end;
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claim.role', '', true);
  return v;
end $f$;
-- The portal's answer for a login and a month (null: the default), kept under 'lb:<who>:<month>'.
create function pg_temp.lb(p_who text, p_month text default null) returns jsonb language plpgsql as $f$
declare v text;
begin
  v := pg_temp.as_login(p_who, format('select public.affiliate_portal_leaderboard(%s)::text', coalesce(quote_literal(p_month), 'null')));
  perform pg_temp.put('lb:' || p_who || ':' || coalesce(p_month, ''), v);
  return case when v like '{%' then v::jsonb else jsonb_build_object('error', v) end;
end $f$;
create function pg_temp.j(p_who text, p_month text default null) returns jsonb language sql as
$$ select case when v like '{%' then v::jsonb else jsonb_build_object('error', v) end from tx where k = 'lb:' || p_who || ':' || coalesce(p_month, '') $$;
create function pg_temp.bd(p_who text, p_board text, p_month text default null) returns jsonb language sql as
$$ select pg_temp.j(p_who, p_month) -> 'boards' -> p_board $$;
-- A board's top as 'rank:name:value:me' strings, in order.
create function pg_temp.top(p_who text, p_board text, p_month text default null) returns text[] language sql as
$$ select coalesce(array_agg((t ->> 'rank') || ':' || (t ->> 'name') || ':' || coalesce(t ->> 'value', 'null') || ':' || (t ->> 'me') order by o), '{}')
     from jsonb_array_elements(pg_temp.bd(p_who, p_board, p_month) -> 'top') with ordinality x(t, o) $$;
create function pg_temp.me(p_who text, p_board text, p_month text default null) returns jsonb language sql as
$$ select pg_temp.bd(p_who, p_board, p_month) -> 'me' $$;
create function pg_temp.meis(rnk int, val numeric, status text, needed numeric) returns jsonb language sql as
$$ select jsonb_build_object('rank', rnk, 'value', val, 'status', status, 'needed', needed) $$;
-- The staff answer's row for a fixture key.
create function pg_temp.srow(p_staff jsonb, key text) returns jsonb language sql as
$$ select a from jsonb_array_elements(p_staff -> 'affiliates') a where (a ->> 'customer_id')::uuid = pg_temp.fx(key) $$;
create function pg_temp.sn(key text) returns text language sql as
$$ select public.affiliate_leaderboard_short_name(c.first_name, c.last_name, c.full_name) from public.customers c where c.id = pg_temp.fx(key) $$;

-- ═════ Dates ═════
-- d0: this month's first day (Singapore); d1: last month's last day; d1f: last month's first day.
do $$ begin
  insert into tx values ('sfx', lower(substr(md5(random()::text || clock_timestamp()::text), 1, 6)));
  insert into tx values ('d0', date_trunc('month', public.sg_today()::timestamp)::date::text);
  insert into tx values ('d1', (date_trunc('month', public.sg_today()::timestamp)::date - 1)::text);
  insert into tx values ('d1f', (date_trunc('month', public.sg_today()::timestamp) - interval '1 month')::date::text);
  insert into tx values ('m0', to_char(public.sg_today(), 'YYYY-MM'));
  insert into tx values ('m1', to_char(date_trunc('month', public.sg_today()::timestamp) - interval '1 month', 'YYYY-MM'));
end $$;
select pg_temp.tx('d0')::date as d0, pg_temp.tx('d1')::date as d1, pg_temp.tx('d1f')::date as d1f,
       pg_temp.tx('m0') as m0, pg_temp.tx('m1') as m1 \gset

-- ═════ Fixtures ═════
select pg_temp.check(not exists (select 1 from public.customers c where public.normalize_customer_phone(c.phone) ~ '^\+61491570[78][0-9][0-9]$'),
  'P0 no customer uses the test phones (+61491570700..899)');
-- Staff logins (an Owner, a Manager, an Admin, Staff, an Inventory Manager) and a login with no profile.
do $$
declare k text; u uuid; r text;
begin
  foreach k in array array['own', 'mgr', 'adm', 'stf', 'inv', 'nobody'] loop
    u := gen_random_uuid(); insert into fx values ('u:' || k, u);
    insert into auth.users(id, email, email_confirmed_at) values (u, pg_temp.mail(k), now());
    r := case k when 'own' then 'owner' when 'mgr' then 'manager' when 'adm' then 'admin' when 'stf' then 'staff'
                when 'inv' then 'inventory_manager' end;
    if r is not null then
      insert into public.profiles(id, full_name, email, role, is_active, invitation_status)
      values (u, 'Testing Staff ' || k, pg_temp.mail(k), r::public.user_role, true, 'accepted');
    end if;
  end loop;
  insert into public.stores(name, code, country_code) values ('Testing T550 Store', 'T550' || pg_temp.tx('sfx'), 'SG') returning id into u;
  insert into fx values ('store', u);
  insert into public.survey_links(token, store_id) values ('t550-centre-' || pg_temp.tx('sfx'), pg_temp.fx('store')) returning id into u;
  insert into fx values ('link', u);
end $$;
-- An affiliate: a customer with an affiliate record and (unless said) a claimed portal login,
-- made in this transaction with the record (so the link is proven, 508's 'own_record'), unless
-- proven is false (the record made 30 days ago, another email: not proven).
create function pg_temp.aff(key text, p_first text, p_last text, p_status text default 'active', p_login boolean default true,
                            p_verified boolean default true, p_deleted boolean default false, p_id_prefix text default null,
                            p_proven boolean default true, p_login_status text default 'claimed') returns uuid language plpgsql as
$$declare c uuid := gen_random_uuid(); u uuid;
begin
  if p_id_prefix is not null then c := (p_id_prefix || substr(c::text, 2))::uuid; end if;
  insert into public.customers(id, full_name, first_name, last_name, phone, email, created_at)
  values (c, p_first || ' ' || p_last || ' ' || pg_temp.tx('sfx'), p_first, p_last, pg_temp.next_phone(),
          case when p_proven then pg_temp.mail(key) else pg_temp.mail('rec' || key) end,
          case when p_proven then now() else now() - interval '30 days' end);
  insert into public.customer_affiliates(customer_id, status, activated_at, referral_code, deleted_at)
  values (c, p_status, now() - interval '90 days', upper('T550' || key || pg_temp.tx('sfx')), case when p_deleted then now() end);
  insert into fx values (key, c);
  insert into fixture_people values (c);
  if p_login then
    u := gen_random_uuid(); insert into fx values ('u:' || key, u);
    insert into auth.users(id, email, email_confirmed_at) values (u, pg_temp.mail(key), now());
    insert into public.affiliate_accounts(auth_user_id, customer_id, status, email_verified_at)
    values (u, c, p_login_status, case when p_verified then now() end);
  end if;
  return c;
end$$;
-- A commission row (the invoice behind it is not needed: foreign keys are not checked for it).
create function pg_temp.com(key text, amount numeric, tier text, status text, paid date, created timestamptz default null) returns void
language plpgsql as
$$begin
  set local session_replication_role = replica;
  insert into public.commissions(invoice_id, buyer_customer_id, referrer_customer_id, tier, line_amount, rate, commission_amount,
                                 status, invoice_paid_date, created_at)
  values (gen_random_uuid(), pg_temp.fx(key), pg_temp.fx(key), tier::public.commission_tier, amount * 10, 0.1, amount,
          status::public.commission_status, paid, coalesce(created, now()));
  set local session_replication_role = origin;
end$$;
-- A Tier 1 friend of a referrer, referred on a day (09:00 Singapore), with a visit through the centre's
-- link on a day (11:00), reviewed by an Owner with a finding (534) unless said.
create function pg_temp.friend(key text, ref text, referred date, visit date default null, reviewed boolean default true) returns uuid
language plpgsql as
$$declare v uuid; ph text := pg_temp.next_phone();
begin
  insert into public.customers(full_name, phone, email, referred_by, referred_at, referral_source)
  values ('Testing Friend ' || key || ' ' || pg_temp.tx('sfx'), ph, pg_temp.mail('f' || key), pg_temp.fx(ref),
          pg_temp.sg(referred, '09:00'), 'affiliate_link') returning id into v;
  insert into fx values (key, v);
  insert into fixture_people values (v);
  if visit is not null then
    insert into public.health_surveys(survey_no, store_id, survey_link_id, customer_id, full_name, phone, source, submitted_at,
                                      reviewed_at, acidity_result)
    values ('HS-T550-' || key || '-' || pg_temp.tx('sfx'), pg_temp.fx('store'), pg_temp.fx('link'), v,
            'Testing Friend ' || key || ' ' || pg_temp.tx('sfx'), ph, 'public_form', pg_temp.sg(visit, '11:00'),
            case when reviewed then now() end, case when reviewed then 'green' end);
  end if;
  return v;
end$$;
create function pg_temp.inv(key text, status text, business date) returns void language plpgsql as
$$begin
  set local session_replication_role = replica;
  insert into public.invoices(invoice_no, store_id, customer_id, created_by, status, business_date)
  values ('T550-' || key || '-' || pg_temp.tx('sfx'), pg_temp.fx('store'), pg_temp.fx(key), pg_temp.fx('u:own'),
          status::public.invoice_status, business);
  set local session_replication_role = origin;
end$$;
create function pg_temp.chk(key text, status text) returns void language sql as
$$ insert into public.referral_signup_checks(customer_id, referrer_customer_id, normalized_phone, status, decided_at, decided_by)
   select c.id, c.referred_by, public.normalize_customer_phone(c.phone), status,
          case when status <> 'pending' then now() end, case when status <> 'pending' then pg_temp.fx('u:own') end
     from public.customers c where c.id = pg_temp.fx(key) $$;

do $$ declare d0 date := pg_temp.tx('d0')::date; d1 date := pg_temp.tx('d1')::date; d1f date := pg_temp.tx('d1f')::date;
begin
  -- The A group: this month's commission board and its eligibility.
  perform pg_temp.aff('A1', 'TestingA1', 'Lb');
  perform pg_temp.aff('A2', 'TestingA2', 'Lb');
  perform pg_temp.aff('A3', 'TestingTwin', 'Quill', p_id_prefix => '0');
  perform pg_temp.aff('A4', 'TestingA4', 'Lb', p_verified => false);
  perform pg_temp.aff('A5', 'TestingA5', 'Lb', p_login => false);
  perform pg_temp.aff('A6', 'TestingA6', 'Lb', p_status => 'inactive');
  perform pg_temp.aff('A7', 'TestingA7', 'Lb', p_deleted => true);
  perform pg_temp.aff('A8', 'TestingA8', 'Lb');
  -- A9: a verified login that is 'disabled'; A10: an active affiliate whose customer is deleted.
  perform pg_temp.aff('A9', 'TestingA9', 'Lb', p_login_status => 'disabled');
  perform pg_temp.aff('A10', 'TestingA10', 'Lb');
  -- The T group: last month's commission, for the lifetime board's ranks and its top-10 cut.
  perform pg_temp.aff('T1', 'TestingT1', 'Lb');
  perform pg_temp.aff('T2', 'TestingZulu', 'Lb', p_id_prefix => '0');
  perform pg_temp.aff('T3', 'TestingAlpha', 'Lb', p_id_prefix => 'f');
  perform pg_temp.aff('T4', 'TestingT4', 'Lb'); perform pg_temp.aff('T5', 'TestingT5', 'Lb');
  perform pg_temp.aff('T6', 'TestingT6', 'Lb'); perform pg_temp.aff('T7', 'TestingT7', 'Lb');
  perform pg_temp.aff('T8', 'TestingT8', 'Lb');
  perform pg_temp.aff('T9', 'TestingTwin', 'Quartz', p_id_prefix => 'f');
  perform pg_temp.aff('T10', 'TestingT10', 'Lb');
  -- U: a verified login whose link to its record is not proven.
  perform pg_temp.aff('U', 'TestingU', 'Lb', p_proven => false);

  -- Commission (C, K, T).
  perform pg_temp.com('A1', 300.00, 'tier1', 'earned', d0);
  perform pg_temp.com('A1', 200.00, 'tier2', 'paid', d0);
  perform pg_temp.com('A1', 999.00, 'tier1', 'reversed', d0);
  perform pg_temp.com('A1', 888.00, 'tier2', 'blocked', d0);
  perform pg_temp.com('A1', 4500.00, 'tier1', 'earned', d1);
  perform pg_temp.com('A2', 300.00, 'tier1', 'earned', d0);
  perform pg_temp.com('A3', 199.99, 'tier1', 'earned', d0);
  perform pg_temp.com('A3', 100.00, 'tier2', 'earned', null, pg_temp.sg(d0, '12:00'));
  perform pg_temp.com('A3', 100.00, 'tier1', 'paid', d1);
  perform pg_temp.com('A4', 1000.00, 'tier1', 'earned', d0);
  perform pg_temp.com('A5', 900.00, 'tier1', 'earned', d0);
  perform pg_temp.com('A6', 800.00, 'tier1', 'earned', d0);
  perform pg_temp.com('A7', 700.00, 'tier1', 'earned', d0);
  perform pg_temp.com('A8', 600.00, 'tier1', 'earned', d0);
  perform pg_temp.com('A9', 950.00, 'tier1', 'earned', d0);
  perform pg_temp.com('A10', 975.00, 'tier1', 'earned', d0);
  perform pg_temp.friend('a9f1', 'A9', d0, d0); perform pg_temp.friend('a9f2', 'A9', d0, d0); perform pg_temp.friend('a9f3', 'A9', d0, d0);
  perform pg_temp.friend('a10f1', 'A10', d0, d0); perform pg_temp.friend('a10f2', 'A10', d0, d0); perform pg_temp.friend('a10f3', 'A10', d0, d0);
  update public.customers set deleted_at = now() where id = pg_temp.fx('A10');
  perform pg_temp.com('T1', 4111.11, 'tier1', 'earned', d1);
  perform pg_temp.com('T2', 3222.22, 'tier1', 'earned', d1);
  perform pg_temp.com('T3', 3222.22, 'tier2', 'paid', d1);
  perform pg_temp.com('T4', 2000.00, 'tier1', 'earned', d1);
  perform pg_temp.com('T5', 1500.00, 'tier1', 'earned', d1);
  perform pg_temp.com('T6', 1200.00, 'tier1', 'earned', d1);
  perform pg_temp.com('T7', 1000.00, 'tier1', 'earned', d1);
  perform pg_temp.com('T8', 800.00, 'tier1', 'earned', d1);
  perform pg_temp.com('T9', 399.99, 'tier1', 'earned', d1);
  perform pg_temp.com('T10', 100.00, 'tier1', 'earned', d1);

  -- Friends (F).
  perform pg_temp.friend('a1f1', 'A1', d0, d0); perform pg_temp.friend('a1f2', 'A1', d0, d0); perform pg_temp.friend('a1f3', 'A1', d0, d0);
  perform pg_temp.friend('t1f1', 'T1', d0, d0); perform pg_temp.friend('t1f2', 'T1', d0, d0); perform pg_temp.friend('t1f3', 'T1', d0, d0);
  perform pg_temp.friend('a2f1', 'A2', d0, d0); perform pg_temp.friend('a2f2', 'A2', d0, d0);
  perform pg_temp.friend('a2f3', 'A2', d1f, d1f);
  perform pg_temp.friend('a4f1', 'A4', d0, d0); perform pg_temp.friend('a4f2', 'A4', d0, d0);
  perform pg_temp.friend('a4f3', 'A4', d0, d0); perform pg_temp.friend('a4f4', 'A4', d0, d0);
  perform pg_temp.friend('a8f1', 'A8', d0, d0); perform pg_temp.friend('a8f2', 'A8', d0, d0); perform pg_temp.friend('a8f3', 'A8', d0, d0);
  -- A3's: the promotion's conditions, one by one.
  perform pg_temp.friend('e1', 'A3', d0, d0); perform pg_temp.inv('e1', 'paid', d1);             -- past customer: no
  perform pg_temp.friend('e2', 'A3', d0, d0); perform pg_temp.inv('e2', 'paid', d0);             -- paid in the month: yes
  perform pg_temp.friend('e3', 'A3', d0, d0); perform pg_temp.chk('e3', 'pending');              -- pending check: no
  perform pg_temp.friend('e4', 'A3', d0, d0); perform pg_temp.chk('e4', 'different_person');     -- checked: yes
  perform pg_temp.friend('e5', 'A3', d0, d0); perform pg_temp.chk('e5', 'same_person');          -- same person: never
  perform pg_temp.friend('e6', 'A3', d0, d1f);                                                   -- referred after the visit's month: no
  perform pg_temp.friend('e7', 'A3', d0, d0); update public.customers set deleted_at = now() where id = pg_temp.fx('e7');  -- deleted: no
  perform pg_temp.friend('e8', 'A3', d0, null);                                                  -- never visited: no
  perform pg_temp.friend('e9', 'A3', d0, d0, false);                                             -- visit nobody wrote on: no
  perform pg_temp.friend('e10', 'A3', d0, d0); perform pg_temp.inv('e10', 'cancelled', d1);      -- cancelled invoice: yes
  perform pg_temp.friend('e11', 'A3', d0, d0); perform pg_temp.inv('e11', 'partially_paid', d1); -- part-paid before: no

  -- Promotions of exactly this month and last (for Q).
  insert into public.referral_campaigns(code, title, reward_reason, starts_on, ends_on, tiers) values
    ('T550-M0-' || pg_temp.tx('sfx'), 'Testing T550 this month', 'Testing', d0, (d0 + interval '1 month')::date - 1, array[3]),
    ('T550-M1-' || pg_temp.tx('sfx'), 'Testing T550 last month', 'Testing', d1f, d1, array[3]);
  -- A6 is inactive and hidden too (its own answer says inactive first).
  insert into public.affiliate_leaderboard_hidden(customer_id, reason) values (pg_temp.fx('A6'), 'Testing: inactive and hidden');
  -- Every affiliate already in the database is hidden from the boards here (rolled back).
  insert into public.affiliate_leaderboard_hidden(customer_id, reason)
  select ca.customer_id, 'Testing: not part of the T550 fixture' from public.customer_affiliates ca
   where not exists (select 1 from fixture_people f where f.id = ca.customer_id)
  on conflict do nothing;
end $$;

-- ═════ N the short name ═════
select pg_temp.check(public.affiliate_leaderboard_short_name('TestingA1', 'Lb', 'x y') = 'TestingA1 L.'
                     and public.affiliate_leaderboard_short_name('  Mary  Ann ', null, 'Mary Ann tan') = 'Mary A.'
                     and public.affiliate_leaderboard_short_name(null, '', ' testing  kwok  li ') = 'testing K.'
                     and public.affiliate_leaderboard_short_name('Testing', 'van der Berg', null) = 'Testing V.'
                     and public.affiliate_leaderboard_short_name(null, null, 'Testingonly') = 'Testingonly'
                     and public.affiliate_leaderboard_short_name(null, null, '测试名') = '测试名'
                     and public.affiliate_leaderboard_short_name('', ' ', '  ') = 'Affiliate'
                     and public.affiliate_leaderboard_short_name(null, null, null) = 'Affiliate',
  'N1 short names: first word + initial (last name, else the full name''s second word) and a full stop; one word alone; ''Affiliate'' when empty');
select pg_temp.check(pg_temp.sn('A3') = 'TestingTwin Q.' and pg_temp.sn('T9') = 'TestingTwin Q.' and pg_temp.sn('T3') = 'TestingAlpha L.',
  'N2 the fixture''s short names (A3 and T9 share one)');

-- ═════ H hide and show (A8 ends hidden) ═════
create temp table aud0 as select count(*) as n from public.audit_logs where table_name = 'affiliate_leaderboard_hidden';
create function pg_temp.aud(key text) returns int language sql as
$$ select count(*)::int from public.audit_logs where table_name = 'affiliate_leaderboard_hidden' and record_id = pg_temp.fx(key) $$;
select pg_temp.put('h1', pg_temp.as_login('own', format('select public.set_affiliate_leaderboard_hidden(%L, true, %L)::text', pg_temp.fx('A8'), '  Testing reason  ')));
select pg_temp.check(pg_temp.js('h1') = jsonb_build_object('customer_id', pg_temp.fx('A8'), 'hidden', true)
                     and (select reason = 'Testing reason' and hidden_by = pg_temp.fx('u:own') from public.affiliate_leaderboard_hidden where customer_id = pg_temp.fx('A8'))
                     and pg_temp.aud('A8') = 1
                     and exists (select 1 from public.audit_logs a where a.table_name = 'affiliate_leaderboard_hidden' and a.record_id = pg_temp.fx('A8')
                                  and a.action = 'leaderboard_hidden' and a.changed_by = pg_temp.fx('u:own') and a.reason = 'Testing reason'
                                  and a.module = 'customer_affiliates' and a.old_data is null and a.new_data ->> 'reason' = 'Testing reason'),
  'H1 an Owner hides A8 with a reason (trimmed): {customer_id, hidden}, the row, one audit entry: ' || pg_temp.tx('h1'));
select pg_temp.put('h2', pg_temp.as_login('own', format('select public.set_affiliate_leaderboard_hidden(%L, true, %L)::text', pg_temp.fx('A8'), 'Testing reason')));
select pg_temp.check(pg_temp.js('h2') ->> 'hidden' = 'true' and pg_temp.aud('A8') = 1, 'H2 hiding again with the same reason writes nothing: ' || pg_temp.tx('h2'));
select pg_temp.put('h3', pg_temp.as_login('mgr', format('select public.set_affiliate_leaderboard_hidden(%L, true, %L)::text', pg_temp.fx('A8'), 'Testing other reason')));
select pg_temp.check(pg_temp.js('h3') ->> 'hidden' = 'true' and pg_temp.aud('A8') = 2 and (select reason from public.affiliate_leaderboard_hidden where customer_id = pg_temp.fx('A8')) = 'Testing other reason'
                     and exists (select 1 from public.audit_logs a where a.record_id = pg_temp.fx('A8') and a.action = 'leaderboard_hidden_reason_changed'
                                  and a.changed_by = pg_temp.fx('u:mgr') and a.old_data ->> 'reason' = 'Testing reason' and a.new_data ->> 'reason' = 'Testing other reason'),
  'H3 a Manager changes the reason: one entry, old and new reason: ' || pg_temp.tx('h3'));
select pg_temp.put('h4', pg_temp.as_login('own', format('select public.set_affiliate_leaderboard_hidden(%L, false)::text', pg_temp.fx('A8'))));
select pg_temp.put('h5', pg_temp.as_login('own', format('select public.set_affiliate_leaderboard_hidden(%L, false, null)::text', pg_temp.fx('A8'))));
select pg_temp.check(pg_temp.js('h4') = jsonb_build_object('customer_id', pg_temp.fx('A8'), 'hidden', false)
                     and pg_temp.js('h5') ->> 'hidden' = 'false'
                     and not exists (select 1 from public.affiliate_leaderboard_hidden where customer_id = pg_temp.fx('A8'))
                     and pg_temp.aud('A8') = 3
                     and exists (select 1 from public.audit_logs a where a.record_id = pg_temp.fx('A8') and a.action = 'leaderboard_shown' and a.new_data is null),
  'H4 shown: the row gone, one entry; shown again: nothing written');
select pg_temp.put('h6', pg_temp.as_login('own', format('select public.set_affiliate_leaderboard_hidden(%L, true, null)::text', pg_temp.fx('A8'))));
select pg_temp.check(pg_temp.js('h6') ->> 'hidden' = 'true' and pg_temp.aud('A8') = 4 and (select reason is null from public.affiliate_leaderboard_hidden where customer_id = pg_temp.fx('A8')),
  'H5 hidden again with no reason (A8 stays hidden for the boards below)');
select pg_temp.put('h7a', pg_temp.as_login('own', format('select public.set_affiliate_leaderboard_hidden(%L, true)::text', gen_random_uuid())));
select pg_temp.put('h7b', pg_temp.as_login('own', format('select public.set_affiliate_leaderboard_hidden(%L, true)::text', pg_temp.fx('A7'))));
select pg_temp.put('h7c', pg_temp.as_login('own', format('select public.set_affiliate_leaderboard_hidden(%L, null)::text', pg_temp.fx('A1'))));
select pg_temp.put('h7d', pg_temp.as_login('own', format('select public.set_affiliate_leaderboard_hidden(%L, true, %L)::text', pg_temp.fx('A1'), repeat('x', 501))));
select pg_temp.put('h7e', pg_temp.as_login('own', format('select public.set_affiliate_leaderboard_hidden(null, true)::text')));
select pg_temp.check(pg_temp.tx('h7a') like 'ERR P0002 %' and pg_temp.tx('h7b') like 'ERR P0002 %' and pg_temp.tx('h7c') like 'ERR 22023 %'
                     and pg_temp.tx('h7d') like 'ERR 22023 %' and pg_temp.tx('h7e') like 'ERR 22023 %'
                     and pg_temp.aud('A1') = 0 and pg_temp.aud('A7') = 0,
  'H6 an unknown or deleted affiliate P0002; no hide/show, a long reason or no affiliate 22023; nothing written: '
  || pg_temp.tx('h7a') || ' | ' || pg_temp.tx('h7c'));
select pg_temp.check(bool_and(pg_temp.as_login(w, format('select public.set_affiliate_leaderboard_hidden(%L, true, ''Testing'')::text', pg_temp.fx('A1'))) like 'ERR 42501%')
                     and pg_temp.aud('A1') = 0 and not exists (select 1 from public.affiliate_leaderboard_hidden where customer_id = pg_temp.fx('A1')),
  'H7 Staff, an Admin, an Inventory Manager, an affiliate, a login with no profile and anon may not hide (42501); nothing written')
  from unnest(array['stf', 'adm', 'inv', 'A1', 'nobody', 'anon']) w;
select pg_temp.check((select count(*) from public.audit_logs where table_name = 'affiliate_leaderboard_hidden') - (select n from aud0) = 4,
  'H8 four audit entries in all, for four real changes');

-- ═════ The portal's answers ═════
select pg_temp.lb(w) is not null from unnest(array['A1', 'A2', 'A3', 'A4', 'A6', 'A8', 'T9', 'T10', 'U', 'stf', 'nobody', 'anon']) w \g /dev/null
select pg_temp.lb('A1', :'m1') is not null, pg_temp.lb('A2', :'m1') is not null \g /dev/null

-- ═════ M the month ═════
select pg_temp.check(pg_temp.j('A1') ->> 'month' = :'m0'
                     and pg_temp.j('A1') -> 'months' = (select jsonb_agg(to_char(date_trunc('month', public.sg_today()::timestamp) - make_interval(months => i), 'YYYY-MM') order by i)
                                                         from generate_series(0, 11) i)
                     and jsonb_array_length(pg_temp.j('A1') -> 'months') = 12 and pg_temp.j('A1') -> 'months' ->> 0 = :'m0'
                     and pg_temp.j('A1') -> 'minimum' = '{"commission": 300, "friends": 3}'::jsonb,
  'M1 null is the current Singapore month; months = the 12 newest first; minimum {300, 3}: ' || (pg_temp.j('A1') -> 'months')::text);
select pg_temp.check(pg_temp.j('A1', :'m1') ->> 'month' = :'m1', 'M2 last month can be asked for');
select pg_temp.check(bool_and(pg_temp.as_login('A1', format('select public.affiliate_portal_leaderboard(%L)::text', m)) like 'ERR 22023 %'
                              and pg_temp.as_login('own', format('select public.affiliate_leaderboard_staff(%L)::text', m)) like 'ERR 22023 %'),
  'M3 not one of the 12 months (13 back, next month, 2026-13, 2026-1, '''', text): 22023 from both')
  from unnest(array[to_char(date_trunc('month', public.sg_today()::timestamp) - interval '12 months', 'YYYY-MM'),
                    to_char(date_trunc('month', public.sg_today()::timestamp) + interval '1 month', 'YYYY-MM'),
                    '2026-13', '2026-1', '', 'December']) m;

-- ═════ V the viewer, P privacy ═════
select pg_temp.check(pg_temp.j('A1') -> 'viewer' = jsonb_build_object('can_view', true, 'verified', true, 'short_name', 'TestingA1 L.')
                     and (select array_agg(k order by k) from jsonb_object_keys(pg_temp.j('A1')) k) = array['boards', 'minimum', 'month', 'months', 'viewer']
                     and (select array_agg(k order by k) from jsonb_object_keys(pg_temp.j('A1') -> 'boards') k)
                         = array['commission_lifetime', 'commission_month', 'friends_lifetime', 'friends_month'],
  'V1 a proven, verified login sees the four boards: ' || (pg_temp.j('A1') -> 'viewer')::text);
select pg_temp.check(pg_temp.j('A4') = jsonb_build_object('month', :'m0', 'months', pg_temp.j('A1') -> 'months', 'minimum', pg_temp.j('A1') -> 'minimum',
                                                          'viewer', jsonb_build_object('can_view', false, 'verified', false, 'short_name', 'TestingA4 L.'),
                                                          'boards', '{}'::jsonb),
  'V2 an unverified login: can_view false, boards {}: ' || pg_temp.j('A4')::text);
select pg_temp.check(pg_temp.j('U') -> 'viewer' = jsonb_build_object('can_view', false, 'verified', true, 'short_name', null)
                     and pg_temp.j('U') -> 'boards' = '{}'::jsonb,
  'V3 a verified login whose link is not proven: can_view false, no short name, boards {}: ' || pg_temp.j('U')::text);
select pg_temp.check(pg_temp.j('stf') ->> 'error' like 'ERR P0001 Not an affiliate account%' and pg_temp.j('nobody') ->> 'error' like 'ERR P0001 Not an affiliate account%',
  'V4 a staff login and a login with no profile: Not an affiliate account: ' || (pg_temp.j('stf') ->> 'error'));
select pg_temp.check(pg_temp.j('anon') ->> 'error' like 'ERR 42501 %', 'V5 anon is refused (42501): ' || (pg_temp.j('anon') ->> 'error'));
select pg_temp.check(bool_and(pg_temp.j(w)::text not like '%' || f.id::text || '%'
                              and pg_temp.j(w)::text not like '%' || c.full_name || '%'
                              and pg_temp.j(w)::text not like '%' || coalesce(c.phone, 'no phone') || '%'
                              and pg_temp.j(w)::text not like '%' || coalesce(c.email, 'no email') || '%'),
  'P1 ' || w || '''s answer holds no customer id, full name, phone or email of anyone in the fixture, its own included')
  from unnest(array['A1', 'A3', 'A8', 'T10']) w, fixture_people f join public.customers c on c.id = f.id group by w;
select pg_temp.check(pg_temp.j('A1')::text not like '%@%' and pg_temp.j('A1')::text not like '%+6149157%'
                     and pg_temp.j('A1')::text not like '%4111.11%' and pg_temp.j('A1')::text not like '%3222.22%'
                     and pg_temp.j('A1')::text not like '%399.99%' and pg_temp.j('A1')::text not like '%299.99%'
                     and pg_temp.j('A1')::text not like '%4500%' and pg_temp.j('A1', :'m1')::text not like '%4111.11%',
  'P2 A1''s answer has no email, phone, nor any other affiliate''s commission');
select pg_temp.check(bool_and(case when b like 'commission%' then (t ->> 'me')::boolean or t -> 'value' = 'null'::jsonb
                                   else jsonb_typeof(t -> 'value') = 'number' end
                              and (select array_agg(k order by k) from jsonb_object_keys(t) k) = array['me', 'name', 'rank', 'value']),
  'P3 ' || w || ': on the commission boards a value only on the viewer''s own row; friends counts for all; rows {rank, name, value, me}')
  from unnest(array['A1', 'A3', 'T10']) w,
       unnest(array['commission_month', 'commission_lifetime', 'friends_month', 'friends_lifetime']) b,
       jsonb_array_elements(pg_temp.bd(w, b) -> 'top') t group by w;
select pg_temp.check(bool_and((select array_agg(k order by k) from jsonb_object_keys(pg_temp.bd('A1', b)) k) = array['me', 'ranked', 'top']
                              and (select array_agg(k order by k) from jsonb_object_keys(pg_temp.me('A1', b)) k) = array['needed', 'rank', 'status', 'value']),
  'P4 each board is {ranked, top, me}; me is {rank, value, status, needed}')
  from unnest(array['commission_month', 'commission_lifetime', 'friends_month', 'friends_lifetime']) b;

-- ═════ K, T, E the commission boards ═════
select pg_temp.check(pg_temp.top('A1', 'commission_month') = array['1:TestingA1 L.:500.00:true', '2:TestingA2 L.:null:false']
                     and (pg_temp.bd('A1', 'commission_month') ->> 'ranked')::int = 2
                     and pg_temp.me('A1', 'commission_month') = pg_temp.meis(1, 500.00, 'ranked', null),
  'K1 this month: A1 S$500 rank 1 (own value), A2 S$300.00 rank 2 (no value), nobody else; A4 unverified, A5 no login, A6 inactive, A7 deleted, A8 hidden, '
  || 'A9 (disabled login) and A10 (customer deleted) are not there: '
  || array_to_string(pg_temp.top('A1', 'commission_month'), ' | '));
select pg_temp.check(pg_temp.me('A3', 'commission_month') = pg_temp.meis(null, 299.99, 'below_minimum', 0.01),
  'K2 S$299.99 is below the minimum, 0.01 needed: ' || pg_temp.me('A3', 'commission_month')::text);
select pg_temp.check(pg_temp.me('A2', 'commission_month') = pg_temp.meis(2, 300.00, 'ranked', null)
                     and pg_temp.top('A2', 'commission_month') = array['1:TestingA1 L.:null:false', '2:TestingA2 L.:300.00:true'],
  'K3 S$300.00 is ranked; A2 sees its own value and not A1''s');
select pg_temp.check(pg_temp.me('T10', 'commission_month') = pg_temp.meis(null, 0, 'none', null),
  'K4 nothing this month: none, value 0: ' || pg_temp.me('T10', 'commission_month')::text);
select pg_temp.check(pg_temp.me('A8', 'commission_month') = pg_temp.meis(null, 600.00, 'hidden', null)
                     and pg_temp.me('A8', 'commission_lifetime') = pg_temp.meis(null, 600.00, 'hidden', null)
                     and pg_temp.me('A8', 'friends_month') = pg_temp.meis(null, 3, 'hidden', null),
  'K5 a hidden affiliate sees its own figures, status hidden, no rank: ' || pg_temp.me('A8', 'commission_month')::text);
select pg_temp.check(pg_temp.me('A6', 'commission_month') = pg_temp.meis(null, 800.00, 'inactive', null),
  'K6 an inactive affiliate (hidden as well): status inactive: ' || pg_temp.me('A6', 'commission_month')::text);
select pg_temp.check(pg_temp.top('A1', 'commission_lifetime') = array[
                       '1:TestingA1 L.:5000.00:true', '2:TestingT1 L.:null:false', '3:TestingAlpha L.:null:false', '3:TestingZulu L.:null:false',
                       '5:TestingT4 L.:null:false', '6:TestingT5 L.:null:false', '7:TestingT6 L.:null:false', '8:TestingT7 L.:null:false',
                       '9:TestingT8 L.:null:false', '10:TestingTwin Q.:null:false', '10:TestingTwin Q.:null:false']
                     and (pg_temp.bd('A1', 'commission_lifetime') ->> 'ranked')::int = 13,
  'T1 lifetime: 1, 2, 3, 3, 5 ... 10, 10 (11 rows: every tie at 10), the tie at 3 by short name (Alpha before Zulu, against their hidden keys), 13 ranked: '
  || array_to_string(pg_temp.top('A1', 'commission_lifetime'), ' | '));
select pg_temp.check(pg_temp.top('A3', 'commission_lifetime') @> array['10:TestingTwin Q.:399.99:true', '10:TestingTwin Q.:null:false']
                     and (pg_temp.top('A3', 'commission_lifetime'))[10] = '10:TestingTwin Q.:399.99:true'
                     and (pg_temp.top('T9', 'commission_lifetime'))[11] = '10:TestingTwin Q.:399.99:true'
                     and pg_temp.me('A3', 'commission_lifetime') = pg_temp.meis(10, 399.99, 'ranked', null),
  'T2 two at rank 10 with the same short name: in the order of the hidden key (A3 first), each sees only its own value');
select pg_temp.check(pg_temp.me('A2', 'commission_lifetime') = pg_temp.meis(12, 300.00, 'ranked', null)
                     and pg_temp.me('T10', 'commission_lifetime') = pg_temp.meis(13, 100.00, 'ranked', null)
                     and not exists (select 1 from unnest(pg_temp.top('T10', 'commission_lifetime')) x where x like '%:true'),
  'T3 ranks 12 and 13 are outside the top; the viewer still gets its rank (any figure above 0 is ranked for lifetime)');
select pg_temp.check(pg_temp.top('A1', 'commission_month', :'m1') = array[
                       '1:TestingA1 L.:4500.00:true', '2:TestingT1 L.:null:false', '3:TestingAlpha L.:null:false', '3:TestingZulu L.:null:false',
                       '5:TestingT4 L.:null:false', '6:TestingT5 L.:null:false', '7:TestingT6 L.:null:false', '8:TestingT7 L.:null:false',
                       '9:TestingT8 L.:null:false', '10:TestingTwin Q.:null:false']
                     and (pg_temp.bd('A1', 'commission_month', :'m1') ->> 'ranked')::int = 10,
  'T4 last month''s board: T10 (S$100) and A3 (S$100) below the minimum, the rest ranked: '
  || array_to_string(pg_temp.top('A1', 'commission_month', :'m1'), ' | '));

-- ═════ F, K the friends boards ═════
select pg_temp.check((select array_agg(x order by x) from unnest(pg_temp.top('A1', 'friends_month')) x)
                       = array['1:TestingA1 L.:3:true', '1:TestingT1 L.:3:false', '1:TestingTwin Q.:3:false']
                     and pg_temp.top('A1', 'friends_month') = (select array_agg(x order by split_part(x, ':', 2)) from unnest(pg_temp.top('A1', 'friends_month')) x)
                     and (pg_temp.bd('A1', 'friends_month') ->> 'ranked')::int = 3,
  'F1 this month: A1, T1 and A3 with 3 friends each, all rank 1, by short name; A4 (4, unverified), A8 (3, hidden) and A9 (3, disabled login) not there: '
  || array_to_string(pg_temp.top('A1', 'friends_month'), ' | '));
select pg_temp.check(pg_temp.me('A3', 'friends_month') = pg_temp.meis(1, 3, 'ranked', null),
  'F2 A3''s 3: paid in the month, a different-person check and a cancelled invoice count; a past customer, a part-paid one before, a pending '
  || 'or same-person check, referred after the visit''s month, deleted, never visited, a visit nobody wrote on do not');
select pg_temp.check(pg_temp.me('A2', 'friends_month') = pg_temp.meis(null, 2, 'below_minimum', 1)
                     and pg_temp.me('A2', 'friends_month', :'m1') = pg_temp.meis(null, 1, 'below_minimum', 2),
  'K7 2 friends is below the minimum (1 needed); last month 1 (2 needed): ' || pg_temp.me('A2', 'friends_month')::text);
select pg_temp.check(pg_temp.me('T10', 'friends_month') = pg_temp.meis(null, 0, 'none', null)
                     and pg_temp.me('T10', 'friends_lifetime') = pg_temp.meis(null, 0, 'none', null),
  'K8 no friends: none');
select pg_temp.check((pg_temp.bd('A1', 'friends_lifetime') ->> 'ranked')::int = 4
                     and pg_temp.me('A2', 'friends_lifetime') = pg_temp.meis(1, 3, 'ranked', null)
                     and (select bool_and(x like '1:%:3:%') from unnest(pg_temp.top('A1', 'friends_lifetime')) x),
  'F3 lifetime: A1, T1, A3 and A2 (2 this month + 1 last) with 3 each, all rank 1: ' || array_to_string(pg_temp.top('A2', 'friends_lifetime'), ' | '));

-- ═════ Q equal to the promotion's counting ═════
create temp table q_cmp as
  select rc.id, to_char(rc.starts_on, 'YYYY-MM') as m,
         (select count(*) from (select f.referrer_customer_id, f.friend_customer_id from public.referral_campaign_friends(rc.id) f where f.counted
                                except select x.referrer_customer_id, x.friend_customer_id from public.affiliate_leaderboard_friend_facts() x
                                        where x.counted_month = to_char(rc.starts_on, 'YYYY-MM')) d) as only_promotion,
         (select count(*) from (select x.referrer_customer_id, x.friend_customer_id from public.affiliate_leaderboard_friend_facts() x
                                 where x.counted_month = to_char(rc.starts_on, 'YYYY-MM')
                                except select f.referrer_customer_id, f.friend_customer_id from public.referral_campaign_friends(rc.id) f where f.counted) d) as only_board,
         (select count(*) from public.referral_campaign_friends(rc.id) f where f.counted) as n
    from public.referral_campaigns rc
   where rc.starts_on = date_trunc('month', rc.starts_on::timestamp)::date
     and rc.ends_on = (date_trunc('month', rc.starts_on::timestamp) + interval '1 month')::date - 1;
select pg_temp.check(count(*) >= 2 and bool_and(only_promotion = 0 and only_board = 0),
  'Q1 for every promotion of one calendar month (' || count(*) || '), the friends counted are the same, friend by friend and referrer by referrer: '
  || string_agg(m || ' ' || n || '/' || only_promotion || '/' || only_board, ', ' order by m))
  from q_cmp;
select pg_temp.check((select n from q_cmp where m = :'m0' and id = (select id from public.referral_campaigns where code = 'T550-M0-' || pg_temp.tx('sfx'))) >= 12
                     and (select count(*) from public.referral_campaign_friends((select id from public.referral_campaigns where code = 'T550-M0-' || pg_temp.tx('sfx'))) f
                           where f.counted and f.referrer_customer_id = pg_temp.fx('A3')) = 3,
  'Q2 the fixture''s promotion for this month counts A3''s 3 friends, as the board');

-- ═════ S the staff function, L lifetime friends, C equal to the Earnings page ═════
select pg_temp.put('s:own', pg_temp.as_login('own', 'select public.affiliate_leaderboard_staff()::text'));
select pg_temp.put('s:mgr', pg_temp.as_login('mgr', 'select public.affiliate_leaderboard_staff(null)::text'));
select pg_temp.check(pg_temp.tx('s:own') like '{%' and pg_temp.js('s:mgr') = pg_temp.js('s:own')
                     and pg_temp.js('s:own') ->> 'month' = :'m0'
                     and pg_temp.js('s:own') -> 'months' = pg_temp.j('A1') -> 'months'
                     and pg_temp.js('s:own') -> 'minimum' = '{"commission": 300, "friends": 3}'::jsonb
                     and (select array_agg(k order by k) from jsonb_object_keys(pg_temp.js('s:own')) k) = array['affiliates', 'minimum', 'month', 'months'],
  'S1 an Owner and a Manager get the same staff answer {month, months, minimum, affiliates}');
select pg_temp.check((select array_agg(k order by k) from jsonb_object_keys(pg_temp.srow(pg_temp.js('s:own'), 'A1')) k)
                       = array['active', 'commission_lifetime', 'commission_month', 'customer_id', 'friends_lifetime', 'friends_month', 'full_name',
                               'has_login', 'hidden', 'hidden_reason', 'rank', 'short_name', 'verified']
                     and (select array_agg(k order by k) from jsonb_object_keys(pg_temp.srow(pg_temp.js('s:own'), 'A1') -> 'rank') k)
                       = array['commission_lifetime', 'commission_month', 'friends_lifetime', 'friends_month'],
  'S2 each affiliate has exactly the contract''s keys');
select pg_temp.check(pg_temp.srow(s, 'A7') is null
                     and (select bool_and(pg_temp.srow(s, k) is not null) from unnest(array['A1','A2','A3','A4','A5','A6','A8','A9','A10','T1','T9','T10','U']) k)
                     and (select array_agg(a ->> 'full_name' order by o) from jsonb_array_elements(s -> 'affiliates') with ordinality x(a, o))
                         = (select array_agg(a ->> 'full_name' order by a ->> 'full_name', a ->> 'customer_id') from jsonb_array_elements(s -> 'affiliates') a)
                     and jsonb_array_length(s -> 'affiliates') = (select count(*) from public.customer_affiliates where deleted_at is null),
  'S3 every affiliate not deleted (A7 is), ordered by full name')
  from (select pg_temp.js('s:own') as s) x;
select pg_temp.check(pg_temp.srow(s, 'A4') @> '{"has_login": true, "verified": false, "active": true, "hidden": false, "commission_month": 1000.00, "friends_month": 4}'
                     and pg_temp.srow(s, 'A4') -> 'rank' = '{"commission_month": null, "commission_lifetime": null, "friends_month": null, "friends_lifetime": null}'
                     and pg_temp.srow(s, 'A5') @> '{"has_login": false, "verified": false, "commission_month": 900.00}'
                     and pg_temp.srow(s, 'A6') @> '{"active": false, "verified": true, "hidden": true, "hidden_reason": "Testing: inactive and hidden", "commission_month": 800.00}'
                     and pg_temp.srow(s, 'A8') @> '{"hidden": true, "hidden_reason": null, "commission_month": 600.00, "friends_month": 3}'
                     and pg_temp.srow(s, 'A8') -> 'rank' ->> 'commission_month' is null
                     and pg_temp.srow(s, 'A1') @> jsonb_build_object('full_name', (select full_name from public.customers where id = pg_temp.fx('A1')),
                                                                     'short_name', 'TestingA1 L.',
                                                                     'commission_month', 500.00, 'commission_lifetime', 5000.00, 'friends_month', 3, 'friends_lifetime', 3,
                                                                     'rank', jsonb_build_object('commission_month', 1, 'commission_lifetime', 1, 'friends_month', 1, 'friends_lifetime', 1))
                     and pg_temp.srow(s, 'T10') -> 'rank' = '{"commission_month": null, "commission_lifetime": 13, "friends_month": null, "friends_lifetime": null}'
                     and pg_temp.srow(s, 'U') @> '{"has_login": true, "verified": true, "active": true, "commission_lifetime": 0}',
  'S4 flags, figures and ranks: unverified, no login, inactive, hidden shown with their figures and no rank; A1 ranked 1 on all four')
  from (select pg_temp.js('s:own') as s) x;
select pg_temp.check(pg_temp.srow(s, 'A9') @> '{"has_login": false, "verified": true, "active": true, "hidden": false, "commission_month": 950.00, "friends_month": 3}'
                     and pg_temp.srow(s, 'A9') -> 'rank' = '{"commission_month": null, "commission_lifetime": null, "friends_month": null, "friends_lifetime": null}',
  'E1 a verified login that is ''disabled'' counts as no login: has_login false, on no board (S$950, 3 friends): ' || (pg_temp.srow(s, 'A9'))::text)
  from (select pg_temp.js('s:own') as s) x;
select pg_temp.check(pg_temp.srow(s, 'A10') @> '{"has_login": true, "verified": true, "active": false, "hidden": false, "commission_month": 975.00, "friends_month": 0}'
                     and pg_temp.srow(s, 'A10') -> 'rank' = '{"commission_month": null, "commission_lifetime": null, "friends_month": null, "friends_lifetime": null}',
  'E2 an active affiliate whose customer is deleted is not active: active false, on no board (S$975; its 3 friends count for nobody, as in the promotion): ' || (pg_temp.srow(s, 'A10'))::text)
  from (select pg_temp.js('s:own') as s) x;
select pg_temp.check(bool_and(pg_temp.as_login(w, 'select public.affiliate_leaderboard_staff()::text') like 'ERR 42501%'),
  'S5 Staff, an Admin, an Inventory Manager, an affiliate, a login with no profile and anon are refused (42501)')
  from unnest(array['stf', 'adm', 'inv', 'A1', 'nobody', 'anon']) w;
-- L: each fixture affiliate's friends over the 12 months add up to its lifetime count.
create temp table s_months as
  select m, (select case when v like '{%' then v::jsonb end
               from pg_temp.as_login('own', format('select public.affiliate_leaderboard_staff(%L)::text', m)) v) as s
    from jsonb_array_elements_text(pg_temp.j('A1') -> 'months') m;
select pg_temp.check(bool_and((select sum((pg_temp.srow(sm.s, k) ->> 'friends_month')::int) from s_months sm)
                              = (pg_temp.srow(pg_temp.js('s:own'), k) ->> 'friends_lifetime')::int),
  'L1 lifetime friends = the sum of the 12 months for every fixture affiliate (A2: 2 + 1)')
  from unnest(array['A1','A2','A3','A4','A5','A6','A8','A9','A10','T1','T10','U']) k;
select pg_temp.check((pg_temp.srow((select s from s_months where m = :'m1'), 'A2') ->> 'friends_month')::int = 1
                     and (pg_temp.srow((select s from s_months where m = :'m1'), 'A3') ->> 'friends_month')::int = 0,
  'L2 last month: A2 1 friend; A3''s friend visiting last month but referred this month counts nowhere');
-- C: the Earnings page's own figures, as each login sees them.
create temp table earn as
  select k, (select case when v like '{%' then v::jsonb end from pg_temp.as_login(k, 'select public.affiliate_portal_earnings()::text') v) as e from unnest(array['A1','A2','A3','A6','A8','T1','T3','T9','T10']) k;
select pg_temp.check(bool_and((e -> 'summary' ->> 'lifetime')::numeric = (pg_temp.srow(s0, k) ->> 'commission_lifetime')::numeric
                              and coalesce((select (bm ->> 'total')::numeric from jsonb_array_elements(e -> 'by_month') bm where bm ->> 'month' = :'m0'), 0)
                                  = (pg_temp.srow(s0, k) ->> 'commission_month')::numeric
                              and coalesce((select (bm ->> 'total')::numeric from jsonb_array_elements(e -> 'by_month') bm where bm ->> 'month' = :'m1'), 0)
                                  = (pg_temp.srow(s1, k) ->> 'commission_month')::numeric),
  'C1 commission equals affiliate_portal_earnings for ' || string_agg(k, ', ') || ' (lifetime, this month''s and last month''s total): '
  || string_agg(k || '=' || (e -> 'summary' ->> 'lifetime'), ' '))
  from earn, (select pg_temp.js('s:own') as s0, (select s from s_months where m = :'m1') as s1) x;
select pg_temp.check((pg_temp.srow(pg_temp.js('s:own'), 'A1') ->> 'commission_month')::numeric = 500.00
                     and (pg_temp.srow(pg_temp.js('s:own'), 'A3') ->> 'commission_month')::numeric = 299.99,
  'C2 reversed and blocked rows left out (A1 500, not 2387); a row with no paid date counted by its created date (A3 299.99)');

-- ═════ R rights ═════
select pg_temp.check(has_function_privilege('authenticated', f, 'execute') and has_function_privilege('service_role', f, 'execute')
                     and not has_function_privilege('anon', f, 'execute')
                     and not exists (select 1 from pg_proc p, aclexplode(p.proacl) e where p.oid = f::regprocedure and e.grantee = 0),
  'R1 ' || f || ': signed-in logins and the service role, not anon or PUBLIC')
  from unnest(array['public.affiliate_portal_leaderboard(text)', 'public.affiliate_leaderboard_staff(text)',
                    'public.set_affiliate_leaderboard_hidden(uuid,boolean,text)']) f;
select pg_temp.check(not has_function_privilege('authenticated', f, 'execute') and not has_function_privilege('anon', f, 'execute')
                     and not exists (select 1 from pg_proc p, aclexplode(p.proacl) e where p.oid = f::regprocedure and e.grantee = 0),
  'R2 ' || f || ' is internal: neither signed-in logins nor anon nor PUBLIC')
  from unnest(array['public.affiliate_leaderboard_short_name(text,text,text)', 'public.affiliate_leaderboard_months()',
                    'public.affiliate_leaderboard_friend_facts()', 'public.affiliate_leaderboard_rows(text,uuid)']) f;
select pg_temp.check(pg_temp.as_login('A1', 'select count(*)::text from public.affiliate_leaderboard_rows(null, null)') like 'ERR 42501%'
                     and pg_temp.as_login('own', 'select count(*)::text from public.affiliate_leaderboard_friend_facts()') like 'ERR 42501%',
  'R3 an affiliate and even an Owner cannot call the internal functions directly (42501)');
select pg_temp.check(not has_table_privilege(g, 'public.affiliate_leaderboard_hidden', p), 'R4 ' || g || ' has no ' || p || ' on affiliate_leaderboard_hidden')
  from unnest(array['anon', 'authenticated', 'service_role']) g,
       unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) p;
select pg_temp.check(c.relrowsecurity and not exists (select 1 from pg_policy p where p.polrelid = c.oid)
                     and pg_get_userbyid(c.relowner) = 'postgres' and c.relacl::text = '{postgres=arwdDxtm/postgres}'
                     and pg_temp.as_login('own', 'select count(*)::text from public.affiliate_leaderboard_hidden') like 'ERR 42501%'
                     and pg_temp.as_login('A1', 'select count(*)::text from public.affiliate_leaderboard_hidden') like 'ERR 42501%',
  'R5 the table: row level security on, no policy, the owner''s alone; an Owner''s login and an affiliate are refused reading it (42501)')
  from pg_class c where c.oid = 'public.affiliate_leaderboard_hidden'::regclass;
select pg_temp.check(p.prosecdef and pg_get_userbyid(p.proowner) = 'postgres' and p.proconfig = array['search_path=public, pg_temp']
                     and md5(pg_get_functiondef(p.oid)) = x.m,
  'R6 ' || x.f || ': owner postgres, SECURITY DEFINER, search_path public, pg_temp, 550''s md5 ' || md5(pg_get_functiondef(p.oid)))
  from (values ('affiliate_leaderboard_short_name(text,text,text)', '69ad1c336ec83a8f984abb0a31e9ec8f'),
               ('affiliate_leaderboard_months()', '597859f241204496fb751101e28d4c13'),
               ('affiliate_leaderboard_friend_facts()', 'fed3efc944d1b013188e21f97ec6e47a'),
               ('affiliate_leaderboard_rows(text,uuid)', 'c6de9492dce9b68f532e95cbcd06f143'),
               ('affiliate_portal_leaderboard(text)', '26d56b39f94ad1a79fc29514b88725ab'),
               ('affiliate_leaderboard_staff(text)', 'df195045f17858ab820861e58453d809'),
               ('set_affiliate_leaderboard_hidden(uuid,boolean,text)', 'e37df87e6532d2e11f11d259abe66fdc')) x(f, m)
  left join pg_proc p on p.oid = to_regprocedure('public.' || x.f);
select pg_temp.check((select md5(pg_get_functiondef('public.referral_campaign_friends(uuid)'::regprocedure))) = '8fdc95439ec3af98fff345dcba60a447'
                     and (select md5(pg_get_functiondef('public.affiliate_portal_earnings()'::regprocedure))) = '2e56967b6540bdf17ecf9079ce60854a',
  'R7 the promotion''s counting and the Earnings page are unchanged');
\if :by_us
select pg_temp.check(pg_temp.fp() = '505aef62595aeb61933825792e3a6209/1488', 'R8 the function fingerprint after 550: ' || pg_temp.fp());

-- ═════ U the undo, and X ═════
savepoint u0;
create or replace function public.affiliate_leaderboard_months() returns text[] language sql stable security definer
  set search_path = public, pg_temp as $f$ select array['2026-12'] $f$;
\set ON_ERROR_STOP off
\ir ../undo-550.sql
\set ON_ERROR_STOP on
rollback to savepoint u0;
select pg_temp.check(:'LAST_ERROR_MESSAGE' like 'undo 550: public.affiliate_leaderboard_months() is not 550''s%',
  'U0 the undo refuses when a function is not 550''s: ' || :'LAST_ERROR_MESSAGE');
savepoint u1;
\ir ../undo-550.sql
select pg_temp.check(to_regprocedure('public.affiliate_portal_leaderboard(text)') is null
                     and to_regclass('public.affiliate_leaderboard_hidden') is null
                     and not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like '%leaderboard%')
                     and pg_temp.fp() = (select f from fp0),
  'U1 the undo drops the functions and the table, and the fingerprint is as before 550: ' || pg_temp.fp());
savepoint u2;
\set ON_ERROR_STOP off
\ir ../undo-550.sql
\set ON_ERROR_STOP on
rollback to savepoint u2;
select pg_temp.check(:'LAST_ERROR_MESSAGE' like 'undo 550: 550 is not in on this database%', 'U2 a second undo refuses: ' || :'LAST_ERROR_MESSAGE');
\ir ../../../supabase/550_affiliate_leaderboard.sql
select pg_temp.check(pg_temp.fp() = '505aef62595aeb61933825792e3a6209/1488'
                     and (select count(*) from public.affiliate_leaderboard_hidden) = 0,
  'U3 550 after the undo makes the same again (an empty table)');
rollback to savepoint u1;
savepoint x1;
\set ON_ERROR_STOP off
\ir ../../../supabase/550_affiliate_leaderboard.sql
\set ON_ERROR_STOP on
rollback to savepoint x1;
select pg_temp.check(:'LAST_ERROR_MESSAGE' like '550 is already in on this database%', 'X1 550 a second time refuses: ' || :'LAST_ERROR_MESSAGE');
\else
\echo NOTE  B0, B1, R8, U and X are skipped (550 was not installed by this file)
\endif

do $$ declare v_failed bigint; v_rows bigint; begin
  select case when is_called then last_value else 0 end into v_failed from pg_temp.failed_n_seq;
  select count(*) into v_rows from failed;
  if v_failed > 0 then raise exception '% check(s) failed. Still recorded: %. %', v_failed, coalesce((select string_agg(msg, E'\n' order by n) from failed), '(none)'), case when v_failed > v_rows then format('%s failure(s) were undone by a rollback to savepoint; see the FAIL lines printed above.', v_failed - v_rows) else '' end; end if;
  raise notice 'All 550 checks passed.';
end $$;
rollback;
