-- 574_therapy_services_in_promotions.sql
--
-- A THERAPY SERVICE AS AN ITEM OF A PROMOTION (the Owner, 28 Dec 2026)
--   "In the system, I cannot select the service from the therapy service"
--
-- WHAT WAS MISSING
--   A promotion's "Treatment" was a typed name only: it had no price, and no treatment was recorded for the customer.
--
-- THE RULE
--   1. Promotions page, both forms: an Owner or Manager adds an active therapy service and a quantity as a fixed item. It is kept as a
--      'treatment' with therapy_service_id; its name is the service's (every page and print shows treatment_name). A typed treatment
--      stays as it was. Old pages (add_promotion_item without the new last argument) keep working.
--   2. When the invoice is paid (or completed free of charge) the customer gets single treatments, one row per line and service:
--      quantity = line quantity x the item's quantity, no expiry, as a service sold on its own line. Also from a promotion nested
--      inside the promotion, and from one the customer picked in it (a choice group of promotions, a "prize"). The same service
--      twice (two items, or the promotion and the one nested in it): one row, units added.
--   3. The promotion's original value, the bundle weight of a component exchange and the affiliate commission's own/third-party split
--      count the service at its price at the store (therapy_service_price: the store's own price, else the standard price; never 0
--      or none because the store does not offer it). Whether the store offers the service is not checked, as for a package.
--   4. Paid value of a row: the line's paid value by weight = price x units, against everything the line gave, at that store (as
--      exchange_credit_value weighs a line). The cents add up: the row of the largest weight (on a tie, the first by service id)
--      takes what rounding leaves. Every weight 0: the line's value equally per unit.
--   5. Afterwards they are what a service sold on its own line is: cancel, reopen, merge, balance, as they are (no screen lists them
--      yet). Correct Invoice closes them only when it changes their line (another promotion, picked promotion or quantity: the line
--      is settled anew) or removes it. A line it leaves as it is keeps exactly what it has, also when the promotion changed since and
--      also when the line was settled before 574 (promotion_line_therapy_settled); another customer or store takes that along as it
--      is, as a therapy package goes along: the promotion is not read again. Refund: as a therapy package inside a promotion
--      (363): a refund of the whole rest of the line closes its unused treatments; a part refund leaves them; while a reopening
--      waits it is refused. ONE DIFFERENCE to a package: where a treatment of the line is used, the refund of the whole rest is
--      refused (a part refund is still possible); a package asks for an override instead. No visit is recorded today (used is 0).
--   6. The promotion's contents are read once, when the line is first settled, as for a package inside a promotion: an item added
--      or removed between the sale and full payment counts.
--   7. invoice_display_names lists an invoice's service staff by their shown name, then id (it was in no set order).
--
-- WHERE ONE ROW PER LINE WAS ASSUMED (checked; 28 Dec 2026)
--   therapy_session_current_line (one current row per line) becomes therapy_session_current_line_service (line + service). No
--   ON CONFLICT names it or its columns (reopen_invoice, merge_customer_records and the rest insert or update by session id).
--   refund_invoice_therapy_sessions (select ... into by line) and invoice_action_plan (therapy_sessions ... limit 1) are reached
--   only for a line with its own therapy_service_id: one service, one row. invoice_refund_options lists every row: each now carries
--   session_id and service_id (the refund panel keyed them by line). cancelled_invoice_used_value, invoice_reopen_preview,
--   customer_therapy_session_balance, therapy_customer_entitlements, preview_customer_merge: by invoice or customer, summed.
--
-- LEFT AS IT IS
--   Archiving a therapy service a promotion holds: allowed, as today; the promotion still sells at its price and gives it.
--   The guided refund (invoice_action_plan) does not name a used treatment of a promotion line beforehand: the refund says it.
--   Correct Invoice takes a change of nothing but the picked promotion as no change (invoice_line_matches, since 349): nothing is
--   saved, so the line and its treatments stay as they are.
--
-- UNDO: scripts/invoices/undo-574.sql. TESTS: scripts/invoices/tests/therapy-services-in-promotions-574.sql,
--   scripts/promotions/tests/promotions-page.test.mjs, scripts/invoices/tests/promotion-sessions-panel-574.test.mjs.
do $go574$
declare
  c_before constant text[] := array[  -- function, md5 of pg_get_functiondef with 571 and 572 in
    'add_promotion_item(uuid,promotion_item_type,uuid,uuid,uuid,text,integer,text,uuid,uuid)', '40e0e06bd714ba82477d29061b5e5e2f',
    'create_therapy_sessions_for_invoice(uuid)', '5c7b78ef771fba2d92fe0ee906249fed',
    'correct_invoice_therapy_sessions(uuid,jsonb,uuid,uuid,text,uuid)', '269121e3dfa128fb50dab0adf7c0f86a',
    'promotion_original_total(uuid,uuid)', '2224e6ed26300f6fab2ee2c1a399c27c',
    'promotion_non_product_value(uuid,uuid)', '20a180f47de972217e09acc62506fa34',
    'promotion_commission_items(uuid,uuid,integer)', '18ddb0b047b98efd9b7ce1dede84788e',
    'promotion_commission_items(uuid,uuid,integer,text)', 'b14c01e44453453c1da6c6043e6da305',
    'invoice_refund_options(uuid)', 'cfe04a43b22786da80d903731f1f2cbf',
    'refund_invoice_recorded(uuid,jsonb,jsonb,jsonb,text,uuid)', '10926314097ca6bdbeeb766d7c2ca58c',
    'invoice_display_names(uuid)', 'ae81821ae6888f8fba4286b2eb8427c6'];
begin
  if to_regclass('public.promotion_line_therapy_settled') is not null
     or exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'promotion_items' and column_name = 'therapy_service_id') then
    raise exception '574 is in already. Nothing was changed.'; end if;
  for j in 1 .. cardinality(c_before) by 2 loop
    if to_regprocedure('public.' || c_before[j]) is null
       or md5(pg_get_functiondef(to_regprocedure('public.' || c_before[j]))) <> c_before[j+1] then
      raise exception '574: public.% is not the one this was made for. Nothing was changed.', c_before[j]; end if;
  end loop;
  if to_regclass('public.therapy_session_current_line') is null then
    raise exception '574: the index therapy_session_current_line is not there. Nothing was changed.'; end if;
end $go574$;

-- 1. The item: a treatment can be a therapy service.
alter table public.promotion_items add column therapy_service_id uuid references public.therapy_services(id);
alter table public.promotion_items add constraint promotion_items_service_is_treatment
  check (therapy_service_id is null or item_type = 'treatment');
create index idx_promotion_items_service on public.promotion_items (therapy_service_id) where therapy_service_id is not null;

-- 2. One current row per line and service (a line sold on its own has one service: the same rule for it).
drop index public.therapy_session_current_line;
create unique index therapy_session_current_line_service on public.customer_therapy_sessions (invoice_item_id, service_id) where is_current;

-- 3. The promotion lines whose treatments are settled: written when a line is first settled, taken out when a correction changes it.
--    Every promotion line of an invoice that was settled before 574 is in it from the start, so none of them is given anything later:
--    one with a paid date, or one paid or completed free of charge without it (Correct Invoice, Correct payment and a reopening can
--    settle an invoice and write no paid date).
create table public.promotion_line_therapy_settled (
  invoice_item_id uuid primary key references public.invoice_items(id) on delete cascade,
  settled_at timestamptz not null default now());
alter table public.promotion_line_therapy_settled enable row level security;
revoke all on table public.promotion_line_therapy_settled from public, anon, authenticated;
insert into public.promotion_line_therapy_settled (invoice_item_id, settled_at)
select ii.id, coalesce(i.paid_at, now()) from public.invoice_items ii join public.invoices i on i.id = ii.invoice_id
 where ii.line_kind = 'promotion' and (i.paid_at is not null or i.status in ('paid', 'completed_foc'));

-- 4. What a promotion line gives of the therapy services: its promotion's, a promotion's the customer picked in a choice group (a
--    prize; the picks are for the whole line), and those of the promotions inside them (as promotion_stock_items goes into them).
create function public.promotion_line_therapy_services(p_invoice_item_id uuid)
 returns table(service_id uuid, units integer)
 language sql stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
  with recursive t(pid, mult, depth) as (
    select l.pid, l.mult, 0
      from (select ii.promotion_id as pid, ii.quantity as mult from public.invoice_items ii
             where ii.id = p_invoice_item_id and ii.line_kind = 'promotion' and ii.promotion_id is not null
            union all
            select s.child_promotion_id, s.quantity from public.invoice_promotion_selections s
             where s.invoice_item_id = p_invoice_item_id and s.child_promotion_id is not null) l
    union all
    select pi.child_promotion_id, t.mult * pi.quantity, t.depth + 1
      from public.promotion_items pi join t on pi.promotion_id = t.pid
     where pi.item_type = 'promotion' and pi.child_promotion_id is not null and t.depth < 10)
  select pi.therapy_service_id, sum(pi.quantity * t.mult)::integer
    from t join public.promotion_items pi on pi.promotion_id = t.pid
   where pi.item_type = 'treatment' and pi.therapy_service_id is not null
   group by pi.therapy_service_id
$function$;
revoke all on function public.promotion_line_therapy_services(uuid) from public, anon, authenticated;
grant execute on function public.promotion_line_therapy_services(uuid) to service_role;

-- 5. add_promotion_item with the service as its last argument (one function of this name, as before).
drop function public.add_promotion_item(uuid,promotion_item_type,uuid,uuid,uuid,text,integer,text,uuid,uuid);
CREATE FUNCTION public.add_promotion_item(p_promotion_id uuid, p_item_type promotion_item_type, p_product_id uuid DEFAULT NULL::uuid, p_voucher_id uuid DEFAULT NULL::uuid, p_child_promotion_id uuid DEFAULT NULL::uuid, p_treatment_name text DEFAULT NULL::text, p_quantity integer DEFAULT 1, p_notes text DEFAULT NULL::text, p_therapy_package_id uuid DEFAULT NULL::uuid, p_credit_package_id uuid DEFAULT NULL::uuid, p_therapy_service_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_id uuid; v574_name text;
begin
  if not public.is_owner_or_manager() then
    raise exception 'Only an Owner or Manager can edit a promotion'; end if;
  if coalesce(p_quantity,0) <= 0 then raise exception 'Quantity must be greater than zero'; end if;

  if p_item_type = 'product' and p_product_id is null then
    raise exception 'Select a product'; end if;
  if p_item_type = 'voucher' and p_voucher_id is null then
    raise exception 'Select a voucher'; end if;
  if p_item_type = 'promotion' then
    if p_child_promotion_id is null then raise exception 'Select a promotion'; end if;
    perform public.validate_promotion_child(p_promotion_id, p_child_promotion_id);
  end if;
  -- 574: a treatment can be one of the therapy services (an active one); it is then named as the service, and the customer gets it
  -- as single treatments when the invoice is paid (create_therapy_sessions_for_invoice). A typed treatment stays as it was.
  if p_therapy_service_id is not null then
    if p_item_type <> 'treatment' then raise exception 'A therapy service is added as a treatment'; end if;
    select s.name into v574_name from public.therapy_services s
     where s.id = p_therapy_service_id and s.is_active and s.deleted_at is null;
    if not found then raise exception 'Select an active therapy service'; end if;
  end if;
  if p_item_type = 'treatment' and p_therapy_service_id is null and coalesce(trim(p_treatment_name),'') = '' then
    raise exception 'Enter a treatment name'; end if;
  if p_item_type = 'therapy' and p_therapy_package_id is null then
    raise exception 'Select a therapy package'; end if;
  -- 352: a package inside a promotion is never issued. Refuse to author it
  -- rather than let a customer pay for credit they will not receive. The
  -- comparison is on text so this still holds if the enum later gains
  -- premium_bundle before the issuing side is finished.
  if p_item_type::text in ('credit_package', 'premium_bundle') then
    raise exception 'A credit package or premium bundle inside a promotion is not issued yet: the customer would pay for the promotion and receive no credit. Sell the package on its own line, or on its own invoice, until this is supported.';
  end if;

  insert into public.promotion_items (
    promotion_id, item_type, product_id, voucher_id, child_promotion_id,
    treatment_name, quantity, notes, therapy_package_id, credit_package_id, therapy_service_id)
  values (p_promotion_id, p_item_type, p_product_id, p_voucher_id, p_child_promotion_id,
    coalesce(v574_name, nullif(trim(coalesce(p_treatment_name,'')),'')), p_quantity, p_notes,
    p_therapy_package_id, p_credit_package_id, p_therapy_service_id)
  returning id into v_id;

  perform public.write_audit_ex('promotion_items', v_id, 'promotion_item_added', null,
    jsonb_build_object('promotion', p_promotion_id, 'type', p_item_type, 'quantity', p_quantity)
      || case when p_therapy_service_id is null then '{}'::jsonb else jsonb_build_object('therapy_service', p_therapy_service_id) end,
    'catalogue', null, null);
  return v_id;
end $function$

;
revoke all on function public.add_promotion_item(uuid,promotion_item_type,uuid,uuid,uuid,text,integer,text,uuid,uuid,uuid) from public, anon;
grant execute on function public.add_promotion_item(uuid,promotion_item_type,uuid,uuid,uuid,text,integer,text,uuid,uuid,uuid) to authenticated, service_role;

-- 6. The functions, whole.
CREATE OR REPLACE FUNCTION public.create_therapy_sessions_for_invoice(p_invoice_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare inv public.invoices%rowtype; it record; count_created integer:=0;
 v574_n integer; v574_ws numeric; v574_w numeric; v574_total numeric;
begin
 select * into inv from public.invoices where id=p_invoice_id for update;
 if not found or inv.customer_id is null or inv.deleted_at is not null
  or inv.status not in ('paid','completed_foc') then return 0; end if;
 for it in select * from public.invoice_items where invoice_id=inv.id and therapy_service_id is not null order by id loop
  if exists(select 1 from public.customer_therapy_sessions where invoice_item_id=it.id and is_current) then continue; end if;
  insert into public.customer_therapy_sessions(customer_id,service_id,store_id,invoice_id,invoice_item_id,
   service_name_snapshot,service_minutes_snapshot,unit_price_snapshot,quantity_purchased,paid_value_snapshot,purchased_at)
  values(inv.customer_id,it.therapy_service_id,inv.store_id,inv.id,it.id,it.therapy_service_name_snapshot,
   it.therapy_service_minutes_snapshot,it.unit_price,it.quantity,public.invoice_discounted_line_value(it.id),coalesce(inv.paid_at,now()));
  count_created:=count_created+1;
 end loop;
 -- 574 (the Owner, 28 Dec 2026: "I cannot select the service from the therapy service"): a promotion line gives the therapy
 -- services of its promotion, and of a promotion picked in it (promotion_line_therapy_services), as single treatments, one row
 -- per line and service, no expiry, as a service sold on its own line. Read once, when the line is first settled, as for a
 -- therapy package inside a promotion; promotion_line_therapy_settled remembers it (lines settled before 574 are in it from the
 -- start), so a later settlement (reopening, Correct Invoice that leaves the line as it is, a payment corrected) adds nothing,
 -- also when the promotion changed since. A correction that changes the line takes it out again (correct_invoice_therapy_sessions):
 -- it is then settled anew.
 -- Paid value: the line's paid value by weight = the service's price at the store (therapy_service_price: the store's own price,
 -- else the standard price) x units, against everything the line gave, as exchange_credit_value weighs a line: its products
 -- (bundle_line_components, also those of a picked promotion), what its promotion and a picked one hold besides products, and the
 -- other picks. The cents add up: the row of the largest weight (on a tie, the first by service id) takes what rounding leaves.
 -- Services worth 0 share equally per unit: the line's value where everything on it is worth 0, else 0.
 for it in select ii.* from public.invoice_items ii
            where ii.invoice_id=inv.id and ii.line_kind='promotion' and ii.promotion_id is not null
              and not exists(select 1 from public.promotion_line_therapy_settled m where m.invoice_item_id=ii.id)
            order by ii.id loop
  insert into public.promotion_line_therapy_settled(invoice_item_id) values(it.id);
  continue when exists(select 1 from public.customer_therapy_sessions where invoice_item_id=it.id and is_current);
  select count(*),coalesce(sum(coalesce(public.therapy_service_price(s.service_id,inv.store_id),0)*s.units),0)
    into v574_n,v574_ws from public.promotion_line_therapy_services(it.id) s;
  continue when v574_n=0;
  v574_w:=coalesce((select sum(coalesce(pr.selling_price,0)*c.quantity) from public.bundle_line_components(it.id) c
                      left join public.store_product_prices pr on pr.store_id=inv.store_id and pr.product_id=c.product_id
                                and pr.is_active=true and pr.deleted_at is null),0)
          +coalesce(public.promotion_non_product_value(it.promotion_id,inv.store_id),0)*it.quantity
          +coalesce((select sum(s.quantity*coalesce(case
                when s.voucher_id is not null then (select v.selling_price from public.vouchers v where v.id=s.voucher_id)
                when s.therapy_package_id is not null then
                  (select tp.selling_price from public.unlimited_therapy_store_prices tp
                    where tp.store_id=inv.store_id and tp.package_id=s.therapy_package_id
                      and coalesce(tp.available_at_store,true) and tp.deleted_at is null)
                when s.credit_package_id is not null then
                  (select cp.customer_price from public.credit_packages cp where cp.id=s.credit_package_id and cp.deleted_at is null)
                when s.child_promotion_id is not null then public.promotion_non_product_value(s.child_promotion_id,inv.store_id)
              end,0)) from public.invoice_promotion_selections s where s.invoice_item_id=it.id),0);
  v574_total:=coalesce(public.invoice_discounted_line_value(it.id),0);
  if v574_w>v574_ws then v574_total:=round(v574_total*v574_ws/v574_w,2); end if;
  insert into public.customer_therapy_sessions(customer_id,service_id,store_id,invoice_id,invoice_item_id,
   service_name_snapshot,service_minutes_snapshot,unit_price_snapshot,quantity_purchased,paid_value_snapshot,purchased_at)
  select inv.customer_id,q.service_id,inv.store_id,inv.id,it.id,q.name,q.duration_minutes,q.price,q.units,
         case when q.rn=1 then v574_total-(sum(q.val) over ()-q.val) else q.val end,coalesce(inv.paid_at,now())
    from (select c.*,round(v574_total*c.w/sum(c.w) over (),2) as val,row_number() over (order by c.w desc,c.service_id) as rn
            from (select s.service_id,s.units,sv.name,sv.duration_minutes,p.price,
                         case when v574_ws>0 then p.price*s.units else s.units end as w
                    from public.promotion_line_therapy_services(it.id) s
                    join public.therapy_services sv on sv.id=s.service_id
                    cross join lateral (select coalesce(public.therapy_service_price(s.service_id,inv.store_id),0) as price) p) c) q;
  count_created:=count_created+v574_n;
 end loop;
 return count_created;
end $function$
;

CREATE OR REPLACE FUNCTION public.correct_invoice_therapy_sessions(p_invoice_id uuid, p_items jsonb, p_customer uuid, p_store uuid, p_reason text, p_request uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare s public.customer_therapy_sessions%rowtype; x jsonb; changed boolean; it public.invoice_items%rowtype;
 v479_from uuid; v479_since integer; v479_follow uuid[]:='{}'; v574_moved boolean; v574_lines uuid[];
begin
 -- 479 (the Owner, 27 Oct 2026, answer F: "allow ... customer change while
 -- reopened therapy sessions wait (sessions ... follow the new customer)"):
 -- the invoice's customer before this correction (correct_invoice saves the
 -- new one after this runs).
 select i.customer_id into v479_from from public.invoices i where i.id=p_invoice_id;
 -- 574: the promotion lines this correction changes: removed, or another promotion or quantity, or another promotion picked in it
 -- (invoice_line_matches: a correction whose only change is the pick is saved as no change, so its treatments stay too).
 select coalesce(array_agg(ii.id),'{}') into v574_lines from public.invoice_items ii
  where ii.invoice_id=p_invoice_id and ii.line_kind='promotion'
    and not exists(select 1 from jsonb_array_elements(p_items) e where e->>'invoice_item_id'=ii.id::text
      and (nullif(e->>'promotion_id','')::uuid,(e->>'quantity')::integer) is not distinct from (ii.promotion_id,ii.quantity)
      and (public.invoice_line_matches(ii.id,e)
           or (select jsonb_object_agg(k.pid,k.n) from
                (select (o->>'child_promotion_id')::uuid as pid,sum((o->>'quantity')::integer) as n
                   from jsonb_array_elements(coalesce(e->'selections','[]')) g,jsonb_array_elements(coalesce(g->'options','[]')) o
                  where nullif(o->>'child_promotion_id','') is not null and coalesce((o->>'quantity')::integer,0)>0 group by 1) k)
              is not distinct from
              (select jsonb_object_agg(k.pid,k.n) from
                (select c.child_promotion_id as pid,sum(c.quantity) as n from public.invoice_promotion_selections c
                  where c.invoice_item_id=ii.id and c.child_promotion_id is not null group by 1) k)));
 for s in select * from public.customer_therapy_sessions where invoice_id=p_invoice_id and is_current order by id for update loop
  select value into x from jsonb_array_elements(p_items) where value->>'invoice_item_id'=s.invoice_item_id::text;
  select * into it from public.invoice_items where id=s.invoice_item_id;
  -- 479: the session's customer changes when the correction changes the
  -- invoice's customer to someone other than the session's holder (before
  -- 479, when it is not the session's holder: the invoice's customer was
  -- always the holder then, so it is the same test), so sessions a customer
  -- change left with their holder ('keep', below) are not taken by a later
  -- correction that keeps the invoice's customer, or sets it back to them.
  -- 574: a treatment a promotion line gave follows its line: it is moved when the correction changes the line or its store (the
  -- line's own service and quantity are those of a line sold on its own).
  v574_moved:=case when it.line_kind='promotion' then it.id=any(v574_lines) or p_store is distinct from s.store_id
                   else x is null or (nullif(x->>'therapy_service_id','')::uuid,(x->>'quantity')::integer,p_store)
                          is distinct from (s.service_id,s.quantity_purchased,s.store_id) end;
  changed:=v574_moved
    or p_customer is distinct from v479_from and p_customer is distinct from s.customer_id;
  if not changed then continue; end if;
  if s.quantity_used>0 then raise exception 'Used therapy sessions must keep their original customer, service and invoice allocation; correct only unused purchases'; end if;
  if exists(select 1 from public.invoice_reopen_sessions where session_id=s.id and applied_at is null) then
   -- 479: a session whose reopening waits (or once its invoice was cancelled
   -- again) keeps its line, quantity and store (refused as before 479); its
   -- customer may change. It is not closed and replaced: it waits as it is,
   -- and belongs to whoever holds the invoice's benefits now (460's rule):
   -- the new customer after a 'transfer', the holder after a 'keep', the new
   -- customer where no such choice is asked (below). It follows at this
   -- correction's end, when the invoice's status is written
   -- (trg_create_therapy_sessions_on_paid). What it shows and what waits for
   -- it must still add up (252's evidence, counting refunds since the
   -- reopening); otherwise refused.
   if v574_moved then
    raise exception 'Settle the pending session reopening before changing its allocation'; end if;
   select coalesce(sum(-e.quantity),0)::int into v479_since from public.invoice_therapy_session_events e
    where e.session_id=s.id and e.event_kind='refund'
      and e.created_at>(select i.reopened_at from public.invoices i where i.id=p_invoice_id);
   if (select coalesce(sum(q.quantity),0) from public.invoice_reopen_sessions q where q.session_id=s.id and q.applied_at is null)
      +v479_since<>s.quantity_refunded+s.quantity_cancelled then
    raise exception 'Therapy session reopening changed; reload its original evidence'; end if;
   v479_follow:=v479_follow||s.id;
   continue;
  end if;
  -- 479: sessions a customer change left with their holder ('keep') while
  -- their reopening waited are not the invoice's customer's: changing their
  -- line, quantity or store, or the invoice's customer to someone else,
  -- would give them to the invoice's customer. Refused, changing nothing
  -- (for the Owner); removing their line closes them, as before.
  if s.customer_id is distinct from v479_from and x is not null then
   raise exception 'These therapy sessions were left with % when the invoice''s customer was changed, so their line, quantity or store cannot be changed, nor the invoice moved to another customer, from this invoice: set the invoice''s customer back to them first. Nothing was changed.',
     coalesce((select c.full_name from public.customers c where c.id=s.customer_id),'their holder'); end if;
  insert into public.invoice_therapy_session_events(session_id,invoice_id,request_id,event_kind,quantity,before_snapshot,reason,created_by)
   values(s.id,s.invoice_id,p_request,'correction',-(s.quantity_purchased-s.quantity_refunded-s.quantity_cancelled),to_jsonb(s),coalesce(p_reason,'Invoice correction'),auth.uid());
  update public.customer_therapy_sessions set is_current=false,status='cancelled',quantity_cancelled=quantity_purchased-quantity_refunded where id=s.id;
  -- 574: the correction leaves this promotion line as it is and changes only the customer or the store: what the line held goes on
  -- for them as it was (what was refunded or cancelled stays so), as a therapy package goes along; the promotion is not read again.
  if it.line_kind='promotion' and it.id<>all(v574_lines) then
   insert into public.customer_therapy_sessions(customer_id,service_id,store_id,invoice_id,invoice_item_id,service_name_snapshot,
     service_minutes_snapshot,unit_price_snapshot,quantity_purchased,quantity_refunded,quantity_cancelled,status,paid_value_snapshot,purchased_at,notes)
    values(p_customer,s.service_id,p_store,s.invoice_id,s.invoice_item_id,s.service_name_snapshot,
     s.service_minutes_snapshot,s.unit_price_snapshot,s.quantity_purchased,s.quantity_refunded,s.quantity_cancelled,s.status,s.paid_value_snapshot,s.purchased_at,s.notes);
  end if;
 end loop;
 -- 574: a promotion line the correction changes is settled anew: promotion_line_therapy_settled lets go of it, so the invoice's
 -- settlement gives the treatments its promotion holds then (create_therapy_sessions_for_invoice). Every other line stays settled.
 delete from public.promotion_line_therapy_settled where invoice_item_id=any(v574_lines);
 -- 479: waiting sessions whose customer changed on an invoice that asks no
 -- 'transfer' or 'keep' (it issued no credit or vouchers: correct_invoice's
 -- own test, invoice_transferable_benefits, as it read before this ran)
 -- follow the change, as on a paid invoice. Recorded as move_invoice_
 -- benefits_to_customer records a change that takes the invoice's benefits
 -- along ('invoice_benefits_followed_reassignment', to_customer), which is
 -- what 460's rule reads.
 if cardinality(v479_follow)>0 and not exists(select 1 from public.invoice_transferable_benefits(p_invoice_id)) then
  perform public.write_audit_ex('invoices',p_invoice_id,'invoice_benefits_followed_reassignment',null,
    jsonb_build_object('vouchers','[]'::jsonb,'credit_lots','[]'::jsonb,'allowances','[]'::jsonb,
      'therapy_sessions',to_jsonb(v479_follow),'to_customer',p_customer,'reason',p_reason),
    'invoices',p_reason,p_store);
 end if;
end $function$

;

CREATE OR REPLACE FUNCTION public.promotion_original_total(p_promotion_id uuid, p_store_id uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_item record; v_total numeric := 0; v_price numeric; v_grp record;
begin
  perform public.require_active_staff();  -- 406: active staff only
  for v_item in select * from public.promotion_items where promotion_id = p_promotion_id
  loop
    if v_item.item_type = 'product' then
      select selling_price into v_price from public.store_product_prices
        where store_id = p_store_id and product_id = v_item.product_id and is_active = true and deleted_at is null;
      v_total := v_total + coalesce(v_price,0) * v_item.quantity;
    elsif v_item.item_type = 'voucher' then
      select selling_price into v_price from public.vouchers where id = v_item.voucher_id;
      v_total := v_total + coalesce(v_price,0) * v_item.quantity;
    elsif v_item.item_type = 'promotion' then
      v_total := v_total + public.promotion_original_total(v_item.child_promotion_id, p_store_id) * v_item.quantity;
    elsif v_item.item_type = 'therapy' then
      -- Priced per store, like everything else.
      select selling_price into v_price from public.unlimited_therapy_store_prices
        where store_id = p_store_id and package_id = v_item.therapy_package_id
          and coalesce(available_at_store, true) and deleted_at is null;
      v_total := v_total + coalesce(v_price,0) * v_item.quantity;
    elsif v_item.item_type = 'credit_package' then
      select customer_price into v_price from public.credit_packages
        where id = v_item.credit_package_id and deleted_at is null;
      v_total := v_total + coalesce(v_price,0) * v_item.quantity;
    elsif v_item.item_type = 'treatment' and v_item.therapy_service_id is not null then
      -- 574: a therapy service counts its price at the store (its standard price where the store has none of its own)
      v_total := v_total + coalesce(public.therapy_service_price(v_item.therapy_service_id, p_store_id), 0) * v_item.quantity;
    end if;  -- a typed treatment contributes 0
  end loop;
  -- 424: each choice group counts at its base option (the cheapest, or the
  -- dearest for a products group set that way: the till's top-up reads the
  -- setting for products only), choose_qty times, priced like the fixed
  -- items. Options with no price here are left out.
  for v_grp in select * from public.promotion_choice_groups where promotion_id = p_promotion_id
  loop
    select case when v_grp.item_kind = 'product' and coalesce(v_grp.base_mode, 'cheapest') = 'highest'
                then max(x.price) else min(x.price) end
      into v_price
      from (select case
              when o.product_id is not null then
                (select sp.selling_price from public.store_product_prices sp
                  where sp.store_id = p_store_id and sp.product_id = o.product_id
                    and sp.is_active = true and sp.deleted_at is null)
              when o.voucher_id is not null then
                (select v.selling_price from public.vouchers v where v.id = o.voucher_id)
              when o.therapy_package_id is not null then
                (select tp.selling_price from public.unlimited_therapy_store_prices tp
                  where tp.store_id = p_store_id and tp.package_id = o.therapy_package_id
                    and coalesce(tp.available_at_store, true) and tp.deleted_at is null)
              when o.credit_package_id is not null then
                (select cp.customer_price from public.credit_packages cp
                  where cp.id = o.credit_package_id and cp.deleted_at is null)
              when o.child_promotion_id is not null then
                public.promotion_original_total(o.child_promotion_id, p_store_id)
            end as price
            from public.promotion_choice_options o where o.group_id = v_grp.id) x
     where x.price is not null;
    v_total := v_total + coalesce(v_price, 0) * coalesce(v_grp.choose_qty, 0);
  end loop;
  return v_total;
end $function$

;

CREATE OR REPLACE FUNCTION public.promotion_non_product_value(p_promotion_id uuid, p_store_id uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
-- 424: what one bundle holds besides products, at today's prices at a store:
-- its vouchers, therapy and credit packages, priced as promotion_original_total
-- prices them, and the same parts of each bundle inside it. Its products are
-- left out: they are the bundle line's products (bundle_line_components).
-- exchange_credit_value uses it to split what a bundle line was paid by the
-- value of everything the line gave. Internal.
declare v_item record; v_total numeric := 0; v_price numeric;
begin
  for v_item in select * from public.promotion_items where promotion_id = p_promotion_id
  loop
    v_price := null;
    if v_item.item_type = 'voucher' then
      select selling_price into v_price from public.vouchers where id = v_item.voucher_id;
    elsif v_item.item_type = 'promotion' then
      v_price := public.promotion_non_product_value(v_item.child_promotion_id, p_store_id);
    elsif v_item.item_type = 'therapy' then
      select selling_price into v_price from public.unlimited_therapy_store_prices
        where store_id = p_store_id and package_id = v_item.therapy_package_id
          and coalesce(available_at_store, true) and deleted_at is null;
    elsif v_item.item_type = 'credit_package' then
      select customer_price into v_price from public.credit_packages
        where id = v_item.credit_package_id and deleted_at is null;
    elsif v_item.item_type = 'treatment' and v_item.therapy_service_id is not null then
      -- 574: a therapy service, at its price at the store
      v_price := public.therapy_service_price(v_item.therapy_service_id, p_store_id);
    end if;  -- products are the line's products; a typed treatment counts 0
    v_total := v_total + coalesce(v_price, 0) * v_item.quantity;
  end loop;
  return v_total;
end $function$

;

CREATE OR REPLACE FUNCTION public.promotion_commission_items(p_promotion_id uuid, p_store_id uuid, p_multiplier integer DEFAULT 1)
 RETURNS TABLE(ptype text, original_value numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_item record; v_price numeric;
begin
  for v_item in select * from public.promotion_items where promotion_id = p_promotion_id
  loop
    if v_item.item_type = 'product' then
      select selling_price into v_price from public.store_product_prices
        where store_id = p_store_id and product_id = v_item.product_id and is_active = true and deleted_at is null;
      ptype := coalesce((select product_type::text from public.products where id = v_item.product_id), 'own');
      original_value := coalesce(v_price,0) * v_item.quantity * p_multiplier; return next;
    elsif v_item.item_type = 'voucher' then
      select selling_price into v_price from public.vouchers where id = v_item.voucher_id;
      ptype := 'own';  -- vouchers commission like own products
      original_value := coalesce(v_price,0) * v_item.quantity * p_multiplier; return next;
    elsif v_item.item_type = 'treatment' then
      ptype := 'own';  -- treatments commission like own products; a typed one is worth 0 (no catalogue price)
      original_value := case when v_item.therapy_service_id is null then 0  -- 574: a therapy service, its price at the store
                             else coalesce(public.therapy_service_price(v_item.therapy_service_id, p_store_id), 0) * v_item.quantity * p_multiplier end;
      return next;
    elsif v_item.item_type = 'promotion' then
      return query select * from public.promotion_commission_items(v_item.child_promotion_id, p_store_id, v_item.quantity * p_multiplier);
    end if;
  end loop;
end; $function$

;

CREATE OR REPLACE FUNCTION public.promotion_commission_items(p_promotion_id uuid, p_store_id uuid, p_multiplier integer, p_mode text)
 RETURNS TABLE(ptype text, original_value numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_item record; v_price numeric;
begin
  for v_item in select * from public.promotion_items where promotion_id = p_promotion_id
  loop
    if v_item.item_type = 'product' then
      select selling_price
        into v_price
        from public.store_product_prices
        where store_id = p_store_id and product_id = v_item.product_id
          and is_active = true and deleted_at is null;
      ptype := coalesce((select product_type::text from public.products where id = v_item.product_id), 'own');
      original_value := coalesce(v_price,0) * v_item.quantity * p_multiplier; return next;
    elsif v_item.item_type = 'voucher' then
      select coalesce(vsp.selling_price, v.selling_price)
        into v_price
        from public.vouchers v
        left join public.voucher_store_prices vsp
          on vsp.voucher_id = v.id and vsp.store_id = p_store_id and vsp.deleted_at is null
        where v.id = v_item.voucher_id;
      ptype := 'own';
      original_value := coalesce(v_price,0) * v_item.quantity * p_multiplier; return next;
    elsif v_item.item_type = 'treatment' then
      ptype := 'own';  -- 574: a therapy service at its price at the store; a typed treatment 0
      original_value := case when v_item.therapy_service_id is null then 0
                             else coalesce(public.therapy_service_price(v_item.therapy_service_id, p_store_id), 0) * v_item.quantity * p_multiplier end;
      return next;
    elsif v_item.item_type = 'promotion' then
      return query select * from public.promotion_commission_items(v_item.child_promotion_id, p_store_id, v_item.quantity * p_multiplier, p_mode);
    end if;
  end loop;
end; $function$

;

CREATE OR REPLACE FUNCTION public.invoice_refund_options(p_invoice_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare result jsonb; begin
  perform public.inventory_manager_guard('stock');  -- 540 (security audit of 17 Nov 2026, M13; the user, 25 Nov 2026: "Stock only")
 result:=public.invoice_refund_options_before_sessions(p_invoice_id);
 return result||jsonb_build_object(
  -- 496 (the user, 6 Nov 2026): the units released for this invoice's special sales are
  -- offered as stock to take back, as a product's deduction is (the same fields, and
  -- the sale, its line and the shelf it left, a warehouse or a store).
  'stock',coalesce(result->'stock','[]'::jsonb)||coalesce((select jsonb_agg(jsonb_build_object(
      'movement_id',r.movement_id,'product_id',r.product_id,'product_name',r.product_name,'store_id',r.store_id,
      'quantity',r.quantity,'resolved_quantity',r.resolved_quantity,'special_sale_id',r.special_sale_id,'sale_no',r.sale_no,
      'invoice_item_id',r.invoice_item_id,'location_type',r.location_type,'location_id',r.location_id,
      'location_name',r.location_name) order by r.sale_no)
    from public.special_release_rows(p_invoice_id) r),'[]'::jsonb),
  'therapy_sessions',(select coalesce(jsonb_agg(jsonb_build_object(
  'invoice_item_id',s.invoice_item_id,'session_id',s.id,'service_id',s.service_id,'name',s.service_name_snapshot,'used',s.quantity_used,
  'unused',s.quantity_purchased-s.quantity_used-s.quantity_refunded,'paid_value',s.paid_value_snapshot,
  'max_refund',round(s.paid_value_snapshot*(s.quantity_purchased-s.quantity_used)/s.quantity_purchased,2)-round(s.paid_value_snapshot*s.quantity_refunded/s.quantity_purchased,2))),'[]')
  from public.customer_therapy_sessions s where s.invoice_id=p_invoice_id and s.is_current));
end $function$

;

-- 7. Two functions changed in place, part by part (each part must be in its function exactly once).
do $parts574$
declare
  c_part constant text[] := array[
    -- refund_invoice_recorded: a refund of the whole rest of a promotion line closes the line's unused treatments
    'refund_invoice_recorded(uuid,jsonb,jsonb,jsonb,text,uuid)',
$p$ q446 public.invoice_reopen_vouchers%rowtype; v446_left int; v446_n int;
$p$,
$p$ q446 public.invoice_reopen_vouchers%rowtype; v446_left int; v446_n int;
 v574 public.customer_therapy_sessions%rowtype;
$p$,
    'refund_invoice_recorded(uuid,jsonb,jsonb,jsonb,text,uuid)',
$p$   -- 363: a promotion (or bundle) line refunded in full closes the therapy it
$p$,
$p$   -- 574: the treatments a promotion line gave (its therapy services) go with a refund of the whole rest of the line, as a
   -- therapy package inside a promotion does (363, below); a part refund leaves them; while a reopening waits it is refused,
   -- as for a service sold on its own line. Where one of them is used the refund of the whole rest is refused (a package asks
   -- for an override instead); a part refund is still possible.
   if it.id is not null and it.line_kind::text='promotion'
      and not coalesce((x->>'overpayment')::boolean,false)
      and v_amount>=greatest(v_line_paid-v_refunded,0)
      and exists(select 1 from public.customer_therapy_sessions s where s.invoice_item_id=it.id and s.is_current
                  and s.quantity_purchased-s.quantity_refunded-s.quantity_cancelled>0) then
     for v574 in select s.* from public.customer_therapy_sessions s where s.invoice_item_id=it.id and s.is_current order by s.id for update loop
       if v574.quantity_used>0 then
         raise exception 'Treatments of % have been used, so the whole rest of this line cannot be refunded. A part refund is still possible.',
           coalesce(nullif(btrim(it.item_name_snapshot),''),(select pr574.name from public.promotions pr574 where pr574.id=it.promotion_id),'this promotion'); end if;
       if exists(select 1 from public.invoice_reopen_sessions w where w.session_id=v574.id and w.applied_at is null) then
         raise exception 'Settle the reopened invoice before changing its queued sessions'; end if;
       continue when v574.quantity_purchased-v574.quantity_used-v574.quantity_refunded-v574.quantity_cancelled<=0;
       insert into public.invoice_therapy_session_events(session_id,invoice_id,request_id,event_kind,quantity,before_snapshot,reason,created_by)
        values(v574.id,i.id,p_request_id,'refund',-(v574.quantity_purchased-v574.quantity_used-v574.quantity_refunded-v574.quantity_cancelled),
               to_jsonb(v574),p_reason,auth.uid());
       update public.customer_therapy_sessions set quantity_refunded=quantity_purchased-quantity_used-quantity_cancelled,status='refunded'
        where id=v574.id;
     end loop;
   end if;
   -- 363: a promotion (or bundle) line refunded in full closes the therapy it
$p$,
    -- invoice_display_names: the service staff in the order of their shown names
    'invoice_display_names(uuid)',
$p$                 'work_phone', pf.work_phone))
$p$,
$p$                 'work_phone', pf.work_phone)
                 order by coalesce(nullif(btrim(pf.full_name), ''), 'Former staff member'), ss.staff_id)
$p$];
  v_def text; f regprocedure;
begin
  for i in 1 .. cardinality(c_part) by 3 loop
    f := to_regprocedure('public.' || c_part[i]);
    v_def := pg_get_functiondef(f);
    if (length(v_def) - length(replace(v_def, c_part[i+1], ''))) / length(c_part[i+1]) <> 1 then
      raise exception '574: part % is not in public.% exactly once. Nothing was changed.', (i + 2) / 3, c_part[i]; end if;
    execute replace(v_def, c_part[i+1], c_part[i+2]);
  end loop;
end $parts574$;

-- 8. Every function as tested, with its rights.
do $after574$
declare
  c_after constant text[] := array[  -- function, rights, md5 of pg_get_functiondef
    'add_promotion_item(uuid,promotion_item_type,uuid,uuid,uuid,text,integer,text,uuid,uuid,uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres', '0300d65ff945af86e8be1c92dc57d6f1',
    'promotion_line_therapy_services(uuid)', 'postgres=X/postgres,service_role=X/postgres', '2fe9cd0054fc6c33e418a53def7a3638',
    'create_therapy_sessions_for_invoice(uuid)', 'postgres=X/postgres,service_role=X/postgres', '38139a62a5c614d20060260c1bd849e7',
    'correct_invoice_therapy_sessions(uuid,jsonb,uuid,uuid,text,uuid)', 'postgres=X/postgres,service_role=X/postgres', '0e6d4d52653cbcfeaa85e3a541c56bb7',
    'promotion_original_total(uuid,uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres', 'e6ac0ea14a5fa7eeaabbf6556718c0f2',
    'promotion_non_product_value(uuid,uuid)', 'postgres=X/postgres,service_role=X/postgres', '24552436c518468954b98642466cf5db',
    'promotion_commission_items(uuid,uuid,integer)', 'postgres=X/postgres,service_role=X/postgres', '1caf96c1f934aa5b03456295b7ec0580',
    'promotion_commission_items(uuid,uuid,integer,text)', 'postgres=X/postgres,service_role=X/postgres', '59377057f0caacef2da3697b81f98277',
    'invoice_refund_options(uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres', '36fd9984beac86866466b0bd7625c488',
    'refund_invoice_recorded(uuid,jsonb,jsonb,jsonb,text,uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres', '5ef363809820bac4880861aa1ab6c19b',
    'invoice_display_names(uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres', '5f2cd913db5bdc1765541c3daf57ee4e'];
  f regprocedure; v_acl text;
begin
  if to_regprocedure('public.add_promotion_item(uuid,promotion_item_type,uuid,uuid,uuid,text,integer,text,uuid,uuid)') is not null
     or (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'add_promotion_item') <> 1 then
    raise exception '574: add_promotion_item is not one function with the new argument. Nothing was changed.'; end if;
  for j in 1 .. cardinality(c_after) by 3 loop
    f := to_regprocedure('public.' || c_after[j]);
    select string_agg(x::text, ',' order by x::text collate "C") into v_acl from pg_proc p, unnest(p.proacl) x where p.oid = f;
    if f is null or md5(pg_get_functiondef(f)) <> c_after[j+2] or v_acl is distinct from c_after[j+1] then
      raise exception '574: public.% is not as tested (md5 %, rights %). Nothing was changed.', c_after[j],
        coalesce(md5(pg_get_functiondef(f)), 'missing'), v_acl; end if;
  end loop;
end $after574$;

notify pgrst, 'reload schema';
