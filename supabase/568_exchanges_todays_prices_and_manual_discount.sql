-- 568_exchanges_todays_prices_and_manual_discount.sql
--
-- EXCHANGES: TODAY'S PRICES ON BOTH SIDES, AND A MANUAL DISCOUNT (the Owner, 24 Dec 2026)
--
--   A customer swapped an item out of a bundle for another item at the same price, and the page asked for a few hundred dollars.
--   Since 424 (9 Oct 2026, Q17 and W2-B10-BUNDLE-SHARE) a returned item counted for the lower of its price today and what was
--   paid for it, and an item of a bundle for its share of what the bundle was paid. The Owner's rule for every exchange from now
--   on: "compare today's shelf prices. Same price means nothing to pay, a dearer item means paying only the difference, and a
--   cheaper one means nothing back. This would also apply to items that were discounted or free." And a "manual discount place in
--   the exchange page".
--
--   1. TODAY'S PRICE. A returned item counts for its price today at the store that does the exchange, as the replacement does,
--      whatever was paid for it. What was paid is still kept in the exchange's audit entry. One without a price there is refused,
--      as before. This takes the place of 424's rule 2; the exchanges made until now stay as they are.
--   2. WHOLE BUNDLES. Both bundles count for their own price today, what the till charges for them there, and no longer for the sum
--      of today's prices of the products inside: two bundles sold at one price hold products that add up to different sums. The
--      items on the exchange (and on its invoice) share the bundle's price in proportion, to the cent.
--   3. A MANUAL DISCOUNT on what is left to pay, in the page's two ways to exchange (Items and Whole bundle): any amount up to all
--      of it, with an internal reason, by anyone who can make the exchange, as on an invoice. Refused when nothing is due. What
--      the customer pays (topup_amount), commission and sales are what is left after it.
--   4. ON THE REPLACEMENT INVOICE it is the invoice's own manual discount, with its reason, apart from the exchange credit. So the
--      Discounts report lists it as one and the customer's copy never shows the reason.
--   5. THE EXCHANGE INVOICES REPORT has it as a column of its own, so its rows still add up.
--   6. A REPLACEMENT INVOICE OF S$0.00 STAYS PAID when an Owner or Manager corrects its notes or another detail (correct_invoice).
--      It turned unpaid, with nothing to pay. The Invoices page could not get that far until now: where an invoice has no manual
--      discount it sends 0, which is not the "none" kept on an exchange's invoice, so its save was refused as a change. One that
--      was discounted in full has a discount to send.
--
-- CHANGED (the lines marked 568): exchange_credit_value, exchange_bundle_quote, create_items_exchange and create_bundle_exchange
--   (two more arguments each, at the end), create_exchange_with_details, create_exchange_invoice, report_exchange_invoices (one
--   more column, at the end), correct_invoice (one line); and the words about the old rule in exchange_credit_preview,
--   create_product_exchange and create_bundle_component_exchange.
-- NEW: exchange_manual_discount; the columns manual_discount and manual_discount_reason of product_exchanges (0 and none for the
--   exchanges there are). No exchange, invoice, payment, stock or commission row changes.
--
-- GO-LIVE: in ONE transaction (it refuses otherwise), before the app that shows it. A page opened before works on: its amounts are
--   the new ones (they come from here), its words the old ones until it is reloaded. It refuses, changing nothing, if it is in
--   already, if an exchange is being saved at that moment (it waits a quarter of a second for it), or if a function it changes or
--   relies on is not production's with 567 in.
-- UNDO: the app first, then scripts/exchanges/undo-568.sql.
-- TESTS: scripts/exchanges/tests/same-price-568.sql, and the page's own (rules.test.mjs, exchanges-page.test.mjs).
set local lock_timeout = '240ms';
do $guard$
declare
  c_known constant text[] := array[  -- changed here, then relied on
    'exchange_credit_value(uuid,uuid,uuid,integer)',                          '84b7cf6c4f58c0042d89f73b7a4c2e64',
    'exchange_bundle_quote(uuid,uuid,uuid,uuid)',                             '70f18003e154bd229807dcc9c17383d3',
    'create_bundle_exchange(uuid,uuid,uuid,uuid,jsonb,text,text)',            '8733e1cc2253fd159eb961919f7d1522',
    'create_items_exchange(uuid,uuid,jsonb,jsonb,jsonb,text,text)',           '1a7a7bb33a57ce0c042bcf033a9874f8',
    'create_exchange_with_details(text,jsonb)',                               'd7fd6164d7bb3e29ae8d489e0dff9d44',
    'create_exchange_invoice(uuid)',                                          '3af4069851510d6229eddbf6e1c05643',
    'report_exchange_invoices(uuid,date,date)',                               'fa27f7ec62ccb322afd68f9d2dd526c6',
    'exchange_credit_preview(uuid,uuid)',                                     '686f5f1c826bcde8a7071db984fd9466',
    'create_product_exchange(uuid,uuid,jsonb,jsonb,jsonb,text,text,boolean,uuid,text)','ef06f014ef5908deeb186232d37d1358',
    'create_bundle_component_exchange(uuid,uuid,uuid,uuid,integer,jsonb,jsonb,text,text)','962a29c8b6d6d5c9562b0bf56ba0e1fd',
    'correct_invoice(uuid,jsonb,jsonb,text,uuid)',                            '8de40251441091ec08e72499c49adc50',
    'exchange_ineligibility_reason(uuid)',                                    '8e2523d00a9c5f0d5b307604658a4634',
    'exchange_assert_payments(jsonb,numeric,boolean)',                        'cb90357471244129babdc056c0eb0d5a',
    'exchange_inherited_affiliate(uuid)',                                     '5ed7d2766b4ef39d1cd3fb721a11749a',
    'exchange_bundle_preview(uuid,uuid,uuid,uuid)',                           'd1918d1fb8c29bc4b8a49b1a51b54d93',
    'exchange_payment_position(uuid)',                                        'd68b662b9555a3c66b94b3ea74c0fdd2',
    'exchange_invoice_details(uuid)',                                         'ad6bc36341ff43fea0f37bca0aa11791',
    'set_exchange_details(uuid,jsonb,jsonb,uuid,date,text)',                  '42f8108865f1e2511aa4534495cf2dcc',
    'trg_exchange_invoice()',                                                 '863956456fd43aba6ee32a5ab380da04',
    'next_exchange_invoice_no(uuid)',                                         '821f52b0dbcd87d8b76eda749b7c6a20',
    'bundle_line_components(uuid)',                                           'bdd6de0e7191725be2296dc9aefaa7c3',
    'promotion_stock_items(uuid,integer)',                                    'c9efe34af7239ce4e3d19c125acc34cf',
    'promotion_original_total(uuid,uuid)',                                    '2224e6ed26300f6fab2ee2c1a399c27c',
    'promotion_non_product_value(uuid,uuid)',                                 '20a180f47de972217e09acc62506fa34',
    'promotion_price_for(uuid,uuid,boolean)',                                 '8b5058f22d43e078a63a994a3fee7687',
    'invoice_discounted_line_value(uuid)',                                    '8e5617c9262781652e6c63a255766d16',
    'trg_invoice_manual_discount_reason()',                                   'bfed9e779a89ed9b149b6be80217775a',
    'earn_invoice_commission(uuid)',                                          '661cb32323f32b258f20f7f0998a6322',
    'earn_staff_commission(uuid)',                                            'b57367f4bde56195b98589c309f91c53',
    'invoice_commission_basis(uuid)',                                         '6d640b093a8cb59b4524f13a24e5607f',
    'sync_instalment_commissions(uuid,text,date,boolean,boolean)',            'ff77dfc873339d5e57e0415d725844ac',
    'invoice_item_external_value(uuid)',                                      '8ee976f7931e09f5892a8b7c1022cebf',
    'report_discounts()',                                                     'a7aa73824a9d3bf825af47dcebe74815',
    'require_active_staff(text[])',                                           '93662edd89c9fe60216a7756e1f1e8e9',
    'user_has_store_access(uuid)',                                            'd5a5806b9f7352d8ecc34c77fa8af1d9'];
begin
  if current_setting('lock_timeout') <> '240ms' then
    raise exception '568: run it in one transaction (begin; this file; commit;). Nothing was changed.'; end if;
  if to_regprocedure('public.exchange_manual_discount(numeric,numeric,text)') is not null
     or exists (select 1 from pg_attribute where attrelid = 'public.product_exchanges'::regclass and attname = 'manual_discount' and not attisdropped) then
    raise exception '568: it is in already. Nothing was changed.'; end if;
  if to_regprocedure('public.event_hold_standard_tickets(uuid,uuid[])') is null then raise exception '568: 567 is not in. Nothing was changed.'; end if;
  for i in 1 .. cardinality(c_known) by 2 loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_known[i]))) is distinct from c_known[i + 1] then
      raise exception '568: public.% is not the one this was tested with. Nothing was changed.', c_known[i]; end if;
  end loop;
end $guard$;

alter table public.product_exchanges
  add column manual_discount numeric(12,2) not null default 0,
  add column manual_discount_reason text,
  add constraint product_exchanges_manual_discount check (manual_discount >= 0 and manual_discount::text <> 'NaN'
    and (manual_discount = 0) = (manual_discount_reason is null) and btrim(manual_discount_reason) <> '');
comment on column public.product_exchanges.manual_discount is '568: taken off the additional charge by hand; topup_amount is what was left to pay';
comment on column public.product_exchanges.manual_discount_reason is '568: the internal reason for the manual discount, never on the customer''s copy';

-- 568: the manual discount on an exchange's additional charge, checked for the two creators that take one
-- (create_items_exchange, create_bundle_exchange). Answers the discount, 0 when there is none. Never more than the charge, never
-- without a reason (as on an invoice), and never when nothing is due. Server only.
create function public.exchange_manual_discount(p_charge numeric, p_amount numeric, p_reason text)
returns numeric language plpgsql stable set search_path to 'public', 'pg_temp' as $function$
declare v_charge numeric := round(greatest(coalesce(p_charge, 0), 0), 2);
begin
  if coalesce(p_amount, 0) = 0 then return 0; end if;
  -- 518: NaN counts as larger than every number, so it is refused by name.
  if p_amount::text in ('NaN', 'Infinity', '-Infinity') or p_amount <> round(p_amount, 2) then
    raise exception 'The manual discount must be an amount in dollars and cents.' using errcode = '22023'; end if;
  if p_amount < 0 then
    raise exception 'The manual discount cannot be negative.' using errcode = '22023'; end if;
  if v_charge = 0 then
    raise exception 'Nothing is due on this exchange, so there is nothing to discount. Remove the manual discount.'; end if;
  if p_amount > v_charge then
    raise exception 'The manual discount (S$%) is more than the additional charge (S$%).',
      to_char(p_amount, 'FM9999999990.00'), to_char(v_charge, 'FM9999999990.00'); end if;
  if nullif(btrim(coalesce(p_reason, ''), E' \t\r\n'), '') is null then
    raise exception 'Give the internal reason for the manual discount.'; end if;
  if char_length(btrim(p_reason, E' \t\r\n')) > 300 then
    raise exception 'The reason for the manual discount can be at most 300 characters.'; end if;
  return round(p_amount, 2);
end $function$;

CREATE OR REPLACE FUNCTION public.exchange_credit_value(p_invoice_item_id uuid, p_store_id uuid, p_product_id uuid DEFAULT NULL::uuid, p_qty integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
-- 568 (the Owner, 24 Dec 2026: "compare today's shelf prices"): what a
-- returned item counts for in an exchange: its price today at the processing
-- store, also when it was discounted or free. (From 424, Q17, until 568 it
-- was the lower of that and what the customer paid for it.)
--   * A product line, returned whole: today's price x quantity.
--   * A bundle line, whole (no product given): the bundle's own price today
--     x quantity, as the till charges it here; the price it was set up with
--     where this store does not sell it any more.
--   * One product of a bundle line (p_product_id, p_qty): today's price x
--     p_qty.
-- What was paid for it is still answered, for the exchange's record only.
-- For one product of a bundle it is a share of the line's paid value, split
-- by the value today of everything the line gave: the products it sold
-- (bundle_line_components), and its vouchers, therapy, credit packages
-- and bundles chosen at the till, priced as promotion_original_total
-- prices them (promotion_non_product_value, and the line's choices).
-- The paid value is the line's share of what the invoice charged, after its
-- discounts and FOC (invoice_discounted_line_value, as refunds use). A line
-- of a replacement invoice was also paid by the credit the earlier exchange
-- carried into it, so its share of that credit counts as paid.
-- Answers todays (null when there is no price here), paid, and credit (the
-- same as todays since 568). Null for a line that is neither kind.
declare
  it public.invoice_items%rowtype; v_inv public.invoices%rowtype;
  v_paid numeric; v_todays numeric; v_price numeric; v_weight numeric; v_lines numeric;
begin
  select * into it from public.invoice_items where id = p_invoice_item_id;
  if not found then return null; end if;
  select * into v_inv from public.invoices where id = it.invoice_id;
  v_paid := greatest(coalesce(public.invoice_discounted_line_value(it.id), 0), 0);
  if coalesce(v_inv.is_exchange, false) and it.price_source = 'exchange'
     and coalesce(v_inv.exchange_credit_total, 0) > 0 then
    select sum(l.line_total) into v_lines from public.invoice_items l
     where l.invoice_id = v_inv.id and l.price_source = 'exchange';
    if coalesce(v_lines, 0) > 0 then
      v_paid := v_paid + v_inv.exchange_credit_total * greatest(coalesce(it.line_total, 0), 0) / v_lines;
    end if;
  end if;
  v_paid := round(v_paid, 2);

  if it.line_kind::text = 'product' and p_product_id is null then
    select selling_price into v_price from public.store_product_prices
     where store_id = p_store_id and product_id = it.product_id and is_active = true;
    v_todays := round(v_price * it.quantity, 2);
  elsif it.line_kind::text = 'promotion' and p_product_id is null then
    v_todays := round(coalesce(  -- 568: the bundle's own price (424: the sum of today's prices of what is in it)
      (select sp.selling_price from public.promotion_store_prices sp
        where sp.promotion_id = it.promotion_id and sp.store_id = p_store_id
          and sp.deleted_at is null and sp.available_at_store),
      (select p.fixed_price from public.promotions p where p.id = it.promotion_id)) * it.quantity, 2);
  elsif it.line_kind::text = 'promotion' then
    select selling_price into v_price from public.store_product_prices
     where store_id = p_store_id and product_id = p_product_id and is_active = true;
    v_todays := round(v_price * coalesce(p_qty, 0), 2);
    select sum(coalesce(pr.selling_price, 0) * b.quantity) into v_weight
      from public.bundle_line_components(it.id) b
      left join public.store_product_prices pr
        on pr.store_id = p_store_id and pr.product_id = b.product_id and pr.is_active = true;
    -- What else the line gave: the bundle's own vouchers, therapy and credit
    -- packages (per bundle), and what was chosen at the till that is not a
    -- product (the choices' quantities are for the whole line).
    v_weight := coalesce(v_weight, 0)
      + coalesce(public.promotion_non_product_value(it.promotion_id, p_store_id), 0) * it.quantity
      + coalesce((select sum(s.quantity * coalesce(case
            when s.voucher_id is not null then
              (select v.selling_price from public.vouchers v where v.id = s.voucher_id)
            when s.therapy_package_id is not null then
              (select tp.selling_price from public.unlimited_therapy_store_prices tp
                where tp.store_id = p_store_id and tp.package_id = s.therapy_package_id
                  and coalesce(tp.available_at_store, true) and tp.deleted_at is null)
            when s.credit_package_id is not null then
              (select cp.customer_price from public.credit_packages cp
                where cp.id = s.credit_package_id and cp.deleted_at is null)
            when s.child_promotion_id is not null then
              public.promotion_original_total(s.child_promotion_id, p_store_id)
          end, 0))
          from public.invoice_promotion_selections s
         where s.invoice_item_id = it.id and s.product_id is null), 0);
    v_paid := case when coalesce(v_weight, 0) > 0 and v_price is not null
                   then round(v_paid * v_price * coalesce(p_qty, 0) / v_weight, 2) else 0 end;
  else
    return null;
  end if;
  return jsonb_build_object('todays', v_todays, 'paid', v_paid, 'credit', v_todays);  -- 568
end $function$;

CREATE OR REPLACE FUNCTION public.exchange_bundle_quote(p_original_invoice_id uuid, p_processing_store_id uuid, p_original_invoice_item_id uuid, p_new_promotion_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
-- 408: what a whole-bundle exchange of one invoice line for another bundle
-- would credit and charge, and what goes each way, or the reason it cannot be
-- done ('problem'). create_bundle_exchange refuses whatever this refuses, and
-- the Exchanges page shows it before Confirm (exchange_bundle_preview), so the
-- two never disagree. It is done only when it can be done completely: the
-- exchange returns and hands over the bundles' products and nothing else.
declare
  v_reason text; it public.invoice_items%rowtype; v_new public.promotions%rowtype;
  v_pid uuid; v_label text; v_name text; v_nos text; v_credit numeric; v_repl numeric;
  v_topup numeric; v_have integer; r record;
  v424_value jsonb;  -- 424: what the returned bundle counts for (exchange_credit_value)
begin
  v_reason := public.exchange_ineligibility_reason(p_original_invoice_id);
  if v_reason <> '' then return jsonb_build_object('problem', v_reason); end if;
  select * into it from public.invoice_items
   where id = p_original_invoice_item_id and invoice_id = p_original_invoice_id;
  if not found then
    return jsonb_build_object('problem', 'Bundle line not found on the original invoice'); end if;
  if it.line_kind <> 'promotion' or it.promotion_id is null then
    return jsonb_build_object('problem', 'That line is not a bundle'); end if;
  if it.exchanged_at is not null then
    return jsonb_build_object('problem', 'This bundle has already been exchanged'); end if;
  if jsonb_typeof(it.component_exchanged) = 'array' and jsonb_array_length(it.component_exchanged) > 0 then
    select string_agg(distinct e.exchange_no, ', ' order by e.exchange_no) into v_nos
      from jsonb_array_elements(it.component_exchanged) c
      join public.product_exchanges e on e.id = nullif(c->>'exchange_id', '')::uuid;
    return jsonb_build_object('problem', format(
      'An item of this bundle was already exchanged on its own (%s), so the whole bundle can no longer be exchanged. Exchange its other items with Bundle component instead.',
      coalesce(v_nos, 'a component exchange'))); end if;
  if it.quantity <> 1 then
    return jsonb_build_object('problem', format(
      'This line holds %s bundles. A whole-bundle exchange swaps exactly one bundle, so it cannot be used on this line. Exchange its items with Bundle component instead.',
      it.quantity)); end if;
  if exists (select 1 from public.invoice_promotion_selections s where s.invoice_item_id = it.id) then
    return jsonb_build_object('problem',
      'Items of this bundle were chosen at the till. A whole-bundle exchange cannot take back or hand over chosen items yet; use Bundle component.'); end if;
  if it.credit_issued_at is not null
     or exists (select 1 from public.invoice_benefit_values b where b.invoice_item_id = it.id)
     or exists (select 1 from public.purchased_therapy_entitlements t where t.invoice_item_id = it.id) then
    return jsonb_build_object('problem',
      'Vouchers, credit or therapy were issued with this bundle. A whole-bundle exchange cannot take them back yet.'); end if;

  select * into v_new from public.promotions where id = p_new_promotion_id and deleted_at is null;
  if not found then return jsonb_build_object('problem', 'Replacement bundle not found'); end if;
  if not v_new.is_active then
    return jsonb_build_object('problem', format('Bundle "%s" is not active', v_new.name)); end if;
  if v_new.start_date is not null and public.sg_today() < v_new.start_date then
    return jsonb_build_object('problem', format('Bundle "%s" has not started yet', v_new.name)); end if;
  if v_new.end_date is not null and public.sg_today() > v_new.end_date then
    return jsonb_build_object('problem', format('Bundle "%s" has ended', v_new.name)); end if;
  if not exists (select 1 from public.promotion_store_prices sp
                  where sp.promotion_id = v_new.id and sp.store_id = p_processing_store_id
                    and sp.deleted_at is null and sp.available_at_store) then
    return jsonb_build_object('problem', format('Bundle "%s" is not sold at this store', v_new.name)); end if;

  -- Both bundles, with every bundle inside them: products only, no choices.
  foreach v_pid in array array[it.promotion_id, v_new.id] loop
    select name into v_label from public.promotions where id = v_pid;
    if exists (
      with recursive t(pid, depth) as (
        select v_pid, 0
        union all
        select pi.child_promotion_id, t.depth + 1 from public.promotion_items pi join t on pi.promotion_id = t.pid
         where pi.item_type::text = 'promotion' and pi.child_promotion_id is not null and t.depth < 10)
      select 1 from t join public.promotion_choice_groups g on g.promotion_id = t.pid) then
      return jsonb_build_object('problem', format(
        'Bundle "%s" has items chosen at the till. A whole-bundle exchange cannot take back or hand over chosen items yet; use Bundle component.',
        v_label)); end if;
    if exists (
      with recursive t(pid, depth) as (
        select v_pid, 0
        union all
        select pi.child_promotion_id, t.depth + 1 from public.promotion_items pi join t on pi.promotion_id = t.pid
         where pi.item_type::text = 'promotion' and pi.child_promotion_id is not null and t.depth < 10)
      select 1 from t join public.promotion_items pi on pi.promotion_id = t.pid
       where pi.item_type::text not in ('product', 'promotion')) then
      return jsonb_build_object('problem', format(
        'Bundle "%s" includes vouchers, therapy or other benefits. A whole-bundle exchange swaps bundles of products only, because those cannot be taken back or issued here yet.',
        v_label)); end if;
    if not exists (select 1 from public.promotion_stock_items(v_pid, 1) s where s.kind = 'product') then
      return jsonb_build_object('problem', format('Bundle "%s" holds no products, so it cannot be exchanged as a whole', v_label)); end if;
    select p.name into v_name
      from public.promotion_stock_items(v_pid, 1) s join public.products p on p.id = s.item_id
     where s.kind = 'product'
       and not exists (select 1 from public.store_product_prices pr
                        where pr.store_id = p_processing_store_id and pr.product_id = s.item_id
                          and pr.is_active and pr.deleted_at is null)
     order by p.name limit 1;
    if v_name is not null then
      return jsonb_build_object('problem', format(
        'Bundle "%s" includes %s, which has no price at this store, so the bundle cannot be valued here', v_label, v_name)); end if;
  end loop;

  -- The bundle is valued and its items taken back as it is now, so it must
  -- still hold exactly what the invoice recorded selling (its stock
  -- snapshot). A bundle edited after the sale, or a sale from before the
  -- snapshot, would take back items that were never sold.
  select name into v_label from public.promotions where id = it.promotion_id;
  if not exists (select 1 from public.invoices where id = p_original_invoice_id and stock_snapshot_version = 1) then
    return jsonb_build_object('problem', format(
      'This sale of bundle "%s" was recorded before the items of each bundle sold were kept with the invoice, so what it sold cannot be checked and a whole-bundle exchange is refused. Ask the Owner.',
      v_label)); end if;
  if exists (
    -- 424: bundle_line_components now reads the sale's record itself, so the
    -- record is compared with the bundle as it is now (promotion_stock_items).
    (select c.kind, c.item_id, sum(c.quantity)::bigint
       from public.invoice_stock_components c where c.invoice_item_id = it.id group by c.kind, c.item_id
     except
     select s.kind, s.item_id, sum(s.quantity)::bigint
       from public.promotion_stock_items(it.promotion_id, it.quantity) s group by s.kind, s.item_id)
    union all
    (select s.kind, s.item_id, sum(s.quantity)::bigint
       from public.promotion_stock_items(it.promotion_id, it.quantity) s group by s.kind, s.item_id
     except
     select c.kind, c.item_id, sum(c.quantity)::bigint
       from public.invoice_stock_components c where c.invoice_item_id = it.id group by c.kind, c.item_id)) then
    return jsonb_build_object('problem', format(
      'Bundle "%s" was changed after this sale: it no longer holds the items this invoice sold, so a whole-bundle exchange would take back the wrong items and is refused. Ask the Owner.',
      v_label)); end if;

  -- 568 (the Owner, 24 Dec 2026): both bundles count for their own price
  -- today, as the till charges it. (Until 568: the sum of today's prices of
  -- the products inside, the returned one never above what was paid for it.)
  v424_value := public.exchange_credit_value(it.id, p_processing_store_id, null, null);
  v_credit := (v424_value->>'credit')::numeric;
  select sp.selling_price into v_repl from public.promotion_store_prices sp
   where sp.promotion_id = v_new.id and sp.store_id = p_processing_store_id
     and sp.deleted_at is null and sp.available_at_store;
  if v_credit is null or v_repl is null then
    return jsonb_build_object('problem', 'Bundle price unavailable at the processing store'); end if;
  for r in select s.item_id, sum(s.quantity)::int as quantity
             from public.promotion_stock_items(v_new.id, 1) s where s.kind = 'product' group by s.item_id loop
    select coalesce(si.current_qty, 0) into v_have from public.store_inventory si
     where si.store_id = p_processing_store_id and si.product_id = r.item_id;
    if coalesce(v_have, 0) < r.quantity then
      return jsonb_build_object('problem', format(
        'Not enough %s at this store for the replacement bundle (needs %s, has %s)',
        (select name from public.products where id = r.item_id), r.quantity, coalesce(v_have, 0))); end if;
  end loop;
  v_topup := round(v_repl - v_credit, 2);
  return jsonb_build_object(
    'problem', null,
    'credit', v_credit,
    -- 424: the returned bundle's price today (568: the credit), and what was paid
    'todays_value', (v424_value->>'todays')::numeric,
    'paid', (v424_value->>'paid')::numeric,
    'replacement', v_repl,
    'topup', greatest(v_topup, 0),
    'nonrefundable', greatest(-v_topup, 0),
    'returned', (select coalesce(jsonb_agg(jsonb_build_object('product_id', b.product_id, 'name', p.name,
                                                              'quantity', b.quantity) order by p.name), '[]'::jsonb)
                   from public.bundle_line_components(it.id) b left join public.products p on p.id = b.product_id),
    'replacement_items', (select coalesce(jsonb_agg(jsonb_build_object('product_id', s.item_id, 'name', p.name,
                                                                       'quantity', s.quantity) order by p.name), '[]'::jsonb)
                            from (select item_id, sum(quantity)::int as quantity from public.promotion_stock_items(v_new.id, 1)
                                   where kind = 'product' group by item_id) s
                            left join public.products p on p.id = s.item_id));
end $function$;

drop function public.create_bundle_exchange(uuid,uuid,uuid,uuid,jsonb,text,text);

CREATE OR REPLACE FUNCTION public.create_bundle_exchange(p_original_invoice_id uuid, p_processing_store_id uuid, p_original_invoice_item_id uuid, p_new_promotion_id uuid, p_payments jsonb DEFAULT '[]'::jsonb, p_reason text DEFAULT NULL::text, p_notes text DEFAULT NULL::text, p_manual_discount numeric DEFAULT 0, p_manual_discount_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_inv public.invoices%rowtype; v_item public.invoice_items%rowtype;
  v_reason text; v_role user_role; v_ex_id uuid; v_no text;
  v_credit numeric := 0; v_repl numeric := 0; v_topup numeric; v_nonref numeric := 0; v_pay_sum numeric := 0;
  v_comp record; v_price numeric; v_avail integer; v_line jsonb;
  v408_quote jsonb;  -- 408: what the swap credits and charges, or why it cannot be done
  v424_ratio numeric;  -- 424: the bundle's price over today's prices of its items, for its rows (568: of either bundle)
  v424_rows integer := 0; v424_n integer := 0; v424_line numeric; v424_given numeric := 0;  -- 424: the rows add up to the credit
  v568_charge numeric; v568_disc numeric;  -- 568: the additional charge, and the manual discount on it
begin
  v_role := public.current_user_role();
  if v_role is null then raise exception 'No profile for current user'; end if;
  if p_reason is null or length(trim(p_reason)) = 0 then raise exception 'A reason is required for the exchange'; end if;

  v_reason := public.exchange_ineligibility_reason(p_original_invoice_id);
  if v_reason <> '' then raise exception '%', v_reason; end if;

  select * into v_inv from public.invoices where id = p_original_invoice_id for update;
  -- 424 (X-9): staff exchange at any store they work at (the check below),
  -- not only at the first store they were given.
  if not public.user_has_store_access(p_processing_store_id) then
    raise exception 'You do not have access to the processing store'; end if;

  select * into v_item from public.invoice_items where id = p_original_invoice_item_id and invoice_id = p_original_invoice_id for update;
  if not found then raise exception 'Bundle line not found on the original invoice'; end if;
  if v_item.line_kind <> 'promotion' then raise exception 'That line is not a bundle'; end if;
  if v_item.exchanged_at is not null then raise exception 'This bundle has already been exchanged'; end if;
  -- 408: a whole-bundle swap is done only when it can be done completely.
  -- exchange_bundle_quote refuses bundles with choices, vouchers, therapy or
  -- other benefits, a line of more than one bundle, a line with an item
  -- already exchanged on its own, and a replacement bundle that is not on
  -- sale at this store today; the page shows the same before Confirm.
  v408_quote := public.exchange_bundle_quote(p_original_invoice_id, p_processing_store_id,
    p_original_invoice_item_id, p_new_promotion_id);
  if coalesce(v408_quote->>'problem', '') <> '' then raise exception '%', v408_quote->>'problem'; end if;

  -- 424: the quote's figures. 568 (the Owner, 24 Dec 2026): credit = bundle
  -- A's own price today; replacement = bundle B's own price today.
  v_credit := (v408_quote->>'credit')::numeric;
  v_repl := (v408_quote->>'replacement')::numeric;
  select count(*), coalesce(v_credit / nullif(sum(coalesce(pr.selling_price, 0) * b.quantity), 0), 0)
    into v424_rows, v424_ratio  -- 568: its rows share its price by today's prices of its items
    from public.bundle_line_components(p_original_invoice_item_id) b
    left join public.store_product_prices pr
      on pr.store_id = p_processing_store_id and pr.product_id = b.product_id and pr.is_active;
  if v_credit is null or v_repl is null then raise exception 'Bundle price unavailable at the processing store'; end if;

  -- Stock check: bundle B fixed components must be available at the store.
  for v_comp in select s.item_id as product_id, s.quantity from public.promotion_stock_items(p_new_promotion_id, 1) s where s.kind = 'product'
  loop
    select current_qty into v_avail from public.store_inventory where store_id = p_processing_store_id and product_id = v_comp.product_id for update;
    if coalesce(v_avail,0) < v_comp.quantity then
      raise exception 'Insufficient stock for a component of the replacement bundle'; end if;
  end loop;

  v_topup := round(v_repl - v_credit, 2);
  -- 568: a manual discount on the additional charge; what is left of it is due.
  v568_charge := greatest(v_topup, 0);
  v568_disc := public.exchange_manual_discount(v568_charge, p_manual_discount, p_manual_discount_reason);
  v_topup := v_topup - v568_disc;
  if v_topup > 0 then
    select coalesce(sum((x->>'amount')::numeric),0) into v_pay_sum from jsonb_array_elements(p_payments) x;
    if round(v_pay_sum,2) > v_topup then raise exception 'Top-up payment (S$%) is more than the amount due (S$%)', to_char(v_pay_sum, 'FM9999999990.00'), to_char(v_topup, 'FM9999999990.00'); end if;  -- 568: it printed "24.50.2f"
  elsif v_topup < 0 then v_nonref := -v_topup; v_topup := 0; else v_topup := 0; end if;

  -- 408: exactly the top-up, by a method that is not wallet credit; nothing
  -- when nothing is due (a payment on a cheaper bundle was dropped unrecorded).
  perform public.exchange_assert_payments(p_payments, v_topup, true);

  v_no := 'EXB-' || to_char(now() at time zone 'Asia/Singapore','YYYYMMDD') || '-' || substr(gen_random_uuid()::text,1,6);
  insert into public.product_exchanges
    -- 408: the original sale's affiliate goes in exchange_affiliate_id, which
    -- references customer_affiliates as invoices.affiliate_id does. The legacy
    -- affiliate_id references the empty affiliates table, so every exchange of
    -- an invoice with an affiliate was refused; it is no longer written.
    (exchange_no, original_invoice_id, customer_id, processing_store_id, exchange_affiliate_id,
     returned_credit_total, replacement_total, topup_amount, nonrefundable_amount, status, exchange_kind, reason, notes, created_by, locked_at,
     manual_discount, manual_discount_reason)  -- 568
  values (v_no, p_original_invoice_id, v_inv.customer_id, p_processing_store_id, public.exchange_inherited_affiliate(v_inv.affiliate_id),
     v_credit, v_repl, v_topup, v_nonref, 'completed', 'bundle', p_reason, p_notes, auth.uid(), now(),
     v568_disc, case when v568_disc > 0 then btrim(p_manual_discount_reason, E' \t\r\n') end)
  returning id into v_ex_id;

  -- Return each bundle A component individually.
  for v_comp in select product_id, quantity from public.bundle_line_components(p_original_invoice_item_id)
  loop
    select selling_price into v_price from public.store_product_prices where store_id = p_processing_store_id and product_id = v_comp.product_id and is_active = true;
    -- 424: each returned item records its part of the credit, not today's
    -- price, rounded to the cent. The last one takes what is left, so the
    -- rows add up to the credit.
    v424_n := v424_n + 1;
    v424_line := case when v424_n = v424_rows then greatest(v_credit - v424_given, 0)
                      else least(round(coalesce(v_price,0) * v_comp.quantity * v424_ratio, 2), v_credit - v424_given) end;  -- 568: never more than is left
    v424_given := v424_given + v424_line;
    insert into public.product_exchange_items (exchange_id, direction, original_invoice_item_id, product_id, quantity, unit_price, line_total)
    values (v_ex_id, 'returned', p_original_invoice_item_id, v_comp.product_id, v_comp.quantity,
            round(v424_line / v_comp.quantity, 2), v424_line);
    insert into public.store_inventory (store_id, product_id, current_qty) values (p_processing_store_id, v_comp.product_id, v_comp.quantity)
      on conflict (store_id, product_id) do update set current_qty = public.store_inventory.current_qty + excluded.current_qty, updated_at = now();
    insert into public.stock_movements (product_id, movement_type, to_store_id, quantity, notes, created_by)
      values (v_comp.product_id, 'exchange_return_in', p_processing_store_id, v_comp.quantity, 'Bundle exchange ' || v_no || ' — returned component', auth.uid());
  end loop;

  -- Deduct each bundle B fixed component individually.
  -- 568: its rows share bundle B's own price by today's prices of its items,
  -- as the returned rows do, so they add up to the replacement's total.
  select count(*), coalesce(v_repl / nullif(sum(coalesce(pr.selling_price, 0) * s.quantity), 0), 0)
    into v424_rows, v424_ratio
    from public.promotion_stock_items(p_new_promotion_id, 1) s
    left join public.store_product_prices pr
      on pr.store_id = p_processing_store_id and pr.product_id = s.item_id and pr.is_active
   where s.kind = 'product';
  v424_n := 0; v424_given := 0;
  for v_comp in select s.item_id as product_id, s.quantity from public.promotion_stock_items(p_new_promotion_id, 1) s where s.kind = 'product'
  loop
    select selling_price into v_price from public.store_product_prices where store_id = p_processing_store_id and product_id = v_comp.product_id and is_active = true;
    v424_n := v424_n + 1;
    v424_line := case when v424_n = v424_rows then greatest(v_repl - v424_given, 0)
                      else least(round(coalesce(v_price,0) * v_comp.quantity * v424_ratio, 2), v_repl - v424_given) end;
    v424_given := v424_given + v424_line;
    insert into public.product_exchange_items (exchange_id, direction, product_id, quantity, unit_price, line_total)
    values (v_ex_id, 'replacement', v_comp.product_id, v_comp.quantity, round(v424_line / v_comp.quantity, 2), v424_line);
    update public.store_inventory set current_qty = current_qty - v_comp.quantity, updated_at = now()
      where store_id = p_processing_store_id and product_id = v_comp.product_id;
    insert into public.stock_movements (product_id, movement_type, from_store_id, quantity, notes, created_by)
      values (v_comp.product_id, 'exchange_replacement_out', p_processing_store_id, v_comp.quantity, 'Bundle exchange ' || v_no || ' — replacement component', auth.uid());
  end loop;

  update public.invoice_items set exchanged_at = now(), exchange_id = v_ex_id where id = p_original_invoice_item_id;

  if v_topup > 0 then
    for v_line in select * from jsonb_array_elements(p_payments) loop
      insert into public.product_exchange_payments (exchange_id, payment_method_id, amount, reference)
      values (v_ex_id, nullif(v_line->>'payment_method_id','')::uuid, (v_line->>'amount')::numeric, nullif(v_line->>'reference',''));
    end loop;
  end if;

  perform public.write_audit_ex('product_exchanges', v_ex_id, 'bundle_exchange_completed', null,
    jsonb_build_object('exchange_no', v_no, 'credit', v_credit, 'replacement', v_repl, 'topup', v_topup, 'nonrefundable', v_nonref,
                       -- 424: the two figures behind the credit
                       'credit_todays_price', (v408_quote->>'todays_value')::numeric, 'credit_paid', (v408_quote->>'paid')::numeric)
      || case when v568_disc > 0 then jsonb_build_object('charge_before_discount', v568_charge, 'manual_discount', v568_disc,  -- 568
           'manual_discount_reason', btrim(p_manual_discount_reason, E' \t\r\n')) else '{}'::jsonb end,
    'exchanges', p_reason, p_processing_store_id);
  return jsonb_build_object('success', true, 'id', v_ex_id, 'exchange_no', v_no, 'topup', v_topup, 'nonrefundable', v_nonref,
    'manual_discount', v568_disc);  -- 568
end $function$;

drop function public.create_items_exchange(uuid,uuid,jsonb,jsonb,jsonb,text,text);

CREATE OR REPLACE FUNCTION public.create_items_exchange(p_original_invoice_id uuid, p_processing_store_id uuid, p_returned jsonb, p_replacement jsonb, p_payments jsonb DEFAULT '[]'::jsonb, p_reason text DEFAULT NULL::text, p_notes text DEFAULT NULL::text, p_manual_discount numeric DEFAULT 0, p_manual_discount_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
-- 455 (the Owner, 22 Oct 2026: "Both kinds, any mix"): one exchange of several
-- returned items, in any mix: plain product lines, each returned whole, and
-- items of bundles, each for a quantity up to what its bundle line holds and
-- not exchanged before. One exchange number and one replacement invoice (the
-- deferred exchange_creates_invoice trigger, as for every exchange). The credit
-- of everything returned is pooled, as several product lines already were.
-- Each item keeps the rules of the creator of its kind, unchanged:
--   * a plain line (no product_id): create_product_exchange's (a 'product'
--     line, not exchanged, its whole quantity);
--   * a bundle item (product_id, quantity): create_bundle_component_exchange's
--     (a bundle line not exchanged whole, a product it holds, 1 to what it
--     holds, that product of the line not exchanged before), and the same item
--     never twice in one exchange;
--   * every returned and replacement item one product type, own or
--     third-party (the Phase 3A rule);
--   * credit: exchange_credit_value, item by item (424; 568: today's price);
--     a manual discount on what is due: exchange_manual_discount (568); payments:
--     exchange_assert_payments (408); stock back to the processing store per
--     item, replacements out of it, checked against their sum per product.
-- The page reaches it through create_exchange_with_details('items', ...); it
-- is the server's alone.
-- p_returned: [{invoice_item_id, quantity?} | {invoice_item_id, product_id, quantity}]
-- p_replacement: [{product_id, quantity}]
declare
  v_inv public.invoices%rowtype; v_item public.invoice_items%rowtype;
  v_reason text; v_role user_role; v_ex_id uuid; v_no text; v_kind text;
  v_line jsonb; v_lines jsonb := '[]'::jsonb; v_seen text[] := '{}'; v_key text;
  v_prod uuid; v_qty integer; v_have bigint; v_ptype product_type; v_side_type product_type;
  v_price numeric; v_avail integer; v_c jsonb; v_cr numeric; v_bundle boolean;
  v_credit numeric := 0; v_todays numeric := 0; v_paid numeric := 0; v_repl numeric := 0;
  v_topup numeric; v_nonref numeric := 0; v_plain integer := 0; v_comp integer := 0;
  v568_charge numeric; v568_disc numeric;  -- 568: the additional charge, and the manual discount on it
  r record;
begin
  v_role := public.current_user_role();
  if v_role is null then raise exception 'No profile for current user'; end if;
  if p_reason is null or length(trim(p_reason)) = 0 then raise exception 'A reason is required for the exchange'; end if;

  -- Eligibility, checked again once the invoice is locked (408).
  v_reason := public.exchange_ineligibility_reason(p_original_invoice_id);
  if v_reason <> '' then raise exception '%', v_reason; end if;
  select * into v_inv from public.invoices where id = p_original_invoice_id for update;
  v_reason := public.exchange_ineligibility_reason(p_original_invoice_id);
  if v_reason <> '' then raise exception '%', v_reason; end if;
  -- 424 (X-9): staff exchange at any store they work at.
  if not public.user_has_store_access(p_processing_store_id) then
    raise exception 'You do not have access to the processing store'; end if;

  if p_returned is null or jsonb_typeof(p_returned) <> 'array' or jsonb_array_length(p_returned) = 0 then
    raise exception 'Select at least one item to return'; end if;
  if p_replacement is null or jsonb_typeof(p_replacement) <> 'array' or jsonb_array_length(p_replacement) = 0 then
    raise exception 'Select at least one replacement product'; end if;

  -- ---- Returned side: each item by the rules of its kind, then its credit ----
  for v_line in select * from jsonb_array_elements(p_returned) loop
    if jsonb_typeof(v_line) <> 'object' then raise exception 'A returned item is not part of the original invoice'; end if;
    select * into v_item from public.invoice_items
     where id = nullif(v_line->>'invoice_item_id', '')::uuid and invoice_id = p_original_invoice_id for update;
    if not found then raise exception 'A returned item is not part of the original invoice'; end if;
    v_prod := nullif(v_line->>'product_id', '')::uuid;
    v_bundle := v_prod is not null;
    v_key := v_item.id::text || '/' || coalesce(v_prod::text, '');
    if v_key = any (v_seen) then raise exception 'The same item is listed twice in this exchange'; end if;
    v_seen := v_seen || v_key;

    if not v_bundle then
      -- A plain product line, returned whole (create_product_exchange).
      if v_item.line_kind <> 'product' then
        raise exception 'A bundle is returned item by item here (name the product of it being returned), or whole as a bundle exchange'; end if;
      if v_item.exchanged_at is not null then raise exception 'An item on this invoice has already been exchanged'; end if;
      v_qty := coalesce(nullif(v_line->>'quantity', '')::integer, v_item.quantity);
      if v_qty <> v_item.quantity then raise exception 'Return the full quantity of the purchased line in 3A'; end if;
      v_prod := v_item.product_id;
      select selling_price into v_price from public.store_product_prices
       where store_id = p_processing_store_id and product_id = v_prod and is_active = true;
      if v_price is null then raise exception 'Returned product has no active price at the processing store'; end if;
      v_c := public.exchange_credit_value(v_item.id, p_processing_store_id, null, null);
      v_plain := v_plain + 1;
    else
      -- An item of a bundle (create_bundle_component_exchange).
      if v_item.line_kind <> 'promotion' then raise exception 'That line is not a bundle'; end if;
      if v_item.exchanged_at is not null then raise exception 'This bundle has already been fully exchanged'; end if;
      select b.quantity into v_have from public.bundle_line_components(v_item.id) b where b.product_id = v_prod;
      if v_have is null then raise exception 'That product is not a component of this bundle'; end if;
      v_qty := nullif(v_line->>'quantity', '')::integer;
      if v_qty is null or v_qty <= 0 or v_qty > v_have then
        raise exception 'Invalid component quantity (bundle has % of that product)', v_have; end if;
      if exists (select 1 from jsonb_array_elements(coalesce(v_item.component_exchanged, '[]'::jsonb)) e
                  where (e->>'product_id')::uuid = v_prod) then
        raise exception 'That component has already been exchanged'; end if;
      select selling_price into v_price from public.store_product_prices
       where store_id = p_processing_store_id and product_id = v_prod and is_active = true;
      if v_price is null then raise exception 'Component has no active price at the processing store'; end if;
      v_c := public.exchange_credit_value(v_item.id, p_processing_store_id, v_prod, v_qty);
      v_comp := v_comp + 1;
    end if;

    select product_type into v_ptype from public.products where id = v_prod;
    if v_side_type is null then v_side_type := v_ptype;
    elsif v_ptype is distinct from v_side_type then raise exception 'All returned items must be the same product type'; end if;

    -- 568 (the Owner, 24 Dec 2026): today's price, whatever was paid for it.
    v_cr := (v_c->>'credit')::numeric;
    if v_cr is null then raise exception 'A returned item could not be valued at the processing store'; end if;
    v_credit := v_credit + v_cr;
    v_todays := v_todays + coalesce((v_c->>'todays')::numeric, 0);
    v_paid := v_paid + coalesce((v_c->>'paid')::numeric, 0);
    v_lines := v_lines || jsonb_build_array(jsonb_build_object('invoice_item_id', v_item.id, 'product_id', v_prod,
      'quantity', v_qty, 'credit', v_cr, 'bundle_item', v_bundle));
  end loop;

  -- ---- Replacement side: the same type, a price here, the stock for their sum ----
  for v_line in select * from jsonb_array_elements(p_replacement) loop
    v_prod := nullif(v_line->>'product_id', '')::uuid;
    v_qty := nullif(v_line->>'quantity', '')::integer;
    if v_qty is null or v_qty <= 0 then raise exception 'Replacement quantity must be greater than zero'; end if;
    select product_type into v_ptype from public.products where id = v_prod;
    if v_ptype is null then raise exception 'Replacement product not found'; end if;
    if v_ptype <> v_side_type then
      raise exception 'Own products may only be exchanged for own products, and third-party for third-party'; end if;
    select selling_price into v_price from public.store_product_prices
     where store_id = p_processing_store_id and product_id = v_prod and is_active = true;
    if v_price is null then raise exception 'A replacement product has no active price at the processing store'; end if;
    v_repl := v_repl + v_price * v_qty;
  end loop;
  -- Two rows of one product are checked together, not each alone.
  for r in select (x->>'product_id')::uuid as product_id, sum((x->>'quantity')::integer) as qty
             from jsonb_array_elements(p_replacement) x group by 1 loop
    select current_qty into v_avail from public.store_inventory
     where store_id = p_processing_store_id and product_id = r.product_id for update;
    if coalesce(v_avail, 0) < r.qty then
      raise exception 'Insufficient replacement stock at the processing store: % has %, and % is asked for',
        (select name from public.products where id = r.product_id), coalesce(v_avail, 0), r.qty; end if;
  end loop;

  -- ---- Money: the pooled credit against the replacement ----
  v_credit := round(v_credit, 2);
  v_topup := round(v_repl - v_credit, 2);
  if v_topup < 0 then v_nonref := -v_topup; v_topup := 0; end if;   -- non-refundable, no money moves
  -- 568: a manual discount on the additional charge; what is left of it is due.
  v568_charge := v_topup;
  v568_disc := public.exchange_manual_discount(v568_charge, p_manual_discount, p_manual_discount_reason);
  v_topup := v568_charge - v568_disc;
  -- 408: never a Wallet method, nothing when nothing is due, never more than
  -- is due. Part of a top-up may still be owed on the replacement invoice.
  perform public.exchange_assert_payments(p_payments, v_topup, false);

  -- ---- The exchange: plain lines only keep the EX- number and kind 'product',
  -- bundle items only the EXC- number and 'bundle_component'; a mix is EXC-
  -- and 'items' ----
  v_kind := case when v_comp = 0 then 'product' when v_plain = 0 then 'bundle_component' else 'items' end;
  v_no := case when v_comp = 0 then 'EX-' else 'EXC-' end
          || to_char(now() at time zone 'Asia/Singapore', 'YYYYMMDD') || '-' || substr(gen_random_uuid()::text, 1, 6);
  insert into public.product_exchanges
    (exchange_no, original_invoice_id, customer_id, processing_store_id, exchange_affiliate_id,
     returned_credit_total, replacement_total, topup_amount, nonrefundable_amount,
     status, exchange_kind, reason, notes, created_by, locked_at,
     manual_discount, manual_discount_reason)  -- 568
  values (v_no, p_original_invoice_id, v_inv.customer_id, p_processing_store_id, public.exchange_inherited_affiliate(v_inv.affiliate_id),
     v_credit, v_repl, v_topup, v_nonref, 'completed', v_kind, p_reason, p_notes, auth.uid(), now(),
     v568_disc, case when v568_disc > 0 then btrim(p_manual_discount_reason, E' \t\r\n') end)
  returning id into v_ex_id;

  -- ---- Returned items: a row each with its credit, stock back, the line marked ----
  for v_line in select * from jsonb_array_elements(v_lines) loop
    v_prod := (v_line->>'product_id')::uuid;
    v_qty := (v_line->>'quantity')::integer;
    v_cr := (v_line->>'credit')::numeric;
    insert into public.product_exchange_items (exchange_id, direction, original_invoice_item_id, product_id, quantity, unit_price, line_total)
    values (v_ex_id, 'returned', (v_line->>'invoice_item_id')::uuid, v_prod, v_qty, round(v_cr / v_qty, 2), v_cr);
    insert into public.store_inventory (store_id, product_id, current_qty)
      values (p_processing_store_id, v_prod, v_qty)
      on conflict (store_id, product_id) do update set current_qty = public.store_inventory.current_qty + excluded.current_qty, updated_at = now();
    insert into public.stock_movements (product_id, movement_type, to_store_id, quantity, notes, created_by)
      values (v_prod, 'exchange_return_in', p_processing_store_id, v_qty, 'Exchange ' || v_no || ' — returned', auth.uid());
    if (v_line->>'bundle_item')::boolean then
      -- The bundle line stays: this item of it is marked exchanged.
      update public.invoice_items
         set component_exchanged = coalesce(component_exchanged, '[]'::jsonb)
               || jsonb_build_object('product_id', v_prod, 'qty', v_qty, 'exchange_id', v_ex_id)
       where id = (v_line->>'invoice_item_id')::uuid;
    else
      update public.invoice_items set exchanged_at = now(), exchange_id = v_ex_id
       where id = (v_line->>'invoice_item_id')::uuid;
    end if;
  end loop;

  -- ---- Replacement items: record, deduct stock ----
  for v_line in select * from jsonb_array_elements(p_replacement) loop
    v_prod := (v_line->>'product_id')::uuid;
    v_qty := (v_line->>'quantity')::integer;
    select selling_price into v_price from public.store_product_prices
     where store_id = p_processing_store_id and product_id = v_prod and is_active = true;
    insert into public.product_exchange_items (exchange_id, direction, product_id, quantity, unit_price, line_total)
    values (v_ex_id, 'replacement', v_prod, v_qty, v_price, v_price * v_qty);
    update public.store_inventory set current_qty = current_qty - v_qty, updated_at = now()
     where store_id = p_processing_store_id and product_id = v_prod;
    insert into public.stock_movements (product_id, movement_type, from_store_id, quantity, notes, created_by)
      values (v_prod, 'exchange_replacement_out', p_processing_store_id, v_qty, 'Exchange ' || v_no || ' — replacement', auth.uid());
  end loop;

  -- ---- Top-up payments ----
  if v_topup > 0 then
    for v_line in select * from jsonb_array_elements(coalesce(p_payments, '[]'::jsonb)) loop
      insert into public.product_exchange_payments (exchange_id, payment_method_id, amount, reference)
      values (v_ex_id, nullif(v_line->>'payment_method_id', '')::uuid, (v_line->>'amount')::numeric, nullif(v_line->>'reference', ''));
    end loop;
  end if;

  perform public.write_audit_ex('product_exchanges', v_ex_id, 'exchange_completed', null,
    jsonb_build_object('exchange_no', v_no, 'kind', v_kind, 'returned', v_lines,
                       'credit', v_credit, 'replacement', v_repl, 'topup', v_topup, 'nonrefundable', v_nonref,
                       'credit_todays_price', round(v_todays, 2), 'credit_paid', round(v_paid, 2))
      || case when v568_disc > 0 then jsonb_build_object('charge_before_discount', v568_charge, 'manual_discount', v568_disc,  -- 568
           'manual_discount_reason', btrim(p_manual_discount_reason, E' \t\r\n')) else '{}'::jsonb end,
    'exchanges', p_reason, p_processing_store_id);

  return jsonb_build_object('success', true, 'id', v_ex_id, 'exchange_no', v_no, 'kind', v_kind,
    'credit', v_credit, 'replacement', v_repl, 'topup', v_topup, 'nonrefundable', v_nonref,
    'manual_discount', v568_disc);  -- 568
end $function$;

CREATE OR REPLACE FUNCTION public.create_exchange_with_details(p_kind text, p_payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_res jsonb; v_id uuid; v_inv uuid; v_arr jsonb; v_settle jsonb;
 v424_inst jsonb; v424_method uuid; v424_months numeric;  -- 424: the instalment label
begin
  perform public.inventory_manager_guard('invoice');  -- 540 (security audit of 17 Nov 2026, M13; the user, 25 Nov 2026: "Stock only")
 perform public.require_active_staff();  -- 424 (406's check): active staff only, else 42501
 -- 455: 'items', several returned items in any mix (create_items_exchange)
 if p_kind not in ('product','bundle','bundle_component','items') then
  raise exception 'Unknown exchange kind %',p_kind; end if;
 -- 568: the two older kinds, which the page no longer sends, take no manual
 -- discount: refused, never dropped without a word.
 if p_kind in ('product','bundle_component') and coalesce(nullif(p_payload->>'manual_discount','')::numeric,0)<>0 then
  raise exception 'A manual discount cannot be given on this kind of exchange. Reload the page and make the exchange again.'; end if;

 if p_kind='product' then
  v_res:=public.create_product_exchange(
    (p_payload->>'original_invoice_id')::uuid,(p_payload->>'processing_store_id')::uuid,
    coalesce(p_payload->'returned','[]'::jsonb),coalesce(p_payload->'replacement','[]'::jsonb),
    coalesce(p_payload->'payments','[]'::jsonb),p_payload->>'reason',p_payload->>'notes',
    coalesce((p_payload->>'foc')::boolean,false),
    nullif(p_payload->>'foc_reason_id','')::uuid,p_payload->>'foc_reason');
 elsif p_kind='bundle' then
  v_res:=public.create_bundle_exchange(
    (p_payload->>'original_invoice_id')::uuid,(p_payload->>'processing_store_id')::uuid,
    (p_payload->>'original_invoice_item_id')::uuid,(p_payload->>'new_promotion_id')::uuid,
    coalesce(p_payload->'payments','[]'::jsonb),p_payload->>'reason',p_payload->>'notes',
    nullif(p_payload->>'manual_discount','')::numeric,p_payload->>'manual_discount_reason');  -- 568
 elsif p_kind='items' then
  -- 455 (the Owner, 22 Oct 2026: "Both kinds, any mix"): plain product lines
  -- and items of bundles returned together, in one exchange.
  v_res:=public.create_items_exchange(
    (p_payload->>'original_invoice_id')::uuid,(p_payload->>'processing_store_id')::uuid,
    coalesce(p_payload->'returned','[]'::jsonb),coalesce(p_payload->'replacement','[]'::jsonb),
    coalesce(p_payload->'payments','[]'::jsonb),p_payload->>'reason',p_payload->>'notes',
    nullif(p_payload->>'manual_discount','')::numeric,p_payload->>'manual_discount_reason');  -- 568
 else
  v_res:=public.create_bundle_component_exchange(
    (p_payload->>'original_invoice_id')::uuid,(p_payload->>'processing_store_id')::uuid,
    (p_payload->>'original_invoice_item_id')::uuid,(p_payload->>'component_product_id')::uuid,
    coalesce((p_payload->>'component_qty')::int,1),
    coalesce(p_payload->'replacement','[]'::jsonb),
    coalesce(p_payload->'payments','[]'::jsonb),p_payload->>'reason',p_payload->>'notes');
 end if;

 v_id:=coalesce(nullif(v_res->>'exchange_id','')::uuid,nullif(v_res->>'id','')::uuid);
 if v_id is null then
  raise exception 'The exchange was created but its id could not be read back'; end if;

 v_res:=v_res || public.set_exchange_details(v_id,
   coalesce(p_payload->'served_by','[]'::jsonb),
   coalesce(p_payload->'affiliate','{"mode":"inherit"}'::jsonb),
   nullif(p_payload->>'raised_by','')::uuid,
   nullif(p_payload->>'exchange_date','')::date,
   p_payload->>'notes');

 -- 424: an instalment on the additional payment is a label on money taken
 -- now, as on any invoice: the replacement invoice records its method and
 -- months. Its method must be one the money was taken through.
 v424_inst:=p_payload->'instalment';
 if v424_inst is not null and jsonb_typeof(v424_inst)<>'null' then
  if jsonb_typeof(v424_inst)<>'object' then
   raise exception 'The instalment must say its payment method and months'; end if;
  v424_method:=nullif(v424_inst->>'method_id','')::uuid;
  v424_months:=nullif(v424_inst->>'months','')::numeric;
  if v424_method is null or v424_months is null or v424_months<=0 or v424_months<>trunc(v424_months) then
   raise exception 'An instalment needs its payment method and a positive whole number of months'; end if;
  if not exists(select 1 from jsonb_array_elements(coalesce(p_payload->'payments','[]'::jsonb)) x
                 where nullif(x->>'payment_method_id','')::uuid=v424_method
                   and coalesce(nullif(x->>'amount','')::numeric,0)>0) then
   raise exception 'The instalment''s payment method must be one the money was taken through'; end if;
  set constraints public.exchange_creates_invoice immediate;
  select id into v_inv from public.invoices where exchange_id=v_id and is_exchange;
  if v_inv is null then
   raise exception 'This exchange has no replacement invoice, so its instalment cannot be recorded'; end if;
  update public.invoices
     set instalment_category='in_house',instalment_method_id=v424_method,instalment_months=v424_months::integer
   where id=v_inv;
  v_res:=v_res||jsonb_build_object('exchange_invoice_id',v_inv,
    'instalment',jsonb_build_object('method_id',v424_method,'months',v424_months::integer));
 end if;

 v_arr:=coalesce(p_payload->'arrangements','[]'::jsonb);
 if jsonb_array_length(v_arr)>0 then
  -- Bring the replacement invoice into existence now so its arrangement can be
  -- written in this same transaction.
  set constraints public.exchange_creates_invoice immediate;
  select id into v_inv from public.invoices where exchange_id=v_id and is_exchange;
  if v_inv is null then
   raise exception 'This exchange has no replacement invoice, so an instalment cannot be attached to it'; end if;
  v_settle:=public.record_invoice_settlement(v_inv,jsonb_build_object('arrangements',v_arr),
    coalesce(nullif(p_payload->>'request_id','')::uuid,v_id));
  v_res:=v_res||jsonb_build_object('exchange_invoice_id',v_inv,'settlement',v_settle);
 end if;

 return v_res;
end $function$;

CREATE OR REPLACE FUNCTION public.create_exchange_invoice(p_exchange_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_ex public.product_exchanges%rowtype;
  v_orig public.invoices%rowtype;
  v_inv_id uuid; v_no text;
  v_repl_total numeric := 0; v_deduction numeric; v_credit_applied numeric;
  v_alloc numeric := 0; v_line_disc numeric; v_running numeric := 0;
  v_received numeric := 0;   -- what was actually handed over at the counter
  v_li record; v_n integer; v_i integer := 0;
  v_creator_role user_role;
  v424_day date; v424_at timestamptz;  -- 424: the day the replacement sale counts on
  v568_disc numeric;  -- 568: the exchange's manual discount
begin
  select * into v_ex from public.product_exchanges where id = p_exchange_id for update;
  if not found then raise exception 'Exchange not found'; end if;
  if v_ex.exchange_invoice_id is not null then return v_ex.exchange_invoice_id; end if;   -- idempotent
  if v_ex.status is distinct from 'completed' then
    raise exception 'Only a completed exchange can produce an exchange invoice'; end if;

  select * into v_orig from public.invoices where id = v_ex.original_invoice_id;

  select coalesce(sum(line_total),0), count(*) into v_repl_total, v_n
    from public.product_exchange_items where exchange_id = p_exchange_id and direction = 'replacement';

  -- Deduction = everything that is NOT paid top-up:
  --   applied returned credit + any FOC-waived amount. Never negative.
  v_credit_applied := least(coalesce(v_ex.returned_credit_total,0)
                            - coalesce(v_ex.nonrefundable_amount,0), v_repl_total);
  if v_credit_applied < 0 then v_credit_applied := 0; end if;
  v_deduction := v_repl_total - coalesce(v_ex.topup_amount,0);
  if v_deduction < 0 then v_deduction := 0; end if;
  if v_deduction > v_repl_total then v_deduction := v_repl_total; end if;
  -- 568: the manual discount is part of it, and is kept as on any invoice:
  -- in manual_discount with its internal reason, not on the lines below. The
  -- lines' discounts are the credit (and FOC) only, as the Discounts report
  -- and affiliate commission read them: both see the net top-up.
  v568_disc := least(coalesce(v_ex.manual_discount, 0), v_deduction);

  v_no := public.next_exchange_invoice_no(v_ex.processing_store_id);

  -- 424 (the Owner, 9 Oct 2026): the replacement sale counts on the exchange
  -- date staff chose (set_exchange_details), never before the 1st of this
  -- month in Singapore, so a month already sent to Xero is not changed. On
  -- any day other than the one it is saved, the invoice's date, its paid date
  -- (commission) and its payments' date (the Sales reports and the Xero
  -- export) are that day, at its start, as a back-dated invoice payment is
  -- written. Saved on that day, nothing changes.
  v424_day := greatest(coalesce(v_ex.exchange_date, (v_ex.created_at at time zone 'Asia/Singapore')::date),
                       date_trunc('month', public.sg_today()::timestamp)::date);
  if v424_day <> (v_ex.created_at at time zone 'Asia/Singapore')::date then
    v424_at := v424_day::timestamp at time zone 'Asia/Singapore';
  end if;

  -- Money that actually arrived. An unpaid balance is owed, not assumed.
  select coalesce(sum(amount),0) into v_received
    from public.product_exchange_payments where exchange_id = p_exchange_id;

  insert into public.invoices
    (invoice_no, store_id, customer_id, affiliate_id, created_by, status,
     subtotal, discount_total, manual_discount, manual_discount_reason, total_amount, paid_amount, notes,  -- 568: the reason
     is_exchange, exchange_id, exchange_credit_total,
     has_foc, is_full_foc, foc_total,
     paid_at, locked_at, created_at, business_date)
  values
    (v_no, v_ex.processing_store_id, v_ex.customer_id,
     -- The exchange's own affiliate, in the invoice's model. The older
     -- affiliate_id column references the legacy affiliates table and
     -- cannot satisfy this column's foreign key.
     v_ex.exchange_affiliate_id, v_ex.created_by,
     case when coalesce(v_ex.topup_amount,0) <= 0 then 'paid'::invoice_status
          when v_received >= coalesce(v_ex.topup_amount,0) then 'paid'::invoice_status
          when v_received > 0 then 'partially_paid'::invoice_status
          else 'unpaid'::invoice_status end,
     v_repl_total, v_deduction, nullif(v568_disc, 0), case when v568_disc > 0 then v_ex.manual_discount_reason end,  -- 568
     coalesce(v_ex.topup_amount,0), v_received,
     'Exchange ' || v_ex.exchange_no || ' of invoice ' || coalesce(v_orig.invoice_no, '?')
       || case when v_ex.reason is not null then ' — ' || v_ex.reason else '' end,
     true, p_exchange_id, v_credit_applied,
     coalesce(v_ex.is_foc,false), (coalesce(v_ex.is_foc,false) and coalesce(v_ex.topup_amount,0) = 0
                                   and v_repl_total > 0 and v_deduction >= v_repl_total),
     coalesce(v_ex.foc_amount,0),
     case when coalesce(v_ex.topup_amount,0) <= 0 or v_received >= coalesce(v_ex.topup_amount,0)
          then coalesce(v424_at, v_ex.created_at) end, now(), v_ex.created_at,
     v424_day)  -- 424: the exchange's day
  returning id into v_inv_id;

  -- Replacement lines at FULL value; the deduction is allocated across them
  -- as line_discount (last line takes the rounding remainder), which is what
  -- scales affiliate commission down to the top-up share automatically.
  for v_li in
    select * from public.product_exchange_items
     where exchange_id = p_exchange_id and direction = 'replacement'
     order by id
  loop
    v_i := v_i + 1;
    if v_repl_total > 0 then
      if v_i < v_n then
        v_line_disc := round((v_deduction - v568_disc) * v_li.line_total / v_repl_total, 2);  -- 568
        v_running := v_running + v_line_disc;
      else
        v_line_disc := round(v_deduction - v568_disc - v_running, 2);   -- remainder-safe (568: less the manual discount)
      end if;
    else
      v_line_disc := 0;
    end if;
    insert into public.invoice_items
      (invoice_id, line_kind, product_id, quantity, unit_price, line_total,
       line_discount, price_source, store_id_snapshot, original_price)
    values
      (v_inv_id, 'product', v_li.product_id, v_li.quantity, v_li.unit_price, v_li.line_total,
       v_line_disc, 'exchange', v_ex.processing_store_id, v_li.unit_price);
  end loop;

  -- Top-up payments appear as invoice payments (locked).
  insert into public.invoice_payments
    (invoice_id, payment_method_id, amount, payment_reference, received_by, created_at, locked_at, effective_at)
  select v_inv_id, payment_method_id, amount, reference, v_ex.created_by, created_at, now(),
         v424_at  -- 424: the exchange's day, when it is not the day it was saved
    from public.product_exchange_payments where exchange_id = p_exchange_id;

  -- Whoever actually SERVED the exchange is its service staff, so the staff
  -- commission on the top-up is split between them by the existing rules.
  -- The person who raised the document earns nothing for having typed it.
  insert into public.invoice_service_staff (invoice_id, staff_id)
  select v_inv_id, s.staff_id
    from public.product_exchange_service_staff s
    join public.profiles p on p.id = s.staff_id
   where s.exchange_id = v_ex.id
     and p.role in ('owner','manager','staff')
  on conflict (invoice_id, staff_id) do nothing;
  -- An exchange recorded before service staff existed keeps the attribution
  -- it was written with, rather than being reinterpreted now.
  if not exists (select 1 from public.product_exchange_service_staff where exchange_id = v_ex.id) then
    select role into v_creator_role from public.profiles where id = v_ex.created_by;
    if v_creator_role in ('owner','manager','staff') then
      insert into public.invoice_service_staff (invoice_id, staff_id)
      values (v_inv_id, v_ex.created_by) on conflict (invoice_id, staff_id) do nothing;
    end if;
  end if;

  -- Commissions — both engines see the paid top-up value only:
  --   affiliate: line_total - line_discount = allocated top-up
  --   staff:     invoices.total_amount      = top-up
  -- commission waits for the money: nothing is earned on an additional
  -- charge that has not been received. A later receipt earns it through
  -- record_invoice_payment, the same way every other invoice does.
  if coalesce(v_ex.topup_amount,0) <= 0 or v_received >= coalesce(v_ex.topup_amount,0) then
    perform public.earn_invoice_commission(v_inv_id);
    perform public.earn_staff_commission(v_inv_id);
  end if;
  -- 357: the replacement invoice is inserted, not updated, so the trigger never
  -- sees a top-up received in part. Sync it here.
  perform public.sync_instalment_commissions(v_inv_id, 'Exchange top-up received', v424_day);  -- 424: on the exchange's day

  update public.product_exchanges set exchange_invoice_id = v_inv_id where id = p_exchange_id;

  perform public.write_audit_ex('invoices', v_inv_id, 'exchange_invoice_created', null,
    jsonb_build_object('invoice_no', v_no, 'exchange_no', v_ex.exchange_no,
                       'original_invoice', v_orig.invoice_no,
                       'gross_replacement', v_repl_total,
                       'exchange_credit', v_credit_applied,
                       'foc_waived', coalesce(v_ex.foc_amount,0),
                       'net_topup', coalesce(v_ex.topup_amount,0),
                       'business_date', v424_day)  -- 424: the day it counts on
      || case when v568_disc > 0 then jsonb_build_object('manual_discount', v568_disc) else '{}'::jsonb end,  -- 568
    'exchange', v_ex.reason, v_ex.processing_store_id);

  return v_inv_id;
end $function$;

drop function public.report_exchange_invoices(uuid,date,date);

CREATE OR REPLACE FUNCTION public.report_exchange_invoices(p_store_id uuid DEFAULT NULL::uuid, p_from date DEFAULT NULL::date, p_to date DEFAULT NULL::date)
 RETURNS TABLE(exchange_id uuid, exchange_no text, invoice_no text, store_name text, customer_name text, created_at timestamp with time zone, returned_credit numeric, replacement_total numeric, topup_amount numeric, nonrefundable_amount numeric, is_foc boolean, foc_amount numeric, exchange_date date, manual_discount numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select public.inventory_manager_guard('stock');  -- 540 (security audit of 17 Nov 2026, M13; the user, 25 Nov 2026: "Stock only")
  select e.id, e.exchange_no, i.invoice_no, s.name, c.full_name, e.created_at,
         e.returned_credit_total, e.replacement_total, e.topup_amount,
         e.nonrefundable_amount, coalesce(e.is_foc,false), coalesce(e.foc_amount,0),
         -- 424: the exchange's day: the exchange date staff chose, else the
         -- Singapore date it was saved. Its replacement sale counts on it.
         coalesce(e.exchange_date, (e.created_at at time zone 'Asia/Singapore')::date),
         e.manual_discount  -- 568: taken off the additional charge by hand (topup_amount is what was left)
    from public.product_exchanges e
    left join public.invoices i on i.exchange_id = e.id and i.is_exchange = true
    join public.stores s on s.id = e.processing_store_id
    left join public.customers c on c.id = e.customer_id
   where (p_store_id is null or e.processing_store_id = p_store_id)
     -- 424: the exchange's day (367: the Singapore date it was saved, when it
     -- has no exchange date).
     and (p_from is null or coalesce(e.exchange_date, (e.created_at at time zone 'Asia/Singapore')::date) >= p_from)
     and (p_to is null or coalesce(e.exchange_date, (e.created_at at time zone 'Asia/Singapore')::date) <= p_to)
     and (public.current_user_role() in ('owner','manager','admin','inventory_manager')
          or public.user_has_store_access(e.processing_store_id))
   order by coalesce(e.exchange_date, (e.created_at at time zone 'Asia/Singapore')::date) desc, e.created_at desc
$function$;

CREATE OR REPLACE FUNCTION public.correct_invoice(p_invoice_id uuid, p_items jsonb, p_header jsonb, p_reason text, p_request_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare i public.invoices%rowtype; n public.invoices%rowtype; c record; same_lines boolean; same_header boolean; v356_prices jsonb; v356_worth jsonb;
 v_snapshot jsonb; v_rev int; v_paid numeric; v_status public.invoice_status; v_staff jsonb;
 v_operational boolean; v_stock_change boolean; v_had_stock boolean; v_after jsonb;
 v362_before jsonb; v362_therapy jsonb := '{}'::jsonb;
 v393_before uuid[];  -- 393: the lines before this correction
 v399_open boolean := false;  -- 399: not yet paid in full: stock moves only if this settles it
 v416_v record; v416_have integer;  -- 416: a voucher's stock when a correction settles the invoice
 v416_r record; v416_back jsonb; v416_kept jsonb; v416_settles text;  -- 416: vouchers when the FOC is removed
 v416_pre uuid[];  -- 416: the movement rows that record what Confirm FOC took, written by this save
 v416_seen uuid[];  -- 416: the invoice's movement rows before this save takes stock
 -- 377: v377_staff, a staff member correcting a settled invoice they may
 -- (staff_may_correct_invoice). v377_ask, added to a refusal only an Owner or
 -- Manager can resolve, for any staff member (paid or unpaid); empty for
 -- every other role, whose messages stay word for word.
 v377_staff boolean := false;
 v457_settled boolean;  -- 457: corrected as a settled invoice (an Owner or Manager, a reason)
 v458_rentals jsonb := '[]'::jsonb;  -- 458: what this correction did to the invoice's rentals
 v497_special jsonb := '[]'::jsonb;  -- 497: what this correction did to the invoice's special sales
 v464_lines uuid[];  -- 464: the voucher lines this save raised or added
 v377_ask text := case when public.current_user_role() = 'staff'
                       then '. Only an Owner or Manager can do this, so ask one to do it first' else '' end;
begin
  perform public.inventory_manager_guard('invoice');  -- 540 (security audit of 17 Nov 2026, M13; the user, 25 Nov 2026: "Stock only")
 select * into i from public.invoices where id=p_invoice_id for update;
 if not found or i.deleted_at is not null then raise exception 'Invoice not found'; end if;
 if not public.user_has_store_access(i.store_id) then raise exception 'No access to this invoice'; end if;
 -- 457 (the Owner, 22 Oct 2026): every invoice has its correct path. A
 -- settled one is corrected by an Owner or Manager (or staff where 377
 -- allows), with a reason: not a draft or unpaid invoice, or one with a
 -- payment (as before), or one ever settled (locked_at: a completed FOC
 -- whose FOC a correction took off is unpaid again but locked, and
 -- can_edit_invoice refused it to everyone), or a refund top-up or an
 -- exchange's replacement invoice (can_edit_invoice never lets anyone edit
 -- them; update_invoice_internal keeps their lines). The rest, a draft or
 -- unpaid invoice never settled with no payment, is an ordinary edit.
 v457_settled := i.status not in ('draft','unpaid') or i.locked_at is not null
   or coalesce(i.is_topup,false) or coalesce(i.is_exchange,false)
   or exists(select 1 from public.invoice_payments where invoice_id=i.id);
 if v457_settled then
   -- 377: staff correct a paid or part-paid invoice of their own store
   -- (staff_may_correct_invoice); the money in it stays with an Owner or
   -- Manager, through the payment and price checks further down.
   v377_staff := public.staff_may_correct_invoice(i.id);
   if not public.is_owner_or_manager() and not v377_staff then
     if public.current_user_role() = 'staff' then
       raise exception 'Only an Owner or Manager can correct this invoice. Staff can correct a paid or part-paid invoice of their own store while no refund or cancellation request is waiting on it'; end if;
     raise exception 'Only an Owner or Manager can correct this invoice'; end if;
   if nullif(trim(p_reason),'') is null then raise exception 'A correction reason is required'; end if;
 end if;
 if not v457_settled and not public.can_edit_invoice(i.id) then raise exception 'You cannot edit this invoice'; end if;  -- 457: an ordinary edit only
 if public.invoice_revision_retry(i.id,p_request_id,jsonb_build_object('operation','correct','items',p_items,'header',p_header,'reason',p_reason)) then
   return public.invoice_financial_position(i.id)||jsonb_build_object('success',true,'replayed',true); end if;
 if p_header ? 'expected_edit_count' and (p_header->>'expected_edit_count')::int<>coalesce(i.edit_count,0) then
   raise exception 'This invoice was changed by another user. Reload it before saving.'; end if;
 if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items)=0 then raise exception 'Keep at least one line'; end if;
 -- 528 (security audit of 17 Nov 2026, M11; the user, 19 Nov 2026: "Owner/Manager for every
 -- change"): the affiliate on an invoice already made (it earns tier 1) is changed by an Owner
 -- or Manager only, in a correction as in set_invoice_affiliate, paid or unpaid. A change is
 -- another affiliate, or "none" where the customer's referrer earned (the explicit flag decides
 -- only when there is no affiliate); the affiliate the invoice has, sent again, is none.
 -- Checked before anything is written.
 if p_header ? 'affiliate_id'
    and (nullif(p_header->>'affiliate_id','')::uuid is distinct from i.affiliate_id
         or (i.affiliate_id is null and not coalesce(i.affiliate_selection_explicit,false)))
    and not public.is_owner_or_manager() then
   raise exception 'Only an Owner or Manager can change the affiliate on an invoice after it is made' using errcode = '42501'; end if;
 -- 370: the names of people on unchanged ticket lines.
 perform public.event_sync_ticket_names(i.id,p_items);
 same_lines:=public.invoice_all_lines_match(i.id,p_items);
 n:=i;
 if p_header ? 'customer_id' then n.customer_id:=nullif(p_header->>'customer_id','')::uuid; end if;
 if p_header ? 'store_id' then n.store_id:=nullif(p_header->>'store_id','')::uuid; end if;
 -- 377: a store move takes the sale, its stock and its commission to another
 -- store, so it stays with an Owner or Manager, even between two stores the
 -- staff member works at.
 if v377_staff and n.store_id is distinct from i.store_id then
   raise exception 'Only an Owner or Manager can move an invoice to another store'; end if;
 if p_header ? 'affiliate_id' then n.affiliate_id:=nullif(p_header->>'affiliate_id','')::uuid; n.affiliate_selection_explicit:=true; end if;
 if p_header ? 'notes' then n.notes:=p_header->>'notes'; end if;
 -- 456 (the Owner, 22 Oct 2026): the note printed on the invoice (Notes stay
 -- internal and never print). Named in the header: set (blank is none), up to
 -- 500 characters; not named: kept. A change is a change like any other: on
 -- a paid invoice it needs the reason, and the revision and the
 -- invoice_corrected audit row hold the whole row before and after.
 if p_header ? 'print_note' then
   n.print_note:=nullif(btrim(coalesce(p_header->>'print_note',''),E' \t\r\n'),'');
   if char_length(n.print_note)>500 then
     raise exception 'PRINT_NOTE_TOO_LONG: The note printed on the invoice can be at most 500 characters.'; end if;
 end if;
 if p_header ? 'manual_discount' then n.manual_discount:=(p_header->>'manual_discount')::numeric; end if;
 if p_header ? 'manual_discount_reason' then n.manual_discount_reason:=nullif(btrim(p_header->>'manual_discount_reason'),''); end if;
 if coalesce(n.manual_discount,0) > 0 and n.manual_discount is distinct from i.manual_discount and n.manual_discount_reason is null then
   raise exception 'MANUAL_DISCOUNT_REASON_REQUIRED: Give the internal reason for the manual discount.'; end if;
 if coalesce(n.manual_discount,0) <= 0 then n.manual_discount_reason:=null; end if;
 if p_header ? 'discount_voucher_id' then n.discount_voucher_id:=nullif(p_header->>'discount_voucher_id','')::uuid; end if;
 if p_header ? 'business_date' then n.business_date:=(p_header->>'business_date')::date; end if;
 -- 416: a date once set is kept, and a new date is never after today in
 -- Singapore (INVOICES-CREATE-11). An invoice saved with no date (before
 -- dates were required) may stay undated or be given a past date.
 if n.business_date is null and i.business_date is not null then
   raise exception 'Keep the invoice date; it cannot be cleared.'; end if;
 if n.business_date is distinct from i.business_date and n.business_date > public.sg_today() then
   raise exception 'The invoice date cannot be after today.'; end if;
 if p_header ? 'instalment_category' then
  n.instalment_category:=nullif(p_header->>'instalment_category','');
  n.instalment_method_id:=nullif(p_header->>'instalment_method_id','')::uuid;
  n.instalment_months:=nullif(p_header->>'instalment_months','')::int;
 end if;
 if p_header ? 'created_by' and nullif(p_header->>'created_by','')::uuid is distinct from i.created_by then
   if not public.is_owner_or_manager() then raise exception 'Only an Owner or Manager can correct invoice attribution'; end if;
   n.created_by:=nullif(p_header->>'created_by','')::uuid;
 end if;
 if not exists(select 1 from public.customers where id=n.customer_id and deleted_at is null) then raise exception 'Choose a non-deleted customer'; end if;
 if not public.user_has_store_access(n.store_id) then raise exception 'No access to the selected store'; end if;
 if n.affiliate_id is not null and not exists(select 1 from public.customer_affiliates where id=n.affiliate_id and deleted_at is null) then raise exception 'Affiliate not found'; end if;
 -- 396: a rental's late fee has no affiliate, explicitly (the Owner, 6 Oct 2026).
 if n.affiliate_id is not null and public.invoice_is_late_fee(i.id) then
   raise exception 'This invoice is a rental''s late fee: it has no affiliate and earns no commission.'; end if;
 if n.manual_discount<0 or n.save_earth_amount<0 then raise exception 'Discount cannot be negative'; end if;
 select coalesce(jsonb_agg(staff_id order by staff_id),'[]') into v_staff from public.invoice_service_staff where invoice_id=i.id;
 same_header:=to_jsonb(n)=to_jsonb(i) and (not(p_header ? 'service_staff') or
   v_staff=(select coalesce(jsonb_agg(x order by x),'[]') from jsonb_array_elements(p_header->'service_staff') x));
 if same_lines and same_header and coalesce(p_header->'payment_methods','[]')='[]'::jsonb and coalesce(p_header->'payment_corrections','[]')='[]'::jsonb and coalesce(p_header->'payment_removals','[]')='[]'::jsonb then
   if p_request_id is not null then
    perform public.correct_invoice_therapy_sessions(i.id,p_items,n.customer_id,n.store_id,p_reason,p_request_id);
 select coalesce(max(revision_no),0)+1 into v_rev from public.invoice_revisions where invoice_id=i.id;
    insert into public.invoice_revisions(invoice_id,revision_no,snapshot,after_snapshot,edited_by,edit_reason,request_id,request_hash)
     values(i.id,v_rev,jsonb_build_object('invoice',to_jsonb(i),'unchanged',true),jsonb_build_object('invoice',to_jsonb(i),'unchanged',true),
      auth.uid(),p_reason,p_request_id,md5(jsonb_build_object('operation','correct','items',p_items,'header',p_header,'reason',p_reason)::text));
   end if;

   return public.invoice_financial_position(i.id)||jsonb_build_object('success',true,'unchanged',true); end if;
 v_stock_change:=not public.invoice_operational_lines_match(i.id,p_items) or n.store_id<>i.store_id;
 v_operational:=v_stock_change or n.customer_id<>i.customer_id;
 if v_operational and public.invoice_untracked_voucher(i.id) and exists(select 1 from public.invoice_payments where invoice_id=i.id) then
  raise exception 'Review the original issued voucher units before changing their customer, store or invoice allocation%', v377_ask;
 end if;
 if v_operational and i.stock_snapshot_version is null and exists(select 1 from public.invoice_items where invoice_id=i.id and line_kind in ('promotion','voucher')) then
   raise exception 'Historical component snapshots need review before changing stock or selections; metadata can still be corrected%', v377_ask; end if;
 -- 410: by its dates as well (the nightly refresh may not have run yet).
 if v_operational and exists(select 1 from public.purchased_therapy_entitlements where invoice_id=i.id
     and public.purchased_therapy_status_on(status,activation_date,expiry_date,activation_deadline,public.sg_today()) in ('active','expired')) then
   raise exception 'Resolve the consumed therapy entitlement before changing its customer, store or invoice lines%', v377_ask; end if;
 -- 458 (the Owner, 22 Oct 2026, rules 4 and 5): while a rental is out with
 -- the customer a correction may change its rate, periods and "Due back" and
 -- any other line; not its machine or quantity, nor remove its line, nor move
 -- the invoice to another customer or store, each refused in words. Before,
 -- every change to the lines, customer or store was refused while any rental
 -- was out.
 if v_operational then perform public.invoice_rental_correction_check(i.id,p_items,n.customer_id,n.store_id); end if;
 -- Issued identifiers survive metadata-only corrections. A changed entitlement
 -- must be reconciled before its defining line/customer can change.
 if not same_lines and exists(select 1 from public.invoice_items it where it.invoice_id=i.id
    and it.credit_issued_at is not null and (not exists(
      select 1 from jsonb_array_elements(p_items) x where public.invoice_line_matches(it.id,x) or public.invoice_benefit_price_only(it.id,x)))) then
   raise exception 'Issued credit allocation requires reconciliation before changing its line or recipient%', v377_ask; end if;
 -- Which of the two corrections is this? Required whenever the customer or
 -- store changes and this invoice actually issued something.
 -- Only when the CUSTOMER changes. That is the correction with two meanings;
 -- a store move keeps the behaviour it has always had rather than growing a
 -- question about benefits it was not asking.
 if n.customer_id is distinct from i.customer_id
   and exists(select 1 from public.invoice_transferable_benefits(i.id)) then
  if coalesce(p_header->>'benefit_action','') not in ('transfer','keep') then
   raise exception 'BENEFIT_ACTION_REQUIRED: This invoice issued benefits. Choose whether to move the unused ones to the new customer (transfer) or leave them with whoever holds them now (keep).';
  end if;
 end if;
 if n.customer_id<>i.customer_id and exists(select 1 from public.invoice_line_credit_allocations where invoice_id=i.id and amount>reversed_amount) then
   raise exception 'Restore the original customer’s wallet-funded payment before changing the invoice customer%', v377_ask; end if;
 perform public.correct_invoice_therapy_sessions(i.id,p_items,n.customer_id,n.store_id,p_reason,p_request_id);
 select coalesce(max(revision_no),0)+1 into v_rev from public.invoice_revisions where invoice_id=i.id;
 v_snapshot:=jsonb_build_object('invoice',to_jsonb(i),'edited_from_status',i.status,
  'items',(select coalesce(jsonb_agg(to_jsonb(it) order by id),'[]') from public.invoice_items it where invoice_id=i.id),
  'selections',(select coalesce(jsonb_agg(to_jsonb(s)),'[]') from public.invoice_promotion_selections s join public.invoice_items it on it.id=s.invoice_item_id where it.invoice_id=i.id));
 insert into public.invoice_revisions(invoice_id,revision_no,snapshot,edited_by,edit_reason,request_id)
 values(i.id,v_rev,v_snapshot,auth.uid(),p_reason,p_request_id);
 v_had_stock:=exists(select 1 from public.stock_movements where invoice_id=i.id and movement_type::text='store_sale');
 -- 399: an invoice not yet paid in full holds no sale to put back: any
 -- store_sale on it is goods the customer took before paying in full (the
 -- Owner, 6 Oct 2026), and they stay out. So nothing is put back on the
 -- shelf here; the corrected lines must keep every product the customer
 -- has (invoice_goods_kept_check, below); and the goods left this store,
 -- so the store cannot change while they are out.
 v399_open := public.invoice_before_full_payment(i.id);
 if v399_open and n.store_id is distinct from i.store_id
    and exists(select 1 from public.invoice_goods_out(i.id)) then
   raise exception 'GOODS_HANDED_OVER: Goods on this invoice were handed over from its store before full payment, so it cannot move to another store. Record them as returned first (Record items returned on the invoice, Owner or Manager).'; end if;
 if v_stock_change and i.status not in ('cancelled','refunded') and v_had_stock and not v399_open then
   perform public.restore_invoice_stock(i.id,'Invoice correction: '||p_reason); end if;
 update public.invoices set store_id=n.store_id,customer_id=n.customer_id,affiliate_id=n.affiliate_id,affiliate_selection_explicit=n.affiliate_selection_explicit,notes=n.notes,print_note=n.print_note,  -- 456
  business_date=n.business_date,instalment_category=n.instalment_category,instalment_method_id=n.instalment_method_id,instalment_months=n.instalment_months,
  created_by=n.created_by,manual_discount_reason=n.manual_discount_reason,save_earth_applied=n.save_earth_applied,save_earth_label=n.save_earth_label,save_earth_amount=n.save_earth_amount
 where id=i.id;
 if not same_lines or (n.manual_discount,n.discount_voucher_id,n.save_earth_applied,n.save_earth_amount) is distinct from
   (i.manual_discount,i.discount_voucher_id,i.save_earth_applied,i.save_earth_amount)
   -- 384: when they change, not whenever the screen sends them, so a note,
   -- date, customer or payment correction leaves the invoice's money alone.
   or (p_header ? 'service_staff' and v_staff is distinct from
       (select coalesce(jsonb_agg(x order by x),'[]') from jsonb_array_elements(p_header->'service_staff') x)) then
  -- 396: a rental's late fee is set at its return and never rewritten here.
  if public.invoice_is_late_fee(i.id) then
    raise exception 'This invoice is a rental''s late fee, set at its Return: its line cannot be corrected. Correct a wrong payment on the payment itself (Correct amount / date); to give money back, refund or cancel the invoice.'; end if;
  perform set_config('invoice.manual_discount_reason',coalesce(n.manual_discount_reason,''),true);
  -- 356: settled credit lines' prices and worth before this correction.
  v356_prices := (select coalesce(jsonb_object_agg(x.id::text, x.unit_price), '{}'::jsonb) from public.invoice_items x
                   where x.invoice_id = i.id and x.line_kind in ('credit_package','premium_bundle')
                     and x.credit_issued_at is not null);
  v356_worth := (select coalesce(jsonb_object_agg(x.id::text, public.credit_line_paid_entitlement(x.id)), '{}'::jsonb)
                   from public.invoice_items x
                  where x.invoice_id = i.id and x.line_kind in ('credit_package','premium_bundle')
                    and x.credit_issued_at is not null);
  -- 362: the lines this correction removes or rewrites, and the therapy they
  -- issued, noted (and locked) before the lines are replaced.
  v362_before := public.therapy_units_before_correction(i.id,p_items);
  v393_before := array(select id from public.invoice_items where invoice_id = i.id);
  perform public.update_invoice_internal(i.id,n.customer_id,n.affiliate_id,p_items,n.manual_discount,n.notes,n.discount_voucher_id,
    coalesce(p_header->'service_staff',v_staff),p_reason,
    v457_settled);  -- 457: settled as worked out above
  perform set_config('invoice.manual_discount_reason','',true);
  -- 362: that therapy follows the corrected lines: kept, moved to a line this
  -- correction added, or closed if unused (refused if used).
  v362_therapy := public.settle_corrected_therapy_units(i.id,v362_before,p_reason,p_request_id);
  -- 355: a discount may not leave released paid credit above what the line is now worth.
  perform public.trim_released_paid_credit(i.id, coalesce(p_reason,'Invoice corrected'));
  -- 356: a settled credit line may not be made worth more than it was issued at:
  -- every settled line when the invoice's discounts changed, otherwise those
  -- whose own price went up.
  perform public.refuse_settled_credit_line_raise(i.id,
    case when (coalesce(n.manual_discount,0),n.discount_voucher_id,coalesce(n.save_earth_applied,false),coalesce(n.save_earth_amount,0))
              is distinct from
              (coalesce(i.manual_discount,0),i.discount_voucher_id,coalesce(i.save_earth_applied,false),coalesce(i.save_earth_amount,0)) then null
         else array(select x.id from public.invoice_items x
                     where x.invoice_id = i.id and x.credit_issued_at is not null
                       and x.unit_price > coalesce((v356_prices->>(x.id::text))::numeric, x.unit_price)) end,
    -- A discount cut (manual discount lowered, voucher changed or removed, Save
    -- Earth lowered) is held to what the line was issued at; otherwise a line
    -- already worth more after an allowed re-spread is held to that.
    case when coalesce(n.manual_discount,0) < coalesce(i.manual_discount,0)
              or n.discount_voucher_id is distinct from i.discount_voucher_id
              or coalesce(n.save_earth_amount,0) < coalesce(i.save_earth_amount,0)
              or (coalesce(i.save_earth_applied,false) and not coalesce(n.save_earth_applied,false))
         then '{}'::jsonb else v356_worth end);
  -- 356: money already received counts toward a credit line this correction added or swapped in.
  perform public.release_credit_package_paid_credit(i.id);
 end if;
 -- 416: Confirm FOC, and a correction that completed the invoice as FOC,
 -- took the limited vouchers it gave from stock with no
 -- invoice_voucher_movements row (rule 6), and deduct_invoice_stock nets
 -- voucher stock against those rows only. So before a save takes stock on
 -- a completed FOC invoice (its products change), or takes its FOC off, it
 -- records that take as rows ('Taken at Confirm FOC'): stock is not taken
 -- twice, a change to its products is not refused for want of the units it
 -- already took, and what rule 14 puts back comes off the rows. This is done
 -- here, before the correction summary stops, so its try records them the
 -- same way.
 -- How many: by voucher, the units the customer still has from the invoice
 -- less what its rows hold, wherever either sits, as deduct_invoice_stock
 -- nets them. (Counted store by store, a reopening's row at one store did
 -- not count for vouchers since moved to another, and was recorded again.)
 -- Where: at the stores that hold those vouchers, as they were before this
 -- save moves any, where their stock is out; the store whose rows lack the
 -- most first. Rule 14 and a cancel give that stock back at the vouchers'
 -- store, so each store's rows still add up. (Written at the invoice's
 -- store, they did not once an Owner had moved the invoice.)
 -- Which: only vouchers from voucher lines and promotion lines, the ones
 -- Confirm FOC takes stock for. A premium bundle takes its own vouchers'
 -- stock, and its vouchers keep the bundle line's id when they are moved
 -- or given again on a reopening, so the line's kind tells them apart.
 if i.status = 'completed_foc'
    and ((v_stock_change and v_had_stock)
         or not coalesce((select v.total_amount = 0 and v.has_foc from public.invoices v where v.id = i.id), false)) then
   with h as (  -- the vouchers the customer still has from the invoice's voucher and promotion lines
     select crv.voucher_id, crv.store_id, crv.quantity
       from public.invoice_benefit_values b
       join public.customer_reward_vouchers crv on crv.id = b.reward_voucher_id
       join public.vouchers vo on vo.id = crv.voucher_id
       join public.invoice_items it416 on it416.id = b.invoice_item_id
      where b.invoice_id = i.id and crv.status <> 'revoked' and vo.qty_type = 'limited' and crv.store_id is not null
        and it416.line_kind in ('voucher','promotion')
        and crv.source_type in ('invoice_voucher_sale','invoice_promotion_voucher','invoice_reopen','invoice_benefit_transfer')),
   l as (  -- by voucher and store: the units held there less what the rows hold there
     select u.voucher_id, u.store_id, sum(u.quantity)::integer as lack
       from (select h.voucher_id, h.store_id, h.quantity from h
             union all
             select mv.voucher_id, mv.store_id, -mv.quantity from public.invoice_voucher_movements mv
              where mv.invoice_id = i.id and mv.voucher_id in (select h.voucher_id from h)) u
      group by u.voucher_id, u.store_id),
   x as (  -- missing: what the voucher lacks in all; before: what the stores ahead of this one take of it
     select l.voucher_id, l.store_id, l.lack,
            sum(l.lack) over (partition by l.voucher_id) as missing,
            coalesce(sum(l.lack) over (partition by l.voucher_id order by l.lack desc, l.store_id
                                       rows between unbounded preceding and 1 preceding), 0) as before
       from l),
   ins as (
     insert into public.invoice_voucher_movements(invoice_id, voucher_id, store_id, quantity, reason, created_by)
     select i.id, x.voucher_id, x.store_id, least(x.lack, x.missing - x.before), 'Taken at Confirm FOC: ' || p_reason, auth.uid()
       from x where x.lack > 0 and x.missing > x.before
     returning id)
   select coalesce(array_agg(ins.id), '{}'::uuid[]) into v416_pre from ins;
 end if;
 -- 458 (the Owner, 22 Oct 2026, rules 3, 4, 5 and 7): the invoice's rentals
 -- follow the corrected lines, customer and store, here so the correction
 -- summary below says what they become before anyone saves.
 v458_rentals := public.invoice_rentals_follow_lines(i.id,v_snapshot->'items',p_reason);
 -- 497 (the user, 7 Nov 2026): and its special sales follow the corrected lines, here too
 -- so the correction summary says what they become before anyone saves.
 if not same_lines or (n.customer_id, n.store_id) is distinct from (i.customer_id, i.store_id) then  -- 498: a sale still waiting follows these too
   v497_special := public.invoice_special_sales_follow_lines(i.id,v_snapshot->'items',p_reason,p_request_id);
 end if;
 -- 416: preview_invoice_correction tries the correction up to here, inside
 -- a block it always undoes, to show the corrected total and status before
 -- anyone saves (INVOICES-CREATE-M1). It stops here, before any payment
 -- change, status, document or commission, and hands back the corrected
 -- invoice. Nothing it did is kept.
 if current_setting('invoice.correction_preview', true) = 'on' then
   -- First the checks the save makes further down that no payment change
   -- can alter, so a refusal they raise reaches the summary too: the stock
   -- the corrected lines take (what they took was put back above, and what
   -- Confirm FOC took was recorded just above), the goods a part-paid
   -- customer has kept, a birthday discount for a changed customer or date,
   -- and the vouchers taken when the corrected lines settle the invoice, as
   -- FOC or as paid with the money it holds. Stock that moves only because a
   -- payment change settles a part-paid invoice is not tried.
   if v_stock_change and i.status not in ('cancelled','refunded') and v_had_stock and not v399_open then
     perform public.deduct_invoice_stock(i.id, 'Correction preview'); end if;
   if v399_open then perform public.invoice_goods_kept_check(i.id); end if;
 perform public.invoice_special_kept_check(i.id);  -- 547 (the Owner, 27 Nov 2026, answer 8): paid or not
   if (n.customer_id, n.business_date) is distinct from (i.customer_id, i.business_date) then
     perform public.invoice_birthday_lines_check(i.id); end if;
   if i.status not in ('paid','completed_foc','cancelled','refunded','cancellation_requested','refund_requested') then
     v416_settles := case when exists (select 1 from public.invoices v where v.id = i.id and v.total_amount = 0 and v.has_foc)
                            then 'completed_foc'
                          when public.invoice_net_received(i.id) > 0
                               and public.invoice_net_received(i.id) >= public.invoice_charge_total(i.id)
                            then 'paid' end;
   end if;
   if v416_settles is not null then
     for v416_v in select t.item_id, t.quantity from public.invoice_stock_to_deduct(i.id) t
                    where t.kind <> 'product' and t.quantity > 0 loop
       v416_have := coalesce((select s.current_qty from public.voucher_store_stock s
                               where s.store_id = n.store_id and s.voucher_id = v416_v.item_id), 0);
       if v416_have < v416_v.quantity then
         raise exception 'Not enough stock of the voucher "%" in this store%: % left, % needed.',
           (select vo.name from public.vouchers vo where vo.id = v416_v.item_id),
           case when v416_settles = 'completed_foc' then ' to give it free' else '' end, v416_have, v416_v.quantity; end if;
     end loop;
   end if;
   raise exception using errcode = 'P0416', message = 'Correction preview',
     detail = (select jsonb_build_object('rentals', v458_rentals,  -- 458
                        'special', v497_special,  -- 497
                        'total', v.total_amount, 'has_foc', coalesce(v.has_foc, false),
                        'charge', public.invoice_charge_total(v.id),
                        'lines', coalesce((select jsonb_agg(jsonb_build_object('id', it.id,
                                     'label', public.invoice_line_label(it.id), 'quantity', it.quantity,
                                     'line_total', it.line_total, 'foc_amount', coalesce(it.foc_amount, 0),
                                     'line_discount', coalesce(it.line_discount, 0)) order by it.id)
                                   from public.invoice_items it where it.invoice_id = v.id), '[]'::jsonb))::text
                 from public.invoices v where v.id = i.id);
 end if;
 if p_header ? 'payment_methods' and jsonb_array_length(p_header->'payment_methods')>0 then
   perform public.correct_invoice_payment_methods(i.id,p_header->'payment_methods',p_reason); end if;
 -- 336: amount and date corrections and removals go through the same rules the
 -- per-payment buttons use, inside this transaction, each with a request id
 -- derived from this correction's so a replay cannot apply them twice.
 for c in select * from jsonb_array_elements(coalesce(p_header->'payment_corrections','[]'::jsonb)) loop
   -- 337: parts. One is the plain correction; two or more are a split.
   if jsonb_typeof(c.value->'parts') = 'array' and jsonb_array_length(c.value->'parts') > 1 then
     perform public.split_invoice_payment((c.value->>'payment_id')::uuid,c.value->'parts',coalesce(p_reason,'Invoice edited'),
       md5(coalesce(p_request_id::text,i.id::text)||'/split/'||(c.value->>'payment_id'))::uuid);
   else
     perform public.correct_invoice_payment((c.value->>'payment_id')::uuid,
       coalesce(c.value->'parts'->0->>'amount',c.value->>'amount')::numeric,
       coalesce(c.value->'parts'->0->>'date',c.value->>'date')::date,
       nullif(coalesce(c.value->'parts'->0->>'payment_method_id',c.value->>'payment_method_id'),'')::uuid,coalesce(p_reason,'Invoice edited'),
       md5(coalesce(p_request_id::text,i.id::text)||'/correct/'||(c.value->>'payment_id'))::uuid);
   end if;
 end loop;
 for c in select * from jsonb_array_elements_text(coalesce(p_header->'payment_removals','[]'::jsonb)) loop
   perform public.remove_invoice_payment(c.value::uuid,coalesce(p_reason,'Invoice edited'),
     md5(coalesce(p_request_id::text,i.id::text)||'/remove/'||c.value)::uuid);
 end loop;
 if (n.customer_id,n.store_id) is distinct from (i.customer_id,i.store_id) then
   if coalesce(p_header->>'benefit_action','') = 'transfer' then
   update public.purchased_therapy_entitlements set customer_id=n.customer_id,store_id=n.store_id,updated_at=now()
    where invoice_id=i.id and status in ('pending_activation','scheduled');
   end if;
   -- Only when asked. "keep" changes the invoice's customer and leaves the
   -- benefits where they are, which stays visible because the benefits are
   -- found through this invoice's own lines and sales rather than its customer.
   if coalesce(p_header->>'benefit_action','') = 'transfer' then
     perform public.move_invoice_benefits_to_customer(i.id,n.customer_id,n.store_id,
       coalesce(p_reason,'Invoice reassigned'));
   end if;
 end if;
 select * into n from public.invoices where id=i.id;
 -- 384: a Birthday discount is for this customer on this date, so a
 -- correction that moves either checks the invoice's birthday lines again.
 if (n.customer_id, n.business_date) is distinct from (i.customer_id, i.business_date) then
   perform public.invoice_birthday_lines_check(i.id); end if;
 v_paid:=public.invoice_net_received(i.id);
 v_status:=case when i.status in ('cancelled','refunded','cancellation_requested','refund_requested') then i.status
  when n.total_amount=0 and n.has_foc then 'completed_foc'::public.invoice_status
  when i.is_exchange and i.status='paid' and n.total_amount=0 then i.status  -- 568: an exchange with nothing to pay stays paid
  when v_paid>=public.invoice_charge_total(i.id) and v_paid>0 then 'paid'::public.invoice_status
  when v_paid>0 then 'partially_paid'::public.invoice_status else 'unpaid'::public.invoice_status end;
 -- 399: on an invoice not yet paid in full the corrected lines keep the
 -- goods the customer has, and stock is taken only if the correction
 -- settles it, then only what is not out already (deduct_invoice_stock is
 -- net). Before 399 every line was taken here, paid or not.
 if v399_open then perform public.invoice_goods_kept_check(i.id); end if;
 perform public.invoice_special_kept_check(i.id);  -- 547 (the Owner, 27 Nov 2026, answer 8): paid or not
 -- 416: what Confirm FOC took is recorded as rows further up, before the
 -- correction summary stops (rule 6).
 if v_stock_change and i.status not in ('cancelled','refunded') and v_had_stock
    and (not v399_open or v_status in ('paid','completed_foc')) then
   v416_seen := array(select mv.id from public.invoice_voucher_movements mv where mv.invoice_id = i.id);
   perform public.deduct_invoice_stock(i.id,'Invoice correction: '||p_reason);
   -- 416: a save that keeps the invoice completed FOC gives no voucher (they
   -- are given only when an invoice becomes settled), so it keeps no voucher
   -- stock either. What deduct_invoice_stock just took for a voucher line
   -- raised or added goes back, with a row that cancels its row. Kept, that
   -- row would later count as part of what Confirm FOC took, and the payment
   -- would take the unit again.
   -- 457 (the Owner, 22 Oct 2026): a save that leaves the invoice unpaid or
   -- part-paid gives no voucher either (vouchers are given when it is paid in
   -- full), so it keeps no voucher stock for its lines: what
   -- deduct_invoice_stock just took for a voucher line goes back, with a row
   -- that cancels its row, and the payment that settles the invoice takes it
   -- then, net. Only an invoice settled once (paid or completed FOC since it
   -- was last reopened) gets here unsettled. Kept, those units were out with
   -- no voucher given: a cancel gave back one unit too few for a voucher the
   -- FOC removal had taken back (it counts that voucher as given), a delete
   -- gave back none, and lowering the line before payment gave none back.
   if (i.status = 'completed_foc' and v_status = 'completed_foc') or v_status in ('unpaid','partially_paid') then
     for v416_v in select mv.voucher_id, mv.store_id, mv.quantity from public.invoice_voucher_movements mv
                    where mv.invoice_id = i.id and mv.quantity > 0 and not (mv.id = any(v416_seen)) loop
       update public.voucher_store_stock set current_qty = current_qty + v416_v.quantity, updated_at = now()
        where voucher_id = v416_v.voucher_id and store_id = v416_v.store_id;
       insert into public.invoice_voucher_movements(invoice_id, voucher_id, store_id, quantity, reason, created_by)
       values (i.id, v416_v.voucher_id, v416_v.store_id, -v416_v.quantity,
               case when v_status = 'completed_foc' then 'Still FOC, nothing given for the change: '
                    else 'Not paid in full, nothing given yet (taken at payment): ' end || p_reason, auth.uid());  -- 457
     end loop;
   end if;
 end if;
 -- 416: an invoice that stays completed FOC keeps no movement row for what
 -- Confirm FOC took (rule 6), so a cancel puts that stock back once.
 if v_status = 'completed_foc' and coalesce(cardinality(v416_pre), 0) > 0 then
   insert into public.invoice_voucher_movements(invoice_id, voucher_id, store_id, quantity, reason, created_by)
   select mv.invoice_id, mv.voucher_id, mv.store_id, -mv.quantity, 'Still FOC, so no row is kept: ' || p_reason, auth.uid()
     from public.invoice_voucher_movements mv where mv.id = any(v416_pre);
 end if;
 -- 416: a correction that settles the invoice gives its vouchers (voucher
 -- lines and a promotion's voucher picks) from this store's stock, before
 -- the status change below has them issued, and takes only what the invoice
 -- has not taken already (invoice_stock_to_deduct is net), so never twice.
 -- Completed as FOC, it takes them as Confirm FOC does, with no
 -- invoice_voucher_movements row (INVOICES-CREATE-7). Made paid in full, it
 -- takes them as Record Payment does, with that row (the Owner, 9 Oct 2026).
 -- Before, deduct_invoice_stock ran here only for an invoice that had
 -- already taken products, so a voucher invoice was made paid with its
 -- vouchers issued and no stock taken.
 if v_status in ('paid','completed_foc') and i.status not in ('paid','completed_foc') then
   for v416_v in select t.item_id, t.quantity from public.invoice_stock_to_deduct(i.id) t
                  where t.kind <> 'product' and t.quantity > 0 loop
     select s.current_qty into v416_have from public.voucher_store_stock s
      where s.store_id = n.store_id and s.voucher_id = v416_v.item_id for update;
     if coalesce(v416_have, 0) < v416_v.quantity then
       raise exception 'Not enough stock of the voucher "%" in this store%: % left, % needed.',
         (select vo.name from public.vouchers vo where vo.id = v416_v.item_id),
         case when v_status = 'completed_foc' then ' to give it free' else '' end,
         coalesce(v416_have, 0), v416_v.quantity; end if;
     update public.voucher_store_stock set current_qty = current_qty - v416_v.quantity, updated_at = now()
      where store_id = n.store_id and voucher_id = v416_v.item_id;
     if v_status = 'paid' then
       insert into public.invoice_voucher_movements(invoice_id, voucher_id, store_id, quantity, reason, created_by)
       values (i.id, v416_v.item_id, n.store_id, v416_v.quantity, 'Invoice correction settled it: ' || p_reason, auth.uid());
     else
       perform public.write_audit('vouchers', v416_v.item_id, 'voucher_sold', null,
         jsonb_build_object('invoice_no', n.invoice_no, 'qty', v416_v.quantity, 'foc', true, 'correction', true));
     end if;
   end loop;
 end if;
 -- 464: a save that changes the lines and leaves the invoice paid, as it
 -- was (or completed FOC before), gives the voucher lines it raised or added
 -- the vouchers they now lack, as the payment that settles an invoice gives a
 -- line's vouchers. The status does not turn paid here, so
 -- trg_issue_sold_vouchers_on_paid does not run: before 464 the extra units
 -- were taken from stock (with a product on the invoice, above) and never
 -- given, and a voucher-only invoice took nothing and gave nothing. Their
 -- stock is taken where the invoice's rows do not hold it yet (the
 -- voucher-only invoice), from the invoice's store, with a row. A save that
 -- leaves the invoice part-paid gives them at the payment that settles it
 -- (464, in that trigger); one that keeps it completed FOC gives nothing more
 -- (416).
 if v_status = 'paid' and i.status in ('paid','completed_foc') and not same_lines then
   v464_lines := array(select it.id from public.invoice_items it
                        where it.invoice_id = i.id and it.line_kind = 'voucher' and it.voucher_id is not null
                          and greatest(coalesce(it.quantity, 1), 1) > coalesce((
                                select greatest(coalesce((x->>'quantity')::int, 1), 1)
                                  from jsonb_array_elements(v_snapshot->'items') x
                                 where (x->>'id')::uuid = it.id), 0));
   if cardinality(v464_lines) > 0 then
     perform public.give_raised_voucher_units(i.id, v464_lines, true, p_reason); end if;
 end if;
 -- 416: a correction that takes the FOC off a completed FOC invoice (it is
 -- unpaid or part-paid again) takes back the vouchers it gave that are still
 -- unused, and returns their stock. Used ones (redeemed, or a therapy
 -- voucher with sessions used) stay with the customer, and one moved to
 -- another customer stays with them; both are reported. All of it is
 -- audited (the Owner, 9 Oct 2026). What Confirm FOC took was recorded as
 -- movement rows above, and each voucher returned comes off them, so the
 -- rows hold what is still out: the payment that settles the invoice takes
 -- only the rest, once, and the vouchers the corrected lines give are given
 -- then (trg_issue_sold_vouchers_on_paid).
 -- Only vouchers from voucher lines and promotion lines are taken back: the
 -- FOC on a premium bundle line is not being removed, and its vouchers
 -- (moved, or given again on a reopening) keep the bundle line's id. A
 -- voucher moved to another store of the same customer is not "moved to
 -- another customer": it is unused and taken back like the others.
 if i.status = 'completed_foc' and v_status in ('unpaid','partially_paid') then
   v416_back := '[]'::jsonb; v416_kept := '[]'::jsonb;
   for v416_r in select crv.id, crv.voucher_id, crv.store_id, crv.quantity, b.id as benefit_id,
                        vo.name as voucher_name, vo.qty_type::text as qty_type,
                        -- 434: moved to another customer when it is the Owner's move
                        -- (transfer_invoice_unused_benefit) or the voucher a reopening gave
                        -- again in its place, its holder is neither the invoice's customer
                        -- before this save (i) nor after it (n), and an Owner moved one of
                        -- this invoice's vouchers to that holder (the Owner, 18 Oct 2026). It
                        -- stays with them, is reported, and its stock stays out. A voucher
                        -- held for any other reason (a sale's or a promotion's, left by
                        -- 'keep' or moved by 'transfer') is taken back, as before.
                        (crv.source_type in ('invoice_benefit_transfer','invoice_reopen')
                         and crv.customer_id is distinct from i.customer_id
                         and crv.customer_id is distinct from n.customer_id
                         and exists (select 1 from public.invoice_benefit_values tb434
                                       join public.customer_reward_vouchers tv434 on tv434.id = tb434.reward_voucher_id
                                      where tb434.invoice_id = i.id
                                        and tv434.source_type = 'invoice_benefit_transfer'
                                        and tv434.customer_id = crv.customer_id)) as moved,
                        (crv.status <> 'held' or crv.redeemed_at is not null
                         or exists (select 1 from public.therapy_voucher_issues t
                                     where t.reward_voucher_id = crv.id and t.sessions_used > 0)) as used
                   from public.invoice_benefit_values b
                   join public.customer_reward_vouchers crv on crv.id = b.reward_voucher_id
                   join public.vouchers vo on vo.id = crv.voucher_id
                   join public.invoice_items it416 on it416.id = b.invoice_item_id
                  where b.invoice_id = i.id and crv.status <> 'revoked'
                    and it416.line_kind in ('voucher','promotion')
                    and crv.source_type in ('invoice_voucher_sale','invoice_promotion_voucher','invoice_reopen','invoice_benefit_transfer')
                  order by crv.id
                    for update of crv, b loop
     if v416_r.moved then
       v416_kept := v416_kept || jsonb_build_array(v416_r.voucher_name || ' × ' || v416_r.quantity
                                                   || ' — moved to another customer; it stays with them');
       continue;
     end if;
     if v416_r.used then
       v416_kept := v416_kept || jsonb_build_array(v416_r.voucher_name || ' × ' || v416_r.quantity);
       continue;
     end if;
     update public.customer_reward_vouchers set status = 'revoked',
            notes = concat_ws(E'\n', notes, 'FOC removed from invoice ' || coalesce(n.invoice_no, '(no number)') || ': ' || p_reason)
      where id = v416_r.id;
     update public.invoice_benefit_values set cancelled_unused_value = cancelled_unused_value + v416_r.quantity
      where id = v416_r.benefit_id;
     if v416_r.qty_type = 'limited' and v416_r.store_id is not null then
       insert into public.voucher_store_stock as s (voucher_id, store_id, current_qty)
       values (v416_r.voucher_id, v416_r.store_id, v416_r.quantity)
       on conflict (voucher_id, store_id) do update set current_qty = s.current_qty + excluded.current_qty, updated_at = now();
       insert into public.invoice_voucher_movements(invoice_id, voucher_id, store_id, quantity, reason, created_by)
       values (i.id, v416_r.voucher_id, v416_r.store_id, -v416_r.quantity,
               'FOC removed: unused voucher back in stock: ' || p_reason, auth.uid());
     end if;
     perform public.write_audit_ex('customer_reward_vouchers', v416_r.id, 'foc_removed_voucher_taken_back',
       jsonb_build_object('status', 'held', 'quantity', v416_r.quantity),
       jsonb_build_object('status', 'revoked', 'invoice_no', n.invoice_no,
                          'stock_returned', case when v416_r.qty_type = 'limited' then v416_r.quantity else 0 end),
       'invoices', p_reason, v416_r.store_id);
     v416_back := v416_back || jsonb_build_array(v416_r.voucher_name || ' × ' || v416_r.quantity);
   end loop;
   if jsonb_array_length(v416_back) + jsonb_array_length(v416_kept) > 0 then
     perform public.write_audit_ex('invoices', i.id, 'foc_removed_vouchers', null,
       jsonb_build_object('invoice_no', n.invoice_no, 'taken_back', v416_back, 'kept_used', v416_kept),
       'invoices', p_reason, n.store_id);
   end if;
 end if;
 update public.invoices set status=v_status,paid_amount=v_paid,edit_count=coalesce(i.edit_count,0)+1,edited_by=auth.uid(),edited_at=now() where id=i.id;
 -- 393: a correction that makes the invoice paid raises its special and
 -- rental items, as paying does. On an invoice that was already paid,
 -- only the lines this correction added are raised; a line that was
 -- already there without an item is left alone (the Owner, 6 Oct 2026).
 -- A removed line's waiting item was cancelled as the line went.
 -- 416: an invoice completed as FOC is settled like a paid one, so its
 -- special and rental items are raised too (INVOICES-CREATE-7).
 if v_status in ('paid','completed_foc') and i.status not in ('paid','completed_foc') then
   perform public.create_special_docs_for_invoice(i.id);
 elsif v_status in ('paid','completed_foc') and not same_lines then
   perform set_config('energia.special_docs_only', coalesce((select string_agg(ii.id::text, ',')
     from public.invoice_items ii where ii.invoice_id = i.id
      and not (ii.id = any(coalesce(v393_before, '{}'::uuid[])))), ''), true);
   if current_setting('energia.special_docs_only', true) <> '' then
     perform public.create_special_docs_for_invoice(i.id); end if;
   perform set_config('energia.special_docs_only', '', true);
 end if;
 -- 362: therapy the added or rewritten lines grant, issued now if the invoice is paid.
 if v362_before is not null then
   v362_therapy := v362_therapy || public.issue_therapy_of_corrected_lines(i.id,v362_before); end if;
 if (n.affiliate_id,n.affiliate_selection_explicit,n.store_id,n.customer_id,n.total_amount) is distinct from (i.affiliate_id,i.affiliate_selection_explicit,i.store_id,i.customer_id,i.total_amount) or not same_lines then
   perform public.reconcile_invoice_commissions(i.id,coalesce(p_reason,'Invoice edited')); end if;
 select jsonb_build_object('invoice',to_jsonb(v),'items',(select jsonb_agg(to_jsonb(it)) from public.invoice_items it where it.invoice_id=i.id)) into v_after from public.invoices v where v.id=i.id;
 if v362_therapy <> '{}'::jsonb then v_after := v_after || jsonb_build_object('therapy',v362_therapy); end if;
 update public.invoice_revisions set request_hash=md5((jsonb_build_object('operation','correct','items',p_items,'header',p_header,'reason',p_reason))::text),after_snapshot=v_after where invoice_id=i.id and revision_no=v_rev;
 perform public.write_audit_ex('invoices',i.id,'invoice_corrected',v_snapshot,v_after,'invoices',p_reason,n.store_id);
 return public.invoice_financial_position(i.id)||jsonb_build_object('success',true,'revision',v_rev,'therapy',v362_therapy,
     'rentals',v458_rentals,  -- 458: what the correction did to the invoice's rentals, for the page to say
     'special',v497_special)  -- 497: and to its special sales
   -- 416: what removing the FOC did to the vouchers it gave, for the page to say.
   || case when v416_back is null then '{}'::jsonb
           else jsonb_build_object('foc_vouchers', jsonb_build_object('taken_back', v416_back, 'kept_used', v416_kept)) end;
end $function$;

CREATE OR REPLACE FUNCTION public.exchange_credit_preview(p_original_invoice_id uuid, p_processing_store_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
-- 424: what each item of an invoice would count for in an exchange at this
-- store (exchange_credit_value), for the Exchanges page to show before
-- Confirm: today's price, what was paid, and the credit (568: today's price). Each
-- product line whole; each product of each bundle line for every quantity
-- that can be returned. For active staff (406's check) with access to the
-- processing store and to the invoice's store, as exchange_bundle_preview.
-- Reads only.
declare
  v_store uuid; it record; c record; q integer;
  v_lines jsonb := '[]'::jsonb; v_comps jsonb; v_opts jsonb;
begin
  perform public.inventory_manager_guard('stock');  -- 540 (security audit of 17 Nov 2026, M13; the user, 25 Nov 2026: "Stock only")
  perform public.require_active_staff();  -- 406: active staff only, else 42501
  if p_processing_store_id is null or not public.user_has_store_access(p_processing_store_id) then
    raise exception 'You do not have access to the processing store' using errcode = '42501'; end if;
  select store_id into v_store from public.invoices where id = p_original_invoice_id;
  if v_store is null or not public.user_has_store_access(v_store) then
    raise exception 'Invoice not accessible' using errcode = '42501'; end if;
  for it in select * from public.invoice_items
             where invoice_id = p_original_invoice_id and line_kind::text in ('product', 'promotion')
             order by id loop
    if it.line_kind::text = 'product' then
      v_lines := v_lines || jsonb_build_array(
        jsonb_build_object('invoice_item_id', it.id, 'line_kind', 'product', 'quantity', it.quantity)
        || coalesce(public.exchange_credit_value(it.id, p_processing_store_id, null, null), '{}'::jsonb));
    else
      v_comps := '[]'::jsonb;
      for c in select b.product_id, b.quantity from public.bundle_line_components(it.id) b order by b.product_id loop
        v_opts := '[]'::jsonb;
        for q in 1 .. least(c.quantity, 100)::integer loop
          v_opts := v_opts || jsonb_build_array(jsonb_build_object('quantity', q)
            || coalesce(public.exchange_credit_value(it.id, p_processing_store_id, c.product_id, q), '{}'::jsonb));
        end loop;
        v_comps := v_comps || jsonb_build_array(
          jsonb_build_object('product_id', c.product_id, 'quantity', c.quantity, 'options', v_opts));
      end loop;
      v_lines := v_lines || jsonb_build_array(jsonb_build_object(
        'invoice_item_id', it.id, 'line_kind', 'promotion', 'quantity', it.quantity, 'components', v_comps)
        || coalesce(public.exchange_credit_value(it.id, p_processing_store_id, null, null), '{}'::jsonb));
    end if;
  end loop;
  return jsonb_build_object('lines', v_lines);
end $function$;

CREATE OR REPLACE FUNCTION public.create_product_exchange(p_original_invoice_id uuid, p_processing_store_id uuid, p_returned jsonb, p_replacement jsonb, p_payments jsonb DEFAULT '[]'::jsonb, p_reason text DEFAULT NULL::text, p_notes text DEFAULT NULL::text, p_foc boolean DEFAULT false, p_foc_reason_id uuid DEFAULT NULL::uuid, p_foc_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_inv public.invoices%rowtype;
  v_reason text; v_line jsonb; v_ex_id uuid; v_no text;
  v_item public.invoice_items%rowtype; v_ptype product_type; v_side_type product_type;
  v_price numeric; v_qty integer; v_avail integer;
  v_credit numeric := 0; v_repl numeric := 0; v_topup numeric; v_nonref numeric := 0;
  v_pay_sum numeric := 0; v_prod_id uuid; v_role user_role;
  v_foc_amt numeric := 0; v_foc_text text;
  v424_credit jsonb; v424_todays numeric := 0; v424_paid numeric := 0;  -- 424: the credit rule's figures
begin
  v_role := public.current_user_role();
  if v_role is null then raise exception 'No profile for current user'; end if;

  -- Eligibility.
  v_reason := public.exchange_ineligibility_reason(p_original_invoice_id);
  if v_reason <> '' then raise exception '%', v_reason; end if;

  select * into v_inv from public.invoices where id = p_original_invoice_id for update;
  -- 408: checked again now the invoice is locked. A refund or cancellation
  -- that held the lock during the first check is seen once it commits.
  v_reason := public.exchange_ineligibility_reason(p_original_invoice_id);
  if v_reason <> '' then raise exception '%', v_reason; end if;

  -- 424 (X-9): staff exchange at any store they work at (the check below),
  -- not only at the first store they were given.
  if not public.user_has_store_access(p_processing_store_id) then
    raise exception 'You do not have access to the processing store';
  end if;

  if p_returned is null or jsonb_array_length(p_returned) = 0 then raise exception 'Select at least one item to return'; end if;
  if p_replacement is null or jsonb_array_length(p_replacement) = 0 then raise exception 'Select at least one replacement product'; end if;
  if p_reason is null or length(trim(p_reason)) = 0 then raise exception 'A reason is required for the exchange'; end if;

  -- ---- Returned side: validate items, determine product type, credit ----
  -- 506: each purchased line once. The "already exchanged" test below reads
  -- exchanged_at, which is only set in the last loop, so a line listed twice
  -- passed it twice and its value was credited twice.
  -- Compared as uuids, so the same id in capitals or braces is the same line.
  if exists (select 1 from jsonb_array_elements(p_returned) e
              where nullif(e->>'invoice_item_id', '') is not null
              group by (e->>'invoice_item_id')::uuid having count(*) > 1) then
    raise exception 'The same purchased item is listed more than once in this exchange.'; end if;
  for v_line in select * from jsonb_array_elements(p_returned)
  loop
    select * into v_item from public.invoice_items
      where id = (v_line->>'invoice_item_id')::uuid and invoice_id = p_original_invoice_id for update;
    if not found then raise exception 'A returned item is not part of the original invoice'; end if;
    if v_item.line_kind <> 'product' then raise exception 'Bundle/voucher lines are handled in the bundle exchange (3B), not here'; end if;
    if v_item.exchanged_at is not null then raise exception 'An item on this invoice has already been exchanged'; end if;
    v_qty := coalesce((v_line->>'quantity')::integer, v_item.quantity);
    if v_qty <> v_item.quantity then raise exception 'Return the full quantity of the purchased line in 3A'; end if;

    select product_type into v_ptype from public.products where id = v_item.product_id;
    if v_side_type is null then v_side_type := v_ptype;
    elsif v_side_type <> v_ptype then raise exception 'All returned items must be the same product type'; end if;

    -- 568 (the Owner, 24 Dec 2026): credit = today's price at the processing
    -- store, whatever was paid for the line (exchange_credit_value).
    select selling_price into v_price from public.store_product_prices
      where store_id = p_processing_store_id and product_id = v_item.product_id and is_active = true;
    if v_price is null then raise exception 'Returned product has no active price at the processing store'; end if;
    v424_credit := public.exchange_credit_value(v_item.id, p_processing_store_id, null, null);
    v_credit := v_credit + (v424_credit->>'credit')::numeric;
    v424_todays := v424_todays + (v424_credit->>'todays')::numeric;
    v424_paid := v424_paid + (v424_credit->>'paid')::numeric;
  end loop;

  -- ---- Replacement side: validate type match + stock, compute total ----
  for v_line in select * from jsonb_array_elements(p_replacement)
  loop
    v_prod_id := (v_line->>'product_id')::uuid;
    v_qty := (v_line->>'quantity')::integer;
    if v_qty is null or v_qty <= 0 then raise exception 'Replacement quantity must be greater than zero'; end if;

    select product_type into v_ptype from public.products where id = v_prod_id;
    if v_ptype is null then raise exception 'Replacement product not found'; end if;
    if v_ptype <> v_side_type then
      raise exception 'Own products may only be exchanged for own products, and third-party for third-party';
    end if;

    select selling_price into v_price from public.store_product_prices
      where store_id = p_processing_store_id and product_id = v_prod_id and is_active = true;
    if v_price is null then raise exception 'A replacement product has no active price at the processing store'; end if;
    v_repl := v_repl + v_price * v_qty;

    select current_qty into v_avail from public.store_inventory
      where store_id = p_processing_store_id and product_id = v_prod_id for update;
    if coalesce(v_avail, 0) < v_qty then raise exception 'Insufficient replacement stock at the processing store'; end if;
  end loop;

  -- ---- Money ----
  v_topup := round(v_repl - v_credit, 2);
  if v_topup > 0 then
    if coalesce(p_foc,false) then
      -- Phase 12: FOC exchange top-up — closes with no payment at all.
      if public.current_user_role() = 'inventory_manager' then
        raise exception 'Inventory Manager cannot apply FOC'; end if;
      v_foc_text := public.foc_reason_resolve(p_foc_reason_id, p_foc_reason);
      v_foc_amt := v_topup;
      v_topup := 0;
    else
      select coalesce(sum((x->>'amount')::numeric), 0) into v_pay_sum from jsonb_array_elements(p_payments) x;
      -- Money handed over now may be less than the whole top-up: the rest is
      -- owed on the replacement invoice, under an instalment arrangement or
      -- simply as an outstanding balance. More than the top-up is still wrong.
      if round(v_pay_sum, 2) > v_topup then
        raise exception 'Top-up payment (%.2f) is more than the amount due (%.2f)', v_pay_sum, v_topup;
      end if;
      if round(v_pay_sum, 2) < 0 then
        raise exception 'Top-up payment cannot be negative';
      end if;
    end if;
    v_nonref := 0;
  elsif v_topup < 0 then
    v_nonref := -v_topup; v_topup := 0;   -- non-refundable, no money moves
  else
    v_topup := 0; v_nonref := 0;
  end if;

  -- 408: the money taken now, against what is due (exchange_assert_payments):
  -- never a Wallet method, nothing when nothing is due (an even swap, a
  -- cheaper replacement, FOC), never more than is due. Part of a top-up may
  -- still be owed on the replacement invoice.
  perform public.exchange_assert_payments(p_payments, v_topup, false);

  -- ---- Create exchange header ----
  v_no := 'EX-' || to_char(now() at time zone 'Asia/Singapore', 'YYYYMMDD') || '-' || substr(gen_random_uuid()::text, 1, 6);
  insert into public.product_exchanges
    -- 408: the original sale's affiliate goes in exchange_affiliate_id, which
    -- references customer_affiliates as invoices.affiliate_id does. The legacy
    -- affiliate_id references the empty affiliates table, so every exchange of
    -- an invoice with an affiliate was refused; it is no longer written.
    (exchange_no, original_invoice_id, customer_id, processing_store_id, exchange_affiliate_id,
     returned_credit_total, replacement_total, topup_amount, nonrefundable_amount,
     status, reason, notes, created_by, locked_at,
     is_foc, foc_amount, foc_reason_id, foc_reason, foc_by, foc_at)
  values (v_no, p_original_invoice_id, v_inv.customer_id, p_processing_store_id, public.exchange_inherited_affiliate(v_inv.affiliate_id),
     v_credit, v_repl, v_topup, v_nonref, 'completed', p_reason, p_notes, auth.uid(), now(),
     v_foc_amt > 0, v_foc_amt, case when v_foc_amt > 0 then p_foc_reason_id end,
     case when v_foc_amt > 0 then v_foc_text end,
     case when v_foc_amt > 0 then auth.uid() end, case when v_foc_amt > 0 then now() end)
  returning id into v_ex_id;

  -- ---- Returned items: record, mark exchanged, add stock back ----
  for v_line in select * from jsonb_array_elements(p_returned)
  loop
    select * into v_item from public.invoice_items where id = (v_line->>'invoice_item_id')::uuid;
    select selling_price into v_price from public.store_product_prices
      where store_id = p_processing_store_id and product_id = v_item.product_id and is_active = true;

    -- 424: the returned row records the credit it gave, not today's price.
    v424_credit := public.exchange_credit_value(v_item.id, p_processing_store_id, null, null);
    insert into public.product_exchange_items (exchange_id, direction, original_invoice_item_id, product_id, quantity, unit_price, line_total)
    values (v_ex_id, 'returned', v_item.id, v_item.product_id, v_item.quantity,
            round((v424_credit->>'credit')::numeric / v_item.quantity, 2), (v424_credit->>'credit')::numeric);

    update public.invoice_items set exchanged_at = now(), exchange_id = v_ex_id where id = v_item.id;

    insert into public.store_inventory (store_id, product_id, current_qty)
      values (p_processing_store_id, v_item.product_id, v_item.quantity)
      on conflict (store_id, product_id) do update set current_qty = public.store_inventory.current_qty + excluded.current_qty, updated_at = now();

    insert into public.stock_movements (product_id, movement_type, to_store_id, quantity, notes, created_by)
      values (v_item.product_id, 'exchange_return_in', p_processing_store_id, v_item.quantity, 'Exchange ' || v_no || ' — returned', auth.uid());
  end loop;

  -- ---- Replacement items: record, deduct stock ----
  for v_line in select * from jsonb_array_elements(p_replacement)
  loop
    v_prod_id := (v_line->>'product_id')::uuid;
    v_qty := (v_line->>'quantity')::integer;
    select selling_price into v_price from public.store_product_prices
      where store_id = p_processing_store_id and product_id = v_prod_id and is_active = true;

    insert into public.product_exchange_items (exchange_id, direction, product_id, quantity, unit_price, line_total)
    values (v_ex_id, 'replacement', v_prod_id, v_qty, v_price, v_price * v_qty);

    update public.store_inventory set current_qty = current_qty - v_qty, updated_at = now()
      where store_id = p_processing_store_id and product_id = v_prod_id;

    insert into public.stock_movements (product_id, movement_type, from_store_id, quantity, notes, created_by)
      values (v_prod_id, 'exchange_replacement_out', p_processing_store_id, v_qty, 'Exchange ' || v_no || ' — replacement', auth.uid());
  end loop;

  -- ---- Top-up payments ----
  if v_topup > 0 then
    for v_line in select * from jsonb_array_elements(p_payments)
    loop
      insert into public.product_exchange_payments (exchange_id, payment_method_id, amount, reference)
      values (v_ex_id, nullif(v_line->>'payment_method_id','')::uuid, (v_line->>'amount')::numeric, nullif(v_line->>'reference',''));
    end loop;
  end if;

  perform public.write_audit_ex('product_exchanges', v_ex_id, 'exchange_completed', null,
    jsonb_build_object('exchange_no', v_no, 'credit', v_credit, 'replacement', v_repl, 'topup', v_topup, 'nonrefundable', v_nonref, 'foc_amount', v_foc_amt,
                       -- 424: the two figures behind the credit
                       'credit_todays_price', v424_todays, 'credit_paid', v424_paid),
    'exchanges', p_reason, p_processing_store_id);

  return jsonb_build_object('success', true, 'id', v_ex_id, 'exchange_no', v_no,
    'credit', v_credit, 'replacement', v_repl, 'topup', v_topup, 'nonrefundable', v_nonref,
    'foc_amount', v_foc_amt, 'is_foc', v_foc_amt > 0);
end $function$;

CREATE OR REPLACE FUNCTION public.create_bundle_component_exchange(p_original_invoice_id uuid, p_processing_store_id uuid, p_original_invoice_item_id uuid, p_component_product_id uuid, p_component_qty integer, p_replacement jsonb, p_payments jsonb DEFAULT '[]'::jsonb, p_reason text DEFAULT NULL::text, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_inv public.invoices%rowtype; v_item public.invoice_items%rowtype;
  v_reason text; v_role user_role; v_ex_id uuid; v_no text;
  v_credit numeric := 0; v_repl numeric := 0; v_topup numeric; v_nonref numeric := 0; v_pay_sum numeric := 0;
  v_price numeric; v_avail integer; v_line jsonb; v_prod_id uuid; v_qty integer;
  v_comp_type product_type; v_repl_type product_type; v_have bigint; v_done jsonb; v_already boolean;
  v424_credit jsonb;  -- 424: the credit rule's figures
begin
  v_role := public.current_user_role();
  if v_role is null then raise exception 'No profile for current user'; end if;
  if p_reason is null or length(trim(p_reason)) = 0 then raise exception 'A reason is required for the exchange'; end if;

  v_reason := public.exchange_ineligibility_reason(p_original_invoice_id);
  if v_reason <> '' then raise exception '%', v_reason; end if;

  select * into v_inv from public.invoices where id = p_original_invoice_id for update;
  -- 408: checked again now the invoice is locked. A refund or cancellation
  -- that held the lock during the first check is seen once it commits.
  v_reason := public.exchange_ineligibility_reason(p_original_invoice_id);
  if v_reason <> '' then raise exception '%', v_reason; end if;
  -- 424 (X-9): staff exchange at any store they work at (the check below),
  -- not only at the first store they were given.
  if not public.user_has_store_access(p_processing_store_id) then
    raise exception 'You do not have access to the processing store'; end if;

  select * into v_item from public.invoice_items where id = p_original_invoice_item_id and invoice_id = p_original_invoice_id for update;
  if not found then raise exception 'Bundle line not found on the original invoice'; end if;
  if v_item.line_kind <> 'promotion' then raise exception 'That line is not a bundle'; end if;
  if v_item.exchanged_at is not null then raise exception 'This bundle has already been fully exchanged'; end if;

  -- Component must exist in the bundle with enough quantity.
  select quantity into v_have from public.bundle_line_components(p_original_invoice_item_id) where product_id = p_component_product_id;
  if v_have is null then raise exception 'That product is not a component of this bundle'; end if;
  if p_component_qty is null or p_component_qty <= 0 or p_component_qty > v_have then
    raise exception 'Invalid component quantity (bundle has % of that product)', v_have; end if;

  -- Not already component-exchanged.
  select coalesce(component_exchanged, '[]'::jsonb) into v_done from public.invoice_items where id = p_original_invoice_item_id;
  select exists (select 1 from jsonb_array_elements(v_done) e where (e->>'product_id')::uuid = p_component_product_id) into v_already;
  if v_already then raise exception 'That component has already been exchanged'; end if;

  select product_type into v_comp_type from public.products where id = p_component_product_id;

  -- 568 (the Owner, 24 Dec 2026): credit = the component's price today,
  -- whatever was paid for the bundle (exchange_credit_value). The returned
  -- row below records it.
  select selling_price into v_price from public.store_product_prices where store_id = p_processing_store_id and product_id = p_component_product_id and is_active = true;
  if v_price is null then raise exception 'Component has no active price at the processing store'; end if;
  v424_credit := public.exchange_credit_value(p_original_invoice_item_id, p_processing_store_id,
    p_component_product_id, p_component_qty);
  v_credit := (v424_credit->>'credit')::numeric;

  -- Replacement: same product type, stock, total.
  if p_replacement is null or jsonb_array_length(p_replacement) = 0 then raise exception 'Select at least one replacement product'; end if;
  for v_line in select * from jsonb_array_elements(p_replacement) loop
    v_prod_id := (v_line->>'product_id')::uuid; v_qty := (v_line->>'quantity')::integer;
    if v_qty is null or v_qty <= 0 then raise exception 'Replacement quantity must be greater than zero'; end if;
    select product_type into v_repl_type from public.products where id = v_prod_id;
    if v_repl_type is null then raise exception 'Replacement product not found'; end if;
    if v_repl_type <> v_comp_type then raise exception 'Own products may only be exchanged for own products, and third-party for third-party'; end if;
    select selling_price into v_price from public.store_product_prices where store_id = p_processing_store_id and product_id = v_prod_id and is_active = true;
    if v_price is null then raise exception 'A replacement product has no active price at the processing store'; end if;
    v_repl := v_repl + v_price * v_qty;
    select current_qty into v_avail from public.store_inventory where store_id = p_processing_store_id and product_id = v_prod_id for update;
    if coalesce(v_avail,0) < v_qty then raise exception 'Insufficient replacement stock at the processing store'; end if;
  end loop;

  v_topup := round(v_repl - v_credit, 2);
  if v_topup > 0 then
    select coalesce(sum((x->>'amount')::numeric),0) into v_pay_sum from jsonb_array_elements(p_payments) x;
    if round(v_pay_sum,2) > v_topup then raise exception 'Top-up payment (%.2f) is more than the amount due (%.2f)', v_pay_sum, v_topup; end if;
  elsif v_topup < 0 then v_nonref := -v_topup; v_topup := 0; else v_topup := 0; end if;

  -- 408: the money taken now, against what is due (exchange_assert_payments):
  -- never a Wallet method, nothing when nothing is due, never more than is due.
  perform public.exchange_assert_payments(p_payments, v_topup, false);

  v_no := 'EXC-' || to_char(now() at time zone 'Asia/Singapore','YYYYMMDD') || '-' || substr(gen_random_uuid()::text,1,6);
  insert into public.product_exchanges
    -- 408: the original sale's affiliate goes in exchange_affiliate_id, which
    -- references customer_affiliates as invoices.affiliate_id does. The legacy
    -- affiliate_id references the empty affiliates table, so every exchange of
    -- an invoice with an affiliate was refused; it is no longer written.
    (exchange_no, original_invoice_id, customer_id, processing_store_id, exchange_affiliate_id,
     returned_credit_total, replacement_total, topup_amount, nonrefundable_amount, status, exchange_kind, reason, notes, created_by, locked_at)
  values (v_no, p_original_invoice_id, v_inv.customer_id, p_processing_store_id, public.exchange_inherited_affiliate(v_inv.affiliate_id),
     v_credit, v_repl, v_topup, v_nonref, 'completed', 'bundle_component', p_reason, p_notes, auth.uid(), now())
  returning id into v_ex_id;

  -- Return the component individually.
  insert into public.product_exchange_items (exchange_id, direction, original_invoice_item_id, product_id, quantity, unit_price, line_total)
  values (v_ex_id, 'returned', p_original_invoice_item_id, p_component_product_id, p_component_qty, v_credit / p_component_qty, v_credit);
  insert into public.store_inventory (store_id, product_id, current_qty) values (p_processing_store_id, p_component_product_id, p_component_qty)
    on conflict (store_id, product_id) do update set current_qty = public.store_inventory.current_qty + excluded.current_qty, updated_at = now();
  insert into public.stock_movements (product_id, movement_type, to_store_id, quantity, notes, created_by)
    values (p_component_product_id, 'exchange_return_in', p_processing_store_id, p_component_qty, 'Component exchange ' || v_no, auth.uid());

  -- Deduct replacements.
  for v_line in select * from jsonb_array_elements(p_replacement) loop
    v_prod_id := (v_line->>'product_id')::uuid; v_qty := (v_line->>'quantity')::integer;
    select selling_price into v_price from public.store_product_prices where store_id = p_processing_store_id and product_id = v_prod_id and is_active = true;
    insert into public.product_exchange_items (exchange_id, direction, product_id, quantity, unit_price, line_total)
    values (v_ex_id, 'replacement', v_prod_id, v_qty, v_price, v_price * v_qty);
    update public.store_inventory set current_qty = current_qty - v_qty, updated_at = now() where store_id = p_processing_store_id and product_id = v_prod_id;
    insert into public.stock_movements (product_id, movement_type, from_store_id, quantity, notes, created_by)
      values (v_prod_id, 'exchange_replacement_out', p_processing_store_id, v_qty, 'Component exchange ' || v_no || ' — replacement', auth.uid());
  end loop;

  -- Mark this component exchanged (bundle line stays; not fully exchanged).
  update public.invoice_items
    set component_exchanged = coalesce(component_exchanged,'[]'::jsonb) || jsonb_build_object('product_id', p_component_product_id, 'qty', p_component_qty, 'exchange_id', v_ex_id)
    where id = p_original_invoice_item_id;

  if v_topup > 0 then
    for v_line in select * from jsonb_array_elements(p_payments) loop
      insert into public.product_exchange_payments (exchange_id, payment_method_id, amount, reference)
      values (v_ex_id, nullif(v_line->>'payment_method_id','')::uuid, (v_line->>'amount')::numeric, nullif(v_line->>'reference',''));
    end loop;
  end if;

  perform public.write_audit_ex('product_exchanges', v_ex_id, 'bundle_component_exchange_completed', null,
    jsonb_build_object('exchange_no', v_no, 'component', p_component_product_id, 'credit', v_credit, 'replacement', v_repl, 'topup', v_topup,
                       -- 424: the two figures behind the credit
                       'credit_todays_price', (v424_credit->>'todays')::numeric, 'credit_paid', (v424_credit->>'paid')::numeric),
    'exchanges', p_reason, p_processing_store_id);
  return jsonb_build_object('success', true, 'id', v_ex_id, 'exchange_no', v_no, 'topup', v_topup, 'nonrefundable', v_nonref);
end $function$;

revoke all on function public.create_bundle_exchange(uuid,uuid,uuid,uuid,jsonb,text,text,numeric,text) from public, anon, authenticated;
grant execute on function public.create_bundle_exchange(uuid,uuid,uuid,uuid,jsonb,text,text,numeric,text) to service_role;
revoke all on function public.create_items_exchange(uuid,uuid,jsonb,jsonb,jsonb,text,text,numeric,text) from public, anon, authenticated;
grant execute on function public.create_items_exchange(uuid,uuid,jsonb,jsonb,jsonb,text,text,numeric,text) to service_role;
revoke all on function public.report_exchange_invoices(uuid,date,date) from public, anon, authenticated;
grant execute on function public.report_exchange_invoices(uuid,date,date) to authenticated, service_role;
revoke all on function public.exchange_manual_discount(numeric,numeric,text) from public, anon, authenticated;
grant execute on function public.exchange_manual_discount(numeric,numeric,text) to service_role;

do $check$
declare
  c_after constant text[] := array[
    'exchange_credit_value(uuid,uuid,uuid,integer)',                          'ad57de2006a736216ca6d232ab1a263e',
    'exchange_bundle_quote(uuid,uuid,uuid,uuid)',                             '82528d65966aa203d3fa6c1cfd5622ea',
    'create_bundle_exchange(uuid,uuid,uuid,uuid,jsonb,text,text,numeric,text)','10b7bb1c2f38270b23b7200ef9b71523',
    'create_items_exchange(uuid,uuid,jsonb,jsonb,jsonb,text,text,numeric,text)','ae794c1d76ab54ab1bda3f36523aecf0',
    'create_exchange_with_details(text,jsonb)',                               '34f45eedbce6b7ed2bd635f29ddd9506',
    'create_exchange_invoice(uuid)',                                          'd8fb40a27fc95f7fb082111d2e1f5f9f',
    'report_exchange_invoices(uuid,date,date)',                               '0931f25f650368f18dd6a6d2a6be1396',
    'exchange_credit_preview(uuid,uuid)',                                     'd67e6cd3db63d22efb7292ec6605ec6f',
    'create_product_exchange(uuid,uuid,jsonb,jsonb,jsonb,text,text,boolean,uuid,text)','e254f227b418e453033ed92dc1f70749',
    'create_bundle_component_exchange(uuid,uuid,uuid,uuid,integer,jsonb,jsonb,text,text)','f5d86ec50191fc24d107bb05b138517b',
    'correct_invoice(uuid,jsonb,jsonb,text,uuid)',                            'f8f43a857c7b1f4d9a6c4c46e0af0cc1',
    'exchange_manual_discount(numeric,numeric,text)',                         '0362678a9c70fbbf45dd31902be67401'];
  c_page constant text[] := array['create_exchange_with_details(text,jsonb)', 'report_exchange_invoices(uuid,date,date)', 'exchange_credit_preview(uuid,uuid)',
                                  'correct_invoice(uuid,jsonb,jsonb,text,uuid)'];
begin
  for i in 1 .. cardinality(c_after) by 2 loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_after[i]))) is distinct from c_after[i + 1] then
      raise exception '568: public.% is not the tested one', c_after[i]; end if;
    -- The app calls four of them; the others are called by those only.
    if has_function_privilege('anon', 'public.' || c_after[i], 'execute')
       or has_function_privilege('authenticated', 'public.' || c_after[i], 'execute') <> (c_after[i] = any (c_page))
       or not has_function_privilege('service_role', 'public.' || c_after[i], 'execute') then
      raise exception '568: the rights on public.% are not the tested ones', c_after[i]; end if;
  end loop;
  if (select count(*) from pg_proc where pronamespace = 'public'::regnamespace
       and proname in ('create_items_exchange', 'create_bundle_exchange', 'report_exchange_invoices', 'exchange_manual_discount')) <> 4 then
    raise exception '568: an older version of a function was left beside the new one'; end if;
end $check$;
