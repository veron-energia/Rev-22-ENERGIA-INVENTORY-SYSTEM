-- 575_a_product_whose_sale_goes_to_the_company.sql
--
-- A PRODUCT WHOSE SALE GOES TO THE COMPANY (the Owner, 30 Dec 2026)
--   "Not only I want no commission tick box, I also want another tick box for served by the number of staff did not divide the
--    price of this product. This product sale goes directly to the company."  31 Dec: "I will make tick the box myself for the
--    products. I want to start this system starting from next month (January)."
--
-- THE RULE
--   1. Products page: a second box, "Sale goes to the company", on every product type. products.sale_to_company is what the page
--      reads and saves (save_product, key sale_to_company). Only an Owner changes it, as 553 for the commission settings: a
--      changed value (or true on a product being added) from anybody else is refused, 42501. The audit entry is save_product's
--      own (product_created / product_updated with the whole old and new row), as for "No commission for affiliates".
--   2. MONTHS. A tick or an untick is written for the current Singapore month, never earlier than January 2027
--      (product_sale_to_company_months, kept by a trigger on products). A product's state for a month is its last change up to
--      that month, else not ticked. The date of a sale is the invoice's business_date, else the Singapore day it was made. So a
--      change never moves an earlier month's figures, and every invoice dated before January 2027 is shared as before.
--   3. LINES. A 'product' line, and a 'special_product' line through special_products.product_id. A promotion line: the part its
--      ticked products have in the prices at the invoice's store of all its items (as promotion_commission_items values them:
--      items x the line's quantity, nested promotions within; the customer's choices as invoice_line_kinds_for values them; a
--      chosen promotion like a nested one), at TODAY'S prices: the app keeps no value per item of a sold promotion. No priced
--      item: nothing to the company. Rentals, late fees, packages, bundles, vouchers, therapy and event tickets as before.
--   4. MONEY (Reports > Sales by Service Staff). Each money event of such an invoice (invoice_sales_ledger: payments, correction
--      reversals, refunds less credit returned; wallet payments left out as before): company part = round(amount x value of the
--      company's lines / value of all lines, 2), values after the invoice's discounts (invoice_discounted_line_value); a reversal
--      therefore mirrors its payment. A refund comes off the side its lines belong to (the lines in the refund's outcome; an
--      overpayment line, or none, by the rule above); a refund after which the invoice's money is 0 takes each side's remaining
--      part. A refunded or cancelled invoice leaves the report as before. The staff share the rest with
--      invoice_sales_credit_split, unchanged; the company part is one row (attribution 'company', no staff_id).
--   5. report_sales_by_service_staff: the company rows are not a member of staff; when a period has them, the answer gains
--      company_total and company {invoices_served, shared_sales, backfilled_in, receipts_on_invoices_served}, and revenue =
--      staff_total + late_fees_not_credited + company_total ("difference" 0). Any other period: the same answer as before.
--   6. SPEED: with nothing ticked, company_sale_lines() returns before reading any invoice; with ticks, only invoices of those
--      months holding such a line are read.
--
-- WHICH DATE DECIDES (the brief's rule, kept): the INVOICE's own date (business_date, else the Singapore day it was made), so every
--   payment, correction and refund of one invoice is treated alike, whenever the money moves. A December 2026 invoice paid in
--   January is shared among the staff as before; a January invoice is the company's from its first payment to its last refund.
--   Ticking or unticking never moves an earlier month: it writes the current month (from January 2027) and later ones only.
--
-- EVERY READER OF WHAT 575 CHANGES (checked 31 Dec 2026 in the functions and in src/): invoice_staff_sales_ledger() is read by
--   report_sales_by_service_staff (changed here) and commission_instalment_backfill (unchanged; the suite shows its review gives
--   exactly the same rows); report_sales_by_service_staff by ReportsPage.tsx only; save_product by ProductsPage.tsx only;
--   invoice_sales_ledger, invoice_sales_credit_split, invoice_discounted_line_value and promotion_commission_items are read, not changed.
--
-- LEFT AS IT IS: affiliate and staff commission, every other report, stock, Served by, invoices, PDFs, wallet credit.
--   commission_instalment_backfill also reads invoice_staff_sales_ledger(); it returns before that once part-payment commission
--   is on (production: since 25 Sep 2026), so it behaves as before.
--
-- UNDO: scripts/products/undo-575.sql. TESTS: scripts/products/tests/sale-to-company-575.sql,
--   scripts/products/tests/sale-to-company-pages-575.test.mjs.
--
-- THE PINS (one place; re-pin both before go-live): the newest migration in the history, and the fingerprint of every public
-- function (md5 of the md5s of pg_get_functiondef in signature order / count) that 575 was made and tested on.
do $go575$
declare
  c_head constant text := '574_therapy_services_in_promotions';
  c_fp   constant text := '6e21144b1e338c2c02f63dd5d9321bf2/1547';
  v_fp text;
begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'products' and column_name = 'sale_to_company')
     or to_regclass('public.product_sale_to_company_months') is not null then
    raise exception '575 is in already. Nothing was changed.'; end if;
  if (select name from supabase_migrations.schema_migrations order by version desc limit 1) is distinct from c_head then
    raise exception '575: the newest migration is not % . Nothing was changed.', c_head; end if;
  select md5(string_agg(md5(pg_get_functiondef(p.oid)), '' order by p.oid::regprocedure::text)) || '/' || count(*) into v_fp
    from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f';
  if v_fp is distinct from c_fp then
    raise exception '575: the functions are not the ones this was made for (% , not %). Nothing was changed.', v_fp, c_fp; end if;
end $go575$;

-- 1. The box, and its months.
alter table public.products add column sale_to_company boolean not null default false;
comment on column public.products.sale_to_company is
  '575: "Sale goes to the company": its sales are not shared among the staff under Served by (Sales by Service Staff). Owner only. The report reads product_sale_to_company_months.';

create table public.product_sale_to_company_months (
  product_id uuid not null references public.products(id) on delete cascade,
  month date not null,
  sale_to_company boolean not null,
  changed_at timestamptz not null default now(),
  primary key (product_id, month),
  constraint product_sale_to_company_months_first_day check (month = date_trunc('month', month::timestamp)::date),
  constraint product_sale_to_company_months_from_2027 check (month >= date '2027-01-01'));
comment on table public.product_sale_to_company_months is
  '575: a product''s "Sale goes to the company" by month (its last change up to a month counts; none = not ticked). Kept by a trigger on products.';
alter table public.product_sale_to_company_months enable row level security;
revoke all on table public.product_sale_to_company_months from public, anon, authenticated;

create function public.trg_product_sale_to_company_month()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public', 'pg_temp'
as $function$
-- 575: a tick or an untick counts from the 1st of the current Singapore month, never before January 2027.
begin
  insert into public.product_sale_to_company_months as m (product_id, month, sale_to_company, changed_at)
  values (new.id, greatest(date_trunc('month', public.sg_today()::timestamp)::date, date '2027-01-01'), new.sale_to_company, now())
  on conflict (product_id, month) do update set sale_to_company = excluded.sale_to_company, changed_at = excluded.changed_at;
  return null;
end $function$;
revoke all on function public.trg_product_sale_to_company_month() from public, anon, authenticated;
grant execute on function public.trg_product_sale_to_company_month() to service_role;
create trigger products_sale_to_company_added after insert on public.products
  for each row when (new.sale_to_company) execute function public.trg_product_sale_to_company_month();
create trigger products_sale_to_company_changed after update of sale_to_company on public.products
  for each row when (old.sale_to_company is distinct from new.sale_to_company) execute function public.trg_product_sale_to_company_month();

-- 2. What the report needs.
create function public.product_sale_to_company_in(p_product_id uuid, p_month date)
 returns boolean
 language sql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
  -- 575: the product's last change up to the month, else not ticked.
  select coalesce((select m.sale_to_company from public.product_sale_to_company_months m
                    where m.product_id = p_product_id and m.month <= p_month
                    order by m.month desc limit 1), false)
$function$;
revoke all on function public.product_sale_to_company_in(uuid,date) from public, anon, authenticated;
grant execute on function public.product_sale_to_company_in(uuid,date) to service_role;

create function public.promotion_company_value(p_promotion_id uuid, p_store_id uuid, p_multiplier numeric, p_month date)
 returns table(company_value numeric, all_value numeric)
 language sql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
  -- 575: a promotion's items at the store, valued as promotion_commission_items values them (a product at its active price at
  -- the store, a voucher at the store's or its own price, a therapy service at therapy_service_price, a typed treatment and
  -- every other kind 0; nested promotions within), and the part of it that is products whose sale goes to the company in the month.
  with recursive tree(promotion_id, mult, depth) as (
    select p_promotion_id, p_multiplier, 0
    union all
    select pi.child_promotion_id, t.mult * pi.quantity, t.depth + 1
      from tree t join public.promotion_items pi on pi.promotion_id = t.promotion_id
     where pi.item_type = 'promotion' and pi.child_promotion_id is not null and t.depth < 20)
  select coalesce(sum(v.value) filter (where v.to_company), 0), coalesce(sum(v.value), 0)
    from tree t
    join public.promotion_items pi on pi.promotion_id = t.promotion_id
    cross join lateral (
      select (case pi.item_type::text
                when 'product' then coalesce((select spp.selling_price from public.store_product_prices spp
                                               where spp.store_id = p_store_id and spp.product_id = pi.product_id
                                                 and spp.is_active = true and spp.deleted_at is null limit 1), 0)
                when 'voucher' then coalesce((select coalesce(vsp.selling_price, vv.selling_price) from public.vouchers vv
                                                left join public.voucher_store_prices vsp on vsp.voucher_id = vv.id
                                                 and vsp.store_id = p_store_id and vsp.deleted_at is null
                                               where vv.id = pi.voucher_id limit 1), 0)
                when 'treatment' then case when pi.therapy_service_id is null then 0
                                           else coalesce(public.therapy_service_price(pi.therapy_service_id, p_store_id), 0) end
                else 0 end) * pi.quantity * t.mult as value,
             pi.item_type::text = 'product' and public.product_sale_to_company_in(pi.product_id, p_month) as to_company) v
$function$;
revoke all on function public.promotion_company_value(uuid,uuid,numeric,date) from public, anon, authenticated;
grant execute on function public.promotion_company_value(uuid,uuid,numeric,date) to service_role;

create function public.company_sale_lines()
 returns table(invoice_id uuid, invoice_item_id uuid, line_value numeric, company_share numeric)
 language plpgsql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
-- 575: every line of the invoices (of the user's stores, counting as sales) that hold a line of a product whose sale goes to the
-- company in the invoice's month: its value after the invoice's discounts and the share of it that goes to the company.
begin
  -- Nothing ticked in any month: no invoice is read (571's speed).
  if not exists (select 1 from public.product_sale_to_company_months m where m.sale_to_company) then return; end if;
  return query
  with recursive ticked as (
    select distinct m.product_id from public.product_sale_to_company_months m where m.sale_to_company
  ), promo_with(promotion_id) as (  -- promotions holding a ticked product, themselves or in a nested promotion
    select pi.promotion_id from public.promotion_items pi
     where pi.item_type::text = 'product' and pi.product_id in (select t.product_id from ticked t)
    union
    select pi.promotion_id from public.promotion_items pi join promo_with w on w.promotion_id = pi.child_promotion_id
     where pi.item_type::text = 'promotion'
  ), inv as (
    select i.id, i.store_id,
           date_trunc('month', coalesce(i.business_date, (i.created_at at time zone 'Asia/Singapore')::date)::timestamp)::date as month
      from public.invoices i
     where i.deleted_at is null and public.invoice_counts_as_sale(i.status::text)
       and i.store_id = any ((select public.current_user_store_ids())::uuid[])
       and coalesce(i.business_date, (i.created_at at time zone 'Asia/Singapore')::date)
           >= (select min(m.month) from public.product_sale_to_company_months m where m.sale_to_company)
       and exists (select 1 from public.invoice_items ii
                     left join public.special_products sp on sp.id = ii.special_product_id
                    where ii.invoice_id = i.id
                      and ((ii.line_kind::text = 'product' and ii.product_id in (select t.product_id from ticked t))
                        or (ii.line_kind::text = 'special_product' and sp.product_id in (select t.product_id from ticked t))
                        or (ii.line_kind::text = 'promotion'
                            and (ii.promotion_id in (select w.promotion_id from promo_with w)
                              or exists (select 1 from public.invoice_promotion_selections s where s.invoice_item_id = ii.id
                                          and (s.product_id in (select t.product_id from ticked t)
                                            or s.child_promotion_id in (select w.promotion_id from promo_with w)))))))
  )
  select ii.invoice_id, ii.id, coalesce(public.invoice_discounted_line_value(ii.id), 0),
         case ii.line_kind::text
           when 'product' then case when public.product_sale_to_company_in(ii.product_id, inv.month) then 1 else 0 end
           when 'special_product' then case when public.product_sale_to_company_in(sp.product_id, inv.month) then 1 else 0 end
           when 'promotion' then (
             select case when sum(x.a) > 0 then sum(x.c) / sum(x.a) else 0 end
               from (select pv.company_value as c, pv.all_value as a
                       from public.promotion_company_value(ii.promotion_id, inv.store_id, ii.quantity, inv.month) pv
                     union all
                     select case when s.product_id is not null and public.product_sale_to_company_in(s.product_id, inv.month)
                                 then coalesce(spp.selling_price, 0) * s.quantity else 0 end,
                            case when s.product_id is not null then coalesce(spp.selling_price, 0) * s.quantity
                                 when s.voucher_id is not null then coalesce(vsp.selling_price, vv.selling_price, 0) * s.quantity
                                 else 0 end
                       from public.invoice_promotion_selections s
                       left join public.store_product_prices spp on spp.store_id = inv.store_id and spp.product_id = s.product_id
                        and spp.is_active = true and spp.deleted_at is null
                       left join public.vouchers vv on vv.id = s.voucher_id
                       left join public.voucher_store_prices vsp on vsp.store_id = inv.store_id and vsp.voucher_id = s.voucher_id
                        and vsp.deleted_at is null
                      where s.invoice_item_id = ii.id
                     union all
                     select cv.company_value, cv.all_value
                       from public.invoice_promotion_selections s
                       cross join lateral public.promotion_company_value(s.child_promotion_id, inv.store_id, s.quantity, inv.month) cv
                      where s.invoice_item_id = ii.id and s.child_promotion_id is not null) x)
           else 0 end::numeric
    from inv
    join public.invoice_items ii on ii.invoice_id = inv.id
    left join public.special_products sp on sp.id = ii.special_product_id;
end $function$;
revoke all on function public.company_sale_lines() from public, anon, authenticated;
grant execute on function public.company_sale_lines() to service_role;

-- 3. The ledger: the company's part of an event is one row; the staff share the rest as before.
create or replace function public.invoice_staff_sales_ledger()
 returns table(invoice_id uuid, event_id uuid, event_kind text, sales_date date, credited_on date, staff_id uuid, attribution text, staff_count integer, event_amount numeric, amount numeric)
 language sql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
  -- 358: reads invoice_sales_ledger(), so revenue here is revenue on the headline.
  -- 575 (the Owner, 30 Dec 2026): the part of an event that belongs to products whose sale goes to the company is one row,
  -- attribution 'company' and no staff_id; the staff share the rest (invoice_sales_credit_split). staff_count counts staff rows.
  with l as materialized (
    select l.invoice_id, l.event_id, l.event_kind, l.sales_date, l.amount,
           case when b.invoice_id is not null and l.sales_date < b.moved_before then b.credited_on else l.sales_date end as credited_on
      from public.invoice_sales_ledger() l
      left join public.sales_credit_backfill b on b.invoice_id = l.invoice_id
     -- 396: a rental's late fee is credited to no member of staff (the Owner, 6 Oct 2026).
     where not public.invoice_is_late_fee(l.invoice_id)
  ), cl as materialized (
    select * from public.company_sale_lines()
  ), ci as (
    select cl.invoice_id, sum(cl.line_value * cl.company_share) / sum(cl.line_value) as ratio
      from cl group by cl.invoice_id
     having sum(cl.line_value) > 0 and sum(cl.line_value * cl.company_share) <> 0
  ), ce as (  -- the events of those invoices: the share by the payment rule, or by the refund's lines
    select l.invoice_id, l.event_id, l.event_kind, l.amount, coalesce(p.created_at, r.created_at) as at,
           case when l.event_kind = 'refund' then coalesce((
             select sum((e.value->>'amount')::numeric
                        * case when coalesce((e.value->>'overpayment')::boolean, false) then ci.ratio
                               else coalesce((select cx.company_share from cl cx where cx.invoice_id = l.invoice_id
                                               and cx.invoice_item_id::text = e.value->>'invoice_item_id'), ci.ratio) end)
                    / nullif(sum((e.value->>'amount')::numeric), 0)
               from jsonb_array_elements(coalesce(r.outcome->'lines',
                      (select r2.outcome->'lines' from public.invoice_refunds r2
                        where r2.invoice_id = r.invoice_id and r2.request_id = r.request_id and r2.outcome ? 'lines'
                        order by r2.created_at, r2.id limit 1), '[]'::jsonb)) e), ci.ratio)
                else ci.ratio end as ratio
      from l join ci on ci.invoice_id = l.invoice_id
      left join public.invoice_payments p on p.id = l.event_id and l.event_kind <> 'refund'
      left join public.invoice_refunds r on r.id = l.event_id and l.event_kind = 'refund'
  ), cz as (  -- a refund after which the invoice's money is 0 closes a stretch
    select ce.*, round(ce.amount * ce.ratio, 2) as raw,
           ce.event_kind = 'refund' and sum(ce.amount) over (partition by ce.invoice_id order by ce.at, ce.event_id
                                                             rows between unbounded preceding and current row) = 0 as closes
      from ce
  ), cs as (
    select cz.*, coalesce(count(*) filter (where cz.closes) over (partition by cz.invoice_id order by cz.at, cz.event_id
                                                                 rows between unbounded preceding and 1 preceding), 0) as stretch
      from cz
  ), co as (  -- such a refund takes what the company had in its stretch; every other event its own share
    select cs.event_id,
           case when cs.closes then -coalesce(sum(cs.raw) over (partition by cs.invoice_id, cs.stretch order by cs.at, cs.event_id
                                                                 rows between unbounded preceding and 1 preceding), 0)
                else cs.raw end as company
      from cs
  ), x as (
    select l.invoice_id, l.event_id, l.event_kind, l.sales_date, l.credited_on, s.staff_id, s.attribution, l.amount as event_amount, s.share
      from l left join co on co.event_id = l.event_id
     cross join lateral public.invoice_sales_credit_split(l.invoice_id, case when co.company is null then l.amount else l.amount - co.company end) s
     where co.company is null or co.company = 0 or l.amount <> co.company
    union all
    select l.invoice_id, l.event_id, l.event_kind, l.sales_date, l.credited_on, null::uuid, 'company'::text, l.amount, co.company
      from l join co on co.event_id = l.event_id
     where co.company <> 0
  )
  select x.invoice_id, x.event_id, x.event_kind, x.sales_date, x.credited_on, x.staff_id, x.attribution,
         (count(*) filter (where x.attribution <> 'company') over (partition by x.event_id))::integer, x.event_amount, x.share
    from x
$function$;

-- 4. The report: the company is one row of its own, not a member of staff.
create or replace function public.report_sales_by_service_staff(p_from date DEFAULT NULL::date, p_to date DEFAULT NULL::date, p_store_id uuid DEFAULT NULL::uuid)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
-- 358
-- 575 (the Owner, 30 Dec 2026): sales of products whose sale goes to the company are one "Company" amount (company_total, and
-- company: invoices_served, shared_sales, backfilled_in, receipts_on_invoices_served), only in an answer that has any; revenue =
-- staff_total + late_fees_not_credited + company_total.
declare v jsonb;
begin
  if not public.is_manager_or_above() then
    raise exception 'Only an Owner, Admin or Manager can view sales by service staff'; end if;
  with sl as (
    select s.* from public.invoice_staff_sales_ledger() s
      join public.invoices i on i.id = s.invoice_id
     where p_store_id is null or i.store_id = p_store_id
  ), inp as (
    select sl.*,
           (p_from is null or sl.sales_date  >= p_from) and (p_to is null or sl.sales_date  <= p_to) as sold_in,
           (p_from is null or sl.credited_on >= p_from) and (p_to is null or sl.credited_on <= p_to) as credited_in
      from sl
  ), ev as (
    select distinct on (inp.event_id) inp.event_id, inp.event_amount, inp.sold_in, inp.credited_in from inp
  ), per_inv as (
    select inp.staff_id, inp.invoice_id, sum(inp.amount) as credited, sum(inp.event_amount) as touched,
           bool_or(inp.attribution = 'creator') as via_creator
      from inp where inp.credited_in and inp.attribution <> 'company' group by inp.staff_id, inp.invoice_id
  ), per_staff as (
    select pi.staff_id, p.full_name as staff_name, coalesce(p.is_active, true) as is_active,
           count(*) filter (where pi.credited > 0) as invoices_served,
           sum(pi.credited) as shared_sales,
           sum(pi.touched) as receipts_on_invoices_served,
           coalesce(sum(pi.credited) filter (where pi.via_creator), 0) as credited_as_creator,
           coalesce((select sum(x.amount) from inp x
                      where x.credited_in and not x.sold_in and x.staff_id = pi.staff_id and x.attribution <> 'company'), 0) as backfilled_in
      from per_inv pi left join public.profiles p on p.id = pi.staff_id
     group by pi.staff_id, p.full_name, p.is_active
  ), co_inv as (
    select inp.invoice_id, sum(inp.amount) as credited, coalesce(sum(inp.amount) filter (where not inp.sold_in), 0) as moved_in
      from inp where inp.credited_in and inp.attribution = 'company' group by inp.invoice_id
  ), co_touched as (  -- every receipt, correction and refund on those invoices, also one that is the staff's alone
    select coalesce(sum(e.event_amount), 0) as amount
      from (select distinct on (inp.event_id) inp.event_amount from inp
             where inp.credited_in and inp.invoice_id in (select c.invoice_id from co_inv c)) e
  ), lf as (
    -- 396: a rental's late fee is revenue credited to no member of staff
    -- (the Owner, 6 Oct 2026); invoice_staff_sales_ledger leaves it out.
    select coalesce(sum(l.amount), 0) as amount
      from public.invoice_sales_ledger() l join public.invoices i on i.id = l.invoice_id
     where public.invoice_is_late_fee(l.invoice_id)
       and (p_store_id is null or i.store_id = p_store_id)
       and (p_from is null or l.sales_date >= p_from) and (p_to is null or l.sales_date <= p_to)
  )
  select jsonb_build_object(
    'basis', 'Money received, on the day it was received (refunds on the refund date), split equally to the cent among the invoice''s service staff, or credited to the person who created the invoice when none is recorded. Earlier part payments registered later are credited on the registration date. Wallet-credit spend is not counted.',
    'from', p_from, 'to', p_to, 'store_id', p_store_id,
    'revenue',      (select coalesce(sum(ev.event_amount), 0) from ev where ev.sold_in) + (select lf.amount from lf),
    'late_fees_not_credited', (select lf.amount from lf),
    'backfill_in',  (select coalesce(sum(ev.event_amount), 0) from ev where ev.credited_in and not ev.sold_in),
    'backfill_out', (select coalesce(sum(ev.event_amount), 0) from ev where ev.sold_in and not ev.credited_in),
    'staff_total',  (select coalesce(sum(ps.shared_sales), 0) from per_staff ps),
    'credited_as_creator', (select coalesce(sum(ps.credited_as_creator), 0) from per_staff ps),
    -- Information only: purchases paid with wallet credit in the period.
    'wallet_credit_not_counted', (
      select coalesce(sum(case when pay.entry_kind = 'correction_reversal' then -pay.amount else pay.amount end), 0)
        from public.invoice_payments pay
        join public.payment_methods m on m.id = pay.payment_method_id
        join public.invoices i on i.id = pay.invoice_id
       where coalesce(m.is_wallet_credit, false)
         and i.deleted_at is null and public.invoice_counts_as_sale(i.status::text)
         and public.user_has_store_access(i.store_id)
         and (p_store_id is null or i.store_id = p_store_id)
         and (p_from is null or public.payment_sales_date(pay.effective_at, pay.created_at) >= p_from)
         and (p_to   is null or public.payment_sales_date(pay.effective_at, pay.created_at) <= p_to))
      -- 367: less the wallet credit a refund put back in the wallet, on the
      -- refund's date (the part of a refund the sales ledger leaves out).
      - (select coalesce(sum(rf.credit_returned), 0)
           from public.invoice_refunds rf
           join public.invoices i on i.id = rf.invoice_id
          where rf.payment_id is not null
            and i.deleted_at is null and public.invoice_counts_as_sale(i.status::text)
            and public.user_has_store_access(i.store_id)
            and (p_store_id is null or i.store_id = p_store_id)
            and (p_from is null or (rf.created_at at time zone 'Asia/Singapore')::date >= p_from)
            and (p_to   is null or (rf.created_at at time zone 'Asia/Singapore')::date <= p_to)),
    'rows', coalesce((select jsonb_agg(to_jsonb(ps) order by ps.shared_sales desc, ps.staff_name) from per_staff ps), '[]'::jsonb))
    || case when exists (select 1 from co_inv) then jsonb_build_object(
         'company_total', (select sum(c.credited) from co_inv c),
         'company', jsonb_build_object(
           'invoices_served', (select count(*) filter (where c.credited > 0) from co_inv c),
           'shared_sales', (select sum(c.credited) from co_inv c),
           'backfilled_in', (select sum(c.moved_in) from co_inv c),
           'receipts_on_invoices_served', (select ct.amount from co_touched ct)))
       else '{}'::jsonb end
  into v;
  return v || jsonb_build_object('difference',
    (v->>'staff_total')::numeric + (v->>'late_fees_not_credited')::numeric + coalesce((v->>'company_total')::numeric, 0)
    - ((v->>'revenue')::numeric + (v->>'backfill_in')::numeric - (v->>'backfill_out')::numeric));
end $function$;

-- 5. save_product: the box (parts replaced, each found exactly once).
do $parts575$
declare
  c_part constant text[] := array[
    'save_product(uuid,jsonb,uuid[],uuid[])',
$p$-- sets the switch on. Every other field as before.
$p$,
$p$-- sets the switch on. Every other field as before.
-- 575 (the Owner, 30 Dec 2026): sale_to_company (true or false), "Sale goes to the company", on every product type: its sales are
-- not shared among the staff under Served by (product_sale_to_company_months, kept by a trigger, says from which month). Only an
-- Owner changes it, or adds a product with it on (42501, as 553). In the audit entry with the other fields.
$p$,
    'save_product(uuid,jsonb,uuid[],uuid[])',
$p$    v_new.no_affiliate_commission := false;  -- 551
$p$,
$p$    v_new.no_affiliate_commission := false;  -- 551
    v_new.sale_to_company := false;  -- 575
$p$,
    'save_product(uuid,jsonb,uuid[],uuid[])',
$p$    raise exception 'Only an Owner can change a product''s commission settings (type or No commission for affiliates).' using errcode = '42501'; end if;
$p$,
$p$    raise exception 'Only an Owner can change a product''s commission settings (type or No commission for affiliates).' using errcode = '42501'; end if;
  -- 575: Sale goes to the company, the Owner's alone (a key sent as it is changes nothing and is not refused).
  if p_fields ? 'sale_to_company' then
    if jsonb_typeof(p_fields->'sale_to_company') is distinct from 'boolean' then
      raise exception 'Sale goes to the company must be ticked or not.'; end if;
    v_new.sale_to_company := (p_fields->>'sale_to_company')::boolean;
  end if;
  if public.current_user_role() is distinct from 'owner'
     and (case when p_id is null then coalesce(v_new.sale_to_company, false)
               else v_new.sale_to_company is distinct from v_old.sale_to_company end) then
    raise exception 'Only an Owner can change Sale goes to the company.' using errcode = '42501'; end if;
$p$,
    'save_product(uuid,jsonb,uuid[],uuid[])',
$p$                                   supplier_name, default_cost_price, is_active, no_affiliate_commission)
$p$,
$p$                                   supplier_name, default_cost_price, is_active, no_affiliate_commission, sale_to_company)
$p$,
    'save_product(uuid,jsonb,uuid[],uuid[])',
$p$              v_new.no_affiliate_commission)
$p$,
$p$              v_new.no_affiliate_commission, v_new.sale_to_company)
$p$,
    'save_product(uuid,jsonb,uuid[],uuid[])',
$p$             no_affiliate_commission = v_new.no_affiliate_commission, updated_at = now()
$p$,
$p$             no_affiliate_commission = v_new.no_affiliate_commission, sale_to_company = v_new.sale_to_company, updated_at = now()
$p$];
  v_def text; f regprocedure;
begin
  for i in 1 .. cardinality(c_part) by 3 loop
    f := to_regprocedure('public.' || c_part[i]);
    v_def := pg_get_functiondef(f);
    if (length(v_def) - length(replace(v_def, c_part[i+1], ''))) / length(c_part[i+1]) <> 1 then
      raise exception '575: part % is not in public.% exactly once. Nothing was changed.', (i + 2) / 3, c_part[i]; end if;
    execute replace(v_def, c_part[i+1], c_part[i+2]);
  end loop;
end $parts575$;

-- 6. Every function as tested, with its rights.
do $after575$
declare
  c_after constant text[] := array[  -- function, rights, md5 of pg_get_functiondef
    'trg_product_sale_to_company_month()', 'postgres=X/postgres,service_role=X/postgres', '6d05df3cf3cf8f7b2710f764a0f63cce',
    'product_sale_to_company_in(uuid,date)', 'postgres=X/postgres,service_role=X/postgres', '7f5d7bb5a688cf17856d8560702d6f4e',
    'promotion_company_value(uuid,uuid,numeric,date)', 'postgres=X/postgres,service_role=X/postgres', '29e1e978b783545dea172a03e00e7e3c',
    'company_sale_lines()', 'postgres=X/postgres,service_role=X/postgres', '041827484c10a5e1f6b59b857f3bf569',
    'invoice_staff_sales_ledger()', 'postgres=X/postgres,service_role=X/postgres', 'a642c6d15d10cc872bd27c345a4a01c5',
    'report_sales_by_service_staff(date,date,uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres', 'bdc2d6a97c005a780f1813b153d8fa27',
    'save_product(uuid,jsonb,uuid[],uuid[])', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres', '56d42956b73f3772a048585d659d898e'];
  f regprocedure; v_acl text;
begin
  for j in 1 .. cardinality(c_after) by 3 loop
    f := to_regprocedure('public.' || c_after[j]);
    select string_agg(x::text, ',' order by x::text collate "C") into v_acl from pg_proc p, unnest(p.proacl) x where p.oid = f;
    if f is null or md5(pg_get_functiondef(f)) <> c_after[j+2] or v_acl is distinct from c_after[j+1] then
      raise exception '575: public.% is not as tested (md5 %, rights %). Nothing was changed.', c_after[j],
        coalesce(md5(pg_get_functiondef(f)), 'missing'), v_acl; end if;
  end loop;
end $after575$;

notify pgrst, 'reload schema';
