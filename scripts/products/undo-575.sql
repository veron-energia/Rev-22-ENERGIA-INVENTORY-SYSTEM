-- undo-575.sql: takes 575 (a product whose sale goes to the company) out again, exactly.
--
-- It refuses unless 575 is in as tested (its seven functions by md5), and while any product is ticked for any month
-- (product_sale_to_company_months holds a row that says so): untick them on the Products page first, or know that the
-- report's Company row then goes back to being shared among the staff for those months. It puts back save_product,
-- invoice_staff_sales_ledger and report_sales_by_service_staff exactly as they were before 575 (checked by md5), drops the
-- four new functions, the two triggers, the table of months and the column products.sale_to_company (the audit log keeps
-- every change of the box). In ONE transaction (begin; this file; commit;). It waits at most 5 seconds for others' saves.
-- The 575 line in supabase_migrations.schema_migrations is not this file's (the production file does both).
set local lock_timeout = '5s';
do $undo575$
declare
  c_after constant text[] := array[
    'trg_product_sale_to_company_month()', '6d05df3cf3cf8f7b2710f764a0f63cce',
    'product_sale_to_company_in(uuid,date)', '7f5d7bb5a688cf17856d8560702d6f4e',
    'promotion_company_value(uuid,uuid,numeric,date)', '29e1e978b783545dea172a03e00e7e3c',
    'company_sale_lines()', '041827484c10a5e1f6b59b857f3bf569',
    'invoice_staff_sales_ledger()', 'a642c6d15d10cc872bd27c345a4a01c5',
    'report_sales_by_service_staff(date,date,uuid)', 'bdc2d6a97c005a780f1813b153d8fa27',
    'save_product(uuid,jsonb,uuid[],uuid[])', '56d42956b73f3772a048585d659d898e'];
begin
  for j in 1 .. cardinality(c_after) by 2 loop
    if to_regprocedure('public.' || c_after[j]) is null
       or md5(pg_get_functiondef(to_regprocedure('public.' || c_after[j]))) <> c_after[j+1] then
      raise exception 'undo 575: public.% is not 575''s. Nothing was changed.', c_after[j]; end if;
  end loop;
  if exists (select 1 from public.product_sale_to_company_months where sale_to_company) then
    raise exception 'undo 575: % product(s) are ticked "Sale goes to the company" for some month. Untick them first. Nothing was changed.',
      (select count(distinct product_id) from public.product_sale_to_company_months where sale_to_company); end if;
end $undo575$;

CREATE OR REPLACE FUNCTION public.save_product(p_id uuid, p_fields jsonb, p_category_ids uuid[] DEFAULT NULL::uuid[], p_supplier_ids uuid[] DEFAULT NULL::uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
-- 420: the Products page's Add and Edit (STOCK-12a). The product and its
-- category and supplier links are saved together or not at all, and every
-- refusal is said. Who: can_edit_products(). p_id null adds a product.
-- p_fields: name, sku, product_type, category, brand, brand_id, uom, barcode,
-- description, supplier_name, default_cost_price, is_active; a key left out
-- keeps what is saved (on Add, the column's default). p_category_ids and
-- p_supplier_ids replace the links; null leaves them as they are. Switching a
-- product off is checked by the retire trigger.
-- 499 (the user, 7 Nov 2026): default_cost_price, shown as Price, is the selling price. When an
-- Owner or Manager saves, it is set on the Price List of every active store where it differs.
-- Left alone: a blank price; a machine on the Special page that only rents. The answer's
-- prices_set says how many stores changed.
-- 501 (the user, 7 Nov 2026): its sale price on the Special page follows too, with an Audit Log
-- entry saying what it was; special_price_set says whether it changed.
-- 551 (the Owner, 3 Dec 2026): no_affiliate_commission (true or false), "No commission for
-- affiliates" on an own or third-party product: it earns no Tier 1 or Tier 2 commission on new
-- sales and keeps its type for everything else. Refused as true on a No-commission product (it
-- earns none already); cleared when a product is made a No-commission one. In the audit entry with
-- the other fields.
-- 553 (the Owner, 3 Dec 2026): only an Owner changes a product's commission settings: its type and
-- No commission for affiliates (535's Owner check: an active Owner; anyone else, the secret key
-- included, 42501). On a product being added anyone who may add it chooses its type; only an Owner
-- sets the switch on. Every other field as before.
declare
  c_uuid constant text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
  v_role public.user_role; v_old public.products%rowtype; v_new public.products%rowtype;
  v_dup public.products%rowtype; v_id uuid; v text; v_store uuid; v_prices int := 0; v_sp record; v_special int := 0;
begin
  v_role := public.require_active_staff();  -- 420: active staff only (406)
  if v_role is not null and not public.can_edit_products() then
    raise exception 'Only an Owner, Manager or Inventory Manager can add or change products.' using errcode = '42501'; end if;
  if p_fields is null or jsonb_typeof(p_fields) <> 'object' then raise exception 'Nothing to save'; end if;
  if p_id is not null then
    select * into v_old from public.products where id = p_id for update;
    if not found then raise exception 'Product not found'; end if;
    if v_old.deleted_at is not null then raise exception 'This product is deleted. Restore it first.'; end if;
    v_new := v_old;
  else
    v_new.product_type := 'own'; v_new.uom := 'pcs'; v_new.default_cost_price := 0; v_new.is_active := true;
    v_new.no_affiliate_commission := false;  -- 551
  end if;

  if p_fields ? 'name' then v_new.name := nullif(btrim(coalesce(p_fields->>'name', '')), ''); end if;
  if p_fields ? 'sku' then v_new.sku := nullif(btrim(coalesce(p_fields->>'sku', '')), ''); end if;
  if v_new.name is null then raise exception 'Product name is required.'; end if;
  if v_new.sku is null then raise exception 'SKU / product code is required.'; end if;
  if p_fields ? 'product_type' then
    if coalesce(p_fields->>'product_type', '') not in ('own', 'third_party', 'no_commission') then
      raise exception 'Choose the product type.'; end if;
    v_new.product_type := (p_fields->>'product_type')::public.product_type;
  end if;
  -- 551: No commission for affiliates.
  if p_fields ? 'no_affiliate_commission' then
    if jsonb_typeof(p_fields->'no_affiliate_commission') is distinct from 'boolean' then
      raise exception 'No commission for affiliates must be ticked or not.'; end if;
    v_new.no_affiliate_commission := (p_fields->>'no_affiliate_commission')::boolean;
  end if;
  if v_new.product_type = 'no_commission' and v_new.no_affiliate_commission then
    if p_fields->'no_affiliate_commission' = 'true'::jsonb then
      raise exception 'A No-commission product earns no affiliate commission already. Untick No commission for affiliates.'; end if;
    v_new.no_affiliate_commission := false;
  end if;
  -- 553: the commission settings are the Owner's (a key sent as it is changes nothing and is not refused).
  if public.current_user_role() is distinct from 'owner'
     and (case when p_id is null then coalesce(v_new.no_affiliate_commission, false)
               else v_new.product_type is distinct from v_old.product_type
                    or v_new.no_affiliate_commission is distinct from v_old.no_affiliate_commission end) then
    raise exception 'Only an Owner can change a product''s commission settings (type or No commission for affiliates).' using errcode = '42501'; end if;
  if p_fields ? 'uom' then v_new.uom := coalesce(nullif(btrim(coalesce(p_fields->>'uom', '')), ''), 'pcs'); end if;
  if p_fields ? 'default_cost_price' then
    v := btrim(coalesce(p_fields->>'default_cost_price', '0'));
    if v !~ '^[0-9]{1,10}(\.[0-9]{1,2})?$' then
      raise exception 'Price must be 0 or more, with at most 2 decimal places.'; end if;
    v_new.default_cost_price := v::numeric;
  end if;
  if p_fields ? 'is_active' then
    if jsonb_typeof(p_fields->'is_active') <> 'boolean' then raise exception 'Active must be ticked or not.'; end if;
    v_new.is_active := (p_fields->>'is_active')::boolean;
  end if;
  if p_fields ? 'brand_id' then
    v := nullif(btrim(coalesce(p_fields->>'brand_id', '')), '');
    -- A deleted brand the product already has may stay; a new one may not.
    if v is not null and (v !~* c_uuid or not exists (select 1 from public.brands b where b.id = v::uuid
                                                       and (b.deleted_at is null or b.id = v_old.brand_id))) then
      raise exception 'Choose a brand from the list.'; end if;
    v_new.brand_id := v::uuid;
  end if;
  if p_fields ? 'category' then v_new.category := nullif(btrim(coalesce(p_fields->>'category', '')), ''); end if;
  if p_fields ? 'brand' then v_new.brand := nullif(btrim(coalesce(p_fields->>'brand', '')), ''); end if;
  if p_fields ? 'barcode' then v_new.barcode := nullif(btrim(coalesce(p_fields->>'barcode', '')), ''); end if;
  if p_fields ? 'description' then v_new.description := nullif(btrim(coalesce(p_fields->>'description', '')), ''); end if;
  if p_fields ? 'supplier_name' then v_new.supplier_name := nullif(btrim(coalesce(p_fields->>'supplier_name', '')), ''); end if;

  -- A SKU is unique over every product, deleted ones included.
  select * into v_dup from public.products p where p.sku = v_new.sku and p.id is distinct from p_id limit 1;
  if found then
    if v_dup.deleted_at is not null then
      raise exception 'That SKU belongs to a deleted product (%). Tick "Show deleted" and restore it instead.', v_dup.name; end if;
    raise exception 'That SKU already exists (%). Use a unique product code.', v_dup.name;
  end if;
  -- A link the product already has stays even when its category or supplier
  -- was deleted since (the page keeps it); a new link must be to a live one.
  if exists (select 1 from unnest(coalesce(p_category_ids, '{}'::uuid[])) x
              where x is null or not exists (select 1 from public.categories c where c.id = x
                and (c.deleted_at is null or exists (select 1 from public.product_categories pc
                                                      where pc.product_id = p_id and pc.category_id = x)))) then
    raise exception 'A chosen category no longer exists. Refresh the page and try again.'; end if;
  if exists (select 1 from unnest(coalesce(p_supplier_ids, '{}'::uuid[])) x
              where x is null or not exists (select 1 from public.suppliers s where s.id = x
                and (s.deleted_at is null or exists (select 1 from public.product_suppliers ps
                                                      where ps.product_id = p_id and ps.supplier_id = x)))) then
    raise exception 'A chosen supplier no longer exists. Refresh the page and try again.'; end if;

  begin
    if p_id is null then
      insert into public.products (name, sku, product_type, category, brand, brand_id, uom, barcode, description,
                                   supplier_name, default_cost_price, is_active, no_affiliate_commission)
      values (v_new.name, v_new.sku, v_new.product_type, v_new.category, v_new.brand, v_new.brand_id, v_new.uom,
              v_new.barcode, v_new.description, v_new.supplier_name, v_new.default_cost_price, v_new.is_active,
              v_new.no_affiliate_commission)
      returning id into v_id;
    else
      update public.products
         set name = v_new.name, sku = v_new.sku, product_type = v_new.product_type, category = v_new.category,
             brand = v_new.brand, brand_id = v_new.brand_id, uom = v_new.uom, barcode = v_new.barcode,
             description = v_new.description, supplier_name = v_new.supplier_name,
             default_cost_price = v_new.default_cost_price, is_active = v_new.is_active,
             no_affiliate_commission = v_new.no_affiliate_commission, updated_at = now()
       where id = p_id;
      v_id := p_id;
    end if;
  exception when unique_violation then
    raise exception 'That SKU already exists. Use a unique product code.';
  end;

  if p_category_ids is not null then
    delete from public.product_categories pc where pc.product_id = v_id and not (pc.category_id = any (p_category_ids));
    insert into public.product_categories (product_id, category_id)
    select distinct v_id, x from unnest(p_category_ids) x on conflict do nothing;
  end if;
  if p_supplier_ids is not null then
    delete from public.product_suppliers ps where ps.product_id = v_id and not (ps.supplier_id = any (p_supplier_ids));
    insert into public.product_suppliers (product_id, supplier_id)
    select distinct v_id, x from unnest(p_supplier_ids) x on conflict do nothing;
  end if;

  perform public.write_audit('products', v_id, case when p_id is null then 'product_created' else 'product_updated' end,
    case when p_id is null then null else to_jsonb(v_old) end,
    (select to_jsonb(p) from public.products p where p.id = v_id)
      || jsonb_build_object('category_ids', p_category_ids, 'supplier_ids', p_supplier_ids));
  -- 499: the Price List page's own function, as the caller, with its Audit Log entry.
  if v_new.default_cost_price > 0 and public.is_owner_or_manager()
     and not exists (select 1 from public.special_products sp
                      where sp.product_id = v_id and sp.deleted_at is null and sp.sale_price = 0) then
    for v_store in
      select st.id from public.stores st
       where st.deleted_at is null and st.is_active
         and not exists (select 1 from public.store_product_prices s
                          where s.store_id = st.id and s.product_id = v_id and s.deleted_at is null
                            and s.selling_price = v_new.default_cost_price)
       order by st.id
    loop
      perform public.set_product_prices(v_store, v_id, v_new.default_cost_price, v_new.default_cost_price, 'available');
      v_prices := v_prices + 1;
    end loop;
    -- 501: the check above has left out a machine that only rents.
    for v_sp in select sp.id, sp.name, sp.sku, sp.sale_price from public.special_products sp
                 where sp.product_id = v_id and sp.deleted_at is null and sp.sale_price <> v_new.default_cost_price
    loop
      update public.special_products set sale_price = v_new.default_cost_price where id = v_sp.id;
      perform public.write_audit_ex('special_products', v_sp.id, 'special_product_sale_price',
        jsonb_build_object('sale_price', v_sp.sale_price),
        jsonb_build_object('sale_price', v_new.default_cost_price, 'product', v_sp.name, 'sku', v_sp.sku), 'catalogue', null, null);
      v_special := v_special + 1;
    end loop;
  end if;
  return jsonb_build_object('success', true, 'product_id', v_id, 'created', p_id is null, 'prices_set', v_prices, 'special_price_set', v_special);
end $function$;

CREATE OR REPLACE FUNCTION public.invoice_staff_sales_ledger()
 RETURNS TABLE(invoice_id uuid, event_id uuid, event_kind text, sales_date date, credited_on date, staff_id uuid, attribution text, staff_count integer, event_amount numeric, amount numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 358: reads invoice_sales_ledger(), so revenue here is revenue on the headline.
  select l.invoice_id, l.event_id, l.event_kind, l.sales_date,
         case when b.invoice_id is not null and l.sales_date < b.moved_before then b.credited_on else l.sales_date end,
         s.staff_id, s.attribution, (count(*) over (partition by l.event_id))::integer, l.amount, s.share
    from public.invoice_sales_ledger() l
    left join public.sales_credit_backfill b on b.invoice_id = l.invoice_id
    cross join lateral public.invoice_sales_credit_split(l.invoice_id, l.amount) s
   -- 396: a rental's late fee is credited to no member of staff (the Owner, 6 Oct 2026).
   where not public.invoice_is_late_fee(l.invoice_id)
$function$;

CREATE OR REPLACE FUNCTION public.report_sales_by_service_staff(p_from date DEFAULT NULL::date, p_to date DEFAULT NULL::date, p_store_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
-- 358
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
      from inp where inp.credited_in group by inp.staff_id, inp.invoice_id
  ), per_staff as (
    select pi.staff_id, p.full_name as staff_name, coalesce(p.is_active, true) as is_active,
           count(*) filter (where pi.credited > 0) as invoices_served,
           sum(pi.credited) as shared_sales,
           sum(pi.touched) as receipts_on_invoices_served,
           coalesce(sum(pi.credited) filter (where pi.via_creator), 0) as credited_as_creator,
           coalesce((select sum(x.amount) from inp x
                      where x.credited_in and not x.sold_in and x.staff_id = pi.staff_id), 0) as backfilled_in
      from per_inv pi left join public.profiles p on p.id = pi.staff_id
     group by pi.staff_id, p.full_name, p.is_active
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
  into v;
  return v || jsonb_build_object('difference',
    (v->>'staff_total')::numeric + (v->>'late_fees_not_credited')::numeric
    - ((v->>'revenue')::numeric + (v->>'backfill_in')::numeric - (v->>'backfill_out')::numeric));
end $function$;

drop trigger products_sale_to_company_added on public.products;
drop trigger products_sale_to_company_changed on public.products;
drop function public.company_sale_lines();
drop function public.promotion_company_value(uuid,uuid,numeric,date);
drop function public.product_sale_to_company_in(uuid,date);
drop function public.trg_product_sale_to_company_month();
drop table public.product_sale_to_company_months;
alter table public.products drop column sale_to_company;

do $check575$
declare
  c_before constant text[] := array[
    'save_product(uuid,jsonb,uuid[],uuid[])', 'aea7a7664a18830f93f3fad99ec1c949',
    'invoice_staff_sales_ledger()', '95c926c8640fedeed725324a25beda9d',
    'report_sales_by_service_staff(date,date,uuid)', '908e84854e5322500ea41c1d6bc26d70'];
begin
  for j in 1 .. cardinality(c_before) by 2 loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_before[j]))) <> c_before[j+1] then
      raise exception 'undo 575: public.% did not come back exactly. Nothing was changed.', c_before[j]; end if;
  end loop;
end $check575$;
notify pgrst, 'reload schema';
