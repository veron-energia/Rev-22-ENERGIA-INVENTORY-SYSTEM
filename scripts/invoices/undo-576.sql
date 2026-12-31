-- undo-576.sql: takes 576 out again: the two functions as they were, invoice_credit_money gone, the nine names back to
-- "Wallet — X". In ONE transaction (psql -1, or inside begin/commit); it changes nothing unless all of it can be done. The pages of 576
-- work without it (they show the status label alone), so they may stay.
-- THE PIN (one place): the fingerprint of every public function before 576; undo must give exactly this.
do $undo576$
declare
  c_names constant text[] := array['Bonus Credit', 'Credit Package Bonus', 'Credit Package Paid', 'Exchange Credit', 'Legacy Credit', 'Paid Credit', 'Premium Bundle Bonus', 'Premium Bundle Paid', 'Promotional/FOC Credit'];
begin
  if to_regprocedure('public.invoice_credit_money(uuid[])') is null then
    raise exception 'undo-576: 576 is not in. Nothing was changed.'; end if;
  if md5(pg_get_functiondef('public.invoice_list_page(text,text,text,date,date,uuid,text,text,integer,integer)'::regprocedure)) <> '1eeed854be4ffac30fb5c205b2e77064'
     or md5(pg_get_functiondef('public.customer_purchase_timeline(uuid)'::regprocedure)) <> 'a90d2c9d519651b8774268cc24f5cb75' then
    raise exception 'undo-576: invoice_list_page or customer_purchase_timeline was changed after 576. Nothing was changed.'; end if;
  if (select coalesce(array_agg(substr(name, 19) order by substr(name, 19) collate "C"), '{}') from public.payment_methods
       where left(name, 18) = 'Redeem Products — ' and is_system and is_wallet_credit)
       is distinct from (select array_agg(n order by n collate "C") from unnest(c_names) n)
     or exists (select 1 from public.payment_methods where left(name, 9) = 'Wallet — ') then
    raise exception 'undo-576: the nine "Redeem Products — " methods are not exactly there. Nothing was changed.'; end if;
end $undo576$;

CREATE OR REPLACE FUNCTION public.invoice_list_page(p_search text DEFAULT NULL::text, p_status text DEFAULT NULL::text, p_date_mode text DEFAULT 'all'::text, p_date_from date DEFAULT NULL::date, p_date_to date DEFAULT NULL::date, p_store_id uuid DEFAULT NULL::uuid, p_sort_field text DEFAULT 'created_at'::text, p_sort_dir text DEFAULT 'desc'::text, p_limit integer DEFAULT 25, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
 SET plan_cache_mode TO 'force_custom_plan'
AS $function$
declare
  v_rows jsonb; v_total bigint; v_summary jsonb;
  v_limit integer := least(greatest(coalesce(p_limit, 25), 1), 200);
  v_offset integer := greatest(coalesce(p_offset, 0), 0);
  v_q text := nullif(btrim(coalesce(p_search, '')), '');
  v_field text := coalesce(nullif(btrim(coalesce(p_sort_field,'')),''), 'created_at');
  v_asc boolean := lower(coalesce(p_sort_dir,'desc')) = 'asc';
  v_people uuid[]; v_paid uuid[]; v_refunded uuid[];  -- 571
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

  -- 571 (the Owner, 25 Dec 2026: faster pages): the customers' records are read only where the list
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
    select i.id,
           i.invoice_no, i.store_id, i.customer_id, i.status::text as status,
           i.created_at, i.business_date,
           coalesce(i.total_amount,0) as total_amount,
           coalesce(i.paid_amount,0)  as paid_amount,
           -- 409: as the invoice's own view (invoice_financial_position) says:
           -- a cancelled, refunded or FOC invoice owes nothing, and any other owes
           -- what it still charges (its total less the lines refunded) less what
           -- it holds, so a part refund is not shown as owed.
           case when i.status in ('cancelled','refunded','completed_foc') then 0::numeric
                -- 571: with no refund recorded it charges its total, as invoice_charge_total says; the others are asked
                when i.id <> all (v_refunded) then greatest(greatest(0, i.total_amount) - coalesce(i.paid_amount,0), 0)
                else greatest(public.invoice_charge_total(i.id) - coalesce(i.paid_amount,0), 0) end as outstanding,
           s.name as store_name
      from public.invoices i
      left join public.stores    s on s.id = i.store_id
     where i.deleted_at is null
       and i.store_id = any ((select public.current_user_store_ids())::uuid[])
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
             or i.customer_id = any (v_people)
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
             or i.id = any (v_paid)))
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
  ), names as materialized (
    select c.id, c.full_name from public.customers c
     where v_field = 'customer' and c.id = any (array(select m.customer_id from matched m))
  ), ranked as (
    select m.*, rank() over (order by
       case when v_asc then
         case v_field
           when 'invoice_no' then public.invoice_no_sortkey(m.invoice_no)
           when 'customer'   then coalesce(lower(n.full_name),'')
           when 'store'      then coalesce(lower(m.store_name),'')
           when 'status'     then m.status
         end end asc nulls last,
       case when not v_asc then
         case v_field
           when 'invoice_no' then public.invoice_no_sortkey(m.invoice_no)
           when 'customer'   then coalesce(lower(n.full_name),'')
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
       case when not v_asc and v_field='business_date' then m.business_date end desc nulls last) as place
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
     order by x.rn
     offset v_offset limit v_limit
  )
  select coalesce(jsonb_agg((to_jsonb(o) - 'place' - 'rn')
                            || jsonb_build_object('customer_name', (select c.full_name from public.customers c where c.id = o.customer_id))
                            order by o.rn), '[]'::jsonb),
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
end $function$
;

CREATE OR REPLACE FUNCTION public.customer_purchase_timeline(p_customer_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 453 (the Owner, 22 Oct 2026): Owners, Admins, Managers and Staff, the
  -- roles that add and edit customers (418); not an Inventory Manager. Every
  -- store's invoices, as Managers saw them. 406 had Owners and Managers only.
  select public.require_active_staff('{owner,admin,manager,staff}');
  select coalesce(jsonb_agg(row order by row->>'date' desc nulls last), '[]'::jsonb)
  from (
    select jsonb_build_object(
      'invoice_id', i.id,
      'invoice_no', i.invoice_no,
      'date', coalesce(i.paid_at, i.created_at),
      'status', i.status,
      'store', s.name,
      'total', i.total_amount,
      'paid', i.paid_amount,
      'is_topup', coalesce(i.is_topup, false),
      'save_earth', case when i.save_earth_applied then coalesce(i.save_earth_amount,0) else 0 end,
      'items', coalesce((
        select jsonb_agg(jsonb_build_object(
          'kind', ii.line_kind,
          'name', coalesce(p.name, ii.plan_name_snapshot, v.name, pr.name, ii.item_name_snapshot /* 370: */, 'item'),
          'qty', ii.quantity,
          'unit_price', ii.unit_price,
          'line_total', ii.line_total,
          'price_mode', ii.price_mode
        ) order by ii.id)
        from public.invoice_items ii
        left join public.products p on p.id = ii.product_id
        left join public.vouchers v on v.id = ii.voucher_id
        left join public.promotions pr on pr.id = ii.promotion_id
        where ii.invoice_id = i.id), '[]'::jsonb)
    ) as row
    from public.invoices i
    left join public.stores s on s.id = i.store_id
    where i.customer_id = p_customer_id and i.deleted_at is null
  ) t;
$function$
;

drop function public.invoice_credit_money(uuid[]);

alter table public.payment_methods disable trigger protect_system_payment_methods;
do $rename576$
declare c_names constant text[] := array['Bonus Credit', 'Credit Package Bonus', 'Credit Package Paid', 'Exchange Credit', 'Legacy Credit', 'Paid Credit', 'Premium Bundle Bonus', 'Premium Bundle Paid', 'Promotional/FOC Credit']; v_n int;
begin
  update public.payment_methods m set name = 'Wallet — ' || x.n
    from unnest(c_names) x(n) where m.name = 'Redeem Products — ' || x.n and m.is_system and m.is_wallet_credit;
  get diagnostics v_n = row_count;
  if v_n <> 9 then raise exception 'undo-576: % rows renamed, not nine. Nothing was changed.', v_n; end if;
end $rename576$;
alter table public.payment_methods enable trigger protect_system_payment_methods;

do $undone576$
declare
  c_fp constant text := 'ca354bb889470c28d8d3f96d96d23075/1551';
  v_fp text;
begin
  select md5(string_agg(md5(pg_get_functiondef(p.oid)), '' order by p.oid::regprocedure::text)) || '/' || count(*) into v_fp
    from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f';
  if v_fp is distinct from c_fp then
    raise exception 'undo-576: the functions are not as before 576 (% instead of %). Nothing was changed.', v_fp, c_fp; end if;
  if (select md5(string_agg(t.tgname || ' ' || md5(pg_get_functiondef(t.tgfoid)) || ' ' || md5(pg_get_triggerdef(t.oid)) || ' ' || t.tgenabled::text, ',' order by t.tgname)) from pg_trigger t where t.tgrelid = 'public.payment_methods'::regclass and not t.tgisinternal) is distinct from '5fb162c7e8977b133df89bfeec7689a7'
     or exists (select 1 from public.payment_methods where left(name, 18) = 'Redeem Products — ') then
    raise exception 'undo-576: the names or the lock are not as before. Nothing was changed.'; end if;
end $undone576$;

notify pgrst, 'reload schema';
