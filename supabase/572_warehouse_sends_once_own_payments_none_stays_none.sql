-- 572_warehouse_sends_once_own_payments_none_stays_none.sql
--
-- FOUR FIXES FROM THE AUDIT, L28 to L31 (the Owner, 25 Dec 2026, 14:49 SGT: "Yes, build them")
--
-- WHAT WAS WRONG
--   L28 a  "Fulfil from" a warehouse could be set on the invoice of an exchange. Its items left the store when the exchange was
--          made, so the last payment took them from the warehouse as well and gave the store pieces it never got back.
--   L28 b  An invoice fulfilled from a warehouse took its items from there every time it settled: again after a payment was
--          corrected down and up, after the date alone of a wallet payment was corrected, after Cancel and Reopen. The history
--          said "fulfilled from warehouse" also where nothing moved.
--   L29    Correct Invoice found a payment to correct, split or remove by its id alone, so a save of one invoice could change or
--          remove the payment of another.
--   L30    "None" as the affiliate of an exchange was not written on its invoice, so the customer's referrer earned. The same where
--          the exchange was left as the original sale and that had "None", or an affiliate deleted or no longer eligible.
--   L31    "None" on an unpaid invoice without an affiliate was answered "unchanged" and not kept: the customer's referrer earned.
--
-- THE RULE
--   L28 a  A warehouse cannot be chosen for the invoice of an exchange; that is refused in words. One that is on it can be taken
--          off. Should it be paid with one on it, no item of the exchange comes from there.
--   L28 b  The warehouse sends an invoice's items once. Each send is kept, with its products and units, in the invoice's own history
--          (audit_logs, 'invoice_fulfilled_from_warehouse': no login can write there, and no entry is ever changed or removed).
--          When the invoice settles, or is corrected and stays settled, the warehouse sends per product what its lines take, less
--          the units refunded by line (481), less what it has sent already. A correction that leaves the invoice settled sends no
--          more than the store gives in that correction. Where nothing moves, no entry is written.
--   L29    A payment corrected, split or removed in a save belongs to the invoice being saved. Another's, or one that is not found,
--          is refused before anything is written, in the words the payment method already has.
--   L30    On the invoice of an exchange without an affiliate nobody earns, in three cases:
--          1. "None" was chosen on the exchange. Example: a pillow for a corset, Affiliate "None".
--          2. The exchange was left as the original sale, which had "None". Example: a sale saved with "None", exchanged with the
--             affiliate left empty.
--          3. The exchange was left as the original sale, whose affiliate is deleted or no longer eligible. Example: a sale of
--             somebody whose affiliate account was closed before the exchange. (Our reading, see below.)
--          Where nobody chose on the sale, the customer's referrer earns on the exchange as on the sale, as before.
--   L31    "None" is unchanged only where it was chosen before. Otherwise it is kept, with an entry in the invoice's history and one in
--          the Audit Log that says so.
--
-- THE OWNER'S WORDS for L28 b
--   3 Nov 2026, for 481 (its NOT COVERED 3): "Fix in its own update". As written there: "a separate update is to send a
--     warehouse invoice's goods once per settlement, and to write no 'sent' row where nothing moves".
--   6 Nov 2026, two questions asked at 10:48 SGT, answered at 10:52 SGT with one of the answers offered:
--   1. "A warehouse invoice was paid and its goods went out. It is then cancelled (or fully refunded with the goods returned),
--      reopened and paid again. You said goods go out once per settlement; taken word for word, the warehouse would send a
--      second time here. The app can't see where the goods really are, so your answer sets the default. No money changes either
--      way. Example: S$40 socks, warehouse 100, store 50; paid, so warehouse 99, store 50. What should happen next?"
--      The Owner chose "Store gives them (Recommended)": "The Cancel puts the goods in the store (store 51), as it does today.
--      Paid again: the store gives them, so warehouse 99, store 50. The warehouse sends nothing more. If another pair really did
--      leave the warehouse, or the first pair went back there, staff record one Warehouse to Store transfer."
--      Not chosen: "Warehouse sends again" and "Cancel returns to warehouse".
--   2. "After the warehouse has sent an invoice's goods, staff use Edit Invoice to add a unit. Where should the extra unit come
--      from? Today it depends on the money: if more is owed, the whole line goes out from the warehouse again when paid (1 pair
--      sent, raised to 2: warehouse 97, store 51); if the money already covers it, the store gives it. Example below: warehouse
--      100, store 50, 1 pair sent, raised to 2 and paid."
--      The Owner chose "Warehouse sends it (Recommended)": "Only the extra unit leaves the warehouse: warehouse 98, store 50. It
--      goes at once if the invoice stays paid, otherwise when paid in full. If the warehouse has none, the save or the payment is
--      refused until stock is added there. The save summary doesn't warn first."
--      Not chosen: "Store gives it".
--   25 Dec 2026, 15:19 SGT, with both answers put to the Owner again: "Yes, both answers still stand".
--
-- OUR READING of L28 b, not asked of the Owner
--   After a reopening the warehouse still sends in three cases, as before 572:
--   1. The items came back damaged: the warehouse sends the replacement (example 1: warehouse 98, store 50). The Owner saw this
--      only inside the answer not chosen to question 2 ("The store also gives any replacement for a damaged unit"). So also
--      where the store had given that unit, after a reopening or for a line raised and not paid yet. It is one block in
--      trg_fulfil_from_warehouse, marked DAMAGED: without it the store gives the replacement.
--   2. Another warehouse was chosen after the reopening: that one sends, as choosing it is the only way staff can say so.
--   3. The chosen warehouse never sent for this invoice (the store gave the items before): this is its first send.
--   And, also our reading:
--   4. Units marked Not returned send nothing when the invoice is paid again: the customer has them.
--   5. A change of a price, a note or a date alone sends nothing.
--   6. A line made smaller puts the unit into the store, and nothing back into the warehouse, as before.
--   7. An invoice moved to another store after the send: the first store gets the units back, the second gives them, as before.
--   8. What a promotion or a blind box contains comes from the store, as before (481, NOT COVERED 7). While the invoice stays
--      settled, those units stay the store's when Edit Invoice makes lines of them; and when it takes a promotion off and adds a
--      unit of the same product, the store gives that unit from what came back. Free of charge counts as paid.
--
-- OUR READING of L30, not asked of the Owner
--   Case 3 follows the audit's note, and what the exchange form tells staff: "(no longer eligible), so left empty this exchange
--   has no affiliate". Nobody earns then, the gone affiliate's own referrer (tier 2) neither. It stays so when an affiliate who was
--   only suspended is active again later. It is one line in create_exchange_invoice, marked SALE'S AFFILIATE GONE: without it the
--   customer's referrer earns on such an exchange, as before; where the one who is gone is that referrer, they are blocked and their
--   own referrer earns.
--
-- KNOWN, LEFT AS IT IS
--   * The store must hold the units when the payment settles the invoice, or when Edit Invoice adds a unit, though the warehouse then
--     sends them ("Insufficient store stock", "Not enough stock for invoice product ..."), as before.
--   * A product added to a paid invoice that never had one takes no stock at all (457), so the warehouse sends nothing either, until
--     the invoice settles again.
--   * Choosing a warehouse asks it to have every unit of the lines, also those it has sent already, as before.
--   * The summary before saving does not say that the warehouse has none. The save itself is refused and says what to do.
--   * Three rare ways send though nothing was taken from the store, once each now, before 572 at every settlement: settled from
--     the store, refunded with the unit returned, reopened, a warehouse chosen, then settled by correcting a payment or by making
--     it free of charge; a unit back damaged, the invoice reopened and settled in one of these two ways, or part of its price
--     refunded and a payment corrected; and units that reading 8 leaves with the store, when the invoice settles again later, for
--     example with more to pay and then paid, or by a payment put down and up. The first two hang on 481's NOT COVERED 2 and 12:
--     settled in one of these two ways, a reopened invoice takes nothing from the store for what a refund brought back, also
--     without a warehouse.
--   * Units that reading 8 leaves with the store can also be sent, once, while the invoice stays settled: when a save adds a promotion
--     or blind box with the same product, or changes a payment together with the lines. The number of pieces stays right.
--   * Damaged units of a product that is also in a promotion on the invoice are told apart only by number, the promotion's first:
--     where that happened twice, or the promotion was added or taken off since, the warehouse sends too many or too few. The number
--     of pieces stays right.
--   * One warehouse, then another, or the store, then the first again, with a damaged unit in between: one unit too many, as before.
--   * A guided Refund in full with less money than the lines' value refunds them in the order it reads them, and which units
--     count as refunded follows that order, as before.
--   * Rejecting a refund request that would settle an invoice with a warehouse stays refused (409), though its reason, a second
--     send, is gone.
--   * "Hand over items" on an invoice with a warehouse is refused in the old words, "its goods leave the warehouse when it is paid in
--     full", also after a reopening, when the store gives them.
--   * "None" cannot be taken back to "nobody chose", only changed to an affiliate chosen by name.
--   * Correct Invoice offers "None" only through "Clear selection", when somebody is chosen there, as before.
--
-- CHANGED, the lines marked 572: trg_fulfil_from_warehouse (L28), set_invoice_fulfilment_warehouse (L28 a), correct_invoice (L29),
--   create_exchange_invoice (L30), set_invoice_affiliate (L31).
-- LEFT ALONE: who may do any of this; every other function, correct_invoice_payment, split_invoice_payment, remove_invoice_payment
--   and exchange_inherited_affiliate among them; Stock History, where a send still writes no movement. Applying this changes no
--   invoice, payment, exchange, stock or commission. What was sent, paid or earned before stays.
-- PAGE: src/pages/InvoicesPage.tsx offers "None" as the affiliate of an unpaid invoice and says when it is chosen. It does not offer
--   "Fulfil from" on the invoice of an exchange. Edit and Correct Invoice no longer say that the customer's referrer earns where the
--   invoice has a choice of its own. The words on a warehouse's goods (InvoiceGoods.tsx too) and those under the affiliate of an
--   exchange (src/lib/exchanges/rules.mjs) say what 572 does. This goes first, the page right after it. What a page from before saves is
--   right, but after "Clear selection" it says "This customer has no referrer" until it is loaded again.
-- GO-LIVE: in ONE transaction (it refuses otherwise). It refuses, changing nothing, if it is in already; if one of the five
--   functions, its rights or the trigger is not production's with 570 in; or if a warehouse was used on an invoice since this was
--   tested (production, 25 Dec 2026: no send on record, no invoice with "Fulfil from" set). It then names the invoices. One that is
--   not sent yet: "Fulfil from" back to the store, this file again, the warehouse chosen again. One that is sent is looked at first, as
--   a send from before 572 does not say what it sent and counts as everything; then this check has to be changed.
-- UNDO: scripts/invoices/undo-572.sql. The page of 572 can stay, and it is better to leave it: the older one offers "Fulfil from" on
--   the invoice of an exchange again. Its "None" is not kept until 572 is in again.
-- TESTS: scripts/invoices/tests/warehouse-once-own-payments-none-572.sql, fulfil-from-and-none-572.test.mjs.
set local lock_timeout = '5s';
do $m572$
declare
  c_fn constant text[] := array[  -- the function, its rights, before (570), after
    'correct_invoice(uuid,jsonb,jsonb,text,uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '28872e80376645ff50f81b21b8897ba7', 'c975f5ff5fcd159a83efdfe1261f04f5',
    'create_exchange_invoice(uuid)', 'postgres=X/postgres,service_role=X/postgres',
      '127080bc404a20b734c073a67633efb8', '7e6f678079a86a18dba6e3be9635a184',
    'set_invoice_affiliate(uuid,uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '4b0274f8b7a070fd7d3617c7765a5bb9', '1a3823cbaf1e4fe2a35adf91cdb4fc80',
    'set_invoice_fulfilment_warehouse(uuid,uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      'c05b9a969e052f0cf6eb99f4d99d8d43', '40176c95f287962ef811784ad4c89f31',
    'trg_fulfil_from_warehouse()', 'postgres=X/postgres,service_role=X/postgres',
      'e3a4f5516c7ec000333e6e1735afb892', 'f634fe4c03c2c628a5af15e0a8a43c7a'];
  c_part constant text[] := array[  -- in which function (1 to 4), the text it has once, what takes its place
'1',
$a$ -- 370: the names of people on unchanged ticket lines.
$a$,
$n$ -- 572 (L29; the Owner, 25 Dec 2026: "Yes, build them"): a payment this save corrects, splits or removes belongs to this
 -- invoice, as correct_invoice_payment_methods asks of a method. Another invoice's, or one that is not found, is
 -- refused before anything is written.
 if exists(select 1 from (
      select (c1.value->>'payment_id')::uuid as id from jsonb_array_elements(coalesce(p_header->'payment_corrections','[]'::jsonb)) c1
      union all select c2.value::uuid from jsonb_array_elements_text(coalesce(p_header->'payment_removals','[]'::jsonb)) c2) sent
     where not exists(select 1 from public.invoice_payments p where p.id=sent.id and p.invoice_id=i.id)) then
   raise exception 'That payment does not belong to this invoice'; end if;
 -- 370: the names of people on unchanged ticket lines.
$n$,
'2',
$a$    (invoice_no, store_id, customer_id, affiliate_id, created_by, status,
$a$,
$n$    (invoice_no, store_id, customer_id, affiliate_id, affiliate_selection_explicit, created_by, status,  -- 572: "None" is kept
$n$,
'2',
$a$     v_ex.exchange_affiliate_id, coalesce(v_ex.raised_by, v_ex.created_by),  -- 570: its staff signature is the exchange's "Raised by"
$a$,
$n$     v_ex.exchange_affiliate_id,
     -- 572 (L30; the Owner, 25 Dec 2026: "Yes, build them"): without an affiliate, true is "None": nobody earns; false
     -- is that nobody chose: the customer's referrer earns. So it is the exchange's own; or, on one left as the original
     -- sale, that sale's, taken over with its affiliate or its "None".
     v_ex.affiliate_selection_explicit
       -- 572: SALE'S AFFILIATE GONE. Also where that affiliate was not taken over, being deleted or no longer eligible
       -- (exchange_inherited_affiliate). Not asked of the Owner: without the next line it earns as if nobody had chosen.
       or (v_orig.affiliate_id is not null and v_ex.exchange_affiliate_id is null)
       or (coalesce(v_orig.affiliate_selection_explicit, false) and v_ex.exchange_affiliate_id is not distinct from v_orig.affiliate_id),
     coalesce(v_ex.raised_by, v_ex.created_by),  -- 570: its staff signature is the exchange's "Raised by"
$n$,
'3',
$a$  if v_old is not distinct from p_affiliate_id then
$a$,
$n$  -- 572 (L31; the Owner, 25 Dec 2026: "Yes, build them"): "None" is a choice as well, as without it
  -- the customer's referrer earns. So it is unchanged only where it was chosen before.
  if v_old is not distinct from p_affiliate_id
     and (p_affiliate_id is not null or v_inv.affiliate_selection_explicit) then
$n$,
'3',
$a$          auth.uid(), 'Affiliate ' || case when p_affiliate_id is null then 'removed' else 'selected' end);
$a$,
$n$          auth.uid(), 'Affiliate ' || case when p_affiliate_id is not null then 'selected' when v_old is null then 'set to None' else 'removed' end);  -- 572
$n$,
'3',
$a$    'invoice', null, v_inv.store_id);
$a$,
$n$    'invoice', case when p_affiliate_id is null and v_old is null then 'Affiliate set to None' end, v_inv.store_id);  -- 572
$n$,
'4',
$a$    return jsonb_build_object('success', true, 'fulfil_from', 'store');
  end if;
$a$,
$n$    return jsonb_build_object('success', true, 'fulfil_from', 'store');
  end if;

  -- 572 (L28; the Owner, 25 Dec 2026: "Yes, build them"): the items of an exchange left the store when
  -- it was made. A warehouse that is on its invoice can still be taken off (above).
  if v_inv.is_exchange then
    raise exception 'The items of an exchange left the store when the exchange was made, so its invoice cannot be fulfilled from a warehouse.'; end if;
$n$];
  c_trigger constant text := $t$CREATE OR REPLACE FUNCTION public.trg_fulfil_from_warehouse()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
-- 572 (the Owner, 3 Nov 2026: "Fix in its own update"; 6 Nov 2026: "Store gives them" and
-- "Warehouse sends it"): the warehouse sends an invoice's goods once. What it has sent is
-- kept in the invoice's own history, one 'invoice_fulfilled_from_warehouse' entry per send:
--   {"warehouse": ..., "sent": [{"product_id": ..., "name": ..., "quantity": ...}, ...]}
-- (audit_logs: no login can write there, and no entry is ever changed or removed). Each time
-- the invoice settles, or is corrected and stays settled, the warehouse sends, per product,
-- what the invoice's product lines take less what it has sent already. So an invoice paid
-- again (a payment put down and up, or only its date changed; cancelled and reopened, when
-- the store has the goods) sends nothing more, and a unit added by Edit Invoice goes alone.
-- Where nothing moves, no entry is written.
declare
  v_it record; v_have integer; v_qty integer; v_settling boolean; v_sent jsonb := '[]'::jsonb;
begin
  if new.fulfil_warehouse_id is null then return null; end if;
  if new.status not in ('paid','completed_foc') then return null; end if;
  -- 572: it settles now; or it stays settled and was corrected (edit_count), or goes from
  -- paid to free of charge or back.
  v_settling := old.status not in ('paid','completed_foc');
  if not v_settling and old.status is not distinct from new.status
     and old.edit_count is not distinct from new.edit_count then return null; end if;
  -- 399: goods handed over from the store before full payment are out of
  -- the store already (still out, or kept as Not returned); taking every
  -- line from the warehouse as well would count them twice. The setter
  -- and the hand-over refuse the combination; this is the backstop. Only
  -- the hand-over movements: the payment's own deduction is on the invoice
  -- by now.
  if old.status is distinct from new.status and exists (select 1 from public.invoice_handover_lines hl
               join public.stock_movements m on m.id = hl.movement_id
              where hl.invoice_id = new.id
                and m.quantity
                    - coalesce((select sum(v.quantity) from public.stock_movements v
                                 where v.reversed_sale_id = m.id and v.movement_type::text = 'invoice_cancel_return'), 0)
                    - coalesce((select sum(d.sellable_quantity + d.damaged_quantity) from public.invoice_stock_dispositions d
                                 where d.movement_id = m.id), 0) > 0) then
    raise exception 'Goods on % were handed over from the store before it was paid in full, so it cannot also be fulfilled from a warehouse. Set "Fulfil from" back to the store''s stock and try again.', new.invoice_no; end if;
  -- 572: an entry without a list of units is older than 572, when every settlement sent
  -- every line: nothing is left to send.
  if exists (select 1 from public.audit_logs a
              where a.table_name = 'invoices' and a.record_id = new.id
                and a.action = 'invoice_fulfilled_from_warehouse'
                and a.new_data->>'warehouse' = new.fulfil_warehouse_id::text
                and a.new_data->'sent' is null) then
    return null; end if;

  for v_it in
    select x.product_id, x.name, x.direct, s.sent, s.since,
           -- 481 (the Owner, 29 Oct 2026, Q2 "Fix it separately"): each product line
           -- less the units a refund by line paid back since the last reopening (or
           -- the sale): the payment took no store stock for them
           -- (invoice_stock_to_deduct), so none comes from the warehouse.
           coalesce((select sum(u.quantity) from public.invoice_refunded_stock(new.id) u
                      where u.line_kind = 'product' and u.item_id = x.product_id), 0) as refunded
      from (select ii.product_id, p.name, sum(ii.quantity) as direct
              from public.invoice_items ii join public.products p on p.id = ii.product_id
             where ii.invoice_id = new.id and ii.line_kind = 'product' and ii.product_id is not null
               -- 495 (the user, 6 Nov 2026): a service holds no stock, so it asks nothing
               -- of the warehouse and the store is given nothing back for it.
               and not public.product_is_service(ii.product_id)
               -- 572: an exchange's goods left the store with the exchange (as
               -- invoice_required_stock reads its lines): none comes from the warehouse.
               and (ii.price_source is distinct from 'exchange' or not new.is_exchange)
             group by ii.product_id, p.name) x
           -- 572: the units this warehouse has sent for this invoice, and when the first went.
           cross join lateral (
             select coalesce(sum((e->>'quantity')::integer), 0) as sent, min(a.created_at) as since
               from public.audit_logs a cross join lateral jsonb_array_elements(a.new_data->'sent') e
              where a.table_name = 'invoices' and a.record_id = new.id
                and a.action = 'invoice_fulfilled_from_warehouse'
                and a.new_data->>'warehouse' = new.fulfil_warehouse_id::text
                and e->>'product_id' = x.product_id::text) s
     order by x.product_id
  loop
    v_qty := v_it.direct - v_it.refunded - v_it.sent;

    -- 572: DAMAGED. A unit this warehouse sent that came back damaged no longer counts as
    -- sent, so the warehouse sends its replacement (as before 572; not asked of the Owner).
    -- Only what came back since its first send: what came back before that was the store's.
    -- A promotion's units of the same product come from the store, so they are left out.
    -- Without these lines the store gives the replacement.
    v_qty := v_qty + greatest(0,
        coalesce((select sum(d.damaged_quantity) from public.invoice_stock_dispositions d
                    join public.stock_movements m on m.id = d.movement_id
                   where d.invoice_id = new.id and m.product_id = v_it.product_id
                     and d.created_at >= v_it.since), 0)
        - greatest(0, coalesce((select sum(r.quantity) from public.invoice_required_stock(new.id) r
                                 where r.kind = 'product' and r.item_id = v_it.product_id), 0) - v_it.direct));

    -- 572: a correction that leaves it settled sends no more than the store gives in it, above
    -- what it took back ("Only the extra unit"). So nothing goes where a price alone changes,
    -- nor where a promotion or a blind box becomes lines of the same products: the store
    -- gave those before.
    if not v_settling then
      v_qty := least(v_qty, coalesce((
        select sum(case when m.movement_type::text = 'store_sale' then m.quantity else -m.quantity end)
          from public.stock_movements m
         where m.invoice_id = new.id and m.product_id = v_it.product_id and m.created_at = now()
           and m.movement_type::text in ('store_sale','invoice_cancel_return','invoice_refund_return','refund_return')), 0)
        -- Made free of charge, or charged again: with what guarantee_invoice_stock, the trigger
        -- that runs right after this one, will still take (as ensure_invoice_stock_deducted counts).
        + case when old.status is not distinct from new.status then 0 else greatest(0,
            coalesce((select sum(r.quantity) from public.invoice_required_stock(new.id) r
                       where r.kind = 'product' and r.item_id = v_it.product_id), 0)
            - public.invoice_product_net_deducted(new.id, v_it.product_id)) end); end if;
    continue when v_qty <= 0;
    select coalesce(current_qty,0) into v_have from public.warehouse_inventory
     where warehouse_id = new.fulfil_warehouse_id and product_id = v_it.product_id for update;
    if coalesce(v_have,0) < v_qty then
      raise exception 'Warehouse stock ran out for "%" (need %, have %)%',
        v_it.name, v_qty, coalesce(v_have,0),
        case when v_settling then '' else '. This invoice is settled and fulfilled from that warehouse: add stock to the warehouse first, then save this correction again.' end;
    end if;
    update public.warehouse_inventory
       set current_qty = current_qty - v_qty, updated_at = now()
     where warehouse_id = new.fulfil_warehouse_id and product_id = v_it.product_id;

    -- Give back the store stock the normal paid-invoice flow removed, so the
    -- goods are only ever counted out once.
    update public.store_inventory
       set current_qty = current_qty + v_qty, updated_at = now()
     where store_id = new.store_id and product_id = v_it.product_id;
    v_sent := v_sent || jsonb_build_object('product_id', v_it.product_id, 'name', v_it.name, 'quantity', v_qty);
  end loop;

  if v_sent <> '[]'::jsonb then
    perform public.write_audit_ex('invoices', new.id, 'invoice_fulfilled_from_warehouse', null,
      jsonb_build_object('warehouse', new.fulfil_warehouse_id, 'sent', v_sent), 'inventory', null, new.store_id);
  end if;
  return null;
end $function$
$t$;  -- the fifth, whole
  v_def text[]; v_acl text; f oid; k int; v_old bigint; v_new bigint; v_set bigint; v_which text;
begin
  if current_setting('lock_timeout') <> '5s' then
    raise exception '572: run it in one transaction (begin; this file; commit;). Nothing was changed.'; end if;
  for j in 1 .. 5 loop
    f := to_regprocedure('public.' || c_fn[4*j-3]);
    v_def[j] := pg_get_functiondef(f);
    if md5(v_def[j]) = c_fn[4*j] then raise exception '572: it, or a part of it, is in already. Nothing was changed.'; end if;
    if md5(v_def[j]) is distinct from c_fn[4*j-1] then
      raise exception '572: public.% is not the one this was tested with (md5 %). Nothing was changed.', c_fn[4*j-3], coalesce(md5(v_def[j]), 'missing'); end if;
    select string_agg(x::text, ',' order by x::text collate "C") into v_acl from pg_proc p, unnest(p.proacl) x where p.oid = f;
    if v_acl is distinct from c_fn[4*j-2] then
      raise exception '572: the rights on public.% are not as tested (%). Nothing was changed.', c_fn[4*j-3], v_acl; end if;
  end loop;
  -- The trigger runs on every update of an invoice, as the fifth function needs (a corrected invoice that stays settled).
  if not exists (select 1 from pg_trigger where tgrelid = 'public.invoices'::regclass and tgname = 'fulfil_from_warehouse' and tgenabled = 'O'
       and tgfoid = 'public.trg_fulfil_from_warehouse()'::regprocedure and tgtype = 17 and tgattr::text = '' and tgqual is null) then
    raise exception '572: the trigger fulfil_from_warehouse on public.invoices is not as tested. Nothing was changed.'; end if;
  -- Nobody had used a warehouse on an invoice when this was tested (production, 25 Dec 2026: none, none). A cancelled, refunded or deleted
  -- one that nothing was sent for does not count: should it be reopened, 572 treats it as any other; and nobody can set it back.
  select count(*) filter (where new_data->'sent' is null), count(*) filter (where new_data->'sent' is not null) into v_old, v_new
    from public.audit_logs where table_name = 'invoices' and action = 'invoice_fulfilled_from_warehouse';
  select count(*) into v_set from public.invoices where fulfil_warehouse_id is not null and deleted_at is null and status not in ('cancelled','refunded');
  if v_old > 0 or (v_new = 0 and v_set > 0) then
    select string_agg(x.one, '; ' order by x.sent desc, x.invoice_no) || case when max(x.n) > 10 then '; and ' || (max(x.n) - 10) || ' more' else '' end into v_which from (
      select i.invoice_no, o.sent, count(*) over () as n, i.invoice_no || ' (' || replace(i.status::text, '_', ' ') || case when i.deleted_at is null then '' else ', deleted' end
             || case when o.sent then ', sent)' else ', not sent yet)' end as one
        from public.invoices i cross join lateral (select i.id in (select a.record_id from public.audit_logs a
               where a.table_name = 'invoices' and a.action = 'invoice_fulfilled_from_warehouse' and a.new_data->'sent' is null) as sent) o
       where o.sent or (i.fulfil_warehouse_id is not null and i.deleted_at is null and i.status not in ('cancelled','refunded'))
       order by o.sent desc, i.invoice_no limit 10) x;
    raise exception '572: a warehouse was used on invoices since this was tested (% sent without a list of what was sent, % with "Fulfil from" set): %. One not sent yet: set "Fulfil from" back to this store''s stock, run this again, then choose the warehouse again. One that is sent: 572 would take everything on it as sent, so look at it first; this check then has to be changed. Nothing was changed.',
      v_old, v_set, coalesce(v_which, 'none found'); end if;
  for i in 1 .. cardinality(c_part) by 3 loop
    k := c_part[i]::int;
    if (length(v_def[k]) - length(replace(v_def[k], c_part[i+1], ''))) / length(c_part[i+1]) <> 1 then
      raise exception '572: part % is not in the function exactly once. Nothing was changed.', (i + 2) / 3; end if;
    v_def[k] := replace(v_def[k], c_part[i+1], c_part[i+2]);
  end loop;
  v_def[5] := c_trigger;
  for j in 1 .. 5 loop
    if md5(v_def[j]) <> c_fn[4*j] then
      raise exception '572: the new text of public.% is not the tested one (md5 %). Nothing was changed.', c_fn[4*j-3], md5(v_def[j]); end if;
    execute v_def[j];
    f := to_regprocedure('public.' || c_fn[4*j-3]);
    select string_agg(x::text, ',' order by x::text collate "C") into v_acl from pg_proc p, unnest(p.proacl) x where p.oid = f;
    if md5(pg_get_functiondef(f)) <> c_fn[4*j] or v_acl is distinct from c_fn[4*j-2] then
      raise exception '572: public.% was not installed as tested. Nothing was changed.', c_fn[4*j-3]; end if;
  end loop;
end $m572$;
