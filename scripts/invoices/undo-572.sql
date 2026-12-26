-- Undoes supabase/572_warehouse_sends_once_own_payments_none_stays_none.sql: the five functions are 570's again, and with them the four
-- faults its header names.
-- "FULFIL FROM" goes back to the store on every invoice the chosen warehouse has sent for, a settled, cancelled or deleted one as well.
-- 570's text does not read what was sent, so it would send everything again each time such an invoice settles, and by hand nobody can set
-- those back. A warehouse that has not sent for the invoice stays. The invoices are named in a notice, and by the last line of the
-- production file, so that it can be put back should 572 go in again. A unit added to one of them and not yet paid then comes from the store.
-- What was saved meanwhile stays: the entries of what a warehouse sent; and "None", on the invoice of an exchange also where nobody chose
-- it (case 3 of L30). No stock, payment or commission changes.
-- Once 570's text has sent from a warehouse again, the migration as it is does not go in any more: its check for such sends stops it.
-- The page of 572 can stay, and it is better to leave it: the older one offers "Fulfil from" on the invoice of an exchange again. Its
-- "None" is not kept until 572 is in again.
-- In ONE transaction (begin; this file; commit;). It refuses, changing nothing, if 572 is not in or one of the five was changed after it.
-- It waits at most 5 seconds for invoices that are being saved, then refuses with nothing changed: run it again a moment later.
-- The 572 line in supabase_migrations.schema_migrations is not this file's: take it out too (the production file does both).
set local lock_timeout = '5s';
do $undo572$
declare
  c_fn constant text[] := array[  -- the function, its rights, 572's, 570's
    'correct_invoice(uuid,jsonb,jsonb,text,uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      'c975f5ff5fcd159a83efdfe1261f04f5', '28872e80376645ff50f81b21b8897ba7',
    'create_exchange_invoice(uuid)', 'postgres=X/postgres,service_role=X/postgres',
      '7e6f678079a86a18dba6e3be9635a184', '127080bc404a20b734c073a67633efb8',
    'set_invoice_affiliate(uuid,uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '1a3823cbaf1e4fe2a35adf91cdb4fc80', '4b0274f8b7a070fd7d3617c7765a5bb9',
    'set_invoice_fulfilment_warehouse(uuid,uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '40176c95f287962ef811784ad4c89f31', 'c05b9a969e052f0cf6eb99f4d99d8d43',
    'trg_fulfil_from_warehouse()', 'postgres=X/postgres,service_role=X/postgres',
      'f634fe4c03c2c628a5af15e0a8a43c7a', 'e3a4f5516c7ec000333e6e1735afb892'];
  c_part constant text[] := array[  -- in which function (1 to 4), 572's text, what was there before
'1',
$a$ -- 572 (L29; the Owner, 25 Dec 2026: "Yes, build them"): a payment this save corrects, splits or removes belongs to this
 -- invoice, as correct_invoice_payment_methods asks of a method. Another invoice's, or one that is not found, is
 -- refused before anything is written.
 if exists(select 1 from (
      select (c1.value->>'payment_id')::uuid as id from jsonb_array_elements(coalesce(p_header->'payment_corrections','[]'::jsonb)) c1
      union all select c2.value::uuid from jsonb_array_elements_text(coalesce(p_header->'payment_removals','[]'::jsonb)) c2) sent
     where not exists(select 1 from public.invoice_payments p where p.id=sent.id and p.invoice_id=i.id)) then
   raise exception 'That payment does not belong to this invoice'; end if;
 -- 370: the names of people on unchanged ticket lines.
$a$,
$n$ -- 370: the names of people on unchanged ticket lines.
$n$,
'2',
$a$    (invoice_no, store_id, customer_id, affiliate_id, affiliate_selection_explicit, created_by, status,  -- 572: "None" is kept
$a$,
$n$    (invoice_no, store_id, customer_id, affiliate_id, created_by, status,
$n$,
'2',
$a$     v_ex.exchange_affiliate_id,
     -- 572 (L30; the Owner, 25 Dec 2026: "Yes, build them"): without an affiliate, true is "None": nobody earns; false
     -- is that nobody chose: the customer's referrer earns. So it is the exchange's own; or, on one left as the original
     -- sale, that sale's, taken over with its affiliate or its "None".
     v_ex.affiliate_selection_explicit
       -- 572: SALE'S AFFILIATE GONE. Also where that affiliate was not taken over, being deleted or no longer eligible
       -- (exchange_inherited_affiliate). Not asked of the Owner: without the next line it earns as if nobody had chosen.
       or (v_orig.affiliate_id is not null and v_ex.exchange_affiliate_id is null)
       or (coalesce(v_orig.affiliate_selection_explicit, false) and v_ex.exchange_affiliate_id is not distinct from v_orig.affiliate_id),
     coalesce(v_ex.raised_by, v_ex.created_by),  -- 570: its staff signature is the exchange's "Raised by"
$a$,
$n$     v_ex.exchange_affiliate_id, coalesce(v_ex.raised_by, v_ex.created_by),  -- 570: its staff signature is the exchange's "Raised by"
$n$,
'3',
$a$  -- 572 (L31; the Owner, 25 Dec 2026: "Yes, build them"): "None" is a choice as well, as without it
  -- the customer's referrer earns. So it is unchanged only where it was chosen before.
  if v_old is not distinct from p_affiliate_id
     and (p_affiliate_id is not null or v_inv.affiliate_selection_explicit) then
$a$,
$n$  if v_old is not distinct from p_affiliate_id then
$n$,
'3',
$a$          auth.uid(), 'Affiliate ' || case when p_affiliate_id is not null then 'selected' when v_old is null then 'set to None' else 'removed' end);  -- 572
$a$,
$n$          auth.uid(), 'Affiliate ' || case when p_affiliate_id is null then 'removed' else 'selected' end);
$n$,
'3',
$a$    'invoice', case when p_affiliate_id is null and v_old is null then 'Affiliate set to None' end, v_inv.store_id);  -- 572
$a$,
$n$    'invoice', null, v_inv.store_id);
$n$,
'4',
$a$    return jsonb_build_object('success', true, 'fulfil_from', 'store');
  end if;

  -- 572 (L28; the Owner, 25 Dec 2026: "Yes, build them"): the items of an exchange left the store when
  -- it was made. A warehouse that is on its invoice can still be taken off (above).
  if v_inv.is_exchange then
    raise exception 'The items of an exchange left the store when the exchange was made, so its invoice cannot be fulfilled from a warehouse.'; end if;
$a$,
$n$    return jsonb_build_object('success', true, 'fulfil_from', 'store');
  end if;
$n$];
  c_trigger constant text := $t$CREATE OR REPLACE FUNCTION public.trg_fulfil_from_warehouse()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_it record; v_have integer;
begin
  if new.fulfil_warehouse_id is null then return null; end if;
  if new.status not in ('paid','completed_foc') or old.status is not distinct from new.status then
    return null; end if;
  -- 399: goods handed over from the store before full payment are out of
  -- the store already (still out, or kept as Not returned); taking every
  -- line from the warehouse as well would count them twice. The setter
  -- and the hand-over refuse the combination; this is the backstop. Only
  -- the hand-over movements: the payment's own deduction is on the invoice
  -- by now.
  if exists (select 1 from public.invoice_handover_lines hl
               join public.stock_movements m on m.id = hl.movement_id
              where hl.invoice_id = new.id
                and m.quantity
                    - coalesce((select sum(v.quantity) from public.stock_movements v
                                 where v.reversed_sale_id = m.id and v.movement_type::text = 'invoice_cancel_return'), 0)
                    - coalesce((select sum(d.sellable_quantity + d.damaged_quantity) from public.invoice_stock_dispositions d
                                 where d.movement_id = m.id), 0) > 0) then
    raise exception 'Goods on % were handed over from the store before it was paid in full, so it cannot also be fulfilled from a warehouse. Set "Fulfil from" back to the store''s stock and try again.', new.invoice_no; end if;

  -- 481 (the Owner, 29 Oct 2026, Q2 "Fix it separately"): each product line
  -- less the units a refund by line paid back since the last reopening (or
  -- the sale): the payment took no store stock for them
  -- (invoice_stock_to_deduct), so none comes from the warehouse.
  for v_it in
    select ii.product_id,
           sum(ii.quantity) - coalesce((select sum(u.quantity) from public.invoice_refunded_stock(new.id) u
                                         where u.line_kind = 'product' and u.item_id = ii.product_id), 0) as qty,
           p.name
      from public.invoice_items ii join public.products p on p.id = ii.product_id
     where ii.invoice_id = new.id and ii.line_kind = 'product' and ii.product_id is not null
       -- 495 (the user, 6 Nov 2026): a service holds no stock, so it asks nothing
       -- of the warehouse and the store is given nothing back for it.
       and not public.product_is_service(ii.product_id)
     group by ii.product_id, p.name
  loop
    continue when v_it.qty <= 0;
    select coalesce(current_qty,0) into v_have from public.warehouse_inventory
     where warehouse_id = new.fulfil_warehouse_id and product_id = v_it.product_id for update;
    if coalesce(v_have,0) < v_it.qty then
      raise exception 'Warehouse stock ran out for "%" (need %, have %)',
        v_it.name, v_it.qty, coalesce(v_have,0);
    end if;
    update public.warehouse_inventory
       set current_qty = current_qty - v_it.qty, updated_at = now()
     where warehouse_id = new.fulfil_warehouse_id and product_id = v_it.product_id;

    -- Give back the store stock the normal paid-invoice flow removed, so the
    -- goods are only ever counted out once.
    update public.store_inventory
       set current_qty = current_qty + v_it.qty, updated_at = now()
     where store_id = new.store_id and product_id = v_it.product_id;
  end loop;

  perform public.write_audit_ex('invoices', new.id, 'invoice_fulfilled_from_warehouse', null,
    jsonb_build_object('warehouse', new.fulfil_warehouse_id), 'inventory', null, new.store_id);
  return null;
end $function$
$t$;  -- the fifth, whole
  v_def text[]; v_acl text; f oid; k int; v_off text;
begin
  if current_setting('lock_timeout') <> '5s' then
    raise exception 'undo-572: run it in one transaction (begin; this file; commit;). Nothing was changed.'; end if;
  for j in 1 .. 5 loop
    f := to_regprocedure('public.' || c_fn[4*j-3]);
    v_def[j] := pg_get_functiondef(f);
    if md5(v_def[j]) = c_fn[4*j] then raise exception 'undo-572: 572, or a part of it, is not in. Nothing was changed.'; end if;
    if md5(v_def[j]) is distinct from c_fn[4*j-1] then
      raise exception 'undo-572: public.% is not the one this was tested with (md5 %). Nothing was changed.', c_fn[4*j-3], coalesce(md5(v_def[j]), 'missing'); end if;
    select string_agg(x::text, ',' order by x::text collate "C") into v_acl from pg_proc p, unnest(p.proacl) x where p.oid = f;
    if v_acl is distinct from c_fn[4*j-2] then
      raise exception 'undo-572: the rights on public.% are not as tested (%). Nothing was changed.', c_fn[4*j-3], v_acl; end if;
  end loop;
  for i in 1 .. cardinality(c_part) by 3 loop
    k := c_part[i]::int;
    if (length(v_def[k]) - length(replace(v_def[k], c_part[i+1], ''))) / length(c_part[i+1]) <> 1 then
      raise exception 'undo-572: part % is not in the function exactly once. Nothing was changed.', (i + 2) / 3; end if;
    v_def[k] := replace(v_def[k], c_part[i+1], c_part[i+2]);
  end loop;
  v_def[5] := c_trigger;
  for j in 1 .. 5 loop
    if md5(v_def[j]) <> c_fn[4*j] then
      raise exception 'undo-572: the new text of public.% is not the tested one (md5 %). Nothing was changed.', c_fn[4*j-3], md5(v_def[j]); end if;
    execute v_def[j];
    f := to_regprocedure('public.' || c_fn[4*j-3]);
    select string_agg(x::text, ',' order by x::text collate "C") into v_acl from pg_proc p, unnest(p.proacl) x where p.oid = f;
    if md5(pg_get_functiondef(f)) <> c_fn[4*j] or v_acl is distinct from c_fn[4*j-2] then
      raise exception 'undo-572: public.% was not installed as tested. Nothing was changed.', c_fn[4*j-3]; end if;
  end loop;
  -- No invoice is being saved while the rest runs: what a payment sends is on record only once that payment is saved. Reading goes on.
  -- (Not "share row exclusive": a save locks its invoice first, so it and this could wait for each other.)
  lock table public.invoices in exclusive mode;
  -- "Fulfil from" back to the store where that same warehouse has sent for the invoice (see above).
  with s as (select i.id, i.invoice_no, i.status, i.deleted_at, w.name from public.invoices i join public.warehouses w on w.id = i.fulfil_warehouse_id
              where exists (select 1 from public.audit_logs a where a.table_name = 'invoices' and a.record_id = i.id
                      and a.action = 'invoice_fulfilled_from_warehouse' and a.new_data->>'warehouse' = i.fulfil_warehouse_id::text)
                for update of i),
       u as (update public.invoices i set fulfil_warehouse_id = null from s where i.id = s.id returning s.*)
  select string_agg(u.invoice_no || ' (' || replace(u.status::text, '_', ' ') || case when u.deleted_at is null then '' else ', deleted' end || ', ' || u.name || ')',
           '; ' order by u.invoice_no) into v_off from u;
  perform set_config('undo572.fulfil_from', coalesce(v_off, 'none'), true);  -- for the last line of the production file
  raise notice 'undo-572: "Fulfil from" set back to the store on: %', coalesce(v_off, 'none');
end $undo572$;
