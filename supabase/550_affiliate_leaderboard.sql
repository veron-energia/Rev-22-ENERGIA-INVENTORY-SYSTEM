-- 550_affiliate_leaderboard.sql
--
-- AFFILIATE LEADERBOARDS: COMMISSION AND FRIENDS INVITED, EACH FOR A CALENDAR MONTH AND FOR ALL
-- TIME, IN THE AFFILIATE PORTAL AND FOR OWNERS AND MANAGERS
--
--   The Owner's decisions, 2 Dec 2026 (final). The function fingerprint pinned below is
--   production's after 548 (96989a5a4588db9a5b1e17d7d828c61f/1481, head 20261128042922, read with
--   plan-backup/affiliate_rules_489/e2e493/fingerprint.sql). If production differs when this is
--   applied, it refuses and changes nothing.
--   (The number 550 is this file's name and its errors' prefix; if it changes at commit, change it
--   here, in the 550 comments inside the functions (and so their md5s, also in
--   scripts/affiliate-leaderboard/undo-550.sql and in the suite), and in the suite's name.)
--
-- THE RULES (the Owner, 2 Dec 2026)
--
--   1. Four boards: Commission and Friends invited (Tier 1), each Monthly (a calendar month in
--      Singapore time) and Lifetime.
--   2. Commission = Tier 1 + Tier 2 commission earned, exactly as the portal's Earnings page
--      (affiliate_portal_earnings): public.commission_reporting_rows() with status earned or paid,
--      summed. Lifetime = its summary 'lifetime'; a month = its by_month 'total', the month being
--      to_char(date_trunc('month', coalesce(invoice_paid_date, created_at::date)), 'YYYY-MM') (the
--      same expression, so the same session time zone as the Earnings page; UTC on production).
--   3. Friends = the monthly referral promotion's counting (public.referral_campaign_friends, not
--      changed): a Tier 1 friend counts once, in the calendar month of their first visit for the
--      promotion, when the referral was recorded by that month's last day, they were not a past
--      customer (money taken on an invoice) before its first day, a phone-shared sign-up only once
--      staff checked it (not pending), never one found to be the same person, the referrer not
--      deleted. Lifetime = every month's count added up (each friend at most once). Proved equal,
--      friend by friend, to referral_campaign_friends for every promotion of exactly one calendar
--      month: in the suite on made-up rows, and on production read-only on 2 Dec 2026 (all 15
--      promotions, 2026-10 .. 2027-12: 42 and 63 friends in October and November, none differing).
--   4. Minimums, each board its own: the monthly Commission board ranks only S$300 or more that
--      month, the monthly Friends board only 3 friends or more; a lifetime board anyone above 0.
--   5. Ranked only: customer_affiliates.status 'active' and not deleted, its customer not deleted;
--      a portal login (affiliate_accounts.customer_id) with status 'claimed' (a 'disabled' login
--      counts as none) whose email_verified_at is set; not hidden by an Owner or Manager.
--   6. Privacy: other affiliates appear only by a short name (the first word of first_name, else
--      of full_name; a space; the first letter of last_name, else of full_name's second word, in
--      capitals, and a full stop; just the first word with no such letter; 'Affiliate' with no
--      word); money only on the viewer's own row; friends counts for everyone. On production on
--      2 Dec 2026 no active affiliate's short name equals their full name (0 of 125).
--   7. Competition ranking by the figure, highest first (1, 2, 2, 4); ties shown by short name,
--      then by a key the page never sees (the customer id). Top = ranks 1 to 10, every tie at 10
--      included.
--   8. An Owner or Manager hides or shows an affiliate on every board, with a reason if they wish;
--      each change is in the audit log (write_audit_ex).
--
-- WHAT THIS DOES
--
--   * public.affiliate_leaderboard_hidden, new: customer_id (primary key, a customer; the row goes
--     with a customer deleted for good), hidden_at, hidden_by (a profile, or null), reason (1 to
--     500 characters, or null). Row level security on, no policy, every privilege revoked from
--     public, anon, authenticated and service_role: only the owner (and so these functions)
--     reads or writes it.
--   * public.affiliate_portal_leaderboard(p_month text default null) returns jsonb, for the portal
--     (authenticated and the service role; never anon or PUBLIC). Refuses 'Not an affiliate
--     account' as the other portal functions do; p_month 'YYYY-MM', null = the current month in
--     Singapore (sg_today), one of "months" or 22023. Answers
--       {"month", "months": [12, newest first, the current month first], "minimum": {"commission":
--        300, "friends": 3}, "viewer": {"can_view", "verified", "short_name"}, "boards": {
--        "commission_month", "commission_lifetime", "friends_month", "friends_lifetime"}}
--     each board {"ranked", "top": [{"rank", "name", "value", "me"}], "me": {"rank", "value",
--     "status": ranked | below_minimum | none | hidden | inactive, "needed"}}. can_view = the
--     login's link to its record is proven (508) and its email verified; otherwise boards is {}
--     and nobody's row is read. In "top" the commission value is null except on the viewer's own
--     row. No customer id, full name, phone or email of anyone is in the answer.
--   * public.affiliate_leaderboard_staff(p_month text default null) returns jsonb, Owners and
--     Managers (require_active_staff, 42501 for everyone else): every affiliate not deleted, by
--     full name, with customer_id, full_name, short_name, has_login, verified, active, hidden,
--     hidden_reason, the four figures and the four ranks (null when not ranked).
--   * public.set_affiliate_leaderboard_hidden(p_customer_id uuid, p_hidden boolean, p_reason text
--     default null) returns jsonb {"customer_id", "hidden"}, Owners and Managers (42501): refuses
--     an unknown or deleted affiliate (P0002) and a missing argument or a reason over 500
--     characters (22023); one audit entry per real change (leaderboard_hidden,
--     leaderboard_hidden_reason_changed, leaderboard_shown; table affiliate_leaderboard_hidden,
--     module customer_affiliates); asking for what is already so writes nothing.
--   * Internal (the service role and the owner only): affiliate_leaderboard_short_name(text,text,
--     text), affiliate_leaderboard_months(), affiliate_leaderboard_friend_facts() (each Tier 1
--     friend's referrer, referred_on, first visit, earliest money-taken invoice date, check state
--     and the month they count in: the one place rule 3 is written for the boards) and
--     affiliate_leaderboard_rows(text,uuid) (the four figures and ranks for every affiliate).
--   * Every new function: plpgsql or sql, SECURITY DEFINER, owner postgres, search_path public,
--     pg_temp (546's rule).
--
-- WHAT THIS LEAVES ALONE
--
--   * referral_campaign_friends, the promotion's rewards, affiliate_portal_earnings,
--     commission_reporting_rows, customer_centre_visit_days and every other function: read only.
--   * Every existing table; no data changes.
--
-- GO-LIVE: after 548 (it refuses before it). The pages ship after it or with it: before this is in
--   they get PostgREST's "function not found" (PGRST202).
--
-- UNDO: scripts/affiliate-leaderboard/undo-550.sql (it refuses unless every function and the table
--   are exactly 550's): drops the functions, then the table with every hide recorded in it (the
--   audit entries stay). Run it BEFORE any older UNDO.
--
-- NO SELF-TEST INSIDE; the suite is scripts/affiliate-leaderboard/tests/leaderboard-550.sql.
--
-- BEFORE -> AFTER
--   function fingerprint (plan-backup/affiliate_rules_489/e2e493/fingerprint.sql)
--     96989a5a4588db9a5b1e17d7d828c61f/1481 -> 505aef62595aeb61933825792e3a6209/1488
-- NEW (AFTER, md5 of pg_get_functiondef):
--   affiliate_leaderboard_short_name(text,text,text)           69ad1c336ec83a8f984abb0a31e9ec8f
--   affiliate_leaderboard_months()                             597859f241204496fb751101e28d4c13
--   affiliate_leaderboard_friend_facts()                       fed3efc944d1b013188e21f97ec6e47a
--   affiliate_leaderboard_rows(text,uuid)                      c6de9492dce9b68f532e95cbcd06f143
--   affiliate_portal_leaderboard(text)                         26d56b39f94ad1a79fc29514b88725ab
--   affiliate_leaderboard_staff(text)                          df195045f17858ab820861e58453d809
--   set_affiliate_leaderboard_hidden(uuid,boolean,text)        e37df87e6532d2e11f11d259abe66fdc
--   table affiliate_leaderboard_hidden: its columns, constraints, indexes and grants as below
-- RELIED ON, NOT CHANGED (production after 548; also inside the fingerprint):
--   affiliate_portal_record_id()                                           c4c77d77c56f331a1f76bc1b0ac2f55a
--   current_affiliate_customer_id()                                        8052fa2577fb66a8b8a2107d6bb28543
--   affiliate_login_link_proof(uuid,uuid)                                  99106be1c895e24c850f0dab118593ac
--   commission_reporting_rows()                                            6b45fcaf05147f7d2fb125475fb5f91e
--   affiliate_portal_earnings()                                            2e56967b6540bdf17ecf9079ce60854a
--   customer_centre_visit_days()                                           072c5d13b08f3ae38e807d78b7ded237
--   referral_campaign_friends(uuid)                                        8fdc95439ec3af98fff345dcba60a447
--   sg_today()                                                             1c1289f18e24d8370e9a6364c9c06fca
--   require_active_staff(text[])                                           93662edd89c9fe60216a7756e1f1e8e9
--   write_audit_ex(text,uuid,text,jsonb,jsonb,text,text,uuid,text,text)    6f3e0aa6b4b117c160d8c4e488bb29ed
--
-- One transaction with its history row, by the usual wrapper; nothing else is written.

do $mig$
declare
  -- The function fingerprint (every public function's pg_get_functiondef, as fingerprint.sql reads
  -- it): production's after 548, and after this.
  c_fp_before constant text := '96989a5a4588db9a5b1e17d7d828c61f/1481';
  c_fp_after constant text := '505aef62595aeb61933825792e3a6209/1488';
  -- Relied on (inside the fingerprint too; checked by name so a refusal says which).
  c_relied constant text[] := array[
    'affiliate_portal_record_id()',
    'current_affiliate_customer_id()',
    'affiliate_login_link_proof(uuid,uuid)',
    'commission_reporting_rows()',
    'affiliate_portal_earnings()',
    'customer_centre_visit_days()',
    'referral_campaign_friends(uuid)',
    'sg_today()',
    'require_active_staff(text[])',
    'write_audit_ex(text,uuid,text,jsonb,jsonb,text,text,uuid,text,text)'];
  c_relied_md5 constant text[] := array[
    'c4c77d77c56f331a1f76bc1b0ac2f55a',
    '8052fa2577fb66a8b8a2107d6bb28543',
    '99106be1c895e24c850f0dab118593ac',
    '6b45fcaf05147f7d2fb125475fb5f91e',
    '2e56967b6540bdf17ecf9079ce60854a',
    '072c5d13b08f3ae38e807d78b7ded237',
    '8fdc95439ec3af98fff345dcba60a447',
    '1c1289f18e24d8370e9a6364c9c06fca',
    '93662edd89c9fe60216a7756e1f1e8e9',
    '6f3e0aa6b4b117c160d8c4e488bb29ed'];
  -- The columns each table read must have, as 'name type', separated by |.
  c_need constant text[][] := array[
    ['customers', 'id uuid|full_name text|first_name text|last_name text|referred_by uuid|referred_at timestamp with time zone|created_at timestamp with time zone|deleted_at timestamp with time zone'],
    ['customer_affiliates', 'customer_id uuid|status text|deleted_at timestamp with time zone'],
    ['affiliate_accounts', 'auth_user_id uuid|customer_id uuid|status text|email_verified_at timestamp with time zone'],
    ['commissions', 'referrer_customer_id uuid|status commission_status|commission_amount numeric(12,2)|invoice_paid_date date|created_at timestamp with time zone'],
    ['invoices', 'customer_id uuid|status invoice_status|business_date date|created_at timestamp with time zone|deleted_at timestamp with time zone'],
    ['referral_signup_checks', 'customer_id uuid|status text'],
    ['health_surveys', 'id uuid|reviewed_at timestamp with time zone|acidity_result text|remarks_condition text|remarks_recommendation text|health_goals text'],
    ['consultant_notes', 'survey_id uuid|acidity_result text|health_goals text|remarks_condition text|remarks_recommendation text|attachments jsonb'],
    ['health_survey_attachments', 'survey_id uuid'],
    ['profiles', 'id uuid']];
  -- The new functions, in the order they are made, their AFTER md5s, grants and expected grants.
  c_sigs constant text[] := array[
    'affiliate_leaderboard_short_name(text,text,text)',
    'affiliate_leaderboard_months()',
    'affiliate_leaderboard_friend_facts()',
    'affiliate_leaderboard_rows(text,uuid)',
    'affiliate_portal_leaderboard(text)',
    'affiliate_leaderboard_staff(text)',
    'set_affiliate_leaderboard_hidden(uuid,boolean,text)'];
  c_md5s constant text[] := array[
    '69ad1c336ec83a8f984abb0a31e9ec8f',
    '597859f241204496fb751101e28d4c13',
    'fed3efc944d1b013188e21f97ec6e47a',
    'c6de9492dce9b68f532e95cbcd06f143',
    '26d56b39f94ad1a79fc29514b88725ab',
    'df195045f17858ab820861e58453d809',
    'e37df87e6532d2e11f11d259abe66fdc'];
  c_grant constant text[] := array[
    'service_role',
    'service_role',
    'service_role',
    'service_role',
    'authenticated, service_role',
    'authenticated, service_role',
    'authenticated, service_role'];
  c_acl constant text[] := array[
    'postgres=X/postgres,service_role=X/postgres',
    'postgres=X/postgres,service_role=X/postgres',
    'postgres=X/postgres,service_role=X/postgres',
    'postgres=X/postgres,service_role=X/postgres',
    'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
    'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
    'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres'];
  c_names constant text[] := array[
    'affiliate_leaderboard_friend_facts',
    'affiliate_leaderboard_months',
    'affiliate_leaderboard_rows',
    'affiliate_leaderboard_short_name',
    'affiliate_leaderboard_staff',
    'affiliate_portal_leaderboard',
    'set_affiliate_leaderboard_hidden'];
  c_defs constant text[] := array[
$d1$CREATE OR REPLACE FUNCTION public.affiliate_leaderboard_short_name(p_first_name text, p_last_name text, p_full_name text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 550 (the Owner, 2 Dec 2026, rule 6): how the leaderboards name an affiliate to other
  -- affiliates. The first word of the first name (else of the full name), a space, the first
  -- letter of the last name (else of the full name's second word) in capitals and a full stop;
  -- just the first word when there is no such letter; 'Affiliate' when there is no word at all.
  select case
           when w.first_word is null then 'Affiliate'
           when w.initial is null then w.first_word
           else w.first_word || ' ' || upper(w.initial) || '.'
         end
    from (select coalesce(substring(p_first_name from '^[[:space:]]*([^[:space:]]+)'),
                          substring(p_full_name from '^[[:space:]]*([^[:space:]]+)')) as first_word,
                 left(coalesce(substring(p_last_name from '^[[:space:]]*([^[:space:]]+)'),
                               substring(p_full_name from '^[[:space:]]*[^[:space:]]+[[:space:]]+([^[:space:]]+)')), 1) as initial) w
$function$
$d1$,
$d2$CREATE OR REPLACE FUNCTION public.affiliate_leaderboard_months()
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 550: the months a leaderboard can show: the current calendar month in Singapore and the 11
  -- before it, newest first, as 'YYYY-MM'.
  select array_agg(to_char(date_trunc('month', public.sg_today()::timestamp) - make_interval(months => i), 'YYYY-MM') order by i)
    from generate_series(0, 11) i
$function$
$d2$,
$d3$CREATE OR REPLACE FUNCTION public.affiliate_leaderboard_friend_facts()
 RETURNS TABLE(friend_customer_id uuid, referrer_customer_id uuid, referred_on date, first_visit_on date, first_paid_on date, check_status text, counted_month text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 550 (the Owner, 2 Dec 2026, rule 3): every Tier 1 friend, with the facts the monthly referral
  -- promotion counts them by (public.referral_campaign_friends, 404/425/534, which this does not
  -- change), and the one calendar month (Singapore) in which they count for the leaderboards, or
  -- null. A friend is a customer, not deleted, whose referred_by is a customer not deleted, and
  -- not found by staff to be the same person (referral_signup_checks 'same_person').
  --   referred_on     the Singapore date of referred_at, else of created_at (as the promotion);
  --   first_visit_on  the first visit for the promotion: the earliest of the friend's visits
  --                   (customer_centre_visit_days) that an Owner or Manager wrote on (534's test,
  --                   copied word for word), a centre-link visit dated the day the form was sent;
  --   first_paid_on   the earliest business date (else Singapore created date) of an invoice of
  --                   theirs, not deleted, with money taken (paid or partially_paid);
  --   check_status    the shared-phone sign-up check (425): null, 'pending' or 'different_person'.
  -- counted_month: the month of first_visit_on, when the referral was recorded by that month's last
  -- day, they were not a past customer before its first day (first_paid_on is not earlier) and the
  -- check is not pending. This is the promotion's rule for a promotion of exactly that calendar
  -- month; each friend counts in one month at most.
  with v as (
    select d.customer_id,
           min(case when d.visit_kind = 'centre_link' then d.sent_on else d.visit_on end) as first_visit_on
      from public.customer_centre_visit_days() d
     where exists (select 1 from public.health_surveys hs
                    where hs.id = d.survey_id and hs.reviewed_at is not null
                      and coalesce(nullif(btrim(hs.acidity_result), ''), nullif(btrim(hs.remarks_condition), ''),
                                   nullif(btrim(hs.remarks_recommendation), ''), nullif(btrim(hs.health_goals), ''))
                          is not null)
        or exists (select 1 from public.consultant_notes n
                    where n.survey_id = d.survey_id
                      and (coalesce(nullif(btrim(n.acidity_result), ''), nullif(btrim(n.health_goals), ''),
                                    nullif(btrim(n.remarks_condition), ''), nullif(btrim(n.remarks_recommendation), ''))
                             is not null
                           or (jsonb_typeof(n.attachments) = 'array' and jsonb_array_length(n.attachments) > 0)))
        or exists (select 1 from public.health_survey_attachments f where f.survey_id = d.survey_id)
     group by d.customer_id
  ),
  p as (
    select i.customer_id,
           min(coalesce(i.business_date, (i.created_at at time zone 'Asia/Singapore')::date)) as first_paid_on
      from public.invoices i
     where i.deleted_at is null and i.status in ('paid', 'partially_paid')
     group by i.customer_id
  ),
  f as (
    select c.id, c.referred_by,
           (coalesce(c.referred_at, c.created_at) at time zone 'Asia/Singapore')::date as referred_on,
           v.first_visit_on, p.first_paid_on, chk.status as check_status,
           date_trunc('month', v.first_visit_on::timestamp)::date as month_first
      from public.customers c
      join public.customers r on r.id = c.referred_by and r.deleted_at is null
      left join v on v.customer_id = c.id
      left join p on p.customer_id = c.id
      left join public.referral_signup_checks chk on chk.customer_id = c.id
     where c.deleted_at is null and c.referred_by is not null
       and chk.status is distinct from 'same_person'
  )
  select f.id, f.referred_by, f.referred_on, f.first_visit_on, f.first_paid_on, f.check_status,
         case when f.first_visit_on is not null
               and f.referred_on <= (f.month_first + interval '1 month')::date - 1
               and (f.first_paid_on is null or f.first_paid_on >= f.month_first)
               and f.check_status is distinct from 'pending'
              then to_char(f.month_first, 'YYYY-MM') end
    from f
$function$
$d3$,
$d4$CREATE OR REPLACE FUNCTION public.affiliate_leaderboard_rows(p_month text, p_viewer uuid DEFAULT NULL::uuid)
 RETURNS TABLE(customer_id uuid, full_name text, short_name text, affiliate boolean, has_login boolean, verified boolean, active boolean, hidden boolean, hidden_reason text, eligible boolean, commission_month numeric, commission_lifetime numeric, friends_month integer, friends_lifetime integer, rank_commission_month integer, rank_commission_lifetime integer, rank_friends_month integer, rank_friends_lifetime integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 550 (the Owner, 2 Dec 2026): the four leaderboards for the month p_month ('YYYY-MM', checked
  -- by the callers), one row per affiliate record (customer_affiliates, deleted ones too, marked
  -- affiliate = false) and for p_viewer when it has none.
  --   commission  Tier 1 + Tier 2 earned, exactly as the portal's Earnings page
  --               (affiliate_portal_earnings): commission_reporting_rows() with status earned or
  --               paid, summed; the month as its by_month 'total' (the month of the invoice's paid
  --               date, else of the row's created date); lifetime as its summary 'lifetime'.
  --   friends     Tier 1 friends counted in the month (affiliate_leaderboard_friend_facts); lifetime
  --               is every month's count added up (a friend counts in one month at most).
  --   active      the affiliate record not deleted, its status 'active', and its customer not deleted;
  --   has_login   a portal login (affiliate_accounts) whose status is 'claimed' (a 'disabled' login
  --               counts as none); verified: that login's email is verified;
  --   eligible    active, has_login, the email verified, and not hidden by an Owner or Manager
  --               (affiliate_leaderboard_hidden).
  --   ranks       competition ranking (1, 2, 2, 4) by the figure, highest first, among the eligible
  --               with commission >= 300 or friends >= 3 in the month, and > 0 for lifetime; null
  --               for everyone else.
  with a as (
    select x.customer_id, bool_or(x.affiliate) as affiliate, bool_or(x.active) as active
      from (select ca.customer_id, ca.deleted_at is null as affiliate,
                   ca.deleted_at is null and ca.status = 'active' as active
              from public.customer_affiliates ca
            union all
            select p_viewer, false, false where p_viewer is not null) x
     group by x.customer_id
  ),
  cm as (
    select r.referrer_customer_id as customer_id,
           coalesce(sum(r.commission_amount), 0) as life,
           coalesce(sum(r.commission_amount)
                      filter (where to_char(date_trunc('month', coalesce(r.invoice_paid_date, r.created_at::date)),'YYYY-MM') = p_month), 0) as mon
      from public.commission_reporting_rows() r
     where r.status in ('earned', 'paid')
     group by r.referrer_customer_id
  ),
  fr as (
    select f.referrer_customer_id as customer_id,
           count(*) filter (where f.counted_month = p_month)::integer as mon,
           count(*)::integer as life
      from public.affiliate_leaderboard_friend_facts() f
     where f.counted_month is not null
     group by f.referrer_customer_id
  ),
  b as (
    select a.customer_id, c.full_name,
           public.affiliate_leaderboard_short_name(c.first_name, c.last_name, c.full_name) as short_name,
           a.affiliate, coalesce(acc.status = 'claimed', false) as has_login,
           coalesce(acc.email_verified_at is not null, false) as verified,
           a.active and c.deleted_at is null as active, h.customer_id is not null as hidden, h.reason as hidden_reason,
           a.active and c.deleted_at is null and coalesce(acc.status = 'claimed', false)
             and acc.email_verified_at is not null and h.customer_id is null as eligible,
           coalesce(cm.mon, 0) as cmon, coalesce(cm.life, 0) as clife,
           coalesce(fr.mon, 0) as fmon, coalesce(fr.life, 0) as flife
      from a
      join public.customers c on c.id = a.customer_id
      left join public.affiliate_accounts acc on acc.customer_id = a.customer_id
      left join public.affiliate_leaderboard_hidden h on h.customer_id = a.customer_id
      left join cm on cm.customer_id = a.customer_id
      left join fr on fr.customer_id = a.customer_id
  ),
  q as (
    select b.*, b.eligible and b.cmon >= 300 as q_cm, b.eligible and b.clife > 0 as q_cl,
           b.eligible and b.fmon >= 3 as q_fm, b.eligible and b.flife > 0 as q_fl
      from b
  )
  select q.customer_id, q.full_name, q.short_name, q.affiliate, q.has_login, q.verified, q.active, q.hidden,
         q.hidden_reason, q.eligible, q.cmon, q.clife, q.fmon, q.flife,
         case when q.q_cm then (rank() over (partition by q.q_cm order by q.cmon desc))::integer end,
         case when q.q_cl then (rank() over (partition by q.q_cl order by q.clife desc))::integer end,
         case when q.q_fm then (rank() over (partition by q.q_fm order by q.fmon desc))::integer end,
         case when q.q_fl then (rank() over (partition by q.q_fl order by q.flife desc))::integer end
    from q
$function$
$d4$,
$d5$CREATE OR REPLACE FUNCTION public.affiliate_portal_leaderboard(p_month text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_rec uuid := public.affiliate_portal_record_id();
  v_months text[]; v_month text; v_verified boolean; v_can boolean; v_short text; v_boards jsonb;
begin
  -- 550 (the Owner, 2 Dec 2026): the affiliate portal's leaderboards. Four boards: commission
  -- (Tier 1 + Tier 2 earned, as the Earnings page) and friends invited (Tier 1, as the monthly
  -- referral promotion counts them), each for a calendar month (Singapore) and for all time.
  -- Only a login whose link to its record is proven and whose email is verified sees them; others
  -- appear only by a short name, with money on the viewer's own row alone. A month's board ranks
  -- only those with S$300 of commission or 3 friends in it; an all-time board anyone above 0.
  if v_rec is null then raise exception 'Not an affiliate account'; end if;
  v_months := public.affiliate_leaderboard_months();
  v_month := coalesce(p_month, v_months[1]);
  if not (v_month = any (v_months)) then
    raise exception 'Choose one of the last 12 months, as YYYY-MM.' using errcode = '22023'; end if;
  select coalesce(bool_or(a.email_verified_at is not null), false) into v_verified
    from public.affiliate_accounts a where a.auth_user_id = auth.uid() and a.status = 'claimed';
  v_can := v_rec <> '00000000-0000-0000-0000-000000000000'::uuid and v_verified;
  if v_rec <> '00000000-0000-0000-0000-000000000000'::uuid then
    select public.affiliate_leaderboard_short_name(c.first_name, c.last_name, c.full_name) into v_short
      from public.customers c where c.id = v_rec;
  end if;
  if v_can then
    with r as materialized (select * from public.affiliate_leaderboard_rows(v_month, v_rec)),
    b as (
      select x.board, x.money, x.monthly, x.minimum, r.customer_id, r.short_name, r.active, r.hidden,
             case x.board when 'commission_month' then r.commission_month when 'commission_lifetime' then r.commission_lifetime
                          when 'friends_month' then r.friends_month::numeric else r.friends_lifetime::numeric end as val,
             case x.board when 'commission_month' then r.rank_commission_month when 'commission_lifetime' then r.rank_commission_lifetime
                          when 'friends_month' then r.rank_friends_month else r.rank_friends_lifetime end as rnk
        from r cross join (values ('commission_month', true, true, 300::numeric), ('commission_lifetime', true, false, 0::numeric),
                                  ('friends_month', false, true, 3::numeric), ('friends_lifetime', false, false, 0::numeric))
                          x(board, money, monthly, minimum)
    ),
    m as (
      select b.board, b.monthly, b.minimum, b.val, b.rnk,
             case when not b.active then 'inactive' when b.hidden then 'hidden' when b.rnk is not null then 'ranked'
                  when b.val <= 0 then 'none' when b.monthly and b.val < b.minimum then 'below_minimum' else 'none' end as status
        from b where b.customer_id = v_rec
    )
    select jsonb_object_agg(g.board, g.obj) into v_boards from (
      select b.board, jsonb_build_object(
               'ranked', count(*) filter (where b.rnk is not null),
               'top', coalesce(jsonb_agg(jsonb_build_object(
                          'rank', b.rnk, 'name', b.short_name,
                          'value', case when not b.money or b.customer_id = v_rec then b.val end,
                          'me', b.customer_id = v_rec) order by b.rnk, b.short_name, b.customer_id)
                        filter (where b.rnk <= 10), '[]'::jsonb),
               'me', (select jsonb_build_object('rank', case when m.status = 'ranked' then m.rnk end, 'value', m.val,
                                                'status', m.status,
                                                'needed', case when m.status = 'below_minimum' then m.minimum - m.val end)
                        from m where m.board = b.board)) as obj
        from b group by b.board) g;
  end if;
  return jsonb_build_object(
    'month', v_month, 'months', to_jsonb(v_months),
    'minimum', jsonb_build_object('commission', 300, 'friends', 3),
    'viewer', jsonb_build_object('can_view', v_can, 'verified', v_verified, 'short_name', v_short),
    'boards', coalesce(v_boards, '{}'::jsonb));
end
$function$
$d5$,
$d6$CREATE OR REPLACE FUNCTION public.affiliate_leaderboard_staff(p_month text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_months text[]; v_month text; v_list jsonb;
begin
  -- 550 (the Owner, 2 Dec 2026): the leaderboards as an Owner or Manager sees them: every affiliate
  -- not deleted, by full name, with whether they have a portal login and a verified email, are
  -- active and hidden (and why), their four figures and their rank on each board (null when not
  -- ranked). Everyone else: 42501.
  perform public.require_active_staff('{owner,manager}');
  v_months := public.affiliate_leaderboard_months();
  v_month := coalesce(p_month, v_months[1]);
  if not (v_month = any (v_months)) then
    raise exception 'Choose one of the last 12 months, as YYYY-MM.' using errcode = '22023'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
           'customer_id', r.customer_id, 'full_name', r.full_name, 'short_name', r.short_name,
           'has_login', r.has_login, 'verified', r.verified, 'active', r.active, 'hidden', r.hidden,
           'hidden_reason', r.hidden_reason,
           'commission_month', r.commission_month, 'commission_lifetime', r.commission_lifetime,
           'friends_month', r.friends_month, 'friends_lifetime', r.friends_lifetime,
           'rank', jsonb_build_object('commission_month', r.rank_commission_month, 'commission_lifetime', r.rank_commission_lifetime,
                                      'friends_month', r.rank_friends_month, 'friends_lifetime', r.rank_friends_lifetime))
           order by r.full_name, r.customer_id), '[]'::jsonb)
    into v_list
    from public.affiliate_leaderboard_rows(v_month, null) r
   where r.affiliate;
  return jsonb_build_object('month', v_month, 'months', to_jsonb(v_months),
                            'minimum', jsonb_build_object('commission', 300, 'friends', 3),
                            'affiliates', v_list);
end
$function$
$d6$,
$d7$CREATE OR REPLACE FUNCTION public.set_affiliate_leaderboard_hidden(p_customer_id uuid, p_hidden boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_reason text := nullif(btrim(coalesce(p_reason, '')), ''); h public.affiliate_leaderboard_hidden%rowtype;
begin
  -- 550 (the Owner, 2 Dec 2026, rule 8): an Owner or Manager hides an affiliate from every
  -- leaderboard, or shows them again, with a reason if they wish. One audit entry for each real
  -- change (hidden, shown, or the reason of a hidden affiliate changed); asking for what is already
  -- so changes nothing and writes nothing. Everyone else: 42501.
  perform public.require_active_staff('{owner,manager}');
  if p_customer_id is null or p_hidden is null then
    raise exception 'Say which affiliate, and hide or show.' using errcode = '22023'; end if;
  if char_length(v_reason) > 500 then
    raise exception 'The reason is longer than 500 characters.' using errcode = '22023'; end if;
  perform pg_advisory_xact_lock(hashtextextended('affiliate-leaderboard-hidden:' || p_customer_id::text, 0));
  if not exists (select 1 from public.customer_affiliates ca where ca.customer_id = p_customer_id and ca.deleted_at is null) then
    raise exception 'That is not an affiliate.' using errcode = 'P0002'; end if;
  select * into h from public.affiliate_leaderboard_hidden where customer_id = p_customer_id;
  if p_hidden and h.customer_id is null then
    insert into public.affiliate_leaderboard_hidden(customer_id, hidden_at, hidden_by, reason)
      values (p_customer_id, now(), auth.uid(), v_reason) returning * into h;
    perform public.write_audit_ex('affiliate_leaderboard_hidden', p_customer_id, 'leaderboard_hidden', null,
                                  to_jsonb(h), 'customer_affiliates', v_reason);
  elsif p_hidden and h.reason is distinct from v_reason then
    update public.affiliate_leaderboard_hidden set reason = v_reason where customer_id = p_customer_id;
    perform public.write_audit_ex('affiliate_leaderboard_hidden', p_customer_id, 'leaderboard_hidden_reason_changed',
                                  to_jsonb(h), to_jsonb(h) || jsonb_build_object('reason', v_reason), 'customer_affiliates', v_reason);
  elsif not p_hidden and h.customer_id is not null then
    delete from public.affiliate_leaderboard_hidden where customer_id = p_customer_id;
    perform public.write_audit_ex('affiliate_leaderboard_hidden', p_customer_id, 'leaderboard_shown', to_jsonb(h),
                                  null, 'customer_affiliates', v_reason);
  end if;
  return jsonb_build_object('customer_id', p_customer_id, 'hidden', p_hidden);
end
$function$
$d7$];
  -- The table as made here.
  c_cols constant text := 'customer_id uuid NO -,hidden_at timestamp with time zone NO now(),hidden_by uuid YES -,reason text YES -';
  c_con constant text := 'affiliate_leaderboard_hidden_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES customers(id) ON DELETE CASCADE,affiliate_leaderboard_hidden_hidden_by_fkey FOREIGN KEY (hidden_by) REFERENCES profiles(id) ON DELETE SET NULL,affiliate_leaderboard_hidden_pkey PRIMARY KEY (customer_id),affiliate_leaderboard_hidden_reason_check CHECK (((reason IS NULL) OR ((char_length(reason) >= 1) AND (char_length(reason) <= 500))))';
  c_idx constant text := 'CREATE UNIQUE INDEX affiliate_leaderboard_hidden_pkey ON public.affiliate_leaderboard_hidden USING btree (customer_id)';
  c_tab_acl constant text := '{postgres=arwdDxtm/postgres}';
  v_path text := current_setting('search_path');
  v_lock text := current_setting('lock_timeout');
  v_fp text; v_cols text; v_fn regprocedure; i int;
begin
  -- Definitions are read and compared with public alone on the search path.
  perform set_config('search_path', 'public', true);
  -- A busy object waits 5 seconds at most, then this refuses whole.
  perform set_config('lock_timeout', '5s', true);

  -- 1. Checks: nothing is changed before all of them pass.
  select md5(string_agg(md5(pg_get_functiondef(p.oid)), '' order by p.oid::regprocedure::text)) || '/' || count(*) into v_fp
    from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f';
  if v_fp = c_fp_after and to_regclass('public.affiliate_leaderboard_hidden') is not null
     and not exists (select 1 from generate_subscripts(c_sigs, 1) k
                      where to_regprocedure('public.' || c_sigs[k]) is null
                         or md5(pg_get_functiondef(to_regprocedure('public.' || c_sigs[k]))) <> c_md5s[k]) then
    raise exception '550 is already in on this database; nothing was changed.'; end if;
  if exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any (c_names))
     or to_regclass('public.affiliate_leaderboard_hidden') is not null then
    raise exception '550: a leaderboard function or the relation affiliate_leaderboard_hidden is already there, but 550 is not in as made. Re-read them before applying; nothing was changed.'; end if;
  if v_fp is distinct from c_fp_before then
    raise exception '550: the functions are not production''s after 548 (fingerprint %, expected %). Nothing was changed.', v_fp, c_fp_before; end if;
  for i in 1 .. cardinality(c_relied) loop
    if to_regprocedure('public.' || c_relied[i]) is null
       or md5(pg_get_functiondef(to_regprocedure('public.' || c_relied[i]))) <> c_relied_md5[i] then
      raise exception '550: public.% is missing or not the version this was tested against. Nothing was changed.', c_relied[i]; end if;
  end loop;
  for i in 1 .. array_length(c_need, 1) loop
    select string_agg(a.attname || ' ' || format_type(a.atttypid, a.atttypmod), '|' order by x.ord) into v_cols
      from unnest(string_to_array(c_need[i][2], '|')) with ordinality x(col, ord)
      join pg_attribute a on a.attrelid = to_regclass('public.' || c_need[i][1]) and a.attnum > 0 and not a.attisdropped
                         and a.attname || ' ' || format_type(a.atttypid, a.atttypmod) = x.col;
    if v_cols is distinct from c_need[i][2] then
      raise exception '550: public.% does not have the columns this reads (%). Nothing was changed.', c_need[i][1], c_need[i][2]; end if;
  end loop;
  for i in 1 .. cardinality(c_defs) loop
    if md5(c_defs[i]) <> c_md5s[i] then
      raise exception '550: the text of public.% is not the tested one (md5 %). Nothing was changed.', c_sigs[i], md5(c_defs[i]); end if;
  end loop;

  -- 2. Install: the table first (the functions read it), then the functions in order.
  create table public.affiliate_leaderboard_hidden (
    customer_id uuid primary key references public.customers(id) on delete cascade,
    hidden_at timestamptz not null default now(),
    hidden_by uuid references public.profiles(id) on delete set null,
    reason text,
    constraint affiliate_leaderboard_hidden_reason_check check (reason is null or char_length(reason) between 1 and 500));
  alter table public.affiliate_leaderboard_hidden enable row level security;
  revoke all on table public.affiliate_leaderboard_hidden from public, anon, authenticated, service_role;
  comment on table public.affiliate_leaderboard_hidden is
    '550: affiliates an Owner or Manager hid from the leaderboards (set_affiliate_leaderboard_hidden). Owner only.';
  for i in 1 .. cardinality(c_defs) loop
    execute c_defs[i];
    execute format('revoke all on function public.%s from public, anon, authenticated, service_role', c_sigs[i]);
    execute format('grant execute on function public.%s to %s', c_sigs[i], c_grant[i]);
  end loop;

  -- 3. Checks after installing.
  for i in 1 .. cardinality(c_sigs) loop
    v_fn := to_regprocedure('public.' || c_sigs[i]);
    if v_fn is null or md5(pg_get_functiondef(v_fn)) <> c_md5s[i]
       or (select coalesce(string_agg(x::text, ',' order by x::text), '') from pg_proc p, unnest(p.proacl) x where p.oid = v_fn) is distinct from c_acl[i]
       or (select p.proconfig from pg_proc p where p.oid = v_fn) is distinct from array['search_path=public, pg_temp']
       or not (select p.prosecdef from pg_proc p where p.oid = v_fn)
       or (select pg_get_userbyid(p.proowner) from pg_proc p where p.oid = v_fn) <> 'postgres' then
      raise exception '550: public.% was made other than tested (its text, grants, search path, rights or owner)', c_sigs[i]; end if;
  end loop;
  if (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any (c_names)) <> cardinality(c_sigs) then
    raise exception '550: more functions of these names than made'; end if;
  if (select string_agg(column_name || ' ' || data_type || ' ' || is_nullable || ' ' || coalesce(column_default, '-'), ',' order by ordinal_position)
        from information_schema.columns where table_schema = 'public' and table_name = 'affiliate_leaderboard_hidden') is distinct from c_cols
     or (select string_agg(conname || ' ' || pg_get_constraintdef(oid), ',' order by conname)
           from pg_constraint where conrelid = 'public.affiliate_leaderboard_hidden'::regclass) is distinct from c_con
     or (select string_agg(pg_get_indexdef(indexrelid), ',' order by pg_get_indexdef(indexrelid))
           from pg_index where indrelid = 'public.affiliate_leaderboard_hidden'::regclass) is distinct from c_idx
     or (select c.relacl::text from pg_class c where c.oid = 'public.affiliate_leaderboard_hidden'::regclass) is distinct from c_tab_acl
     or not (select c.relrowsecurity from pg_class c where c.oid = 'public.affiliate_leaderboard_hidden'::regclass)
     or exists (select 1 from pg_policy p where p.polrelid = 'public.affiliate_leaderboard_hidden'::regclass)
     or (select pg_get_userbyid(c.relowner) from pg_class c where c.oid = 'public.affiliate_leaderboard_hidden'::regclass) <> 'postgres' then
    raise exception '550: public.affiliate_leaderboard_hidden was made other than tested'; end if;
  if has_table_privilege('anon', 'public.affiliate_leaderboard_hidden', 'select,insert,update,delete,truncate,references,trigger')
     or has_table_privilege('authenticated', 'public.affiliate_leaderboard_hidden', 'select,insert,update,delete,truncate,references,trigger')
     or has_table_privilege('service_role', 'public.affiliate_leaderboard_hidden', 'select,insert,update,delete,truncate,references,trigger') then
    raise exception '550: an API role holds public.affiliate_leaderboard_hidden'; end if;
  for i in 1 .. cardinality(c_relied) loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_relied[i]))) <> c_relied_md5[i] then
      raise exception '550: public.% changed', c_relied[i]; end if;
  end loop;
  select md5(string_agg(md5(pg_get_functiondef(p.oid)), '' order by p.oid::regprocedure::text)) || '/' || count(*) into v_fp
    from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f';
  if v_fp is distinct from c_fp_after then
    raise exception '550: the function fingerprint after installing is % , not the tested %', v_fp, c_fp_after; end if;

  perform set_config('lock_timeout', v_lock, true);
  perform set_config('search_path', v_path, true);
  perform pg_notify('pgrst', 'reload schema');
end $mig$;
