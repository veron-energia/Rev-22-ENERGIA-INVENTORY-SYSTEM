-- UNDO of 551 (with the user's go-ahead): "No commission for affiliates" is gone; every own and
-- third-party product earns affiliate commission by its type again on new sales.
--
-- It puts invoice_line_kinds_for, earn_invoice_commission, invoice_affiliate_commission_preview,
-- sync_instalment_commissions, affiliate_rules_info and save_product back exactly as they were before 551 (production after
-- 550), then drops product_affiliate_commission_kind, the check
-- products_no_affiliate_commission_own_or_third_party and the column
-- products.no_affiliate_commission, with every switch in it (it says how many products had it on).
-- Every kept line kind (538), commission row and audit entry stays: a line kept as no_commission
-- while its product was switched keeps earning nothing, as 551's "new sales only" has it.
--
-- It refuses, with nothing changed, unless every function is exactly 551's (md5 and grants), the
-- helper is 551's, the column and the check are as 551 made them, and nothing else (no other
-- function, view, index or constraint) reads the column or calls the helper; a second undo refuses
-- (551 is not in). Run it BEFORE any older UNDO. Afterwards the function fingerprint is the one
-- before 551 (production after 550: 505aef62595aeb61933825792e3a6209/1488, if nothing else changed since). Pages: the
-- Products page shows no switch and no badge without the column (revert the page commit too if
-- wanted). One transaction; waits at most 5 seconds for a lock. The 551 row in
-- supabase_migrations.schema_migrations stays; with the user's OK, remove that one row or record
-- this UNDO beside it.
do $undo$
declare
  c_fp_before constant text := '505aef62595aeb61933825792e3a6209/1488';
  c_sigs constant text[] := array[
    'invoice_line_kinds_for(uuid)',
    'earn_invoice_commission(uuid)',
    'invoice_affiliate_commission_preview(uuid)',
    'sync_instalment_commissions(uuid,text,date,boolean,boolean)',
    'affiliate_rules_info()',
    'save_product(uuid,jsonb,uuid[],uuid[])'];
  c_after constant text[] := array[
    'fe7f8fe772f57f5dfdc663ac8d6ecdf1',
    '99ea111fc93636833322ee840326cfd5',
    'daf392ed72e25ee18489e96c2e6b6581',
    'fe5fd38ab47512c969378222494e10ba',
    '9f8fa4e86886d81617850a40fc502820',
    'c825a8c75679ad3234de21914b04c29f'];
  c_before constant text[] := array[
    'bb51dfc8861272bc615dd0630f2a9acf',
    'a33c20bde1e872e6aba67af5e46c91ec',
    'c511bab4d2c296720a3aa8295fd426a0',
    'e43d7eb905926c6b21afe3cb6a67dfbd',
    '9bb03c7a39d7f75faf8508abeb59b257',
    '8dab5f3fdf9afc3b00bb1bd258af58c2'];
  c_acl constant text[] := array[
    'postgres=X/postgres',
    'postgres=X/postgres,service_role=X/postgres',
    'postgres=X/postgres,service_role=X/postgres',
    'postgres=X/postgres,service_role=X/postgres',
    'anon=X/postgres,authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
    'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres'];
  -- The texts before 551 (production after 550), put back as they were.
  c_before_defs constant text[] := array[
$b1$CREATE OR REPLACE FUNCTION public.invoice_line_kinds_for(p_invoice_id uuid)
 RETURNS TABLE(invoice_item_id uuid, kind text, own_value numeric, third_value numeric, kept boolean)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  -- 538 (security audit of 17 Nov 2026, M12; the user, 25 Nov 2026: "Keep each line's type"):
  -- each invoice line that earns by its kind (all but a credit package, a premium bundle and a late
  -- fee), with the kind it keeps (invoice_line_commission_kinds), else the kind
  -- earn_invoice_commission read before 538: the product's type, from the machine-commission
  -- cut-off (489) a special product's or a rental's machine's type, and for a promotion line its
  -- own and third-party values from its items (promotion_commission_items) and its choices at
  -- the invoice's store. Writes nothing.
  select ii.id,
         coalesce(k.kind,
           case when coalesce(i.created_at >= a.machine_commission_from, false)
                     and ii.line_kind in ('special_product', 'rental')
                then coalesce(mp.product_type::text, 'own')
                else coalesce(p.product_type::text, 'own') end),
         case when k.invoice_item_id is not null then k.own_value
              when ii.line_kind = 'promotion' then pc.own_value + sel.own_value end,
         case when k.invoice_item_id is not null then k.third_value
              when ii.line_kind = 'promotion' then pc.third_value + sel.third_value end,
         k.invoice_item_id is not null
    from public.invoice_items ii
    join public.invoices i on i.id = ii.invoice_id
    join public.app_settings a on a.id = true
    left join public.invoice_line_commission_kinds k on k.invoice_item_id = ii.id
    left join public.products p on p.id = ii.product_id
    left join public.special_products sp on sp.id = ii.special_product_id
    left join public.products mp on mp.id = sp.product_id
    left join lateral (
      select coalesce(sum(case when x.ptype = 'third_party' then 0 else x.original_value end), 0) as own_value,
             coalesce(sum(case when x.ptype = 'third_party' then x.original_value else 0 end), 0) as third_value
        from public.promotion_commission_items(ii.promotion_id, i.store_id, ii.quantity, ii.price_mode) x
       where ii.line_kind = 'promotion' and k.invoice_item_id is null) pc on true
    left join lateral (
      select coalesce(sum(case
               when s.product_id is not null and coalesce(pp.product_type::text, 'own') <> 'third_party'
                 then coalesce(spp.selling_price, 0) * s.quantity
               when s.voucher_id is not null
                 then coalesce(vsp.selling_price, vv.selling_price, 0) * s.quantity
               else 0 end), 0) as own_value,
             coalesce(sum(case
               when s.product_id is not null and coalesce(pp.product_type::text, 'own') = 'third_party'
                 then coalesce(spp.selling_price, 0) * s.quantity
               else 0 end), 0) as third_value
        from public.invoice_promotion_selections s
        left join public.products pp on pp.id = s.product_id
        left join public.store_product_prices spp on spp.store_id = i.store_id and spp.product_id = s.product_id
          and spp.is_active = true and spp.deleted_at is null
        left join public.vouchers vv on vv.id = s.voucher_id
        left join public.voucher_store_prices vsp on vsp.store_id = i.store_id and vsp.voucher_id = s.voucher_id
          and vsp.deleted_at is null
       where s.invoice_item_id = ii.id and ii.line_kind = 'promotion' and k.invoice_item_id is null) sel on true
   where ii.invoice_id = p_invoice_id
     and ii.line_kind::text not in ('credit_package', 'premium_bundle', 'late_fee')
$function$
$b1$,
$b2$CREATE OR REPLACE FUNCTION public.earn_invoice_commission(p_invoice_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_inv public.invoices%rowtype; v_tier1 uuid; v_tier2 uuid; v_item record;
  v_ptype text; v_line_after numeric; v_t1_rate numeric; v_t1_amt numeric; v_t2_amt numeric;
  v_paid_date date; v_own_orig numeric; v_third_orig numeric; v_tot_orig numeric; v_portion numeric;
  v_line_disc_sum numeric; v_invoice_level numeric; v_base_total numeric; v_line_net numeric;
  v_manual_part numeric; v_rest numeric; v_all_base numeric;  -- 391
  v_sel_own numeric; v_sel_third numeric; v_is_third boolean;
  v_t1_status text; v_t1_block text; v_t2_status text := 'earned'; v_t2_block text;
  v_rate_t1_own numeric; v_rate_t1_third numeric; v_rate_t2_own numeric; v_rate_t2_third numeric;
  v_machine_new boolean;  -- 489
  v538_kinds jsonb;  -- 538: each line's commission kind, kept or read now
begin
  select * into v_inv from public.invoices where id = p_invoice_id;
  if not found then return; end if;

  -- Tier 1 is the affiliate explicitly chosen on the invoice, when there is one;
  -- otherwise it falls back to the customer's own referrer. Tier 2 is always the
  -- person who referred Tier 1.
  if v_inv.affiliate_selection_explicit and v_inv.affiliate_id is null then return; end if;
  if v_inv.affiliate_id is not null then
    select a.customer_id into v_tier1
      from public.customer_affiliates a where a.id = v_inv.affiliate_id;
    select c.referred_by into v_tier2
      from public.customers c where c.id = v_tier1;
  else
    select tier1, tier2 into v_tier1, v_tier2 from public.customer_referrers(v_inv.customer_id);
  end if;
  if v_tier1 is null then return; end if;
  -- A customer never earns commission on their own purchase.
  if v_tier1 = v_inv.customer_id then return; end if;

  -- Editable commission rates (fall back to the historical defaults).
  -- 535 (security audit of 17 Nov 2026, M12; the user, 24 Nov 2026: "An invoice keeps the
  -- commission rates it first earned at"): the four rates are the ones kept for this invoice
  -- when it first earned affiliate commission; an invoice that has not earned yet reads the
  -- current settings, as before, and keeps them below once it has a commission row. So a
  -- correction, a reconcile or an affiliate change after a rate change works it out at the
  -- rates it first earned at. machine_commission_from (489) is read as before.
  -- Until its rates are kept, the invoice is locked first, so another earning of it (a caller
  -- that did not lock it) waits and then reads the rates this one keeps.
  -- 538: also until every line's kind is kept.
  if not exists (select 1 from public.invoice_affiliate_rates k535 where k535.invoice_id = p_invoice_id)
     or public.invoice_has_unkept_line_kinds(p_invoice_id) then
    perform 1 from public.invoices i535 where i535.id = p_invoice_id for update;
  end if;
  select r.tier1_own, r.tier1_third, r.tier2_own, r.tier2_third
    into v_rate_t1_own, v_rate_t1_third, v_rate_t2_own, v_rate_t2_third
    from public.invoice_affiliate_rates_for(p_invoice_id) r;
  select coalesce(v_inv.created_at >= machine_commission_from, false)
    into v_machine_new
    from public.app_settings where id = true;
  -- 538 (security audit of 17 Nov 2026, M12; the user, 25 Nov 2026: "Keep each line's type"):
  -- each line's commission kind (own, third party, no commission; a special product's or a
  -- rental's machine; a promotion line's own and third-party values) is the one kept for it
  -- when the invoice first earned (invoice_line_commission_kinds), else read from the catalogue
  -- now, as before, and kept below once the invoice has a commission row. Read once, here, so
  -- what is kept is exactly what this run used.
  select coalesce(jsonb_agg(to_jsonb(k538)), '[]'::jsonb) into v538_kinds
    from public.invoice_line_kinds_for(p_invoice_id) k538;
  -- 489 (3 Nov 2026): a special product or a rental on an invoice created
  -- from app_settings.machine_commission_from on earns like the machine it
  -- is (special_products.product_id): a third-party machine at the
  -- third-party rates, a no-commission one nothing. An older invoice keeps
  -- the rule it was sold under, also when it is recalculated: its
  -- created_at cannot change. Not linked to a machine, it is ours, as before.

  -- Phase 5: resolve each tier's affiliate eligibility INDEPENDENTLY. A tier
  -- that is not an eligible affiliate still gets its commission row, but with
  -- status='blocked' + reason, so it is visible for reports yet never paid and
  -- never released. Tier 1 blocked does not block Tier 2 and vice-versa.
  v_t1_status := case when public.is_eligible_affiliate(v_tier1) then 'earned' else 'blocked' end;
  v_t1_block := case when v_t1_status='blocked' then public.affiliate_block_reason(v_tier1) else null end;
  if v_tier2 is not null then
    v_t2_status := case when public.is_eligible_affiliate(v_tier2) then 'earned' else 'blocked' end;
    v_t2_block := case when v_t2_status='blocked' then public.affiliate_block_reason(v_tier2) else null end;
  end if;

  -- 384: the Singapore day the invoice was paid in full, as package and
  -- bundle commission (383) and part payments (357) are dated. paid_at::date
  -- was the UTC day: the day before for a payment made before 08:00.
  v_paid_date := coalesce((v_inv.paid_at at time zone 'Asia/Singapore')::date, public.sg_today());
  select coalesce(sum(line_discount),0) into v_line_disc_sum from public.invoice_items where invoice_id = p_invoice_id;
  v_invoice_level := coalesce(v_inv.discount_total,0) - v_line_disc_sum;

  -- 391: the manual discount reaches every line (99), so each line gives up
  -- its share of it, third-party lines included. The rest (the Discount
  -- Voucher, Save Earth) is still given on our own lines only. The manual
  -- part is read as the Discounts report reads it.
  v_manual_part := least(coalesce(v_inv.manual_discount,0), greatest(v_invoice_level,0));
  v_rest := v_invoice_level - v_manual_part;
  select coalesce(sum(ii.line_total - coalesce(ii.line_discount,0)),0) into v_all_base
  from public.invoice_items ii where ii.invoice_id = p_invoice_id;

  -- The rest's base excludes 3rd-party product lines (489: and special
  -- products and rentals of third-party machines, from the cut-off).
  -- 538: the line's kept kind (or its kind now) in place of the catalogue's.
  select coalesce(sum(ii.line_total - coalesce(ii.line_discount,0)),0) into v_base_total
  from public.invoice_items ii
  left join jsonb_to_recordset(v538_kinds) as k538(invoice_item_id uuid, kind text, own_value numeric, third_value numeric, kept boolean)
    on k538.invoice_item_id = ii.id
  where ii.invoice_id = p_invoice_id
    and not (ii.line_kind = 'product' and k538.kind = 'third_party')
    and not (v_machine_new and ii.line_kind in ('special_product','rental') and k538.kind = 'third_party');

  for v_item in
    -- 538: each line's kind (and a promotion line's own and third-party values) as kept, or now.
    select ii.id, ii.line_kind, ii.voucher_id, ii.promotion_id, ii.quantity, ii.line_total, ii.line_discount, ii.price_mode,
           k538.kind as ptype, k538.own_value as own538, k538.third_value as third538,
           coalesce((select sum(a.amount - a.reversed_amount)
                       from public.invoice_line_credit_allocations a
                      where a.invoice_item_id = ii.id), 0) as wallet_funded
    from public.invoice_items ii
    join jsonb_to_recordset(v538_kinds) as k538(invoice_item_id uuid, kind text, own_value numeric, third_value numeric, kept boolean)
      on k538.invoice_item_id = ii.id
    where ii.invoice_id = p_invoice_id
      and ii.line_kind not in ('credit_package','premium_bundle')
      and ii.line_kind::text <> 'late_fee'  -- 396: a rental's late fee earns none
      and k538.kind <> 'no_commission'
  loop
    v_is_third := (v_item.line_kind in ('product','special_product','rental') and v_item.ptype = 'third_party');
    -- Wallet-funded value never earns commission.
    v_line_net := greatest(v_item.line_total - coalesce(v_item.line_discount,0)
                           - coalesce(v_item.wallet_funded,0), 0);
    -- 391: every line its share of the manual discount; our own lines
    -- also their share of the rest.
    v_line_after := v_line_net
      - case when v_manual_part <> 0 and v_all_base > 0 then v_manual_part * (v_line_net / v_all_base) else 0 end
      - case when not v_is_third and v_base_total > 0 then v_rest * (v_line_net / v_base_total) else 0 end;
    if v_line_after < 0 then v_line_after := 0; end if;
    if v_line_after = 0 then continue; end if;

    if v_item.line_kind = 'promotion' then
      -- 538: the promotion line's own and third-party values as kept, or worked out now from
      -- its items and choices as before (invoice_line_kinds_for).
      v_own_orig := coalesce(v_item.own538, 0); v_third_orig := coalesce(v_item.third538, 0);
      v_sel_own := 0; v_sel_third := 0;

      v_own_orig := v_own_orig + v_sel_own;
      v_third_orig := v_third_orig + v_sel_third;
      v_tot_orig := v_own_orig + v_third_orig;
      if v_tot_orig <= 0 then v_own_orig := 1; v_third_orig := 0; v_tot_orig := 1; end if;

      if v_own_orig > 0 then
        v_portion := round(v_line_after * v_own_orig / v_tot_orig, 2);
        v_t1_amt := round(v_portion * v_rate_t1_own / 100.0, 2);
        if v_t1_amt > 0 then
          insert into public.commissions (invoice_id, invoice_item_id, buyer_customer_id, referrer_customer_id, tier, product_type, line_amount, rate, commission_amount, status, block_reason, invoice_paid_date)
          values (p_invoice_id, v_item.id, v_inv.customer_id, v_tier1, 'tier1', 'own', v_portion, v_rate_t1_own, v_t1_amt, v_t1_status::commission_status, v_t1_block, v_paid_date);
          if v_tier2 is not null then
            v_t2_amt := round(v_t1_amt * v_rate_t2_own / 100.0, 2);
            if v_t2_amt > 0 then
              insert into public.commissions (invoice_id, invoice_item_id, buyer_customer_id, referrer_customer_id, tier, product_type, line_amount, rate, commission_amount, status, block_reason, invoice_paid_date)
              values (p_invoice_id, v_item.id, v_inv.customer_id, v_tier2, 'tier2', 'own', v_t1_amt, v_rate_t2_own, v_t2_amt, v_t2_status::commission_status, v_t2_block, v_paid_date);
            end if;
          end if;
        end if;
      end if;

      if v_third_orig > 0 then
        v_portion := round(v_line_after * v_third_orig / v_tot_orig, 2);
        v_t1_amt := round(v_portion * v_rate_t1_third / 100.0, 2);
        if v_t1_amt > 0 then
          insert into public.commissions (invoice_id, invoice_item_id, buyer_customer_id, referrer_customer_id, tier, product_type, line_amount, rate, commission_amount, status, block_reason, invoice_paid_date)
          values (p_invoice_id, v_item.id, v_inv.customer_id, v_tier1, 'tier1', 'third_party', v_portion, v_rate_t1_third, v_t1_amt, v_t1_status::commission_status, v_t1_block, v_paid_date);
          if v_tier2 is not null then
            v_t2_amt := round(v_t1_amt * v_rate_t2_third / 100.0, 2);
            if v_t2_amt > 0 then
              insert into public.commissions (invoice_id, invoice_item_id, buyer_customer_id, referrer_customer_id, tier, product_type, line_amount, rate, commission_amount, status, block_reason, invoice_paid_date)
              values (p_invoice_id, v_item.id, v_inv.customer_id, v_tier2, 'tier2', 'third_party', v_t1_amt, v_rate_t2_third, v_t2_amt, v_t2_status::commission_status, v_t2_block, v_paid_date);
            end if;
          end if;
        end if;
      end if;

    else
      if v_item.line_kind = 'voucher' then v_ptype := 'own'; else v_ptype := v_item.ptype; end if;
      v_t1_rate := case when v_ptype = 'third_party' then v_rate_t1_third else v_rate_t1_own end;
      v_t1_amt := round(v_line_after * v_t1_rate / 100.0, 2);
      if v_t1_amt <= 0 then continue; end if;

      insert into public.commissions (invoice_id, invoice_item_id, buyer_customer_id, referrer_customer_id, tier, product_type, line_amount, rate, commission_amount, status, block_reason, invoice_paid_date)
      values (p_invoice_id, v_item.id, v_inv.customer_id, v_tier1, 'tier1', v_ptype, v_line_after, v_t1_rate, v_t1_amt, v_t1_status::commission_status, v_t1_block, v_paid_date);

      if v_tier2 is not null then
        v_t2_amt := round(v_t1_amt * (case when v_ptype = 'third_party' then v_rate_t2_third else v_rate_t2_own end) / 100.0, 2);
        if v_t2_amt > 0 then
          insert into public.commissions (invoice_id, invoice_item_id, buyer_customer_id, referrer_customer_id, tier, product_type, line_amount, rate, commission_amount, status, block_reason, invoice_paid_date)
          values (p_invoice_id, v_item.id, v_inv.customer_id, v_tier2, 'tier2', v_ptype, v_t1_amt, (case when v_ptype = 'third_party' then v_rate_t2_third else v_rate_t2_own end), v_t2_amt, v_t2_status::commission_status, v_t2_block, v_paid_date);
        end if;
      end if;
    end if;
  end loop;

  -- 535 (security audit of 17 Nov 2026, M12): the first time this invoice has a commission row,
  -- the rates it was worked out at are kept with it (when some are kept already, nothing changes).
  if exists (select 1 from public.commissions c535 where c535.invoice_id = p_invoice_id) then
    perform public.record_invoice_affiliate_rates(p_invoice_id, v_rate_t1_own, v_rate_t1_third,
      v_rate_t2_own, v_rate_t2_third);
    -- 538: and every line's kind, as this run used it (a line added later: its kind now).
    perform public.record_invoice_line_kinds(p_invoice_id, v538_kinds);
  end if;
  perform public.write_audit('commissions', p_invoice_id, 'commission_calculated', null,
    jsonb_build_object('invoice_no', v_inv.invoice_no, 'tier1', v_tier1, 'tier2', v_tier2));
end; $function$
$b2$,
$b3$CREATE OR REPLACE FUNCTION public.invoice_affiliate_commission_preview(p_invoice_id uuid)
 RETURNS TABLE(o_invoice_item_id uuid, o_buyer uuid, o_referrer uuid, o_tier text, o_product_type text, o_line_amount numeric, o_rate numeric, o_amount numeric, o_status text, o_block_reason text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
-- 357: derived from earn_invoice_commission (md5 2e4942e9ff859b0469fdcd99faf325fd). Writes nothing.
declare
  v_inv public.invoices%rowtype; v_tier1 uuid; v_tier2 uuid; v_item record;
  v_ptype text; v_line_after numeric; v_t1_rate numeric; v_t1_amt numeric; v_t2_amt numeric;
  v_paid_date date; v_own_orig numeric; v_third_orig numeric; v_tot_orig numeric; v_portion numeric;
  v_line_disc_sum numeric; v_invoice_level numeric; v_base_total numeric; v_line_net numeric;
  v_manual_part numeric; v_rest numeric; v_all_base numeric;  -- 391
  v_sel_own numeric; v_sel_third numeric; v_is_third boolean;
  v_t1_status text; v_t1_block text; v_t2_status text := 'earned'; v_t2_block text;
  v_rate_t1_own numeric; v_rate_t1_third numeric; v_rate_t2_own numeric; v_rate_t2_third numeric;
  v_machine_new boolean;  -- 489
  v538_kinds jsonb;  -- 538: each line's commission kind, kept or read now
begin
  select * into v_inv from public.invoices where id = p_invoice_id;
  if not found then return; end if;

  -- Tier 1 is the affiliate explicitly chosen on the invoice, when there is one;
  -- otherwise it falls back to the customer's own referrer. Tier 2 is always the
  -- person who referred Tier 1.
  if v_inv.affiliate_selection_explicit and v_inv.affiliate_id is null then return; end if;
  if v_inv.affiliate_id is not null then
    select a.customer_id into v_tier1
      from public.customer_affiliates a where a.id = v_inv.affiliate_id;
    select c.referred_by into v_tier2
      from public.customers c where c.id = v_tier1;
  else
    select tier1, tier2 into v_tier1, v_tier2 from public.customer_referrers(v_inv.customer_id);
  end if;
  if v_tier1 is null then return; end if;
  -- A customer never earns commission on their own purchase.
  if v_tier1 = v_inv.customer_id then return; end if;

  -- Editable commission rates (fall back to the historical defaults).
  -- 535 (security audit of 17 Nov 2026, M12; the user, 24 Nov 2026): the invoice's rates, as
  -- earn_invoice_commission reads them: those kept when it first earned affiliate commission,
  -- else the current settings. A part payment after a rate change earns at the same rates.
  select r.tier1_own, r.tier1_third, r.tier2_own, r.tier2_third
    into v_rate_t1_own, v_rate_t1_third, v_rate_t2_own, v_rate_t2_third
    from public.invoice_affiliate_rates_for(p_invoice_id) r;
  select coalesce(v_inv.created_at >= machine_commission_from, false)
    into v_machine_new
    from public.app_settings where id = true;
  -- 538 (security audit of 17 Nov 2026, M12; the user, 25 Nov 2026: "Keep each line's type"):
  -- each line's commission kind (own, third party, no commission; a special product's or a
  -- rental's machine; a promotion line's own and third-party values) is the one kept for it
  -- when the invoice first earned (invoice_line_commission_kinds), else read from the catalogue
  -- now, as before, and kept below once the invoice has a commission row. Read once, here, so
  -- what is kept is exactly what this run used.
  select coalesce(jsonb_agg(to_jsonb(k538)), '[]'::jsonb) into v538_kinds
    from public.invoice_line_kinds_for(p_invoice_id) k538;
  -- 489 (3 Nov 2026): a special product or a rental on an invoice created
  -- from app_settings.machine_commission_from on earns like the machine it
  -- is (special_products.product_id): a third-party machine at the
  -- third-party rates, a no-commission one nothing. An older invoice keeps
  -- the rule it was sold under, also when it is recalculated: its
  -- created_at cannot change. Not linked to a machine, it is ours, as before.

  -- Phase 5: resolve each tier's affiliate eligibility INDEPENDENTLY. A tier
  -- that is not an eligible affiliate still gets its commission row, but with
  -- status='blocked' + reason, so it is visible for reports yet never paid and
  -- never released. Tier 1 blocked does not block Tier 2 and vice-versa.
  v_t1_status := case when public.is_eligible_affiliate(v_tier1) then 'earned' else 'blocked' end;
  v_t1_block := case when v_t1_status='blocked' then public.affiliate_block_reason(v_tier1) else null end;
  if v_tier2 is not null then
    v_t2_status := case when public.is_eligible_affiliate(v_tier2) then 'earned' else 'blocked' end;
    v_t2_block := case when v_t2_status='blocked' then public.affiliate_block_reason(v_tier2) else null end;
  end if;

  v_paid_date := coalesce(v_inv.paid_at, now())::date;
  select coalesce(sum(line_discount),0) into v_line_disc_sum from public.invoice_items where invoice_id = p_invoice_id;
  v_invoice_level := coalesce(v_inv.discount_total,0) - v_line_disc_sum;

  -- 391: the manual discount reaches every line (99), so each line gives up
  -- its share of it, third-party lines included. The rest (the Discount
  -- Voucher, Save Earth) is still given on our own lines only. The manual
  -- part is read as the Discounts report reads it.
  v_manual_part := least(coalesce(v_inv.manual_discount,0), greatest(v_invoice_level,0));
  v_rest := v_invoice_level - v_manual_part;
  select coalesce(sum(ii.line_total - coalesce(ii.line_discount,0)),0) into v_all_base
  from public.invoice_items ii where ii.invoice_id = p_invoice_id;

  -- The rest's base excludes 3rd-party product lines (489: and special
  -- products and rentals of third-party machines, from the cut-off).
  -- 538: the line's kept kind (or its kind now) in place of the catalogue's.
  select coalesce(sum(ii.line_total - coalesce(ii.line_discount,0)),0) into v_base_total
  from public.invoice_items ii
  left join jsonb_to_recordset(v538_kinds) as k538(invoice_item_id uuid, kind text, own_value numeric, third_value numeric, kept boolean)
    on k538.invoice_item_id = ii.id
  where ii.invoice_id = p_invoice_id
    and not (ii.line_kind = 'product' and k538.kind = 'third_party')
    and not (v_machine_new and ii.line_kind in ('special_product','rental') and k538.kind = 'third_party');

  for v_item in
    -- 538: each line's kind (and a promotion line's own and third-party values) as kept, or now.
    select ii.id, ii.line_kind, ii.voucher_id, ii.promotion_id, ii.quantity, ii.line_total, ii.line_discount, ii.price_mode,
           k538.kind as ptype, k538.own_value as own538, k538.third_value as third538,
           coalesce((select sum(a.amount - a.reversed_amount)
                       from public.invoice_line_credit_allocations a
                      where a.invoice_item_id = ii.id), 0) as wallet_funded
    from public.invoice_items ii
    join jsonb_to_recordset(v538_kinds) as k538(invoice_item_id uuid, kind text, own_value numeric, third_value numeric, kept boolean)
      on k538.invoice_item_id = ii.id
    where ii.invoice_id = p_invoice_id
      and ii.line_kind not in ('credit_package','premium_bundle')
      and ii.line_kind::text <> 'late_fee'  -- 396: a rental's late fee earns none
      and k538.kind <> 'no_commission'
  loop
    v_is_third := (v_item.line_kind in ('product','special_product','rental') and v_item.ptype = 'third_party');
    -- Wallet-funded value never earns commission.
    v_line_net := greatest(v_item.line_total - coalesce(v_item.line_discount,0)
                           - coalesce(v_item.wallet_funded,0), 0);
    -- 391: every line its share of the manual discount; our own lines
    -- also their share of the rest.
    v_line_after := v_line_net
      - case when v_manual_part <> 0 and v_all_base > 0 then v_manual_part * (v_line_net / v_all_base) else 0 end
      - case when not v_is_third and v_base_total > 0 then v_rest * (v_line_net / v_base_total) else 0 end;
    if v_line_after < 0 then v_line_after := 0; end if;
    if v_line_after = 0 then continue; end if;

    if v_item.line_kind = 'promotion' then
      -- 538: the promotion line's own and third-party values as kept, or worked out now from
      -- its items and choices as before (invoice_line_kinds_for).
      v_own_orig := coalesce(v_item.own538, 0); v_third_orig := coalesce(v_item.third538, 0);
      v_sel_own := 0; v_sel_third := 0;

      v_own_orig := v_own_orig + v_sel_own;
      v_third_orig := v_third_orig + v_sel_third;
      v_tot_orig := v_own_orig + v_third_orig;
      if v_tot_orig <= 0 then v_own_orig := 1; v_third_orig := 0; v_tot_orig := 1; end if;

      if v_own_orig > 0 then
        v_portion := round(v_line_after * v_own_orig / v_tot_orig, 2);
        v_t1_amt := round(v_portion * v_rate_t1_own / 100.0, 2);
        if v_t1_amt > 0 then
          return query select v_item.id, v_inv.customer_id, v_tier1, 'tier1', 'own', v_portion, v_rate_t1_own, v_t1_amt, v_t1_status::text, v_t1_block;
          if v_tier2 is not null then
            v_t2_amt := round(v_t1_amt * v_rate_t2_own / 100.0, 2);
            if v_t2_amt > 0 then
              return query select v_item.id, v_inv.customer_id, v_tier2, 'tier2', 'own', v_t1_amt, v_rate_t2_own, v_t2_amt, v_t2_status::text, v_t2_block;
            end if;
          end if;
        end if;
      end if;

      if v_third_orig > 0 then
        v_portion := round(v_line_after * v_third_orig / v_tot_orig, 2);
        v_t1_amt := round(v_portion * v_rate_t1_third / 100.0, 2);
        if v_t1_amt > 0 then
          return query select v_item.id, v_inv.customer_id, v_tier1, 'tier1', 'third_party', v_portion, v_rate_t1_third, v_t1_amt, v_t1_status::text, v_t1_block;
          if v_tier2 is not null then
            v_t2_amt := round(v_t1_amt * v_rate_t2_third / 100.0, 2);
            if v_t2_amt > 0 then
              return query select v_item.id, v_inv.customer_id, v_tier2, 'tier2', 'third_party', v_t1_amt, v_rate_t2_third, v_t2_amt, v_t2_status::text, v_t2_block;
            end if;
          end if;
        end if;
      end if;

    else
      if v_item.line_kind = 'voucher' then v_ptype := 'own'; else v_ptype := v_item.ptype; end if;
      v_t1_rate := case when v_ptype = 'third_party' then v_rate_t1_third else v_rate_t1_own end;
      v_t1_amt := round(v_line_after * v_t1_rate / 100.0, 2);
      if v_t1_amt <= 0 then continue; end if;

      return query select v_item.id, v_inv.customer_id, v_tier1, 'tier1', v_ptype, v_line_after, v_t1_rate, v_t1_amt, v_t1_status::text, v_t1_block;

      if v_tier2 is not null then
        v_t2_amt := round(v_t1_amt * (case when v_ptype = 'third_party' then v_rate_t2_third else v_rate_t2_own end) / 100.0, 2);
        if v_t2_amt > 0 then
          return query select v_item.id, v_inv.customer_id, v_tier2, 'tier2', v_ptype, v_t1_amt, (case when v_ptype = 'third_party' then v_rate_t2_third else v_rate_t2_own end), v_t2_amt, v_t2_status::text, v_t2_block;
        end if;
      end if;
    end if;
  end loop;

  
end; $function$
$b3$,
$b4$CREATE OR REPLACE FUNCTION public.sync_instalment_commissions(p_invoice_id uuid, p_reason text, p_credit_date date DEFAULT NULL::date, p_dry_run boolean DEFAULT false, p_register boolean DEFAULT NULL::boolean)
 RETURNS TABLE(o_ledger text, o_beneficiary uuid, o_tier text, o_product_type text, o_item uuid, o_status text, o_amount numeric, o_date date)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
-- 357
declare
  v_inv public.invoices%rowtype;
  v_date date := coalesce(p_credit_date, public.sg_today());
  v_active boolean; v_closed boolean; v_grow boolean; v_targets jsonb;
  v_target numeric; v_rate numeric; v_rec numeric; v_delta numeric; v_staff_delta numeric := 0;
  v_n integer; v_cents bigint; v_k integer; v_need numeric; v_wrote integer := 0;
  v_gone uuid[] := '{}'; v_holders numeric; v_take numeric; dt record;
  v_blocked_now text; v_blocked_want text;
  s record; r record;
begin
  if p_dry_run then
    select * into v_inv from public.invoices i where i.id = p_invoice_id;
  else
    select * into v_inv from public.invoices i where i.id = p_invoice_id for update;
  end if;
  if not found then return; end if;

  v_active := public.invoice_instalment_commission_active(p_invoice_id);
  v_closed := v_inv.deleted_at is not null or v_inv.status::text in ('cancelled','refunded');
  -- Nearly every invoice settles in one payment: nothing to hold, nothing held.
  if not v_active
     and coalesce((select sum(sc.commission_amount) from public.staff_commissions sc
                    where sc.invoice_id = p_invoice_id and sc.earning_basis = 'instalment'
                      and sc.status in ('earned','paid')), 0) = 0
     and not exists (select 1 from public.commissions c
                      where c.invoice_id = p_invoice_id and c.earning_basis = 'instalment'
                        and c.status in ('earned','paid')
                      group by c.referrer_customer_id, c.tier, c.product_type, c.invoice_item_id
                     having sum(c.commission_amount) <> 0)
     and not exists (select 1 from public.commissions c
                      where c.invoice_id = p_invoice_id and c.earning_basis = 'instalment' and c.status = 'blocked')
     -- A cancelled or refunded invoice whose rows net to zero may still hold
     -- part-payment commission payable in an earlier month (squared below).
     and not (v_closed and exists (
           select 1 from public.commissions c
            where c.invoice_id = p_invoice_id and c.earning_basis = 'instalment'
              and c.status in ('earned','paid') and c.adjusts_commission_id is null
              and coalesce(c.reversal_reason, '') not like 'Part-payment commission squared%'
              and coalesce(c.reversal_reason, '') not like 'Paid-out part-payment commission taken back%'
              and ((c.commission_amount > 0 and public.commission_unpaid_amount(c.id) > 0)
                   or (c.commission_amount < 0
                       and not exists (select 1 from public.commissions adj where adj.adjusts_commission_id = c.id
                                        and adj.status in ('earned','paid'))))))
  then return; end if;

  -- Every write to commissions / staff_commissions takes a global advisory lock
  -- (affiliate_payout_lock / staff_payout_lock, from their table triggers).
  -- Settlement and reconcile take the affiliate lock first; this writes staff
  -- rows first. So each write below first takes both, in settlement's order
  -- (commission_write_locks), or a part payment and a settlement in another
  -- store could deadlock. Only when something is written: a sync that changes
  -- nothing takes no global lock.

  v_grow := coalesce(p_register,
                     (select a.instalment_commission_from is not null from public.app_settings a where a.id = true),
                     false);
  select coalesce(jsonb_agg(to_jsonb(t)), '[]'::jsonb) into v_targets
    from public.invoice_instalment_commission_targets(p_invoice_id) t;
  -- 535 (security audit of 17 Nov 2026, M12; the user, 24 Nov 2026: "An invoice keeps the
  -- commission rates it first earned at"): the first time a part payment earns this invoice
  -- affiliate commission (an affiliate target, none kept yet), the rates the targets were worked
  -- out at are kept with it and the targets are read again from what was kept, so the next
  -- instalment, a correction or a reconcile after a rate change pays the rest at the same rates.
  -- A dry run keeps nothing.
  if not p_dry_run
     and exists (select 1 from jsonb_array_elements(v_targets) t535 where t535->>'ledger' = 'affiliate')
     -- 538: also the first time a line's kind is not kept yet (a line added later)
     and (not exists (select 1 from public.invoice_affiliate_rates k535 where k535.invoice_id = p_invoice_id)
          or public.invoice_has_unkept_line_kinds(p_invoice_id)) then
    perform public.record_invoice_affiliate_rates(p_invoice_id, r535.tier1_own, r535.tier1_third,
              r535.tier2_own, r535.tier2_third)
       from public.invoice_affiliate_rates_for(p_invoice_id) r535;
    -- 538: and every line's kind, as it is now where none is kept; the targets are read again below.
    perform public.record_invoice_line_kinds(p_invoice_id, null);
    select coalesce(jsonb_agg(to_jsonb(t)), '[]'::jsonb) into v_targets
      from public.invoice_instalment_commission_targets(p_invoice_id) t;
  end if;

  -- ---------- staff: one pool per invoice ----------
  select coalesce(sum(sc.commission_amount), 0) into v_rec
    from public.staff_commissions sc
   where sc.invoice_id = p_invoice_id and sc.earning_basis = 'instalment' and sc.status in ('earned','paid');
  select coalesce(a.staff_commission_rate, 0) into v_rate from public.app_settings a where a.id = true;
  if v_active then
    select coalesce(sum(t.amount), 0) into v_target
      from jsonb_to_recordset(v_targets) as t(ledger text, amount numeric) where t.ledger = 'staff';
    if not v_grow then v_target := least(v_target, v_rec); end if;
  elsif v_closed then
    v_target := 0;
  else
    -- Settled: what part payments registered stays with those staff; it only
    -- shrinks if the money itself fell below it.
    v_target := least(v_rec, round(coalesce(public.invoice_commission_basis(p_invoice_id), 0) * v_rate / 100.0, 2));
  end if;
  v_delta := round(v_target - v_rec, 2);

  if v_delta > 0 then
    -- New money: shared to the cent by the store's commission staff on the day
    -- it lands, the odd cents going one each to the first staff by id.
    v_n := public.store_commission_staff_count(v_inv.store_id);
    if v_n = 0 then
      if not p_dry_run and not exists (
           select 1 from public.audit_logs al
            where al.table_name = 'staff_commissions' and al.record_id = p_invoice_id
              and al.action = 'staff_commission_skipped_no_staff'
              and al.new_data->>'basis' = 'instalment' and (al.new_data->>'pending')::numeric = v_delta) then
        perform public.write_audit('staff_commissions', p_invoice_id, 'staff_commission_skipped_no_staff', null,
          jsonb_build_object('invoice_no', v_inv.invoice_no, 'store_id', v_inv.store_id,
                             'basis', 'instalment', 'pending', v_delta));
      end if;
    else
      v_cents := round(v_delta * 100)::bigint; v_k := 0;
      for s in select x.staff_id from public.store_commission_staff(v_inv.store_id) x order by x.staff_id loop
        v_k := v_k + 1;
        o_ledger := 'staff'; o_beneficiary := s.staff_id; o_tier := null; o_product_type := null; o_item := null;
        o_status := 'earned'; o_date := v_date;
        o_amount := round(((v_cents / v_n) + case when v_k <= v_cents % v_n then 1 else 0 end) / 100.0, 2);
        if o_amount = 0 then continue; end if;
        if not p_dry_run then perform public.commission_write_locks();
          insert into public.staff_commissions(invoice_id, staff_id, store_id, invoice_total, share_ratio, rate,
            commission_amount, status, invoice_paid_date, earning_basis, created_at)
          values (p_invoice_id, s.staff_id, v_inv.store_id,
            case when v_rate > 0 then round(v_delta * 100.0 / v_rate, 2) else 0 end,
            round(1.0 / v_n, 6), v_rate, o_amount, 'earned', v_date, 'instalment', clock_timestamp());
          v_wrote := v_wrote + 1;
        end if;
        v_staff_delta := v_staff_delta + o_amount;
        return next;
      end loop;
    end if;
  elsif v_delta < 0 then
    v_need := -v_delta;
    -- 1) Unpaid part-payment commission is taken back where it stands, newest
    --    date first (rows do not record which payment earned them, so money
    --    leaving is matched to the newest commission, not to the payment that
    --    left). Within a date each UNPAID holder gives back in proportion to what
    --    they hold there, to the cent (cumulative rounding): their unpaid rows on
    --    that date are reversed and what each keeps is written again on the same
    --    date. Unpaid commission goes before anything already paid out (the
    --    owner's rule), so a colleague already paid for that month keeps theirs
    --    unless the unpaid shares are not enough.
    for dt in select sc.invoice_paid_date as paid_date, sum(sc.commission_amount) as date_total
                from public.staff_commissions sc
               where sc.invoice_id = p_invoice_id and sc.earning_basis = 'instalment'
                 and sc.status = 'earned' and sc.payout_id is null and sc.commission_amount > 0
               group by sc.invoice_paid_date
               order by sc.invoice_paid_date desc loop
      exit when v_need <= 0;
      v_take := least(v_need, dt.date_total);
      for r in select q.staff_id, q.held, q.held_rate, q.held_ratio, q.held_base,
                      round(v_take * sum(q.held) over (order by q.held desc, q.staff_id) / dt.date_total, 2)
                    - round(v_take * (sum(q.held) over (order by q.held desc, q.staff_id) - q.held) / dt.date_total, 2) as take
                 from (select sc.staff_id, sum(sc.commission_amount) as held, max(sc.rate) as held_rate,
                              max(sc.share_ratio) as held_ratio, sum(sc.invoice_total) as held_base
                         from public.staff_commissions sc
                        where sc.invoice_id = p_invoice_id and sc.earning_basis = 'instalment'
                          and sc.status = 'earned' and sc.payout_id is null and sc.commission_amount > 0
                          and sc.invoice_paid_date = dt.paid_date
                        group by sc.staff_id) q
                order by q.held desc, q.staff_id loop
        continue when r.take = 0;
        o_ledger := 'staff'; o_beneficiary := r.staff_id; o_tier := null; o_product_type := null; o_item := null;
        o_status := 'earned'; o_date := dt.paid_date; o_amount := -r.take;
        v_gone := v_gone || array(select sc.id from public.staff_commissions sc
                                   where sc.invoice_id = p_invoice_id and sc.earning_basis = 'instalment'
                                     and sc.status = 'earned' and sc.payout_id is null and sc.commission_amount > 0
                                     and sc.invoice_paid_date = dt.paid_date and sc.staff_id = r.staff_id);
        if not p_dry_run then perform public.commission_write_locks();
          update public.staff_commissions sc set status = 'reversed', reversed_at = now(), reversal_reason = p_reason
           where sc.invoice_id = p_invoice_id and sc.earning_basis = 'instalment'
             and sc.status = 'earned' and sc.payout_id is null and sc.commission_amount > 0
             and sc.invoice_paid_date = dt.paid_date and sc.staff_id = r.staff_id;
          v_wrote := v_wrote + 1;
          if r.held - r.take > 0 then
            insert into public.staff_commissions(invoice_id, staff_id, store_id, invoice_total, share_ratio, rate,
              commission_amount, status, invoice_paid_date, earning_basis, created_at)
            values (p_invoice_id, r.staff_id, v_inv.store_id,
              round(r.held_base * (r.held - r.take) / r.held, 2), r.held_ratio, r.held_rate,
              r.held - r.take, 'earned', dt.paid_date, 'instalment', clock_timestamp());
            v_wrote := v_wrote + 1;
          end if;
        end if;
        v_staff_delta := v_staff_delta + o_amount;
        return next;
      end loop;
      v_need := round(v_need - v_take, 2);
    end loop;
    -- 2) What is left was paid out: taken back as new rows from the holders,
    --    in proportion to what each still holds.
    if v_need > 0 then
      select coalesce(sum(q.held), 0) into v_holders
        from (select sum(sc.commission_amount) as held from public.staff_commissions sc
               where sc.invoice_id = p_invoice_id and sc.earning_basis = 'instalment'
                 and sc.status in ('earned','paid') and not (sc.id = any(v_gone))
               group by sc.staff_id having sum(sc.commission_amount) > 0) q;
      -- (v_holders is always positive here: what is held exceeds the target.
      -- Guarded anyway, so a payment can never fail on it.)
      -- Cumulative rounding: the shares add up to exactly what is taken back.
      for r in select q.staff_id, q.held, q.held_rate,
                      round(v_need * sum(q.held) over (order by q.held desc, q.staff_id) / v_holders, 2)
                    - round(v_need * (sum(q.held) over (order by q.held desc, q.staff_id) - q.held) / v_holders, 2) as take
                 from (select sc.staff_id, sum(sc.commission_amount) as held, max(sc.rate) as held_rate
                         from public.staff_commissions sc
                        where sc.invoice_id = p_invoice_id and sc.earning_basis = 'instalment'
                          and sc.status in ('earned','paid') and not (sc.id = any(v_gone))
                        group by sc.staff_id having sum(sc.commission_amount) > 0) q
                where v_holders > 0
                order by q.held desc, q.staff_id loop
        if r.take = 0 then continue; end if;
        o_amount := -r.take;
        o_ledger := 'staff'; o_beneficiary := r.staff_id; o_tier := null; o_product_type := null; o_item := null;
        o_status := 'earned'; o_date := v_date;
        if not p_dry_run then perform public.commission_write_locks();
          insert into public.staff_commissions(invoice_id, staff_id, store_id, invoice_total, share_ratio, rate,
            commission_amount, status, invoice_paid_date, earning_basis, created_at)
          values (p_invoice_id, r.staff_id, v_inv.store_id,
            case when coalesce(r.held_rate, 0) > 0 then round(o_amount * 100.0 / r.held_rate, 2) else 0 end,
            round(r.held / v_holders, 6), coalesce(r.held_rate, 0), o_amount, 'earned', v_date, 'instalment', clock_timestamp());
          v_wrote := v_wrote + 1;
        end if;
        v_staff_delta := v_staff_delta + o_amount;
        return next;
      end loop;
    end if;
  end if;

  -- ---------- affiliate: a cancelled or refunded invoice ----------
  -- Nothing of the sale stands, so nothing of its part-payment commission may
  -- stay in any month. Per beneficiary / tier / type / line, every part-payment
  -- row's effect is removed IN ITS OWN MONTH:
  --   * a positive row: what is still unpaid on it is taken back where it
  --     stands (reversed if nothing was paid against it, otherwise a linked
  --     negative row in its month);
  --   * a negative row (the close written at settlement, or an earlier take-back
  --     of paid-out commission): reversed if its month has had no payout;
  --     otherwise it was netted into that payout, so a linked positive row in
  --     the same month cancels it there.
  -- What still stands after that is exactly what was paid out, taken back by
  -- one negative row today. Nothing positive is ever dated today, so a
  -- cancelled sale never creates a payable balance.
  if v_closed then
    for s in select c.referrer_customer_id as beneficiary, c.tier::text as tier, c.product_type,
                    c.invoice_item_id as item, max(c.rate) as rate, sum(c.commission_amount) as held_amount
               from public.commissions c
              where c.invoice_id = p_invoice_id and c.earning_basis = 'instalment' and c.status in ('earned','paid')
              group by 1, 2, 3, 4
              order by 1, 2, 3, 4
    loop
      v_need := s.held_amount;
      for r in select c.id, c.commission_amount, c.line_amount, c.invoice_paid_date,
                      c.status::text = 'earned' and c.payout_id is null
                        and not exists (select 1 from public.commission_payout_allocations pa where pa.commission_id = c.id)
                        and not exists (select 1 from public.commissions adj where adj.adjusts_commission_id = c.id
                                         and adj.status in ('earned','paid')) as untouched,
                      public.commission_unpaid_amount(c.id) as unpaid,
                      exists (select 1 from public.commission_payouts cp
                               where cp.referrer_customer_id = c.referrer_customer_id and cp.status = 'paid'
                                 and cp.payout_month = date_trunc('month', c.invoice_paid_date)::date) as month_paid
                 from public.commissions c
                where c.invoice_id = p_invoice_id and c.earning_basis = 'instalment' and c.status in ('earned','paid')
                  and c.referrer_customer_id = s.beneficiary and c.tier::text = s.tier
                  and c.product_type is not distinct from s.product_type
                  and c.invoice_item_id is not distinct from s.item
                  -- rows written by this squaring, and rows linked to another row
                  -- (its partial take-backs and cancellations), are left as they stand
                  and c.adjusts_commission_id is null
                  and coalesce(c.reversal_reason, '') not like 'Part-payment commission squared%'
                  and coalesce(c.reversal_reason, '') not like 'Paid-out part-payment commission taken back%'
                  -- a negative row already cancelled in its month
                  and not (c.commission_amount < 0
                           and exists (select 1 from public.commissions adj where adj.adjusts_commission_id = c.id
                                        and adj.status in ('earned','paid')))
                order by c.invoice_paid_date desc, c.created_at desc, c.id desc
      loop
        o_ledger := 'affiliate'; o_beneficiary := s.beneficiary; o_tier := s.tier; o_product_type := s.product_type;
        o_item := s.item; o_status := 'earned'; o_date := r.invoice_paid_date;
        if r.commission_amount > 0 then
          continue when r.unpaid <= 0;
          o_amount := -least(r.unpaid, r.commission_amount);
          if not p_dry_run then perform public.commission_write_locks();
            if r.untouched then
              update public.commissions set status = 'reversed', reversed_at = now(), reversal_reason = p_reason
               where id = r.id;
            else
              insert into public.commissions(invoice_id, invoice_item_id, buyer_customer_id, referrer_customer_id, tier,
                product_type, line_amount, rate, commission_amount, status, invoice_paid_date, earning_basis,
                adjusts_commission_id, reversal_reason, created_at)
              values (p_invoice_id, s.item, v_inv.customer_id, s.beneficiary, s.tier::commission_tier, s.product_type,
                round(r.line_amount * o_amount / r.commission_amount, 2), coalesce(s.rate, 0), o_amount, 'earned',
                r.invoice_paid_date, 'instalment', r.id, p_reason, clock_timestamp());
            end if;
            v_wrote := v_wrote + 1;
          end if;
        elsif r.commission_amount < 0 and r.untouched and not r.month_paid then
          o_amount := -r.commission_amount;
          if not p_dry_run then perform public.commission_write_locks();
            update public.commissions set status = 'reversed', reversed_at = now(), reversal_reason = p_reason
             where id = r.id;
            v_wrote := v_wrote + 1;
          end if;
        elsif r.commission_amount < 0 then
          o_amount := -r.commission_amount;
          if not p_dry_run then perform public.commission_write_locks();
            insert into public.commissions(invoice_id, invoice_item_id, buyer_customer_id, referrer_customer_id, tier,
              product_type, line_amount, rate, commission_amount, status, invoice_paid_date, earning_basis,
              adjusts_commission_id, reversal_reason, created_at)
            values (p_invoice_id, s.item, v_inv.customer_id, s.beneficiary, s.tier::commission_tier, s.product_type,
              -r.line_amount, coalesce(s.rate, 0), o_amount, 'earned', r.invoice_paid_date, 'instalment',
              r.id, p_reason, clock_timestamp());
            v_wrote := v_wrote + 1;
          end if;
        else
          continue;
        end if;
        v_need := round(v_need + o_amount, 2);
        return next;
      end loop;
      -- What stands now is what was paid out: taken back today.
      if v_need > 0 then
        o_ledger := 'affiliate'; o_beneficiary := s.beneficiary; o_tier := s.tier; o_product_type := s.product_type;
        o_item := s.item; o_status := 'earned'; o_date := v_date; o_amount := -v_need;
        if not p_dry_run then perform public.commission_write_locks();
          insert into public.commissions(invoice_id, invoice_item_id, buyer_customer_id, referrer_customer_id, tier,
            product_type, line_amount, rate, commission_amount, status, invoice_paid_date, earning_basis,
            reversal_reason, created_at)
          values (p_invoice_id, s.item, v_inv.customer_id, s.beneficiary, s.tier::commission_tier, s.product_type,
            case when coalesce(s.rate, 0) > 0 then round(o_amount * 100.0 / s.rate, 2) else 0 end,
            coalesce(s.rate, 0), o_amount, 'earned', v_date, 'instalment',
            'Part-payment commission squared: ' || coalesce(p_reason, 'invoice closed'), clock_timestamp());
          v_wrote := v_wrote + 1;
        end if;
        return next;
      elsif v_need < 0 then
        -- A payout was lowered after the money was recovered, so more was taken
        -- back than is now paid out. Give the difference back against the
        -- recovery rows (the squaring row, and take-backs of paid-out commission
        -- while the invoice was being paid), newest first, each in its own month
        -- and never beyond what that row still takes back, so no month becomes
        -- payable.
        for r in select c.id, c.line_amount, c.commission_amount, c.invoice_paid_date,
                        c.commission_amount + coalesce((select sum(adj.commission_amount) from public.commissions adj
                                                          where adj.adjusts_commission_id = c.id
                                                            and adj.status in ('earned','paid')), 0) as standing
                   from public.commissions c
                  where c.invoice_id = p_invoice_id and c.earning_basis = 'instalment' and c.status in ('earned','paid')
                    and c.referrer_customer_id = s.beneficiary and c.tier::text = s.tier
                    and c.product_type is not distinct from s.product_type
                    and c.invoice_item_id is not distinct from s.item
                    and (c.reversal_reason like 'Part-payment commission squared%'
                         or c.reversal_reason like 'Paid-out part-payment commission taken back%')
                  order by c.invoice_paid_date desc, c.created_at desc, c.id desc
        loop
          exit when v_need >= 0;
          continue when r.standing >= 0;
          o_ledger := 'affiliate'; o_beneficiary := s.beneficiary; o_tier := s.tier; o_product_type := s.product_type;
          o_item := s.item; o_status := 'earned'; o_date := r.invoice_paid_date;
          o_amount := least(-v_need, -r.standing);
          if not p_dry_run then perform public.commission_write_locks();
            insert into public.commissions(invoice_id, invoice_item_id, buyer_customer_id, referrer_customer_id, tier,
              product_type, line_amount, rate, commission_amount, status, invoice_paid_date, earning_basis,
              adjusts_commission_id, reversal_reason, created_at)
            values (p_invoice_id, s.item, v_inv.customer_id, s.beneficiary, s.tier::commission_tier, s.product_type,
              round(r.line_amount * o_amount / r.commission_amount, 2), coalesce(s.rate, 0), o_amount, 'earned',
              r.invoice_paid_date, 'instalment', r.id, p_reason, clock_timestamp());
            v_wrote := v_wrote + 1;
          end if;
          v_need := round(v_need + o_amount, 2);
          return next;
        end loop;
        -- Nothing left to give back against: record it once for review, never as
        -- a positive row.
        if v_need < 0 and not p_dry_run and not exists (
             select 1 from public.audit_logs al
              where al.table_name = 'invoices' and al.record_id = p_invoice_id
                and al.action = 'instalment_commission_review_required'
                and al.new_data->>'referrer' = s.beneficiary::text and al.new_data->>'tier' = s.tier
                and al.new_data->>'product_type' is not distinct from s.product_type
                and al.new_data->>'invoice_item_id' is not distinct from s.item::text
                and (al.new_data->>'left_over')::numeric = v_need) then
          perform public.write_audit_ex('invoices', p_invoice_id, 'instalment_commission_review_required', null,
            jsonb_build_object('invoice_no', v_inv.invoice_no, 'referrer', s.beneficiary, 'tier', s.tier,
                               'product_type', s.product_type, 'invoice_item_id', s.item,
                               'left_over', v_need), 'commission', p_reason, v_inv.store_id);
        end if;
      end if;
    end loop;
  end if;

  -- ---------- affiliate: earned amounts, per beneficiary / tier / type / line ----------
  -- (A cancelled or refunded invoice was squared above.)
  for s in
    with t as (select t.beneficiary, t.tier, t.product_type, t.invoice_item_id, t.rate, t.base, t.amount
                 from jsonb_to_recordset(v_targets) as t(ledger text, beneficiary uuid, tier text, product_type text,
                        invoice_item_id uuid, status text, rate numeric, base numeric, amount numeric)
                where t.ledger = 'affiliate' and t.status = 'earned'),
         held as (select c.referrer_customer_id as beneficiary, c.tier::text as tier, c.product_type, c.invoice_item_id,
                      max(c.rate) as rate, sum(c.line_amount) as base, sum(c.commission_amount) as amount
                 from public.commissions c
                where c.invoice_id = p_invoice_id and c.earning_basis = 'instalment' and c.status in ('earned','paid')
                group by 1, 2, 3, 4)
    select coalesce(t.beneficiary, held.beneficiary) as beneficiary, coalesce(t.tier, held.tier) as tier,
           coalesce(t.product_type, held.product_type) as product_type,
           coalesce(t.invoice_item_id, held.invoice_item_id) as item,
           coalesce(t.rate, held.rate) as rate,
           round(coalesce(t.base, 0) - coalesce(held.base, 0), 2) as base_delta,
           round(coalesce(t.amount, 0) - coalesce(held.amount, 0), 2) as delta
      from t full join held
        on held.beneficiary = t.beneficiary and held.tier = t.tier
       and held.product_type is not distinct from t.product_type
       and held.invoice_item_id is not distinct from t.invoice_item_id
     where not v_closed
     order by 1, 2, 3, 4
  loop
    if s.delta = 0 then continue; end if;
    if s.delta > 0 and not v_grow then continue; end if;
    v_need := -s.delta;
    -- Money left while the invoice is still being paid: what is unpaid on the
    -- part-payment rows for this key is taken back where it stands, newest
    -- first: a row nothing was paid against and no larger than what is left is
    -- reversed; otherwise its unpaid part is taken back by a linked negative row
    -- in the row's own month. Only what was already paid out is taken back as a
    -- new row today. A settlement close instead appends one negative row,
    -- because settlement then pays the full amount to the same people in the
    -- settlement month.
    if s.delta < 0 and v_active then
      for r in select c.id, c.commission_amount, c.line_amount, c.invoice_paid_date,
                      c.status::text = 'earned' and c.payout_id is null
                        and not exists (select 1 from public.commission_payout_allocations pa where pa.commission_id = c.id)
                        and not exists (select 1 from public.commissions adj where adj.adjusts_commission_id = c.id
                                         and adj.status in ('earned','paid')) as untouched,
                      public.commission_unpaid_amount(c.id) as unpaid
                 from public.commissions c
                where c.invoice_id = p_invoice_id and c.earning_basis = 'instalment' and c.status in ('earned','paid')
                  and c.commission_amount > 0
                  and c.referrer_customer_id = s.beneficiary and c.tier::text = s.tier
                  and c.product_type is not distinct from s.product_type
                  and c.invoice_item_id is not distinct from s.item
                order by c.invoice_paid_date desc, c.created_at desc, c.id desc loop
        exit when v_need <= 0;
        continue when r.unpaid <= 0;
        o_ledger := 'affiliate'; o_beneficiary := s.beneficiary; o_tier := s.tier; o_product_type := s.product_type;
        o_item := s.item; o_status := 'earned'; o_date := r.invoice_paid_date;
        o_amount := -least(r.unpaid, v_need);
        if not p_dry_run then perform public.commission_write_locks();
          if r.untouched and r.commission_amount <= v_need then
            update public.commissions set status = 'reversed', reversed_at = now(), reversal_reason = p_reason
             where id = r.id;
          else
            insert into public.commissions(invoice_id, invoice_item_id, buyer_customer_id, referrer_customer_id, tier,
              product_type, line_amount, rate, commission_amount, status, invoice_paid_date, earning_basis,
              adjusts_commission_id, reversal_reason, created_at)
            values (p_invoice_id, s.item, v_inv.customer_id, s.beneficiary, s.tier::commission_tier, s.product_type,
              round(r.line_amount * o_amount / r.commission_amount, 2), coalesce(s.rate, 0), o_amount, 'earned',
              r.invoice_paid_date, 'instalment', r.id, p_reason, clock_timestamp());
          end if;
          v_wrote := v_wrote + 1;
        end if;
        v_need := round(v_need + o_amount, 2);
        return next;
      end loop;
    end if;
    if s.delta > 0 or v_need > 0 then
      o_ledger := 'affiliate'; o_beneficiary := s.beneficiary; o_tier := s.tier; o_product_type := s.product_type;
      o_item := s.item; o_status := 'earned'; o_date := v_date;
      o_amount := case when s.delta > 0 then s.delta else -v_need end;
      if not p_dry_run then perform public.commission_write_locks();
        insert into public.commissions(invoice_id, invoice_item_id, buyer_customer_id, referrer_customer_id, tier,
          product_type, line_amount, rate, commission_amount, status, invoice_paid_date, earning_basis,
          reversal_reason, created_at)
        values (p_invoice_id, s.item, v_inv.customer_id, s.beneficiary, s.tier::commission_tier, s.product_type,
          case when s.delta > 0 then s.base_delta
               when s.delta <> 0 then round(s.base_delta * v_need / -s.delta, 2) else 0 end,
          coalesce(s.rate, 0), o_amount, 'earned', v_date, 'instalment',
          -- A take-back of commission already paid out, while the invoice is still
          -- being paid: it stands where it is recovered (a cancellation later does
          -- not move it). A settlement close row carries no marker.
          case when s.delta < 0 and v_active then 'Paid-out part-payment commission taken back: ' || coalesce(p_reason, '') end,
          clock_timestamp());
        v_wrote := v_wrote + 1;
      end if;
      return next;
    end if;
  end loop;

  -- ---------- affiliate: blocked rows are information only; replaced when changed ----------
  if v_grow or not v_active then
    select string_agg(format('%s|%s|%s|%s|%s', c.referrer_customer_id, c.tier, c.product_type, c.invoice_item_id, c.commission_amount),
                      ',' order by c.referrer_customer_id, c.tier, c.product_type, c.invoice_item_id, c.commission_amount)
      into v_blocked_now
      from public.commissions c
     where c.invoice_id = p_invoice_id and c.earning_basis = 'instalment' and c.status = 'blocked';
    select string_agg(format('%s|%s|%s|%s|%s', t.beneficiary, t.tier, t.product_type, t.invoice_item_id, t.amount),
                      ',' order by t.beneficiary, t.tier, t.product_type, t.invoice_item_id, t.amount)
      into v_blocked_want
      from jsonb_to_recordset(v_targets) as t(ledger text, beneficiary uuid, tier text, product_type text,
             invoice_item_id uuid, status text, amount numeric)
     where t.ledger = 'affiliate' and t.status = 'blocked' and t.amount > 0;
    if v_blocked_now is distinct from v_blocked_want then
      if not p_dry_run then perform public.commission_write_locks();
        update public.commissions c set status = 'reversed', reversed_at = now(), reversal_reason = p_reason
         where c.invoice_id = p_invoice_id and c.earning_basis = 'instalment' and c.status = 'blocked';
        insert into public.commissions(invoice_id, invoice_item_id, buyer_customer_id, referrer_customer_id, tier,
          product_type, line_amount, rate, commission_amount, status, block_reason, invoice_paid_date, earning_basis, created_at)
        select p_invoice_id, t.invoice_item_id, v_inv.customer_id, t.beneficiary, t.tier::commission_tier, t.product_type,
               t.base, t.rate, t.amount, 'blocked', t.block_reason, v_date, 'instalment', clock_timestamp()
          from jsonb_to_recordset(v_targets) as t(ledger text, beneficiary uuid, tier text, product_type text,
                 invoice_item_id uuid, status text, rate numeric, base numeric, amount numeric, block_reason text)
         where t.ledger = 'affiliate' and t.status = 'blocked' and t.amount > 0;
        v_wrote := v_wrote + 1;
      end if;
      for s in select t.beneficiary, t.tier, t.product_type, t.invoice_item_id, t.amount
                 from jsonb_to_recordset(v_targets) as t(ledger text, beneficiary uuid, tier text, product_type text,
                        invoice_item_id uuid, status text, amount numeric)
                where t.ledger = 'affiliate' and t.status = 'blocked' and t.amount > 0 loop
        o_ledger := 'affiliate'; o_beneficiary := s.beneficiary; o_tier := s.tier; o_product_type := s.product_type;
        o_item := s.invoice_item_id; o_status := 'blocked'; o_amount := s.amount; o_date := v_date;
        return next;
      end loop;
    end if;
  end if;

  if v_wrote > 0 then
    perform public.write_audit_ex('invoices', p_invoice_id, 'instalment_commission_synced', null,
      jsonb_build_object('invoice_no', v_inv.invoice_no, 'credit_date', v_date,
                         'staff_change', v_staff_delta, 'rows', v_wrote),
      'commission', p_reason, v_inv.store_id);
  end if;
end $function$
$b4$,
$b5$CREATE OR REPLACE FUNCTION public.affiliate_rules_info()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 490 (3 Nov 2026): what the Rules and regulations page shows, read live,
  -- for anyone (the page is the affiliate terms the sign-up page links to):
  -- the four commission rates; the products in use by commission type, names
  -- only; the machines sold or rented and what they earn as (489), with the
  -- day that rule began. Nothing else: no price, cost, supplier, SKU or stock.
  select jsonb_build_object(
    'rates', (select jsonb_build_object(
                       'tier1_own', a.commission_tier1_own_rate, 'tier1_third', a.commission_tier1_third_rate,
                       'tier2_own', a.commission_tier2_own_rate, 'tier2_third', a.commission_tier2_third_rate)
                from public.app_settings a where a.id = true),
    'machines_from', (select (a.machine_commission_from at time zone 'Asia/Singapore')::date
                        from public.app_settings a where a.id = true),
    'products', (select jsonb_build_object(
                          'own', coalesce(jsonb_agg(x.name order by lower(x.name), x.name) filter (where x.t = 'own'), '[]'::jsonb),
                          'third_party', coalesce(jsonb_agg(x.name order by lower(x.name), x.name) filter (where x.t = 'third_party'), '[]'::jsonb),
                          'no_commission', coalesce(jsonb_agg(x.name order by lower(x.name), x.name) filter (where x.t = 'no_commission'), '[]'::jsonb))
                   from (select btrim(p.name) as name, p.product_type::text as t from public.products p
                          where p.is_active is true and p.deleted_at is null and btrim(p.name) <> '') x),
    'machines', (select coalesce(jsonb_agg(jsonb_build_object(
                          'name', btrim(s.name),
                          'earns', case when a.machine_commission_from is null then 'own'
                                        else coalesce(m.product_type::text, 'own') end)
                        order by lower(btrim(s.name)), s.name), '[]'::jsonb)
                   from public.special_products s
                   left join public.products m on m.id = s.product_id
                   cross join public.app_settings a
                  where a.id = true and s.is_active is true and s.deleted_at is null and btrim(s.name) <> ''))
$function$
$b5$,
$b6$CREATE OR REPLACE FUNCTION public.save_product(p_id uuid, p_fields jsonb, p_category_ids uuid[] DEFAULT NULL::uuid[], p_supplier_ids uuid[] DEFAULT NULL::uuid[])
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
                                   supplier_name, default_cost_price, is_active)
      values (v_new.name, v_new.sku, v_new.product_type, v_new.category, v_new.brand, v_new.brand_id, v_new.uom,
              v_new.barcode, v_new.description, v_new.supplier_name, v_new.default_cost_price, v_new.is_active)
      returning id into v_id;
    else
      update public.products
         set name = v_new.name, sku = v_new.sku, product_type = v_new.product_type, category = v_new.category,
             brand = v_new.brand, brand_id = v_new.brand_id, uom = v_new.uom, barcode = v_new.barcode,
             description = v_new.description, supplier_name = v_new.supplier_name,
             default_cost_price = v_new.default_cost_price, is_active = v_new.is_active, updated_at = now()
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
end $function$
$b6$];
  c_helper constant text := 'product_affiliate_commission_kind(product_type,boolean)';
  c_helper_md5 constant text := 'e047a667b3f0c710ed3d961917f6aa25';
  c_helper_acl constant text := 'postgres=X/postgres';
  c_col constant text := 'boolean true false';
  c_con constant text := 'CHECK ((NOT (no_affiliate_commission AND (product_type = ''no_commission''::product_type))))';
  v_path text := current_setting('search_path');
  v_lock text := current_setting('lock_timeout');
  v_fn regprocedure; v_has_col boolean; v_n int; v_bad text; v_fp text; i int;
begin
  perform set_config('search_path', 'public', true);
  perform set_config('lock_timeout', '5s', true);
  v_fn := to_regprocedure('public.' || c_helper);
  v_has_col := exists (select 1 from pg_attribute a where a.attrelid = 'public.products'::regclass
                        and a.attname = 'no_affiliate_commission' and not a.attisdropped);
  select count(*) into v_n from generate_subscripts(c_sigs, 1) k
   where md5(pg_get_functiondef(to_regprocedure('public.' || c_sigs[k]))) = c_after[k];
  if v_fn is null and not v_has_col and v_n = 0 then
    raise exception 'undo 551: 551 is not in on this database (no helper, no column, no function of 551''s); nothing was changed.'; end if;
  if v_fn is null or not v_has_col or v_n <> cardinality(c_sigs) then
    raise exception 'undo 551: only part of 551 is there (helper %, column %, % of % functions); re-read them first. Nothing was changed.',
      case when v_fn is null then 'missing' else 'there' end, case when v_has_col then 'there' else 'missing' end,
      v_n, cardinality(c_sigs); end if;
  for i in 1 .. cardinality(c_sigs) loop
    if (select coalesce(string_agg(x::text, ',' order by x::text), '') from pg_proc p, unnest(p.proacl) x
         where p.oid = to_regprocedure('public.' || c_sigs[i])) is distinct from c_acl[i] then
      raise exception 'undo 551: the grants of public.% are not 551''s. Nothing was changed.', c_sigs[i]; end if;
  end loop;
  for i in 1 .. cardinality(c_before_defs) loop
    if md5(c_before_defs[i]) <> c_before[i] then
      raise exception 'undo 551: the text kept for public.% is not the one before 551. Nothing was changed.', c_sigs[i]; end if;
  end loop;
  if md5(pg_get_functiondef(v_fn)) <> c_helper_md5
     or (select coalesce(string_agg(x::text, ',' order by x::text), '') from pg_proc p, unnest(p.proacl) x where p.oid = v_fn) is distinct from c_helper_acl
     or (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'product_affiliate_commission_kind') <> 1 then
    raise exception 'undo 551: public.% is not 551''s; a later change must be undone first. Nothing was changed.', c_helper; end if;
  if (select format_type(a.atttypid, a.atttypmod) || ' ' || a.attnotnull || ' ' || pg_get_expr(d.adbin, d.adrelid)
        from pg_attribute a join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
       where a.attrelid = 'public.products'::regclass and a.attname = 'no_affiliate_commission') is distinct from c_col
     or (select pg_get_constraintdef(k.oid) from pg_constraint k where k.conrelid = 'public.products'::regclass
          and k.conname = 'products_no_affiliate_commission_own_or_third_party') is distinct from c_con then
    raise exception 'undo 551: products.no_affiliate_commission or its check is not as 551 made it; re-read them first. Nothing was changed.'; end if;
  -- Nothing but 551's functions reads the column or calls the helper.
  select string_agg(p.oid::regprocedure::text, ', ' order by p.oid::regprocedure::text) into v_bad
    from pg_proc p
   where p.pronamespace not in ('pg_catalog'::regnamespace, 'information_schema'::regnamespace)
     and p.pronamespace::regnamespace::text !~ '^pg_temp'
     and (p.prosrc ~ 'no_affiliate_commission' or p.prosrc ~ 'product_affiliate_commission_kind')
     and p.oid <> v_fn
     and p.oid <> all (select to_regprocedure('public.' || s) from unnest(c_sigs) s);
  if v_bad is not null then
    raise exception 'undo 551: other functions read products.no_affiliate_commission or call the helper (%); undo them first. Nothing was changed.', v_bad; end if;
  if exists (select 1 from pg_depend d
              where d.refobjid = 'public.products'::regclass
                and d.refobjsubid = (select a.attnum from pg_attribute a where a.attrelid = 'public.products'::regclass
                                      and a.attname = 'no_affiliate_commission')
                and not (d.classid = 'pg_constraint'::regclass
                         and d.objid = (select k.oid from pg_constraint k where k.conrelid = 'public.products'::regclass
                                         and k.conname = 'products_no_affiliate_commission_own_or_third_party'))
                and not (d.classid = 'pg_attrdef'::regclass))
     or exists (select 1 from pg_depend d where d.refobjid = v_fn and d.deptype <> 'p') then
    raise exception 'undo 551: an object depends on products.no_affiliate_commission or on the helper; re-read it first. Nothing was changed.'; end if;

  select count(*) into v_n from public.products p where p.no_affiliate_commission;
  raise notice 'undo 551: % product(s) had No commission for affiliates on; they earn by their type again on new sales (lines already kept stay as kept).', v_n;
  for i in 1 .. cardinality(c_before_defs) loop
    execute c_before_defs[i];
  end loop;
  execute format('drop function public.%s', c_helper);
  alter table public.products drop constraint products_no_affiliate_commission_own_or_third_party;
  alter table public.products drop column no_affiliate_commission;

  for i in 1 .. cardinality(c_sigs) loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_sigs[i]))) <> c_before[i]
       or (select coalesce(string_agg(x::text, ',' order by x::text), '') from pg_proc p, unnest(p.proacl) x
            where p.oid = to_regprocedure('public.' || c_sigs[i])) is distinct from c_acl[i] then
      raise exception 'undo 551: public.% is not back as it was', c_sigs[i]; end if;
  end loop;
  if to_regprocedure('public.' || c_helper) is not null
     or exists (select 1 from pg_attribute a where a.attrelid = 'public.products'::regclass
                 and a.attname = 'no_affiliate_commission' and not a.attisdropped) then
    raise exception 'undo 551: something of 551 is still there after removing it'; end if;
  select md5(string_agg(md5(pg_get_functiondef(p.oid)), '' order by p.oid::regprocedure::text)) || '/' || count(*) into v_fp
    from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f';
  if v_fp is distinct from c_fp_before then
    raise notice 'undo 551: the function fingerprint is now % (before 551 it was %): something else changed since 551.', v_fp, c_fp_before; end if;
  perform set_config('lock_timeout', v_lock, true);
  perform set_config('search_path', v_path, true);
  perform pg_notify('pgrst', 'reload schema');
end $undo$;
