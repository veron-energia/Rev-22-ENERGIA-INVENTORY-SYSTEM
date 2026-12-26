-- 571_faster_reads.sql
--
-- FASTER PAGES: THE SAME ANSWERS FROM LESS READING (the Owner, 25 Dec 2026)
--   "check the whole system and help me refactor the code so that all the processes are at its optimal performance"
--
-- WHAT WAS SLOW
--   The database keeps little in memory: what nobody asked for in a while has to be fetched again, piece by piece. And every question
--   a page of the app asks costs a trip of its own. A search of the customers read nearly the whole table, a sign-up form read it four
--   times; the affiliates' pages worked every commission out anew, once for each of its columns; the dashboard read the sales ledger up
--   to four times for one figure; an opened invoice asked thirty questions.
--
-- THE RULE: every answer stays what it was: the same rows, columns, order and totals, and the same refusals, for every login. The
--   rights, the owner and "security definer" of every function changed here stay as they were. Two orders that were left to chance are
--   settled now, by the record's id: customers of the same moment among the suggestions for a sign-up, a health form or an event's
--   guest, and customers of the same name in Unlimited Therapy. A name typed in the other letter case is found as before, except for two
--   letters the search indexes keep apart: the Greek sigma at the end of a word and the Turkish capital I with a dot (practically
--   never here).
--
-- 1. FUNCTIONS CHANGED: the text of each says where ("571"). Some are written anew (2. below), in the others a few places change (3.).
--   Customers: search_customers and customer_survey_overview answer a typed text from the search indexes and read one page's customers,
--     not all of them. The visit rule (customer_centre_visit_days, 398/404) moves, word for word, into customer_centre_visit_days_of,
--     which can be asked for some customers. customer_email_match_key says that no address gives no key ("strict": it never gave one),
--     so its index of 480 serves every question by email.
--   Affiliates: commission_reporting_rows hands a commission on as it is stored where nothing about it changes; affiliate_directory
--     looks its people up. The portal's pages, the affiliates report and the leaderboards are built on these two.
--   Sign-ups, To match and events: affiliate_signup_candidates, affiliate_signup_matches_open, health_survey_holds_list,
--     event_web_guest_extras, event_web_referral_note, event_guest_list (the stores asked once), calcom_customer_bookings (the visits of
--     the customers it shows, for Downline and My Network).
--   Dashboard: invoice_sales_ledger, dashboard_sales, dashboard_sales_by_store, dashboard_summary (the ledger is read once a call),
--     dashboard_alerts_summary (what refunded sales still hold is looked up once, not sale by sale), transfer_receipt_alerts.
--   Lists: invoice_list_page, therapy_customer_summary, customer_credit_balances, stock_history_options, stock_history_transfer.
--   Planned with the call's own values ("plan_cache_mode"): search_customers, customer_survey_overview, invoice_list_page.
-- 2. NEW, one call for what a page asks one by one: invoice_open, invoice_list_view, app_lists, dashboard_sales_view, dashboard_cards,
--   special_page, event_view, exchanges_page, report_core. They only call the functions and read the tables the page asks today, as the
--   caller ("security invoker") and without writing, so each login gets what it gets today; a part that is refused is refused on its
--   own. Signed-in people only. The app works without them, as before.
-- 3. THE CUSTOMER BOX (customer_picker), in a block of its own at the end: 571 is complete without it.
-- 4. INDEXES: small ones, at the end of the file. From the moment it holds their five tables to the end of the transaction (well under a
--   second on the tested copy) nobody can save to customers, audit_logs, event_web_requests, stock_movements or approval_requests;
--   reading goes on. It takes the five at once or none, so that it never waits for a save that waits for it.
-- 5. customers is tidied by the server itself after a few dozen changes, no longer only after a share of the whole table: until it is,
--   every search reads the waiting list of new entries of each search index from end to end.
--
-- LEFT ALONE: every save (invoices, payments, refunds, corrections, stock), every row rule; no table, column or row changes.
-- APP: works with this and without it; this goes first.
-- GO-LIVE: in ONE transaction (it refuses otherwise). It refuses, changing nothing, if a part of it is in already, or if one of the
--   functions or its rights is not production's with 570 in. If it says that people are saving just now, nothing was changed: run it again.
-- UNDO: scripts/speed/undo-571.sql, at any time; if it says that people are reading or saving just now, nothing was changed: run it again.
-- TESTS: scripts/speed/tests/faster-reads-571.sql (old and new side by side, every kind of login),
--   scripts/speed/tests/combined-reads-571.mjs (the nine and the customer box against the page's own reads, through PostgREST);
--   scripts/speed/tests/going-in-571.mjs (571 and its undo go in while others pay, sign up and read: nobody is refused);
--   scripts/speed/tests/rows-571.sql makes the seldom rows the first two need.
set local lock_timeout = '5s';
do $m571$
declare
  c_fn constant text[] := array[  -- 1. the functions changed: each, its rights, before (570), after
    'customer_email_match_key(text)', 'postgres=X/postgres,service_role=X/postgres',
      'be468815c9626fff1728e2cfcd484b66', 'd0b400422945fbf7d0855d2d02cbe7a1',
    'customer_centre_visit_days()', 'postgres=X/postgres,service_role=X/postgres',
      '072c5d13b08f3ae38e807d78b7ded237', 'cc9d20815c3552ac92b262d970c15935',
    'search_customers(text,text,integer,integer,text,date,date)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '3b6a141bc8926014d3f59dac7ade9474', 'c2e8f89a4bc8ee4e0e08e6d020bc693d',
    'customer_survey_overview(text,text,integer,integer)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '8c9bf41607f11e23d239c69f68e32da1', 'afe522899d2f9dfa3c252d4c8b6b9fbd',
    'commission_reporting_rows()', 'postgres=X/postgres,service_role=X/postgres',
      '6b45fcaf05147f7d2fb125475fb5f91e', 'f36f08fc61692342ac33b1706ac4fada',
    'affiliate_directory()', 'postgres=X/postgres,service_role=X/postgres',
      '7af385e7af65960a4c57dedd2add8f50', '17c4d8139825790b1a572c7eaefed132',
    'affiliate_signup_candidates(uuid,text,text,text)', 'postgres=X/postgres,service_role=X/postgres',
      'b1fb9da397bfc2293e39ee6d95d3d229', '78801914dc4c21f239819018eb0928d0',
    'affiliate_signup_matches_open()', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '0498bbfaa7c4d723ac32cbb96e2c1c00', '02696be35ae6f42b840f0dcb29a977e1',
    'health_survey_holds_list()', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '4a025762a75770f930418bf850a22cb3', 'c1b678d9fb0042887bd44855f35936d9',
    'event_web_guest_extras(uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '96e8c035abc6bd211267fa8f58cf9a36', '61cb7d09a36700d3af7e5bed9b64a397',
    'event_web_referral_note(uuid)', 'postgres=X/postgres,service_role=X/postgres',
      'f39139465ab5cbca675e7998e24252dd', '9021faec374c411b4fe6662f21cd99d5',
    'event_guest_list(uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      'c9725e5abe7e7daea3ccbe079f335641', 'b18c76dd55ef0b798a8a732fd7ec8cb6',
    'calcom_customer_bookings(uuid[],date)', 'postgres=X/postgres,service_role=X/postgres',
      'a664ca4e17030d4c4ad48a6f1adc1a3e', '939c3712cbd0c44e0f647d272cb8fc00',
    'invoice_sales_ledger()', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '85d2b994005b627c7244187ab2e339a0', '4daf6a60fda5a2c7be03d71fadc0d0d5',
    'dashboard_sales(text,date,date,uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      'e47643788cef65923dc63172aea41113', '2b56dcc8dff0086da96083a586e6456e',
    'dashboard_sales_by_store(text,date,date)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '3b18dd4f7ad27a933d55469c161ec884', '070d9bfb9b41b61b70e53710b360ca9a',
    'dashboard_summary()', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '66a5194f7d4a05803e63fe8323621ee0', '553646a1397d1701f76a90cbd76345f2',
    'dashboard_alerts_summary()', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      'ad0820d8bb29160e8289dca4dee6479f', 'd445368dee8a4de22bdac2b8dc865f72',
    'transfer_receipt_alerts()', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '9a51c9c3290d73bd3f4c6904b9dde63d', '20647d58970fbb74907e4ea543e0b41a',
    'invoice_list_page(text,text,text,date,date,uuid,text,text,integer,integer)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '85fd51284e63800d0828821929fe9385', '4e4a286cef1a615a6e70a62aa4ac9261',
    'therapy_customer_summary(text,integer,integer,boolean)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '4b847d7c6b5d79abb76ce280f442c53f', 'd3ed74b548ff7b499e645dd331cf7a09',
    'customer_credit_balances(uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '25dcbdb5432a66bdcedd4bfa413cc2c8', '2fda027759bacad1db38eb0888717a14',
    'stock_history_options(text,text,integer)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '152d825c64c76e83d2e91eaddd5df05e', '2ad64eade7f534f1a05772eb5aeab2a4',
    'stock_history_transfer(uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      'ad6c9850d00ab7a22c9fd182a59e11aa', '36cf52df8981abab5e60dad77e7856c6'];
  c_text constant text[] := array[  -- 2. the ones written anew
'customer_centre_visit_days',
$a$create or replace function public.customer_centre_visit_days()
 returns table(customer_id uuid, survey_id uuid, visit_kind text, visit_on date, submitted_at timestamp with time zone, sent_on date)
 language sql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
  -- 398: THE rule for "visited the centre" and its date (the Owner, 6 Oct 2026), for every
  -- customer. 571: it is written in customer_centre_visit_days_of, unchanged, so that a page of
  -- customers asks it for its own people only.
  select v.customer_id, v.survey_id, v.visit_kind, v.visit_on, v.submitted_at, v.sent_on
    from public.customer_centre_visit_days_of(null) v
$function$$a$,
'search_customers',
$a$create or replace function public.search_customers(p_query text default null::text, p_source text default null::text, p_limit integer default 50, p_offset integer default 0, p_visited text default null::text, p_visit_from date default null::date, p_visit_to date default null::date)
 returns table(id uuid, full_name text, first_name text, last_name text, phone text, email text, address text, notes text, is_active boolean, created_at timestamp with time zone, referred_by uuid, is_referrer boolean, date_of_birth date, gender text, gender_other text, occupation text, source_option_id uuid, source_label text, source_details text, first_visit_on date, total_count bigint)
 language plpgsql
 stable security definer
 set search_path to 'public', 'pg_temp'
 set plan_cache_mode to 'force_custom_plan'
as $function$
-- 398: the Customers page's list and its Excel exports, as 125/126 left it, plus the first visit
-- (customer_centre_visits, the Owner's rule of 6 Oct 2026): p_visited 'visited' or 'not_visited'
-- (anything else: all), p_visit_from / p_visit_to on the first visit date, both ends included (a
-- date leaves out those who never visited). Rows only for a staff login, as the customers table's
-- own read policy.
-- 571 (the Owner, 25 Dec 2026: faster pages): the same rows, order and total, in three steps: who
-- matches, the page of them, and only then the page's details. Before, one statement worked out
-- every customer's visit and carried every column through the sort, whatever the page asked for.
declare
  c_limit constant bigint := greatest(coalesce(p_limit, 50), 1);
  c_offset constant bigint := greatest(coalesce(p_offset, 0), 0);
  c_typed constant text := trim(coalesce(p_query, ''));
  c_like constant text := '%' || nullif(c_typed, '') || '%';
  c_visited constant boolean := coalesce(p_visited, '') = 'visited' or p_visit_from is not null or p_visit_to is not null;
  c_not_visited constant boolean := coalesce(p_visited, '') = 'not_visited';
  v_digits text; v_digits_like text; v_national_like text; v_id uuid; v_old_phone uuid[];
  v_source uuid; v_visitors uuid[];
  v_places tid[]; v_ids uuid[]; v_total bigint;
begin
  -- 539 (security audit of 17 Nov 2026, M13; the user, 25 Nov 2026): an Inventory Manager gets no
  -- customer list, and anyone but an Owner or a Manager at most 50 customers a call (they page on).
  perform public.customer_list_guard(p_limit);
  if public.current_user_role() is null then return; end if;

  if p_source not in ('', '__none') then v_source := p_source::uuid; end if;
  if c_visited and c_not_visited then return; end if;     -- not visited, and on a date: nobody
  if c_visited or c_not_visited then
    v_visitors := array(select v.customer_id from public.customer_centre_visits() v
                         where (p_visit_from is null or v.first_visit_on >= p_visit_from)
                           and (p_visit_to is null or v.first_visit_on <= p_visit_to));
  end if;

  if c_like is null and coalesce(p_source, '') = '' and v_visitors is null then
    select count(*) into v_total from public.customers c where c.deleted_at is null;
    select array_agg(p.place), array_agg(p.id) into v_places, v_ids
      from (select c.ctid as place, c.id from public.customers c where c.deleted_at is null
             order by c.created_at desc, c.id desc limit c_limit offset c_offset) p;
  else
    if c_like is not null then
      -- 418: a phone typed with spaces, dashes or "+65" (CUSTOMERS-11). Phones are stored as
      -- +<digits>, so a search made only of phone characters, with 4 digits or more, also matches on
      -- its digits. "+65" and 8 digits also matches the 8 digits alone (a number stored without its
      -- country code).
      if c_typed ~ '^[0-9+().[:space:]-]+$' then
        v_digits := regexp_replace(c_typed, '[^0-9]', '', 'g');
        if length(v_digits) >= 4 then
          v_digits_like := '%' || v_digits || '%';
          if v_digits ~ '^65[0-9]{8}$' then v_national_like := '%' || substr(v_digits, 3) || '%'; end if;
        end if;
      end if;
      -- 418: a customer's record id finds them (the phone review list names customers with no
      -- customer number by their id).
      if c_typed ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then v_id := c_typed::uuid; end if;
      v_old_phone := array(select h.customer_id from public.customer_phone_history h
                            where h.phone ilike c_like
                               or regexp_replace(h.phone, '[^0-9]', '', 'g') like v_digits_like
                               or regexp_replace(h.phone, '[^0-9]', '', 'g') like v_national_like);
    end if;
    -- Each condition is planned with its value, so one that is not asked for costs nothing and a
    -- typed text is looked up in the search indexes of the four columns.
    with m as materialized (
      select c.ctid as place, c.id, c.created_at
        from public.customers c
       where c.deleted_at is null
         and (coalesce(p_source, '') <> '__none' or c.source_option_id is null)
         and (v_source is null or c.source_option_id = v_source)
         and (c_like is null
              or c.full_name ilike c_like or c.phone ilike c_like or c.email ilike c_like or c.notes ilike c_like
              or c.phone like v_digits_like or c.phone like v_national_like
              or c.id = v_id or c.id = any (v_old_phone))
         and (not c_visited or c.id = any (v_visitors))
         and (not c_not_visited or c.id <> all (v_visitors)))
    select array_agg(p.place), array_agg(p.id), (select count(*) from m) into v_places, v_ids, v_total
      from (select m.place, m.id from m order by m.created_at desc, m.id desc limit c_limit offset c_offset) p;
  end if;

  -- 409: most customers share an import timestamp, so the id settles the order: every page and
  -- every export is then one slice of one list.
  return query
    select c.id, c.full_name, c.first_name, c.last_name, c.phone, c.email, c.address, c.notes,
           c.is_active, c.created_at, c.referred_by,
           -- 418: "Is Referrer": has referred someone (a customer not deleted) or is an affiliate.
           -- The stored flag was set on every save from the Customers page, so it said nothing.
           (exists (select 1 from public.customers d where d.referred_by = c.id and d.deleted_at is null)
            or exists (select 1 from public.customer_affiliates a
                        where a.customer_id = c.id and a.deleted_at is null)),
           c.date_of_birth, c.gender::text, c.gender_other, c.occupation,
           c.source_option_id, c.source_label, c.source_details,
           f.first_visit_on, v_total
      from unnest(v_places) with ordinality p(place, n)
      join public.customers c on c.ctid = p.place     -- found above, in this same reading of the table
      left join (select v.customer_id, min(v.visit_on) as first_visit_on
                   from public.customer_centre_visit_days_of(case when cardinality(v_ids) <= 200 then v_ids end) v
                  group by v.customer_id) f on f.customer_id = c.id
     order by p.n;
end
$function$$a$,
'customer_survey_overview',
$a$create or replace function public.customer_survey_overview(p_query text default null::text, p_filter text default 'all'::text, p_limit integer default 50, p_offset integer default 0)
 returns table(customer_id uuid, full_name text, phone text, email text, survey_id uuid, survey_no text, source text, remarks_condition text, remarks_recommendation text, submitted_at timestamp with time zone, reviewed_at timestamp with time zone, remark_count bigint, last_remark_at timestamp with time zone, total_count bigint)
 language plpgsql
 stable security definer
 set search_path to 'public', 'pg_temp'
 set plan_cache_mode to 'force_custom_plan'
as $function$
-- Every customer with the one survey they have (uq_health_survey_customer) and their remarks: those with a survey first, the newest
-- remark or form on top, then the others by name (409: names repeat, so the customer settles the order).
-- 571 (the Owner, 25 Dec 2026: faster pages): the same rows, order and total. With nothing typed the page is read in that order and only
-- as far as it goes: from the surveys and remarks, then from the names; before, every customer was read and sorted for each page. A
-- typed text is looked up in the search indexes, as in search_customers.
declare
  c_limit constant bigint := least(greatest(coalesce(p_limit,50),1), 200);  -- 406: at most 200 a page
  c_offset constant bigint := greatest(coalesce(p_offset, 0), 0);
  c_filter constant text := coalesce(p_filter, 'all');
  c_typed constant text := trim(coalesce(p_query, ''));
  c_like constant text := '%' || nullif(c_typed, '') || '%';
  v_digits text; v_digits_like text; v_national_like text;
  v_places tid[]; v_total bigint; v_first bigint; v_surveyed bigint; v_known uuid[];
begin
  perform public.require_active_staff('{owner,admin,manager,staff}');  -- 406: active staff only; 419: not Inventory Managers (health data)
  -- 539 (security audit of 17 Nov 2026, M13): at most 50 a call but for an Owner or a Manager
  -- (who keep 200, above).
  perform public.customer_list_guard(p_limit);

  if c_like is not null then
    -- 418: a phone typed with spaces, dashes or "+65" matches on its digits, as in search_customers (CUSTOMERS-11).
    if c_typed ~ '^[0-9+().[:space:]-]+$' then
      v_digits := regexp_replace(c_typed, '[^0-9]', '', 'g');
      if length(v_digits) >= 4 then
        v_digits_like := '%' || v_digits || '%';
        if v_digits ~ '^65[0-9]{8}$' then v_national_like := '%' || substr(v_digits, 3) || '%'; end if;
      end if;
    end if;
    with m as (
      select c.ctid as place, c.id, c.full_name, hs.id as survey_id, coalesce(r.last_at, hs.submitted_at) as at, r.customer_id is not null as remarked
        from public.customers c
        left join public.health_surveys hs on hs.customer_id = c.id
        left join (select x.customer_id, max(x.created_at) as last_at from public.customer_remarks x group by x.customer_id) r on r.customer_id = c.id
       where c.deleted_at is null
         and (c.full_name ilike c_like or c.phone ilike c_like or c.email ilike c_like
              or c.phone like v_digits_like or c.phone like v_national_like
              or c.id = any (array(select s.customer_id from public.health_surveys s where s.survey_no ilike c_like)))
       offset 0),
    f as materialized (
      select m.* from m
       where case c_filter when 'with_survey' then m.survey_id is not null when 'no_survey' then m.survey_id is null
                           when 'with_remarks' then m.remarked else true end)
    select array_agg(p.place), (select count(*) from f) into v_places, v_total
      from (select f.place from f order by (f.survey_id is null), f.at desc nulls last, f.full_name, f.id limit c_limit offset c_offset) p;
  else
    -- those with a survey or a remark, newest first
    select array_agg(p.place) into v_places
      from (select c.ctid as place
              from (select coalesce(s.customer_id, r.customer_id) as customer_id, s.customer_id is null as no_survey, coalesce(r.last_at, s.submitted_at) as at
                      from (select h.customer_id, h.submitted_at from public.health_surveys h where h.customer_id is not null) s
                      full join (select x.customer_id, max(x.created_at) as last_at from public.customer_remarks x group by x.customer_id) r
                        on r.customer_id = s.customer_id
                     where case c_filter when 'with_survey' then s.customer_id is not null when 'no_survey' then s.customer_id is null
                                         when 'with_remarks' then r.customer_id is not null else true end
                     order by 2, 3 desc nulls last offset 0) k
              join public.customers c on c.id = k.customer_id and c.deleted_at is null
             order by k.no_survey, k.at desc nulls last, c.full_name, c.id limit c_limit offset c_offset) p;
    v_places := coalesce(v_places, '{}');
    if c_filter in ('with_survey', 'with_remarks') then
      select count(*) into v_total from public.customers c
       where c.deleted_at is null
         and c.id = any (case c_filter when 'with_survey' then array(select h.customer_id from public.health_surveys h where h.customer_id is not null)
                                       else array(select x.customer_id from public.customer_remarks x) end);
    else
      select count(*) into v_total from public.customers c where c.deleted_at is null;
      if c_filter = 'no_survey' or cardinality(v_places) < c_limit then
        v_known := array(select h.customer_id from public.health_surveys h where h.customer_id is not null);
        select count(*) into v_surveyed from public.customers c where c.deleted_at is null and c.id = any (v_known);
        if c_filter = 'no_survey' then v_total := v_total - v_surveyed; end if;
      end if;
      if cardinality(v_places) < c_limit then
        -- the page goes on with the others, by name
        select count(*) into v_first from public.customers c
         where c.deleted_at is null and c.id = any (array(select x.customer_id from public.customer_remarks x)) and c.id <> all (v_known);
        if c_filter <> 'no_survey' then v_first := v_first + v_surveyed; end if;
        v_known := v_known || array(select distinct x.customer_id from public.customer_remarks x);
        v_places := v_places || array(select c.ctid from public.customers c where c.deleted_at is null and c.id <> all (v_known)
                                 order by c.full_name, c.id limit c_limit - cardinality(v_places) offset greatest(c_offset - v_first, 0));
      end if;
    end if;
  end if;

  return query
    select c.id, c.full_name, c.phone, c.email, hs.id, hs.survey_no, hs.source, hs.remarks_condition, hs.remarks_recommendation,
           hs.submitted_at, hs.reviewed_at, r.n, r.last_at, v_total
      from unnest(v_places) with ordinality p(place, n)
      join public.customers c on c.ctid = p.place     -- found above, in this same reading of the table
      left join public.health_surveys hs on hs.customer_id = c.id
      cross join lateral (select count(*) as n, max(x.created_at) as last_at from public.customer_remarks x where x.customer_id = c.id) r
     order by p.n;
end
$function$$a$,
'commission_reporting_rows',
$a$create or replace function public.commission_reporting_rows()
 returns setof commissions
 language sql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
 -- 425: what was paid out of each commission is added up in one pass over
 -- the allocations, not once for each commission. The rows are as before.
 -- 571 (the Owner, 25 Dec 2026: faster pages): a commission that is reported just as it is stored
 -- (nearly all of them) comes from the table as it is; only one that is split, or whose payout is
 -- not shown, is written anew, and once, not once for each of its 19 columns. The rows are as before.
 with al as(select a.commission_id,sum(a.amount) amount from public.commission_payout_allocations a group by a.commission_id),
 parts as(select c,v.amount,v.status,
   v.amount=c.commission_amount and v.status=c.status::text and (v.status='paid' or c.payout_id is null) as_stored
  from public.commissions c left join al on al.commission_id=c.id
  cross join lateral(select coalesce(al.amount,case when c.status='paid' then c.commission_amount else 0 end) paid_amount) p
  cross join lateral(
   select p.paid_amount amount,'paid'::text status where c.status in ('paid','earned') and p.paid_amount<>0
   union all select c.commission_amount-p.paid_amount,'earned' where c.status in ('paid','earned') and c.commission_amount<>p.paid_amount
   union all select c.commission_amount,c.status::text where c.status not in ('paid','earned')) v),
 r as materialized(select case when as_stored then c else jsonb_populate_record(c,jsonb_build_object('commission_amount',amount,'status',status,
   'payout_id',case when status='paid' then (c).payout_id end)) end r from parts)
 select (r.r).* from r
$function$$a$,
'stock_history_transfer',
$a$create or replace function public.stock_history_transfer(p_id uuid)
 returns boolean
 language plpgsql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare
  r record; v_mine uuid[]; v_named boolean; v_from_mine boolean;
begin
  -- May the caller see this transfer: everyone stock_history_global() lets in; and Staff, when it goes to a store they work at, or
  -- comes from one (its lines' own places, or the request's while its lines name none). A store they work at: current_user_store_ids(),
  -- the same as stock_history_location() for them (430).
  -- 571 (the Owner, 25 Dec 2026: faster pages): the same questions, one after the other. This is asked of every transfer a page reads
  -- (the table's own read rule); as one statement, its helpers were planned again, up to four times, for each transfer.
  select q.dest_type::text as dest_kind, q.dest_id, q.source_type::text as source_kind, q.source_id
    into r from public.transfer_requests q where q.id = p_id;
  if not found then return false; end if;
  if public.stock_history_global() then return true; end if;
  v_mine := public.current_user_store_ids();
  if cardinality(v_mine) = 0 then return false; end if;
  if r.dest_kind = 'store' and r.dest_id = any (v_mine) then return true; end if;
  select count(*) > 0, coalesce(bool_or(s.source_type::text = 'store' and s.source_id = any (v_mine)), false)
    into v_named, v_from_mine
    from public.transfer_request_lines l join public.transfer_line_sources s on s.line_id = l.id
   where l.transfer_request_id = p_id;
  return v_from_mine or (not v_named and coalesce(r.source_kind = 'store' and r.source_id = any (v_mine), false));
end
$function$$a$];
  c_part constant text[] := array[  -- 3. in the others: in which one, how often it has the text, the text, what takes its place
'customer_email_match_key', '1',
$a$ IMMUTABLE PARALLEL SAFE
$a$,
$a$ IMMUTABLE PARALLEL SAFE STRICT
$a$,
'affiliate_directory', '1',
$a$  -- each worked out once for everyone, then joined. The rows are as before.
$a$,
$a$  -- each worked out once for everyone, then joined. The rows are as before.
  -- 571 (the Owner, 25 Dec 2026: faster pages): the people who can be on the
  -- list are looked up; not every customer is read and asked. The rows are as before.
$a$,
'affiliate_directory', '1',
$a$    select c.id as customer_id
    from public.customers c
    where c.deleted_at is null and (
      exists (select 1 from public.customer_affiliates a where a.customer_id = c.id and a.deleted_at is null)
      or exists (select 1 from public.customers r where r.referred_by = c.id)
      or exists (select 1 from cm where cm.referrer = c.id)
    )
$a$,
$a$    select c.id, c.full_name, c.phone
    from public.customers c
    where c.deleted_at is null and c.id = any (array(
      select a.customer_id from public.customer_affiliates a where a.deleted_at is null
      union select r.referred_by from public.customers r where r.referred_by is not null
      union select cm.referrer from cm))
$a$,
'affiliate_directory', '1',
$a$  from affs
  join public.customers c on c.id = affs.customer_id
$a$,
$a$  from affs c
$a$,
'affiliate_signup_candidates', '1',
$a$    -- A first look that costs little: every word typed is in the record's
    -- name written together, cleaned as customer_name_words cleans it. Only
    -- those are compared word for word.
    select c.id, 4, c.created_at from public.customers c, w
     where c.deleted_at is null and cardinality(w.words) > 0
       and (select bool_and(strpos(regexp_replace(regexp_replace(lower(left(coalesce(c.full_name, ''), 200)),
                                                                '\([^)]*\)', ' ', 'g'),
                                                 '[[:space:][:punct:]$+<=>^`|~]+', '', 'g'), x) > 0)
              from unnest(w.words) x)
       and public.customer_names_match(c.full_name, p_name)),
$a$,
$a$    -- A first look that costs little: every word typed is in the record's
    -- name written together, cleaned as customer_name_words cleans it. Only
    -- those are compared word for word.
    -- 571 (the Owner, 25 Dec 2026: faster pages): the first look comes first
    -- now (it came after the comparison, of every name: a second for each
    -- sign-up) and reads the names from their index. The same customers.
    select c.id, 4, c.created_at from public.customers c
     where c.deleted_at is null
       and c.full_name = any (array(
             select n.full_name from public.customers n, w
              where n.deleted_at is null and cardinality(w.words) > 0
                and (select bool_and(strpos(regexp_replace(regexp_replace(lower(left(coalesce(n.full_name, ''), 200)),
                                                                         '\([^)]*\)', ' ', 'g'),
                                                          '[[:space:][:punct:]$+<=>^`|~]+', '', 'g'), x) > 0)
                       from unnest(w.words) x)))
       and public.customer_names_match(c.full_name, p_name)),
$a$,
'affiliate_signup_matches_open', '1',
$a$    -- The customers in use with one of those inboxes, read once for the whole
    -- list (the page waits on it). The key has no index, so it is worked out
    -- only for an address that, trimmed and in lower case, or read as a Gmail
    -- address (no dots, no +tag), is one of those inboxes: the two things the
    -- key can be (customer_email_match_key as 432 wrote it; 437 pins it).
    select e.id, public.customer_email_match_key(e.email) as ek
      from public.customers e
     where cardinality(v_keys) > 0 and e.deleted_at is null and e.email is not null
       and (lower(btrim(e.email)) = any (v_keys)
            or replace(split_part(split_part(lower(btrim(e.email)), '@', 1), '+', 1), '.', '') || '@gmail.com' = any (v_keys)))
$a$,
$a$    -- The customers in use with one of those inboxes, read once for the whole
    -- list (the page waits on it). 571 (the Owner, 25 Dec 2026: faster pages):
    -- by the key's own index, which it did not have before.
    select e.id, public.customer_email_match_key(e.email) as ek
      from public.customers e
     where e.deleted_at is null and public.customer_email_match_key(e.email) = any (v_keys))
$a$,
'health_survey_holds_list', '1',
$a$  -- Every customer's email as compared, worked out once for the whole list.
  with keys as materialized (
    select x.id, public.customer_email_match_key(x.email) as k
      from public.customers x
     where x.deleted_at is null and x.email is not null)
  select$a$,
$a$  select$a$,
'health_survey_holds_list', '1',
$a$                        select keys.id from keys where keys.k = public.customer_email_match_key(h.typed_email))), '[]'::jsonb)
$a$,
$a$                        -- 571 (the Owner, 25 Dec 2026: faster pages): by the index of the email as compared,
                        -- not from a list of every customer's.
                        select x.id from public.customers x
                         where x.deleted_at is null
                           and public.customer_email_match_key(x.email) = public.customer_email_match_key(h.typed_email))), '[]'::jsonb)
$a$,
'health_survey_holds_list', '1',
$a$               order by c.created_at)
$a$,
$a$               order by c.created_at, c.id)  -- 571: two of the same moment (the July import) in a fixed order
$a$,
'event_web_guest_extras', '1',
$a$        select jsonb_build_object('guest_id', g.id, 'person_id', p.id, 'website', true, 'is_test', p.is_test,
$a$,
$a$        -- 571 (the Owner, 25 Dec 2026: faster pages): their VIP state is asked once (st), not once for each place it is shown
        select (select jsonb_build_object('guest_id', g.id, 'person_id', p.id, 'website', true, 'is_test', p.is_test,
$a$,
'event_web_guest_extras', '1',
$a$                 'vip', public.event_web_person_vip_state(p.id),
$a$,
$a$                 'vip', st.vip,
$a$,
'event_web_guest_extras', '1',
$a$                 'vip_link_ready', coalesce(p.match <> 'closed' and public.event_web_person_vip_state(p.id) in ('none', 'refunded')
$a$,
$a$                 'vip_link_ready', coalesce(p.match <> 'closed' and st.vip in ('none', 'refunded')
$a$,
'event_web_guest_extras', '1',
$a$                            left join public.profiles gb on gb.id = gf.given_by
                           where gf.guest_id = g.id and gf.undone_at is null)) as j
          from public.event_registration_people p
$a$,
$a$                            left join public.profiles gb on gb.id = gf.given_by
                           where gf.guest_id = g.id and gf.undone_at is null))
                  from (select public.event_web_person_vip_state(p.id) as vip offset 0) st) as j
          from public.event_registration_people p
$a$,
'event_web_guest_extras', '1',
$a$      with keys as materialized (
        select x.id, public.customer_email_match_key(x.email) as k
          from public.customers x where x.deleted_at is null and x.email is not null)
      select jsonb_agg($a$,
$a$      select jsonb_agg($a$,
'event_web_guest_extras', '1',
$a$                   -- 436: three lookups joined (the phone by its index), not one
                   -- scan of every customer per held person.
$a$,
$a$                   -- 436: three lookups joined (the phone by its index), not one
                   -- scan of every customer per held person. 571: the email inbox by its index too.
$a$,
'event_web_guest_extras', '1',
$a$                         select keys.id from keys where keys.k = (select public.customer_email_match_key(p.email))) m
$a$,
$a$                         select c3.id from public.customers c3
                          where c3.deleted_at is null and public.customer_email_match_key(c3.email) = (select public.customer_email_match_key(p.email))) m
$a$,
'event_web_guest_extras', '1',
$a$                                       having count(*) > 0), '{}'::jsonb)
                          order by c.created_at)
$a$,
$a$                                       having count(*) > 0), '{}'::jsonb)
                          order by c.created_at, c.id)  -- 571: two of the same moment (the July import) in a fixed order
$a$,
'event_web_referral_note', '1',
$a$    cross join lateral (
      select nullif(regexp_replace(array_to_string(array(select case b when 'email' then 'email inbox' else b end
                                                           from unnest(public.event_web_affiliate_contact(p.id)) with ordinality u(b, n)
                                                          order by n), ', '),
                                   ', ([^,]*)$', ' and \1'), '') as how) x
$a$,
$a$    -- 571 (the Owner, 25 Dec 2026: faster pages): worked out once, not once for each place below that asks for it (offset 0),
    -- and not at all where none does (nothing below the first four answers reads it).
    cross join lateral (
      select case when p.referral_self_by is null and r.referral_state = 'valid' then
             nullif(regexp_replace(array_to_string(array(select case b when 'email' then 'email inbox' else b end
                                                           from unnest(public.event_web_affiliate_contact(p.id)) with ordinality u(b, n)
                                                          order by n), ', '),
                                   ', ([^,]*)$', ' and \1'), '') end as how offset 0) x
$a$,
'event_guest_list', '1',
$a$AS $function$
begin
$a$,
$a$AS $function$
declare v_mine uuid[];  -- 571 (the Owner, 25 Dec 2026: faster pages): the stores the person works at, asked once a call
begin
$a$,
'event_guest_list', '1',
$a$raise exception 'You do not have access to this event'; end if;
$a$,
$a$raise exception 'You do not have access to this event'; end if;
  v_mine := public.current_user_store_ids();
$a$,
'event_guest_list', '7',
$a$public.user_has_store_access(i.store_id)$a$,
$a$i.store_id = any (v_mine)$a$,
'calcom_customer_bookings', '1',
$a$      from public.customer_centre_visit_days() x
     cross join d
     where x.customer_id in (select ev.id from ev)
       and x.visit_on <= d.today
$a$,
$a$      -- 571 (the Owner, 25 Dec 2026: faster pages): the same rule, asked for these customers only
      from public.customer_centre_visit_days_of(array(select ev.id from ev)) x
     cross join d
     where x.visit_on <= d.today
$a$,
'invoice_sales_ledger', '1',
$a$  and public.user_has_store_access(i.store_id)
 union all$a$,
$a$  -- 571 (the Owner, 25 Dec 2026: faster pages): the same stores as user_has_store_access, asked once a query (430), not once a payment
  and i.store_id = any ((select public.current_user_store_ids())::uuid[])
 union all$a$,
'invoice_sales_ledger', '1',
$a$public.invoice_counts_as_sale(i.status::text) and public.user_has_store_access(i.store_id) and r.payment_id is not null$a$,
$a$public.invoice_counts_as_sale(i.status::text) and i.store_id = any ((select public.current_user_store_ids())::uuid[]) and r.payment_id is not null$a$,
'dashboard_sales', '1',
$a$declare r record; v_sales numeric; v_prev numeric; v_count int; v_prev_count int;
$a$,
$a$declare r record; v_sales numeric; v_prev numeric; v_count int; v_prev_count int; v_sold jsonb;
$a$,
'dashboard_sales', '1',
$a$ v_sales:=public.sales_between(r.date_from,r.date_to,p_store_id);
 v_prev:=case when r.date_from is null then 0 else public.sales_between(r.prev_from,r.prev_to,p_store_id) end;
 select count(distinct e.invoice_id) into v_count from public.invoice_sales_ledger() e join public.invoices i on i.id=e.invoice_id
  where (p_store_id is null or i.store_id=p_store_id) and (r.date_from is null or e.sales_date>=r.date_from) and (r.date_to is null or e.sales_date<=r.date_to) and e.amount<>0;
 select count(distinct e.invoice_id) into v_prev_count from public.invoice_sales_ledger() e join public.invoices i on i.id=e.invoice_id
  where (p_store_id is null or i.store_id=p_store_id) and e.sales_date between r.prev_from and r.prev_to and e.amount<>0;
$a$,
$a$ -- 571 (the Owner, 25 Dec 2026: faster pages): the ledger is read once, for the period (now) and the one before it (prev); it was
 -- read four times. Sums as sales_between rounds them.
 select round(coalesce(sum(e.amount) filter (where e.now),0),2), count(distinct e.invoice_id) filter (where e.now and e.amount<>0),
        case when r.date_from is null then 0 else round(coalesce(sum(e.amount) filter (where e.prev),0),2) end,
        count(distinct e.invoice_id) filter (where e.prev and e.amount<>0)
   into v_sales, v_count, v_prev, v_prev_count
   from (select l.invoice_id, l.amount, (r.date_from is null or l.sales_date>=r.date_from) and (r.date_to is null or l.sales_date<=r.date_to) as now,
                l.sales_date between r.prev_from and r.prev_to as prev
           from public.invoice_sales_ledger() l join public.invoices i on i.id=l.invoice_id
          where p_store_id is null or i.store_id=p_store_id) e;
 -- the invoices sold in the period, once for the items and the discounts, by the sales day of each (invoice_sales_day's rule)
 with sold as materialized (
  select i.id, i.discount_total from public.invoices i join public.invoice_sales_days() d on d.invoice_id=i.id
   where i.store_id = any ((select public.current_user_store_ids())::uuid[]) and (p_store_id is null or i.store_id=p_store_id) and i.deleted_at is null
     and (r.date_from is null or d.sales_day>=r.date_from) and (r.date_to is null or d.sales_day<=r.date_to)
     and public.invoice_counts_as_sale(i.status::text) and exists(select 1 from public.invoice_payments p where p.invoice_id=i.id))
 select jsonb_build_object(
    -- 396: a rental's late fee is no item; its quantity is the days charged.
    'items_sold',(select coalesce(sum(it.quantity),0) from public.invoice_items it join sold s on s.id=it.invoice_id where it.line_kind::text <> 'late_fee'),
    'discount_total',(select coalesce(sum(s.discount_total),0) from sold s)) into v_sold;
$a$,
'dashboard_sales', '1',
$a$ return jsonb_build_object('period',p_period,$a$,
$a$ return v_sold || jsonb_build_object('period',p_period,$a$,
'dashboard_sales', '1',
$a$  'invoice_count',v_count,'items_sold',(select coalesce(sum(it.quantity),0) from public.invoice_items it join public.invoices i on i.id=it.invoice_id
    -- 396: a rental's late fee is no item; its quantity is the days charged.
    where it.line_kind::text <> 'late_fee' and public.user_has_store_access(i.store_id) and (p_store_id is null or i.store_id=p_store_id) and i.deleted_at is null and (r.date_from is null or public.invoice_sales_day(i.id)>=r.date_from) and (r.date_to is null or public.invoice_sales_day(i.id)<=r.date_to)
    and public.invoice_counts_as_sale(i.status::text) and exists(select 1 from public.invoice_payments p where p.invoice_id=i.id)),
  'discount_total',(select coalesce(sum(i.discount_total),0) from public.invoices i where public.user_has_store_access(i.store_id)
    and (p_store_id is null or i.store_id=p_store_id) and i.deleted_at is null and (r.date_from is null or public.invoice_sales_day(i.id)>=r.date_from) and (r.date_to is null or public.invoice_sales_day(i.id)<=r.date_to)
    and public.invoice_counts_as_sale(i.status::text) and exists(select 1 from public.invoice_payments p where p.invoice_id=i.id)),
$a$,
$a$  'invoice_count',v_count,
$a$,
'dashboard_sales', '1',
$a$where business_date is null and public.user_has_store_access(store_id)));$a$,
$a$where business_date is null and store_id = any ((select public.current_user_store_ids())::uuid[])));$a$,
'dashboard_sales_by_store', '1',
$a$ return query select s.id,s.name,public.sales_between(r.date_from,r.date_to,s.id),
  (select count(distinct e.invoice_id)::int from public.invoice_sales_ledger() e join public.invoices i on i.id=e.invoice_id where i.store_id=s.id
    and (r.date_from is null or e.sales_date>=r.date_from) and (r.date_to is null or e.sales_date<=r.date_to))
 from public.stores s where s.deleted_at is null and public.user_has_store_access(s.id) order by 3 desc,s.name;
$a$,
$a$ -- 571 (the Owner, 25 Dec 2026: faster pages): the ledger is read once for all the stores, not twice for each of them
 return query select s.id,s.name,round(coalesce(sum(e.amount),0),2),count(distinct e.invoice_id)::int
 from public.stores s
 left join (select i.store_id as sold_at, l.invoice_id, l.amount from public.invoice_sales_ledger() l join public.invoices i on i.id=l.invoice_id
             where (r.date_from is null or l.sales_date>=r.date_from) and (r.date_to is null or l.sales_date<=r.date_to)) e on e.sold_at=s.id
 where s.deleted_at is null and public.user_has_store_access(s.id) group by s.id,s.name order by 3 desc,s.name;
$a$,
'dashboard_summary', '1',
$a$    'today_sales', coalesce((select sum(total_amount) from public.invoices where status='paid' and paid_at::date = v_today),0),
    'today_count', coalesce((select count(*) from public.invoices where status='paid' and paid_at::date = v_today),0),
$a$,
$a$$a$,
'dashboard_summary', '1',
$a$    'discount_today', coalesce((select sum(discount_total) from public.invoices where deleted_at is null and status in ('paid','partially_paid','completed_foc') and public.invoice_sales_day(id)=v_today and public.user_has_store_access(store_id)),0)
$a$,
$a$    -- 571: the sales day of every invoice in one read (invoice_sales_day's rule), the stores asked once
    'discount_today', coalesce((select sum(i.discount_total) from public.invoices i join public.invoice_sales_days() d on d.invoice_id=i.id
       where i.deleted_at is null and i.status in ('paid','partially_paid','completed_foc') and d.sales_day=v_today and i.store_id = any ((select public.current_user_store_ids())::uuid[])),0)
$a$,
'dashboard_summary', '1',
$a$  v_out := v_out || (with e as (select l.invoice_id from public.invoice_sales_ledger() l
                                 where l.event_kind <> 'refund'
                                   and l.sales_date between date_trunc('month', v_today)::date and v_today
                                 group by l.invoice_id having sum(l.amount) > 0)
                     select jsonb_build_object('voucher_uses_month',
                              (select count(*) from public.invoice_items it join e on e.invoice_id = it.invoice_id
                                where it.line_voucher_id is not null)
                              + (select count(*) from public.invoices iv join e on e.invoice_id = iv.id
                                  where iv.discount_voucher_id is not null)));
  return v_out || jsonb_build_object('today_sales',public.sales_between(public.sg_today(),public.sg_today(),null),'today_count',(select count(distinct invoice_id) from public.invoice_sales_ledger() where sales_date=public.sg_today()));
$a$,
$a$  -- 571 (the Owner, 25 Dec 2026: faster pages): the ledger is read once for the vouchers and today's sales (as sales_between
  -- rounds them); it was read three times.
  return v_out || (with l as materialized (select x.invoice_id, x.sales_date, x.amount, x.event_kind from public.invoice_sales_ledger() x),
                        e as (select l.invoice_id from l
                               where l.event_kind <> 'refund'
                                 and l.sales_date between date_trunc('month', v_today)::date and v_today
                               group by l.invoice_id having sum(l.amount) > 0)
                   select jsonb_build_object('voucher_uses_month',
                              (select count(*) from public.invoice_items it join e on e.invoice_id = it.invoice_id
                                where it.line_voucher_id is not null)
                              + (select count(*) from public.invoices iv join e on e.invoice_id = iv.id
                                  where iv.discount_voucher_id is not null),
                            'today_sales', (select round(coalesce(sum(l.amount),0),2) from l where l.sales_date = v_today),
                            'today_count', (select count(distinct l.invoice_id) from l where l.sales_date = v_today)));
$a$,
'dashboard_alerts_summary', '1',
$a$    'sales', (with x as (
        select i.invoice_no
          from public.invoices i
         where (i.status::text in ('refunded', 'cancelled') or i.deleted_at is not null)
           and public.user_has_store_access(i.store_id)
           and (exists (select 1 from public.customer_credit_lots l
                         where l.status = 'active' and l.remaining_amount > 0
                           and (l.id in (select s.credit_lot_id from public.credit_package_sales s where s.invoice_id = i.id
                                         union all select s.bonus_credit_lot_id from public.credit_package_sales s where s.invoice_id = i.id
                                         union all select b.paid_credit_lot_id from public.premium_bundle_sales b where b.invoice_id = i.id
                                         union all select b.bonus_credit_lot_id from public.premium_bundle_sales b where b.invoice_id = i.id
                                         union all select c.issued_lot_id from public.invoice_credit_splits c where c.invoice_id = i.id)
                                or (l.source_type = 'credit_package_progress'
                                    and l.source_record_id in (select it.id from public.invoice_items it where it.invoice_id = i.id))))
                or exists (select 1 from public.therapy_entitlements e
                            where e.status = 'pending_activation'
                              and (e.qualification_group_id in (select md5('credit_pkg_item:' || it.id::text)::uuid
                                                                  from public.invoice_items it where it.invoice_id = i.id)
                                   or e.qualification_group_id in (select public.credit_package_reward_group(s.id)
                                                                     from public.credit_package_sales s where s.invoice_id = i.id)))
                -- 502 (the user, 10 Nov 2026): a Legacy reward, linked to its invoices through
                -- therapy_entitlement_invoices, is history and holds nothing here.
                -- Unlimited therapy bought on the sale and still open: waiting
                -- to start, booked to start, or running.
                or exists (select 1 from public.purchased_therapy_entitlements u
                            where u.invoice_id = i.id and u.status in ('pending_activation', 'scheduled', 'active'))
                -- Vouchers still held: sold on a line, given by a promotion on a
                -- line, given with a bundle, or claimed from this sale's reward
                -- (whatever that reward's status now).
                or exists (select 1 from public.customer_reward_vouchers v
                            where v.status = 'held'
                              and ((v.source_type in ('invoice_voucher_sale', 'invoice_promotion_voucher')
                                    and v.source_id in (select it.id from public.invoice_items it where it.invoice_id = i.id))
                                   or (v.source_type = 'premium_bundle'
                                       and v.source_id in (select b.id from public.premium_bundle_sales b where b.invoice_id = i.id))
                                   or v.entitlement_id in (select e.id from public.therapy_entitlements e
                                                            where e.qualification_group_id in (select md5('credit_pkg_item:' || it.id::text)::uuid
                                                                                                 from public.invoice_items it where it.invoice_id = i.id)
                                                               or e.qualification_group_id in (select public.credit_package_reward_group(s.id)
                                                                                                 from public.credit_package_sales s where s.invoice_id = i.id))))))
$a$,
$a$    -- 571 (the Owner, 25 Dec 2026: faster pages): these sales first, with their lines, packages and
    -- bundles, then what those gave, each table once; it was asked sale by sale. The stores are asked once.
    'sales', (with gone as materialized (
        select i.id, i.invoice_no from public.invoices i
         where (i.status::text in ('refunded', 'cancelled') or i.deleted_at is not null)
           and i.store_id = any ((select public.current_user_store_ids())::uuid[])),
      items as materialized (
        select it.id, it.invoice_id from public.invoice_items it where it.invoice_id = any (array(select g.id from gone g))),
      packages as materialized (
        select s.id, s.invoice_id, s.credit_lot_id, s.bonus_credit_lot_id
          from public.credit_package_sales s where s.invoice_id = any (array(select g.id from gone g))),
      bundles as materialized (
        select b.id, b.invoice_id, b.paid_credit_lot_id, b.bonus_credit_lot_id
          from public.premium_bundle_sales b where b.invoice_id = any (array(select g.id from gone g))),
      rewards as materialized (
        select it.invoice_id, md5('credit_pkg_item:' || it.id::text)::uuid as reward from items it
        union all select s.invoice_id, public.credit_package_reward_group(s.id) from packages s),
      x as (select g.invoice_no from gone g where g.id in (
        select k.invoice_id
          from (select s.invoice_id, s.credit_lot_id as lot_id from packages s
                union all select s.invoice_id, s.bonus_credit_lot_id from packages s
                union all select b.invoice_id, b.paid_credit_lot_id from bundles b
                union all select b.invoice_id, b.bonus_credit_lot_id from bundles b
                union all select c.invoice_id, c.issued_lot_id from public.invoice_credit_splits c
                           where c.invoice_id = any (array(select g2.id from gone g2))) k
          join public.customer_credit_lots l on l.id = k.lot_id
         where l.status = 'active' and l.remaining_amount > 0
        union all
        select it.invoice_id from public.customer_credit_lots l join items it on it.id = l.source_record_id
         where l.status = 'active' and l.remaining_amount > 0 and l.source_type = 'credit_package_progress'
        union all
        select r.invoice_id from public.therapy_entitlements e join rewards r on r.reward = e.qualification_group_id
         where e.status = 'pending_activation'
        -- 502 (the user, 10 Nov 2026): a Legacy reward, linked to its invoices through
        -- therapy_entitlement_invoices, is history and holds nothing here.
        -- Unlimited therapy bought on the sale and still open: waiting
        -- to start, booked to start, or running.
        union all
        select u.invoice_id from public.purchased_therapy_entitlements u where u.status in ('pending_activation', 'scheduled', 'active')
        -- Vouchers still held: sold on a line, given by a promotion on a
        -- line, given with a bundle, or claimed from this sale's reward
        -- (whatever that reward's status now).
        union all
        select it.invoice_id from public.customer_reward_vouchers v join items it on it.id = v.source_id
         where v.status = 'held' and v.source_type in ('invoice_voucher_sale', 'invoice_promotion_voucher')
        union all
        select b.invoice_id from public.customer_reward_vouchers v join bundles b on b.id = v.source_id
         where v.status = 'held' and v.source_type = 'premium_bundle'
        union all
        select r.invoice_id from public.customer_reward_vouchers v
          join public.therapy_entitlements e on e.id = v.entitlement_id join rewards r on r.reward = e.qualification_group_id
         where v.status = 'held'))
$a$,
'transfer_receipt_alerts', '1',
$a$ from public.transfer_requests where public.stock_history_transfer(id)
$a$,
$a$ from public.transfer_requests
 -- 571 (the Owner, 25 Dec 2026: faster pages): only the transfers counted above are looked at, and who sees every transfer is asked once
 where status in ('in_transit','received_with_discrepancy') and ((select public.stock_history_global()) or public.stock_history_transfer(id))
$a$,
'invoice_list_page', '1',
$a$ SET search_path TO 'public', 'pg_temp'
AS $function$$a$,
$a$ SET search_path TO 'public', 'pg_temp'
 SET plan_cache_mode TO 'force_custom_plan'
AS $function$$a$,
'invoice_list_page', '1',
$a$  v_asc boolean := lower(coalesce(p_sort_dir,'desc')) = 'asc';
begin$a$,
$a$  v_asc boolean := lower(coalesce(p_sort_dir,'desc')) = 'asc';
  v_people uuid[]; v_paid uuid[]; v_refunded uuid[];  -- 571
begin$a$,
'invoice_list_page', '1',
$a$  with matched as (
    select i.id,$a$,
$a$  -- 571 (the Owner, 25 Dec 2026: faster pages): the customers' records are read only where the list
  -- needs them: the page's own rows, all of them only to sort by customer, and for a search once
  -- each, here, with the invoices paid by a method of that name. The stores are asked once a call. It is planned
  -- with the call's own values, so what is not asked for costs nothing.
  if v_q is not null then
    v_people := array(select c.id from public.customers c
                       where c.id = any (array(select distinct i.customer_id from public.invoices i where i.customer_id is not null))
                         and (c.full_name ilike '%'||v_q||'%' or c.phone ilike '%'||v_q||'%'));
    v_paid := array(select ip.invoice_id from public.invoice_payments ip
                     where ip.payment_method_id = any (array(select pm.id from public.payment_methods pm where pm.name ilike '%'||v_q||'%')));
  end if;
  v_refunded := array(select distinct r.invoice_id from public.invoice_refunds r);

  with matched as (
    select i.id,$a$,
'invoice_list_page', '1',
$a$           public.invoice_no_sortkey(i.invoice_no) as sort_no,
$a$,
$a$$a$,
'invoice_list_page', '1',
$a$           case when i.status in ('cancelled','refunded','completed_foc') then 0::numeric
$a$,
$a$           case when i.status in ('cancelled','refunded','completed_foc') then 0::numeric
                -- 571: with no refund recorded it charges its total, as invoice_charge_total says; the others are asked
                when i.id <> all (v_refunded) then greatest(greatest(0, i.total_amount) - coalesce(i.paid_amount,0), 0)
$a$,
'invoice_list_page', '1',
$a$           c.full_name as customer_name, s.name as store_name
      from public.invoices i
      left join public.customers c on c.id = i.customer_id
$a$,
$a$           s.name as store_name
      from public.invoices i
$a$,
'invoice_list_page', '1',
$a$       and public.user_has_store_access(i.store_id)
$a$,
$a$       and i.store_id = any ((select public.current_user_store_ids())::uuid[])
$a$,
'invoice_list_page', '1',
$a$             or c.full_name        ilike '%'||v_q||'%'
             or c.phone            ilike '%'||v_q||'%'
$a$,
$a$             or i.customer_id = any (v_people)
$a$,
'invoice_list_page', '1',
$a$             or exists (select 1 from public.invoice_payments ip
                          join public.payment_methods pm on pm.id = ip.payment_method_id
                         where ip.invoice_id = i.id and pm.name ilike '%'||v_q||'%')))
$a$,
$a$             or i.id = any (v_paid)))
$a$,
'invoice_list_page', '1',
$a$  ), ordered as (
    -- 416: each row is numbered in the page's order, and the page's rows are
    -- put together in that order (INVOICES-CREATE-12).
    select x.* from (select m.*, row_number() over (order by
       -- Every ordering ends with sort_no, which is unique, so two invoices
       -- sharing a date or an amount cannot swap places between pages.
$a$,
$a$  ), names as materialized (
    select c.id, c.full_name from public.customers c
     where v_field = 'customer' and c.id = any (array(select m.customer_id from matched m))
  ), ranked as (
    select m.*, rank() over (order by
$a$,
'invoice_list_page', '2',
$a$           when 'customer'   then coalesce(lower(m.customer_name),'')
$a$,
$a$           when 'customer'   then coalesce(lower(n.full_name),'')
$a$,
'invoice_list_page', '2',
$a$           when 'invoice_no' then m.sort_no
$a$,
$a$           when 'invoice_no' then public.invoice_no_sortkey(m.invoice_no)
$a$,
'invoice_list_page', '1',
$a$       case when not v_asc and v_field='business_date' then m.business_date end desc nulls last,
       m.sort_no desc) as rn
      from matched m) x
$a$,
$a$       case when not v_asc and v_field='business_date' then m.business_date end desc nulls last) as place
      from matched m left join names n on n.id = m.customer_id
  ), ordered as (
    -- 416: each row is numbered in the page's order, and the page's rows are
    -- put together in that order (INVOICES-CREATE-12).
    select x.* from (select r.*, row_number() over (order by r.place,
       -- Every ordering ends with the invoice number (invoice_no_sortkey), which is
       -- unique, so two invoices sharing a date or an amount cannot swap places
       -- between pages. 571: worked out for the rows up to this page's end only.
       public.invoice_no_sortkey(r.invoice_no) desc) as rn
      from ranked r where r.place <= v_offset::bigint + v_limit) x
$a$,
'invoice_list_page', '1',
$a$  select coalesce(jsonb_agg(to_jsonb(o) - 'sort_no' - 'rn' order by o.rn), '[]'::jsonb),$a$,
$a$  select coalesce(jsonb_agg((to_jsonb(o) - 'place' - 'rn')
                            || jsonb_build_object('customer_name', (select c.full_name from public.customers c where c.id = o.customer_id))
                            order by o.rn), '[]'::jsonb),$a$,
'therapy_customer_summary', '1',
$a$     where c.deleted_at is null
       and (vo.customer_id is not null or un.customer_id is not null)
$a$,
$a$     where c.deleted_at is null
       -- 571 (the Owner, 25 Dec 2026: faster pages): only the customers with a voucher or a therapy period are looked up
       and c.id = any (array(select customer_id from vouchers union select customer_id from unlimited))
$a$,
'therapy_customer_summary', '1',
$a$   order by j.full_name
$a$,
$a$   order by j.full_name, j.id  -- 571: names repeat, so the customer settles the order (as 409 did for the other lists)
$a$,
'customer_credit_balances', '1',
$a$  -- and is not listed.
  with lots as ($a$,
$a$  -- and is not listed.
  -- 571 (the Owner, 25 Dec 2026: faster pages): each step worked out once (materialized), and the purchase's invoice looked up by its id
  with lots as materialized ($a$,
'customer_credit_balances', '1',
$a$  chained as (
$a$,
$a$  chained as materialized (
$a$,
'customer_credit_balances', '1',
$a$  bought as (
$a$,
$a$  bought as materialized (
$a$,
'customer_credit_balances', '3',
$a$where i.id::text = min(b.buy->>'invoice_id')$a$,
$a$where i.id = min(b.buy->>'invoice_id')::uuid$a$,
'stock_history_options', '1',
$a$ with visible as materialized(select m.* from public.stock_movements m where public.stock_history_movement(m.from_warehouse_id,m.to_warehouse_id,m.from_store_id,m.to_store_id,m.transfer_request_id,m.transfer_request_line_id)),$a$,
$a$ -- 571 (the Owner, 25 Dec 2026: faster pages): who sees which movement (stock_history_movement) is asked once, not once a movement,
 -- in the words of the table's own read rule (430)
 with visible as materialized(select m.product_id,m.created_by,m.movement_type from public.stock_movements m where (select public.stock_history_global())
  or m.from_store_id = any ((select public.current_user_store_ids())::uuid[]) or m.to_store_id = any ((select public.current_user_store_ids())::uuid[])),$a$];
  c_new constant text[] := array[  -- 4. the new ones: each, its rights, its text as installed, and how it is made: first two that the ones above ask, then the pages'
'customer_centre_visit_days_of(uuid[])', 'postgres=X/postgres,service_role=X/postgres', '1a4bc03c32ba60d083fb8247006fef42',
$a$create function public.customer_centre_visit_days_of(p_customer_ids uuid[])
 returns table(customer_id uuid, survey_id uuid, visit_kind text, visit_on date, submitted_at timestamp with time zone, sent_on date)
 language sql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
  -- 398: THE rule for "visited the centre" and its date (the Owner, 6 Oct
  -- 2026); 404 moved it from customer_centre_visits, 571 from
  -- customer_centre_visit_days, unchanged both times, so the rule is written
  -- in one place. 571 (the Owner, 25 Dec 2026: faster pages): for the
  -- customers named, or for everyone (null), as customer_centre_visit_days
  -- asks it. customer_centre_visits picks each
  -- customer's first visit from these rows, as before; a referral promotion
  -- reads them itself (referral_campaign_friends).
  -- A customer visited when one of their health surveys
  --   (1) came through the public form via one of the centre's own links (a
  --       survey link with no event name), dated its signed_date, else the
  --       Singapore date it was submitted;
  --   (2) is a consultant's survey with something written on it: an answer on
  --       the survey itself (a text answer or a Save Review answer, a yes/no
  --       answer, a symptom), a consultant note with text or an attachment,
  --       or an attached file. The empty record the Surveys page creates when
  --       staff open a customer has none of these. It is dated the Singapore
  --       day the first of them was written: the first Save Review that wrote
  --       an answer (audit health_survey_reviewed) or the first save of its
  --       particulars (audit survey_particulars_edited) for the answers it
  --       holds now, the first such note, the first file; never before the
  --       day the record was made; or
  --   (3) came through an event's link (a roadshow, a health talk), which is
  --       not a centre visit itself, and later gained a consultant note with
  --       text or an attachment, or an attached file, on a later Singapore day
  --       than the survey: that later day is the visit (staff record those at
  --       the centre).
  -- One row for every such survey: visit_on is its date under the rule (the
  -- date the Customers page shows), submitted_at when the survey was
  -- submitted (or the consultant's record made), and sent_on the Singapore
  -- day of that: for (1), the day the form was sent, which a referral
  -- promotion dates the visit by (the Owner, 8 Oct 2026), never the date
  -- typed on the form.
  with s as (
    select hs.id, hs.customer_id, hs.source, hs.submitted_at,
           (hs.submitted_at at time zone 'Asia/Singapore')::date as made_on,
           coalesce(hs.signed_date, (hs.submitted_at at time zone 'Asia/Singapore')::date) as form_on,
           hs.source = 'public_form' and nullif(btrim(sl.event_name), '') is not null as event_link,
           coalesce(nullif(btrim(hs.acidity_result), ''), nullif(btrim(hs.remarks_condition), ''),
                    nullif(btrim(hs.remarks_recommendation), ''), nullif(btrim(hs.health_goals), '')) is not null
             as review_answer,
           coalesce(nullif(btrim(hs.treatment_list), ''), nullif(btrim(hs.others_text), '')) is not null
             or hs.has_medical_condition is not null or hs.drinks_alcohol is not null
             or hs.smokes is not null or hs.on_treatment is not null
             or exists (select 1 from public.health_survey_symptoms y where y.survey_id = hs.id)
             as particulars_answer
      from public.health_surveys hs
      left join public.survey_links sl on sl.id = hs.survey_link_id
     where hs.customer_id = any (coalesce(p_customer_ids,
             array(select e.customer_id from public.health_surveys e where e.customer_id is not null)))
       and ((hs.source = 'public_form' and sl.id is not null) or hs.source = 'consultant')
  ),
  w as (
    -- What staff wrote beside a survey, by Singapore day: consultant notes
    -- with text or an attachment, and attached files.
    select n.survey_id, (n.created_at at time zone 'Asia/Singapore')::date as on_day
      from public.consultant_notes n
     where n.survey_id in (select s.id from s)
       and (coalesce(nullif(btrim(n.acidity_result), ''), nullif(btrim(n.health_goals), ''),
                     nullif(btrim(n.remarks_condition), ''), nullif(btrim(n.remarks_recommendation), '')) is not null
            or (jsonb_typeof(n.attachments) = 'array' and jsonb_array_length(n.attachments) > 0))
    union all
    select f.survey_id, (f.uploaded_at at time zone 'Asia/Singapore')::date
      from public.health_survey_attachments f
     where f.survey_id in (select s.id from s)
  ),
  q as (
    select s.customer_id, s.id, s.submitted_at,
           case when s.source = 'consultant' then 'consultant'
                when s.event_link then 'event_then_centre'
                else 'centre_link' end as kind,
           case
             when s.source = 'consultant' then
               case when s.review_answer or s.particulars_answer
                         or exists (select 1 from w where w.survey_id = s.id) then
                 greatest(s.made_on, least(
                   case when s.review_answer or s.particulars_answer then
                     greatest(s.made_on, (least(
                       case when s.review_answer then
                         (select min(a.created_at) from public.audit_logs a
                           where a.record_id = s.id and a.table_name = 'health_surveys'
                             and a.action = 'health_survey_reviewed'
                             and coalesce(nullif(btrim(a.new_data->>'acidity'), ''),
                                          nullif(btrim(a.new_data->>'condition'), ''),
                                          nullif(btrim(a.new_data->>'recommendation'), ''),
                                          nullif(btrim(a.new_data->>'health_goals'), '')) is not null) end,
                       case when s.particulars_answer then
                         (select min(a.created_at) from public.audit_logs a
                           where a.record_id = s.id and a.table_name = 'health_surveys'
                             and a.action = 'survey_particulars_edited') end)
                      at time zone 'Asia/Singapore')::date)
                   end,
                   (select min(w.on_day) from w where w.survey_id = s.id)))
               end
             when s.event_link then
               (select min(w.on_day) from w where w.survey_id = s.id and w.on_day > s.form_on)
             else s.form_on
           end as visit_on
      from s
  )
  select q.customer_id, q.id, q.kind, q.visit_on, q.submitted_at,
         (q.submitted_at at time zone 'Asia/Singapore')::date
    from q
   where q.visit_on is not null
$function$$a$,
'invoice_sales_days()', 'postgres=X/postgres,service_role=X/postgres', 'd2ab7ed54f4e84f15f941fd53f44904a',
$a$CREATE OR REPLACE FUNCTION public.invoice_sales_days()
 RETURNS TABLE(invoice_id uuid, sales_day date)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 -- 571 (the Owner, 25 Dec 2026: faster pages): invoice_sales_day of every invoice, in one read. The rule is that function's: the
 -- first day real money came in, else the business date, else the Singapore day it was made. Change the two together
 -- (scripts/speed/tests/faster-reads-571.sql compares them for every invoice).
 select i.id, coalesce(f.day, i.business_date, (i.created_at at time zone 'Asia/Singapore')::date)
   from public.invoices i
   left join (select p.invoice_id, min(public.payment_sales_date(p.effective_at,p.created_at)) as day
                from public.invoice_payments p join public.payment_methods m on m.id=p.payment_method_id
               where p.entry_kind<>'correction_reversal' and not coalesce(m.is_wallet_credit,false)
               group by p.invoice_id) f on f.invoice_id=i.id
$function$$a$,
'invoice_open(uuid,text[])', 'authenticated=X/postgres,postgres=X/postgres', 'f33cdb83d30e8aadc5a0c61030d3e064',
$a$create function public.invoice_open(p_invoice_id uuid, p_parts text[] default null)
 returns json
 language plpgsql
 stable security invoker
 set search_path to 'public', 'pg_temp'
as $function$
declare
  -- 571 (the Owner, 25 Dec 2026: faster pages). One answer for the parts the page asks for, all of
  -- them when it names none: { "<part>": { "data": …, "error": null | { "code", "message" } } }.
  -- It decides nothing itself: every part is a read the page made on its own before, run as the
  -- person signed in (security invoker), so each role gets exactly the rows and the refusals of
  -- that read. A part that fails says so in its own place and leaves the others alone; a call that
  -- is cancelled or runs out of time (57014) stops as a whole. Nothing is written.
  c_parts constant text[] := array[
    'invoice', 'names', 'goods', 'bill_to', 'payment_sources', 'items', 'payments', 'service_staff',
    'financial', 'event_guests', 'refunds', 'promotion_items', 'promotion_selections', 'vouchers',
    'exchange', 'revisions', 'cancel_plan', 'effective_affiliate', 'revision_history', 'request',
    'customer', 'credit_balances', 'wallet_availability', 'credit_receivers', 'staff_may_correct',
    'refund_options', 'waiting_sales', 'waiting_rentals', 'rentals_awaiting_return', 'benefit_review',
    'document_links', 'warehouses'];
  -- the parts that need the invoice's own row, and those that need its lines, read once each
  c_need_row constant text[] := array['invoice', 'vouchers', 'exchange', 'customer', 'credit_balances',
                                      'wallet_availability', 'credit_receivers'];
  c_need_lines constant text[] := array['promotion_items', 'promotion_selections', 'vouchers'];
  v_row public.invoices%rowtype; v_row_read boolean := false; v_row_found boolean := false;
  v_line_ids uuid[]; v_promotion_ids uuid[]; v_voucher_ids uuid[]; v_lines_read boolean := false;
  v_financial jsonb; v_financial_read boolean := false;
  v_part text; v_data json; v_error json; v_code text; v_message text;
  v_done text[] := '{}'; v_answers json[] := '{}';
begin
  foreach v_part in array coalesce(p_parts, c_parts) loop
    continue when v_part is null or v_part = any (v_done);
    v_data := null; v_error := null;
    begin
      if not v_row_read and v_part = any (c_need_row) then
        select * into v_row from public.invoices where id = p_invoice_id;
        v_row_found := found; v_row_read := true;
      end if;
      if not v_lines_read and v_part = any (c_need_lines) then
        select array_agg(l.id), array_agg(l.promotion_id) filter (where l.line_kind = 'promotion' and l.promotion_id is not null),
               array_agg(l.line_voucher_id) filter (where l.line_voucher_id is not null)
          into v_line_ids, v_promotion_ids, v_voucher_ids
          from public.invoice_items l where l.invoice_id = p_invoice_id;
        v_lines_read := true;
      end if;
      if not v_financial_read and v_part in ('financial', 'cancel_plan') then
        v_financial := public.invoice_financial_position(p_invoice_id); v_financial_read := true;
      end if;

      case v_part
        when 'invoice' then
          if v_row_found then v_data := to_json(v_row); end if;
        when 'names' then v_data := to_json(public.invoice_display_names(p_invoice_id));
        when 'goods' then v_data := to_json(public.invoice_goods_status(p_invoice_id));
        when 'bill_to' then v_data := to_json(public.invoice_bill_to_source(p_invoice_id));
        when 'payment_sources' then v_data := to_json(public.invoice_payment_credit_sources(p_invoice_id));
        when 'items' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.invoice_items where invoice_id = p_invoice_id) t);
        when 'payments' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.invoice_payments where invoice_id = p_invoice_id) t);
        when 'service_staff' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select s.staff_id from public.invoice_service_staff s where s.invoice_id = p_invoice_id) t);
        when 'financial' then v_data := to_json(v_financial);
        when 'event_guests' then v_data := to_json(public.invoice_event_guests(p_invoice_id));
        when 'refunds' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select r.id, r.payment_id, r.amount, r.credit_returned, r.created_at, r.reason
              from public.invoice_refunds r where r.invoice_id = p_invoice_id) t);
        when 'promotion_items' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.promotion_items where promotion_id = any (v_promotion_ids)) t);
        when 'promotion_selections' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.invoice_promotion_selections where invoice_item_id = any (v_line_ids)) t);
        when 'vouchers' then   -- a retired one too, so it still names its line
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.vouchers where id = any (array_append(v_voucher_ids, v_row.discount_voucher_id))) t);
        when 'exchange' then
          if v_row.is_exchange then v_data := to_json(public.exchange_invoice_details(p_invoice_id)); end if;
        when 'revisions' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select r.id, r.invoice_id, r.revision_no, r.edited_by, r.edit_reason, r.edited_at
              from public.invoice_revisions r where r.invoice_id = p_invoice_id order by r.revision_no desc) t);
        when 'cancel_plan' then   -- only for money still held on a cancelled invoice
          if v_financial->>'status' = 'cancelled' and (v_financial->>'refund_due')::numeric > 0.005 then
            v_data := to_json(public.invoice_action_plan(p_invoice_id, 'cancel', '[]'::jsonb));
          end if;
        when 'effective_affiliate' then v_data := to_json(public.invoice_effective_affiliate(p_invoice_id));
        when 'revision_history' then
          v_data := (select coalesce(json_agg(t), '[]') from public.invoice_revision_history(p_invoice_id) t);
        when 'request' then v_data := to_json(public.invoice_request_status(p_invoice_id));
        when 'customer' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select c.id, c.full_name, c.phone, c.email, c.referred_by, c.date_of_birth
              from public.customers c where c.id = v_row.customer_id) t);
        when 'credit_balances' then
          if v_row.customer_id is not null then
            v_data := to_json(public.customer_credit_balances(v_row.customer_id));
          end if;
        when 'wallet_availability' then
          if v_row.customer_id is not null then
            v_data := to_json(public.invoice_wallet_availability(p_invoice_id));
          end if;
        when 'credit_receivers' then   -- only while Record Payment can show
          if v_row.customer_id is not null and v_row.status not in ('paid', 'cancelled', 'refunded', 'completed_foc') then
            v_data := to_json(public.invoice_credit_receivers(p_invoice_id));
          end if;
        when 'staff_may_correct' then v_data := to_json(public.staff_may_correct_invoice(p_invoice_id));
        when 'refund_options' then v_data := to_json(public.invoice_refund_options(p_invoice_id));
        when 'waiting_sales' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select s.id, s.status, s.warehouse_id, s.source_store_id, s.invoice_item_id,
                   s.sale_no, (select json_build_object('name', p.name) from public.special_products p
                               where p.id = s.special_product_id) as special_products
              from public.special_sales s where s.invoice_id = p_invoice_id) t);
        when 'waiting_rentals' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select r.id, r.status, r.warehouse_id, r.source_store_id, r.invoice_item_id,
                   r.rental_no, (select json_build_object('name', p.name) from public.special_products p
                                 where p.id = r.special_product_id) as special_products
              from public.rentals r where r.invoice_id = p_invoice_id) t);
        when 'rentals_awaiting_return' then v_data := to_json(public.invoice_rentals_awaiting_return(p_invoice_id));
        when 'benefit_review' then v_data := to_json(public.invoice_benefit_review_options(p_invoice_id));
        when 'document_links' then
          v_data := (select coalesce(json_agg(t), '[]') from public.document_links('invoice', p_invoice_id) t);
        when 'warehouses' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select w.id, w.name from public.warehouses w where w.deleted_at is null order by w.name) t);
        else raise exception using errcode = '22023', message = 'Unknown part: ' || v_part;
      end case;
    exception when others then
      get stacked diagnostics v_code = returned_sqlstate, v_message = message_text;
      v_data := null; v_error := json_build_object('code', v_code, 'message', v_message);
    end;
    v_done := v_done || v_part;
    v_answers := v_answers || json_build_object('data', v_data, 'error', v_error);
  end loop;
  return (select coalesce(json_object_agg(a.part, a.answer), '{}') from unnest(v_done, v_answers) as a(part, answer));
end
$function$$a$,
'invoice_list_view(text,text,text,date,date,uuid,text,text,integer,integer)', 'authenticated=X/postgres,postgres=X/postgres', '581fdd5a0567cab7adf2170530096cee',
$a$create function public.invoice_list_view(
  p_search text default null, p_status text default null, p_date_mode text default 'all',
  p_date_from date default null, p_date_to date default null, p_store_id uuid default null,
  p_sort_field text default 'created_at', p_sort_dir text default 'desc',
  p_limit integer default 25, p_offset integer default 0)
 returns json
 language plpgsql
 stable security invoker
 set search_path to 'public', 'pg_temp'
as $function$
declare
  -- 571 (the Owner, 25 Dec 2026: faster pages). invoice_list_page with these same arguments, then,
  -- for the invoices on that page, what the page read next: the customers' phones, the payment
  -- methods, the events and the goods out. Shape, rights and failures as in invoice_open: each part
  -- is the page's own earlier read, run as the person signed in. When the list itself fails, or has
  -- no rows, the other parts are empty and are not read.
  v_page jsonb; v_ids uuid[]; v_customer_ids uuid[]; v_open_ids uuid[];
  v_part text; v_data json; v_error json; v_code text; v_message text;
  v_done text[] := '{}'; v_answers json[] := '{}';
begin
  foreach v_part in array array['page', 'phones', 'payment_methods', 'events', 'goods_out'] loop
    v_data := null; v_error := null;
    begin
      case v_part
        when 'page' then
          v_page := public.invoice_list_page(p_search, p_status, p_date_mode, p_date_from, p_date_to, p_store_id,
                                             p_sort_field, p_sort_dir, p_limit, p_offset);
          select array_agg((r->>'id')::uuid), array_agg((r->>'customer_id')::uuid) filter (where r->>'customer_id' is not null),
                 array_agg((r->>'id')::uuid) filter (where r->>'status' in ('draft', 'unpaid', 'partially_paid'))
            into v_ids, v_customer_ids, v_open_ids
            from jsonb_array_elements(v_page->'rows') r;
          v_data := to_json(v_page);
        when 'phones' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select c.id, c.phone from public.customers c where c.id = any (v_customer_ids)) t);
        when 'payment_methods' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select p.invoice_id, (select json_build_object('name', m.name) from public.payment_methods m
                                   where m.id = p.payment_method_id) as payment_methods
              from public.invoice_payments p where p.invoice_id = any (v_ids)) t);
        when 'events' then
          v_data := '[]';
          if v_ids is not null then
            v_data := (select coalesce(json_agg(t), '[]') from public.invoice_events(v_ids) t);
          end if;
        when 'goods_out' then
          v_data := '[]';
          if v_open_ids is not null then
            v_data := (select coalesce(json_agg(t), '[]') from public.invoice_list_goods_out(v_open_ids) t);
          end if;
      end case;
    exception when others then
      get stacked diagnostics v_code = returned_sqlstate, v_message = message_text;
      v_data := null; v_error := json_build_object('code', v_code, 'message', v_message);
    end;
    v_done := v_done || v_part;
    v_answers := v_answers || json_build_object('data', v_data, 'error', v_error);
  end loop;
  return (select json_object_agg(a.part, a.answer) from unnest(v_done, v_answers) as a(part, answer));
end
$function$$a$,
'app_lists(text[])', 'authenticated=X/postgres,postgres=X/postgres', 'b451469646f1cb1bbf1e78e5f5a9abe4',
$a$create function public.app_lists(p_parts text[])
 returns json
 language plpgsql
 stable security invoker
 set search_path to 'public', 'pg_temp'
as $function$
declare
  -- 571 (the Owner, 25 Dec 2026: faster pages). The lists several pages read one by one when they
  -- open, in one answer; shape, rights and failures as in invoice_open: each part is the page's own
  -- earlier read, run as the person signed in. my_store_staff: who sells at the caller's store, when
  -- they have exactly one.
  c_parts constant text[] := array[
    'stores', 'stores_all', 'products', 'product_costs', 'payment_methods', 'wallet_method_ids',
    'store_product_prices', 'store_prices_active', 'store_price_pairs', 'vouchers', 'promotions',
    'promotion_choice_groups', 'promotion_items', 'promotion_choice_options', 'store_inventory',
    'warehouse_inventory', 'profiles_active', 'profile_names', 'my_assigned_store_id', 'my_assigned_stores',
    'special_products', 'therapy_packages', 'therapy_store_prices', 'voucher_store_prices', 'promotion_store_prices',
    'active_foc_reasons', 'therapy_services', 'therapy_service_stores', 'suppliers', 'product_suppliers',
    'class_vouchers', 'warehouses', 'exchange_affiliates', 'my_store_staff'];
  v_stores uuid[];
  v_part text; v_data json; v_error json; v_code text; v_message text;
  v_done text[] := '{}'; v_answers json[] := '{}';
begin
  foreach v_part in array coalesce(p_parts, c_parts) loop
    continue when v_part is null or v_part = any (v_done);
    v_data := null; v_error := null;
    begin
      case v_part
        when 'stores' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.stores x where x.deleted_at is null and x.is_active = true order by x.name) t);
        when 'stores_all' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.stores x order by x.name) t);
        when 'products' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.products x where x.deleted_at is null and x.is_active = true order by x.name) t);
        when 'product_costs' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select x.id, x.default_cost_price from public.products x) t);
        when 'payment_methods' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.payment_methods x where x.deleted_at is null and x.is_active = true order by x.name) t);
        when 'wallet_method_ids' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select x.id from public.payment_methods x where x.is_wallet_credit = true) t);
        when 'store_product_prices' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.store_product_prices x where x.deleted_at is null order by x.id) t);
        when 'store_prices_active' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select x.store_id, x.product_id, x.selling_price, x.is_active from public.store_product_prices x where x.is_active = true) t);
        when 'store_price_pairs' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select x.store_id, x.product_id from public.store_product_prices x where x.deleted_at is null and x.is_active = true order by x.id) t);
        when 'vouchers' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.vouchers x where x.deleted_at is null and x.is_active = true order by x.name) t);
        when 'promotions' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.promotions x where x.deleted_at is null and x.is_active = true order by x.name) t);
        when 'promotion_choice_groups' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.promotion_choice_groups x) t);
        when 'promotion_items' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.promotion_items x) t);
        when 'promotion_choice_options' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.promotion_choice_options x) t);
        when 'store_inventory' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select x.store_id, x.product_id, x.current_qty from public.store_inventory x) t);
        when 'warehouse_inventory' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select x.warehouse_id, x.product_id, x.current_qty from public.warehouse_inventory x) t);
        when 'profiles_active' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select x.id, x.full_name, x.role, x.work_phone, x.is_active from public.profiles x where x.deleted_at is null and x.is_active = true) t);
        when 'profile_names' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select x.id, x.full_name from public.profiles x) t);
        when 'my_assigned_store_id' then v_data := to_json(public.my_assigned_store_id());
        when 'my_assigned_stores' then v_data := (select coalesce(json_agg(t), '[]') from public.my_assigned_stores() t);
        when 'special_products' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.special_products x where x.deleted_at is null and x.is_active = true order by x.name) t);
        when 'therapy_packages' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.unlimited_therapy_packages x where x.deleted_at is null and x.is_active = true order by x.duration_months) t);
        when 'therapy_store_prices' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.unlimited_therapy_store_prices x where x.deleted_at is null) t);
        when 'voucher_store_prices' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.voucher_store_prices x where x.deleted_at is null) t);
        when 'promotion_store_prices' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.promotion_store_prices x where x.deleted_at is null) t);
        when 'active_foc_reasons' then v_data := (select coalesce(json_agg(t), '[]') from public.active_foc_reasons() t);
        when 'therapy_services' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.therapy_services x where x.is_active = true order by x.name) t);
        when 'therapy_service_stores' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.therapy_service_stores x) t);
        when 'suppliers' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select x.id, x.name, x.phone, x.is_active, x.deleted_at from public.suppliers x order by x.name) t);
        when 'product_suppliers' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select x.product_id, x.supplier_id from public.product_suppliers x) t);
        when 'class_vouchers' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select x.voucher_id from public.class_vouchers x) t);
        when 'warehouses' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.warehouses x where x.deleted_at is null and x.is_active = true order by x.name) t);
        when 'exchange_affiliates' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select a.id, a.customer_id, a.status, a.manually_suspended,
                   (select json_build_object('full_name', c.full_name, 'phone', c.phone) from public.customers c
                     where c.id = a.customer_id) as customer
              from public.customer_affiliates a where a.deleted_at is null) t);
        when 'my_store_staff' then
          select array_agg(s.store_id) into v_stores from public.my_assigned_stores() s;
          v_data := '[]';
          if cardinality(v_stores) = 1 then
            v_data := (select coalesce(json_agg(t), '[]') from public.store_commission_staff(v_stores[1]) t);
          end if;
        else raise exception using errcode = '22023', message = 'Unknown part: ' || v_part;
      end case;
    exception when others then
      get stacked diagnostics v_code = returned_sqlstate, v_message = message_text;
      v_data := null; v_error := json_build_object('code', v_code, 'message', v_message);
    end;
    v_done := v_done || v_part;
    v_answers := v_answers || json_build_object('data', v_data, 'error', v_error);
  end loop;
  return (select coalesce(json_object_agg(a.part, a.answer), '{}') from unnest(v_done, v_answers) as a(part, answer));
end
$function$$a$,
'dashboard_sales_view(text,date,date,uuid)', 'authenticated=X/postgres,postgres=X/postgres', 'f9e85e56fadd895f7534d46f77d6af40',
$a$create function public.dashboard_sales_view(
  p_period text default 'day', p_from date default null, p_to date default null, p_store_id uuid default null)
 returns json
 language plpgsql
 stable security invoker
 set search_path to 'public', 'pg_temp'
as $function$
declare
  -- 571 (the Owner, 25 Dec 2026: faster pages). The four reads the dashboard makes for a period;
  -- shape, rights and failures as in invoice_open. A range that ends before it starts comes back
  -- as the error of `sales`, in that function's own words.
  c_parts constant text[] := array['sales', 'by_store', 'credit', 'credit_by_store'];
  v_part text; v_data json; v_error json; v_code text; v_message text;
  v_done text[] := '{}'; v_answers json[] := '{}';
begin
  foreach v_part in array c_parts loop
    v_data := null; v_error := null;
    begin
      case v_part
        when 'sales' then v_data := to_json(public.dashboard_sales(p_period, p_from, p_to, p_store_id));
        when 'by_store' then
          v_data := (select coalesce(json_agg(t), '[]') from public.dashboard_sales_by_store(p_period, p_from, p_to) t);
        when 'credit' then v_data := to_json(public.dashboard_credit_spend(p_period, p_from, p_to, p_store_id));
        when 'credit_by_store' then
          v_data := (select coalesce(json_agg(t), '[]') from public.dashboard_credit_by_store(p_period, p_from, p_to) t);
      end case;
    exception when others then
      get stacked diagnostics v_code = returned_sqlstate, v_message = message_text;
      v_data := null; v_error := json_build_object('code', v_code, 'message', v_message);
    end;
    v_done := v_done || v_part;
    v_answers := v_answers || json_build_object('data', v_data, 'error', v_error);
  end loop;
  return (select coalesce(json_object_agg(a.part, a.answer), '{}') from unnest(v_done, v_answers) as a(part, answer));
end
$function$$a$,
'dashboard_cards(text[],date,date)', 'authenticated=X/postgres,postgres=X/postgres', '4d9e870f64f04ce0f68f70f3e84b52ba',
$a$create function public.dashboard_cards(p_parts text[] default null, p_foc_from date default null, p_foc_to date default null)
 returns json
 language plpgsql
 stable security invoker
 set search_path to 'public', 'pg_temp'
as $function$
declare
  -- 571 (the Owner, 25 Dec 2026: faster pages). The cards the dashboard reads one by one; shape,
  -- rights and failures as in invoice_open, so a card that fails names itself and the others show.
  -- low_stock: the shelves at or under their own limit, warehouses first (the page joined four
  -- whole tables for it).
  c_parts constant text[] := array[
    'transfers_pending', 'approvals_pending', 'summary', 'today', 'products_count', 'warehouses_count',
    'stores_count', 'rentals', 'transfer_alerts', 'customer_sources', 'negative_stock', 'alerts', 'foc_lines',
    'store_names', 'low_stock'];
  v_part text; v_data json; v_error json; v_code text; v_message text;
  v_done text[] := '{}'; v_answers json[] := '{}';
begin
  foreach v_part in array coalesce(p_parts, c_parts) loop
    continue when v_part is null or v_part = any (v_done);
    v_data := null; v_error := null;
    begin
      case v_part
        when 'transfers_pending' then
          v_data := (select to_json(count(*)) from public.transfer_requests x where x.status = 'pending');
        when 'approvals_pending' then
          v_data := (select to_json(count(*)) from public.approval_requests x
                      where x.request_type in ('invoice_refund', 'invoice_cancel', 'adjustment') and x.status = 'pending');
        when 'summary' then v_data := to_json(public.dashboard_summary());
        when 'today' then v_data := to_json(public.dashboard_sales(p_period => 'day'));
        when 'products_count' then v_data := (select to_json(count(*)) from public.products x where x.deleted_at is null);
        when 'warehouses_count' then v_data := (select to_json(count(*)) from public.warehouses x where x.deleted_at is null);
        when 'stores_count' then v_data := (select to_json(count(*)) from public.stores x where x.deleted_at is null);
        when 'rentals' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select x.id, x.status, x.expected_return_date from public.rentals x
             where x.status in ('paid', 'active') order by x.id) t);
        when 'transfer_alerts' then v_data := to_json(public.transfer_receipt_alerts());
        when 'customer_sources' then
          v_data := (select coalesce(json_agg(t), '[]') from public.report_customer_sources(null, null) t);
        when 'negative_stock' then v_data := (select coalesce(json_agg(t), '[]') from public.tiktok_negative_stock_alerts() t);
        when 'alerts' then v_data := to_json(public.dashboard_alerts_summary());
        when 'foc_lines' then
          v_data := (select coalesce(json_agg(t), '[]') from public.report_foc_lines(p_foc_from, p_foc_to, null) t);
        when 'store_names' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select x.id, x.name from public.stores x) t);
        when 'low_stock' then
          v_data := (select coalesce(json_agg(json_build_object('kind', t.kind, 'name', t.name, 'sku', t.sku, 'place', t.place,
                       'current_qty', t.current_qty, 'low_stock_threshold', t.low_stock_threshold) order by t.part, t.id), '[]') from (
            select 'warehouse' as kind, p.name, p.sku, w.name as place, i.current_qty, i.low_stock_threshold, 1 as part, i.id
              from public.warehouse_inventory i join public.products p on p.id = i.product_id
              left join public.warehouses w on w.id = i.warehouse_id
             where i.low_stock_threshold > 0 and i.current_qty <= i.low_stock_threshold
            union all
            select 'store', p.name, p.sku, s.name, i.current_qty, i.low_stock_threshold, 2, i.id
              from public.store_inventory i join public.products p on p.id = i.product_id
              left join public.stores s on s.id = i.store_id
             where i.low_stock_threshold > 0 and i.current_qty <= i.low_stock_threshold) t);
        else raise exception using errcode = '22023', message = 'Unknown part: ' || v_part;
      end case;
    exception when others then
      get stacked diagnostics v_code = returned_sqlstate, v_message = message_text;
      v_data := null; v_error := json_build_object('code', v_code, 'message', v_message);
    end;
    v_done := v_done || v_part;
    v_answers := v_answers || json_build_object('data', v_data, 'error', v_error);
  end loop;
  return (select coalesce(json_object_agg(a.part, a.answer), '{}') from unnest(v_done, v_answers) as a(part, answer));
end
$function$$a$,
'special_page(text[])', 'authenticated=X/postgres,postgres=X/postgres', 'bf3aa6902bd0faa2ea3af37a530d0170',
$a$create function public.special_page(p_parts text[] default null)
 returns json
 language plpgsql
 stable security invoker
 set search_path to 'public', 'pg_temp'
as $function$
declare
  -- 571 (the Owner, 25 Dec 2026: faster pages). Shape, rights and failures as in invoice_open. The
  -- stock of a waiting item was read once for every waiting document, the same product again and
  -- again; here once for each product that waits.
  c_parts constant text[] := array[
    'products', 'products_all', 'sales', 'rentals', 'customers', 'invoices', 'waiting', 'waiting_marks',
    'waiting_availability', 'products_available'];
  v_waiting json; v_docs uuid[]; v_products uuid[]; v_waiting_read boolean := false; v_places jsonb; v_id uuid;
  v_part text; v_data json; v_error json; v_code text; v_message text;
  v_done text[] := '{}'; v_answers json[] := '{}';
begin
  foreach v_part in array coalesce(p_parts, c_parts) loop
    continue when v_part is null or v_part = any (v_done);
    v_data := null; v_error := null;
    begin
      if not v_waiting_read and v_part in ('waiting', 'waiting_marks', 'waiting_availability') then
        select coalesce(json_agg(w), '[]'), array_agg(w.doc_id), array_agg(w.special_product_id)
          into v_waiting, v_docs, v_products from public.special_docs_awaiting_fulfilment() w;
        v_products := array(select distinct p from unnest(v_products) p);
        v_waiting_read := true;
      end if;
      case v_part
        when 'products' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.special_products x where x.deleted_at is null order by x.name) t);
        when 'products_all' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select x.id, x.name, x.product_id from public.special_products x) t);
        when 'sales' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.special_sales x order by x.created_at desc) t);
        when 'rentals' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.rentals x order by x.created_at desc) t);
        when 'customers' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select c.id, c.full_name, c.phone, c.email, c.referred_by from public.customers c
             where c.id in (select s.customer_id from public.special_sales s union select r.customer_id from public.rentals r)) t);
        when 'invoices' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select i.id, i.invoice_no, i.status from public.invoices i
             where i.id in (select s.invoice_id from public.special_sales s
                            union select r.invoice_id from public.rentals r union select r.late_fee_invoice_id from public.rentals r)) t);
        when 'waiting' then v_data := v_waiting;
        when 'waiting_marks' then
          v_data := '[]';
          if v_docs is not null then
            v_data := (select coalesce(json_agg(t), '[]') from public.special_waiting_collected(v_docs) t);
          end if;
        when 'waiting_availability' then
          v_places := '{}';   -- once per product that waits, each with its own error
          foreach v_id in array coalesce(v_products, '{}') loop
            begin
              v_places := v_places || jsonb_build_object(v_id, jsonb_build_object('error', null,
                'data', (select coalesce(jsonb_agg(t), '[]') from public.special_product_availability(v_id) t)));
            exception when others then
              get stacked diagnostics v_code = returned_sqlstate, v_message = message_text;
              v_places := v_places || jsonb_build_object(v_id, jsonb_build_object('data', null,
                'error', jsonb_build_object('code', v_code, 'message', v_message)));
            end;
          end loop;
          v_data := to_json(v_places);
        when 'products_available' then v_data := (select coalesce(json_agg(t), '[]') from public.products_available_as_special() t);
        else raise exception using errcode = '22023', message = 'Unknown part: ' || v_part;
      end case;
    exception when others then
      get stacked diagnostics v_code = returned_sqlstate, v_message = message_text;
      v_data := null; v_error := json_build_object('code', v_code, 'message', v_message);
    end;
    v_done := v_done || v_part;
    v_answers := v_answers || json_build_object('data', v_data, 'error', v_error);
  end loop;
  return (select coalesce(json_object_agg(a.part, a.answer), '{}') from unnest(v_done, v_answers) as a(part, answer));
end
$function$$a$,
'event_view(uuid,text[])', 'authenticated=X/postgres,postgres=X/postgres', '6b9a74572207028ca98c9c1b674e33e6',
$a$create function public.event_view(p_event_id uuid, p_parts text[] default null)
 returns json
 language plpgsql
 stable security invoker
 set search_path to 'public', 'pg_temp'
as $function$
declare
  -- 571 (the Owner, 25 Dec 2026: faster pages). The six reads of an event's guest list; shape,
  -- rights and failures as in invoice_open. The page looks at a part's error code.
  c_parts constant text[] := array['guests', 'extras', 'vip_places', 'entry', 'planning', 'staff_notes'];
  v_part text; v_data json; v_error json; v_code text; v_message text;
  v_done text[] := '{}'; v_answers json[] := '{}';
begin
  foreach v_part in array coalesce(p_parts, c_parts) loop
    continue when v_part is null or v_part = any (v_done);
    v_data := null; v_error := null;
    begin
      case v_part
        when 'guests' then v_data := to_json(public.event_guest_list(p_event_id));
        when 'extras' then v_data := to_json(public.event_web_guest_extras(p_event_id));
        when 'vip_places' then v_data := to_json(public.event_vip_places(p_event_id));
        when 'entry' then v_data := to_json(public.event_entry(p_event_id));
        when 'planning' then v_data := to_json(public.event_planning_list(p_event_id));
        when 'staff_notes' then v_data := to_json(public.event_staff_notes_list(p_event_id));
        else raise exception using errcode = '22023', message = 'Unknown part: ' || v_part;
      end case;
    exception when others then
      get stacked diagnostics v_code = returned_sqlstate, v_message = message_text;
      v_data := null; v_error := json_build_object('code', v_code, 'message', v_message);
    end;
    v_done := v_done || v_part;
    v_answers := v_answers || json_build_object('data', v_data, 'error', v_error);
  end loop;
  return (select coalesce(json_object_agg(a.part, a.answer), '{}') from unnest(v_done, v_answers) as a(part, answer));
end
$function$$a$,
'exchanges_page()', 'authenticated=X/postgres,postgres=X/postgres', '76b81ea5c73c7e6dd5a52d17c9d33966',
$a$create function public.exchanges_page()
 returns json
 language plpgsql
 stable security invoker
 set search_path to 'public', 'pg_temp'
as $function$
declare
  -- 571 (the Owner, 25 Dec 2026: faster pages). Shape, rights and failures as in invoice_open.
  c_parts constant text[] := array['exchanges', 'invoices', 'stores', 'customers'];
  v_part text; v_data json; v_error json; v_code text; v_message text;
  v_done text[] := '{}'; v_answers json[] := '{}';
begin
  foreach v_part in array c_parts loop
    v_data := null; v_error := null;
    begin
      case v_part
        when 'exchanges' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.product_exchanges x order by x.created_at desc) t);
        when 'invoices' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select x.id, x.invoice_no, x.exchange_id, x.instalment_method_id, x.instalment_months
              from public.invoices x where x.is_exchange = true) t);
        when 'stores' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.stores x where x.deleted_at is null and x.is_active = true order by x.name) t);
        when 'customers' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select c.id, c.full_name, c.phone, c.email, c.referred_by from public.customers c
             where c.id in (select e.customer_id from public.product_exchanges e)) t);
      end case;
    exception when others then
      get stacked diagnostics v_code = returned_sqlstate, v_message = message_text;
      v_data := null; v_error := json_build_object('code', v_code, 'message', v_message);
    end;
    v_done := v_done || v_part;
    v_answers := v_answers || json_build_object('data', v_data, 'error', v_error);
  end loop;
  return (select coalesce(json_object_agg(a.part, a.answer), '{}') from unnest(v_done, v_answers) as a(part, answer));
end
$function$$a$,
'report_core()', 'authenticated=X/postgres,postgres=X/postgres', '6320a7047a7a92b8119e18fd1a6cc587',
$a$create function public.report_core()
 returns json
 language plpgsql
 stable security invoker
 set search_path to 'public', 'pg_temp'
as $function$
declare
  -- 571 (the Owner, 25 Dec 2026: faster pages). Every row, however many (the page read them in
  -- pages of 1,000); shape, rights and failures as in invoice_open.
  c_parts constant text[] := array['invoices', 'stores', 'items', 'refunds', 'ledger'];
  v_part text; v_data json; v_error json; v_code text; v_message text;
  v_done text[] := '{}'; v_answers json[] := '{}';
begin
  foreach v_part in array c_parts loop
    v_data := null; v_error := null;
    begin
      case v_part
        when 'invoices' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.invoices x where x.deleted_at is null order by x.id) t);
        when 'stores' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.stores x order by x.id) t);
        when 'items' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select x.id, x.product_id, x.special_product_id, x.quantity, x.line_total, x.line_discount, x.invoice_id, x.line_kind,
                   x.voucher_id, x.promotion_id, x.topup_amount, x.line_voucher_id
              from public.invoice_items x order by x.id) t);
        when 'refunds' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select x.id, x.invoice_id, x.request_id, x.amount, x.credit_returned, x.outcome
              from public.invoice_refunds x order by x.id) t);
        when 'ledger' then
          v_data := (select coalesce(json_agg(t), '[]') from (
            select * from public.invoice_sales_ledger() x order by x.sales_date, x.event_id) t);
      end case;
    exception when others then
      get stacked diagnostics v_code = returned_sqlstate, v_message = message_text;
      v_data := null; v_error := json_build_object('code', v_code, 'message', v_message);
    end;
    v_done := v_done || v_part;
    v_answers := v_answers || json_build_object('data', v_data, 'error', v_error);
  end loop;
  return (select coalesce(json_object_agg(a.part, a.answer), '{}') from unnest(v_done, v_answers) as a(part, answer));
end
$function$$a$];
  v_all text[]; v_def text; v_acl text; f oid; k int; n int; v_name text;
begin
  if current_setting('lock_timeout') <> '5s' then
    raise exception '571: run it in one transaction (begin; this file; commit;). Nothing was changed.'; end if;
  -- everything is as this was tested with
  for j in 1 .. cardinality(c_fn) by 4 loop
    f := to_regprocedure('public.' || c_fn[j]);
    v_def := md5(pg_get_functiondef(f));
    if v_def = c_fn[j+3] then raise exception '571: it, or a part of it, is in already (public.%). Nothing was changed.', c_fn[j]; end if;
    if v_def is distinct from c_fn[j+2] then
      raise exception '571: public.% is not the one this was tested with (md5 %). Nothing was changed.', c_fn[j], coalesce(v_def, 'missing'); end if;
    select string_agg(x::text, ',' order by x::text collate "C") into v_acl from pg_proc p, unnest(p.proacl) x where p.oid = f;
    if v_acl is distinct from c_fn[j+1] then
      raise exception '571: the rights on public.% are not as tested (%). Nothing was changed.', c_fn[j], v_acl; end if;
  end loop;
  for j in 1 .. cardinality(c_new) by 4 loop
    if exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = split_part(c_new[j], '(', 1)) then
      raise exception '571: there is a public.% already. Nothing was changed.', split_part(c_new[j], '(', 1); end if;
  end loop;

  -- the new ones, signed-in people's or the server's own (their rights are said in full)
  for j in 1 .. cardinality(c_new) by 4 loop
    execute c_new[j+3];
    execute format('revoke all on function public.%s from public, anon, authenticated, service_role', c_new[j]);
    execute format('grant execute on function public.%s to %s', c_new[j], case when c_new[j+1] like 'authenticated=%' then 'authenticated' else 'service_role' end);
  end loop;
  -- the ones changed
  for j in 1 .. cardinality(c_fn) by 4 loop
    v_name := split_part(c_fn[j], '(', 1);
    k := array_position(c_text, v_name);
    if k is not null then v_def := c_text[k+1];
    else
      v_def := pg_get_functiondef(to_regprocedure('public.' || c_fn[j])); n := 0;
      for i in 1 .. cardinality(c_part) by 4 loop
        continue when c_part[i] <> v_name;
        if (length(v_def) - length(replace(v_def, c_part[i+2], ''))) / length(c_part[i+2]) <> c_part[i+1]::int then
          raise exception '571: a text to be replaced is not in public.% as often as tested. Nothing was changed.', c_fn[j]; end if;
        v_def := replace(v_def, c_part[i+2], c_part[i+3]); n := n + 1;
      end loop;
      if n = 0 then raise exception '571: nothing to change in public.%. Nothing was changed.', c_fn[j]; end if;
    end if;
    execute v_def;
  end loop;

  -- every function is as it was tested
  v_all := c_fn;
  for j in 1 .. cardinality(c_new) by 4 loop v_all := v_all || array[c_new[j], c_new[j+1], '', c_new[j+2]]; end loop;
  for j in 1 .. cardinality(v_all) by 4 loop
    f := to_regprocedure('public.' || v_all[j]);
    select string_agg(x::text, ',' order by x::text collate "C") into v_acl from pg_proc p, unnest(p.proacl) x where p.oid = f;
    if md5(pg_get_functiondef(f)) is distinct from v_all[j+3] or v_acl is distinct from v_all[j+1] then
      raise exception '571: public.% was not installed as tested (md5 %, rights %). Nothing was changed.', v_all[j], md5(pg_get_functiondef(f)), v_acl; end if;
  end loop;
end $m571$;

-- THE CUSTOMER BOX: the box in which a customer is looked for (invoices, exchanges, rentals, events). It can be left out: without this
-- block 571 is complete, and the app's box reads the table as it does today.
--   It runs with the owner's rights ("security definer") for one reason: under the table's row rule no index may answer a typed text, so
--   every pause in typing read every customer. It gives nobody more than today: it asks first what every list of customers asks
--   (customer_list_guard, 539) and then the row rule's own question ("read customers": an owner, admin, manager or staff member; the
--   record not deleted); at most 50 a call whatever limit is sent; the five columns the box reads today; no statement is put together
--   from what was typed.
do $m571b$
declare
  c_new constant text[] := array[
'customer_picker(text,integer)', 'authenticated=X/postgres,postgres=X/postgres', '4109518d0a9bae5dff538d4fdf34b98c',
$a$create function public.customer_picker(p_query text default null, p_limit integer default 50)
 returns table(id uuid, full_name text, phone text, email text, notes text)
 language plpgsql
 stable security definer
 set search_path to 'public', 'pg_temp'
 set plan_cache_mode to 'force_custom_plan'
as $function$
declare
  -- 571 (the Owner, 25 Dec 2026: faster pages). The customers every picker in the app offers: whose
  -- name, phone, e-mail, notes or record id holds what was typed, by name, at most 50 a call. The
  -- same rows and columns as the picker's own read of the table, which it replaces.
  -- What the owner's rights are needed for: only for the search indexes. Under the table's row rule
  -- no index may serve a typed text (the database cannot know that ilike gives no hidden row away),
  -- so each pause in typing read every customer. So before it reads anything the function asks who
  -- is calling, twice: what every list of customers asks (customer_list_guard, 539), and the
  -- question of the table's own rule ("read customers": one of these four roles, not deleted). A
  -- role added later sees nothing here until it is added there and here.
  c_space constant text := E' \t\n\u000b\f\r\u00a0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200a\u2028\u2029\u202f\u205f\u3000\ufeff';
  v_limit constant integer := least(greatest(coalesce(p_limit, 50), 0), 50);
  v_typed constant text := btrim(coalesce(p_query, ''), c_space);   -- as the browser trims
  v_text constant text := translate(v_typed, ',()', '   ');
  v_like text; v_id uuid; v_digits text; v_phone text; v_national text;
begin
  begin
    perform public.customer_list_guard(v_limit);
  exception when insufficient_privilege then
    return;      -- an Inventory Manager sees no customers: an empty list, as from the table
  end;
  if (public.current_user_role() in ('owner', 'admin', 'manager', 'staff')) is not true then return; end if;

  if v_text <> '' then
    v_like := '%' || replace(v_text, '*', '%') || '%';     -- * stands for any text, as in PostgREST
    if v_text ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then v_id := v_text::uuid; end if;
    -- 418: a phone typed with spaces, dashes, brackets or +65 also matches on its digits.
    if v_typed ~ ('^[0-9+().' || c_space || '-]+$') then
      v_digits := regexp_replace(v_typed, '[^0-9]', '', 'g');
      if length(v_digits) >= 4 then
        v_phone := '%' || v_digits || '%';
        if v_digits ~ '^65[0-9]{8}$' then v_national := '%' || substr(v_digits, 3) || '%'; end if;
      end if;
    end if;
  end if;

  return query
    select c.id, c.full_name, c.phone, c.email, c.notes
      from public.customers c
     where c.deleted_at is null
       and (v_like is null
            or c.full_name ilike v_like or c.phone ilike v_like or c.email ilike v_like or c.notes ilike v_like
            or c.id = v_id or c.phone ilike v_phone or c.phone ilike v_national)
     order by c.full_name
     limit v_limit;
end
$function$$a$];
  v_acl text; f oid;
begin
  if current_setting('lock_timeout') <> '5s' or to_regprocedure('public.invoice_open(uuid,text[])') is null then
    raise exception '571: run the whole file in one transaction (begin; this file; commit;).'; end if;
  execute c_new[4];
  execute format('revoke all on function public.%s from public, anon, authenticated, service_role', c_new[1]);
  execute format('grant execute on function public.%s to authenticated', c_new[1]);
  f := to_regprocedure('public.' || c_new[1]);
  select string_agg(x::text, ',' order by x::text collate "C") into v_acl from pg_proc p, unnest(p.proacl) x where p.oid = f;
  if md5(pg_get_functiondef(f)) is distinct from c_new[3] or v_acl is distinct from c_new[2] then
    raise exception '571: public.% was not installed as tested (md5 %, rights %).', c_new[1], md5(pg_get_functiondef(f)), v_acl; end if;
end $m571b$;

-- THE TABLES, last of all: from the moment 571 holds these five to the end of the transaction nobody can save to them (reading goes on),
-- so whatever does not need their indexes comes before. It takes the five at once or none of them: a try that finds somebody saving gives
-- back what it had and comes again a moment later. So it never waits for a save while a save waits for it.
do $m571t$
declare
  c_index constant text[] := array[  -- 5. the indexes: the name, how it is made
-- the Customers list and the customer box in the order of the names
'idx_customers_full_name',
$i$create index idx_customers_full_name on public.customers (full_name) where deleted_at is null$i$,
-- the visit rule's two questions to the Audit Log
'idx_audit_logs_survey_edited',
$i$create index idx_audit_logs_survey_edited on public.audit_logs (record_id, created_at)
 where table_name = 'health_surveys' and action = 'survey_particulars_edited'$i$,

'idx_audit_logs_survey_reviewed',
$i$create index idx_audit_logs_survey_reviewed on public.audit_logs (record_id, created_at)
 where table_name = 'health_surveys' and action = 'health_survey_reviewed'
   and coalesce(nullif(btrim(new_data->>'acidity'), ''), nullif(btrim(new_data->>'condition'), ''), nullif(btrim(new_data->>'recommendation'), ''), nullif(btrim(new_data->>'health_goals'), '')) is not null$i$,
-- the event websites' stored answers that are to be emptied
'idx_event_web_requests_answer_due',
$i$create index idx_event_web_requests_answer_due on public.event_web_requests (received_at) where response is not null$i$,
-- sign-ups: the records of one name, whose phone is looked at next (of every record: only then the planner learns how few share a
-- name; one of the unreadable phones alone takes ten times as long to build, while saves wait), and the few phones of digits only
-- that cannot be read. As with the indexes by phone and by email: a migration that changes normalize_customer_match_name or
-- normalize_customer_phone has to rebuild the ones made from it (reindex)
'idx_customers_match_name',
$i$create index idx_customers_match_name on public.customers (public.normalize_customer_match_name(full_name))$i$,

'idx_customers_unread_phone_digits',
$i$create index idx_customers_unread_phone_digits on public.customers (id)
 where deleted_at is null and phone ~ '^[\s().0-9-]+$' and public.normalize_customer_phone(phone) is null$i$,
-- customers by where they heard of Energia, and those without it since a date (Dashboard, Reports)
'idx_customers_source_live',
$i$create index idx_customers_source_live on public.customers (source_option_id, created_at) where deleted_at is null$i$,
-- an invoice's stock movements
'idx_stock_movements_invoice',
$i$create index idx_stock_movements_invoice on public.stock_movements (invoice_id) where invoice_id is not null$i$,
-- what was given back of a sale (an opened invoice asks it for every movement), and the requests about one invoice
'idx_stock_movements_reversed',
$i$create index idx_stock_movements_reversed on public.stock_movements (reversed_sale_id) where reversed_sale_id is not null$i$,

'idx_approval_requests_record',
$i$create index idx_approval_requests_record on public.approval_requests (related_record_id)$i$];
  c_tidy constant text[] := array['autovacuum_analyze_scale_factor=0', 'autovacuum_analyze_threshold=25', 'autovacuum_vacuum_scale_factor=0', 'autovacuum_vacuum_threshold=100', 'autovacuum_vacuum_insert_scale_factor=0', 'autovacuum_vacuum_insert_threshold=200'];  -- 6. customers
  c_tables constant text[] := array['customers', 'audit_logs', 'event_web_requests', 'stock_movements', 'approval_requests'];
begin
  if current_setting('lock_timeout') <> '5s' or to_regprocedure('public.invoice_open(uuid,text[])') is null then
    raise exception '571: run the whole file in one transaction (begin; this file; commit;).'; end if;
  for j in 1 .. cardinality(c_index) by 2 loop
    if to_regclass('public.' || c_index[j]) is not null then raise exception '571: there is an index % already. Nothing was changed.', c_index[j]; end if;
  end loop;
  if (select reloptions from pg_class where oid = 'public.customers'::regclass) is not null then
    raise exception '571: public.customers has settings of its own already. Nothing was changed.'; end if;
  -- their pages are fetched now, so that nobody waits for the disk later
  for j in 1 .. cardinality(c_tables) loop execute format('select count(ctid) from public.%I', c_tables[j]); end loop;

  for i in 1 .. 60 loop  -- about 15 seconds
    begin
      lock table public.customers, public.audit_logs, public.event_web_requests, public.stock_movements, public.approval_requests in share mode nowait;
      exit;
    exception when lock_not_available then
      if i = 60 then raise exception '571: people are saving just now. Nothing was changed. Run it again in a quiet minute.'; end if;
    end;
    perform pg_sleep(0.25);
  end loop;
  perform set_config('m571.held_since', clock_timestamp()::text, true);  -- how long saves waited: the go-live tells it
  execute 'alter table public.customers set (' || array_to_string(c_tidy, ', ') || ')';
  for j in 1 .. cardinality(c_index) by 2 loop execute c_index[j+1]; end loop;
end $m571t$;
