-- Undoes supabase/571_faster_reads.sql: the 24 functions are 570's again, the 12 new ones, the 10 indexes and the settings of
-- public.customers are gone. Every answer stays the same; the pages take as long as before. The app needs nothing: a page asks one
-- by one where a new function is missing. No row changes.
-- In ONE transaction (begin; this file; commit;). It refuses, changing nothing, if 571 is not in or one of its functions was changed
-- after it. If it says that people are reading or saving just now, nothing was changed either: run it again.
-- undo-571-production.sql does this and takes the 571 line out of supabase_migrations.schema_migrations as well; with this file alone
-- that line stays, so take it out too.
set local lock_timeout = '5s';
do $undo571$
declare
  c_fn constant text[] := array[  -- the functions changed: each, its rights, 571's, 570's
    'customer_email_match_key(text)', 'postgres=X/postgres,service_role=X/postgres',
      'd0b400422945fbf7d0855d2d02cbe7a1', 'be468815c9626fff1728e2cfcd484b66',
    'customer_centre_visit_days()', 'postgres=X/postgres,service_role=X/postgres',
      'cc9d20815c3552ac92b262d970c15935', '072c5d13b08f3ae38e807d78b7ded237',
    'search_customers(text,text,integer,integer,text,date,date)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      'c2e8f89a4bc8ee4e0e08e6d020bc693d', '3b6a141bc8926014d3f59dac7ade9474',
    'customer_survey_overview(text,text,integer,integer)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      'afe522899d2f9dfa3c252d4c8b6b9fbd', '8c9bf41607f11e23d239c69f68e32da1',
    'commission_reporting_rows()', 'postgres=X/postgres,service_role=X/postgres',
      'f36f08fc61692342ac33b1706ac4fada', '6b45fcaf05147f7d2fb125475fb5f91e',
    'affiliate_directory()', 'postgres=X/postgres,service_role=X/postgres',
      '17c4d8139825790b1a572c7eaefed132', '7af385e7af65960a4c57dedd2add8f50',
    'affiliate_signup_candidates(uuid,text,text,text)', 'postgres=X/postgres,service_role=X/postgres',
      '78801914dc4c21f239819018eb0928d0', 'b1fb9da397bfc2293e39ee6d95d3d229',
    'affiliate_signup_matches_open()', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '02696be35ae6f42b840f0dcb29a977e1', '0498bbfaa7c4d723ac32cbb96e2c1c00',
    'health_survey_holds_list()', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      'c1b678d9fb0042887bd44855f35936d9', '4a025762a75770f930418bf850a22cb3',
    'event_web_guest_extras(uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '61cb7d09a36700d3af7e5bed9b64a397', '96e8c035abc6bd211267fa8f58cf9a36',
    'event_web_referral_note(uuid)', 'postgres=X/postgres,service_role=X/postgres',
      '9021faec374c411b4fe6662f21cd99d5', 'f39139465ab5cbca675e7998e24252dd',
    'event_guest_list(uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      'b18c76dd55ef0b798a8a732fd7ec8cb6', 'c9725e5abe7e7daea3ccbe079f335641',
    'calcom_customer_bookings(uuid[],date)', 'postgres=X/postgres,service_role=X/postgres',
      '939c3712cbd0c44e0f647d272cb8fc00', 'a664ca4e17030d4c4ad48a6f1adc1a3e',
    'invoice_sales_ledger()', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '4daf6a60fda5a2c7be03d71fadc0d0d5', '85d2b994005b627c7244187ab2e339a0',
    'dashboard_sales(text,date,date,uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '2b56dcc8dff0086da96083a586e6456e', 'e47643788cef65923dc63172aea41113',
    'dashboard_sales_by_store(text,date,date)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '070d9bfb9b41b61b70e53710b360ca9a', '3b18dd4f7ad27a933d55469c161ec884',
    'dashboard_summary()', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '553646a1397d1701f76a90cbd76345f2', '66a5194f7d4a05803e63fe8323621ee0',
    'dashboard_alerts_summary()', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      'd445368dee8a4de22bdac2b8dc865f72', 'ad0820d8bb29160e8289dca4dee6479f',
    'transfer_receipt_alerts()', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '20647d58970fbb74907e4ea543e0b41a', '9a51c9c3290d73bd3f4c6904b9dde63d',
    'invoice_list_page(text,text,text,date,date,uuid,text,text,integer,integer)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '4e4a286cef1a615a6e70a62aa4ac9261', '85fd51284e63800d0828821929fe9385',
    'therapy_customer_summary(text,integer,integer,boolean)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      'd3ed74b548ff7b499e645dd331cf7a09', '4b847d7c6b5d79abb76ce280f442c53f',
    'customer_credit_balances(uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '2fda027759bacad1db38eb0888717a14', '25dcbdb5432a66bdcedd4bfa413cc2c8',
    'stock_history_options(text,text,integer)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '2ad64eade7f534f1a05772eb5aeab2a4', '152d825c64c76e83d2e91eaddd5df05e',
    'stock_history_transfer(uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '36cf52df8981abab5e60dad77e7856c6', 'ad6c9850d00ab7a22c9fd182a59e11aa'];
  c_text constant text[] := array[  -- the ones put back whole, as 570 left them
'customer_centre_visit_days',
$a$CREATE OR REPLACE FUNCTION public.customer_centre_visit_days()
 RETURNS TABLE(customer_id uuid, survey_id uuid, visit_kind text, visit_on date, submitted_at timestamp with time zone, sent_on date)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 398: THE rule for "visited the centre" and its date (the Owner, 6 Oct
  -- 2026); 404 moved it here from customer_centre_visits, unchanged, so the
  -- rule is written in one place. customer_centre_visits picks each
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
     where hs.customer_id is not null
       and ((hs.source = 'public_form' and sl.id is not null) or hs.source = 'consultant')
  ),
  w as (
    -- What staff wrote beside a survey, by Singapore day: consultant notes
    -- with text or an attachment, and attached files.
    select n.survey_id, (n.created_at at time zone 'Asia/Singapore')::date as on_day
      from public.consultant_notes n
     where n.survey_id is not null
       and (coalesce(nullif(btrim(n.acidity_result), ''), nullif(btrim(n.health_goals), ''),
                     nullif(btrim(n.remarks_condition), ''), nullif(btrim(n.remarks_recommendation), '')) is not null
            or (jsonb_typeof(n.attachments) = 'array' and jsonb_array_length(n.attachments) > 0))
    union all
    select f.survey_id, (f.uploaded_at at time zone 'Asia/Singapore')::date
      from public.health_survey_attachments f
     where f.survey_id is not null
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
'search_customers',
$a$CREATE OR REPLACE FUNCTION public.search_customers(p_query text DEFAULT NULL::text, p_source text DEFAULT NULL::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0, p_visited text DEFAULT NULL::text, p_visit_from date DEFAULT NULL::date, p_visit_to date DEFAULT NULL::date)
 RETURNS TABLE(id uuid, full_name text, first_name text, last_name text, phone text, email text, address text, notes text, is_active boolean, created_at timestamp with time zone, referred_by uuid, is_referrer boolean, date_of_birth date, gender text, gender_other text, occupation text, source_option_id uuid, source_label text, source_details text, first_visit_on date, total_count bigint)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 539 (security audit of 17 Nov 2026, M13; the user, 25 Nov 2026): an Inventory Manager gets no
  -- customer list, and anyone but an Owner or a Manager at most 50 customers a call (they page on).
  select public.customer_list_guard(p_limit);
  -- 398: the Customers page's list and its Excel exports, as 125/126 left
  -- it, plus the first visit (customer_centre_visits, the Owner's rule of 6
  -- Oct 2026): p_visited 'visited' or 'not_visited' (anything else: all),
  -- p_visit_from / p_visit_to on the first visit date, both ends included
  -- (a date leaves out those who never visited). Rows only for a staff
  -- login, as the customers table's own read policy.
  with q as (
    select nullif(trim(coalesce(p_query,'')),'') as term,
           public.current_user_role() is not null as staff,
           -- 418: a phone typed with spaces, dashes or "+65" (CUSTOMERS-11).
           -- Phones are stored as +<digits>, so a search made only of phone
           -- characters, with 4 digits or more, also matches on its digits.
           -- "+65" and 8 digits also matches the 8 digits alone (a number
           -- stored without its country code).
           d.digits,
           case when d.digits ~ '^65[0-9]{8}$' then substr(d.digits, 3) end as national,
           -- 418: a customer's record id finds them (the phone review list
           -- names customers with no customer number by their id).
           case when trim(coalesce(p_query, '')) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
                then trim(p_query)::uuid end as term_id
      from (select case when trim(coalesce(p_query, '')) ~ '^[0-9+().[:space:]-]+$'
                         and length(regexp_replace(p_query, '[^0-9]', '', 'g')) >= 4
                        then regexp_replace(p_query, '[^0-9]', '', 'g') end as digits) d
  ),
  visits as (
    select v.customer_id, v.first_visit_on from public.customer_centre_visits() v
  ),
  matched as (
    select c.*, vs.first_visit_on as visit_on
      from public.customers c
      cross join q
      left join visits vs on vs.customer_id = c.id
     where q.staff
       and c.deleted_at is null
       and (p_source is null or p_source = ''
            or (p_source = '__none' and c.source_option_id is null)
            or (p_source <> '__none' and c.source_option_id = nullif(p_source,'')::uuid))
       and (q.term is null
            or c.full_name ilike '%' || q.term || '%'
            or c.id = q.term_id
            or c.phone     ilike '%' || q.term || '%'
            or c.phone     like '%' || q.digits || '%'
            or c.phone     like '%' || q.national || '%'
            or c.email     ilike '%' || q.term || '%'
            or c.notes     ilike '%' || q.term || '%'
            or exists (select 1 from public.customer_phone_history h
                        where h.customer_id = c.id
                          and (h.phone ilike '%' || q.term || '%'
                               or regexp_replace(h.phone, '[^0-9]', '', 'g') like '%' || q.digits || '%'
                               or regexp_replace(h.phone, '[^0-9]', '', 'g') like '%' || q.national || '%')))
       and (case coalesce(p_visited, '')
              when 'visited' then vs.first_visit_on is not null
              when 'not_visited' then vs.first_visit_on is null
              else true end)
       and (p_visit_from is null or vs.first_visit_on >= p_visit_from)
       and (p_visit_to is null or vs.first_visit_on <= p_visit_to)
  )
  select m.id, m.full_name, m.first_name, m.last_name, m.phone, m.email, m.address, m.notes,
         m.is_active, m.created_at, m.referred_by,
         -- 418: "Is Referrer": has referred someone (a customer not deleted)
         -- or is an affiliate. The stored flag was set on every save from the
         -- Customers page, so it said nothing.
         (exists (select 1 from public.customers d where d.referred_by = m.id and d.deleted_at is null)
          or exists (select 1 from public.customer_affiliates a
                      where a.customer_id = m.id and a.deleted_at is null)),
         m.date_of_birth, m.gender::text, m.gender_other, m.occupation,
         m.source_option_id, m.source_label, m.source_details,
         m.visit_on,
         count(*) over () as total_count
    from matched m
   -- 409: most customers share an import timestamp, so the id settles the
   -- order: every page and every export is then one slice of one list.
   order by m.created_at desc, m.id desc
   limit greatest(coalesce(p_limit, 50), 1)
  offset greatest(coalesce(p_offset, 0), 0)
$function$$a$,
'customer_survey_overview',
$a$CREATE OR REPLACE FUNCTION public.customer_survey_overview(p_query text DEFAULT NULL::text, p_filter text DEFAULT 'all'::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
 RETURNS TABLE(customer_id uuid, full_name text, phone text, email text, survey_id uuid, survey_no text, source text, remarks_condition text, remarks_recommendation text, submitted_at timestamp with time zone, reviewed_at timestamp with time zone, remark_count bigint, last_remark_at timestamp with time zone, total_count bigint)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select public.require_active_staff('{owner,admin,manager,staff}');  -- 406: active staff only; 419: not Inventory Managers (health data)
  -- 539 (security audit of 17 Nov 2026, M13): at most 50 a call but for an Owner or a Manager
  -- (who keep 200, below).
  select public.customer_list_guard(p_limit);
  with base as (
    select c.id, c.full_name, c.phone, c.email,
           hs.id as survey_id, hs.survey_no, hs.source,
           hs.remarks_condition, hs.remarks_recommendation,
           hs.submitted_at, hs.reviewed_at,
           (select count(*) from public.customer_remarks r where r.customer_id = c.id) as remark_count,
           (select max(r.created_at) from public.customer_remarks r where r.customer_id = c.id) as last_remark_at
      from public.customers c
      left join public.health_surveys hs on hs.customer_id = c.id
     where c.deleted_at is null
       and (nullif(trim(coalesce(p_query,'')),'') is null
            or c.full_name ilike '%' || trim(p_query) || '%'
            or c.phone     ilike '%' || trim(p_query) || '%'
            -- 418: a phone typed with spaces, dashes or "+65" matches on its
            -- digits, as in search_customers (CUSTOMERS-11).
            or (trim(coalesce(p_query, '')) ~ '^[0-9+().[:space:]-]+$'
                and length(regexp_replace(p_query, '[^0-9]', '', 'g')) >= 4
                and (c.phone like '%' || regexp_replace(p_query, '[^0-9]', '', 'g') || '%'
                     or (regexp_replace(p_query, '[^0-9]', '', 'g') ~ '^65[0-9]{8}$'
                         and c.phone like '%' || substr(regexp_replace(p_query, '[^0-9]', '', 'g'), 3) || '%')))
            or c.email     ilike '%' || trim(p_query) || '%'
            or hs.survey_no ilike '%' || trim(p_query) || '%')
  ),
  filtered as (
    select * from base
     where case coalesce(p_filter,'all')
             when 'with_survey' then survey_id is not null
             when 'no_survey'   then survey_id is null
             when 'with_remarks' then remark_count > 0
             else true end
  )
  select f.id, f.full_name, f.phone, f.email, f.survey_id, f.survey_no, f.source,
         f.remarks_condition, f.remarks_recommendation, f.submitted_at, f.reviewed_at,
         f.remark_count, f.last_remark_at,
         count(*) over () as total_count
    from filtered f
   -- 409: names repeat, so the customer and the survey settle the order.
   order by (f.survey_id is null), coalesce(f.last_remark_at, f.submitted_at) desc nulls last, f.full_name,
            f.id, f.survey_id
   limit least(greatest(coalesce(p_limit,50),1), 200)  -- 406: at most 200 a page
  offset greatest(coalesce(p_offset,0),0)
$function$$a$,
'commission_reporting_rows',
$a$CREATE OR REPLACE FUNCTION public.commission_reporting_rows()
 RETURNS SETOF commissions
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 -- 425: what was paid out of each commission is added up in one pass over
 -- the allocations, not once for each commission. The rows are as before.
 with al as(select a.commission_id,sum(a.amount) amount from public.commission_payout_allocations a group by a.commission_id),
 c as(select c.*,coalesce(al.amount,
  case when c.status='paid' then c.commission_amount else 0 end) paid_amount from public.commissions c left join al on al.commission_id=c.id),
 parts as(select c,to_jsonb(c)-'paid_amount' base,v.amount,v.status from c cross join lateral(
  select c.paid_amount amount,'paid'::text status where c.status in ('paid','earned') and c.paid_amount<>0
  union all select c.commission_amount-c.paid_amount,'earned' where c.status in ('paid','earned') and c.commission_amount<>c.paid_amount
  union all select c.commission_amount,c.status::text where c.status not in ('paid','earned')) v)
 select (jsonb_populate_record(null::public.commissions,base||jsonb_build_object('commission_amount',amount,'status',status,
  'payout_id',case when status='paid' then base->>'payout_id' end))).* from parts
$function$$a$,
'health_survey_holds_list',
$a$CREATE OR REPLACE FUNCTION public.health_survey_holds_list()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_rows jsonb;
begin
  -- 433: the QR forms waiting for staff, oldest first, with what the person
  -- typed and the customers the form may belong to: those it was held for
  -- (whoever had its phone or its email's inbox, or the several whose name
  -- matched), and whoever has the phone or the email now. Any active staff
  -- who may open health surveys (not inventory managers), as
  -- health_survey_detail.
  perform public.require_active_staff('{owner,admin,manager,staff}');
  -- Every customer's email as compared, worked out once for the whole list.
  with keys as materialized (
    select x.id, public.customer_email_match_key(x.email) as k
      from public.customers x
     where x.deleted_at is null and x.email is not null)
  select coalesce(jsonb_agg(jsonb_build_object(
      'survey_id', s.id, 'survey_no', s.survey_no, 'submitted_at', s.submitted_at,
      'store_name', (select st.name from public.stores st where st.id = s.store_id),
      'event_name', s.event_name,
      'full_name', s.full_name, 'date_of_birth', s.date_of_birth, 'sex', s.sex,
      'phone', s.phone, 'email', s.email, 'occupation', s.occupation, 'source_label', s.source_label,
      'reason', h.reason, 'held_at', h.held_at,
      'candidates', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'customer_id', c.id, 'full_name', c.full_name, 'phone', c.phone, 'email', c.email,
                 'date_of_birth', c.date_of_birth, 'created_at', c.created_at,
                 'deleted', c.deleted_at is not null,
                 'phone_matches', coalesce(public.normalize_customer_phone(c.phone) = h.typed_phone, false),
                 'email_matches', coalesce(public.customer_email_match_key(c.email) = public.customer_email_match_key(h.typed_email), false),
                 'name_matches', coalesce(public.normalize_customer_match_name(c.full_name) = public.normalize_customer_match_name(s.full_name)
                                          or public.customer_names_match(c.full_name, s.full_name), false),
                 'survey_no', (select x.survey_no from public.health_surveys x where x.customer_id = c.id),
                 -- 419 (Q10): that survey is a consultant's record they have
                 -- not signed, so it can take this form's answers.
                 'survey_takes_form', (select x.source = 'consultant' and x.signature_data is null
                                         from public.health_surveys x where x.customer_id = c.id))
               order by c.created_at)
          from public.customers c
         where c.id in (select unnest(h.candidate_customer_ids)
                        union
                        select x.id from public.customers x
                         where x.deleted_at is null and public.normalize_customer_phone(x.phone) = h.typed_phone
                        union
                        select keys.id from keys where keys.k = public.customer_email_match_key(h.typed_email))), '[]'::jsonb)
    ) order by h.held_at), '[]'::jsonb)
    into v_rows
    from public.health_survey_holds h
    join public.health_surveys s on s.id = h.survey_id
   where h.resolved_at is null and s.customer_id is null;
  return v_rows;
end $function$$a$,
'event_web_guest_extras',
$a$CREATE OR REPLACE FUNCTION public.event_web_guest_extras(p_event_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare s public.event_web_settings%rowtype; v_access boolean; v_vh jsonb; v_dbl uuid[];
begin
  perform public.require_active_staff();
  if not public.event_can_run(p_event_id) then
    raise exception 'You do not have access to this event' using errcode = '42501'; end if;
  select * into s from public.event_web_settings where event_id = p_event_id;
  if not found then
    return jsonb_build_object('settings', null, 'guests', '[]'::jsonb, 'holds', '[]'::jsonb, 'gift_choices', '[]'::jsonb,
                              'vip_doubles', '[]'::jsonb,
                              'can_close_holds', public.is_owner_or_manager(), 'can_undo_gifts', public.is_owner_or_manager());
  end if;
  v_access := public.user_has_store_access(s.store_id);
  -- 436 round 8 (the owner, 21 Oct 2026: P1): the VIP payments customers hold (paid or
  -- waiting); a customer with two is flagged (one to refund) and counted once.
  select coalesce(jsonb_agg(to_jsonb(h)), '[]'::jsonb) into v_vh from public.event_vip_holders(p_event_id) h;
  select coalesce(array_agg(d.customer_id), '{}'::uuid[]) into v_dbl
    from (select h.customer_id from jsonb_to_recordset(v_vh) h(customer_id uuid)
           group by h.customer_id having count(*) > 1) d;
  return jsonb_build_object(
    'settings', jsonb_build_object('store_id', s.store_id,
                  'store_name', (select st.name from public.stores st where st.id = s.store_id),
                  'vip_option_id', s.vip_option_id, 'mode', s.mode, 'code', s.code, 'venue', s.venue,
                  'site_url', substring(s.sync_url from '^(https://[^/]+)'), 'gift_store_access', v_access),
    'guests', coalesce((
      select jsonb_agg(x.j) from (
        -- website people: their free and VIP records
        select jsonb_build_object('guest_id', g.id, 'person_id', p.id, 'website', true, 'is_test', p.is_test,
                 'registration_id', r.registration_id, 'position', p.position, 'group_size', r.people_count,
                 'parked', g.id = p.free_guest_id and g.status = 'cancelled' and coalesce(g.cancelled_reason, '') like 'Upgraded to VIP%',
                 'vip', public.event_web_person_vip_state(p.id),
                 'vip_guest', g.id = p.vip_guest_id,
                 'vip_double', coalesce(p.customer_id = any (v_dbl), false),
                 -- 564: a VIP upgrade of their website Standard ticket, sold by staff, has no order; the entry fee's is not VIP's.
                 'vip_invoice_no', case when v_access then coalesce(
                                     (select i.invoice_no from public.event_guests vu join public.invoices i on i.id = vu.invoice_id
                                       where vu.id = p.vip_guest_id and vu.upgrade_of is not null),
                                     (select i.invoice_no from public.event_vip_order_people op
                                     join public.event_vip_orders o on o.id = op.order_ref join public.invoices i on i.id = op.invoice_id
                                    where op.person_id = p.id and o.status = 'invoiced' and op.ticket <> 'standard' order by o.created_at desc limit 1)) end,
                 'vip_waiting', (select o.provider from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                                  where op.person_id = p.id and o.status in ('recorded', 'needs_review') and op.ticket <> 'standard' order by o.created_at desc limit 1),
                 -- 444 (the owner, 21 Oct 2026): an online payment started and not paid: a HitPay
                 -- checkout still open that HitPay has reported no payment for (until expires_at; people: how
                 -- many it is for, all of whom it closes for)
                 'vip_checkout', (select jsonb_build_object('order_id', o.order_id,
                                           'opened_at', coalesce(o.checkout_opened_at, o.created_at), 'expires_at', o.expires_at,
                                           'people', o.quantity)
                                    from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                                   where op.person_id = p.id and o.status = 'pending' and o.provider = 'hitpay' and o.expires_at > now()
                                     and o.hitpay_payment_id is null and o.hitpay_payment_request_id is null and o.paid_at is null
                                     and o.amount_paid_cents is null and op.ticket <> 'standard'  -- 564
                                   order by o.expires_at desc limit 1),
                 'hold', case when p.match = 'held' then jsonb_build_object('reason', p.hold_reason, 'held_at', p.created_at) end,
                 'closed', p.match = 'closed',
                 -- 449 (the owner, 22 Oct 2026): on their free record while they wait for staff after
                 -- signing up again once taken off the list (To match: put back, or closed)
                 'signed_up_again', case when g.id = p.free_guest_id and p.match <> 'closed' and not p.is_test
                                          and p.signed_up_again_at is not null and p.signed_up_again_resolved_at is null
                                          and g.status = 'cancelled' and coalesce(g.cancelled_reason, '') not like 'Upgraded to VIP%'
                                          and p.signed_up_again_at >= coalesce(g.cancelled_at, '-infinity'::timestamptz)
                                          and not exists (select 1 from public.event_guests vg
                                                           where vg.id = p.vip_guest_id and vg.status = 'registered')
                                    then jsonb_build_object('held_at', p.signed_up_again_at, 'days', to_jsonb(p.signed_up_again_days)) end,
                 'match', p.match,
                 'typed_email', p.email,
                 'referral', case when r.referral_state <> 'none' then jsonb_build_object('code', r.referral_code,
                               'state', r.referral_state, 'outcome', p.referral_outcome,
                               'affiliate_name', (select c.full_name from public.customers c where c.id = r.referrer_customer_id),
                               'note', public.event_web_referral_note(p.id)) end,
                 -- 526 (security audit of 17 Nov 2026, L11; the user, 18 Nov 2026): the list carries no
                 -- one's VIP link token any more (every staff login that can run the event could read
                 -- them all). vip_link_ready says "Copy VIP link" may be offered (not closed, not VIP, a
                 -- token); the page asks event_web_vip_link for one person's token per click, which
                 -- writes an Audit Log row. upgrade_token stays, always null, so an older page simply
                 -- hides its button.
                 'upgrade_token', null,
                 'vip_link_ready', coalesce(p.match <> 'closed' and public.event_web_person_vip_state(p.id) in ('none', 'refunded')
                                            and p.upgrade_token is not null, false),
                 'gift', (select jsonb_build_object('gift_id', gf.id, 'product_id', gf.product_id, 'product_name', pr.name,
                             'use_no', gf.use_no, 'day', gf.day, 'given_at', gf.given_at, 'given_by_name', gb.full_name)
                            from public.event_vip_gifts gf join public.products pr on pr.id = gf.product_id
                            left join public.profiles gb on gb.id = gf.given_by
                           where gf.guest_id = g.id and gf.undone_at is null)) as j
          from public.event_registration_people p
          join public.event_registrations r on r.id = p.registration_ref
          join public.event_guests g on g.id in (p.free_guest_id, p.vip_guest_id)
         where p.event_id = p_event_id
        union all
        -- VIP tickets sold at the counter
        select jsonb_build_object('guest_id', g.id, 'person_id', null, 'website', false, 'is_test', false,
                 'registration_id', null, 'position', null, 'group_size', null, 'parked', false,
                 'vip', case when i.deleted_at is not null or i.status::text in ('cancelled', 'refunded') then 'refunded'
                             when i.status::text in ('paid', 'completed_foc') then 'paid' else 'pending' end,
                 'vip_guest', true, 'vip_invoice_no', case when v_access then i.invoice_no end, 'vip_waiting', null,
                 'vip_double', coalesce(g.customer_id = any (v_dbl), false),
                 'hold', null, 'closed', false, 'match', null, 'typed_email', null, 'referral', null, 'upgrade_token', null,
                 'vip_link_ready', false, -- 526: a VIP sold at the counter has no VIP link
                 'gift', (select jsonb_build_object('gift_id', gf.id, 'product_id', gf.product_id, 'product_name', pr.name,
                             'use_no', gf.use_no, 'day', gf.day, 'given_at', gf.given_at, 'given_by_name', gb.full_name)
                            from public.event_vip_gifts gf join public.products pr on pr.id = gf.product_id
                            left join public.profiles gb on gb.id = gf.given_by
                           where gf.guest_id = g.id and gf.undone_at is null))
          from public.event_guests g
          left join public.invoices i on i.id = g.invoice_id
         where g.event_id = p_event_id and g.source = 'ticket' and g.ticket_option_id = s.vip_option_id
           and not exists (select 1 from public.event_registration_people p where p.vip_guest_id = g.id)) x), '[]'::jsonb),
    -- The customers a held person may be: those they were held for (425's
    -- holders, old numbers included, read once at registration), and whoever
    -- has their phone or their email's inbox now (as 433's list). 439 (the
    -- owner, 21 Oct 2026, answer 1): one a merge has since retired is listed
    -- as the record that kept it (event_web_kept_customer, along a chain),
    -- with the retired record it stands for (merged_from).
    'holds', coalesce((
      with keys as materialized (
        select x.id, public.customer_email_match_key(x.email) as k
          from public.customers x where x.deleted_at is null and x.email is not null)
      select jsonb_agg(jsonb_build_object('person_id', p.id, 'guest_id', p.free_guest_id, 'registration_id', r.registration_id,
               'position', p.position, 'group_size', r.people_count,
               -- 449 (the owner, 22 Oct 2026): someone staff took off the list who signed up again waits here
               -- too (reason signed_up_again, unless they also wait to be matched), until put back or closed
               'held_at', case when p.match = 'held' then p.created_at else p.signed_up_again_at end,
               'reason', case when p.match = 'held' then p.hold_reason else 'signed_up_again' end,
               'full_name', p.full_name, 'phone', p.phone, 'phone_norm', p.phone_norm, 'email', p.email, 'days', to_jsonb(p.days),
               'referral_note', public.event_web_referral_note(p.id),
               'signed_up_again', case when again.open then jsonb_build_object('held_at', p.signed_up_again_at,
                                    'days', to_jsonb(p.signed_up_again_days), 'removed_reason', fg.cancelled_reason,
                                    'removed_at', fg.cancelled_at) end,
               'vip_waiting', exists (select 1 from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                                       where op.person_id = p.id and o.status in ('recorded', 'needs_review', 'pending')),
               -- round 8: a VIP payment of theirs (paid, or a transfer sent) waits for the match
               'vip_payment', exists (select 1 from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                                       where op.person_id = p.id and o.status in ('recorded', 'needs_review')),
               -- 564: what that payment buys them ('standard': the entry fee alone); on_list: whether they are on the guest
               -- list while they wait (someone whose entry fee was taken online is not, until they are matched)
               'payment_ticket', (select op.ticket from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                                   where op.person_id = p.id and o.status in ('recorded', 'needs_review') order by o.created_at desc limit 1),
               'on_list', public.event_web_place(p.id) is not null,
               -- 444 (the owner, 21 Oct 2026): an online payment started and not paid (a HitPay checkout
               -- still open that HitPay has reported no payment for): it does not stop them being closed
               -- (it closes with them, for everyone on it: people)
               'vip_checkout', (select jsonb_build_object('order_id', o.order_id,
                                         'opened_at', coalesce(o.checkout_opened_at, o.created_at), 'expires_at', o.expires_at,
                                         'people', o.quantity)
                                  from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                                 where op.person_id = p.id and o.status = 'pending' and o.provider = 'hitpay' and o.expires_at > now()
                                   and o.hitpay_payment_id is null and o.hitpay_payment_request_id is null and o.paid_at is null
                                   and o.amount_paid_cents is null
                                 order by o.expires_at desc limit 1),
               'candidates', case when p.match <> 'held' then '[]'::jsonb else coalesce((
                 select jsonb_agg(jsonb_build_object('customer_id', c.id, 'full_name', c.full_name, 'phone', c.phone,
                          'email', c.email, 'created_at', c.created_at,
                          'phone_matches', coalesce(public.normalize_customer_phone(c.phone) = p.phone_norm, false)
                                           or (public.normalize_customer_phone(c.phone) is null and c.id = any (p.candidate_customer_ids)
                                               and p.hold_reason in ('phone_in_use', 'phone_and_email_in_use')),
                          'email_matches', coalesce(public.customer_email_match_key(c.email) = public.customer_email_match_key(p.email), false),
                          'name_matches', coalesce(public.normalize_customer_match_name(c.full_name) = public.normalize_customer_match_name(p.full_name)
                                                   or public.customer_names_match(c.full_name, p.full_name), false),
                          -- round 8: already a guest of this event: their days, and each VIP payment
                          -- they hold (paid with its invoice, or waiting)
                          'guest', (select case when gd.days is not null or gv.vips is not null
                                                then jsonb_build_object('days', coalesce(gd.days, '[]'::jsonb),
                                                                        'vips', coalesce(gv.vips, '[]'::jsonb)) end
                                      from (select jsonb_agg(distinct d.day order by d.day) as days
                                              from public.event_guests g2 join public.event_guest_days d on d.guest_id = g2.id
                                             where g2.event_id = p_event_id and g2.customer_id = c.id and g2.status = 'registered') gd,
                                           (select jsonb_agg(jsonb_build_object('state', h.state,
                                                     'invoice_no', case when v_access then h.invoice_no end)
                                                     order by h.since, h.invoice_no) as vips
                                              from jsonb_to_recordset(v_vh) h(customer_id uuid, state text, invoice_no text, since timestamptz)
                                             where h.customer_id = c.id) gv))
                          || coalesce((select jsonb_build_object('merged_from', jsonb_agg(jsonb_build_object(
                                                 'customer_id', mf.id, 'full_name', mf.full_name, 'phone', mf.phone, 'email', mf.email,
                                                 'phone_matches', coalesce(public.normalize_customer_phone(mf.phone) = p.phone_norm
                                                                           or (public.normalize_customer_phone(mf.phone) is null and mf.phone ~ '^[\s().0-9-]+$'
                                                                               and (public.inspect_customer_phone(mf.phone)->'candidates') ? p.phone_norm), false),
                                                 'email_matches', coalesce(public.customer_email_match_key(mf.email)
                                                                           = public.customer_email_match_key(p.email), false))
                                               order by mf.created_at, mf.id))
                                         from public.customers mf
                                        where mf.id = any (p.candidate_customer_ids) and mf.deleted_at is not null
                                          and public.event_web_kept_customer(mf.id) = c.id
                                       having count(*) > 0), '{}'::jsonb)
                          order by c.created_at)
                   -- 436: three lookups joined (the phone by its index), not one
                   -- scan of every customer per held person.
                   from (select public.event_web_kept_customer(u.id) as id from unnest(p.candidate_customer_ids) u(id)
                         union
                         select c2.id from public.customers c2
                          where c2.deleted_at is null and public.normalize_customer_phone(c2.phone) = p.phone_norm
                         union
                         select keys.id from keys where keys.k = (select public.customer_email_match_key(p.email))) m
                   join public.customers c on c.id = m.id
                  where c.deleted_at is null), '[]'::jsonb) end)
             order by case when p.match = 'held' then p.created_at else p.signed_up_again_at end, p.position)
        from public.event_registration_people p
        join public.event_registrations r on r.id = p.registration_ref
        -- 449: their free record, and whether they wait for staff after signing up again once taken off
        -- (not while their VIP record stands: they are on the list as VIP, as 436's sign-up has it)
        left join public.event_guests fg on fg.id = p.free_guest_id
        cross join lateral (select p.match <> 'closed' and p.signed_up_again_at is not null and p.signed_up_again_resolved_at is null
                                   and fg.status = 'cancelled' and coalesce(fg.cancelled_reason, '') not like 'Upgraded to VIP%'
                                   and p.signed_up_again_at >= coalesce(fg.cancelled_at, '-infinity'::timestamptz)
                                   and not exists (select 1 from public.event_guests vg
                                                    where vg.id = p.vip_guest_id and vg.status = 'registered') as open) again
       where p.event_id = p_event_id and not p.is_test and (p.match = 'held' or coalesce(again.open, false))
         -- 564: someone whose entry fee is still to be paid waits for nothing here until a payment of theirs has come
         and (p.free_guest_id is not null or p.vip_guest_id is not null
              or exists (select 1 from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                          where op.person_id = p.id and o.status in ('recorded', 'needs_review')))), '[]'::jsonb),
    'gift_choices', coalesce((select jsonb_agg(jsonb_build_object('product_id', pr.id, 'name', pr.name,
                       'stock', coalesce((select si.current_qty from public.store_inventory si
                                           where si.store_id = s.store_id and si.product_id = pr.id), 0)) order by u.n)
                     from unnest(s.gift_product_ids) with ordinality u(id, n)
                     join public.products pr on pr.id = u.id), '[]'::jsonb),
    -- round 8: customers holding two VIP payments for this event (paid or waiting): refund one
    'vip_doubles', coalesce((
      select jsonb_agg(jsonb_build_object('customer_id', c.id, 'full_name', c.full_name, 'vips', d.vips) order by c.full_name, c.id)
        from (select h.customer_id, jsonb_agg(jsonb_build_object('state', h.state,
                       'invoice_no', case when v_access then h.invoice_no end) order by h.since, h.invoice_no) as vips
                from jsonb_to_recordset(v_vh) h(customer_id uuid, state text, invoice_no text, since timestamptz)
               where h.customer_id = any (v_dbl)
               group by h.customer_id) d
        join public.customers c on c.id = d.customer_id), '[]'::jsonb),
    'can_close_holds', public.is_owner_or_manager(),
    'can_undo_gifts', public.is_owner_or_manager());
end $function$$a$,
'dashboard_summary',
$a$CREATE OR REPLACE FUNCTION public.dashboard_summary()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_role text := public.current_user_role(); v_today date := public.sg_today(); v_out jsonb;
begin
  perform public.require_active_staff('{owner,admin,manager}');  -- 406: active Owners, Admins and Managers only
  v_out := jsonb_build_object(
    'role', v_role,
    'today_sales', coalesce((select sum(total_amount) from public.invoices where status='paid' and paid_at::date = v_today),0),
    'today_count', coalesce((select count(*) from public.invoices where status='paid' and paid_at::date = v_today),0),
    'blocked_commission', coalesce((select sum(commission_amount) from public.commissions where status='blocked'),0),
    'therapy_awaiting', coalesce((select count(*) from public.purchased_therapy_entitlements where status='pending_activation'),0),
    'therapy_deadline_warn', coalesce((select count(*) from public.purchased_therapy_entitlements
       where status='pending_activation' and activation_deadline <= v_today + 30),0),
    'discount_today', coalesce((select sum(discount_total) from public.invoices where deleted_at is null and status in ('paid','partially_paid','completed_foc') and public.invoice_sales_day(id)=v_today and public.user_has_store_access(store_id)),0)
  );
  -- 414: what affiliates are still owed, each one's months netted and never
  -- below 0 (affiliate_referrer_balances, as the Commissions page shows it),
  -- and what is still to be recovered from them.
  v_out := v_out || (select jsonb_build_object('unpaid_commission', coalesce(sum(r.unpaid), 0),
                                               'commission_deductions', coalesce(sum(r.deduction), 0))
                       from public.affiliate_referrer_balances() r);
  -- 427: voucher uses this month (Singapore days), counted as the Reports
  -- page's Vouchers tab counts them: each invoice line redeemed with a
  -- voucher, and each invoice given one as an invoice-level discount, on the
  -- live sale invoices with money received this month (invoice_sales_ledger:
  -- the stores this login works at). The Dashboard used to count every row
  -- of voucher_redemptions ever, a table that misses some uses.
  v_out := v_out || (with e as (select l.invoice_id from public.invoice_sales_ledger() l
                                 where l.event_kind <> 'refund'
                                   and l.sales_date between date_trunc('month', v_today)::date and v_today
                                 group by l.invoice_id having sum(l.amount) > 0)
                     select jsonb_build_object('voucher_uses_month',
                              (select count(*) from public.invoice_items it join e on e.invoice_id = it.invoice_id
                                where it.line_voucher_id is not null)
                              + (select count(*) from public.invoices iv join e on e.invoice_id = iv.id
                                  where iv.discount_voucher_id is not null)));
  return v_out || jsonb_build_object('today_sales',public.sales_between(public.sg_today(),public.sg_today(),null),'today_count',(select count(distinct invoice_id) from public.invoice_sales_ledger() where sales_date=public.sg_today()));
end $function$$a$,
'invoice_list_page',
$a$CREATE OR REPLACE FUNCTION public.invoice_list_page(p_search text DEFAULT NULL::text, p_status text DEFAULT NULL::text, p_date_mode text DEFAULT 'all'::text, p_date_from date DEFAULT NULL::date, p_date_to date DEFAULT NULL::date, p_store_id uuid DEFAULT NULL::uuid, p_sort_field text DEFAULT 'created_at'::text, p_sort_dir text DEFAULT 'desc'::text, p_limit integer DEFAULT 25, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_rows jsonb; v_total bigint; v_summary jsonb;
  v_limit integer := least(greatest(coalesce(p_limit, 25), 1), 200);
  v_offset integer := greatest(coalesce(p_offset, 0), 0);
  v_q text := nullif(btrim(coalesce(p_search, '')), '');
  v_field text := coalesce(nullif(btrim(coalesce(p_sort_field,'')),''), 'created_at');
  v_asc boolean := lower(coalesce(p_sort_dir,'desc')) = 'asc';
begin
  perform public.inventory_manager_guard('stock');  -- 540 (security audit of 17 Nov 2026, M13; the user, 25 Nov 2026: "Stock only")
  -- Allowlisted, so a caller cannot steer the ordering into arbitrary SQL.
  if v_field not in ('invoice_no','created_at','business_date','customer','store',
                     'total','outstanding','status') then
    raise exception 'Not a sortable field: %', v_field; end if;
  -- Refused rather than swapped: the caller asked for something impossible.
  if p_date_from is not null and p_date_to is not null and p_date_from > p_date_to then
    raise exception 'DATE_RANGE_INVALID: The "from" date is after the "to" date.'; end if;
  -- Undated invoices have no business date to fall inside a range.
  if coalesce(p_date_mode,'all') = 'pending' and (p_date_from is not null or p_date_to is not null) then
    raise exception 'DATE_RANGE_INCOMPATIBLE: "Date from creation only" lists invoices with no business date, so a date range cannot apply to it.'; end if;

  with matched as (
    select i.id,
           public.invoice_no_sortkey(i.invoice_no) as sort_no,
           i.invoice_no, i.store_id, i.customer_id, i.status::text as status,
           i.created_at, i.business_date,
           coalesce(i.total_amount,0) as total_amount,
           coalesce(i.paid_amount,0)  as paid_amount,
           -- 409: as the invoice's own view (invoice_financial_position) says:
           -- a cancelled, refunded or FOC invoice owes nothing, and any other owes
           -- what it still charges (its total less the lines refunded) less what
           -- it holds, so a part refund is not shown as owed.
           case when i.status in ('cancelled','refunded','completed_foc') then 0::numeric
                else greatest(public.invoice_charge_total(i.id) - coalesce(i.paid_amount,0), 0) end as outstanding,
           c.full_name as customer_name, s.name as store_name
      from public.invoices i
      left join public.customers c on c.id = i.customer_id
      left join public.stores    s on s.id = i.store_id
     where i.deleted_at is null
       and public.user_has_store_access(i.store_id)
       and (p_store_id is null or i.store_id = p_store_id)
       and (p_status is null or i.status::text = p_status)
       and (coalesce(p_date_mode,'all') = 'all'
            or (p_date_mode = 'confirmed' and i.business_date is not null)
            or (p_date_mode = 'pending'   and i.business_date is null))
       -- A range admits dated invoices inside it, both ends inclusive. An
       -- undated invoice shows its creation day in the list, but that is not a
       -- business date and does not place it inside any range (329).
       and (p_date_from is null or (i.business_date is not null and i.business_date >= p_date_from))
       and (p_date_to   is null or (i.business_date is not null and i.business_date <= p_date_to))
       and (v_q is null or (
                i.invoice_no       ilike '%'||v_q||'%'
             or c.full_name        ilike '%'||v_q||'%'
             or c.phone            ilike '%'||v_q||'%'
             or s.name             ilike '%'||v_q||'%'
             or i.total_amount::text ilike '%'||v_q||'%'
             -- 416: the day the list shows (the business date, or for an
             -- undated invoice the Singapore day it was made) as shown,
             -- DD/MM/YYYY, and as YYYY-MM-DD or 8 Aug 2026; and, as before,
             -- the day it was made, now the Singapore day rather than UTC's
             -- (INVOICES-CREATE-12).
             or to_char(coalesce(i.business_date, (i.created_at at time zone 'Asia/Singapore')::date), 'DD/MM/YYYY') ilike '%'||v_q||'%'
             or to_char(coalesce(i.business_date, (i.created_at at time zone 'Asia/Singapore')::date), 'YYYY-MM-DD') ilike '%'||v_q||'%'
             -- A whole day, "8 Aug 2026" or "08 Aug 2026", finds that day
             -- only, not 18 or 28 Aug; so does "8 Aug", in any year. Part
             -- of one with a number, "Aug 2026", finds any day it is part
             -- of. A month name counts as a date only with a number: "Jun"
             -- alone stays a name search (the Owner, 9 Oct 2026).
             or case when v_q ~* '^[0-9]{1,2} [a-z]{3} [0-9]{4}$'
                     then lower(v_q) in (lower(to_char(coalesce(i.business_date, (i.created_at at time zone 'Asia/Singapore')::date), 'FMDD Mon YYYY')),
                                         lower(to_char(coalesce(i.business_date, (i.created_at at time zone 'Asia/Singapore')::date), 'DD Mon YYYY')))
                     when v_q ~* '^[0-9]{1,2} [a-z]{3}$'
                     then lower(v_q) in (lower(to_char(coalesce(i.business_date, (i.created_at at time zone 'Asia/Singapore')::date), 'FMDD Mon')),
                                         lower(to_char(coalesce(i.business_date, (i.created_at at time zone 'Asia/Singapore')::date), 'DD Mon')))
                     when v_q ~ '[0-9]'
                     then to_char(coalesce(i.business_date, (i.created_at at time zone 'Asia/Singapore')::date), 'DD Mon YYYY') ilike '%'||v_q||'%'
                     else false end
             or to_char((i.created_at at time zone 'Asia/Singapore')::date, 'YYYY-MM-DD') ilike '%'||v_q||'%'
             -- So "Atome" or "cash" finds the invoices paid that way.
             or exists (select 1 from public.invoice_payments ip
                          join public.payment_methods pm on pm.id = ip.payment_method_id
                         where ip.invoice_id = i.id and pm.name ilike '%'||v_q||'%')))
  ), counted as (
    -- The count and the summary run over the same set as the rows, so the
    -- three can never disagree with one another.
    select count(*) as total,
           coalesce(sum(total_amount),0) as sum_total,
           coalesce(sum(outstanding),0)  as sum_outstanding,
           coalesce(sum(paid_amount),0)  as sum_paid,
           -- 409: how much of the total is cancelled or refunded.
           coalesce(sum(total_amount) filter (where status in ('cancelled','refunded')),0) as sum_closed,
           count(*) filter (where status in ('cancelled','refunded')) as closed_count
      from matched
  ), ordered as (
    -- 416: each row is numbered in the page's order, and the page's rows are
    -- put together in that order (INVOICES-CREATE-12).
    select x.* from (select m.*, row_number() over (order by
       -- Every ordering ends with sort_no, which is unique, so two invoices
       -- sharing a date or an amount cannot swap places between pages.
       case when v_asc then
         case v_field
           when 'invoice_no' then m.sort_no
           when 'customer'   then coalesce(lower(m.customer_name),'')
           when 'store'      then coalesce(lower(m.store_name),'')
           when 'status'     then m.status
         end end asc nulls last,
       case when not v_asc then
         case v_field
           when 'invoice_no' then m.sort_no
           when 'customer'   then coalesce(lower(m.customer_name),'')
           when 'store'      then coalesce(lower(m.store_name),'')
           when 'status'     then m.status
         end end desc nulls last,
       case when v_asc     and v_field='total'       then m.total_amount end asc  nulls last,
       case when not v_asc and v_field='total'       then m.total_amount end desc nulls last,
       case when v_asc     and v_field='outstanding' then m.outstanding  end asc  nulls last,
       case when not v_asc and v_field='outstanding' then m.outstanding  end desc nulls last,
       case when v_asc     and v_field='created_at'  then m.created_at   end asc  nulls last,
       case when not v_asc and v_field='created_at'  then m.created_at   end desc nulls last,
       -- An undated invoice sits at the bottom either way: a missing date is
       -- not an early one.
       case when v_field='business_date' and m.business_date is null then 1 else 0 end asc,
       case when v_asc     and v_field='business_date' then m.business_date end asc  nulls last,
       case when not v_asc and v_field='business_date' then m.business_date end desc nulls last,
       m.sort_no desc) as rn
      from matched m) x
     order by x.rn
     offset v_offset limit v_limit
  )
  select coalesce(jsonb_agg(to_jsonb(o) - 'sort_no' - 'rn' order by o.rn), '[]'::jsonb),
         (select total from counted),
         (select jsonb_build_object(
                   'matching', total, 'total_amount', sum_total,
                   'outstanding', sum_outstanding, 'paid', sum_paid,
                   'closed_total', sum_closed, 'closed_count', closed_count) from counted)
    into v_rows, v_total, v_summary
    from ordered o;

  return jsonb_build_object(
    'rows', v_rows,
    'total', v_total,
    'summary', v_summary,
    'limit', v_limit,
    'offset', v_offset,
    'pages', case when v_limit > 0 then ceil(v_total::numeric / v_limit)::int else 0 end);
end $function$$a$,
'stock_history_transfer',
$a$CREATE OR REPLACE FUNCTION public.stock_history_transfer(p_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 select exists(select 1 from public.transfer_requests r where r.id=p_id and (public.stock_history_global()
  or public.stock_history_location(r.dest_type::text,r.dest_id)
  or (public.stock_history_location(r.source_type::text,r.source_id) and not exists(select 1 from public.transfer_request_lines l join public.transfer_line_sources s on s.line_id=l.id where l.transfer_request_id=r.id))
  or exists(select 1 from public.transfer_request_lines l join public.transfer_line_sources s on s.line_id=l.id
   where l.transfer_request_id=r.id and public.stock_history_location(s.source_type::text,s.source_id))))
$function$$a$];
  c_part constant text[] := array[  -- in the others: in which one, how often it has the text, 571's text, what was there before
'customer_email_match_key', '1',
$a$ IMMUTABLE PARALLEL SAFE STRICT
$a$,
$a$ IMMUTABLE PARALLEL SAFE
$a$,
'affiliate_directory', '1',
$a$  from affs c
$a$,
$a$  from affs
  join public.customers c on c.id = affs.customer_id
$a$,
'affiliate_directory', '1',
$a$    select c.id, c.full_name, c.phone
    from public.customers c
    where c.deleted_at is null and c.id = any (array(
      select a.customer_id from public.customer_affiliates a where a.deleted_at is null
      union select r.referred_by from public.customers r where r.referred_by is not null
      union select cm.referrer from cm))
$a$,
$a$    select c.id as customer_id
    from public.customers c
    where c.deleted_at is null and (
      exists (select 1 from public.customer_affiliates a where a.customer_id = c.id and a.deleted_at is null)
      or exists (select 1 from public.customers r where r.referred_by = c.id)
      or exists (select 1 from cm where cm.referrer = c.id)
    )
$a$,
'affiliate_directory', '1',
$a$  -- each worked out once for everyone, then joined. The rows are as before.
  -- 571 (the Owner, 25 Dec 2026: faster pages): the people who can be on the
  -- list are looked up; not every customer is read and asked. The rows are as before.
$a$,
$a$  -- each worked out once for everyone, then joined. The rows are as before.
$a$,
'affiliate_signup_candidates', '1',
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
'affiliate_signup_matches_open', '1',
$a$    -- The customers in use with one of those inboxes, read once for the whole
    -- list (the page waits on it). 571 (the Owner, 25 Dec 2026: faster pages):
    -- by the key's own index, which it did not have before.
    select e.id, public.customer_email_match_key(e.email) as ek
      from public.customers e
     where e.deleted_at is null and public.customer_email_match_key(e.email) = any (v_keys))
$a$,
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
'event_web_referral_note', '1',
$a$    -- 571 (the Owner, 25 Dec 2026: faster pages): worked out once, not once for each place below that asks for it (offset 0),
    -- and not at all where none does (nothing below the first four answers reads it).
    cross join lateral (
      select case when p.referral_self_by is null and r.referral_state = 'valid' then
             nullif(regexp_replace(array_to_string(array(select case b when 'email' then 'email inbox' else b end
                                                           from unnest(public.event_web_affiliate_contact(p.id)) with ordinality u(b, n)
                                                          order by n), ', '),
                                   ', ([^,]*)$', ' and \1'), '') end as how offset 0) x
$a$,
$a$    cross join lateral (
      select nullif(regexp_replace(array_to_string(array(select case b when 'email' then 'email inbox' else b end
                                                           from unnest(public.event_web_affiliate_contact(p.id)) with ordinality u(b, n)
                                                          order by n), ', '),
                                   ', ([^,]*)$', ' and \1'), '') as how) x
$a$,
'event_guest_list', '7',
$a$i.store_id = any (v_mine)$a$,
$a$public.user_has_store_access(i.store_id)$a$,
'event_guest_list', '1',
$a$raise exception 'You do not have access to this event'; end if;
  v_mine := public.current_user_store_ids();
$a$,
$a$raise exception 'You do not have access to this event'; end if;
$a$,
'event_guest_list', '1',
$a$AS $function$
declare v_mine uuid[];  -- 571 (the Owner, 25 Dec 2026: faster pages): the stores the person works at, asked once a call
begin
$a$,
$a$AS $function$
begin
$a$,
'calcom_customer_bookings', '1',
$a$      -- 571 (the Owner, 25 Dec 2026: faster pages): the same rule, asked for these customers only
      from public.customer_centre_visit_days_of(array(select ev.id from ev)) x
     cross join d
     where x.visit_on <= d.today
$a$,
$a$      from public.customer_centre_visit_days() x
     cross join d
     where x.customer_id in (select ev.id from ev)
       and x.visit_on <= d.today
$a$,
'invoice_sales_ledger', '1',
$a$public.invoice_counts_as_sale(i.status::text) and i.store_id = any ((select public.current_user_store_ids())::uuid[]) and r.payment_id is not null$a$,
$a$public.invoice_counts_as_sale(i.status::text) and public.user_has_store_access(i.store_id) and r.payment_id is not null$a$,
'invoice_sales_ledger', '1',
$a$  -- 571 (the Owner, 25 Dec 2026: faster pages): the same stores as user_has_store_access, asked once a query (430), not once a payment
  and i.store_id = any ((select public.current_user_store_ids())::uuid[])
 union all$a$,
$a$  and public.user_has_store_access(i.store_id)
 union all$a$,
'dashboard_sales', '1',
$a$where business_date is null and store_id = any ((select public.current_user_store_ids())::uuid[])));$a$,
$a$where business_date is null and public.user_has_store_access(store_id)));$a$,
'dashboard_sales', '1',
$a$  'invoice_count',v_count,
$a$,
$a$  'invoice_count',v_count,'items_sold',(select coalesce(sum(it.quantity),0) from public.invoice_items it join public.invoices i on i.id=it.invoice_id
    -- 396: a rental's late fee is no item; its quantity is the days charged.
    where it.line_kind::text <> 'late_fee' and public.user_has_store_access(i.store_id) and (p_store_id is null or i.store_id=p_store_id) and i.deleted_at is null and (r.date_from is null or public.invoice_sales_day(i.id)>=r.date_from) and (r.date_to is null or public.invoice_sales_day(i.id)<=r.date_to)
    and public.invoice_counts_as_sale(i.status::text) and exists(select 1 from public.invoice_payments p where p.invoice_id=i.id)),
  'discount_total',(select coalesce(sum(i.discount_total),0) from public.invoices i where public.user_has_store_access(i.store_id)
    and (p_store_id is null or i.store_id=p_store_id) and i.deleted_at is null and (r.date_from is null or public.invoice_sales_day(i.id)>=r.date_from) and (r.date_to is null or public.invoice_sales_day(i.id)<=r.date_to)
    and public.invoice_counts_as_sale(i.status::text) and exists(select 1 from public.invoice_payments p where p.invoice_id=i.id)),
$a$,
'dashboard_sales', '1',
$a$ return v_sold || jsonb_build_object('period',p_period,$a$,
$a$ return jsonb_build_object('period',p_period,$a$,
'dashboard_sales', '1',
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
$a$ v_sales:=public.sales_between(r.date_from,r.date_to,p_store_id);
 v_prev:=case when r.date_from is null then 0 else public.sales_between(r.prev_from,r.prev_to,p_store_id) end;
 select count(distinct e.invoice_id) into v_count from public.invoice_sales_ledger() e join public.invoices i on i.id=e.invoice_id
  where (p_store_id is null or i.store_id=p_store_id) and (r.date_from is null or e.sales_date>=r.date_from) and (r.date_to is null or e.sales_date<=r.date_to) and e.amount<>0;
 select count(distinct e.invoice_id) into v_prev_count from public.invoice_sales_ledger() e join public.invoices i on i.id=e.invoice_id
  where (p_store_id is null or i.store_id=p_store_id) and e.sales_date between r.prev_from and r.prev_to and e.amount<>0;
$a$,
'dashboard_sales', '1',
$a$declare r record; v_sales numeric; v_prev numeric; v_count int; v_prev_count int; v_sold jsonb;
$a$,
$a$declare r record; v_sales numeric; v_prev numeric; v_count int; v_prev_count int;
$a$,
'dashboard_sales_by_store', '1',
$a$ -- 571 (the Owner, 25 Dec 2026: faster pages): the ledger is read once for all the stores, not twice for each of them
 return query select s.id,s.name,round(coalesce(sum(e.amount),0),2),count(distinct e.invoice_id)::int
 from public.stores s
 left join (select i.store_id as sold_at, l.invoice_id, l.amount from public.invoice_sales_ledger() l join public.invoices i on i.id=l.invoice_id
             where (r.date_from is null or l.sales_date>=r.date_from) and (r.date_to is null or l.sales_date<=r.date_to)) e on e.sold_at=s.id
 where s.deleted_at is null and public.user_has_store_access(s.id) group by s.id,s.name order by 3 desc,s.name;
$a$,
$a$ return query select s.id,s.name,public.sales_between(r.date_from,r.date_to,s.id),
  (select count(distinct e.invoice_id)::int from public.invoice_sales_ledger() e join public.invoices i on i.id=e.invoice_id where i.store_id=s.id
    and (r.date_from is null or e.sales_date>=r.date_from) and (r.date_to is null or e.sales_date<=r.date_to))
 from public.stores s where s.deleted_at is null and public.user_has_store_access(s.id) order by 3 desc,s.name;
$a$,
'dashboard_alerts_summary', '1',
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
'transfer_receipt_alerts', '1',
$a$ from public.transfer_requests
 -- 571 (the Owner, 25 Dec 2026: faster pages): only the transfers counted above are looked at, and who sees every transfer is asked once
 where status in ('in_transit','received_with_discrepancy') and ((select public.stock_history_global()) or public.stock_history_transfer(id))
$a$,
$a$ from public.transfer_requests where public.stock_history_transfer(id)
$a$,
'therapy_customer_summary', '1',
$a$   order by j.full_name, j.id  -- 571: names repeat, so the customer settles the order (as 409 did for the other lists)
$a$,
$a$   order by j.full_name
$a$,
'therapy_customer_summary', '1',
$a$     where c.deleted_at is null
       -- 571 (the Owner, 25 Dec 2026: faster pages): only the customers with a voucher or a therapy period are looked up
       and c.id = any (array(select customer_id from vouchers union select customer_id from unlimited))
$a$,
$a$     where c.deleted_at is null
       and (vo.customer_id is not null or un.customer_id is not null)
$a$,
'customer_credit_balances', '3',
$a$where i.id = min(b.buy->>'invoice_id')::uuid$a$,
$a$where i.id::text = min(b.buy->>'invoice_id')$a$,
'customer_credit_balances', '1',
$a$  bought as materialized (
$a$,
$a$  bought as (
$a$,
'customer_credit_balances', '1',
$a$  chained as materialized (
$a$,
$a$  chained as (
$a$,
'customer_credit_balances', '1',
$a$  -- and is not listed.
  -- 571 (the Owner, 25 Dec 2026: faster pages): each step worked out once (materialized), and the purchase's invoice looked up by its id
  with lots as materialized ($a$,
$a$  -- and is not listed.
  with lots as ($a$,
'stock_history_options', '1',
$a$ -- 571 (the Owner, 25 Dec 2026: faster pages): who sees which movement (stock_history_movement) is asked once, not once a movement,
 -- in the words of the table's own read rule (430)
 with visible as materialized(select m.product_id,m.created_by,m.movement_type from public.stock_movements m where (select public.stock_history_global())
  or m.from_store_id = any ((select public.current_user_store_ids())::uuid[]) or m.to_store_id = any ((select public.current_user_store_ids())::uuid[])),$a$,
$a$ with visible as materialized(select m.* from public.stock_movements m where public.stock_history_movement(m.from_warehouse_id,m.to_warehouse_id,m.from_store_id,m.to_store_id,m.transfer_request_id,m.transfer_request_line_id)),$a$];
  c_new constant text[] := array[  -- the new ones: each, its text as installed
    'invoice_open(uuid,text[])', 'f33cdb83d30e8aadc5a0c61030d3e064',
    'invoice_list_view(text,text,text,date,date,uuid,text,text,integer,integer)', '581fdd5a0567cab7adf2170530096cee',
    'app_lists(text[])', 'b451469646f1cb1bbf1e78e5f5a9abe4',
    'dashboard_sales_view(text,date,date,uuid)', 'f9e85e56fadd895f7534d46f77d6af40',
    'dashboard_cards(text[],date,date)', '4d9e870f64f04ce0f68f70f3e84b52ba',
    'special_page(text[])', 'bf3aa6902bd0faa2ea3af37a530d0170',
    'event_view(uuid,text[])', '6b9a74572207028ca98c9c1b674e33e6',
    'exchanges_page()', '76b81ea5c73c7e6dd5a52d17c9d33966',
    'report_core()', '6320a7047a7a92b8119e18fd1a6cc587',
    'customer_centre_visit_days_of(uuid[])', '1a4bc03c32ba60d083fb8247006fef42',
    'invoice_sales_days()', 'd2ab7ed54f4e84f15f941fd53f44904a',
    'customer_picker(text,integer)', '4109518d0a9bae5dff538d4fdf34b98c'];
  v_def text; v_acl text; f oid; k int; v_name text;
begin
  if current_setting('lock_timeout') <> '5s' then
    raise exception 'undo-571: run it in one transaction (begin; this file; commit;). Nothing was changed.'; end if;
  for j in 1 .. cardinality(c_fn) by 4 loop
    f := to_regprocedure('public.' || c_fn[j]);
    v_def := md5(pg_get_functiondef(f));
    if v_def = c_fn[j+3] then raise exception 'undo-571: 571, or a part of it, is not in (public.%). Nothing was changed.', c_fn[j]; end if;
    if v_def is distinct from c_fn[j+2] then
      raise exception 'undo-571: public.% is not the one this was tested with (md5 %). Nothing was changed.', c_fn[j], coalesce(v_def, 'missing'); end if;
    select string_agg(x::text, ',' order by x::text collate "C") into v_acl from pg_proc p, unnest(p.proacl) x where p.oid = f;
    if v_acl is distinct from c_fn[j+1] then
      raise exception 'undo-571: the rights on public.% are not as tested (%). Nothing was changed.', c_fn[j], v_acl; end if;
  end loop;
  for j in 1 .. cardinality(c_new) by 2 loop
    f := to_regprocedure('public.' || c_new[j]);
    if f is null and c_new[j] like 'customer_picker(%' then continue; end if;   -- 571 without the customer box
    v_def := md5(pg_get_functiondef(f));
    if v_def is distinct from c_new[j+1] then
      raise exception 'undo-571: public.% is not the one 571 made (md5 %). Nothing was changed.', c_new[j], coalesce(v_def, 'missing'); end if;
  end loop;

  for j in 1 .. cardinality(c_fn) by 4 loop
    v_name := split_part(c_fn[j], '(', 1);
    k := array_position(c_text, v_name);
    if k is not null then v_def := c_text[k+1];
    else
      v_def := pg_get_functiondef(to_regprocedure('public.' || c_fn[j]));
      for i in 1 .. cardinality(c_part) by 4 loop
        continue when c_part[i] <> v_name;
        if (length(v_def) - length(replace(v_def, c_part[i+2], ''))) / length(c_part[i+2]) <> c_part[i+1]::int then
          raise exception 'undo-571: a text to be replaced is not in public.% as often as tested. Nothing was changed.', c_fn[j]; end if;
        v_def := replace(v_def, c_part[i+2], c_part[i+3]);
      end loop;
    end if;
    execute v_def;
    f := to_regprocedure('public.' || c_fn[j]);
    select string_agg(x::text, ',' order by x::text collate "C") into v_acl from pg_proc p, unnest(p.proacl) x where p.oid = f;
    if md5(pg_get_functiondef(f)) is distinct from c_fn[j+3] or v_acl is distinct from c_fn[j+1] then
      raise exception 'undo-571: public.% was not put back as it was (md5 %). Nothing was changed.', c_fn[j], md5(pg_get_functiondef(f)); end if;
  end loop;
  for j in 1 .. cardinality(c_new) by 2 loop execute format('drop function if exists public.%s', c_new[j]); end loop;
end $undo571$;

-- THE TABLES, last of all: to take an index away its table has to be free for a moment, of readers too. All five at once or none of them,
-- as in 571: a try that finds somebody there gives back what it had and comes again a moment later, so nobody's page is refused for it.
do $undo571t$
declare
  c_index constant text[] := array['idx_customers_full_name', 'idx_audit_logs_survey_edited', 'idx_audit_logs_survey_reviewed', 'idx_event_web_requests_answer_due', 'idx_customers_match_name', 'idx_customers_unread_phone_digits', 'idx_customers_source_live', 'idx_stock_movements_invoice', 'idx_stock_movements_reversed', 'idx_approval_requests_record'];
  c_tidy constant text[] := array['autovacuum_analyze_scale_factor', 'autovacuum_analyze_threshold', 'autovacuum_vacuum_scale_factor', 'autovacuum_vacuum_threshold', 'autovacuum_vacuum_insert_scale_factor', 'autovacuum_vacuum_insert_threshold'];
begin
  if current_setting('lock_timeout') <> '5s' or to_regprocedure('public.invoice_open(uuid,text[])') is not null then
    raise exception 'undo-571: run the whole file in one transaction (begin; this file; commit;).'; end if;
  for i in 1 .. 300 loop  -- about 15 seconds
    begin
      lock table public.customers, public.audit_logs, public.event_web_requests, public.stock_movements, public.approval_requests in access exclusive mode nowait;
      exit;
    exception when lock_not_available then
      if i = 300 then raise exception 'undo-571: people are reading or saving just now. Nothing was changed. Run it again in a quiet minute.'; end if;
    end;
    perform pg_sleep(0.05);
  end loop;
  perform set_config('m571.held_since', clock_timestamp()::text, true);
  for j in 1 .. cardinality(c_index) loop execute format('drop index public.%I', c_index[j]); end loop;
  execute 'alter table public.customers reset (' || array_to_string(c_tidy, ', ') || ')';
end $undo571t$;
