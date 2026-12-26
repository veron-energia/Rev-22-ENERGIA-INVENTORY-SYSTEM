-- 571: faster reads (the Owner, 25 Dec 2026): every answer is what it was, for every kind of login.
--
--   A  Every function 571 changed, and the pages built on them, old and new side by side, with ordinary and odd questions: the same rows,
--      columns, order, totals and refusals.
--   B  The nine new ones: each part is the answer of the read it stands for, asked by the same login; a part that is refused is refused
--      on its own, in the same words; an unknown part is an error of that part only.
--   C  The customer box: what the table itself gives the same login for the same text, and at most 50; every value of user_role, one by
--      one, those added later too.
--   D  Rules that 571 writes a second time: an invoice's sales day, and what is still to be paid on the Invoices list.
--   E  Rights: who may call the new ones; those changed keep theirs.
--   F  571 goes in once, refuses what it does not know, and its undo brings every function, index and right back to the letter.
--
-- It compares on the rows the database has, so it says most on one with many (a line "nothing to compare" names what had none).
-- Disposable local database only; everything is rolled back. Every name is invented, emails are @example.com.
--   psql -X -f scripts/speed/tests/faster-reads-571.sql
-- -v quick=1: three questions to each function in A instead of all. With many rows all of them take minutes; in five runs instead:
-- -v of=4 -v slice=1 (then 2, 3 and 4): every fourth question of A and nothing else; -v of=4 -v slice=0: B to F without A.
-- -v only='search_customers dashboard_sales': A for these functions, and nothing else.
-- To try the checks themselves: -v broken=<file.sql> is read once 571 is in, -v also=<file.sql> after A, with everything still in place.
\set ON_ERROR_STOP on
select current_database() = 'postgres' as on_hosted \gset
\if :on_hosted
do $$ begin raise exception 'not run: a database named postgres may be a hosted project''s'; end $$;
\endif
\o /dev/null
begin;
set local statement_timeout = 0;
select to_regprocedure('public.invoice_open(uuid,text[])') is not null as has_571 \gset
\if :has_571
\ir ../undo-571.sql
\endif
set local lock_timeout = '10s';

create temp sequence checks;
create temp table failed(n serial, msg text);
create temp table bare(n serial, msg text);
create function pg_temp.check(ok boolean, msg text) returns void language plpgsql as
$$begin perform nextval('pg_temp.checks'); if ok is distinct from true then insert into failed(msg) values (msg); raise notice 'FAIL  %', msg; else raise notice 'PASS  %', msg; end if; end$$;
create function pg_temp.state() returns text[] language sql as $$
 select array[(select md5(string_agg(md5(pg_get_functiondef(p.oid)), '' order by p.oid::regprocedure::text collate "C")) || '/' || count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind in ('f', 'p')),
   (select md5(string_agg(p.oid::regprocedure::text || p.proowner::regrole || coalesce((select string_agg(x::text, ',' order by x::text collate "C") from unnest(p.proacl) x), ''), '' order by p.oid::regprocedure::text collate "C")) from pg_proc p where p.pronamespace = 'public'::regnamespace),
   (select md5(string_agg(indexdef, '' order by indexname)) from pg_indexes where schemaname = 'public'),
   (select coalesce(reloptions::text, 'none') from pg_class where oid = 'public.customers'::regclass)] $$;
create temp table before(state text[]); insert into before select pg_temp.state();

-- ---------------------------------------------------------------------------------------------------------------------------------------
-- Rare cases, made from the rows there are: sales without a business date, corrected payments, paid with credit only, deleted; remarks of
-- the same moment, of deleted customers; transfers between every kind of place, their lines from places of their own.
set local session_replication_role = replica;
update invoices set business_date = null where id in (select id from invoices order by md5(id::text || 'nd') limit 14);
insert into invoice_payments select (jsonb_populate_record(null::invoice_payments, to_jsonb(p) || jsonb_build_object('id', md5(p.id::text || k)::uuid, 'entry_kind', k, 'amount', p.amount + case k when 'correction_reversal' then 0 else 1.25 end, 'corrects_payment_id', p.id, 'correction_reason', 'invented', 'correction_request_id', md5(p.id::text)::uuid,
    'effective_at', p.effective_at - case k when 'correction_reversal' then interval '0' else interval '9 days' end))).*
  from (select * from invoice_payments p where entry_kind not like 'correction%' and not exists (select 1 from invoice_payments r where r.corrects_payment_id = p.id) order by md5(id::text || 'co') limit 8) p, unnest(array['correction_reversal', 'correction_replacement']) k;
update invoice_payments set payment_method_id = (select id from payment_methods where is_wallet_credit limit 1) where exists (select 1 from payment_methods where is_wallet_credit) and invoice_id in (select id from invoices order by md5(id::text || 'wa') limit 12);
update invoice_payments set effective_at = now() where id in (select id from invoice_payments order by md5(id::text || 'to') limit 9);
update invoice_payments set effective_at = null where id in (select id from invoice_payments order by md5(id::text || 'ne') limit 15);
update invoices set deleted_at = now() where id in (select id from invoices order by md5(id::text || 'de') limit 7);
update invoice_refunds set created_at = now(), credit_returned = amount / 2 where id in (select id from invoice_refunds order by md5(id::text) limit 4);
update invoice_items set line_voucher_id = (select id from vouchers limit 1) where id in (select it.id from invoice_items it join invoice_payments p on p.invoice_id = it.invoice_id where p.effective_at > now() - interval '20 days' and coalesce(it.line_discount_type, '') not in ('manual', 'percentage') order by md5(it.id::text) limit 12);
update invoices set discount_voucher_id = (select id from vouchers limit 1), discount_total = 12.5 where id in (select invoice_id from invoice_payments where effective_at > now() - interval '2 days' limit 5);
insert into customer_remarks select (jsonb_populate_record(null::customer_remarks, jsonb_build_object('id', md5(c.id::text || 'rm')::uuid, 'customer_id', c.id, 'remark', 'invented', 'remark_type', 'consultation', 'created_at', now() - (c.rn % 25 || ' hours')::interval))).*
  from (select id, row_number() over (order by deleted_at is null, md5(id::text)) as rn from customers order by deleted_at is null, md5(id::text) limit 60) c;
update health_surveys set submitted_at = date_trunc('day', submitted_at) where id in (select id from health_surveys order by md5(id::text || 'x') limit 150);
update transfer_requests set source_type = 'store', source_id = (select id from stores order by id limit 1) where id in (select id from transfer_requests order by md5(id::text || 'a') limit 14);
update transfer_requests set source_type = 'store', source_id = (select id from stores order by id desc limit 1), dest_type = 'warehouse', dest_id = (select id from warehouses order by id limit 1) where exists (select 1 from warehouses) and id in (select id from transfer_requests order by md5(id::text || 'b') limit 14);
update transfer_requests set source_type = null, source_id = null where id in (select id from transfer_requests order by md5(id::text || 'c') limit 9);
insert into transfer_line_sources select (jsonb_populate_record(null::transfer_line_sources, jsonb_build_object('id', md5(l.id::text || p.id)::uuid, 'line_id', l.id, 'source_type', p.kind, 'source_id', p.id, 'quantity', 1, 'created_at', now()))).*
  from (select id, row_number() over (order by md5(id::text)) as rn from transfer_request_lines order by md5(id::text) limit 60) l
  join (select kind, id, row_number() over (order by kind, id) as pn from (select 'store' as kind, id from stores union all select 'warehouse', id from warehouses) y) p on p.pn in (1 + l.rn % 3, 1 + l.rn % 4);
-- refunded and cancelled sales that still hold credit, therapy or vouchers in each of the ways there are; guests on invoices of any store
create temp table gone as select id, row_number() over (order by md5(id::text || 'go')) as n from invoices order by 2 limit 24;
update invoices i set status = (case when g.n % 2 = 0 then 'refunded' else 'cancelled' end)::invoice_status from gone g where g.id = i.id;
create temp table gone_line as select it.id, row_number() over (order by md5(it.id::text)) as n from invoice_items it join gone g on g.id = it.invoice_id;
update credit_package_sales s set invoice_id = g.id from (select id, row_number() over (order by md5(id::text)) as n from credit_package_sales) k join gone g on g.n = 1 + k.n % 5 where s.id = k.id and k.n <= 4;
update premium_bundle_sales s set invoice_id = g.id from (select id, row_number() over (order by md5(id::text)) as n from premium_bundle_sales) k join gone g on g.n = 6 + k.n % 5 where s.id = k.id and k.n <= 8;
update customer_credit_lots l set source_type = 'credit_package_progress', source_record_id = x.id from (select id, row_number() over (order by md5(id::text)) as n from customer_credit_lots where status = 'active' and remaining_amount > 0) k join gone_line x on x.n = k.n where l.id = k.id and k.n <= 4;
update therapy_entitlements e set status = case when k.n % 3 = 0 then e.status else 'pending_activation' end, qualification_group_id = case when k.n % 2 = 0 then md5('credit_pkg_item:' || x.id::text)::uuid else coalesce(public.credit_package_reward_group((select s.id from credit_package_sales s join gone g on g.id = s.invoice_id order by s.id offset k.n % 4 limit 1)), e.qualification_group_id) end
  from (select id, row_number() over (order by md5(id::text)) as n from therapy_entitlements) k join gone_line x on x.n = 4 + k.n where e.id = k.id and k.n <= 9;
update customer_reward_vouchers v set status = 'held', issue_no = 900 + k.n, source_id = case when k.n <= 5 then x.id else v.source_id end, entitlement_id = case when k.n > 5 then (select e.id from therapy_entitlements e join gone_line y on e.qualification_group_id = md5('credit_pkg_item:' || y.id::text)::uuid order by e.id limit 1) end
  from (select id, row_number() over (order by md5(id::text)) as n from customer_reward_vouchers where source_type in ('invoice_voucher_sale', 'invoice_promotion_voucher')) k join gone_line x on x.n = 13 + k.n where v.id = k.id and k.n <= 7;
update event_guests u set invoice_id = i.id from (select id, row_number() over (order by md5(id::text)) as n from event_guests where source = 'free') k join (select id, row_number() over (order by md5(id::text || 'gu')) as n from invoices) i on i.n = k.n where u.id = k.id and k.n <= 30;
-- one sale for each thing a refunded, cancelled or deleted one can still hold, and one for each that no longer counts
create temp table held as select i.id, i.customer_id, md5('571 held ' || i.id)::uuid as own, (select it.id from invoice_items it where it.invoice_id = i.id order by it.id limit 1) as line, row_number() over (order by md5(i.id::text || 'he')) as n
  from invoices i where i.deleted_at is null and i.status in ('paid', 'unpaid') and i.customer_id is not null and exists (select 1 from invoice_items it where it.invoice_id = i.id) and not exists (select 1 from gone g where g.id = i.id)
   and not exists (select 1 from customer_reward_vouchers v join invoice_items it on it.id = v.source_id where it.invoice_id = i.id) and not exists (select 1 from credit_package_sales s where s.invoice_id = i.id)
   and not exists (select 1 from premium_bundle_sales s where s.invoice_id = i.id) and not exists (select 1 from purchased_therapy_entitlements s where s.invoice_id = i.id) order by n limit 24;
update invoices i set status = case h.n % 3 when 0 then i.status when 1 then 'refunded' else 'cancelled' end, deleted_at = case h.n % 3 when 0 then now() end from held h where h.id = i.id;
insert into customer_credit_lots select (jsonb_populate_record(null::customer_credit_lots, to_jsonb(l) || jsonb_build_object('id', h.own, 'customer_id', h.customer_id, 'source_type', v.source, 'source_record_id', h.line, 'original_amount', 50, 'remaining_amount', v.rest, 'status', v.status, 'reference_no', null))).*
  from (select * from customer_credit_lots order by id limit 1) l, held h join (values (1, 'credit_package', 50, 'active'), (2, 'credit_package', 50, 'active'), (3, 'premium_bundle', 50, 'active'), (4, 'premium_bundle', 50, 'active'), (5, 'credit_split', 50, 'active'), (6, 'credit_package_progress', 50, 'active'),
    (7, 'manual_legacy', 50, 'active'), (8, 'credit_package_progress', 0, 'active'), (9, 'credit_package_progress', 50, 'reversed')) v(n, source, rest, status) on v.n = h.n;
insert into credit_package_sales select (jsonb_populate_record(null::credit_package_sales, to_jsonb(s) || jsonb_build_object('id', h.own, 'customer_id', h.customer_id, 'invoice_id', h.id, 'invoice_item_id', h.line, 'credit_lot_id', case h.n when 1 then h.own end, 'bonus_credit_lot_id', case h.n when 2 then h.own end))).*
  from (select * from credit_package_sales order by id limit 1) s, held h where h.n in (1, 2, 11, 13, 24);
insert into premium_bundle_sales select (jsonb_populate_record(null::premium_bundle_sales, to_jsonb(s) || jsonb_build_object('id', h.own, 'customer_id', h.customer_id, 'invoice_id', h.id, 'invoice_item_id', h.line, 'paid_credit_lot_id', case h.n when 3 then h.own end, 'bonus_credit_lot_id', case h.n when 4 then h.own end))).*
  from (select * from premium_bundle_sales order by id limit 1) s, held h where h.n in (3, 4, 20);
insert into invoice_credit_splits(id, invoice_id, invoice_item_id, customer_id, amount, issued_lot_id) select own, id, line, customer_id, 50, own from held where n = 5;
insert into therapy_entitlements select (jsonb_populate_record(null::therapy_entitlements, to_jsonb(e) || jsonb_build_object('id', h.own, 'entitlement_no', 'X571-H' || h.n, 'customer_id', h.customer_id, 'status', v.status, 'qualification_group_id', case v.how when 'line' then md5('credit_pkg_item:' || h.line)::uuid else public.credit_package_reward_group(h.own) end))).*
  from (select * from therapy_entitlements order by id limit 1) e, held h join (values (10, 'line', 'pending_activation'), (11, 'package', 'pending_activation'), (12, 'line', 'active'), (13, 'package', 'cancelled'), (21, 'line', 'active'), (24, 'package', 'cancelled')) v(n, how, status) on v.n = h.n;
insert into purchased_therapy_entitlements select (jsonb_populate_record(null::purchased_therapy_entitlements, to_jsonb(e) || jsonb_build_object('id', h.own, 'entitlement_no', 'X571-P' || h.n, 'customer_id', h.customer_id, 'invoice_id', h.id, 'invoice_item_id', h.line, 'status', v.status, 'benefit_choice', null, 'voucher_entitlement_id', null))).*
  from (select * from purchased_therapy_entitlements order by id limit 1) e, held h join (values (14, 'pending_activation'), (15, 'scheduled'), (16, 'active'), (17, 'expired')) v(n, status) on v.n = h.n;
insert into customer_reward_vouchers select (jsonb_populate_record(null::customer_reward_vouchers, to_jsonb(v) || jsonb_build_object('id', h.own, 'customer_id', h.customer_id, 'status', x.status, 'issue_no', 1, 'source_type', x.source, 'source_id', case x.source when 'premium_bundle' then h.own when 'therapy_reward' then null else h.line end, 'entitlement_id', case x.source when 'therapy_reward' then h.own end))).*
  from (select * from customer_reward_vouchers order by id limit 1) v, held h join (values (18, 'invoice_voucher_sale', 'held'), (19, 'invoice_promotion_voucher', 'held'), (20, 'premium_bundle', 'held'), (21, 'therapy_reward', 'held'), (22, 'invoice_voucher_sale', 'redeemed'), (23, 'invented', 'held'), (24, 'therapy_reward', 'held')) x(n, source, status) on x.n = h.n;
-- a voucher on a sale whose money of this month was only taken back, and on one paid and refunded today; goods that did not all arrive
create temp table back as select p.id as payment, p.invoice_id, row_number() over (order by md5(p.id::text || 'ba')) as n from invoice_payments p join payment_methods m on m.id = p.payment_method_id and not coalesce(m.is_wallet_credit, false)
  join invoices i on i.id = p.invoice_id and i.deleted_at is null and i.status = 'paid' and i.discount_voucher_id is null where p.entry_kind = 'receipt' and not exists (select 1 from invoice_payments q where q.invoice_id = p.invoice_id and q.id <> p.id)
   and not exists (select 1 from invoice_refunds r where r.invoice_id = p.invoice_id) and exists (select 1 from invoice_items it where it.invoice_id = i.id and coalesce(it.line_discount_type, '') not in ('manual', 'percentage')) order by n limit 2;
update invoice_items set line_voucher_id = (select id from vouchers order by id limit 1) where invoice_id in (select invoice_id from back) and coalesce(line_discount_type, '') not in ('manual', 'percentage');
update invoice_payments p set effective_at = case b.n when 1 then '2026-09-10'::timestamptz else now() end from back b where b.payment = p.id;
insert into invoice_payments select (jsonb_populate_record(p, jsonb_build_object('id', md5(p.id::text || 'ba')::uuid, 'entry_kind', 'correction_reversal', 'corrects_payment_id', p.id, 'correction_reason', 'invented', 'correction_request_id', p.id, 'effective_at', now()))).* from invoice_payments p join back b on b.payment = p.id and b.n = 1;
insert into invoice_refunds(id, invoice_id, payment_id, amount, created_at) select md5(p.id::text || 'ba')::uuid, p.invoice_id, p.id, p.amount, now() from invoice_payments p join back b on b.payment = p.id and b.n = 2;
update transfer_requests set status = 'received_with_discrepancy' where id in (select id from transfer_requests order by md5(id::text || 'd') limit 4);
-- a payment taken back that nothing else of the sale is as early as; business dates of another month; a refund given wholly as credit; late fees
insert into invoice_payments select (jsonb_populate_record(null::invoice_payments, to_jsonb(p) || jsonb_build_object('id', md5(p.id::text || 'c2')::uuid, 'entry_kind', 'correction_reversal', 'corrects_payment_id', p.id, 'correction_reason', 'invented', 'correction_request_id', md5(p.id::text)::uuid, 'effective_at', p.effective_at - interval '40 days'))).*
  from (select * from invoice_payments p where entry_kind = 'receipt' and not exists (select 1 from invoice_payments r where r.corrects_payment_id = p.id) order by md5(id::text || 'c2') limit 6) p;
update invoices set business_date = business_date - 40 where id in (select id from invoices order by md5(id::text || 'wa') limit 7);
update invoice_refunds set created_at = now(), credit_returned = amount where id in (select id from invoice_refunds where payment_id is not null order by md5(id::text || 'cr') limit 3);
update invoice_items set line_kind = 'late_fee', quantity = 3 where id in (select l.id from invoice_items l join invoices i on i.id = l.invoice_id where i.deleted_at is null and i.status = 'paid' order by md5(l.id::text || 'lf') limit 8);
-- commission set aside for a payout that is not paid; affiliates whose customer record was deleted
update commissions set payout_id = (select payout_id from commissions where payout_id is not null order by id limit 1) where id in (select id from commissions where status = 'earned' and payout_id is null order by md5(id::text || 'pa') limit 5);
update customers set deleted_at = now() where id in (select customer_id from customer_affiliates where deleted_at is null order by md5(customer_id::text || 'af') limit 3);
-- people of one name, written in two words, in one and the other way round, whose ids are not in the order they came; deleted customers with the
-- inbox of a sign-up to check, of a health form that waits and of a registration; candidates without an email
create temp table made as select n, md5('571 made ' || n)::uuid as id from generate_series(1, 80) n;
insert into customers(id, full_name, phone, created_at) select id, case n when 1 then 'Zorvina Quell' when 2 then 'QUELL, Zorvina' when 3 then 'Zorvinaquell' else 'Zorvina (made) Quell' end, '+658109' || lpad(n::text, 4, '0'), '2026-09-20'::timestamptz - (rank() over (order by id)) * interval '1 day' from made where n <= 5;
insert into customers(id, full_name, phone, created_at) select id, 'Quell Zorvina', '+658109' || lpad(n::text, 4, '0'), '2026-09-01'::timestamptz - (rank() over (order by id)) * interval '1 day' from made where n between 65 and 76;   -- more of one name than the ten a sign-up shows
insert into customers(id, full_name, phone, email, deleted_at) select k.id, 'Deleted ' || k.n, '+658109' || lpad(k.n::text, 4, '0'), x.email, now() from made k join (
  select 20 + row_number() over (order by m.id) as n, u.email from affiliate_signup_matches m join auth.users u on u.id = m.auth_user_id where m.status = 'open'
  union all select 30 + row_number() over (order by h.survey_id), upper(h.typed_email) from health_survey_holds h where h.resolved_at is null and h.typed_email is not null
  union all select 40 + row_number() over (order by p.id), p.email from event_registration_people p where p.match = 'held' and p.email is not null) x on x.n = k.n;
update customers set email = null where id in (select unnest(candidate_ids) from (select candidate_ids from affiliate_signup_matches where status = 'open' order by id limit 4) x);
-- credit of the first two of them: a purchase used up whose sale was refunded, one used up whose sale stands, credit two sales name, and some given on
insert into customer_credit_lots select (jsonb_populate_record(null::customer_credit_lots, to_jsonb(l) || jsonb_build_object('id', md5('571 lot ' || v.n)::uuid, 'customer_id', md5('571 made ' || v.who)::uuid, 'source_type', 'credit_package', 'source_record_id', null, 'category', 'paid', 'original_amount', 50, 'remaining_amount', v.rest, 'status', 'active',
    'reference_no', null, 'reassigned_from_lot_id', case v.n when 5 then md5('571 lot 4')::uuid end))).* from (select * from customer_credit_lots order by id limit 1) l, (values (1, 1, 0), (2, 1, 0), (3, 1, 30), (4, 1, 0), (5, 2, 20)) v(n, who, rest);
insert into credit_package_sales select (jsonb_populate_record(null::credit_package_sales, to_jsonb(s) || jsonb_build_object('id', md5('571 sale ' || v.n)::uuid, 'customer_id', md5('571 made 1')::uuid, 'invoice_id', i.id, 'invoice_item_id', null, 'package_name_snapshot', 'Invented ' || v.n, 'sold_at', now() - v.days * interval '1 day',
    'credit_lot_id', case when v.n <> 4 then md5('571 lot ' || v.lot)::uuid end, 'bonus_credit_lot_id', case when v.n = 4 then md5('571 lot ' || v.lot)::uuid end))).*
  from (select * from credit_package_sales order by id limit 1) s, (values (1, 1, 'refunded', 50), (2, 2, 'paid', 40), (3, 3, 'paid', 30), (4, 3, 'paid', 20), (5, 4, 'paid', 10)) v(n, lot, state, days)
  join lateral (select i.id from invoices i where i.status::text = v.state and i.deleted_at is null order by md5(i.id::text || v.n) limit 1) i on true;
-- a consultant's records: one answer only and an earlier line in the log of another kind; a review whose first line is empty, or of another kind; a
-- note with a file and no word, one with neither; a file only; and an event's form with a note of the same day, of a later one
insert into survey_links(id, token, store_id, event_name) select id, 'x571-' || n, (select id from stores order by id limit 1), 'Invented roadshow' from made where n = 60;
insert into customers(id, full_name, phone) select id, 'Consulted ' || n, '+658109' || lpad(n::text, 4, '0') from made where n between 11 and 19;
insert into customers(id, full_name, phone, referred_by, deleted_at) select id, 'Invented ' || n, '8109' || lpad(n::text, 4, '0'), case n when 62 then md5('571 made 11')::uuid end, case n when 62 then now() end from made where n in (61, 62);   -- a phone stored without +65; somebody deleted whom one of them had referred
insert into health_surveys(id, customer_id, survey_no, full_name, source, survey_link_id, submitted_at, smokes, remarks_condition)
  select id, id, 'X571-' || n, 'Consulted ' || n, case when n >= 18 then 'public_form' else 'consultant' end, case when n >= 18 then md5('571 made 60')::uuid end, now() - interval '20 days', case when n = 11 then true end, case when n in (12, 13) then 'invented' end from made where n between 11 and 19;
insert into audit_logs(table_name, record_id, action, new_data, created_at) select 'health_surveys', md5('571 made ' || n)::uuid, action, data::jsonb, now() - days * interval '1 day' from (values
  (11, 'survey_printed', '{}', 15), (11, 'survey_particulars_edited', '{}', 10), (12, 'survey_remarks_read', '{"condition":"invented"}', 12), (12, 'health_survey_reviewed', '{"condition":"invented"}', 8),
  (13, 'health_survey_reviewed', '{"condition":" "}', 12), (13, 'health_survey_reviewed', '{"condition":"invented"}', 6)) v(n, action, data, days);
insert into consultant_notes(survey_id, remarks_condition, attachments, created_at) select md5('571 made ' || n)::uuid, word, files::jsonb, now() - days * interval '1 day' from (values (14, null, '[{"name":"invented.pdf"}]', 5), (15, ' ', '[]', 5), (15, null, '{}', 4), (18, 'invented', '[]', 20), (19, 'invented', '[]', 9)) v(n, word, files, days);
insert into health_survey_attachments(survey_id, storage_path, file_name, uploaded_at) select md5('571 made 16')::uuid, 'invented', 'invented.pdf', now() - interval '4 days';
insert into customer_remarks(customer_id, remark, remark_type, created_at) select md5('571 made ' || n)::uuid, 'invented', 'consultation', now() - days * interval '1 day' from (values (12, 1), (14, 30), (17, 2)) v(n, days);
-- people who came through an affiliate's link, one in each of the ways the note about it has words for
create temp table came as select p.id, p.registration_ref as ref, row_number() over (order by md5(p.id::text || 'rn')) as n from event_registration_people p where p.position = 1 order by 3 limit 16;
create temp table her as select c.id, public.normalize_customer_phone(c.phone) as ph, c.email from customers c join affiliate_accounts a on a.customer_id = c.id where c.deleted_at is null and c.email is not null and public.normalize_customer_phone(c.phone) is not null order by md5(c.id::text) limit 1;
update event_registrations r set referral_state = case when c.n = 16 then 'link_off' else 'valid' end, referral_code = 'X571CODE', referrer_customer_id = h.id from came c, her h where r.id = c.ref;
update event_registration_people p set match = x.match, referral_outcome = x.outcome, hold_reason = x.hold, referral_self_by = x.self::text[], phone_norm = case when x.same like '%p%' then h.ph else p.phone_norm end, email = case when x.same like '%e%' then upper(h.email) else p.email end,
    customer_id = case when x.known then coalesce(p.customer_id, md5('571 made 1')::uuid) end, is_test = x.test is not null, test_outcome = x.test::jsonb
  from came c, her h, (values (1, 'held', 'held', 'phone_in_use', null, 'p', false, null), (2, 'held', 'held', 'email_in_use', null, 'e', false, null), (3, 'held', 'held', 'phone_and_email_in_use', null, 'pe', false, null), (4, 'staff_created', 'check_waiting', 'phone_in_use', null, 'p', true, null),
    (5, 'staff_created', 'check_waiting', 'email_in_use', null, '', true, null), (6, 'test', null, null, null, 'p', false, '{"referral":"held","hold_reason":"phone_in_use"}'), (7, 'held', 'self', 'affiliate_name', '{name,phone,email}', 'pe', false, null), (8, 'exact', 'self', null, '{customer}', 'pe', true, null),
    (9, 'staff_created', 'self', null, '{phone}', 'p', true, null), (10, 'staff_created', 'check_confirmed', null, null, 'p', true, null), (11, 'staff_created', 'check_same_person', null, null, 'e', true, null), (12, 'exact', 'already_customer', null, null, '', true, null), (13, 'held', 'already_customer', null, null, '', false, null),
    (14, 'held', 'held', 'legacy_ambiguous', null, '', false, null), (15, 'test', null, null, null, '', false, '{"referral":"already_customer"}'), (16, 'exact', 'link_off', null, '{customer}', 'p', true, null)) x(n, match, outcome, hold, self, same, known, test) where c.id = p.id and x.n = c.n;
insert into referral_signup_checks(customer_id, referrer_customer_id, normalized_phone, status) select p.customer_id, h.id, h.ph, 'pending' from event_registration_people p join came c on c.id = p.id, her h where c.n in (4, 5) and p.customer_id is not null on conflict (customer_id) do update set status = 'pending', decided_at = null;
set local session_replication_role = origin;
\set rolled_back_after 1
\ir rows-571.sql
analyze invoices; analyze invoice_payments; analyze customer_remarks; analyze health_surveys; analyze transfer_requests;

-- ---------------------------------------------------------------------------------------------------------------------------------------
-- The old functions, kept beside: those 571 changes and the pages built on them. Among themselves they call the old ones.
create schema before571; grant usage on schema before571 to public;
create temp table kept(fn text primary key);
insert into kept select unnest(string_to_array('customer_email_match_key customer_centre_visit_days customer_centre_visits search_customers customer_survey_overview commission_reporting_rows affiliate_directory affiliate_signup_candidates affiliate_signup_matches_open health_survey_holds_list event_web_guest_extras event_web_referral_note invoice_sales_ledger sales_between dashboard_sales dashboard_sales_by_store dashboard_summary transfer_receipt_alerts invoice_list_page therapy_customer_summary customer_credit_balances stock_history_options stock_history_transfer report_affiliates affiliate_admin_directory referrer_list referrer_earnings referral_campaign_friends affiliate_leaderboard_friend_facts affiliate_leaderboard_rows affiliate_leaderboard_staff affiliate_portal_me affiliate_portal_dashboard affiliate_portal_earnings affiliate_portal_leaderboard affiliate_portal_campaign_progress affiliate_portal_network affiliate_portal_purchases calcom_customer_bookings customer_downline_visits stock_transfer_details invoice_staff_sales_ledger report_sales_by_service_staff report_sales_reconciliation affiliate_payout_overview affiliate_referrer_balances event_guest_list dashboard_alerts_summary', ' '));
set local check_function_bodies = off;
do $$
declare p record; m text; d text; g record;
begin
  for p in select x.oid, x.proname, x.proacl, pg_get_function_identity_arguments(x.oid) as args from pg_proc x join kept on kept.fn = x.proname where x.pronamespace = 'public'::regnamespace loop
    d := pg_get_functiondef(p.oid);
    for m in select fn from kept loop d := regexp_replace(d, '\mpublic\.' || m || '\(', 'before571.' || m || '(', 'g'); end loop;
    execute d;
    execute format('revoke all on function before571.%I(%s) from public', p.proname, p.args);
    for g in select distinct case when a.grantee = 0 then 'public' else a.grantee::regrole::text end as who from aclexplode(p.proacl) a loop
      execute format('grant execute on function before571.%I(%s) to %s', p.proname, p.args, g.who); end loop;
  end loop;
  if (select count(distinct proname) from pg_proc where pronamespace = 'before571'::regnamespace) <> (select count(*) from kept) then raise exception 'a function to compare is not there: %', (select string_agg(fn, ', ') from kept where not exists (select 1 from pg_proc where pronamespace = 'before571'::regnamespace and proname = fn)); end if;
end $$;
-- The old Therapy list left people of one name in any order; 571 settles it by the customer (as 409 did on the other lists), so the old one is asked for the same here.
do $$ declare d text := pg_get_functiondef('before571.therapy_customer_summary(text,integer,integer,boolean)'::regprocedure); a constant text := E'order by j.full_name\n'; begin
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception 'the old Therapy list is not as this test knows it'; end if;
  execute replace(d, a, E'order by j.full_name, j.id\n'); end $$;
set local check_function_bodies = on;

\ir ../../../supabase/571_faster_reads.sql
set local lock_timeout = '10s';
\if :{?broken}
\ir :broken
\endif

-- ---------------------------------------------------------------------------------------------------------------------------------------
-- Every kind of login: each role there is (a role added later as well), Staff of the two stores that sell most, Staff of none, somebody
-- who left, an invitation not taken up, an affiliate, a login that is nobody's, not signed in, and the server's own.
create temp table who(n serial, k text primary key, id uuid, r text);
do $$
declare x record; u uuid;
begin
  for x in select 'role ' || e as k, e::text as role, true as active, null::int as store, 'accepted' as inv from unnest(enum_range(null::user_role)) e
           union all values ('staff, busiest store', 'staff', true, 1, 'accepted'), ('staff, second store', 'staff', true, 2, 'accepted'), ('staff, both', 'staff', true, 3, 'accepted'), ('staff who left', 'staff', false, 1, 'accepted'), ('staff not joined yet', 'staff', true, 1, 'pending') loop
    u := md5('571 login ' || x.k)::uuid;
    insert into auth.users(id, email) values (u, 'x571-' || u || '@example.com');
    insert into profiles(id, full_name, email, role, is_active) values (u, 'X571 ' || x.k, 'x571-' || u || '@example.com', x.role::user_role, x.active)
      on conflict (id) do update set full_name = excluded.full_name, role = excluded.role, is_active = excluded.is_active;
    update profiles set invitation_status = x.inv where id = u;
    insert into user_store_assignments(user_id, store_id)
      select u, s.id from (select st.id, row_number() over (order by (select count(*) from invoices i where i.store_id = st.id) desc, st.id) as rn from stores st where st.deleted_at is null) s
       where (x.store = 3 and s.rn <= 2) or s.rn = x.store;
    insert into who(k, id, r) values (x.k, u, 'authenticated');
  end loop;
  insert into who(k, id, r) select 'an affiliate', a.auth_user_id, 'authenticated' from affiliate_accounts a where a.status = 'claimed' and a.auth_user_id is not null
    order by (select count(*) from commissions c where c.referrer_customer_id = a.customer_id) desc, a.auth_user_id limit 1;
  insert into who(k, id, r) values ('nobody''s login', gen_random_uuid(), 'authenticated'), ('not signed in', null, 'anon'), ('the server', null, 'service_role'),
    ('the database', (select id from who where k = 'role owner'), current_user);   -- part A only: what no login may call itself, as the functions that call it for the Owner do
end $$;
create function pg_temp.claims(w who) returns text language sql as $$ select case when w.id is null then json_build_object('role', w.r) else json_build_object('sub', w.id, 'role', w.r) end::text $$;

-- ---------------------------------------------------------------------------------------------------------------------------------------
-- A. The questions: ordinary ones made from the rows there are, and odd ones.
create temp table ask(n serial, fn text, args text, sorted boolean default true);  -- sorted: the order of the answer counts
create temp table typed(q text);
insert into typed select unnest(array[null, '', '   ', 'a', 'e', '%', '_', '%%', '\', '''', '"', ',', '(', 'zzqqxx', '65', '8109', '+65 8109 0000', '6581090000', '(8109)', '....8109', 'LEGACY', '@', '.com', 'é', '李', 'မြန်မာ', 'X571-1', '+65 8109 0061', repeat('x', 200)]);
insert into typed select q from (select lower(split_part(full_name, ' ', 1)) as q from (select full_name from customers where deleted_at is null order by md5(id::text) limit 3) x
  union select full_name from (select full_name from customers where deleted_at is null order by md5(id::text || 'b') limit 2) x
  union select phone from (select phone from customers where phone is not null order by md5(id::text) limit 3) x
  union select substr(phone, 4, 4) || ' ' || substr(phone, 8) from (select phone from customers where phone like '+65%' order by md5(id::text) limit 2) x
  union select email from (select email from customers where email is not null order by md5(id::text) limit 2) x
  union select survey_no from (select survey_no from health_surveys order by md5(id::text) limit 1) x
  union select invoice_no from (select invoice_no from invoices order by md5(id::text) limit 2) x
  union (select id::text from customers where deleted_at is null order by md5(id::text || 'i') limit 1)) y;
create temp table shop(n int, id uuid); insert into shop select row_number() over (order by (select count(*) from invoices i where i.store_id = s.id) desc, s.id), s.id from stores s where s.deleted_at is null;

insert into ask(fn, args) select 'search_customers', format('p_query => %L', q) from typed;
insert into ask(fn, args) select 'search_customers', a from unnest(array['p_offset => 50', 'p_offset => 1000000', 'p_limit => 200', 'p_limit => 1000', 'p_limit => 0', 'p_limit => -1, p_offset => -1', 'p_limit => null, p_offset => null', 'p_visited => ''visited''', 'p_visited => ''not_visited''', 'p_visited => ''x''',
  'p_source => ''none''', 'p_source => ''nonsense''', 'p_visit_from => ''2026-08-01''', 'p_visit_from => ''2026-08-01'', p_visit_to => ''2026-12-31''', 'p_query => ''a'', p_visited => ''visited'', p_offset => 10', 'p_visited => ''not_visited'', p_visit_from => ''2026-08-01''']) a;
insert into ask(fn, args) select 'search_customers', format(a, (now() at time zone 'Asia/Singapore')::date - 20) from unnest(array['p_visit_to => %1$L', 'p_visit_from => %1$L, p_visit_to => %1$L']) a;   -- the day the people above were at the centre
insert into ask(fn, args) select 'search_customers', format('p_source => %L', id) from (select id from customer_source_options order by id limit 2) x;
insert into ask(fn, args) select 'customer_survey_overview', format('%L, %L, 50, 0', q, f) from typed, unnest(array['all', 'with_survey', 'no_survey', 'with_remarks']) f where f = 'all' or coalesce(q, '') in ('a', '8109', '%', '');
insert into ask(fn, args) select 'customer_survey_overview', format('null, %L, %s', f, l) from unnest(array['all', 'with_survey', 'no_survey', 'with_remarks', null, 'nonsense']) f, unnest(array['50, 50', '7, 371', '50, 1000', '50, 1000000', '200, 0', '1000, 0', '0, 0', '-1, -1', 'null, null', '51, 0']) l;
insert into ask(fn, args) select 'invoice_list_page', format('p_search => %L', q) from typed;
insert into ask(fn, args) select 'invoice_list_page', format('p_sort_field => %L, p_sort_dir => %L, p_limit => %s, p_offset => %s', f, d, 25 + 25 * (length(f) % 3), 25 * (length(d) % 3)) from unnest(array['invoice_no', 'created_at', 'business_date', 'customer', 'store', 'total', 'outstanding', 'status', '', 'nonsense', null]) f, unnest(array['asc', 'desc', null]) d;
insert into ask(fn, args) select 'invoice_list_page', a from unnest(array['p_date_mode => ''confirmed''', 'p_date_mode => ''pending''', 'p_date_mode => ''x''', 'p_date_mode => null', 'p_date_from => ''2026-12-01''', 'p_date_to => ''2026-10-31''', 'p_date_from => ''2026-12-10'', p_date_to => ''2026-12-01''', 'p_limit => 200', 'p_limit => 1000', 'p_limit => 0', 'p_limit => -5, p_offset => -3',
  'p_limit => null, p_offset => null', 'p_offset => 1000000', 'p_search => ''cash'', p_sort_field => ''customer''', 'p_search => ''8 Aug 2026''', 'p_search => ''24/12/2026''', 'p_search => ''2026-12''', 'p_search => ''PayNow'', p_status => ''paid''']) a;
insert into ask(fn, args) select 'invoice_list_page', format('p_status => %L', s) from unnest(enum_range(null::invoice_status)::text[] || 'nonsense'::text) s;
insert into ask(fn, args) select 'invoice_list_page', format('p_store_id => %L, p_sort_field => ''total''', id) from (select id from shop where n <= 2 union all select gen_random_uuid()) x;
insert into ask(fn, args) select f, format('%L, %L, %L', p, a, b) || case when f = 'dashboard_sales' then format(', %L', s) else '' end from (values ('day', null, null), ('week', null, null), ('month', null, null), ('year', null, null), ('all', null, null), ('custom', '2026-08-01', '2026-12-31'), ('custom', '2026-12-01', null), ('custom', '2026-12-10', '2026-12-01'), ('custom', null, null), ('nonsense', null, null), (null, null, null)) v(p, a, b),
  unnest(array['dashboard_sales', 'dashboard_sales_by_store']) f, (select null::uuid as s union all select id from shop where n <= 2) x where f = 'dashboard_sales' or s is null;
insert into ask(fn, args) select f, '' from unnest(array['dashboard_summary', 'dashboard_alerts_summary', 'transfer_receipt_alerts', 'health_survey_holds_list', 'affiliate_signup_matches_open', 'affiliate_portal_me', 'affiliate_portal_dashboard', 'affiliate_portal_earnings', 'affiliate_portal_leaderboard', 'affiliate_portal_campaign_progress', 'affiliate_portal_network', 'affiliate_portal_purchases', 'affiliate_leaderboard_staff', 'affiliate_payout_overview', 'affiliate_referrer_balances']) f;
insert into ask(fn, args) select f, '' from unnest(array['affiliate_directory', 'report_affiliates', 'affiliate_admin_directory', 'referrer_list']) f;
insert into ask(fn, args, sorted) select f, '', false from unnest(array['commission_reporting_rows', 'customer_centre_visit_days', 'customer_centre_visits', 'invoice_sales_ledger', 'invoice_staff_sales_ledger']) f;
insert into ask(fn, args, sorted) select f, a, false from unnest(array['report_sales_by_service_staff', 'report_sales_reconciliation']) f, unnest(array['', 'p_from => ''2026-08-01'', p_to => ''2026-10-31''', 'p_from => ''2026-12-10'', p_to => ''2026-12-01''']) a;
insert into ask(fn, args) select 'therapy_customer_summary', format('%L, 50, 0, %s', q, a) from typed, unnest(array['false', 'true', 'null']) a where length(coalesce(q, '')) < 20;
insert into ask(fn, args) select 'therapy_customer_summary', a from unnest(array['null, 5, 5, false', 'null, 200, 0, false', 'null, 1000, 0, false', 'null, 0, 0, false', 'null, null, null, null', 'null, 10, 1000000, false']) a;
insert into ask(fn, args) select 'customer_credit_balances', format('%L', id) from (select null::uuid as id union all select gen_random_uuid() union all (select id from made where n <= 2) union all (select distinct customer_id from customer_credit_lots limit 30) union all (select customer_id from (select distinct customer_id from invoices) y order by md5(customer_id::text) limit 10)) x;
insert into ask(fn, args) select 'stock_history_options', format('%L, %L, %s', k, q, o) from unnest(array['products', 'locations', 'people', 'types', 'nonsense', null]) k, (values ('', 0), ('a', 0), (null, 5), ('zzqq', 0)) v(q, o);
insert into ask(fn, args) select f, format('%L', id) from (select null::uuid as id union all select gen_random_uuid() union all (select id from transfer_requests order by md5(id::text) limit 40)) x, unnest(array['stock_history_transfer', 'stock_transfer_details']) f;
insert into ask(fn, args) select 'event_web_guest_extras', format('%L', id) from (select id from events order by id limit 4) x union all select 'event_web_guest_extras', 'null';
insert into ask(fn, args) select 'event_guest_list', format('%L', id) from (select id from events order by id limit 4) x union all select 'event_guest_list', 'null';
insert into ask(fn, args, sorted) select 'calcom_customer_bookings', a, false from unnest(array['array(select id from customers where referred_by is not null)', 'array(select customer_id from health_surveys order by id limit 300), ''2026-12-01''', 'array(select id from customers order by md5(id::text) limit 500), ''2026-10-15''', '''{}''', 'null']) a;
insert into ask(fn, args) select 'event_web_referral_note', format('%L', id) from (select id from event_registration_people order by md5(id::text) limit 25) x union select 'event_web_referral_note', format('%L', id) from came;
insert into ask(fn, args) select f, format('%L', id) from (select null::uuid as id union all select gen_random_uuid() union all (select distinct referred_by from customers where referred_by is not null limit 8)) x, unnest(array['customer_downline_visits', 'referrer_earnings']) f;
insert into ask(fn, args) select 'affiliate_signup_candidates', format('%L, %L, %L, %L', f, p, n, e) from (
  (select null::uuid as f, phone as p, full_name as n, email as e from customers where deleted_at is null order by md5(id::text) limit 25)
  union all (select null, null, upper(full_name), null from customers where deleted_at is null order by md5(id::text || 'c') limit 10)
  union all (select null, regexp_replace(phone, '^\+65', ''), null, upper(email) from customers where phone like '+65%' order by md5(id::text || 'd') limit 10)
  union all (select id, phone, full_name, email from customers order by md5(id::text || 'e') limit 5)
  union all values (null::uuid, null, null, null), (null, '', '', ''), (null, '8109 0000', 'A', 'nobody@example.com'), (null, 'abc', '(x)', '@'), (null, null, 'Zorvina Quell', null), (null, null, 'zorvinaquell', null), (md5('571 made 1')::uuid, '81090002', 'Quell Zorvina', null)) y;

\if :{?quick}
delete from ask where n not in (select n from (select n, row_number() over (partition by fn order by n) as rn from ask) x where rn <= 3);
\endif
\set only_a false
\if :{?of}
select :slice > 0 as only_a \gset
delete from ask where :slice = 0 or n % :of <> :slice % :of;
\endif
\if :{?only}
delete from ask where fn <> all (string_to_array(:'only', ' '));
\set only_a true
\endif
create temp table told(n serial, who text, fn text, args text, was text, now text, ms_was float8, ms_now float8); grant all on told to public; grant usage on sequence pg_temp.told_n_seq to public; grant select on ask, who to public;
create function pg_temp.answer(p text) returns text language plpgsql as $$ declare r text; c text; m text; begin execute p into r; return r;
exception when others then get stacked diagnostics c = returned_sqlstate, m = message_text; return 'refused ' || c || ' ' || m; end $$;
create function pg_temp.side_by_side(p_who text) returns void language plpgsql as $$
declare x record; a text; b text; q text; t0 timestamptz; t1 timestamptz; t2 timestamptz;
begin
  for x in select * from ask order by n loop
    q := 'select count(*) || '':'' || coalesce(md5(string_agg(x::text, E''\n'' order by ' || case when x.sorted then 'x.ordinality' else 'x::text' end || ')), '''') from %s.' || x.fn || '(' || replace(x.args, '%', '%%') || ')' || case when x.sorted then ' with ordinality' else '' end || ' x';
    t0 := clock_timestamp(); a := pg_temp.answer(format(q, 'before571')); t1 := clock_timestamp(); b := pg_temp.answer(format(q, 'public')); t2 := clock_timestamp();
    insert into told(who, fn, args, was, now, ms_was, ms_now) values (p_who, x.fn, x.args, a, b, extract(epoch from t1 - t0) * 1000, extract(epoch from t2 - t1) * 1000);
  end loop;
end $$;
grant execute on function pg_temp.answer(text), pg_temp.side_by_side(text) to public;
create function pg_temp.each_login(p_do text) returns void language plpgsql as $$  -- p_do: a statement that takes the login's name
declare w who; begin
  for w in select * from who order by n loop
    perform set_config('request.jwt.claims', pg_temp.claims(w), true), set_config('request.jwt.claim.sub', coalesce(w.id::text, ''), true); execute 'set local role ' || w.r;
    execute p_do using w.k; reset role; end loop;
  perform set_config('request.jwt.claims', '', true), set_config('request.jwt.claim.sub', '', true);
end $$;
select pg_temp.each_login('select pg_temp.side_by_side($1)');
do $$
declare x record; d record;
begin
  for x in select fn, count(*) as n, count(distinct who) as logins, count(*) filter (where was like 'refused%') as refused, count(*) filter (where was not like 'refused%' and was not like '0:%') as filled, count(*) filter (where was is distinct from now) as bad,
                  round(avg(ms_was) filter (where was not like 'refused%')::numeric, 1) as ms_was, round(avg(ms_now) filter (where was not like 'refused%')::numeric, 1) as ms_now from told group by fn order by min(n) loop
    perform pg_temp.check(x.bad = 0, format('A  %s: %s answers for %s logins (%s with rows, %s refused) are what they were; %s ms, now %s', x.fn, x.n, x.logins, x.filled, x.refused, x.ms_was, x.ms_now));
    if x.filled = 0 then insert into bare(msg) values ('A  ' || x.fn); end if;
  end loop;
  for d in select * from told where was is distinct from now order by n limit 20 loop raise notice 'DIFFERENT  % (%) for %: was % now %', d.fn, left(d.args, 120), d.who, left(d.was, 120), left(d.now, 120); end loop;
end $$;
select pg_temp.check((select count(*) from (select email as e from customers union all select x from unnest(array[null, '', ' ', '@', 'a@', 'A.B.c+d@GoogleMail.com', ' x@y.z ', 'a b@c.d']) x) y where before571.customer_email_match_key(e) is distinct from public.customer_email_match_key(e)) = 0, 'A  customer_email_match_key gives every address, and none, the key it had');

\if :{?also}
\ir :also
\endif
\if :only_a
\else
-- ---------------------------------------------------------------------------------------------------------------------------------------
-- B. The nine: a part, and the read it stands for as the page asks it. how: '' the order counts; 'any' it does not (the page files the
--    rows by a key, or the read has no order); 'lists' an object whose lists have none.
create temp table reads(fn text, part text, sql text, how text default '');
create function pg_temp.t(p text) returns text language sql as $$ select 'select coalesce(json_agg(t), ''[]'') from (' || p || ') t' $$;
insert into reads(fn, part, sql, how) values
('invoice_open', 'invoice', 'select (select to_json(t) from (select * from invoices where id = $1) t)', ''), ('invoice_open', 'names', 'select to_json(invoice_display_names($1))', ''), ('invoice_open', 'goods', 'select to_json(invoice_goods_status($1))', ''),
('invoice_open', 'bill_to', 'select to_json(invoice_bill_to_source($1))', ''), ('invoice_open', 'payment_sources', 'select to_json(invoice_payment_credit_sources($1))', ''), ('invoice_open', 'items', pg_temp.t('select * from invoice_items where invoice_id = $1'), ''),
('invoice_open', 'payments', pg_temp.t('select * from invoice_payments where invoice_id = $1'), ''), ('invoice_open', 'service_staff', pg_temp.t('select staff_id from invoice_service_staff where invoice_id = $1'), ''), ('invoice_open', 'financial', 'select to_json(invoice_financial_position($1))', ''),
('invoice_open', 'event_guests', 'select to_json(invoice_event_guests($1))', ''), ('invoice_open', 'refunds', pg_temp.t('select id, payment_id, amount, credit_returned, created_at, reason from invoice_refunds where invoice_id = $1'), ''),
('invoice_open', 'promotion_items', pg_temp.t('select * from promotion_items where promotion_id = any (array(select promotion_id from invoice_items where invoice_id = $1 and line_kind = ''promotion'' and promotion_id is not null))'), 'any'),
('invoice_open', 'promotion_selections', pg_temp.t('select * from invoice_promotion_selections where invoice_item_id = any (array(select id from invoice_items where invoice_id = $1))'), 'any'),
('invoice_open', 'vouchers', pg_temp.t('select * from vouchers where id in (select line_voucher_id from invoice_items where invoice_id = $1 union select discount_voucher_id from invoices where id = $1)'), 'any'),
('invoice_open', 'exchange', 'select case when (select is_exchange from invoices where id = $1) then to_json(exchange_invoice_details($1)) end', ''),
('invoice_open', 'revisions', pg_temp.t('select id, invoice_id, revision_no, edited_by, edit_reason, edited_at from invoice_revisions where invoice_id = $1 order by revision_no desc'), ''),
('invoice_open', 'cancel_plan', 'select case when f->>''status'' = ''cancelled'' and (f->>''refund_due'')::numeric > 0.005 then to_json(invoice_action_plan($1, ''cancel'', ''[]'')) end from (select invoice_financial_position($1) f) x', ''),
('invoice_open', 'effective_affiliate', 'select to_json(invoice_effective_affiliate($1))', ''), ('invoice_open', 'revision_history', pg_temp.t('select * from invoice_revision_history($1)'), ''), ('invoice_open', 'request', 'select to_json(invoice_request_status($1))', ''),
('invoice_open', 'customer', pg_temp.t('select id, full_name, phone, email, referred_by, date_of_birth from customers where id = (select customer_id from invoices where id = $1)'), ''),
('invoice_open', 'credit_balances', 'select (select to_json(customer_credit_balances(customer_id)) from invoices where id = $1 and customer_id is not null)', ''), ('invoice_open', 'wallet_availability', 'select (select to_json(invoice_wallet_availability(id)) from invoices where id = $1 and customer_id is not null)', ''),
('invoice_open', 'credit_receivers', 'select (select to_json(invoice_credit_receivers(id)) from invoices where id = $1 and customer_id is not null and status not in (''paid'', ''cancelled'', ''refunded'', ''completed_foc''))', ''),
('invoice_open', 'staff_may_correct', 'select to_json(staff_may_correct_invoice($1))', ''), ('invoice_open', 'refund_options', 'select to_json(invoice_refund_options($1))', 'lists'),
('invoice_open', 'waiting_sales', pg_temp.t('select s.id, s.status, s.warehouse_id, s.source_store_id, s.invoice_item_id, row_to_json(p.*) as special_products, s.sale_no from special_sales s left join lateral (select p1.name from special_products p1 where p1.id = s.special_product_id limit 1) p on true where s.invoice_id = $1'), ''),
('invoice_open', 'waiting_rentals', pg_temp.t('select s.id, s.status, s.warehouse_id, s.source_store_id, s.invoice_item_id, row_to_json(p.*) as special_products, s.rental_no from rentals s left join lateral (select p1.name from special_products p1 where p1.id = s.special_product_id limit 1) p on true where s.invoice_id = $1'), ''),
('invoice_open', 'rentals_awaiting_return', 'select to_json(invoice_rentals_awaiting_return($1))', ''), ('invoice_open', 'benefit_review', 'select to_json(invoice_benefit_review_options($1))', ''), ('invoice_open', 'document_links', pg_temp.t('select * from document_links(''invoice'', $1)'), ''),
('invoice_open', 'warehouses', pg_temp.t('select id, name from warehouses where deleted_at is null order by name'), ''),
('dashboard_sales_view', 'sales', 'select to_json(dashboard_sales($1, $2))', ''), ('dashboard_sales_view', 'by_store', pg_temp.t('select * from dashboard_sales_by_store($1)'), ''),
('dashboard_sales_view', 'credit', 'select to_json(dashboard_credit_spend($1, $2))', ''), ('dashboard_sales_view', 'credit_by_store', pg_temp.t('select * from dashboard_credit_by_store($1)'), ''),
('dashboard_cards', 'transfers_pending', 'select to_json(count(*)) from transfer_requests where status = ''pending''', ''), ('dashboard_cards', 'approvals_pending', 'select to_json(count(*)) from approval_requests where request_type in (''invoice_refund'', ''invoice_cancel'', ''adjustment'') and status = ''pending''', ''),
('dashboard_cards', 'summary', 'select to_json(dashboard_summary())', ''), ('dashboard_cards', 'today', 'select to_json(dashboard_sales(''day''))', ''), ('dashboard_cards', 'products_count', 'select to_json(count(*)) from products where deleted_at is null', ''),
('dashboard_cards', 'warehouses_count', 'select to_json(count(*)) from warehouses where deleted_at is null', ''), ('dashboard_cards', 'stores_count', 'select to_json(count(*)) from stores where deleted_at is null', ''),
('dashboard_cards', 'rentals', pg_temp.t('select id, status, expected_return_date from rentals where status in (''paid'', ''active'') order by id'), ''), ('dashboard_cards', 'transfer_alerts', 'select to_json(transfer_receipt_alerts())', ''),
('dashboard_cards', 'customer_sources', pg_temp.t('select * from report_customer_sources(null, null)'), ''), ('dashboard_cards', 'negative_stock', pg_temp.t('select * from tiktok_negative_stock_alerts()'), ''), ('dashboard_cards', 'alerts', 'select to_json(dashboard_alerts_summary())', ''),
('dashboard_cards', 'foc_lines', pg_temp.t('select * from report_foc_lines($1, null)'), ''), ('dashboard_cards', 'store_names', pg_temp.t('select id, name from stores'), ''),
('dashboard_cards', 'low_stock', pg_temp.t('select ''warehouse'' as kind, p.name, p.sku, (select w.name from warehouses w where w.id = i.warehouse_id) as place, i.current_qty, i.low_stock_threshold from warehouse_inventory i join products p on p.id = i.product_id where i.low_stock_threshold > 0 and i.current_qty <= i.low_stock_threshold
    union all select ''store'', p.name, p.sku, (select s.name from stores s where s.id = i.store_id), i.current_qty, i.low_stock_threshold from store_inventory i join products p on p.id = i.product_id where i.low_stock_threshold > 0 and i.current_qty <= i.low_stock_threshold'), 'any'),
('event_view', 'guests', 'select to_json(event_guest_list($1))', ''), ('event_view', 'extras', 'select to_json(event_web_guest_extras($1))', ''), ('event_view', 'vip_places', 'select to_json(event_vip_places($1))', ''), ('event_view', 'entry', 'select to_json(event_entry($1))', ''),
('event_view', 'planning', 'select to_json(event_planning_list($1))', ''), ('event_view', 'staff_notes', 'select to_json(event_staff_notes_list($1))', ''),
('exchanges_page', 'exchanges', pg_temp.t('select * from product_exchanges order by created_at desc'), ''), ('exchanges_page', 'invoices', pg_temp.t('select id, invoice_no, exchange_id, instalment_method_id, instalment_months from invoices where is_exchange = true'), 'any'),
('exchanges_page', 'stores', pg_temp.t('select * from stores where deleted_at is null and is_active = true order by name'), ''), ('exchanges_page', 'customers', pg_temp.t('select id, full_name, phone, email, referred_by from customers where id = any (array(select customer_id from product_exchanges))'), 'any'),
('report_core', 'invoices', pg_temp.t('select * from invoices where deleted_at is null order by id'), ''), ('report_core', 'stores', pg_temp.t('select * from stores order by id'), ''),
('report_core', 'items', pg_temp.t('select id, product_id, special_product_id, quantity, line_total, line_discount, invoice_id, line_kind, voucher_id, promotion_id, topup_amount, line_voucher_id from invoice_items order by id'), ''),
('report_core', 'refunds', pg_temp.t('select id, invoice_id, request_id, amount, credit_returned, outcome from invoice_refunds order by id'), ''), ('report_core', 'ledger', pg_temp.t('select * from invoice_sales_ledger() order by sales_date, event_id'), ''),
('special_page', 'products', pg_temp.t('select * from special_products where deleted_at is null order by name'), ''), ('special_page', 'products_all', pg_temp.t('select id, name, product_id from special_products'), ''), ('special_page', 'sales', pg_temp.t('select * from special_sales order by created_at desc'), ''),
('special_page', 'rentals', pg_temp.t('select * from rentals order by created_at desc'), ''), ('special_page', 'customers', pg_temp.t('select id, full_name, phone, email, referred_by from customers where id = any (array(select customer_id from special_sales union select customer_id from rentals))'), 'any'),
('special_page', 'invoices', pg_temp.t('select id, invoice_no, status from invoices where id = any (array(select invoice_id from special_sales union select invoice_id from rentals union select late_fee_invoice_id from rentals))'), 'any'),
('special_page', 'waiting', pg_temp.t('select * from special_docs_awaiting_fulfilment()'), ''), ('special_page', 'waiting_marks', pg_temp.t('select m.* from (select array_agg(doc_id) as ids from special_docs_awaiting_fulfilment()) w cross join lateral special_waiting_collected(w.ids) m where w.ids is not null'), 'any'),
('special_page', 'waiting_availability', 'select coalesce(json_object_agg(p, json_build_object(''data'', (select coalesce(json_agg(t), ''[]'') from special_product_availability(p) t), ''error'', null)), ''{}'') from (select distinct special_product_id as p from special_docs_awaiting_fulfilment()) x', ''),
('special_page', 'products_available', pg_temp.t('select * from products_available_as_special()'), ''),
('app_lists', 'stores', pg_temp.t('select * from stores where deleted_at is null and is_active = true order by name'), ''), ('app_lists', 'stores_all', pg_temp.t('select * from stores order by name'), ''), ('app_lists', 'products', pg_temp.t('select * from products where deleted_at is null and is_active = true order by name'), ''),
('app_lists', 'product_costs', pg_temp.t('select id, default_cost_price from products'), ''), ('app_lists', 'payment_methods', pg_temp.t('select * from payment_methods where deleted_at is null and is_active = true order by name'), ''), ('app_lists', 'wallet_method_ids', pg_temp.t('select id from payment_methods where is_wallet_credit = true'), ''),
('app_lists', 'store_product_prices', pg_temp.t('select * from store_product_prices where deleted_at is null order by id'), ''), ('app_lists', 'store_prices_active', pg_temp.t('select store_id, product_id, selling_price, is_active from store_product_prices where is_active = true'), 'any'),
('app_lists', 'store_price_pairs', pg_temp.t('select store_id, product_id from store_product_prices where deleted_at is null and is_active = true order by id'), ''), ('app_lists', 'vouchers', pg_temp.t('select * from vouchers where deleted_at is null and is_active = true order by name'), ''),
('app_lists', 'promotions', pg_temp.t('select * from promotions where deleted_at is null and is_active = true order by name'), ''), ('app_lists', 'promotion_choice_groups', pg_temp.t('select * from promotion_choice_groups'), ''), ('app_lists', 'promotion_items', pg_temp.t('select * from promotion_items'), ''), ('app_lists', 'promotion_choice_options', pg_temp.t('select * from promotion_choice_options'), ''),
('app_lists', 'store_inventory', pg_temp.t('select store_id, product_id, current_qty from store_inventory'), ''), ('app_lists', 'warehouse_inventory', pg_temp.t('select warehouse_id, product_id, current_qty from warehouse_inventory'), ''),
('app_lists', 'profiles_active', pg_temp.t('select id, full_name, role, work_phone, is_active from profiles where deleted_at is null and is_active = true'), ''), ('app_lists', 'profile_names', pg_temp.t('select id, full_name from profiles'), ''),
('app_lists', 'my_assigned_store_id', 'select to_json(my_assigned_store_id())', ''), ('app_lists', 'my_assigned_stores', pg_temp.t('select * from my_assigned_stores()'), ''), ('app_lists', 'special_products', pg_temp.t('select * from special_products where deleted_at is null and is_active = true order by name'), ''),
('app_lists', 'therapy_packages', pg_temp.t('select * from unlimited_therapy_packages where deleted_at is null and is_active = true order by duration_months'), ''), ('app_lists', 'therapy_store_prices', pg_temp.t('select * from unlimited_therapy_store_prices where deleted_at is null'), ''),
('app_lists', 'voucher_store_prices', pg_temp.t('select * from voucher_store_prices where deleted_at is null'), ''), ('app_lists', 'promotion_store_prices', pg_temp.t('select * from promotion_store_prices where deleted_at is null'), ''), ('app_lists', 'active_foc_reasons', pg_temp.t('select * from active_foc_reasons()'), ''),
('app_lists', 'therapy_services', pg_temp.t('select * from therapy_services where is_active = true order by name'), ''), ('app_lists', 'therapy_service_stores', pg_temp.t('select * from therapy_service_stores'), ''), ('app_lists', 'suppliers', pg_temp.t('select id, name, phone, is_active, deleted_at from suppliers order by name'), ''),
('app_lists', 'product_suppliers', pg_temp.t('select product_id, supplier_id from product_suppliers'), ''), ('app_lists', 'class_vouchers', pg_temp.t('select voucher_id from class_vouchers'), ''), ('app_lists', 'warehouses', pg_temp.t('select * from warehouses where deleted_at is null and is_active = true order by name'), ''),
('app_lists', 'exchange_affiliates', pg_temp.t('select a.id, a.customer_id, a.status, a.manually_suspended, (select json_build_object(''full_name'', c.full_name, ''phone'', c.phone) from customers c where c.id = a.customer_id) as customer from customer_affiliates a where a.deleted_at is null'), 'any'),
('app_lists', 'my_store_staff', pg_temp.t('select s.* from (select array_agg(store_id) as ids from my_assigned_stores()) m cross join lateral store_commission_staff(m.ids[1]) s where cardinality(m.ids) = 1'), '');
create temp table call(fn text, call text, a1 text default '', a2 text default '');
insert into call select 'invoice_open', format('invoice_open(%L)', id), format('%L::uuid', id) from (
  select id from (select id, row_number() over (partition by status, is_exchange, is_topup, deleted_at is null order by md5(id::text)) as rn from invoices) x where rn <= 2
  union select invoice_id from (select invoice_id, row_number() over (partition by line_kind order by md5(invoice_id::text)) as rn from invoice_items) x where rn <= 2
  union (select original_invoice_id from product_exchanges order by 1 limit 3) union (select invoice_id from special_sales order by 1 limit 3) union (select invoice_id from rentals order by 1 limit 3) union (select invoice_id from rentals where status = 'cancelled' order by 1 limit 3) union (select i.id from storage.objects o join invoices i on o.name ~ ('/invoice/' || i.invoice_no || '[.]') where o.bucket_id = 'invoice-pdfs' order by 1 limit 6) union (select invoice_id from invoice_refunds order by 1 limit 4)
  union (select i.id from invoices i where i.discount_voucher_id is not null and not exists (select 1 from invoice_items l where l.invoice_id = i.id and l.line_voucher_id = i.discount_voucher_id) order by 1 limit 2) union select gen_random_uuid() union select null) y;
insert into call select 'dashboard_sales_view', format('dashboard_sales_view(%L, %L, %L, %L)', p, a, b, s), format('%L, %L, %L', p, a, b), format('%L', s) from (values ('day', null, null), ('month', null, null), ('custom', '2026-08-01', '2026-12-31'), ('custom', '2020-01-01', '2020-01-31'), ('custom', '2026-12-10', '2026-12-01'), ('nonsense', null, null)) v(p, a, b), (select null::uuid as s union all select id from shop where n = 1) x;
insert into call values ('dashboard_cards', 'dashboard_cards(null, ''2026-08-01'', ''2026-12-31'')', '''2026-08-01'', ''2026-12-31'''), ('dashboard_cards', 'dashboard_cards(null, ''2026-08-01'', ''2026-10-31'')', '''2026-08-01'', ''2026-10-31'''), ('exchanges_page', 'exchanges_page()', ''), ('report_core', 'report_core()', ''), ('special_page', 'special_page()', ''), ('app_lists', 'app_lists(null)', '');
insert into call select 'event_view', format('event_view(%L)', id), format('%L::uuid', id) from (select id from events order by id limit 4) x union all select 'event_view', 'event_view(null)', 'null::uuid';
create temp table told_part(who text, fn text, part text, call text, was text, now text, filled boolean, refused boolean); grant all on told_part to public; grant select on reads, call to public;
create function pg_temp.loose(j jsonb, how text) returns jsonb language sql stable as $$
 select case when how = 'any' and jsonb_typeof(j->'data') = 'array' then jsonb_set(j, '{data}', (select coalesce(jsonb_agg(r order by r::text), '[]') from jsonb_array_elements(j->'data') r))
  when how = 'lists' and jsonb_typeof(j->'data') = 'object' then jsonb_set(j, '{data}', (select jsonb_object_agg(k, case when jsonb_typeof(v) = 'array' then (select coalesce(jsonb_agg(r order by r::text), '[]') from jsonb_array_elements(v) r) else v end) from jsonb_each(j->'data') e(k, v))) else j end $$;
create function pg_temp.one_read(p text) returns jsonb language plpgsql stable as $$ declare j json; c text; m text; begin execute p into j; return jsonb_build_object('data', j::jsonb, 'error', null);
exception when others then get stacked diagnostics c = returned_sqlstate, m = message_text; return jsonb_build_object('data', null, 'error', jsonb_build_object('code', c, 'message', m)); end $$;
create function pg_temp.parts(p_who text) returns void language plpgsql as $$
declare x record; r record; g jsonb; w jsonb; o jsonb; n int;
begin
  if p_who = 'the database' then return; end if;
  for x in select * from call loop
    if p_who in ('not signed in', 'the server') then
      begin execute 'select public.' || x.call; insert into told_part values (p_who, x.fn, '(rights)', x.call, 'refused', 'answered', true, false);
      exception when insufficient_privilege then insert into told_part values (p_who, x.fn, '(rights)', x.call, 'refused', 'refused', false, true); end;
      continue;
    end if;
    execute 'select (public.' || x.call || ')::jsonb' into g;
    select count(*) into n from reads where fn = x.fn;
    if n <> (select count(*) from jsonb_object_keys(g)) then insert into told_part values (p_who, x.fn, '(how many parts)', x.call, n::text, (select count(*) from jsonb_object_keys(g))::text, true, false); end if;
    for r in select * from reads where fn = x.fn loop
      w := pg_temp.loose(pg_temp.one_read(replace(replace(r.sql, '$1', x.a1), '$2', x.a2)), r.how); o := pg_temp.loose(g->r.part, r.how);
      insert into told_part values (p_who, x.fn, r.part, x.call, left(w::text, 200) || md5(w::text), left(o::text, 200) || md5(o::text), w->'data' not in ('null', '[]', '0'), w->'error' <> 'null');
    end loop;
  end loop;
end $$;
-- the Invoices list: its four side reads are about the rows of the page, and the page files them by their invoice or customer
create function pg_temp.list_view(p_who text) returns void language plpgsql as $$
declare a text; g jsonb; w jsonb; e jsonb; ids uuid[]; people uuid[]; owing uuid[]; p text; r jsonb;
begin
  if p_who in ('not signed in', 'the server', 'the database') then return; end if;
  foreach a in array array['', 'p_limit => 200', 'p_offset => 25', 'p_offset => 1000000', 'p_search => ''a''', 'p_search => ''%''', 'p_search => ''zzqq''', 'p_status => ''unpaid''', 'p_status => ''nonsense''', 'p_date_mode => ''pending''', 'p_sort_field => ''customer'', p_sort_dir => ''asc''', 'p_date_from => ''2026-12-10'', p_date_to => ''2026-12-01'''] loop
    execute 'select (public.invoice_list_view(' || a || '))::jsonb' into g;
    e := pg_temp.one_read('select to_json(invoice_list_page(' || a || '))'); r := case when jsonb_typeof(e->'data'->'rows') = 'array' then e->'data'->'rows' else '[]' end;
    select coalesce(array_agg((x->>'id')::uuid), '{}'), coalesce(array_agg(distinct (x->>'customer_id')::uuid) filter (where x->>'customer_id' is not null), '{}'), coalesce(array_agg((x->>'id')::uuid) filter (where x->>'status' in ('draft', 'unpaid', 'partially_paid')), '{}') into ids, people, owing from jsonb_array_elements(r) x;
    w := jsonb_build_object('page', e, 'phones', pg_temp.one_read(pg_temp.t(format('select id, phone from customers where id = any (%L::uuid[])', people))),
      'payment_methods', pg_temp.one_read(pg_temp.t(format('select ip.invoice_id, (select row_to_json(m.*) from (select m1.name from payment_methods m1 where m1.id = ip.payment_method_id) m) as payment_methods from invoice_payments ip where ip.invoice_id = any (%L::uuid[])', ids))),
      'events', case when ids = '{}' then '{"data": [], "error": null}' else pg_temp.one_read(pg_temp.t(format('select * from invoice_events(%L::uuid[])', ids))) end, 'goods_out', case when owing = '{}' then '{"data": [], "error": null}' else pg_temp.one_read(pg_temp.t(format('select * from invoice_list_goods_out(%L::uuid[])', owing))) end);
    foreach p in array array['page', 'phones', 'payment_methods', 'events', 'goods_out'] loop
      insert into told_part values (p_who, 'invoice_list_view', p, a, md5(pg_temp.loose(w->p, 'any')::text), md5(pg_temp.loose(g->p, 'any')::text), w->p->'data' not in ('null', '[]'), w->p->'error' <> 'null');
    end loop;
  end loop;
end $$;
grant execute on function pg_temp.t(text), pg_temp.loose(jsonb, text), pg_temp.one_read(text), pg_temp.parts(text), pg_temp.list_view(text) to public;
select pg_temp.each_login('select pg_temp.parts($1)'), pg_temp.each_login('select pg_temp.list_view($1)');
do $$
declare x record;
begin
  for x in select fn, count(*) as n, count(distinct who) as logins, count(*) filter (where filled) as filled, count(*) filter (where refused) as refused, count(*) filter (where was is distinct from now) as bad from told_part group by fn order by fn loop
    perform pg_temp.check(x.bad = 0, format('B  %s: %s parts for %s logins (%s with rows, %s refused) are what the page''s own reads give', x.fn, x.n, x.logins, x.filled, x.refused)); end loop;
  insert into bare(msg) select 'B  ' || fn || ': ' || part from told_part group by fn, part having not bool_or(filled) and part <> '(rights)' order by 1;
  for x in select * from told_part where was is distinct from now limit 20 loop raise notice 'DIFFERENT  % of % for %: was % now %', x.part, x.call, x.who, left(x.was, 160), left(x.now, 160); end loop;
end $$;
do $$ declare g jsonb; begin
  perform set_config('request.jwt.claims', (select pg_temp.claims(w) from who w where k = 'role owner'), true); set local role authenticated;
  g := public.app_lists(array['stores', null, 'nope', 'stores', '']); reset role;
  perform pg_temp.check((select array_agg(k order by k) from jsonb_object_keys(g) k) = array['', 'nope', 'stores'] and g->'stores'->'error' = 'null' and g->'nope'->'error'->>'code' = '22023', 'B  the parts a page names come once each, and one that does not exist is an error of that part only');
end $$;

-- ---------------------------------------------------------------------------------------------------------------------------------------
-- C. The customer box. What the app sends the table today for a typed text: the text itself (commas and brackets as spaces, * for any
--    text), and for a phone its digits (src/lib/customers/phoneSearch.mjs).
select to_regprocedure('public.customer_picker(text,integer)') is not null as has_box \gset
\if :has_box
create temp table typed_box(q text, plain text, digits text[]); grant select on typed_box to public;
insert into typed_box values (null, '', '{}'), ('', '', '{}'), ('   ', '', '{}'), ('a', 'a', '{}'), ('8109', '8109', '{%8109%}'), ('810', '810', '{}'), ('+65 8109 0000', '+65 8109 0000', '{%6581090000%,%81090000%}'), ('(8109) 0000', ' 8109  0000', '{%81090000%}'), ('+65 8109 0061', '+65 8109 0061', '{%6581090061%,%81090061%}'), ('%', '%', '{}'), ('_', '_', '{}'), ('\', '\', '{}'), ('a\', 'a\', '{}'), ('*', '%', '{}'),
  ('''', '''', '{}'), ('"', '"', '{}'), ('a,b', 'a b', '{}'), (',', ' ', '{}'), ('李', '李', '{}'), ('မြန်မာ', 'မြန်မာ', '{}'), (repeat('x', 200), repeat('x', 200), '{}'), ('zzqqxx', 'zzqqxx', '{}'), ('LEGACY', 'LEGACY', '{}'), ('and(x', 'and x', '{}');
insert into typed_box select q, q, '{}'::text[] from (select id::text as q from customers where deleted_at is null order by md5(id::text) limit 1) x union all select q, q, '{}'::text[] from (select full_name as q from customers where deleted_at is null and full_name !~ '[,()*]' and full_name = btrim(full_name) order by md5(id::text) limit 3) x
  union all select q, q, '{}'::text[] from (select split_part(notes, ' ', 1) as q from customers where notes ~ '^[A-Za-z]{3,} ' order by md5(id::text) limit 1) x union all select q, q, '{}'::text[] from (select email as q from customers where email ~ '^[a-z0-9.@]+$' order by md5(id::text) limit 2) x;
create temp table told_box(who text, q text, was text, now text, n int); grant all on told_box to public;
create function pg_temp.box(p_who text) returns void language plpgsql as $$
declare x record; was jsonb; now jsonb; last text;
begin
  if p_who = 'the database' then return; end if;
  if p_who in ('not signed in', 'the server') then
    begin perform public.customer_picker('a'); insert into told_box values (p_who, 'a', 'refused', 'answered', 0); exception when insufficient_privilege then insert into told_box values (p_who, 'a', 'refused', 'refused', 0); end; return; end if;
  for x in select * from typed_box loop
    select coalesce(jsonb_agg(t), '[]') into was from (select c.id, c.full_name, c.phone, c.email, c.notes from public.customers c where c.deleted_at is null
       and (x.plain = '' or c.full_name ilike '%' || x.plain || '%' or c.phone ilike '%' || x.plain || '%' or c.email ilike '%' || x.plain || '%' or c.notes ilike '%' || x.plain || '%' or c.id::text = lower(x.plain) or c.phone ilike any (x.digits)) order by c.full_name limit 50) t;
    select coalesce(jsonb_agg(t), '[]') into now from public.customer_picker(x.q) t;
    -- people of one name have no order among themselves: the names in order, and everybody but those of the last name when the 50 cut them
    last := case when jsonb_array_length(was) = 50 then was->49->>'full_name' end;
    insert into told_box values (p_who, x.q, (select coalesce(jsonb_agg(r->'full_name' order by o), '[]') from jsonb_array_elements(was) with ordinality e(r, o))::text || (select coalesce(jsonb_agg(r order by r::text), '[]') from jsonb_array_elements(was) r where r->>'full_name' is distinct from last)::text,
      (select coalesce(jsonb_agg(r->'full_name' order by o), '[]') from jsonb_array_elements(now) with ordinality e(r, o))::text || (select coalesce(jsonb_agg(r order by r::text), '[]') from jsonb_array_elements(now) r where r->>'full_name' is distinct from last)::text, jsonb_array_length(was));
  end loop;
  insert into told_box select p_who, '(limits)', 'all right', case when a > 50 or b > 50 or c <> 0 or d <> 0 then format('%s %s %s %s', a, b, c, d) else 'all right' end, 0
    from (select (select count(*) from public.customer_picker('', 1000)) as a, (select count(*) from public.customer_picker('', null)) as b, (select count(*) from public.customer_picker('', 0)) as c, (select count(*) from public.customer_picker('', -5)) as d) y;
end $$;
grant execute on function pg_temp.box(text) to public;
select pg_temp.each_login('select pg_temp.box($1)');
do $$ declare x record; begin
  for x in select b.who, count(*) as n, max(b.n) as most, count(*) filter (where b.was is distinct from b.now) as bad from told_box b join who w on w.k = b.who group by b.who, w.n order by w.n loop
    perform pg_temp.check(x.bad = 0, format('C  %s: %s texts in the customer box, the people the table itself gives (%s at most)', x.who, x.n, x.most)); end loop;
  if not exists (select 1 from told_box where n > 0) then insert into bare(msg) values ('C  the customer box'); end if;
  for x in select * from told_box where was is distinct from now limit 10 loop raise notice 'DIFFERENT  "%" for %: was % now %', left(x.q, 60), x.who, left(x.was, 200), left(x.now, 200); end loop;
end $$;
\endif

-- ---------------------------------------------------------------------------------------------------------------------------------------
-- D. Two rules 571 writes a second time.
select pg_temp.check((select count(*) from public.invoices i full join public.invoice_sales_days() d on d.invoice_id = i.id where i.id is null or d.invoice_id is null or d.sales_day is distinct from public.invoice_sales_day(i.id)) = 0, 'D  invoice_sales_days gives every invoice the day of invoice_sales_day');
do $$ declare v_bad int := 0; v_all int := 0; v_page jsonb; begin
  perform set_config('request.jwt.claims', (select pg_temp.claims(w) from who w where k = 'role owner'), true);
  for o in 0 .. 100 loop
    v_page := public.invoice_list_page(p_limit => 200, p_offset => o * 200)->'rows'; exit when jsonb_array_length(v_page) = 0;
    select v_all + count(*), v_bad + count(*) filter (where (r->>'outstanding')::numeric is distinct from case when i.status in ('cancelled', 'refunded', 'completed_foc') then 0 else greatest(public.invoice_charge_total(i.id) - coalesce(i.paid_amount, 0), 0) end) into v_all, v_bad from jsonb_array_elements(v_page) r join public.invoices i on i.id = (r->>'id')::uuid;
  end loop;
  perform set_config('request.jwt.claims', '', true);
  perform pg_temp.check(v_bad = 0, 'D  what is still to be paid on the Invoices list is invoice_charge_total''s, for every invoice'); if v_all = 0 then insert into bare(msg) values ('D  the Invoices list'); end if; end $$;

-- ---------------------------------------------------------------------------------------------------------------------------------------
-- E. Rights.
select pg_temp.check((select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('invoice_open', 'invoice_list_view', 'app_lists', 'dashboard_sales_view', 'dashboard_cards', 'special_page', 'event_view', 'exchanges_page', 'report_core')
   and not p.prosecdef and p.provolatile = 's' and p.proconfig = array['search_path=public, pg_temp'] and (select array_agg(x::text order by x::text) from unnest(p.proacl) x) = array['authenticated=X/postgres', 'postgres=X/postgres']) = 9, 'E  the nine run as the caller, only read, and only signed-in people may call them');
select pg_temp.check((select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('customer_centre_visit_days_of', 'invoice_sales_days') and (select array_agg(x::text order by x::text) from unnest(p.proacl) x) = array['postgres=X/postgres', 'service_role=X/postgres']) = 2, 'E  the two inner ones are the server''s own');
select pg_temp.check(not exists (select 1 from pg_proc a join pg_proc b on b.pronamespace = 'public'::regnamespace and b.proname = a.proname and pg_get_function_identity_arguments(b.oid) = pg_get_function_identity_arguments(a.oid)
   where a.pronamespace = 'before571'::regnamespace and (a.prosecdef, a.provolatile, a.proparallel, a.proretset, a.prorettype, a.procost, a.prorows, pg_get_function_arguments(a.oid)) is distinct from (b.prosecdef, b.provolatile, b.proparallel, b.proretset, b.prorettype, b.procost, b.prorows, pg_get_function_arguments(b.oid))), 'E  those changed keep "security definer", their volatility, arguments and result');
select pg_temp.check(not exists (select 1 from pg_proc a join pg_proc b on b.pronamespace = 'public'::regnamespace and b.proname = a.proname and pg_get_function_identity_arguments(b.oid) = pg_get_function_identity_arguments(a.oid)
   where a.pronamespace = 'before571'::regnamespace and (a.proowner, (select string_agg(c, ' ') from unnest(a.proconfig) c where c !~ '^plan_cache_mode=')) is distinct from (b.proowner, (select string_agg(c, ' ') from unnest(b.proconfig) c where c !~ '^plan_cache_mode='))), 'E  and their owner and search path');

-- ---------------------------------------------------------------------------------------------------------------------------------------
-- F. In once, and out again.
savepoint f;
\set ON_ERROR_STOP off
\ir ../../../supabase/571_faster_reads.sql
\set said :LAST_ERROR_MESSAGE
rollback to f;
\set ON_ERROR_STOP on
select pg_temp.check(:'said' ~ '(is in already|current transaction is aborted)', 'F1 a second time is refused');
savepoint f;
\ir ../undo-571.sql
select pg_temp.state() = state as same from before \gset f_
\set ON_ERROR_STOP off
\ir ../undo-571.sql
\set said :LAST_ERROR_MESSAGE
rollback to f;
\set ON_ERROR_STOP on
select pg_temp.check(:'f_same', 'F2 the undo brings every function, right, index and setting back to the letter');
select pg_temp.check(:'said' ~ '(^undo-571: 571, or a part of it, is not in|current transaction is aborted)', 'F3 a second undo is refused');
savepoint f;
\ir ../undo-571.sql
do $$ begin execute replace(pg_get_functiondef('public.dashboard_summary()'::regprocedure), 'AS $function$', E'AS $function$\n-- another change'); end $$;
\set ON_ERROR_STOP off
\ir ../../../supabase/571_faster_reads.sql
\set refused :ERROR
rollback to f;
\set ON_ERROR_STOP on
select pg_temp.check(:'refused', 'F4 a function changed by something else is left alone: 571 does not go in');
savepoint f;
\ir ../undo-571.sql
grant execute on function public.commission_reporting_rows() to authenticated;
\set ON_ERROR_STOP off
\ir ../../../supabase/571_faster_reads.sql
\set refused :ERROR
rollback to f;
\set ON_ERROR_STOP on
select pg_temp.check(:'refused', 'F5 nor where somebody may call a function who may not on production');
\endif

\o
select msg as "nothing to compare on this database" from bare order by n;
-- The two counters are sequences: they count a check also where its row was rolled back.
select case when s.is_called or exists (select 1 from failed) then 'FAILED' else 'ALL PASSED' end as faster_reads_571, c.last_value as checks, (select string_agg(msg, ' ;; ' order by n) from failed) as failed from pg_temp.checks c, pg_temp.failed_n_seq s;
do $$ begin if exists (select 1 from failed) or (select is_called from pg_temp.failed_n_seq) then raise exception 'not every check passed'; end if; end $$;
rollback;
