-- 552_owner_repair_keeps_rates_and_leaderboard_needs_a_proven_login.sql
--
-- THE OWNER'S REPAIR WORKS ON A SALE THAT EARNED NO ROW (ITS RATES ARE KEPT WITH ITS KINDS), AND THE
-- LEADERBOARDS RANK A RECORD ONLY THROUGH A PORTAL LOGIN WHOSE LINK TO IT IS PROVEN
--
--   Two findings of the audit (3 Dec 2026), the Owner: "make necessary changes and go live". The
--   function fingerprint pinned below is production's after 551 v2 (head 20261203072812, read with
--   plan-backup/affiliate_rules_489/e2e493/fingerprint.sql). If production differs when this is
--   applied, it refuses and changes nothing.
--   (The number 552 is this file's name and its errors' prefix; if it changes at commit, change it
--   here, in the 552 comments inside the functions (and so their AFTER md5s, also in
--   scripts/commissions/undo-552.sql and in the suite), and in the suite's name.)
--
-- 1. THE OWNER'S REPAIR (the audit's Low on 551 v2)
--
--   WHAT WAS WRONG: 551 v2 keeps the line kinds of a sale that earned no commission row (every
--   earning line switched to No commission for affiliates, or a service) when its money comes in,
--   but not its rates (535 kept them only with a row). The Owner's repair
--   (invoice_commission_correction_apply, behind correct_invoice_commission_basis and its preview)
--   refused every invoice with no kept rates ("This invoice has earned no affiliate commission yet,
--   so it keeps no rates or line kinds to correct."), which was no longer true of such a sale: its
--   kinds are kept. So the Owner could not set its line back to own.
--
--   WHAT THIS DOES:
--   * earn_invoice_commission and sync_instalment_commissions keep the rates at the same moment as
--     551 v2 keeps the kinds of a sale that earns no row (its money in, its Tier 1 affiliate there):
--     invoice_affiliate_rates_for, i.e. the settings of the day the money came in, kept once
--     (record_invoice_affiliate_rates, 535's rules). The part-payment path also keeps them where
--     the kinds were kept before 552 and the rates were not. Never before money is in; a dry run
--     keeps nothing (both as 551 v2 has it).
--   * invoice_commission_correction_apply (the safety net for sales kept before 552): an invoice
--     that keeps its kinds and no rates has its rates kept at the correction (the settings of
--     then; invoice_affiliate_rates_for), then is corrected as any other; its answer says
--     "rates_kept_now": true. Its kinds were kept when its money came in, so this is never before.
--     The preview undoes it with the rest. The refusal stays for an invoice that keeps neither,
--     where its words are true again: it has earned no affiliate commission and keeps no rates or
--     line kinds.
--   * invoice_commission_kept_basis (the window): such an invoice shows the rates a correction
--     would keep (rates not null, so the window offers the preview) and "rates_kept": false. Every
--     other answer is as before, key for key.
--   Commission rows: as before for every invoice; only rates are now kept where 551 v2 kept kinds.
--
-- 2. L22 (the audit's Low on 550)
--
--   WHAT WAS WRONG: affiliate_leaderboard_rows counted any claimed portal login on a record
--   (has_login, verified, eligible) without asking whether the login's link to the record is proven
--   (affiliate_login_link_proof, 508). A stranger's verified login on someone's record (508's phone
--   match) got that record ranked.
--   WHAT THIS DOES: has_login, verified and eligible count a claimed login only when
--   affiliate_login_link_proof(login, record) is not null. The staff panel's JSON is unchanged, key
--   for key: such a record reads has_login false, verified false (no portal login), and is not
--   ranked. The portal's own viewer check (508) is unchanged.
--
-- WHAT THIS LEAVES ALONE: every other function, table and row; 535's and 538's keep points with a
--   row; the refusal's words.
--
-- GO-LIVE: after 551 v2 (it refuses before it). No page change is needed: the correction window
--   reads rates as before (now present for such an invoice), and ignores rates_kept.
--
-- UNDO: scripts/commissions/undo-552.sql (it refuses unless every function is exactly 552's): puts
--   the five functions back exactly. Rates kept by 552 stay kept (they are 535's rates of the day the
--   money came in). Run it BEFORE any older UNDO.
--
-- NO SELF-TEST INSIDE; the suite is scripts/commissions/tests/owner-repair-and-leaderboard-proof-552.sql.
--
-- BEFORE -> AFTER
--   function fingerprint (plan-backup/affiliate_rules_489/e2e493/fingerprint.sql)
--     e24d9a807f9e1d5811e2ef1a75958908/1489 -> 24d8db00a528b9e363869f348366f946/1489
-- md5 of pg_get_functiondef, BEFORE (production after 551 v2) -> AFTER:
--   earn_invoice_commission(uuid)                                  99ea111fc93636833322ee840326cfd5 -> 661cb32323f32b258f20f7f0998a6322
--   sync_instalment_commissions(uuid,text,date,boolean,boolean)    fe5fd38ab47512c969378222494e10ba -> ff77dfc873339d5e57e0415d725844ac
--   invoice_commission_correction_apply(uuid,jsonb,jsonb,text)     7eef1a9a0af66041c3c9fda94a168f09 -> e906c1fcba48cce6e6f8d78261bdb8f7
--   invoice_commission_kept_basis(uuid)                            2f3325ff43bb4c53c3bdd3f92ebbfd82 -> 1c8a30d33132f972753c834b6ae20e95
--   affiliate_leaderboard_rows(text,uuid)                          c6de9492dce9b68f532e95cbcd06f143 -> 761bbe811ba7599ceb96f18ee324ac19
-- RELIED ON, NOT CHANGED (production after 551 v2; also inside the fingerprint):
--   record_invoice_affiliate_rates(uuid,numeric,numeric,numeric,numeric)       ae5132e23be0b0acbdec3d92e500bd4c
--   invoice_affiliate_rates_for(uuid)                                          64e6ed85a8f169477fc85bd8452da453
--   record_invoice_line_kinds(uuid,jsonb)                                      125d4d8fd4311f4b6683e73a99f03425
--   invoice_line_kinds_for(uuid)                                               fe7f8fe772f57f5dfdc663ac8d6ecdf1
--   invoice_has_unkept_line_kinds(uuid)                                        c290de63f7dafbee0ac84cfd7c3260a8
--   correct_invoice_commission_basis(uuid,jsonb,jsonb,text,uuid)               f560f212591e2e2a90d4f807009c0aa5
--   preview_invoice_commission_correction(uuid,jsonb,jsonb)                    2f7079eeeebd029bbdd90d0a6c7bc87f
--   reconcile_invoice_commissions(uuid,text)                                   5f1f36758eea264448e84d760b7131e5
--   invoice_instalment_commission_targets(uuid)                                9d5ddfddcf738d03232b67c3009fe62b
--   affiliate_login_link_proof(uuid,uuid)                                      99106be1c895e24c850f0dab118593ac
--   affiliate_portal_leaderboard(text)                                         26d56b39f94ad1a79fc29514b88725ab
--   affiliate_leaderboard_staff(text)                                          df195045f17858ab820861e58453d809
--   product_affiliate_commission_kind(product_type,boolean)                    e047a667b3f0c710ed3d961917f6aa25
--
-- One transaction with its history row, by the usual wrapper; nothing else is written.

do $mig$
declare
  c_fp_before constant text := 'e24d9a807f9e1d5811e2ef1a75958908/1489';
  c_fp_after constant text := '24d8db00a528b9e363869f348366f946/1489';
  c_relied constant text[] := array[
    'record_invoice_affiliate_rates(uuid,numeric,numeric,numeric,numeric)',
    'invoice_affiliate_rates_for(uuid)',
    'record_invoice_line_kinds(uuid,jsonb)',
    'invoice_line_kinds_for(uuid)',
    'invoice_has_unkept_line_kinds(uuid)',
    'correct_invoice_commission_basis(uuid,jsonb,jsonb,text,uuid)',
    'preview_invoice_commission_correction(uuid,jsonb,jsonb)',
    'reconcile_invoice_commissions(uuid,text)',
    'invoice_instalment_commission_targets(uuid)',
    'affiliate_login_link_proof(uuid,uuid)',
    'affiliate_portal_leaderboard(text)',
    'affiliate_leaderboard_staff(text)',
    'product_affiliate_commission_kind(product_type,boolean)'];
  c_relied_md5 constant text[] := array[
    'ae5132e23be0b0acbdec3d92e500bd4c',
    '64e6ed85a8f169477fc85bd8452da453',
    '125d4d8fd4311f4b6683e73a99f03425',
    'fe7f8fe772f57f5dfdc663ac8d6ecdf1',
    'c290de63f7dafbee0ac84cfd7c3260a8',
    'f560f212591e2e2a90d4f807009c0aa5',
    '2f7079eeeebd029bbdd90d0a6c7bc87f',
    '5f1f36758eea264448e84d760b7131e5',
    '9d5ddfddcf738d03232b67c3009fe62b',
    '99106be1c895e24c850f0dab118593ac',
    '26d56b39f94ad1a79fc29514b88725ab',
    'df195045f17858ab820861e58453d809',
    'e047a667b3f0c710ed3d961917f6aa25'];
  -- The five functions replaced, in the order they are made: BEFORE and AFTER md5s, grants (kept).
  c_sigs constant text[] := array[
    'earn_invoice_commission(uuid)',
    'sync_instalment_commissions(uuid,text,date,boolean,boolean)',
    'invoice_commission_correction_apply(uuid,jsonb,jsonb,text)',
    'invoice_commission_kept_basis(uuid)',
    'affiliate_leaderboard_rows(text,uuid)'];
  c_before constant text[] := array[
    '99ea111fc93636833322ee840326cfd5',
    'fe5fd38ab47512c969378222494e10ba',
    '7eef1a9a0af66041c3c9fda94a168f09',
    '2f3325ff43bb4c53c3bdd3f92ebbfd82',
    'c6de9492dce9b68f532e95cbcd06f143'];
  c_after constant text[] := array[
    '661cb32323f32b258f20f7f0998a6322',
    'ff77dfc873339d5e57e0415d725844ac',
    'e906c1fcba48cce6e6f8d78261bdb8f7',
    '1c8a30d33132f972753c834b6ae20e95',
    '761bbe811ba7599ceb96f18ee324ac19'];
  c_acl constant text[] := array[
    'postgres=X/postgres,service_role=X/postgres',
    'postgres=X/postgres,service_role=X/postgres',
    'postgres=X/postgres',
    'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
    'postgres=X/postgres,service_role=X/postgres'];
  c_defs constant text[] := array[
$d1$CREATE OR REPLACE FUNCTION public.earn_invoice_commission(p_invoice_id uuid)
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
    and not (v_machine_new and ii.line_kind in ('special_product','rental') and k538.kind = 'third_party')
    -- 551 (the Owner, 3 Dec 2026): a no-commission line of a third-party product (or, from the
    -- cut-off, of a third-party machine), as one switched to No commission for affiliates is, stays
    -- out as a third-party line: its type is unchanged, so the other lines' share is as without it.
    and not (ii.line_kind = 'product' and k538.kind = 'no_commission'
             and exists (select 1 from public.products p551
                          where p551.id = ii.product_id and p551.product_type = 'third_party'))
    and not (v_machine_new and ii.line_kind in ('special_product','rental') and k538.kind = 'no_commission'
             and exists (select 1 from public.special_products s551 join public.products m551 on m551.id = s551.product_id
                          where s551.id = ii.special_product_id and m551.product_type = 'third_party'));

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
  elsif v_inv.status::text in ('paid', 'completed_foc', 'cancellation_requested', 'refund_requested')
        and not public.invoice_instalment_commission_active(p_invoice_id) then
    -- 551 (the Owner, 3 Dec 2026; the audit's pre-check of 551): no row came out (every earning
    -- line earns no commission: a product switched to No commission for affiliates, a service),
    -- yet the invoice has its affiliate and is settled: its kinds are kept all the same, at this
    -- same moment, so switching a product later never changes this sale. Never before the money
    -- is in: not while it is unpaid or part-paid (the part payment keeps them in
    -- sync_instalment_commissions).
    -- 552 (the audit, 3 Dec 2026): and the rates it was worked out at (535's, the settings of the day
    -- the money came in), so the Owner's repair can set a kind back; kept once, as 535 keeps them.
    perform public.record_invoice_affiliate_rates(p_invoice_id, v_rate_t1_own, v_rate_t1_third,
      v_rate_t2_own, v_rate_t2_third);
    perform public.record_invoice_line_kinds(p_invoice_id, v538_kinds);
  end if;
  perform public.write_audit('commissions', p_invoice_id, 'commission_calculated', null,
    jsonb_build_object('invoice_no', v_inv.invoice_no, 'tier1', v_tier1, 'tier2', v_tier2));
end; $function$
$d1$,
$d2$CREATE OR REPLACE FUNCTION public.sync_instalment_commissions(p_invoice_id uuid, p_reason text, p_credit_date date DEFAULT NULL::date, p_dry_run boolean DEFAULT false, p_register boolean DEFAULT NULL::boolean)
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
  -- 551 (the Owner, 3 Dec 2026; the audit's pre-check of 551): no affiliate target came out (every
  -- earning line earns no commission: a product switched to No commission for affiliates, a
  -- service), yet money is in (as the targets count it) and the invoice has its Tier 1 affiliate,
  -- found as earn_invoice_commission finds it: every line's kind is kept all the same, at this
  -- same moment, so switching a product later never changes this sale. Rates are kept as before,
  -- with the first affiliate target. A dry run keeps nothing; nothing is kept before money is in.
  elsif not p_dry_run and v_active
        and coalesce(public.invoice_commission_basis(p_invoice_id), 0) > 0
        -- 552: or the kinds are kept and the rates are not (kept so before 552)
        and (public.invoice_has_unkept_line_kinds(p_invoice_id)
             or not exists (select 1 from public.invoice_affiliate_rates k552 where k552.invoice_id = p_invoice_id))
        and (case when v_inv.affiliate_selection_explicit and v_inv.affiliate_id is null then null
                  when v_inv.affiliate_id is not null
                    then (select a551.customer_id from public.customer_affiliates a551 where a551.id = v_inv.affiliate_id)
                  else (select r551.tier1 from public.customer_referrers(v_inv.customer_id) r551) end)
            is distinct from coalesce(v_inv.customer_id, '00000000-0000-0000-0000-000000000000'::uuid)
        and (case when v_inv.affiliate_selection_explicit and v_inv.affiliate_id is null then null
                  when v_inv.affiliate_id is not null
                    then (select a551.customer_id from public.customer_affiliates a551 where a551.id = v_inv.affiliate_id)
                  else (select r551.tier1 from public.customer_referrers(v_inv.customer_id) r551) end) is not null then
    -- 552 (the audit, 3 Dec 2026): the rates too (535's: the settings of the day the money came in),
    -- kept once, so the Owner's repair can set a kind back.
    perform public.record_invoice_affiliate_rates(p_invoice_id, r552.tier1_own, r552.tier1_third,
              r552.tier2_own, r552.tier2_third)
       from public.invoice_affiliate_rates_for(p_invoice_id) r552;
    perform public.record_invoice_line_kinds(p_invoice_id, null);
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
$d2$,
$d3$CREATE OR REPLACE FUNCTION public.invoice_commission_correction_apply(p_invoice_id uuid, p_rates jsonb, p_kinds jsonb, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare
  v_inv public.invoices%rowtype; v_old_rates jsonb; v_new_rates jsonb; v_old_kinds jsonb; v_new_kinds jsonb;
  v_before jsonb; v_after jsonb; r record; e record; v numeric;
  v552_kept_now boolean := false;
begin
  -- 538 (security audit of 17 Nov 2026, M12; the user, 25 Nov 2026: "Owner repair, recorded"): an
  -- invoice's kept rates and line kinds corrected, and its commission worked out again the usual
  -- way (reconcile_invoice_commissions: anything paid out is netted, 410). Called by
  -- correct_invoice_commission_basis, and by preview_invoice_commission_correction, which undoes it.
  select * into v_inv from public.invoices where id = p_invoice_id for update;
  if not found then raise exception 'Invoice not found.'; end if;
  if not exists (select 1 from public.invoice_affiliate_rates k where k.invoice_id = p_invoice_id) then
    -- 552 (the audit, 3 Dec 2026): an invoice that keeps its line kinds and no rates (551 kept the
    -- kinds of a sale that earned no row, before 552 kept its rates too): its rates are kept now (535's
    -- invoice_affiliate_rates_for: the settings of now), then corrected as any other. Its kinds were
    -- kept when its money came in, so this is never before. A preview undoes it with the rest.
    if not exists (select 1 from public.invoice_line_commission_kinds k552 where k552.invoice_id = p_invoice_id) then
      raise exception 'This invoice has earned no affiliate commission yet, so it keeps no rates or line kinds to correct.'; end if;
    perform public.record_invoice_affiliate_rates(p_invoice_id, r552.tier1_own, r552.tier1_third, r552.tier2_own, r552.tier2_third)
       from public.invoice_affiliate_rates_for(p_invoice_id) r552;
    v552_kept_now := true;
  end if;
  -- A line added since the invoice last earned is kept first, as it is now.
  perform public.record_invoice_line_kinds(p_invoice_id, null);
  select jsonb_build_object('tier1_own', k.tier1_own_rate, 'tier1_third', k.tier1_third_rate,
                            'tier2_own', k.tier2_own_rate, 'tier2_third', k.tier2_third_rate)
    into v_old_rates from public.invoice_affiliate_rates k where k.invoice_id = p_invoice_id;
  select coalesce(jsonb_object_agg(k.invoice_item_id::text, k.kind), '{}'::jsonb) into v_old_kinds
    from public.invoice_line_commission_kinds k where k.invoice_id = p_invoice_id;
  v_new_rates := v_old_rates;
  for r in select x.key, x.value from jsonb_each(coalesce(p_rates, '{}'::jsonb)) x loop
    begin
      v := (r.value #>> '{}')::numeric;
    exception when others then
      v := null;
    end;
    if r.key not in ('tier1_own', 'tier1_third', 'tier2_own', 'tier2_third') or v is null or v < 0 or v > 100 then
      raise exception 'A rate is tier1_own, tier1_third, tier2_own or tier2_third, each a number from 0 to 100.'; end if;
    v_new_rates := v_new_rates || jsonb_build_object(r.key, v);
  end loop;
  v_new_kinds := v_old_kinds;
  for e in select x.invoice_item_id, x.kind
             from jsonb_to_recordset(case when jsonb_typeof(p_kinds) = 'array' then p_kinds else '[]'::jsonb end)
                  as x(invoice_item_id uuid, kind text) loop
    if e.invoice_item_id is null or not (v_old_kinds ? e.invoice_item_id::text) then
      raise exception 'That line is not on this invoice, or it is a package, a bundle or a late fee (they have no kind of their own).'; end if;
    if e.kind is null or e.kind not in ('own', 'third_party', 'no_commission') then
      raise exception 'A line''s kind is own, third_party or no_commission.'; end if;
    v_new_kinds := v_new_kinds || jsonb_build_object(e.invoice_item_id::text, e.kind);
  end loop;
  if v_new_rates = v_old_rates and v_new_kinds = v_old_kinds then
    raise exception 'Nothing would change: these are the rates and kinds this invoice keeps.'; end if;
  select jsonb_build_object('tier1', coalesce(sum(c.commission_amount) filter (where c.tier::text = 'tier1'), 0),
                            'tier2', coalesce(sum(c.commission_amount) filter (where c.tier::text = 'tier2'), 0))
    into v_before from public.commissions c where c.invoice_id = p_invoice_id and c.status::text in ('earned', 'paid');
  update public.invoice_affiliate_rates
     set tier1_own_rate = (v_new_rates ->> 'tier1_own')::numeric, tier1_third_rate = (v_new_rates ->> 'tier1_third')::numeric,
         tier2_own_rate = (v_new_rates ->> 'tier2_own')::numeric, tier2_third_rate = (v_new_rates ->> 'tier2_third')::numeric
   where invoice_id = p_invoice_id and v_new_rates is distinct from v_old_rates;
  update public.invoice_line_commission_kinds k
     set kind = v_new_kinds ->> k.invoice_item_id::text
   where k.invoice_id = p_invoice_id and k.kind is distinct from v_new_kinds ->> k.invoice_item_id::text;
  perform public.reconcile_invoice_commissions(p_invoice_id,
    'Commission rates or line kinds corrected by the Owner: ' || coalesce(p_reason, ''));
  select jsonb_build_object('tier1', coalesce(sum(c.commission_amount) filter (where c.tier::text = 'tier1'), 0),
                            'tier2', coalesce(sum(c.commission_amount) filter (where c.tier::text = 'tier2'), 0))
    into v_after from public.commissions c where c.invoice_id = p_invoice_id and c.status::text in ('earned', 'paid');
  return jsonb_build_object('invoice_no', v_inv.invoice_no,
    'old', jsonb_build_object('rates', v_old_rates, 'kinds', v_old_kinds),
    'new', jsonb_build_object('rates', v_new_rates, 'kinds', v_new_kinds),
    'before', v_before, 'after', v_after)
    -- 552: said only when the rates were kept by this correction
    || case when v552_kept_now then jsonb_build_object('rates_kept_now', true) else '{}'::jsonb end;
end $function$
$d3$,
$d4$CREATE OR REPLACE FUNCTION public.invoice_commission_kept_basis(p_invoice_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  -- 538 (security audit of 17 Nov 2026, M12; the user, 25 Nov 2026: "Owner repair, recorded"):
  -- for the Owner's correction window, an invoice's kept rates (none: it has not earned), each
  -- line's kind and whether it is kept, and its commission now per tier (earned and paid rows,
  -- adjustments included).
  perform public.require_active_staff();
  if public.current_user_role() is distinct from 'owner' then
    raise exception 'Only an Owner can correct an invoice''s kept commission rates or line kinds.' using errcode = '42501'; end if;
  return jsonb_build_object(
    -- 552 (the audit, 3 Dec 2026): an invoice that keeps its line kinds and no rates shows the rates a
    -- correction keeps for it (535's invoice_affiliate_rates_for: the settings now), and rates_kept false.
    'rates', coalesce((select jsonb_build_object('tier1_own', k.tier1_own_rate, 'tier1_third', k.tier1_third_rate,
                                        'tier2_own', k.tier2_own_rate, 'tier2_third', k.tier2_third_rate)
                from public.invoice_affiliate_rates k where k.invoice_id = p_invoice_id),
              (select jsonb_build_object('tier1_own', r552.tier1_own, 'tier1_third', r552.tier1_third,
                                         'tier2_own', r552.tier2_own, 'tier2_third', r552.tier2_third)
                 from public.invoice_affiliate_rates_for(p_invoice_id) r552
                where exists (select 1 from public.invoice_line_commission_kinds k552 where k552.invoice_id = p_invoice_id))),
    'lines', (select coalesce(jsonb_agg(jsonb_build_object('invoice_item_id', k.invoice_item_id,
                                 'name', coalesce(ii.item_name_snapshot, pr.name, ii.line_kind::text),
                                 'line_kind', ii.line_kind, 'kind', k.kind, 'kept', k.kept) order by ii.id), '[]'::jsonb)
                from public.invoice_line_kinds_for(p_invoice_id) k
                join public.invoice_items ii on ii.id = k.invoice_item_id
                left join public.products pr on pr.id = ii.product_id),
    'totals', (select jsonb_build_object('tier1', coalesce(sum(c.commission_amount) filter (where c.tier::text = 'tier1'), 0),
                                         'tier2', coalesce(sum(c.commission_amount) filter (where c.tier::text = 'tier2'), 0))
                 from public.commissions c where c.invoice_id = p_invoice_id and c.status::text in ('earned', 'paid')))
    || case when not exists (select 1 from public.invoice_affiliate_rates k where k.invoice_id = p_invoice_id)
                 and exists (select 1 from public.invoice_line_commission_kinds k552 where k552.invoice_id = p_invoice_id)
            then jsonb_build_object('rates_kept', false) else '{}'::jsonb end;
end $function$
$d4$,
$d5$CREATE OR REPLACE FUNCTION public.affiliate_leaderboard_rows(p_month text, p_viewer uuid DEFAULT NULL::uuid)
 RETURNS TABLE(customer_id uuid, full_name text, short_name text, affiliate boolean, has_login boolean, verified boolean, active boolean, hidden boolean, hidden_reason text, eligible boolean, commission_month numeric, commission_lifetime numeric, friends_month integer, friends_lifetime integer, rank_commission_month integer, rank_commission_lifetime integer, rank_friends_month integer, rank_friends_lifetime integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 550 (the Owner, 2 Dec 2026): the four leaderboards for the month p_month ('YYYY-MM', checked
  -- by the callers), one row per affiliate record (customer_affiliates, deleted ones too, marked
  -- affiliate = false) and for p_viewer when it has none.
  --   commission  Tier 1 + Tier 2 earned, exactly as the portal's Earnings page
  --               (affiliate_portal_earnings): commission_reporting_rows() with status earned or
  --               paid, summed; the month as its by_month 'total' (the month of the invoice's paid
  --               date, else of the row's created date); lifetime as its summary 'lifetime'.
  --   friends     Tier 1 friends counted in the month (affiliate_leaderboard_friend_facts); lifetime
  --               is every month's count added up (a friend counts in one month at most).
  --   active      the affiliate record not deleted, its status 'active', and its customer not deleted;
  --   has_login   a portal login (affiliate_accounts) whose status is 'claimed' (a 'disabled' login
  --               counts as none); verified: that login's email is verified;
  --               552 (the audit's L22, 3 Dec 2026): and only when the login's link to the record is
  --               proven (affiliate_login_link_proof, 508); an unproven login counts as none.
  --   eligible    active, has_login, the email verified, and not hidden by an Owner or Manager
  --               (affiliate_leaderboard_hidden).
  --   ranks       competition ranking (1, 2, 2, 4) by the figure, highest first, among the eligible
  --               with commission >= 300 or friends >= 3 in the month, and > 0 for lifetime; null
  --               for everyone else.
  with a as (
    select x.customer_id, bool_or(x.affiliate) as affiliate, bool_or(x.active) as active
      from (select ca.customer_id, ca.deleted_at is null as affiliate,
                   ca.deleted_at is null and ca.status = 'active' as active
              from public.customer_affiliates ca
            union all
            select p_viewer, false, false where p_viewer is not null) x
     group by x.customer_id
  ),
  cm as (
    select r.referrer_customer_id as customer_id,
           coalesce(sum(r.commission_amount), 0) as life,
           coalesce(sum(r.commission_amount)
                      filter (where to_char(date_trunc('month', coalesce(r.invoice_paid_date, r.created_at::date)),'YYYY-MM') = p_month), 0) as mon
      from public.commission_reporting_rows() r
     where r.status in ('earned', 'paid')
     group by r.referrer_customer_id
  ),
  fr as (
    select f.referrer_customer_id as customer_id,
           count(*) filter (where f.counted_month = p_month)::integer as mon,
           count(*)::integer as life
      from public.affiliate_leaderboard_friend_facts() f
     where f.counted_month is not null
     group by f.referrer_customer_id
  ),
  b as (
    select a.customer_id, c.full_name,
           public.affiliate_leaderboard_short_name(c.first_name, c.last_name, c.full_name) as short_name,
           a.affiliate, coalesce(pl.proven, false) as has_login,
           coalesce(pl.proven and acc.email_verified_at is not null, false) as verified,
           a.active and c.deleted_at is null as active, h.customer_id is not null as hidden, h.reason as hidden_reason,
           a.active and c.deleted_at is null and coalesce(pl.proven, false)
             and acc.email_verified_at is not null and h.customer_id is null as eligible,
           coalesce(cm.mon, 0) as cmon, coalesce(cm.life, 0) as clife,
           coalesce(fr.mon, 0) as fmon, coalesce(fr.life, 0) as flife
      from a
      join public.customers c on c.id = a.customer_id
      left join public.affiliate_accounts acc on acc.customer_id = a.customer_id
      -- 552: a claimed login whose link to this record is proven
      left join lateral (select acc.status = 'claimed'
                                and public.affiliate_login_link_proof(acc.auth_user_id, acc.customer_id) is not null as proven) pl on true
      left join public.affiliate_leaderboard_hidden h on h.customer_id = a.customer_id
      left join cm on cm.customer_id = a.customer_id
      left join fr on fr.customer_id = a.customer_id
  ),
  q as (
    select b.*, b.eligible and b.cmon >= 300 as q_cm, b.eligible and b.clife > 0 as q_cl,
           b.eligible and b.fmon >= 3 as q_fm, b.eligible and b.flife > 0 as q_fl
      from b
  )
  select q.customer_id, q.full_name, q.short_name, q.affiliate, q.has_login, q.verified, q.active, q.hidden,
         q.hidden_reason, q.eligible, q.cmon, q.clife, q.fmon, q.flife,
         case when q.q_cm then (rank() over (partition by q.q_cm order by q.cmon desc))::integer end,
         case when q.q_cl then (rank() over (partition by q.q_cl order by q.clife desc))::integer end,
         case when q.q_fm then (rank() over (partition by q.q_fm order by q.fmon desc))::integer end,
         case when q.q_fl then (rank() over (partition by q.q_fl order by q.flife desc))::integer end
    from q
$function$
$d5$];
  v_path text := current_setting('search_path');
  v_lock text := current_setting('lock_timeout');
  v_fp text; v_done int := 0; v_bad text := ''; i int;
begin
  perform set_config('search_path', 'public', true);
  perform set_config('lock_timeout', '5s', true);

  -- 1. Checks: nothing is changed before all of them pass.
  select md5(string_agg(md5(pg_get_functiondef(p.oid)), '' order by p.oid::regprocedure::text)) || '/' || count(*) into v_fp
    from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f';
  for i in 1 .. cardinality(c_sigs) loop
    if to_regprocedure('public.' || c_sigs[i]) is null then
      raise exception '552: public.% is missing. Nothing was changed.', c_sigs[i]; end if;
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_sigs[i]))) = c_after[i] then v_done := v_done + 1; end if;
  end loop;
  if v_fp = c_fp_after and v_done = cardinality(c_sigs) then
    raise exception '552 is already in on this database; nothing was changed.'; end if;
  if v_done > 0 then
    raise exception '552: part of it is there (% of % functions changed), but 552 is not in as made. Re-read them before applying; nothing was changed.',
      v_done, cardinality(c_sigs); end if;
  if v_fp is distinct from c_fp_before then
    raise exception '552: the functions are not production''s after 551 (fingerprint %, expected %). Nothing was changed.', v_fp, c_fp_before; end if;
  for i in 1 .. cardinality(c_sigs) loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_sigs[i]))) <> c_before[i] then
      raise exception '552: public.% is not the version this was tested against. Nothing was changed.', c_sigs[i]; end if;
    if (select coalesce(string_agg(x::text, ',' order by x::text), '') from pg_proc p, unnest(p.proacl) x
         where p.oid = to_regprocedure('public.' || c_sigs[i])) is distinct from c_acl[i] then
      raise exception '552: the grants of public.% are not the tested ones. Nothing was changed.', c_sigs[i]; end if;
  end loop;
  for i in 1 .. cardinality(c_relied) loop
    if to_regprocedure('public.' || c_relied[i]) is null
       or md5(pg_get_functiondef(to_regprocedure('public.' || c_relied[i]))) <> c_relied_md5[i] then
      raise exception '552: public.% is missing or not the version this was tested against. Nothing was changed.', c_relied[i]; end if;
  end loop;
  for i in 1 .. cardinality(c_defs) loop
    if md5(c_defs[i]) <> c_after[i] then v_bad := v_bad || format(' %s=%s', c_sigs[i], md5(c_defs[i])); end if;
  end loop;
  if v_bad <> '' then
    raise exception '552: the text is not the tested one:%. Nothing was changed.', v_bad; end if;

  -- 2. Install.
  for i in 1 .. cardinality(c_defs) loop
    execute c_defs[i];
  end loop;

  -- 3. Checks after installing.
  for i in 1 .. cardinality(c_sigs) loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_sigs[i]))) <> c_after[i]
       or (select coalesce(string_agg(x::text, ',' order by x::text), '') from pg_proc p, unnest(p.proacl) x
            where p.oid = to_regprocedure('public.' || c_sigs[i])) is distinct from c_acl[i]
       or (select pg_get_userbyid(p.proowner) from pg_proc p where p.oid = to_regprocedure('public.' || c_sigs[i])) <> 'postgres' then
      raise exception '552: public.% was made other than tested (its text, grants or owner)', c_sigs[i]; end if;
  end loop;
  for i in 1 .. cardinality(c_relied) loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_relied[i]))) <> c_relied_md5[i] then
      raise exception '552: public.% changed', c_relied[i]; end if;
  end loop;
  select md5(string_agg(md5(pg_get_functiondef(p.oid)), '' order by p.oid::regprocedure::text)) || '/' || count(*) into v_fp
    from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f';
  if v_fp is distinct from c_fp_after then
    raise exception '552: the function fingerprint after installing is % , not the tested %', v_fp, c_fp_after; end if;

  perform set_config('lock_timeout', v_lock, true);
  perform set_config('search_path', v_path, true);
  perform pg_notify('pgrst', 'reload schema');
end $mig$;
