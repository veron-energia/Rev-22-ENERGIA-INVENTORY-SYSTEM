-- Moves one VIP ticket, already paid for one seminar, to another: the same guest, invoice and payment, with the other
-- seminar's VIP ticket at the same price. For a guest who asked to come to the other seminar instead. It is run by hand on
-- an Owner's or Manager's word, one guest at a time. This file holds no name or number: the guest is given when it is run.
--
-- What changes
--   * the invoice's ticket line: its seminar, days and name, with a revision and an audit row, as a correction writes them
--   * the guest's record: the same one, now on the other seminar's list for all its days
--   * a VIP bought on the first seminar's website: it lets go of the ticket. The registration there stays cancelled
--     ("Moved to ..."), its order is closed with the same note, and neither comes back by itself later
-- What does not (checked before it ends; if any of it did change, nothing is kept)
--   * the invoice's number, date, customer, total, payments, refunds, vouchers, staff and affiliate commission. The app's
--     own Correct works the commission out again with the store's staff of today; this does not
--   * the guest's name, phone, note and everyone else's records
-- No message goes to anyone, and no payment company is told anything.
-- It stops, changing nothing, for anything not plain: pg_temp.vip_move_check says why.
--
-- HOW: in one transaction. Once with rollback to see what it answers, then with commit:
--   begin;
--   set local lock_timeout = '2s';
--   <this file>
--   select pg_temp.vip_move_check('<guest id>', '<the other seminar''s website code>');   -- reads only
--   select pg_temp.vip_move('<guest id>', '<the other seminar''s website code>', '<Owner or Manager id>', '<why>');
--   rollback;   -- then commit;
-- BACK: select pg_temp.vip_move_back('<guest id>', '<Owner or Manager id>', '<why>');
-- TESTS: scripts/events/tests/move-vip-to-another-seminar.sql

-- What stands in the way (holds; none: ok), and the VIP people of both seminars. It only reads, and names nobody.
create function pg_temp.vip_move_check(p_guest uuid, p_to text) returns jsonb language sql stable set search_path to 'public', 'pg_temp' as $check$
with a as (select p_guest as guest_id, p_to as code),
g as (select x.* from a join public.event_guests x on x.id = a.guest_id),
i as (select x.* from g join public.invoices x on x.id = g.invoice_id),
it as (select x.* from g join public.invoice_items x on x.id = g.invoice_item_id),
s1 as (select x.* from g join public.event_web_settings x on x.event_id = g.event_id),
s2 as (select x.* from a join public.event_web_settings x on x.code = a.code),
e2 as (select x.* from s2 join public.events x on x.id = s2.event_id),
o2 as (select x.*, (select array_agg(d.day order by d.day) from public.event_days d where d.event_id = x.event_id) as days
         from s2 join public.event_ticket_options x on x.id = s2.vip_option_id and x.event_id = s2.event_id),
-- The website's side, when the ticket was bought there: the person, the order.
p as (select x.* from g join public.event_registration_people x on x.vip_guest_id = g.id),
f as (select x.* from p join public.event_guests x on x.id = p.free_guest_id),
op as (select x.* from i join public.event_vip_order_people x on x.invoice_id = i.id),
o as (select x.* from op join public.event_vip_orders x on x.id = op.order_ref),
own as (select id from g union select id from f),
who as (select g.customer_id, public.normalize_customer_phone(g.phone) as phone, public.customer_name_words(g.name) as words from g),
-- Anyone else at either seminar who may be the same person: the same customer, phone or name.
same as (
  select x.event_id from who, public.event_guests x
   where x.event_id in (select event_id from g union select event_id from s2) and x.status = 'registered' and x.id not in (select id from own)
     and (x.customer_id = who.customer_id or public.normalize_customer_phone(x.phone) = who.phone or public.customer_name_words(x.name) = who.words)
  union all
  select x.event_id from who, public.event_registration_people x
   where x.event_id in (select event_id from g union select event_id from s2) and not x.is_test and x.match <> 'closed' and x.id not in (select id from p)
     and (x.customer_id = who.customer_id or x.phone_norm = who.phone or public.customer_name_words(x.full_name) = who.words)),
n1 as (select c.people from g, public.event_vip_count(g.event_id) c),
n2 as (select c.people, (select l.people_limit from public.event_vip_limits l where l.event_id = s2.event_id) as people_limit from s2, public.event_vip_count(s2.event_id) c),
h as (select b.n, b.hold from (values
  (1, (select count(*) from g) = 1 and (select g.source = 'ticket' and g.status = 'registered' from g), 'this is not a guest with a ticket on a guest list'),
  (2, (select count(*) from e2) = 1 and (select e2.deleted_at is null and e2.is_active and s2.mode = 'live' from e2, s2) and (select o2.is_active from o2),
      'the other seminar, or its website or VIP ticket, is not open'),
  (3, (select g.event_id <> s2.event_id from g, s2), 'the guest is on that seminar''s list already'),
  (4, (select s1.vip_option_id = g.ticket_option_id and it.event_ticket_option_id = g.ticket_option_id from s1, g, it), 'the ticket is not the first seminar''s VIP ticket'),
  (5, (select o2.days_count = cardinality(o2.days) from o2), 'the other seminar''s VIP ticket is not for all its days'),
  (6, (select it.quantity = 1 and it.line_total = it.unit_price and coalesce(it.line_discount, 0) = 0 and coalesce(it.foc_quantity, 0) = 0 and it.line_voucher_id is null from it)
      and (select count(*) from public.event_guests x where x.invoice_item_id = (select id from it)) = 1
      and (select count(*) from public.invoice_items x where x.invoice_id = (select id from i) and x.line_kind = 'event_ticket') = 1, 'the invoice is not for one person''s one full-price ticket'),
  (7, (select it.unit_price = public.event_ticket_price(o2.id, public.event_ticket_price_date(i.business_date)) from it, o2, i), 'the two tickets do not cost the same on the invoice''s date'),
  (8, (select i.status::text = 'paid' and i.deleted_at is null and i.total_amount > 0 and i.paid_amount = i.total_amount and not coalesce(i.is_topup, false) and not coalesce(i.is_exchange, false) from i),
      'the invoice is not simply paid in full'),
  (9, not exists (select 1 from public.invoice_refunds x where x.invoice_id = (select id from i))
      and not exists (select 1 from public.approval_requests x where x.related_record_id = (select id from i) and x.status::text = 'pending'), 'a refund or a request stands on the invoice'),
  (10, (select g.customer_id is not null and g.customer_id = i.customer_id and public.normalize_customer_phone(g.phone) is not null from g, i), 'the guest is not plainly the invoice''s customer, with a phone'),
  (11, not exists (select 1 from public.event_guest_days x where x.guest_id in (select id from own) and x.attended_at is not null), 'the guest has checked in at the first seminar'),
  (12, not exists (select 1 from public.event_vip_gifts x where x.guest_id in (select id from own) and x.undone_at is null), 'the guest has been given a VIP gift'),
  (13, not exists (select 1 from public.event_guest_staff_notes x where x.guest_id in (select id from own) and x.note <> ''), 'the guest has staff notes for the first seminar''s days, which would stay behind'),
  (14, not exists (select 1 from public.event_planning_answers x where x.guest_id = (select id from g)), 'the guest has planning answers for the first seminar on this ticket'),
  (15, case when (select count(*) from p) = 0 then (select count(*) from op) = 0
            else (select count(*) from p) = 1 and (select count(*) from op) = 1
             and (select op.person_id = p.id and op.invoice_item_id = it.id from op, p, it)
             and (select o.provider = 'hitpay' and o.status = 'invoiced' and o.quantity = 1 and o.refunded_cents_total = 0 and not o.is_test and o.event_id = g.event_id from o, g)
             and (select p.event_id = g.event_id and not p.is_test and p.match not in ('held', 'closed') and p.signed_up_again_at is null from p, g)
             and (select f.status = 'cancelled' and f.cancelled_reason like 'Upgraded to VIP%' from f)
             and not exists (select 1 from public.event_vip_order_people x join public.event_vip_orders y on y.id = x.order_ref
                              where x.person_id = (select id from p) and y.id <> (select id from o) and y.status in ('pending', 'recorded', 'needs_review', 'invoiced')) end,
       'the website''s records of this VIP are not one plain, paid HitPay order for one person'),
  (16, not exists (select 1 from same, g where same.event_id = g.event_id), 'the first seminar has another record with the same customer, phone or name'),
  (17, not exists (select 1 from same, s2 where same.event_id = s2.event_id), 'the other seminar already has someone with the same customer, phone or name'),
  (18, (select n2.people_limit is null or n2.people < n2.people_limit from n2), 'VIP is full at the other seminar')
 ) b(n, ok, hold) where b.ok is not true)
select jsonb_build_object('ok', not exists (select 1 from h), 'holds', coalesce((select jsonb_agg(h.hold order by h.n) from h), '[]'::jsonb),
  'bought', case when exists (select 1 from op) or exists (select 1 from p) then 'on the website' else 'at the counter' end,
  'vip_people', jsonb_build_object('first', (select people from n1), 'other', (select people from n2), 'other_limit', (select people_limit from n2)))
$check$;

-- Everything the move must leave alone, in fingerprints: every table with rows for this invoice, the invoice but for its
-- edit marks, its lines but for the ticket's seminar, the vouchers it gave, the guest but for the seminar.
create function pg_temp.vip_move_kept(p_invoice uuid, p_item uuid, p_guest uuid) returns jsonb language plpgsql as $kept$
declare t text; v text; r jsonb := '{}';
begin
  for t in select c.table_name from information_schema.columns c join information_schema.tables x on x.table_schema = c.table_schema and x.table_name = c.table_name
            where c.table_schema = 'public' and c.column_name = 'invoice_id' and x.table_type = 'BASE TABLE'
              and c.table_name not in ('event_guests', 'invoice_items', 'invoice_revisions', 'event_vip_order_people') loop
    execute format('select count(*) || '':'' || md5(coalesce(string_agg(to_jsonb(x)::text, ''|'' order by to_jsonb(x)::text collate "C"), '''')) from public.%I x where x.invoice_id = $1', t) into v using p_invoice;
    r := r || jsonb_build_object(t, v);
  end loop;
  return r || (select jsonb_build_object(
    'the invoice', (select md5((to_jsonb(x) - array['edit_count', 'edited_by', 'edited_at'])::text) from public.invoices x where x.id = p_invoice),
    'its other lines', (select md5(coalesce(string_agg(to_jsonb(x)::text, '|' order by x.id), '')) from public.invoice_items x where x.invoice_id = p_invoice and x.id <> p_item),
    'the ticket line', (select md5((to_jsonb(x) - array['event_ticket_option_id', 'price_source_id', 'event_days', 'item_name_snapshot'])::text) from public.invoice_items x where x.id = p_item),
    'its vouchers', (select md5(coalesce(string_agg(to_jsonb(x)::text, '|' order by x.id), '')) from public.customer_reward_vouchers x
                      where x.id in (select b.reward_voucher_id from public.invoice_benefit_values b where b.invoice_id = p_invoice)),
    'the guest', (select md5((to_jsonb(x) - array['event_id', 'ticket_option_id', 'updated_at', 'updated_by'])::text) from public.event_guests x where x.id = p_guest)));
end $kept$;

-- The ticket line and its guest put on another seminar's ticket, and the invoice's history of it, as a correction writes it.
create function pg_temp.vip_move_line(p_invoice uuid, p_item uuid, p_guest uuid, p_option uuid, p_days date[], p_reason text) returns integer language plpgsql as $line$
declare i public.invoices%rowtype; v_rev integer; v_before jsonb; v_after jsonb;
begin
  select * into i from public.invoices where id = p_invoice;
  select coalesce(max(revision_no), 0) + 1 into v_rev from public.invoice_revisions where invoice_id = i.id;
  v_before := jsonb_build_object('invoice', to_jsonb(i), 'edited_from_status', i.status,
    'items', (select coalesce(jsonb_agg(to_jsonb(x) order by x.id), '[]') from public.invoice_items x where x.invoice_id = i.id),
    'selections', (select coalesce(jsonb_agg(to_jsonb(s)), '[]') from public.invoice_promotion_selections s join public.invoice_items x on x.id = s.invoice_item_id where x.invoice_id = i.id));
  insert into public.invoice_revisions (invoice_id, revision_no, snapshot, edited_by, edit_reason) values (i.id, v_rev, v_before, auth.uid(), p_reason);
  update public.invoice_items set event_ticket_option_id = p_option, price_source_id = p_option, event_days = p_days where id = p_item;
  perform public.event_sync_ticket_line(p_item, '{}'::jsonb);   -- the same guest record, on the new days; it refuses one who has checked in
  update public.event_guests set updated_at = now(), updated_by = auth.uid() where id = p_guest;
  update public.invoices set edit_count = coalesce(edit_count, 0) + 1, edited_by = auth.uid(), edited_at = now() where id = i.id;
  v_after := (select jsonb_build_object('invoice', to_jsonb(v), 'items', (select jsonb_agg(to_jsonb(x)) from public.invoice_items x where x.invoice_id = i.id)) from public.invoices v where v.id = i.id);
  update public.invoice_revisions set after_snapshot = v_after where invoice_id = i.id and revision_no = v_rev;
  perform public.write_audit_ex('invoices', i.id, 'invoice_corrected', v_before, v_after, 'invoices', p_reason, i.store_id);
  return v_rev;
end $line$;

-- Who it is done for: an Owner or Manager, whose name the history carries.
create function pg_temp.vip_move_as(p_as uuid, p_reason text) returns void language plpgsql as $as$
begin
  if not exists (select 1 from public.profiles x where x.id = p_as and x.is_active and x.role::text in ('owner', 'manager')) then
    raise exception 'Give the Owner or Manager it is done for'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'Give the reason'; end if;
  perform set_config('request.jwt.claim.sub', p_as::text, true), set_config('request.jwt.claim.role', 'authenticated', true),
          set_config('request.jwt.claims', json_build_object('sub', p_as, 'role', 'authenticated')::text, true);
end $as$;

create function pg_temp.vip_move(p_guest uuid, p_to text, p_as uuid, p_reason text) returns jsonb language plpgsql as $move$
declare
  g public.event_guests%rowtype; i public.invoices%rowtype; it public.invoice_items%rowtype; o2 public.event_ticket_options%rowtype;
  p public.event_registration_people%rowtype; f public.event_guests%rowtype; o public.event_vip_orders%rowtype;
  v_check jsonb; v_kept jsonb; v_now jsonb; v_to uuid; v_to_name text; v_days date[]; v_note text; v_rev integer; n1 integer; n2 integer; v_line jsonb;
begin
  perform pg_temp.vip_move_as(p_as, p_reason);
  -- Held until the end, in the order the app takes them: the website order (as HitPay's messages do), the invoice, the guest.
  select x.* into o from public.event_guests y join public.event_vip_order_people z on z.invoice_id = y.invoice_id join public.event_vip_orders x on x.id = z.order_ref where y.id = p_guest limit 1;
  if o.id is not null then
    perform pg_advisory_xact_lock(hashtextextended('event-vip-order:' || o.order_id, 0));
    select * into o from public.event_vip_orders where id = o.id for update;
  end if;
  select x.* into i from public.invoices x join public.event_guests y on y.invoice_id = x.id where y.id = p_guest for update of x;
  perform 1 from public.event_registration_people x where x.vip_guest_id = p_guest for update;
  select * into g from public.event_guests where id = p_guest for update;

  v_check := pg_temp.vip_move_check(p_guest, p_to);
  if not (v_check->>'ok')::boolean then
    raise exception 'Not moved: %. Nothing was changed.', (select string_agg(x, '; ') from jsonb_array_elements_text(v_check->'holds') x); end if;
  select s.event_id, e.name into v_to, v_to_name from public.event_web_settings s join public.events e on e.id = s.event_id where s.code = p_to;
  select x.* into o2 from public.event_web_settings s join public.event_ticket_options x on x.id = s.vip_option_id where s.event_id = v_to;
  select array_agg(d.day order by d.day) into v_days from public.event_days d where d.event_id = v_to;
  select * into it from public.invoice_items where id = g.invoice_item_id;
  v_line := public.event_ticket_line_check(jsonb_build_object('quantity', 1, 'event_ticket_option_id', o2.id, 'event_days', to_jsonb(v_days),
    'attendees', jsonb_build_array(jsonb_build_object('name', g.name, 'phone', g.phone))), i.business_date);   -- as a sale would be checked
  if (v_line->>'price')::numeric <> it.unit_price then raise exception 'Not moved: the price is not the same. Nothing was changed.'; end if;
  n1 := (select people from public.event_vip_count(g.event_id)); n2 := (select people from public.event_vip_count(v_to));
  v_kept := pg_temp.vip_move_kept(i.id, it.id, g.id);
  v_note := 'Moved to ' || v_to_name || ' · ' || i.invoice_no;

  v_rev := pg_temp.vip_move_line(i.id, it.id, g.id, o2.id, v_days, btrim(p_reason));
  -- The first seminar's website lets go of it, so that nothing there can bring a second ticket or place back.
  select * into p from public.event_registration_people where vip_guest_id = g.id;
  if p.id is not null then
    select * into f from public.event_guests where id = p.free_guest_id;
    update public.event_registration_people set vip_guest_id = null, updated_at = now() where id = p.id;
    update public.event_guests set cancelled_reason = v_note, updated_at = now(), updated_by = auth.uid() where id = f.id;
    update public.event_vip_order_people set invoice_item_id = null where order_ref = o.id and person_id = p.id;   -- the invoice stays: a refund still finds it
    update public.event_vip_orders set status_before_dismiss = o.status, reason_before_dismiss = o.review_reason, status = 'dismissed', review_reason = v_note,
           updated_at = now(), updated_by = auth.uid() where id = o.id;
  end if;
  perform public.write_audit_ex('event_guests', g.id, 'event_vip_moved',
    jsonb_build_object('event_id', g.event_id, 'ticket_option_id', g.ticket_option_id, 'event_days', to_jsonb(it.event_days), 'item_name', it.item_name_snapshot, 'price_source_id', it.price_source_id,
      'person_id', p.id, 'free_guest_id', f.id, 'free_reason', f.cancelled_reason,
      'order', case when p.id is not null then jsonb_build_object('id', o.id, 'review_reason', o.review_reason, 'status_before_dismiss', o.status_before_dismiss, 'reason_before_dismiss', o.reason_before_dismiss) end),
    jsonb_build_object('event_id', v_to, 'ticket_option_id', o2.id, 'event_days', to_jsonb(v_days), 'invoice_id', i.id, 'invoice_item_id', it.id, 'invoice_no', i.invoice_no, 'revision', v_rev, 'note', v_note),
    'events', btrim(p_reason), i.store_id);
  set constraints all immediate;   -- the other seminar's VIP limit answers now

  -- As it must be, or nothing is kept.
  v_now := pg_temp.vip_move_kept(i.id, it.id, g.id);
  if v_now is distinct from v_kept then
    raise exception 'Not moved: this would also change % of the invoice. Nothing was changed.', (select string_agg(k, ', ') from jsonb_object_keys(v_kept) k where v_now->k is distinct from v_kept->k); end if;
  if not exists (select 1 from public.event_guests x where x.id = g.id and x.event_id = v_to and x.ticket_option_id = o2.id and x.status = 'registered')
     or (select array_agg(d.day order by d.day) from public.event_guest_days d where d.guest_id = g.id and d.attended_at is null) is distinct from v_days
     or exists (select 1 from public.event_guest_days d where d.guest_id = g.id and d.attended_at is not null)
     or exists (select 1 from public.event_registration_people x where x.vip_guest_id = g.id)
     or (p.id is not null and (public.event_web_person_view(p.id)->>'vip' <> 'none' or (public.event_web_person_view(p.id)->>'can_upgrade')::boolean))
     or (select people from public.event_vip_count(g.event_id)) <> n1 - 1 or (select people from public.event_vip_count(v_to)) <> n2 + 1 then
    raise exception 'Not moved: it did not come out as it must. Nothing was changed.'; end if;
  return jsonb_build_object('moved', true, 'to', v_to_name, 'bought', v_check->'bought', 'invoice_revision', v_rev, 'amount', it.unit_price, 'unchanged', (select count(*) from jsonb_object_keys(v_kept)),
    'vip_people', jsonb_build_object('first', jsonb_build_array(n1, n1 - 1), 'other', jsonb_build_array(n2, n2 + 1), 'other_limit', v_check->'vip_people'->'other_limit'));
end $move$;

-- The way back: the last move of this guest undone, with the same guards, the first seminar's website linked as before.
create function pg_temp.vip_move_back(p_guest uuid, p_as uuid, p_reason text) returns jsonb language plpgsql as $back$
declare
  g public.event_guests%rowtype; i public.invoices%rowtype; it public.invoice_items%rowtype; l public.audit_logs%rowtype; v_o uuid; v_p uuid; v_f uuid; v_hold text;
  v_kept jsonb; v_now jsonb; v_rev integer; n1 integer; n2 integer;
begin
  perform pg_temp.vip_move_as(p_as, p_reason);
  select * into l from public.audit_logs x where x.table_name = 'event_guests' and x.record_id = p_guest and x.action in ('event_vip_moved', 'event_vip_moved_back') order by x.created_at desc, x.action desc limit 1;
  if l.id is null or l.action <> 'event_vip_moved' then raise exception 'This guest was not moved, or is back already. Nothing was changed.'; end if;
  v_p := (l.old_data->>'person_id')::uuid; v_f := (l.old_data->>'free_guest_id')::uuid; v_o := (l.old_data->'order'->>'id')::uuid;
  if v_o is not null then
    perform pg_advisory_xact_lock(hashtextextended('event-vip-order:' || x.order_id, 0)) from public.event_vip_orders x where x.id = v_o;
    perform 1 from public.event_vip_orders where id = v_o for update;
  end if;
  select x.* into i from public.invoices x where x.id = (l.new_data->>'invoice_id')::uuid for update;
  if v_p is not null then perform 1 from public.event_registration_people where id = v_p for update; end if;
  select * into g from public.event_guests where id = p_guest for update;
  select * into it from public.invoice_items where id = (l.new_data->>'invoice_item_id')::uuid;
  v_hold := case
    when g.status <> 'registered' or g.event_id <> (l.new_data->>'event_id')::uuid or it.event_ticket_option_id <> (l.new_data->>'ticket_option_id')::uuid or it.quantity <> 1 then 'the ticket has changed since'
    when i.status::text <> 'paid' or i.deleted_at is not null or i.paid_amount <> i.total_amount or exists (select 1 from public.invoice_refunds x where x.invoice_id = i.id)
      or exists (select 1 from public.approval_requests x where x.related_record_id = i.id and x.status::text = 'pending') then 'the invoice is not simply paid in full'
    when exists (select 1 from public.event_guest_days x where x.guest_id = g.id and x.attended_at is not null) then 'the guest has checked in'
    when exists (select 1 from public.event_vip_gifts x where x.guest_id = g.id and x.undone_at is null) then 'the guest has been given a VIP gift'
    when exists (select 1 from public.event_guest_staff_notes x where x.guest_id = g.id and x.note <> '') then 'the guest has staff notes, which would stay behind'
    when v_p is not null and not (exists (select 1 from public.event_registration_people x where x.id = v_p and x.vip_guest_id is null and x.match <> 'closed')
      and exists (select 1 from public.event_guests x where x.id = v_f and x.status = 'cancelled' and x.cancelled_reason = l.new_data->>'note')
      and exists (select 1 from public.event_vip_orders x where x.id = v_o and x.status = 'dismissed' and x.review_reason = l.new_data->>'note' and x.refunded_cents_total = 0)) then 'the website''s records have changed since' end;
  if v_hold is not null then raise exception 'Not moved back: %. Nothing was changed.', v_hold; end if;
  n1 := (select people from public.event_vip_count((l.old_data->>'event_id')::uuid)); n2 := (select people from public.event_vip_count(g.event_id));
  v_kept := pg_temp.vip_move_kept(i.id, it.id, g.id);
  v_rev := pg_temp.vip_move_line(i.id, it.id, g.id, (l.old_data->>'ticket_option_id')::uuid, array(select jsonb_array_elements_text(l.old_data->'event_days'))::date[], btrim(p_reason));
  update public.invoice_items set item_name_snapshot = l.old_data->>'item_name', price_source_id = (l.old_data->>'price_source_id')::uuid where id = it.id;
  if v_p is not null then
    update public.event_vip_orders set status = 'invoiced', review_reason = l.old_data->'order'->>'review_reason', status_before_dismiss = l.old_data->'order'->>'status_before_dismiss',
           reason_before_dismiss = l.old_data->'order'->>'reason_before_dismiss', updated_at = now(), updated_by = auth.uid() where id = v_o;
    update public.event_vip_order_people set invoice_item_id = it.id where order_ref = v_o and person_id = v_p;
    update public.event_guests set cancelled_reason = l.old_data->>'free_reason', updated_at = now(), updated_by = auth.uid() where id = v_f;
    update public.event_registration_people set vip_guest_id = g.id, updated_at = now() where id = v_p;
  end if;
  perform public.write_audit_ex('event_guests', g.id, 'event_vip_moved_back', l.new_data, l.old_data || jsonb_build_object('revision', v_rev), 'events', btrim(p_reason), i.store_id);
  set constraints all immediate;
  v_now := pg_temp.vip_move_kept(i.id, it.id, g.id);
  if v_now is distinct from v_kept then
    raise exception 'Not moved back: this would also change % of the invoice. Nothing was changed.', (select string_agg(k, ', ') from jsonb_object_keys(v_kept) k where v_now->k is distinct from v_kept->k); end if;
  if (v_p is not null and public.event_web_person_view(v_p)->>'vip' <> 'paid')
     or (select people from public.event_vip_count((l.old_data->>'event_id')::uuid)) <> n1 + 1 or (select people from public.event_vip_count(g.event_id)) <> n2 - 1 then
    raise exception 'Not moved back: it did not come out as it must. Nothing was changed.'; end if;
  return jsonb_build_object('moved_back', true, 'invoice_revision', v_rev, 'vip_people', jsonb_build_object('first', jsonb_build_array(n1, n1 + 1), 'other', jsonb_build_array(n2, n2 - 1)));
end $back$;
