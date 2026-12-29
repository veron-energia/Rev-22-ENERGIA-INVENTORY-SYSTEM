-- Undoes supabase/574_therapy_services_in_promotions.sql: the ten functions are as before 574 (571 and 572 in), the column, the
-- table, the helper and the new index go, and the index of one current treatment per invoice line comes back.
-- It refuses, changing nothing, while 574 has been used, as the functions of before would mishandle what it made:
--   * a promotion holds a therapy service: those before would sell it as a typed treatment again, worth 0, and give nothing;
--   * an invoice line has more than one current treatment: the index of before cannot come back;
--   * a treatment came from a promotion line (one service): Correct Invoice of before would close it at every save.
-- Take the services out of the promotions first; the second and third stay as long as the treatments are on record, so then 574 stays.
-- In ONE transaction (begin; this file; commit;). It waits at most 5 seconds for others' saves, then refuses: run it again later.
-- The 574 line in supabase_migrations.schema_migrations is not this file's (the production file does both).
set local lock_timeout = '5s';
do $undo574$
declare
  c_after constant text[] := array[  -- function, md5 with 574 in
    'add_promotion_item(uuid,promotion_item_type,uuid,uuid,uuid,text,integer,text,uuid,uuid,uuid)', '0300d65ff945af86e8be1c92dc57d6f1',
    'promotion_line_therapy_services(uuid)', '2fe9cd0054fc6c33e418a53def7a3638',
    'create_therapy_sessions_for_invoice(uuid)', '38139a62a5c614d20060260c1bd849e7',
    'correct_invoice_therapy_sessions(uuid,jsonb,uuid,uuid,text,uuid)', '0e6d4d52653cbcfeaa85e3a541c56bb7',
    'promotion_original_total(uuid,uuid)', 'e6ac0ea14a5fa7eeaabbf6556718c0f2',
    'promotion_non_product_value(uuid,uuid)', '24552436c518468954b98642466cf5db',
    'promotion_commission_items(uuid,uuid,integer)', '1caf96c1f934aa5b03456295b7ec0580',
    'promotion_commission_items(uuid,uuid,integer,text)', '59377057f0caacef2da3697b81f98277',
    'invoice_refund_options(uuid)', '36fd9984beac86866466b0bd7625c488',
    'refund_invoice_recorded(uuid,jsonb,jsonb,jsonb,text,uuid)', '5ef363809820bac4880861aa1ab6c19b',
    'invoice_display_names(uuid)', '5f2cd913db5bdc1765541c3daf57ee4e'];
  f regprocedure; v_n bigint; v_which text;
begin
  if current_setting('lock_timeout') <> '5s' then
    raise exception 'undo-574: run it in one transaction (begin; this file; commit;). Nothing was changed.'; end if;
  if to_regclass('public.promotion_line_therapy_settled') is null then raise exception 'undo-574: 574 is not in. Nothing was changed.'; end if;
  for j in 1 .. cardinality(c_after) by 2 loop
    f := to_regprocedure('public.' || c_after[j]);
    if f is null or md5(pg_get_functiondef(f)) <> c_after[j+1] then
      raise exception 'undo-574: public.% is not 574''s any more. Nothing was changed.', c_after[j]; end if;
  end loop;
  lock table public.promotion_items, public.customer_therapy_sessions in share row exclusive mode;
  select count(*), string_agg(distinct p.name, ', ') into v_n, v_which from public.promotion_items i join public.promotions p on p.id = i.promotion_id
   where i.therapy_service_id is not null;
  if v_n > 0 then
    raise exception 'undo-574: % promotion item(s) are therapy services (%). Take them out of the promotions first. Nothing was changed.', v_n, v_which; end if;
  select count(*) into v_n from (select 1 from public.customer_therapy_sessions where is_current and invoice_item_id is not null
                                  group by invoice_item_id having count(*) > 1) x;
  if v_n > 0 then
    raise exception 'undo-574: % invoice line(s) hold more than one current treatment, which the functions of before cannot keep. 574 stays. Nothing was changed.', v_n; end if;
  select count(*) into v_n from public.customer_therapy_sessions s join public.invoice_items ii on ii.id = s.invoice_item_id
   where s.is_current and ii.line_kind = 'promotion';
  if v_n > 0 then
    raise exception 'undo-574: % current treatment(s) came from promotion lines; Correct Invoice of before would close them. 574 stays. Nothing was changed.', v_n; end if;
end $undo574$;

drop function public.add_promotion_item(uuid,promotion_item_type,uuid,uuid,uuid,text,integer,text,uuid,uuid,uuid);
CREATE OR REPLACE FUNCTION public.add_promotion_item(p_promotion_id uuid, p_item_type promotion_item_type, p_product_id uuid DEFAULT NULL::uuid, p_voucher_id uuid DEFAULT NULL::uuid, p_child_promotion_id uuid DEFAULT NULL::uuid, p_treatment_name text DEFAULT NULL::text, p_quantity integer DEFAULT 1, p_notes text DEFAULT NULL::text, p_therapy_package_id uuid DEFAULT NULL::uuid, p_credit_package_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_id uuid;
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
  if p_item_type = 'treatment' and coalesce(trim(p_treatment_name),'') = '' then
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
    treatment_name, quantity, notes, therapy_package_id, credit_package_id)
  values (p_promotion_id, p_item_type, p_product_id, p_voucher_id, p_child_promotion_id,
    nullif(trim(coalesce(p_treatment_name,'')),''), p_quantity, p_notes,
    p_therapy_package_id, p_credit_package_id)
  returning id into v_id;

  perform public.write_audit_ex('promotion_items', v_id, 'promotion_item_added', null,
    jsonb_build_object('promotion', p_promotion_id, 'type', p_item_type, 'quantity', p_quantity),
    'catalogue', null, null);
  return v_id;
end $function$;
revoke all on function public.add_promotion_item(uuid,promotion_item_type,uuid,uuid,uuid,text,integer,text,uuid,uuid) from public, anon;
grant execute on function public.add_promotion_item(uuid,promotion_item_type,uuid,uuid,uuid,text,integer,text,uuid,uuid) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.create_therapy_sessions_for_invoice(p_invoice_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare inv public.invoices%rowtype; it record; count_created integer:=0;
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
 return count_created;
end $function$;

CREATE OR REPLACE FUNCTION public.correct_invoice_therapy_sessions(p_invoice_id uuid, p_items jsonb, p_customer uuid, p_store uuid, p_reason text, p_request uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare s public.customer_therapy_sessions%rowtype; x jsonb; changed boolean; it public.invoice_items%rowtype;
 v479_from uuid; v479_since integer; v479_follow uuid[]:='{}';
begin
 -- 479 (the Owner, 27 Oct 2026, answer F: "allow ... customer change while
 -- reopened therapy sessions wait (sessions ... follow the new customer)"):
 -- the invoice's customer before this correction (correct_invoice saves the
 -- new one after this runs).
 select i.customer_id into v479_from from public.invoices i where i.id=p_invoice_id;
 for s in select * from public.customer_therapy_sessions where invoice_id=p_invoice_id and is_current order by id for update loop
  select value into x from jsonb_array_elements(p_items) where value->>'invoice_item_id'=s.invoice_item_id::text;
  select * into it from public.invoice_items where id=s.invoice_item_id;
  -- 479: the session's customer changes when the correction changes the
  -- invoice's customer to someone other than the session's holder (before
  -- 479, when it is not the session's holder: the invoice's customer was
  -- always the holder then, so it is the same test), so sessions a customer
  -- change left with their holder ('keep', below) are not taken by a later
  -- correction that keeps the invoice's customer, or sets it back to them.
  changed:=x is null or (nullif(x->>'therapy_service_id','')::uuid,(x->>'quantity')::integer,p_store)
    is distinct from (s.service_id,s.quantity_purchased,s.store_id)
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
   if x is null or (nullif(x->>'therapy_service_id','')::uuid,(x->>'quantity')::integer,p_store)
        is distinct from (s.service_id,s.quantity_purchased,s.store_id) then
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
 end loop;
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
end $function$;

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
    end if;  -- treatment contributes 0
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
end $function$;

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
    end if;  -- products are the line's products; treatment counts 0
    v_total := v_total + coalesce(v_price, 0) * v_item.quantity;
  end loop;
  return v_total;
end $function$;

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
      ptype := 'own';  -- treatments commission like own products; value 0 (no catalogue price)
      original_value := 0; return next;
    elsif v_item.item_type = 'promotion' then
      return query select * from public.promotion_commission_items(v_item.child_promotion_id, p_store_id, v_item.quantity * p_multiplier);
    end if;
  end loop;
end; $function$;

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
      ptype := 'own'; original_value := 0; return next;
    elsif v_item.item_type = 'promotion' then
      return query select * from public.promotion_commission_items(v_item.child_promotion_id, p_store_id, v_item.quantity * p_multiplier, p_mode);
    end if;
  end loop;
end; $function$;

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
  'invoice_item_id',s.invoice_item_id,'name',s.service_name_snapshot,'used',s.quantity_used,
  'unused',s.quantity_purchased-s.quantity_used-s.quantity_refunded,'paid_value',s.paid_value_snapshot,
  'max_refund',round(s.paid_value_snapshot*(s.quantity_purchased-s.quantity_used)/s.quantity_purchased,2)-round(s.paid_value_snapshot*s.quantity_refunded/s.quantity_purchased,2))),'[]')
  from public.customer_therapy_sessions s where s.invoice_id=p_invoice_id and s.is_current));
end $function$;

CREATE OR REPLACE FUNCTION public.refund_invoice_recorded(p_invoice_id uuid, p_lines jsonb, p_sources jsonb, p_stock jsonb, p_reason text, p_request_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare i public.invoices%rowtype; it public.invoice_items%rowtype; p public.invoice_payments%rowtype;
 m public.payment_methods%rowtype; b public.invoice_benefit_values%rowtype; l public.customer_credit_lots%rowtype;
 x jsonb; z jsonb; v_amount numeric; v_total numeric:=0; v_source_total numeric:=0; v_remaining numeric;
 v_line_paid numeric; v_refunded numeric; v_grant numeric; v_revoke numeric; a record; v_left numeric; v_take numeric;
 sm public.stock_movements%rowtype; sq int; dq int; nq int; v_resolved int; v_first boolean:=true;
 v_payload jsonb; v_hash text; v_request uuid; v_entry uuid; rv public.customer_reward_vouchers%rowtype; v_units int; v_reserved numeric;
 q446 public.invoice_reopen_vouchers%rowtype; v446_left int; v446_n int;
 qb446 public.invoice_reopen_benefits%rowtype; v446_c numeric; v446_amt numeric; v446_given numeric;
begin
 if not public.is_owner_or_manager() then raise exception 'Only an Owner or Manager can record a refund'; end if;
 if nullif(trim(p_reason),'') is null or p_request_id is null then raise exception 'Refund reason and request ID are required'; end if;
 select * into i from public.invoices where id=p_invoice_id for update;
 if not found or not public.user_has_store_access(i.store_id) then raise exception 'Invoice not accessible'; end if;
 -- 363: every therapy unit on the invoice and its voucher allowance are
 -- locked before any benefit or voucher stock is touched, in the order the
 -- Claim window takes them (unit, allowance, stock), so the two cannot wait
 -- on each other.
 perform 1 from public.purchased_therapy_entitlements
   where invoice_id=i.id and status not in ('cancelled','refunded') order by id for update;
 perform 1 from public.therapy_entitlements te
   where te.id in (select voucher_entitlement_id from public.purchased_therapy_entitlements
                    where invoice_id=i.id and status not in ('cancelled','refunded'))
   order by te.id for update;
 v_payload:=jsonb_build_object('lines',p_lines,'sources',p_sources,'stock',p_stock,'reason',p_reason);
 v_hash:=md5(v_payload::text);
 if exists(select 1 from public.invoice_refunds where invoice_id=i.id and request_id=p_request_id) then
   if not exists(select 1 from public.invoice_refunds where invoice_id=i.id and request_id=p_request_id and outcome->>'hash'=v_hash) then
     raise exception 'This refund request ID was already used for different details'; end if;
   return public.invoice_financial_position(i.id)||jsonb_build_object('success',true,'replayed',true);
 end if;
 if exists(select 1 from public.invoice_refunds where invoice_id=i.id and payment_id is null) then
   raise exception 'Historical refunds need payment-source review before another refund'; end if;
 if jsonb_typeof(p_lines) is distinct from 'array' or jsonb_typeof(p_sources) is distinct from 'array'
   or jsonb_array_length(p_lines)=0 or jsonb_array_length(p_sources)=0 then raise exception 'Allocate the refund to lines and original payment sources'; end if;
 if exists(select j.value->>'invoice_item_id' from jsonb_array_elements(p_lines) j(value) group by 1 having count(*)>1) then raise exception 'Submit each refund line once'; end if;
 for x in select * from jsonb_array_elements(p_lines) loop
   v_amount:=round((x->>'amount')::numeric,2);
   if v_amount is null or v_amount<=0 then raise exception 'Refund amount must be positive'; end if;
   it:=null;
   if nullif(x->>'invoice_item_id','') is null then
     if public.invoice_untracked_voucher(i.id) or exists(select 1 from public.invoice_items where invoice_id=i.id and credit_issued_at is not null) then
       raise exception 'Allocate a correction refund to the original unused purchased benefits; it cannot be cashed out as an unallocated overpayment'; end if;
     -- 409: a cancelled invoice charges nothing any more, so all it still
     -- holds is the refund due (invoice_financial_position); a refunded one,
     -- what it holds above what is still charged. That money going back is
     -- this line. An open invoice is as before: only what was paid above
     -- its total.
     -- But a cancellation keeps what the customer already had (sessions
     -- delivered, therapy started, vouchers redeemed, credit spent: the guided
     -- cancellation leaves them out of its refund due), so on a cancelled
     -- invoice with any of that, not all the money held is owed back, and how
     -- much is has no rule yet: refused.
     -- 417 (the Owner, 9 Oct 2026): the Owner or Manager states how much is
     -- owed back when cancelling (cancel_refund_owed); up to that is recorded
     -- here (the total is checked below). A cancellation with no amount
     -- stated (made before this) is still refused.
     if i.status='cancelled' and i.cancel_refund_owed is null and cardinality(public.cancelled_invoice_used_value(i.id))>0 then
       raise exception 'Part of what % sold has been used (%), and no amount owed back was stated when it was cancelled, so not all the money it still holds is owed back. Nothing was recorded.',
         i.invoice_no, (select string_agg(case c when 'session_used' then 'sessions delivered'
                                         when 'therapy_activated' then 'therapy started or its vouchers collected'
                                         when 'voucher_redeemed' then 'vouchers redeemed' else 'credit spent' end, ', ')
                          from unnest(public.cancelled_invoice_used_value(i.id)) c); end if;
     if v_amount>greatest(public.invoice_net_received(i.id)-case when i.status='cancelled' then 0
          when i.status='refunded' then public.invoice_charge_total(i.id) else i.total_amount end,0) then
       raise exception 'Amount exceeds the correction refund due'; end if;
   else
     select * into it from public.invoice_items where id=(x->>'invoice_item_id')::uuid and invoice_id=i.id for update;
     if not found then raise exception 'Refund line does not belong to this invoice'; end if;
     if public.invoice_untracked_voucher(i.id,it.id) then
      raise exception 'This sold voucher has no source-linked unused/redemption record. Review the original issued units before refunding this line; stock movement alone is insufficient evidence.';
     end if;
     v_line_paid:=coalesce(public.invoice_discounted_line_value(it.id),0);
     select coalesce(sum((e->>'amount')::numeric),0) into v_refunded from public.invoice_refunds r,
       jsonb_array_elements(coalesce(r.outcome->'lines','[]')) e where r.invoice_id=i.id and (i.reopened_at is null or r.created_at>i.reopened_at) and e->>'invoice_item_id'=it.id::text;
     if coalesce((x->>'overpayment')::boolean,false) then
       if it.line_kind not in ('credit_package','premium_bundle') or v_amount>greatest(public.invoice_net_received(i.id)-i.total_amount,0) then
         raise exception 'Allocate correction overpayments to unused purchased benefits within the refund due'; end if;
     elsif v_amount>greatest(v_line_paid-v_refunded,0) then raise exception 'Refund exceeds the remaining discounted line value'; end if;
     if it.line_kind in ('credit_package','premium_bundle') or public.invoice_line_has_issued_vouchers(it.id) then
       if it.line_kind in ('credit_package','premium_bundle') then
         perform public.assert_invoice_credit_source_evidence(i.id,it.id);
       end if;
       if jsonb_typeof(x->'benefits') is distinct from 'array' or jsonb_array_length(x->'benefits')=0 then
         raise exception 'Select the recorded unused benefit allocations for this refund (credit, bundle or issued voucher units)'; end if;
       -- Benefit allocations cover the unused portion. Anything above that is
       -- an authorized exception and must say so in as many words.
       if (select coalesce(sum((q->>'amount')::numeric),0) from jsonb_array_elements(x->'benefits') q)<>v_amount then
         if nullif(x#>>'{override,reason}','') is null
            or coalesce(x->'override'->>'code','') not in ('credit_used','voucher_redeemed','larger_refund')
            or (x->'override'->>'amount') is null then
           raise exception 'Benefit refunds must equal the line refund'; end if;
         if round((x->'override'->>'amount')::numeric,2)<>v_amount then
           raise exception 'The authorized amount must match the refund allocated to this line'; end if;
         if (select coalesce(sum((q->>'amount')::numeric),0) from jsonb_array_elements(x->'benefits') q)>v_amount then
           raise exception 'Benefit reversals cannot exceed the refund for this line'; end if;
         perform public.write_audit_ex('invoice_items',it.id,'authorized_excess',null,
           jsonb_build_object('line_refund',v_amount,'benefit_backed',
             (select coalesce(sum((q->>'amount')::numeric),0) from jsonb_array_elements(x->'benefits') q),
             'excess',v_amount-(select coalesce(sum((q->>'amount')::numeric),0) from jsonb_array_elements(x->'benefits') q),
             'override',x->'override','request_id',p_request_id),
           'refunds',p_reason,i.store_id);
       end if;
       for z in select * from jsonb_array_elements(x->'benefits') loop
         select * into b from public.invoice_benefit_values where id=(z->>'benefit_id')::uuid and invoice_item_id=it.id for update;
         if not found then raise exception 'Recorded benefit allocation not found; historical allocations require review'; end if;
         if b.lot_id is not null then
           select * into l from public.customer_credit_lots where id=b.lot_id for update;
           v_grant:=(z->>'amount')::numeric;
           if v_grant is null or v_grant<=0 or b.paid_value<=0 or v_grant>round(b.paid_value*(l.remaining_amount+b.cancelled_unused_value)/b.granted_value,2) then
             raise exception 'Refund exceeds the unused paid value of this benefit'; end if;
           -- Taking the whole refundable value clears the balance exactly;
           -- deriving it back through a second rounding leaves a crumb.
           if v_grant>=round(b.paid_value*(l.remaining_amount+b.cancelled_unused_value)/b.granted_value,2) then
             v_revoke:=l.remaining_amount+b.cancelled_unused_value;
           else
             v_revoke:=least(l.remaining_amount+b.cancelled_unused_value,round(v_grant*b.granted_value/b.paid_value,2));
           end if;
           v_reserved:=least(b.cancelled_unused_value,v_revoke);
           update public.invoice_benefit_values set cancelled_unused_value=cancelled_unused_value-v_reserved where id=b.id;
           v_revoke:=v_revoke-v_reserved;
           update public.customer_credit_lots set remaining_amount=remaining_amount-v_revoke,updated_at=now() where id=l.id;
           if v_revoke>0 then
           insert into public.customer_credit_ledger(wallet_id,customer_id,entry_type,category,amount,lot_id,source_type,source_record_id,store_id,reason,created_by,approved_by)
            values(l.wallet_id,l.customer_id,'adjust_decrease',l.category,v_revoke,l.id,'invoice_benefit_refund',p_request_id,l.store_id,p_reason,auth.uid(),auth.uid());
           end if;
           -- 446 (the Owner, 22 Oct 2026): the credit a cancellation took back
           -- may be waiting to be reinstated, on a reopened invoice not yet
           -- settled (invoice_reopen_benefits, not applied). What this refund
           -- took off cancelled_unused_value comes off that queue too, the
           -- most recently queued first, as if that part had been reinstated
           -- and then refunded: the queued row gives it now ('reverse', as the
           -- payment that settles the invoice would) and the refund takes it
           -- back ('adjust_decrease', invoice_benefit_refund), so the lot and
           -- the customer's statement end where they were, the payment that
           -- settles the invoice reinstates only the rest
           -- (apply_reopened_invoice_benefits), and a later reopening gives
           -- the refunded part back once, from the refund's own row, as it does
           -- for any refund since the last reopening. A row given in full is
           -- closed as applied, not removed: a reopening queues every credit
           -- row not queued yet, so a removed row would come back whole, on top
           -- of the refund's row. Each change is in the invoice's Audit Log.
           v446_c:=v_reserved; v446_given:=0;
           for qb446 in select q.* from public.invoice_reopen_benefits q
                          join public.customer_credit_ledger e on e.id=q.source_ledger_id
                         where q.invoice_id=i.id and q.applied_at is null and e.lot_id=l.id
                         order by q.created_at desc,q.id desc for update of q loop
             exit when v446_c<=0;
             v446_amt:=least(qb446.amount,v446_c);
             if v446_amt=qb446.amount then
               update public.invoice_reopen_benefits set applied_at=now() where id=qb446.id;
             else
               update public.invoice_reopen_benefits set amount=amount-v446_amt where id=qb446.id;
             end if;
             insert into public.customer_credit_ledger(wallet_id,customer_id,entry_type,category,amount,lot_id,source_type,source_record_id,store_id,reason,reverses_entry_id,created_by,approved_by)
              values(l.wallet_id,l.customer_id,'reverse',l.category,v446_amt,l.id,'invoice_reopen',qb446.request_id,l.store_id,
                'Reopened invoice: refunded before it was settled',qb446.source_ledger_id,auth.uid(),auth.uid());
             perform public.write_audit_ex('invoices',i.id,'reopen_credit_refunded',to_jsonb(qb446),
               jsonb_build_object('reopen_benefit_id',qb446.id,'benefit_id',b.id,'lot_id',l.id,'refunded_amount',v446_amt,
                 'still_waiting',qb446.amount-v446_amt,'request_id',p_request_id),
               'refunds',p_reason,i.store_id);
             v446_c:=v446_c-v446_amt; v446_given:=v446_given+v446_amt;
           end loop;
           if v446_given>0 then
             insert into public.customer_credit_ledger(wallet_id,customer_id,entry_type,category,amount,lot_id,source_type,source_record_id,store_id,reason,created_by,approved_by)
              values(l.wallet_id,l.customer_id,'adjust_decrease',l.category,v446_given,l.id,'invoice_benefit_refund',p_request_id,l.store_id,p_reason,auth.uid(),auth.uid());
           end if;
         else
           select * into rv from public.customer_reward_vouchers where id=b.reward_voucher_id for update;
           v_grant:=(z->>'amount')::numeric;
           v_remaining:=case when rv.status='held' then rv.quantity else 0 end+b.cancelled_unused_value;
           if v_grant is null or v_grant<=0 or b.paid_value<=0 or v_grant>round(b.paid_value*v_remaining/b.granted_value,2) then
             raise exception 'Refund exceeds the unused paid value of this voucher'; end if;
           v_units:=round(v_grant*b.granted_value/b.paid_value)::int;
           if v_units<=0 or round(v_units*b.paid_value/b.granted_value,2)<>v_grant then
             raise exception 'Voucher refund must cover whole unused units at their allocated paid value'; end if;
           v_reserved:=least(b.cancelled_unused_value,v_units);
           update public.invoice_benefit_values set cancelled_unused_value=cancelled_unused_value-v_reserved where id=b.id;
           -- 446 (the Owner, 22 Oct 2026): the units a cancellation took back
           -- may be waiting to be given again, on a reopened invoice not yet
           -- settled (invoice_reopen_vouchers, not applied). Refunded here, they
           -- come off that queue too, the most recently queued first, so the
           -- payment that settles the invoice gives only the rest
           -- (apply_reopened_invoice_vouchers). A row left with nothing is
           -- removed; each change is in the invoice's Audit Log. Taken off, not
           -- marked as given: 417's cancellation counts a unit given again as
           -- replaced and would give its stock back a second time. A later
           -- reopening counts this refund once, as it counts every refund since
           -- the last reopening (invoice_voucher_reopen_candidates).
           v446_left:=v_reserved::int;
           for q446 in select * from public.invoice_reopen_vouchers
                        where benefit_id=b.id and applied_at is null
                        order by created_at desc,id desc for update loop
             exit when v446_left<=0;
             v446_n:=least(q446.quantity,v446_left);
             if v446_n=q446.quantity then
               delete from public.invoice_reopen_vouchers where id=q446.id;
             else
               update public.invoice_reopen_vouchers set quantity=quantity-v446_n where id=q446.id;
             end if;
             perform public.write_audit_ex('invoices',i.id,'reopen_voucher_refunded',to_jsonb(q446),
               jsonb_build_object('reopen_voucher_id',q446.id,'benefit_id',b.id,'refunded_units',v446_n,
                 'still_waiting',q446.quantity-v446_n,'request_id',p_request_id),
               'refunds',p_reason,i.store_id);
             v446_left:=v446_left-v446_n;
           end loop;
           v_units:=v_units-v_reserved::int;
           if v_units>0 then
             update public.customer_reward_vouchers set status=case when quantity=v_units then 'revoked' else status end,
               quantity=case when quantity=v_units then quantity else quantity-v_units end,
               notes=concat_ws(E'\n',notes,'Refunded '||v_units||' unused unit(s): '||p_reason) where id=rv.id;
             if exists(select 1 from public.vouchers where id=rv.voucher_id and qty_type='limited') then
               update public.voucher_store_stock set current_qty=current_qty+v_units where store_id=rv.store_id and voucher_id=rv.voucher_id;
             end if;
             perform public.write_audit_ex('customer_reward_vouchers',rv.id,'unused_voucher_refund',to_jsonb(rv),
               jsonb_build_object('revoked_units',v_units,'request_id',p_request_id),'refunds',p_reason,rv.store_id);
           end if;
         end if;
       end loop;
     elsif it.therapy_service_id is not null then
       perform public.refund_invoice_therapy_sessions(it.id,v_amount,p_reason,p_request_id);
     elsif it.line_kind='therapy' then
       -- 359: used = therapy started or ended, or vouchers already collected.
       if exists(select 1 from public.purchased_therapy_entitlements where invoice_item_id=it.id and public.therapy_unit_consumed(id)) then
         -- Activated. Only an explicitly authorized termination may proceed.
         if nullif(x#>>'{override,reason}','') is null or coalesce(x->'override'->>'code','')<>'therapy_activated' then
           raise exception 'Consumed or activated therapy cannot be refunded'; end if;
         if (x->'override'->>'amount') is null then
           raise exception 'No unused-period valuation exists for an activated entitlement. An Owner or Manager must state the refund amount with a reason.'; end if;
         if round((x->'override'->>'amount')::numeric,2)<>v_amount then
           raise exception 'The authorized termination amount must match the refund allocated to this line'; end if;
         for a in select * from public.purchased_therapy_entitlements
                   where invoice_item_id=it.id and public.therapy_unit_consumed(id) for update loop
           update public.purchased_therapy_entitlements set status='refunded',updated_by=auth.uid(),updated_at=now() where id=a.id;
           update public.commissions set status='reversed',reversal_reason='Therapy terminated on authorized override: '||p_reason
            where invoice_item_id=it.id and status='earned';
           perform public.write_audit_ex('purchased_therapy_entitlements',a.id,'authorized_termination',
             jsonb_build_object('status',a.status,'activation_date',a.activation_date,'expiry_date',a.expiry_date),
             jsonb_build_object('status','refunded','override',x->'override','request_id',p_request_id,'amount',v_amount),
             'refunds',p_reason,i.store_id);
         end loop;
       else
         if v_amount<>greatest(v_line_paid-v_refunded,0) then raise exception 'Refund the whole unused therapy entitlement'; end if;
         update public.purchased_therapy_entitlements set status='refunded',updated_at=now() where invoice_item_id=it.id and status in ('pending_activation','scheduled');
       end if;
     end if;
   end if;
   -- 363: a promotion (or bundle) line refunded in full closes the therapy it
   -- granted; used units only on the 'therapy_activated' override, for the
   -- amount refunded on this line. A part refund by amount leaves it. The
   -- guided flow has already closed exactly what its reviewed plan listed.
   if it.id is not null and it.line_kind::text<>'therapy'
      and coalesce(current_setting('invoice.therapy_reviewed',true),'') is distinct from p_request_id::text
      and not coalesce((x->>'overpayment')::boolean,false)
      and v_amount>=greatest(v_line_paid-v_refunded,0)
      and exists(select 1 from public.purchased_therapy_entitlements
                  where invoice_item_id=it.id and status not in ('cancelled','refunded')) then
     if coalesce(x->'override'->>'code','')='therapy_activated'
        and (x->'override'->>'amount') is not null
        and round((x->'override'->>'amount')::numeric,2)<>v_amount
        and exists(select 1 from public.purchased_therapy_entitlements
                    where invoice_item_id=it.id and status not in ('cancelled','refunded') and public.therapy_unit_consumed(id)) then
       raise exception 'The authorized termination amount must match the refund allocated to this line'; end if;
     perform public.close_invoice_therapy_units(i.id,it.id,null,x->'override',v_amount,p_reason,p_request_id,'refund');
   end if;
   if it.id is not null and it.line_kind in ('product','promotion') and jsonb_array_length(coalesce(p_stock,'[]'))=0
    -- 495 (the user, 6 Nov 2026): a service line has no stock outcome to ask for,
    -- even with a real product on the invoice ...
    and not (it.line_kind='product' and public.product_is_service(it.product_id))
    and exists(select 1 from public.stock_movements qs where qs.invoice_id=i.id and qs.movement_type::text='store_sale'
      -- 542 (security audit of 17 Nov 2026, L20): this line's own stock, as the answers below are
      -- held to it; another line's unanswered stock does not hold this line up.
      and public.invoice_line_holds_stock(it.id,qs.product_id)
      -- 495: ... and an old sale of a service holds up no product line's refund.
      and not public.product_is_service(qs.product_id)
      and qs.quantity>coalesce((select sum(d.sellable_quantity+d.damaged_quantity+d.not_returned_quantity) from public.invoice_stock_dispositions d where d.movement_id=qs.id),0)
       +coalesce((select sum(v.quantity) from public.stock_movements v where v.reversed_sale_id=qs.id and v.movement_type::text='invoice_cancel_return'),0)) then
     raise exception 'Record the returned-and-sellable, damaged, or not-returned quantities for this product refund'; end if;
   -- 496 (the user, 6 Nov 2026): a special sale's line is asked what a product's is, for the units
   -- released for it that nobody has settled: back and sellable, damaged, or not returned. A refund
   -- that takes the whole of the line answers for every one of them (once the invoice is refunded
   -- nothing can ask again); a part refund answers for some at least, unless what it refunds is a
   -- waiting unit the staff said "no" to (the customer is not taking it).
   -- 547 (the Owner, 27 Nov 2026, answer 8): not a special, consignment or rental item the customer
   -- has (recorded as collected or delivered, not recorded as returned).
   if it.id is not null and it.line_kind::text in ('special_product','rental') then
     perform public.invoice_special_refund_check(i.id,it.id,v_amount>=greatest(v_line_paid-v_refunded,0),p_lines,p_stock);
   end if;
   if it.id is not null and it.line_kind::text='special_product' then
    declare o496 int; u496 int; e496 boolean; bad496 boolean;
    begin
     select count(*) filter (where r.quantity>r.resolved_quantity),
            count(*) filter (where r.quantity>r.resolved_quantity
                              and not exists(select 1 from jsonb_array_elements(coalesce(p_stock,'[]')) ans where ans->>'movement_id'=r.movement_id::text))
       into o496,u496 from public.special_release_rows(i.id) r where r.invoice_item_id=it.id;
     e496:=exists(select 1 from jsonb_array_elements(coalesce(p_lines,'[]')) pl,
                        jsonb_array_elements(case when jsonb_typeof(pl->'waiting')='array' then pl->'waiting' else '[]'::jsonb end) q
                   where jsonb_typeof(q->'still_taking')='boolean' and not (q->>'still_taking')::boolean
                     and exists(select 1 from public.special_sales ws
                                 where ws.id::text=lower(q->>'doc_id') and ws.invoice_item_id=it.id and ws.status='pending'));
     bad496:=o496>0 and case when v_amount>=greatest(v_line_paid-v_refunded,0) then u496>0
                             else jsonb_array_length(coalesce(p_stock,'[]'))=0 and not e496 end;
     if bad496 then
       raise exception 'Record the returned-and-sellable, damaged, or not-returned quantities for this special sale refund'; end if;
    end;
   end if;
   v_total:=v_total+v_amount;
 end loop;
 if v_total>public.invoice_net_received(i.id) then raise exception 'Refund exceeds net payments still held'; end if;
 -- 417: on a cancelled invoice whose customer had part of it, no more than the
 -- amount stated as owed back; the rest is kept for what was used.
 if i.status='cancelled' and i.cancel_refund_owed is not null and v_total>i.cancel_refund_owed then
   raise exception 'That is more than the S$% still owed back on %. The rest is kept for what the customer used. Nothing was recorded.',
     to_char(i.cancel_refund_owed,'FM999999990.00'), i.invoice_no; end if;
 -- 533 (security audit of 17 Nov 2026, M9; the user, 20 Nov 2026: "Up to S$1,000"): a Manager
 -- records a refund (here, or by approving a request) only while what was already taken back on
 -- the invoice (invoice_taken_back: refunds and lowered payments) and this refund come to at
 -- most S$1,000; above that an Owner records it. A retry with the same request id returned
 -- above and is not counted again; the invoice is locked, so two at once are counted in turn.
 if public.current_user_role() is distinct from 'owner'
    and public.invoice_taken_back(i.id)+v_total>1000 then
   raise exception 'A Manager can take back up to S$1,000 on an invoice, refunds and lowered payments together; an Owner does anything above that.' using errcode='42501'; end if;
 for x in select * from jsonb_array_elements(p_sources) loop
   select * into p from public.invoice_payments where id=(x->>'payment_id')::uuid and invoice_id=i.id for update;
   if not found or p.entry_kind='correction_reversal' or exists(select 1 from public.invoice_payments where corrects_payment_id=p.id and entry_kind='correction_reversal') then
     raise exception 'Choose a current original payment source'; end if;
   select * into m from public.payment_methods where id=p.payment_method_id;
   v_amount:=round((x->>'amount')::numeric,2);
   v_remaining:=public.invoice_payment_remaining(p.id);
   if v_amount is null or v_amount<=0 or v_amount>v_remaining then raise exception 'Refund exceeds the remaining amount for this payment'; end if;
   if coalesce(m.is_wallet_credit,false) then
     v_left:=v_amount;
     for a in select * from public.invoice_line_credit_allocations where payment_id=p.id and amount>reversed_amount order by id for update loop
       exit when v_left<=0;
       v_take:=least(v_left,a.amount-a.reversed_amount);
       select * into l from public.customer_credit_lots where id=a.lot_id for update;
       update public.customer_credit_lots set remaining_amount=remaining_amount+v_take,status='active',updated_at=now() where id=l.id;
       insert into public.customer_credit_ledger(wallet_id,customer_id,entry_type,category,amount,lot_id,source_type,source_record_id,store_id,reason,reverses_entry_id,created_by,approved_by)
         values(l.wallet_id,l.customer_id,'reverse',l.category,v_take,l.id,'invoice_payment_refund',p_request_id,l.store_id,p_reason,a.ledger_entry_id,auth.uid(),auth.uid());
       update public.invoice_line_credit_allocations set reversed_amount=reversed_amount+v_take where id=a.id;
       v_left:=v_left-v_take;
     end loop;
     if v_left>0 then raise exception 'Legacy wallet payment has no exact source allocation; review is required'; end if;
   end if;
   insert into public.invoice_refunds(invoice_id,payment_id,amount,reason,kind,refunded_by,request_id,credit_returned,outcome,created_at)
    values(i.id,p.id,v_amount,p_reason,'allocated',auth.uid(),p_request_id,case when m.is_wallet_credit then v_amount else 0 end,
      jsonb_build_object('hash',v_hash)||case when v_first then jsonb_build_object('lines',p_lines,'stock',p_stock) else '{}'::jsonb end,clock_timestamp());
   v_first:=false; v_source_total:=v_source_total+v_amount;
 end loop;
 if v_source_total<>v_total then raise exception 'Payment-source allocations must equal the refund total'; end if;
 for x in select * from jsonb_array_elements(coalesce(p_stock,'[]')) loop
   -- 496: a unit released for a special sale of this invoice goes back on the shelf it
   -- left, a warehouse or a store, by its own rule (special_sale_returns): only a unit of a
   -- line this refund is for, so a line still billed is never settled by another's answer.
   if exists(select 1 from public.special_release_rows(i.id) r where r.movement_id=(x->>'movement_id')::uuid) then
     if not exists(select 1 from public.special_release_rows(i.id) r
                    where r.movement_id=(x->>'movement_id')::uuid
                      and exists(select 1 from jsonb_array_elements(p_lines) pl where pl->>'invoice_item_id'=r.invoice_item_id::text)) then
       raise exception 'Answer for the units of the lines being refunded: that unit is on a line this refund does not cover'; end if;
     perform public.return_released_special_stock(i.id,(x->>'movement_id')::uuid,
       coalesce((x->>'sellable_quantity')::int,0),coalesce((x->>'damaged_quantity')::int,0),coalesce((x->>'not_returned_quantity')::int,0),
       p_request_id,p_reason,'refunded');
     continue;
   end if;
   select * into sm from public.stock_movements where id=(x->>'movement_id')::uuid and invoice_id=i.id and movement_type::text='store_sale' for update;
   if not found then raise exception 'Stock return must reference an actual invoice deduction'; end if;
   -- 542 (security audit of 17 Nov 2026, L20): an answer is for the stock of a line this refund is
   -- for (its product, its promotion's products, or stock no line holds), never a line still billed.
   if not exists(select 1 from jsonb_array_elements(p_lines) pl
                  where nullif(pl->>'invoice_item_id','') is not null
                    and public.invoice_line_holds_stock((pl->>'invoice_item_id')::uuid,sm.product_id)) then
     raise exception 'Answer for the stock of the lines being refunded: "%" is not on a line this refund covers. Nothing was recorded.',
       (select pr.name from public.products pr where pr.id=sm.product_id); end if;
   sq:=coalesce((x->>'sellable_quantity')::int,0); dq:=coalesce((x->>'damaged_quantity')::int,0); nq:=coalesce((x->>'not_returned_quantity')::int,0);
   select coalesce(sum(sellable_quantity+damaged_quantity+not_returned_quantity),0) into v_resolved from public.invoice_stock_dispositions where movement_id=sm.id;
   v_resolved:=v_resolved+coalesce((select sum(quantity) from public.stock_movements where reversed_sale_id=sm.id and movement_type::text='invoice_cancel_return'),0);
   if sq<0 or dq<0 or nq<0 or sq+dq+nq<=0 or sq+dq+nq>sm.quantity-v_resolved then raise exception 'Stock disposition exceeds the unresolved deduction'; end if;
   if exists(select 1 from public.stock_movements where invoice_id=i.id and product_id=sm.product_id and reversed_sale_id is null and movement_type::text in ('invoice_cancel_return','invoice_refund_return','refund_return'))
      and not exists(select 1 from public.invoice_stock_dispositions where invoice_id=i.id and movement_id=sm.id) then
     raise exception 'Historical stock returns require source review before another return'; end if;
   insert into public.invoice_stock_dispositions(invoice_id,movement_id,request_id,sellable_quantity,damaged_quantity,not_returned_quantity,reason,created_by)
    values(i.id,sm.id,p_request_id,sq,dq,nq,p_reason,auth.uid());
   if sq>0 then
     update public.store_inventory set current_qty=current_qty+sq,updated_at=now() where store_id=sm.from_store_id and product_id=sm.product_id;
     if not found then raise exception 'Original stock location no longer exists'; end if;
     insert into public.stock_movements(product_id,movement_type,to_store_id,invoice_id,quantity,notes,created_by,reversed_sale_id)
      values(sm.product_id,'invoice_refund_return',sm.from_store_id,i.id,sq,'Confirmed sellable return: '||p_reason,auth.uid(),sm.id);
   end if;
 end loop;
 -- 417: what is recorded here comes off the amount still owed back.
 update public.invoices set cancel_refund_owed=case when status='cancelled' and cancel_refund_owed is not null
                                                    then greatest(cancel_refund_owed-v_total,0) else cancel_refund_owed end,
   paid_amount=public.invoice_net_received(i.id),
   status=case when status<>'cancelled' and public.invoice_charge_total(i.id)<=0 then 'refunded'::invoice_status else status end where id=i.id;
 -- 327: only when the refund has closed the invoice out entirely.
 if (select status from public.invoices where id=i.id) in ('refunded','cancelled') then
   perform public.writeoff_released_credit_on_close(i.id, p_reason, 'refund');
   -- 363: unused therapy no line holds (a correction deleted its line) closes
   -- with a fully refunded invoice, as a cancellation closes it, on every path
   -- (the guided flow has usually closed it already, as its plan listed).
   -- Units still on a line follow their line. Locked first, then checked.
   if true then
     perform 1 from public.purchased_therapy_entitlements
       where invoice_id=i.id and invoice_item_id is null and status in ('pending_activation','scheduled')
       order by id for update;
     perform 1 from public.therapy_entitlements te
       where te.id in (select voucher_entitlement_id from public.purchased_therapy_entitlements
                        where invoice_id=i.id and invoice_item_id is null and status in ('pending_activation','scheduled'))
       order by te.id for update;
     for a in select * from public.purchased_therapy_entitlements
               where invoice_id=i.id and invoice_item_id is null and status in ('pending_activation','scheduled')
                 and not public.therapy_unit_consumed(id) loop
       update public.purchased_therapy_entitlements set status='refunded',updated_by=auth.uid(),updated_at=now() where id=a.id;
       perform public.write_audit_ex('purchased_therapy_entitlements',a.id,'closed_with_invoice',
         jsonb_build_object('status',a.status,'invoice_item_id',a.invoice_item_id),
         jsonb_build_object('status','refunded','request_id',p_request_id),'refunds',p_reason,i.store_id);
     end loop;
   end if;
 end if;
 -- 393: its items still waiting for a warehouse follow the refund: all
 -- cancelled when it closes the invoice, otherwise as staff answered.
 -- 547: and a refund that closes the invoice, not while the customer has one.
 if (select v.status from public.invoices v where v.id=i.id) in ('refunded','cancelled') then
   perform public.invoice_special_goods_block(i.id,'refund'); end if;
 perform public.settle_waiting_special_docs_on_refund(i.id,p_lines,p_reason);
 perform public.reconcile_invoice_commissions(i.id,'Refund: '||p_reason);
 perform public.write_audit_ex('invoices',i.id,'allocated_refund',null,v_payload,'refunds',p_reason,i.store_id);
 return public.invoice_financial_position(i.id)||jsonb_build_object('success',true,'refunded_amount',v_total);
end $function$;

CREATE OR REPLACE FUNCTION public.invoice_display_names(p_invoice_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_inv public.invoices%rowtype;
begin
  perform public.inventory_manager_guard('stock');  -- 540 (security audit of 17 Nov 2026, M13; the user, 25 Nov 2026: "Stock only")
  select * into v_inv from public.invoices where id = p_invoice_id;
  if not found then return jsonb_build_object('found', false); end if;
  if not public.user_has_store_access(v_inv.store_id) then raise exception 'Invoice not accessible'; end if;
  return jsonb_build_object(
    'found', true,
    'customer_name', (select coalesce(nullif(btrim(public.join_person_name(c.first_name, c.last_name)), ''),
                                      nullif(btrim(c.full_name), ''))
                        from public.customers c where c.id = v_inv.customer_id),
    'store_name', (select s.name from public.stores s where s.id = v_inv.store_id),
    'created_by_name', (select nullif(btrim(pf.full_name), '') from public.profiles pf where pf.id = v_inv.created_by),
    'service_staff', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id', ss.staff_id,
                 'name', coalesce(nullif(btrim(pf.full_name), ''), 'Former staff member'),
                 'work_phone', pf.work_phone))
          from public.invoice_service_staff ss
          left join public.profiles pf on pf.id = ss.staff_id
         where ss.invoice_id = v_inv.id), '[]'::jsonb),
    'lines', coalesce((
        select jsonb_object_agg(li.id::text,
                 coalesce(nullif(btrim(li.item_name_snapshot), ''), public.invoice_item_catalogue_name(li)))
          from public.invoice_items li where li.invoice_id = v_inv.id), '{}'::jsonb),
    -- Every catalogue id this invoice can print, named whatever its state now.
    'names', coalesce((select jsonb_object_agg(k.id::text, k.nm) from (
        select pr.id, pr.name nm from public.products pr where pr.id in (
          select pi.product_id from public.promotion_items pi
            join public.invoice_items li on li.promotion_id = pi.promotion_id where li.invoice_id = v_inv.id
          union select sel.product_id from public.invoice_promotion_selections sel
            join public.invoice_items li on li.id = sel.invoice_item_id where li.invoice_id = v_inv.id)
        union all
        select vo.id, vo.name from public.vouchers vo where vo.id in (
          select pi.voucher_id from public.promotion_items pi
            join public.invoice_items li on li.promotion_id = pi.promotion_id where li.invoice_id = v_inv.id
          union select sel.voucher_id from public.invoice_promotion_selections sel
            join public.invoice_items li on li.id = sel.invoice_item_id where li.invoice_id = v_inv.id
          union select li.line_voucher_id from public.invoice_items li where li.invoice_id = v_inv.id)
        union all
        select pm.id, pm.name from public.promotions pm where pm.id in (
          select pi.child_promotion_id from public.promotion_items pi
            join public.invoice_items li on li.promotion_id = pi.promotion_id where li.invoice_id = v_inv.id
          union select sel.child_promotion_id from public.invoice_promotion_selections sel
            join public.invoice_items li on li.id = sel.invoice_item_id where li.invoice_id = v_inv.id)
        union all
        select tp.id, tp.name from public.unlimited_therapy_packages tp where tp.id in (
          select pi.therapy_package_id from public.promotion_items pi
            join public.invoice_items li on li.promotion_id = pi.promotion_id where li.invoice_id = v_inv.id
          union select sel.therapy_package_id from public.invoice_promotion_selections sel
            join public.invoice_items li on li.id = sel.invoice_item_id where li.invoice_id = v_inv.id)
        union all
        select cp.id, cp.name from public.credit_packages cp where cp.id in (
          select pi.credit_package_id from public.promotion_items pi
            join public.invoice_items li on li.promotion_id = pi.promotion_id where li.invoice_id = v_inv.id
          union select sel.credit_package_id from public.invoice_promotion_selections sel
            join public.invoice_items li on li.id = sel.invoice_item_id where li.invoice_id = v_inv.id)
        union all
        select mt.id, mt.name from public.payment_methods mt where mt.id in (
          select ip.payment_method_id from public.invoice_payments ip where ip.invoice_id = v_inv.id)
      ) k where nullif(btrim(k.nm), '') is not null), '{}'::jsonb));
end
$function$;

drop function public.promotion_line_therapy_services(uuid);
drop table public.promotion_line_therapy_settled;
drop index public.therapy_session_current_line_service;
create unique index therapy_session_current_line on public.customer_therapy_sessions (invoice_item_id) where is_current;
alter table public.promotion_items drop constraint promotion_items_service_is_treatment;
drop index public.idx_promotion_items_service;
alter table public.promotion_items drop column therapy_service_id;

do $back574$
declare
  c_before constant text[] := array[  -- function, rights, md5 before 574
    'add_promotion_item(uuid,promotion_item_type,uuid,uuid,uuid,text,integer,text,uuid,uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres', '40e0e06bd714ba82477d29061b5e5e2f',
    'create_therapy_sessions_for_invoice(uuid)', 'postgres=X/postgres,service_role=X/postgres', '5c7b78ef771fba2d92fe0ee906249fed',
    'correct_invoice_therapy_sessions(uuid,jsonb,uuid,uuid,text,uuid)', 'postgres=X/postgres,service_role=X/postgres', '269121e3dfa128fb50dab0adf7c0f86a',
    'promotion_original_total(uuid,uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres', '2224e6ed26300f6fab2ee2c1a399c27c',
    'promotion_non_product_value(uuid,uuid)', 'postgres=X/postgres,service_role=X/postgres', '20a180f47de972217e09acc62506fa34',
    'promotion_commission_items(uuid,uuid,integer)', 'postgres=X/postgres,service_role=X/postgres', '18ddb0b047b98efd9b7ce1dede84788e',
    'promotion_commission_items(uuid,uuid,integer,text)', 'postgres=X/postgres,service_role=X/postgres', 'b14c01e44453453c1da6c6043e6da305',
    'invoice_refund_options(uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres', 'cfe04a43b22786da80d903731f1f2cbf',
    'refund_invoice_recorded(uuid,jsonb,jsonb,jsonb,text,uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres', '10926314097ca6bdbeeb766d7c2ca58c',
    'invoice_display_names(uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres', 'ae81821ae6888f8fba4286b2eb8427c6'];
  f regprocedure; v_acl text;
begin
  for j in 1 .. cardinality(c_before) by 3 loop
    f := to_regprocedure('public.' || c_before[j]);
    select string_agg(x::text, ',' order by x::text collate "C") into v_acl from pg_proc p, unnest(p.proacl) x where p.oid = f;
    if f is null or md5(pg_get_functiondef(f)) <> c_before[j+2] or v_acl is distinct from c_before[j+1] then
      raise exception 'undo-574: public.% did not come back as it was. Nothing was changed.', c_before[j]; end if;
  end loop;
  if to_regprocedure('public.add_promotion_item(uuid,promotion_item_type,uuid,uuid,uuid,text,integer,text,uuid,uuid,uuid)') is not null or to_regprocedure('public.promotion_line_therapy_services(uuid)') is not null then
    raise exception 'undo-574: a function of 574 is still there. Nothing was changed.'; end if;
end $back574$;

notify pgrst, 'reload schema';
