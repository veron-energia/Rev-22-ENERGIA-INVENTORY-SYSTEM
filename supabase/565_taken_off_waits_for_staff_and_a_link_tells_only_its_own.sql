-- 565_taken_off_waits_for_staff_and_a_link_tells_only_its_own.sql
--
-- TWO FIXES TO THE ENTRY FEE TAKEN BY A WEBSITE (564; the owner's yes, 22 Dec 2026)
--
--   1. WHO STAFF TOOK OFF THE LIST WAITS FOR STAFF, ALSO WHILE THE WEBSITE TAKES THE FEE. Since 449 (the owner, 22 Oct 2026:
--      "Hold for staff to decide") somebody taken off the guest list who signs up again is held under To match: staff put them
--      back, or an Owner or Manager closes it. 564 made an exception while the website takes the entry fee: they signed up as
--      somebody new, paid, and were back on the list. Now they wait for staff there too, and are asked for no payment. A sign-up
--      under another name with that person's phone and email is held for staff to match, as it is while entry is free.
--      Not one of these, and as before: somebody whose entry fee or VIP was refunded (they can pay again), somebody whose
--      registration an Owner or Manager closed (they sign up as anyone), and who is on the list by another sign-up or ticket.
--   2. A PERSONAL LINK TELLS ONLY WHAT ITS OWN SIGN-UP IS. A sign-up that is not on the list by itself, for somebody who is, by a
--      ticket sold at the counter or by another sign-up, had a link that said which ticket that was, whether it was paid, and its
--      days. Whoever knows a guest's name and phone could have made that sign-up. Now the link says that they are registered and
--      that nothing is sold there (the new reason 'other_record'), with the days the sign-up itself chose; and a checkout for
--      them is refused with one code ('nothing_to_pay'), whatever the other record is. Staff see all of it, as before.
--      It also stops a link from offering VIP to somebody who signed up free and has bought a ticket at the counter since (the
--      checkout refused it; nobody was charged).
--
--   And five small ones, found while testing the two. A checkout an Owner or Manager closed is never opened again by the
--   website, also when their reason begins with "replaced by" (564 told the ones it replaced by those words; they carry a mark
--   of their own now). Somebody whose registration an Owner or Manager closed cannot start a payment from a page still open (564
--   saw that by their free guest record, and one who never paid has none; such a payment waited for staff to refund it). With
--   the fee switched off again, somebody who is VIP by an upgrade, or on the list by another sign-up, cannot start a VIP checkout
--   from an old page either (564 looked for that only while the website takes the fee). Somebody who signed up more than once
--   and asks for another day gets it on the sign-up they are on the list by, not on an older one that was never paid. And the
--   check at the end of this file names the rights of each function.
--
-- CHANGED (the lines marked 565): event_web_person_entry, event_web_person_view, event_web_register, event_web_vip_checkout,
--   event_web_replace_checkouts, event_vip_person_problems. Nothing else: no table, setting, guest, order, invoice, payment or
--   message. For an event without paid entry, and for everybody who is on the list by their own sign-up alone, every answer is
--   the one it was.
--
-- GO-LIVE: after the website that knows 'other_record' is up (it reads the answers of before, too). In ONE transaction (it
--   refuses otherwise); it waits for no table. It refuses, changing nothing, if it is in already, or if a function it changes or
--   relies on is not production's of 22 Dec 2026 with 564 in.
-- UNDO: scripts/events/undo-565.sql, at any time.
-- TESTS: scripts/events/tests/taken-off-and-own-link-565.sql, taken-off-and-own-link-race-565.sh (the same moment) and
--   taken-off-and-own-link-go-live-565.sh (put in and taken out).
set local lock_timeout = '240ms';
do $guard$
declare
  c_known constant text[] := array[  -- changed here, then relied on
    'event_web_person_entry(uuid)',                 '17984d007dc3963036c0c478efb55901',
    'event_web_person_view(uuid)',                  '8ca792800c00fdc296b0fa423dfa4dd5',
    'event_vip_person_problems(uuid)',              '5d8ed93b8a534cd166fad5dc86227fc8',
    'event_web_register(uuid,jsonb)',               'dfd38f735e0589248cd8860990cbd414',
    'event_web_vip_checkout(uuid,jsonb)',           '96a7cd85e8e04706ac1275b166a6ff84',
    'event_web_replace_checkouts(uuid[],uuid[],text)','5032663d1b3f67ef6c0984d63112cd21',
    'event_web_open_state(uuid)',                   'bbca73c95fc5f0de37196ab817905a82',
    'event_web_takes_entry(uuid)',                  'afbf6dd832f612075157dd34dc45684e',
    'event_web_ticket_cents(uuid,text)',            'c29d4ca87111f02c4a9f03620f608d41',
    'event_web_place(uuid)',                        'f65af0d4d80741d82aa21b1c5a623d3d',
    'event_web_ticket_kind(uuid)',                  'fded2212ea0da2ee7857a02b9d02c00c',
    'event_web_person_vip_state(uuid)',             '53ee3be8b98cd5885c48e2efc9b05617',
    'event_web_hold_checkouts(text[],text)',        'd39c91155073c753fd1305faf90a3c9c',
    'event_ticket_held(uuid,text,text,uuid)',       '6c07fa5b4201a46df2e0a4b0581408dc',
    'event_same_person(text,text[],uuid,text,text[],uuid)','45d4f04e0f18f8e2b62ee962ca51c496',
    'event_guest_phones(text,uuid)',                'a057cf092151fa0eef2c9459f63e5d09',
    'event_phone_end(text)',                        '66533200d8dcdbe72c89cbed09282b58',
    'event_upgrade_problem(uuid,uuid)',             'e3f2eee4b19a10643dff9f49823978f5',
    'event_standard_foc(uuid)',                     'ea6a15bbd723dd90d8e6e45dc45ceb87',
    'event_vip_no_room(uuid,integer)',              'b7177abf3c99186ea883e12427f4a97d',
    'event_web_match_customer(text,text,text)',     '152f66cc65f18b4b8ef4faf947949622',
    'event_web_add_free_guest(uuid)',               '7ad9990881812b7163e24b50c7cf9c6f',
    'customer_names_match(text,text)',              'ef1af52e4888cefb6037a2291f4e011d',
    'normalize_customer_match_name(text)',          '0572764712e179dc606c66f9f3dbaa03',
    'trg_event_one_entry()',                        '987e1921d850d3d1c97c0a0ecf8d9373',
    'event_web_person(uuid,jsonb)',                 'f0b4c09efcb6af944a8d73cd9f1f555b',
    'event_web_order_answer(uuid)',                 '619785f04110f1b6541348225f124417',
    'event_web_vip_paid(uuid,jsonb)',               '3f96341736b510881f5e672a2bee8bf7',
    'event_web_vip_transfer(uuid,jsonb)',           '440f0cf7ed8e0cbd633c8a3296023c13',
    'event_vip_make_invoices(uuid,boolean)',        '54d37504bcbb92152faab1c2a66483d8',
    'event_web_sync(uuid,jsonb)',                   '57b1397c306771f86370e9060b47116c',
    'event_web_vip_link_request(text,uuid,jsonb)',  'de09119f956a04f3277bec8df12e669d',
    'event_web_planning_state(uuid)',               'e71932350cec89927f93ba02e1308b7f',
    'event_web_planning_answers(uuid,jsonb)',       'c4e8a38a8228f0e015cbb96a39955dfd',
    'event_web_guest_extras(uuid)',                 '96e8c035abc6bd211267fa8f58cf9a36',
    'event_entry(uuid)',                            'a5bc2dd7a62f6cd7a66f083cc46eee91',
    'event_set_guest_cancelled(uuid,boolean,text)', '0fa24b0ce33552800e70007a9b925137',
    'event_registration_close(uuid,text)',          'd4f37a11748fb4e6b23776c518b79fc2',
    'event_vip_order_dismiss(uuid,text,boolean)',   '545f05f7883f42056a27440a70bb30c2'];
begin
  if current_setting('lock_timeout') <> '240ms' then
    raise exception '565: run it in one transaction (begin; this file; commit;). Nothing was changed.'; end if;
  if to_regprocedure('public.event_web_person_entry(uuid)') is null then raise exception '565: 564 is not in. Nothing was changed.'; end if;
  if pg_get_functiondef('public.event_web_person_view(uuid)'::regprocedure) like '%other\_record%' then
    raise exception '565: it is in already. Nothing was changed.'; end if;
  for i in 1 .. cardinality(c_known) by 2 loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_known[i]))) is distinct from c_known[i + 1] then
      raise exception '565: public.% is not the one this was tested with. Nothing was changed.', c_known[i]; end if;
  end loop;
end $guard$;

CREATE OR REPLACE FUNCTION public.event_web_person_entry(p_person_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare p public.event_registration_people%rowtype; g public.event_guests%rowtype; v_status text; v_foc boolean;
begin
  -- 564: what the place of someone who signed up on the website stands on (the contract's EntryState):
  --   free       on the list, with nothing to pay (signed up free, or let in by FOC; 565: or on it by a record that is not
  --              this sign-up's own)
  --   paid       on the list by a paid ticket (Standard or VIP)
  --   pending    a payment for their place waits: a checkout still open, money or a transfer a Manager has not dealt with,
  --              or their invoice reopened and not paid again
  --   unpaid     not on the list: the entry fee, or VIP, is still to be paid (or was refunded)
  --   cancelled  taken off the list, or closed, by staff
  select * into p from public.event_registration_people where id = p_person_id;
  if p.id is null or p.match = 'closed' then return 'cancelled'; end if;
  if p.is_test then  -- a test key's: what a live key would have done
    return case
      when exists (select 1 from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                    where op.person_id = p.id and o.status = 'test' and o.test_would = 'invoiced') then 'paid'
      when exists (select 1 from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                    where op.person_id = p.id and ((o.status = 'pending' and o.expires_at > now())
                                                   or (o.status = 'test' and o.test_would in ('recorded', 'needs_review')))) then 'pending'
      when public.event_web_takes_entry(p.event_id) then 'unpaid' else 'free' end; end if;
  select * into g from public.event_guests where id = public.event_web_place(p.id);
  if g.id is not null then
    -- 565: by another record of the same person (a ticket sold at the counter, another sign-up) there is nothing to pay here,
    -- and that is all this sign-up says of it: whoever knows a guest's name and phone can sign up as them.
    if g.source = 'free' or not coalesce(g.id in (p.free_guest_id, p.vip_guest_id), false) then return 'free'; end if;
    select i.status::text, coalesce(it.foc_quantity, 0) > 0 into v_status, v_foc
      from public.invoices i left join public.invoice_items it on it.id = g.invoice_item_id where i.id = g.invoice_id;
    return case when v_foc or v_status = 'completed_foc' then 'free'
                when v_status in ('paid', 'cancellation_requested', 'refund_requested') then 'paid'
                -- An upgrade not paid yet: they are on the list by the Standard ticket it stands on.
                when g.upgrade_of is not null then case when public.event_standard_foc(g.upgrade_of) then 'free' else 'paid' end
                else 'pending' end;
  end if;
  if exists (select 1 from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
              where op.person_id = p.id and ((o.status = 'pending' and o.expires_at > now()) or o.status in ('recorded', 'needs_review'))) then
    return 'pending'; end if;
  return case when exists (select 1 from public.event_guests f where f.id = p.free_guest_id and f.source = 'free') then 'cancelled' else 'unpaid' end;
end $function$;

CREATE OR REPLACE FUNCTION public.event_web_person_view(p_person_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare p public.event_registration_people%rowtype; fg public.event_guests%rowtype; vg public.event_guests%rowtype;
  v_state text; v_open jsonb; v_reason text; v_days jsonb;
  v_ticket uuid;  -- 561
  v_pay boolean; v_entry text; v_kind text; v_place public.event_guests%rowtype;  -- 564
  v_own boolean; v_other boolean;  -- 565
begin
  select * into p from public.event_registration_people where id = p_person_id;
  if not found then return null; end if;
  select * into fg from public.event_guests where id = p.free_guest_id;
  select * into vg from public.event_guests where id = p.vip_guest_id;
  v_state := public.event_web_person_vip_state(p.id);
  v_open := public.event_web_open_state(p.event_id);
  -- 564: what their place stands on, what VIP is for them, and by which record they are on the list (their own; or, with
  -- paid entry, a ticket sold at the counter, or one they got by signing up again).
  v_pay := v_open ? 'entry_price_cents';
  v_entry := public.event_web_person_entry(p.id);
  v_kind := public.event_web_ticket_kind(p.id);
  select * into v_place from public.event_guests where id = public.event_web_place(p.id);
  -- 565 (the owner, 22 Dec 2026): a link answers for its own sign-up only. Whoever knows a guest's name and phone can sign up
  -- as them; so of another record of the same person (a ticket sold at the counter, another sign-up) it says that they are
  -- registered and nothing is sold here ('other_record'): not whether that one is Standard, VIP or free, nor its days.
  v_own := coalesce(v_place.id in (p.free_guest_id, p.vip_guest_id), false);
  v_other := v_place.id is not null and not v_own and p.match <> 'closed';
  -- The days they are coming: their VIP record's while it stands, else their
  -- free one's, else what they chose (a test registration has no record; a
  -- test person the dry run made VIP comes every day, as a live VIP record
  -- does: the review of round 7, 21 Oct 2026).
  v_days := coalesce(
    case when p.is_test and v_state = 'paid' then
      (select jsonb_agg(d.day order by d.day) from public.event_days d where d.event_id = p.event_id) end,
    (select jsonb_agg(gd.day order by gd.day) from public.event_guest_days gd
      where gd.guest_id = case when v_own then v_place.id
                               when v_pay or v_place.id is not null then null  -- 564; 565: what this sign-up chose
                               when vg.status = 'registered' then vg.id else fg.id end),
    (select jsonb_agg(d order by d) from unnest(p.days) d));
  v_reason := case
    when v_state = 'paid' then 'already_vip'
    when v_other then 'other_record'  -- 565
    when v_state = 'pending' or (v_pay and v_entry = 'pending')  -- 564: or for the entry fee
         or exists (select 1 from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                     where op.person_id = p.id and op.ticket = 'standard' and ((o.status = 'pending' and o.expires_at > now()) or o.status in ('recorded', 'needs_review'))) then 'payment_waiting'
    when case when v_pay then v_entry = 'cancelled' else p.match = 'closed'  -- 564: a refunded entry fee can be paid again
         or (fg.id is not null and fg.status = 'cancelled' and coalesce(fg.cancelled_reason, '') not like 'Upgraded to VIP%'
             and coalesce(vg.status, 'cancelled') <> 'registered') end then 'cancelled'
    when v_open->>'closed_reason' in ('website_off', 'event_deleted', 'ended') then 'closed'
    when not coalesce((v_open->>'vip_on_sale')::boolean, false) then 'vip_off_sale'
    when v_kind = 'upgrade' and not (v_open->>'entry_upgrade_on_sale')::boolean then 'vip_off_sale' end;  -- 564
  -- 561, 564: with paid entry, no full-price VIP is offered on top of a ticket: neither this sign-up's own (a Standard one
  -- that cannot be upgraded here), nor (565: 'other_record') one sold at the counter to somebody who signed up free here.
  if v_reason is null and v_kind = 'vip' then
    if v_own and v_place.source = 'ticket' then
      select case when r.standard_option_id = v_place.ticket_option_id then 'vip_off_sale' else 'already_vip' end into v_reason
        from public.event_paid_entry r where r.event_id = p.event_id;
    else
      v_ticket := public.event_ticket_held(p.event_id, p.full_name, p.phone_norm, p.customer_id);
      if v_ticket is not null then v_reason := 'other_record'; end if;
    end if;
  end if;
  return jsonb_build_object('person_id', p.id, 'upgrade_token', p.upgrade_token, 'first_name', p.first_name,
    'days', coalesce(v_days, '[]'::jsonb), 'vip', v_state, 'can_upgrade', v_reason is null, 'reason', v_reason,
    -- 564
    'entry', v_entry, 'can_pay_entry', v_pay and v_entry = 'unpaid' and (v_open->>'entry_on_sale')::boolean,
    'entry_price_cents', case when v_pay and v_entry in ('unpaid', 'pending') then v_open->'entry_price_cents' end,
    'vip_price_cents', case v_kind when 'upgrade' then v_open->'entry_upgrade_price_cents' else v_open->'vip_price_cents' end);
end $function$;

CREATE OR REPLACE FUNCTION public.event_vip_person_problems(p_order uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v jsonb := '[]'; r record; v_view jsonb; v_other text; v_inv_paid boolean;
  v_ticket uuid; v_standard boolean;  -- 561
  v_kind text; v_free boolean;  -- 564
begin
  for r in select op.position, op.ticket as buys, p.* from public.event_vip_order_people op
             join public.event_registration_people p on p.id = op.person_id
            where op.order_ref = p_order order by op.position loop
    v_view := public.event_web_person_view(r.id);
    -- A VIP invoice of theirs still stands: paid (already VIP), or reopened
    -- and waiting to be paid again (a second VIP is not sold over it).
    if r.buys <> 'standard' and v_view->>'vip' in ('paid', 'pending') then
      v_other := null;
      select o.order_id, i.status::text in ('paid', 'completed_foc') into v_other, v_inv_paid
        from public.event_vip_order_people op2
        join public.event_vip_orders o on o.id = op2.order_ref
        join public.invoices i on i.id = op2.invoice_id
       where op2.person_id = r.id and o.id <> p_order and o.status = 'invoiced' and op2.ticket <> 'standard'
         and i.deleted_at is null and i.status::text not in ('cancelled', 'refunded')
       order by i.status::text in ('paid', 'completed_foc') desc, o.created_at desc limit 1;
      if v_other is not null and v_inv_paid then
        v := v || jsonb_build_object('position', r.position, 'person_id', r.id, 'code', 'already_vip',
          'text', format('Person %s on this order is already VIP (%s)', r.position, v_other));
        continue;
      elsif v_other is not null then
        v := v || jsonb_build_object('position', r.position, 'person_id', r.id, 'code', 'payment_waiting',
          'text', format('Person %s on this order has a VIP invoice waiting to be paid (%s)', r.position, v_other));
        continue;
      end if;
    end if;
    select o.order_id, op2.ticket into v_other, v_kind from public.event_vip_order_people op2 join public.event_vip_orders o on o.id = op2.order_ref
     where op2.person_id = r.id and o.id <> p_order
       and ((o.status = 'pending' and o.expires_at > now()) or o.status in ('recorded', 'needs_review'))
     order by o.created_at desc limit 1;
    if v_other is not null then
      v := v || jsonb_build_object('position', r.position, 'person_id', r.id, 'code', 'payment_waiting',
        'text', format('Person %s on this order has another %s waiting (%s)', r.position,
                       case when 'standard' in (r.buys, v_kind) then 'payment' else 'VIP payment' end, v_other));  -- 564
    -- 449 (the owner, 22 Oct 2026): someone held for staff after signing up again once taken off
    -- the list buys no VIP until staff put them back (a checkout is refused, as anyone no longer
    -- registered; a payment that comes anyway waits for a Manager, with this reason)
    elsif r.signed_up_again_at is not null and r.signed_up_again_resolved_at is null and r.match <> 'closed' and not r.is_test
          and exists (select 1 from public.event_guests fg
                       where fg.id = r.free_guest_id and fg.status = 'cancelled'
                         and coalesce(fg.cancelled_reason, '') not like 'Upgraded to VIP%'
                         and r.signed_up_again_at >= coalesce(fg.cancelled_at, '-infinity'::timestamptz)) then
      v := v || jsonb_build_object('position', r.position, 'person_id', r.id, 'code', 'person_cancelled',
        'text', format('Person %s on this order signed up again after staff took them off the list: put them back on the list first (Guests, To match)', r.position));
    -- 450 (the owner, 22 Oct 2026: "Small follow-up after 449"): anyone staff
    -- took off the list (their free guest record cancelled, not "Upgraded to
    -- VIP...") buys no VIP while no VIP record of theirs stands, whether or not
    -- they signed up again (or their hold was closed): a checkout is refused, a
    -- payment or transfer that comes anyway waits for a Manager. Read from
    -- their records, not their VIP state: the order checked here is theirs too
    -- (a checkout's own pending order, a transfer's recorded one), so the
    -- view's reason reads payment_waiting while it runs.
    -- 565: nor anyone whose registration staff closed: one who never paid has no free guest record to read it from.
    elsif v_view->>'reason' = 'cancelled' or r.match = 'closed'
          or (not r.is_test
              and exists (select 1 from public.event_guests fg
                           where fg.id = r.free_guest_id and fg.status = 'cancelled' and fg.source = 'free'  -- 564: not a Standard ticket refunded
                             and coalesce(fg.cancelled_reason, '') not like 'Upgraded to VIP%')
              and not exists (select 1 from public.event_guests vg
                               where vg.id = r.vip_guest_id and vg.status = 'registered')) then
      v := v || jsonb_build_object('position', r.position, 'person_id', r.id, 'code', 'person_cancelled',
        'text', format('Person %s on this order is no longer registered (cancelled or closed)', r.position));
    -- 564: the entry fee (a Standard ticket): not for someone on the list already, by whichever record. (These texts reach
    -- the website: no names.)
    elsif r.buys = 'standard' then
      v_ticket := public.event_web_place(r.id);
      if v_ticket is not null or (r.is_test and v_view->>'entry' = 'paid') then
        v := v || jsonb_build_object('position', r.position, 'person_id', r.id, 'code', 'nothing_to_pay',
          'text', format('Person %s on this order is on the guest list already%s: refund the entry fee paid for them', r.position,
                         (select case when g.source = 'free' then ' (free)'
                                      when exists (select 1 from public.event_paid_entry q where q.standard_option_id = g.ticket_option_id) then ' (Standard ticket)'
                                      else ' (VIP)' end from public.event_guests g where g.id = v_ticket))); end if;
    -- 564: the rest of the VIP price: only while their Standard ticket is paid for and not upgraded yet.
    elsif r.buys = 'upgrade' then
      if (case when r.is_test then public.event_web_ticket_kind(r.id) <> 'upgrade' else public.event_upgrade_problem(r.free_guest_id) is not null end) then
        v_standard := exists (select 1 from public.event_guests g join public.event_paid_entry q on q.event_id = g.event_id
                               where g.id = public.event_web_place(r.id) and g.source = 'ticket' and g.ticket_option_id <> q.standard_option_id);
        v := v || jsonb_build_object('position', r.position, 'person_id', r.id, 'code', case when v_standard then 'already_vip' else 'vip_off_sale' end,
          'text', format(case when v_standard then 'Person %s on this order is already VIP'
                              else 'Person %s on this order has no paid Standard ticket to upgrade any more: refund this payment, or put their Standard ticket right and then create the invoice' end, r.position)); end if;
    else
      -- 561: with paid entry, someone who has a ticket sold at the counter pays no full-price VIP on top of it: a
      -- checkout is refused; a payment or transfer that comes anyway waits for a Manager.
      -- 564, 565: that is any record of theirs but their own free one, whether or not the website takes the entry fee now.
      v_ticket := public.event_ticket_held(r.event_id, r.full_name, r.phone_norm, r.customer_id);
      v_free := false;
      if v_ticket is null and exists (select 1 from public.event_paid_entry q where q.event_id = r.event_id) then
        select g.id, g.source = 'free' into v_ticket, v_free from public.event_guests g
         where g.id = public.event_web_place(r.id) and not (g.source = 'free' and g.id is not distinct from r.free_guest_id); end if;
      if v_ticket is not null then
        v_standard := exists (select 1 from public.event_guests t join public.event_paid_entry q on q.standard_option_id = t.ticket_option_id where t.id = v_ticket);
        v := v || jsonb_build_object('position', r.position, 'person_id', r.id,
          -- 565: for a record that is not this sign-up's own, one code whatever it is (the website gets the code; the text is
          -- for staff).
          'code', case when not coalesce(v_ticket in (r.free_guest_id, r.vip_guest_id), false) then 'nothing_to_pay'
                       when v_standard then 'vip_off_sale' else 'already_vip' end,
          'text', case when v_free
                       then format('Person %s on this order is on the guest list already, free, by another sign-up: cancel that one first, then create this order''s invoice', r.position)  -- 564
                       when v_standard
                       then format(case when public.event_standard_foc(v_ticket)
                                        then 'Person %s on this order has a free (FOC) Standard ticket: cancel that ticket first, then create this order''s invoice'
                                        else 'Person %s on this order has a Standard ticket already: refund this VIP payment and sell them the VIP upgrade instead' end, r.position)
                       else format('Person %s on this order is already VIP, by a ticket sold at the counter', r.position) end);
      end if;
    end if;
  end loop;
  return v;
end $function$;

CREATE OR REPLACE FUNCTION public.event_web_register(p_key_id uuid, p_body jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  k public.event_web_keys%rowtype; s public.event_web_settings%rowtype; e public.events%rowtype;
  r public.event_registrations%rowtype; p public.event_registration_people%rowtype; v_prev public.event_registration_people%rowtype;
  v_test boolean; v_reg jsonb := p_body->'registration'; v_people jsonb; v_regid text; v_pmd5 text; v_state jsonb;
  v_open date[]; v_problems jsonb := '[]'; x jsonb; i integer; j integer; v_n integer;
  v_norms text[] := '{}'; v_names text[] := '{}'; v_days date[]; v_phone text; v_code text; v_ca public.customer_affiliates%rowtype;
  v_ref_state text := 'none'; v_ref uuid; v_m jsonb; v_new jsonb; v_rows jsonb := '[]'; v_union date[]; v_answer jsonb;
  v_guest public.event_guests%rowtype; v_outcome text; v_mail_ok boolean; v_self boolean;
  v_held boolean := false; v_hold_open boolean; v_now_closed boolean := false;
  v_ticket uuid;  -- 561
  v_paid_entry boolean; v_pay boolean;  -- 564
begin
  select * into k from public.event_web_keys where id = p_key_id;
  select * into s from public.event_web_settings where event_id = k.event_id;
  select * into e from public.events where id = k.event_id;
  v_test := k.kind = 'test';
  v_people := v_reg->'people';
  v_regid := v_reg->>'registration_id';
  v_pmd5 := md5(v_people::text);
  if v_regid !~ '^REG-[0-9]{8}-[0-9A-F]{8}$' or jsonb_typeof(v_people) <> 'array'
     or jsonb_array_length(v_people) not between 1 and 10 then
    raise exception using errcode = '22023', message = 'event_web_register: malformed registration'; end if;
  v_state := public.event_web_open_state(e.id);
  if v_state->>'closed_reason' is not null then
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'closed', 'reason', v_state->>'closed_reason'); end if;

  -- 564: with paid entry; and while the website takes the entry fee.
  v_paid_entry := exists (select 1 from public.event_paid_entry q where q.event_id = e.id);
  v_pay := v_state ? 'entry_price_cents';

  v_n := jsonb_array_length(v_people);
  v_open := array(select (d->>'date')::date from jsonb_array_elements(v_state->'days') d where (d->>'open')::boolean);
  for x, i in select t.v, t.n::integer from jsonb_array_elements(v_people) with ordinality t(v, n) loop
    if (x->>'position')::integer is distinct from i then
      raise exception using errcode = '22023', message = 'event_web_register: positions are not 1..n in order'; end if;
    v_phone := public.normalize_customer_phone(x->>'phone');
    v_norms := v_norms || coalesce(v_phone, '');
    v_names := v_names || btrim(btrim(coalesce(x->>'first_name', '')) || ' ' || btrim(coalesce(x->>'last_name', '')));
    if v_phone is null then
      v_problems := v_problems || jsonb_build_object('position', i, 'field', 'phone', 'code', 'phone_not_accepted',
        'message', 'This phone number could not be read. Enter it with its country code, e.g. +65 9123 4567.');
    end if;
    v_days := array(select distinct (d #>> '{}')::date from jsonb_array_elements(x->'days') d order by 1);
    if cardinality(v_days) = 0 or not (v_days <@ v_open) then
      v_problems := v_problems || jsonb_build_object('position', i, 'field', 'days', 'code', 'day_closed',
        'message', 'A chosen day can no longer be chosen. Choose another day.');
    end if;
  end loop;
  for i in 1 .. v_n loop
    for j in i + 1 .. v_n loop
      if v_norms[i] <> '' and v_norms[i] = v_norms[j]
         and (public.normalize_customer_match_name(v_names[i]) = public.normalize_customer_match_name(v_names[j])
              or public.customer_names_match(v_names[i], v_names[j])) then
        v_problems := v_problems || jsonb_build_object('position', j, 'field', 'people', 'code', 'same_person_twice',
          'message', format('Person %s is the same as person %s (same phone and name).', j, i));
      end if;
    end loop;
  end loop;
  if jsonb_array_length(v_problems) > 0 then
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'invalid', 'problems', v_problems); end if;

  -- 162's lock on each phone (sorted, so two forms cannot deadlock), then the event's.
  for v_phone in select distinct u from unnest(v_norms) u order by 1 loop
    perform pg_advisory_xact_lock(hashtextextended('customer-identity:' || v_phone, 0));
  end loop;
  perform pg_advisory_xact_lock(hashtextextended('event-registration:' || e.id::text, 0));

  -- The same form again answers as it did; other people under its id are refused.
  select * into r from public.event_registrations where event_id = e.id and registration_id = v_regid;
  if found then
    if r.people_md5 = v_pmd5 and r.is_test = v_test and r.answer is not null then return r.answer; end if;
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'invalid', 'problems', jsonb_build_array(
      jsonb_build_object('position', null, 'field', 'registration_id', 'code', 'id_reused',
        'message', 'This form was already sent with other people. Open the form again to register them.')));
  end if;
  if exists (select 1 from public.event_registrations where registration_id = v_regid) then
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'invalid', 'problems', jsonb_build_array(
      jsonb_build_object('position', null, 'field', 'registration_id', 'code', 'id_reused',
        'message', 'This form was already sent. Open the form again to register.')));
  end if;
  -- 564: a place costs more than the form said (it was opened while signing up was free, say): nothing is kept, and the
  -- website shows the price first. (The form's own price, never asked of an older website: none is free.)
  if v_pay and coalesce((v_reg->>'entry_price_cents')::integer, 0) < (v_state->>'entry_price_cents')::integer then
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'price_changed', 'entry_price_cents', v_state->'entry_price_cents'); end if;

  -- The referral link, read once for the form (392's rules).
  v_code := nullif(upper(btrim(coalesce(v_reg->>'referral_code', ''))), '');
  if v_code is not null then
    select ca.* into v_ca from public.customer_affiliates ca
      join public.customers c on c.id = ca.customer_id and c.deleted_at is null
     where ca.referral_code = v_code and ca.deleted_at is null;
    if v_ca.id is null then v_ref_state := 'unknown_code';
    elsif v_ca.manually_suspended or v_ca.status <> 'active' then v_ref_state := 'link_off'; v_ref := v_ca.customer_id;
    else v_ref_state := 'valid'; v_ref := v_ca.customer_id; end if;
  end if;
  insert into public.event_registrations (event_id, registration_id, is_test, key_id, submitted_at, referral_code,
                                          referrer_customer_id, referral_state, people_count, people_md5)
  values (e.id, v_regid, v_test, k.id, nullif(v_reg->>'submitted_at', '')::timestamptz, v_code, v_ref, v_ref_state,
          v_n, v_pmd5)
  returning * into r;

  for x, i in select t.v, t.n::integer from jsonb_array_elements(v_people) with ordinality t(v, n) loop
    v_days := array(select distinct (d #>> '{}')::date from jsonb_array_elements(x->'days') d order by 1);
    -- Already registered for this event (this phone, the same words).
    select p2.* into v_prev from public.event_registration_people p2
     where p2.event_id = e.id and p2.is_test = v_test and p2.match <> 'closed' and p2.phone_norm = v_norms[i]
       and (public.normalize_customer_match_name(p2.full_name) = public.normalize_customer_match_name(v_names[i])
            or public.customer_names_match(p2.full_name, v_names[i]))
       -- 564: with paid entry, someone who signed up and never paid is not registered: they sign up as someone new; not
       -- someone whose money, or transfer, already waits for staff. 565 (the owner, 22 Dec 2026): nor someone staff took off
       -- the list, whether or not the website takes the fee: they wait for staff again (449, below), and pay nothing.
       and case when not v_paid_entry then true
                when not v_pay then public.event_web_person_entry(p2.id) <> 'unpaid'
                else public.event_web_person_entry(p2.id) in ('free', 'paid')
                     or exists (select 1 from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                                 where op.person_id = p2.id and (o.status in ('recorded', 'needs_review')
                                                                 or (o.status = 'test' and o.test_would in ('recorded', 'needs_review'))))
                     or exists (select 1 from public.event_guests fg  -- 565
                                 where fg.id = p2.free_guest_id and fg.source = 'free' and fg.status = 'cancelled'
                                   and coalesce(fg.cancelled_reason, '') not like 'Upgraded to VIP%') end
     -- 565: with paid entry they may have signed up more than once: first the sign-up they are on the list by (the days asked
     -- now are added to that one), last one that staff took off.
     order by case when not v_paid_entry or exists (select 1 from public.event_guests g
                                                     where g.id in (p2.free_guest_id, p2.vip_guest_id) and g.status = 'registered') then 0
                   when exists (select 1 from public.event_guests g where g.id = p2.free_guest_id and g.source = 'free') then 2 else 1 end,
              p2.created_at limit 1;
    -- 561: with paid entry, someone who has a ticket sold at the counter (Standard or VIP) is registered: the answer is
    -- the one any registered person gets below, so they get no second place and no link to pay the full VIP price. Staff
    -- see it, with the days chosen, on the event's page. Whoever's own website registration stands is answered as before.
    -- The lock: one after the other with a ticket being sold (trg_event_one_entry).
    if exists (select 1 from public.event_paid_entry q where q.event_id = e.id)
       and not exists (select 1 from public.event_guests g where g.id in (v_prev.free_guest_id, v_prev.vip_guest_id) and g.status = 'registered') then
      perform pg_advisory_xact_lock(hashtextextended('event-vip-limit:' || e.id::text, 0));
      v_ticket := public.event_ticket_held(e.id, v_names[i], v_norms[i], null);
      if v_ticket is null then
        v_m := public.event_web_match_customer(v_norms[i], v_names[i], nullif(lower(btrim(coalesce(x->>'email', ''))), ''));
        if v_m->>'kind' in ('exact', 'same_words') then
          v_ticket := public.event_ticket_held(e.id, v_names[i], v_norms[i], (v_m->>'customer_id')::uuid); end if;
      end if;
      if v_ticket is not null then
        if not v_test then
          perform public.write_audit_ex('event_guests', v_ticket, 'event_web_sign_up_has_ticket', null,
            jsonb_build_object('event_id', e.id, 'source', 'website', 'registration_id', v_regid, 'days', to_jsonb(v_days)), 'events',
            'Signed up on the website while holding a ticket: not registered again', null); end if;
        v_rows := v_rows || jsonb_build_object('position', i, 'person_id', null, 'upgrade_token', null, 'days', null,
          'already_registered', true, 'vip', null, 'entry', null);
        v_prev := null;
        continue;
      end if;
    end if;
    if v_prev.id is not null then
      -- 436: only the email they registered with (its inbox, as 433 compares
      -- them) reaches their record. Anyone else who knows a phone and a name
      -- is told "already registered" and gets nothing: no VIP link, no days,
      -- no names (the person's confirmation email has their link).
      -- 555 (L24; the owner, 4 Dec 2026): with that email too the answer is
      -- only "already registered" (below), the same row as under another email.
      v_mail_ok := v_prev.email is not null
        and public.customer_email_match_key(v_prev.email)
            = public.customer_email_match_key(nullif(lower(btrim(coalesce(x->>'email', ''))), ''));
      if not coalesce(v_mail_ok, false) then
        v_rows := v_rows || jsonb_build_object('position', i, 'person_id', null, 'upgrade_token', null, 'days', null,
          'already_registered', true, 'vip', null, 'entry', null);
        v_prev := null;
        continue;
      end if;
      -- Their days are added, nothing else; while their VIP record stands it
      -- covers every day. A guest staff took off the list stays off (staff
      -- put them back): the attempt is noted for staff.
      v_union := array(select distinct d from unnest(v_prev.days || v_days) d order by 1);
      if v_test or exists (select 1 from public.event_guests g where g.id = v_prev.vip_guest_id and g.status = 'registered') then
        update public.event_registration_people set days = v_union, updated_at = now() where id = v_prev.id;
      else
        select * into v_guest from public.event_guests where id = v_prev.free_guest_id for update;
        if v_guest.id is not null and v_guest.status = 'registered' then
          update public.event_registration_people set days = v_union, updated_at = now() where id = v_prev.id;
          insert into public.event_guest_days (guest_id, day) select v_guest.id, d from unnest(v_days) d
          on conflict (guest_id, day) do nothing;
        elsif v_guest.id is not null and coalesce(v_guest.cancelled_reason, '') not like 'Upgraded to VIP%'
              -- 565: also while the website takes the fee, unless they are on the list by another record of theirs
              and (not v_pay or (v_guest.source = 'free' and public.event_web_place(v_prev.id) is null)) then
          -- 449 (the owner, 22 Oct 2026: "Hold for staff to decide"): still off
          -- the list, and held for staff under To match ("Signed up again after
          -- being taken off the list"): they put them back (with the days asked
          -- now) or an Owner or Manager closes it. Signing up again while held
          -- updates the same hold (the days asked are added); one audit row per
          -- sign-up. The website is told no days (days: []): their place is to
          -- be confirmed, nothing is confirmed by email, no VIP is offered.
          -- Their record is read again and locked (as a Close locks it): if
          -- staff closed their registration while this sign-up waited, they
          -- sign up as someone new (below), as after a Close. The hold starts
          -- no earlier than the removal it answers (a removal that committed
          -- while this sign-up waited is later than its now()), so it is
          -- always seen as open.
          select * into v_prev from public.event_registration_people where id = v_prev.id for update;
          if v_prev.match = 'closed' then
            v_now_closed := true;
          else
            v_hold_open := v_prev.signed_up_again_at is not null and v_prev.signed_up_again_resolved_at is null
                           and v_prev.signed_up_again_at >= coalesce(v_guest.cancelled_at, '-infinity'::timestamptz);
            update public.event_registration_people
               set signed_up_again_at = case when v_hold_open then signed_up_again_at else greatest(now(), v_guest.cancelled_at) end,
                   signed_up_again_days = case when v_hold_open
                                               then array(select distinct d from unnest(signed_up_again_days || v_days) d order by 1)
                                               else v_days end,
                   signed_up_again_resolved_at = null, updated_at = now()
             where id = v_prev.id;
            perform public.write_audit_ex('event_guests', v_guest.id, 'event_guest_register_again_refused',
              jsonb_build_object('status', v_guest.status, 'cancelled_reason', v_guest.cancelled_reason),
              jsonb_build_object('event_id', e.id, 'source', 'website', 'registration_id', v_regid, 'days', to_jsonb(v_days),
                                 'person_id', v_prev.id, 'hold', case when v_hold_open then 'updated' else 'opened' end), 'events',
              'Signed up again on the website after staff took them off the list: held for staff (To match: put them back on the list, or close it)', null);
            v_held := true;
          end if;
        elsif v_pay then  -- 564: their payment waits for staff: the days asked are on the ticket it will be made
          update public.event_registration_people set days = v_union, updated_at = now() where id = v_prev.id;
        end if;
        v_guest := null;
      end if;
      -- 449: closed while this sign-up waited (above): not them any more; a new sign-up, below.
      if not v_now_closed then
        -- 555 (L24; the owner, 4 Dec 2026): a repeated registration gets back
        -- nothing of the person, whatever key: no VIP link (upgrade_token), no
        -- person_id, no days, no VIP state; exactly the row for another email.
        -- Their days are added and 449's hold opens as above. Their own link
        -- is emailed to the email they registered with, from the website's
        -- "Already registered? Get your VIP link" (554).
        v_rows := v_rows || jsonb_build_object('position', i, 'person_id', null, 'upgrade_token', null, 'days', null,
          'already_registered', true, 'vip', null, 'entry', null);
        v_prev := null; v_held := false;
        continue;
      end if;
      v_prev := null; v_now_closed := false;
    end if;

    insert into public.event_registration_people (registration_ref, event_id, position, is_test, first_name, last_name,
        full_name, phone, phone_norm, email, days, vip_requested, match, upgrade_token)
    values (r.id, e.id, i, v_test, btrim(x->>'first_name'), nullif(btrim(coalesce(x->>'last_name', '')), ''), v_names[i],
            btrim(x->>'phone'), v_norms[i], nullif(lower(btrim(coalesce(x->>'email', ''))), ''), v_days,
            coalesce((x->>'vip')::boolean, false), case when v_test then 'test' else 'held' end, public.event_web_new_token())
    returning * into p;
    v_m := public.event_web_match_customer(p.phone_norm, p.full_name, p.email);
    -- 469 (the Owner, 24 Oct 2026): found by the phone and the email (the
    -- name picked no one, or several), but that customer is already on this
    -- event's list in any way: a guest of theirs on this event, whatever its
    -- source or state (a website sign-up's, one staff added, a ticket guest
    -- from an invoice, one staff took off the list), or a sign-up of theirs
    -- for it (whatever its state; an earlier person in this form too): held
    -- for staff, never linked into a second guest row. Under another name:
    -- 'phone_and_email_in_use', that customer the candidate; under a name
    -- several customers on the phone have: 'several_name_matches', those the
    -- candidates (that sign-up's hold before 469). A sign-up does not put
    -- back someone staff took off (449), and two people in one form are two
    -- people. A sign-up whose name picks one customer keeps 449's rules. A
    -- test key sees this event's guests as a live key does (its own earlier
    -- test sign-ups have no customer: not those).
    -- 564: while the website takes the entry fee, only who is on the list now, or (565) was taken off it by staff, and not an
    -- earlier sign-up of their own (this phone, the same words) that was never paid.
    if v_m->>'kind' = 'phone_and_email' and (
         exists (select 1 from public.event_guests g
                  where g.event_id = e.id and g.customer_id = (v_m->>'customer_id')::uuid
                    and (not v_pay or g.status = 'registered'
                         or (g.source = 'free' and coalesce(g.cancelled_reason, '') not like 'Upgraded to VIP%')))  -- 565
         or exists (select 1 from public.event_registration_people p3
                     where p3.event_id = e.id and p3.is_test = v_test and p3.id <> p.id
                       and p3.customer_id = (v_m->>'customer_id')::uuid
                       and not (v_pay and p3.phone_norm = p.phone_norm
                                and (public.normalize_customer_match_name(p3.full_name) = public.normalize_customer_match_name(p.full_name)
                                     or public.customer_names_match(p3.full_name, p.full_name))))) then
      v_m := case when v_m ? 'name_matches'
                  then jsonb_build_object('kind', 'held', 'hold_reason', 'several_name_matches', 'candidates', v_m->'name_matches')
                  else jsonb_build_object('kind', 'held', 'hold_reason', 'phone_and_email_in_use',
                                          'candidates', jsonb_build_array(v_m->'customer_id')) end;
    end if;
    -- 436 (the owner, 21 Oct 2026): the affiliate's name (the same words) on
    -- a phone and email no customer has is held for staff, her record the
    -- one to link: linked, she is herself (not referred; her own referrer
    -- earns on her VIP as usual); made a new customer, someone else with her
    -- name, not referred through this link. Her link switched off too (the
    -- review of 21 Oct 2026): nobody is referred through it either way.
    if v_m->>'kind' = 'new' and r.referral_state in ('valid', 'link_off')
       and public.event_web_check_self_referral(p.id, null) then
      v_m := jsonb_build_object('kind', 'held', 'hold_reason', 'affiliate_name',
                                'candidates', jsonb_build_array(r.referrer_customer_id));
    end if;
    if v_test then
      -- 436: a test key changes nothing: what a live key would have done is kept
      -- (her own record matched through her switched-off link: self, as
      -- event_web_apply_referral says).
      v_self := (r.referral_state = 'valid'
                 or (r.referral_state = 'link_off' and v_m->>'kind' in ('exact', 'same_words', 'phone_and_email')
                     and (v_m->>'customer_id')::uuid = r.referrer_customer_id))
                and public.event_web_check_self_referral(p.id, case when v_m->>'kind' in ('exact', 'same_words', 'phone_and_email')
                                                                    then (v_m->>'customer_id')::uuid end);
      update public.event_registration_people
         set test_outcome = jsonb_build_object(
               'match', case when v_m->>'kind' = 'new' then 'new_customer' else v_m->>'kind' end,
               'hold_reason', v_m->'hold_reason',
               'referral', case when r.referral_state = 'none' then null
                                when v_self then 'self'
                                when r.referral_state <> 'valid' then r.referral_state
                                when v_m->>'kind' = 'held' then 'held'
                                when v_m->>'kind' = 'new' then 'created'
                                else 'already_customer' end)
       where id = p.id;
    else
      -- 469: found by the phone and the email ('phone_and_email'): linked as
      -- a name match is (the referral rules alike).
      if v_m->>'kind' in ('exact', 'same_words', 'phone_and_email') then
        perform public.event_web_fill_customer((v_m->>'customer_id')::uuid, p.id);
        v_outcome := public.event_web_apply_referral(p.id, (v_m->>'customer_id')::uuid);
        update public.event_registration_people
           set customer_id = (v_m->>'customer_id')::uuid, match = v_m->>'kind', referral_outcome = v_outcome
         where id = p.id;
      elsif v_m->>'kind' = 'held' then
        -- Her name is not referred, whether staff attach her to her record or
        -- make a customer of them (someone else with her name; attached to
        -- another existing customer, they are that customer: already_customer);
        -- anyone else's referral waits for them (made a customer on her own
        -- phone or email inbox, or on another customer's phone: until an
        -- Owner or Manager checks them).
        v_self := r.referral_state = 'valid' and public.event_web_check_self_referral(p.id, null);
        update public.event_registration_people
           set match = 'held', hold_reason = v_m->>'hold_reason',
               candidate_customer_ids = array(select (c #>> '{}')::uuid from jsonb_array_elements(v_m->'candidates') c),
               referral_outcome = case when v_self then 'self'
                                       when r.referral_state = 'valid' then 'held'
                                       when r.referral_state <> 'none' then r.referral_state end
         where id = p.id;
      else
        v_new := public.event_web_new_customer(p.id);
        update public.event_registration_people
           set customer_id = (v_new->>'customer_id')::uuid, match = 'new_customer',
               referral_outcome = v_new->>'referral_outcome'
         where id = p.id;
      end if;
      -- 564: while the website takes the entry fee, they are on the list once it, or VIP, is paid (event_vip_make_invoices).
      if not v_pay then perform public.event_web_add_free_guest(p.id); end if;
    end if;
    v_rows := v_rows || jsonb_build_object('position', i, 'person_id', p.id, 'upgrade_token', p.upgrade_token,
      'days', to_jsonb(v_days), 'already_registered', false, 'vip', 'none', 'entry', case when v_pay then 'unpaid' else 'free' end);
  end loop;

  -- The answer never says who was matched, made, held or referred.
  v_answer := jsonb_build_object('ok', true, 'test', v_test, 'status', 'registered', 'registration_id', v_regid,
                                 'people', v_rows);
  update public.event_registrations set answer = v_answer where id = r.id;
  return v_answer;
end $function$;

CREATE OR REPLACE FUNCTION public.event_web_vip_checkout(p_key_id uuid, p_body jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  k public.event_web_keys%rowtype; e public.events%rowtype; o public.event_vip_orders%rowtype;
  v_test boolean; v jsonb := p_body->'order'; v_order_id text; v_tokens text[]; v_state jsonb; v_ids uuid[];
  v_missing integer; v_unit integer; v_problems jsonb; t text; p public.event_registration_people%rowtype; i integer := 0;
  v_people jsonb := '[]';
  -- 564
  v_entry text[]; v_all text[]; v_pay boolean; v_held uuid[] := '{}'; v_again boolean := false; v_kind text; v_cents integer;
  v_total integer := 0; v_vips integer := 0; v_refused jsonb;
begin
  select * into k from public.event_web_keys where id = p_key_id;
  select * into e from public.events where id = k.event_id;
  v_test := k.kind = 'test';
  v_order_id := v->>'order_id';
  v_tokens := array(select x #>> '{}' from jsonb_array_elements(v->'upgrade_tokens') x);
  -- 564: upgrade_tokens buy VIP; entry_tokens, after them, pay the entry fee alone (a Standard ticket). While the website
  -- takes the fee, these people's checkouts still open are held with this one: it replaces them (below).
  v_entry := array(select x #>> '{}' from jsonb_array_elements(coalesce(nullif(v->'entry_tokens', 'null'::jsonb), '[]'::jsonb)) x);
  v_all := v_tokens || v_entry;
  v_pay := public.event_web_takes_entry(e.id);
  if v_pay then v_held := public.event_web_hold_checkouts(v_all, v_order_id);
  else perform pg_advisory_xact_lock(hashtextextended('event-vip-order:' || v_order_id, 0)); end if;
  select * into o from public.event_vip_orders where order_id = v_order_id;
  if found then
    if o.event_id = e.id and o.is_test = v_test and o.provider = 'hitpay'
       and array(select x from unnest(v_tokens) x union all select x || ' entry' from unnest(v_entry) x order by 1)  -- 564: and what each buys
           = array(select p2.upgrade_token || case when op.ticket = 'standard' then ' entry' else '' end
                     from public.event_vip_order_people op join public.event_registration_people p2 on p2.id = op.person_id
                    where op.order_ref = o.id order by 1) then
      -- 564: while the website takes the entry fee, one that is not open any more is not answered as if it were: money for
      -- it waits for staff; it was paid, and what it bought stands; or, never paid, it ran out or another took its place,
      -- and it is asked again below, at today's prices. Any other (staff closed it, or its invoice was refunded): the
      -- website starts a new order, which is asked on its own. (565: the ones it replaced carry a mark staff cannot write.)
      if v_pay and not (o.status = 'pending' and o.expires_at > now()) then
        if (o.status = 'pending' or (o.status = 'dismissed' and o.status_before_dismiss = 'pending' and o.reason_before_dismiss = 'replaced'))
           and o.hitpay_payment_id is null and o.hitpay_payment_request_id is null and o.paid_at is null and o.amount_paid_cents is null then
          v_again := true;
        else
          v_kind := case
              when o.status in ('recorded', 'needs_review') or (o.status = 'test' and o.test_would in ('recorded', 'needs_review')) then 'payment_waiting'
              when (o.status = 'invoiced' or (o.status = 'test' and o.test_would = 'invoiced'))
                   and not exists (select 1 from public.event_vip_order_people op where op.order_ref = o.id
                                      and case when op.ticket = 'standard' then public.event_web_person_entry(op.person_id) not in ('free', 'paid')
                                               else public.event_web_person_vip_state(op.person_id) <> 'paid' end)
                then case when cardinality(v_tokens) > 0 then 'already_vip' else 'nothing_to_pay' end
              else 'id_reused' end;
          return jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'reason', v_kind,
            'person_ids', case when v_kind = 'id_reused' then '[]'::jsonb
                               else (select jsonb_agg(op.person_id order by op.position) from public.event_vip_order_people op where op.order_ref = o.id) end);
        end if;
      end if;
      if not v_again then  -- 564
      -- 560: a checkout that ran out holds its VIP places no longer. With a VIP limit it is opened again only
      -- while there is room for its people, and then holds their places again.
      if o.status = 'pending' and o.expires_at <= now()
         and exists (select 1 from public.event_vip_limits l where l.event_id = e.id) then
        if public.event_vip_no_room(e.id, o.quantity) then
          return jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'reason', 'vip_off_sale', 'person_ids', '[]'::jsonb); end if;
        update public.event_vip_orders set expires_at = now() + interval '70 minutes', updated_at = now() where id = o.id returning * into o;
      end if;
      return jsonb_build_object('ok', true, 'test', v_test, 'status', 'ok', 'order_id', o.order_id,
        'unit_price_cents', o.unit_amount_cents, 'total_cents', o.amount_total_cents, 'currency', 'SGD',
        'expires_at', o.expires_at,
        'people', (select jsonb_agg(jsonb_build_object('person_id', p2.id, 'first_name', p2.first_name,
                                                       'ticket', op.ticket, 'price_cents', coalesce(op.amount_cents, o.unit_amount_cents)) order by op.position)  -- 564
                     from public.event_vip_order_people op join public.event_registration_people p2 on p2.id = op.person_id
                    where op.order_ref = o.id));
      end if;
    else
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'reason', 'id_reused', 'person_ids', '[]'::jsonb);
    end if;
  end if;
  if coalesce((v->>'livemode')::boolean, false) = v_test then
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'reason', 'livemode_mismatch', 'person_ids', '[]'::jsonb); end if;
  v_state := public.event_web_open_state(e.id);
  if v_state->>'closed_reason' in ('website_off', 'event_deleted', 'ended') then
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'reason', 'closed', 'person_ids', '[]'::jsonb); end if;
  -- 564: each only for those who buy it.
  if cardinality(v_tokens) > 0 and not (v_state->>'vip_on_sale')::boolean then
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'reason', 'vip_off_sale', 'person_ids', '[]'::jsonb); end if;
  if cardinality(v_entry) > 0 and not coalesce((v_state->>'entry_on_sale')::boolean, false) then
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'reason', 'entry_off_sale', 'person_ids', '[]'::jsonb); end if;
  -- The people, held while this runs, so two checkouts cannot both take them.
  select array_agg(p2.id order by p2.id) into v_ids from public.event_registration_people p2
   where p2.upgrade_token = any (v_all) and p2.event_id = e.id and p2.is_test = v_test;
  v_missing := cardinality(v_all) - coalesce(cardinality(v_ids), 0);
  if v_missing > 0 then
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'reason', 'person_not_found', 'person_ids', '[]'::jsonb); end if;
  perform 1 from public.event_registration_people where id = any (v_ids) order by id for update;
  v_unit := (v_state->>'vip_price_cents')::integer;
  begin  -- 564: all of it, or (refused, below) nothing: a checkout it was to replace is open again, too
  if v_pay then perform public.event_web_replace_checkouts(v_held, v_ids, v_order_id); end if;
  if v_again then
    delete from public.event_vip_order_people where order_ref = o.id;
    update public.event_vip_orders
       set status = 'pending', status_before_dismiss = null, reason_before_dismiss = null, review_reason = null, updated_at = now(), updated_by = null,
           unit_amount_cents = v_unit, payer_name = btrim(v->'payer'->>'name'), payer_email = lower(btrim(v->'payer'->>'email')),
           payer_phone = nullif(btrim(coalesce(v->'payer'->>'phone', '')), ''), checkout_opened_at = (v->>'checkout_opened_at')::timestamptz,
           expires_at = greatest((v->>'checkout_opened_at')::timestamptz, now()) + interval '70 minutes', key_id = k.id, body_md5 = md5(v::text)
     where id = o.id returning * into o;
  else
  insert into public.event_vip_orders (event_id, order_id, provider, status, is_test, livemode, key_id, unit_amount_cents,
      quantity, amount_total_cents, payer_name, payer_email, payer_phone, checkout_opened_at, expires_at, body_md5)
  values (e.id, v_order_id, 'hitpay', 'pending', v_test, (v->>'livemode')::boolean, k.id, v_unit, cardinality(v_all),
          v_unit * cardinality(v_all), btrim(v->'payer'->>'name'), lower(btrim(v->'payer'->>'email')),
          nullif(btrim(coalesce(v->'payer'->>'phone', '')), ''), (v->>'checkout_opened_at')::timestamptz,
          (v->>'checkout_opened_at')::timestamptz + interval '70 minutes', md5(v::text))
  returning * into o;
  end if;
  foreach t in array v_all loop
    i := i + 1;
    select * into p from public.event_registration_people where upgrade_token = t;
    -- 564: what this buys them, and for how much: the entry fee; VIP at its full price; or the rest of it for someone
    -- whose Standard ticket was paid for here.
    v_kind := case when i > cardinality(v_tokens) then 'standard' else public.event_web_ticket_kind(p.id) end;
    v_cents := case v_kind when 'standard' then (v_state->>'entry_price_cents')::integer
                           when 'upgrade' then (v_state->>'entry_upgrade_price_cents')::integer else v_unit end;
    if v_kind = 'upgrade' and not (v_state->>'entry_upgrade_on_sale')::boolean then
      v_refused := jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'reason', 'vip_off_sale', 'person_ids', jsonb_build_array(p.id));
      raise exception using errcode = 'EV564', message = 'refused'; end if;
    v_total := v_total + v_cents;
    if v_kind <> 'standard' then v_vips := v_vips + 1; end if;
    insert into public.event_vip_order_people (order_ref, person_id, position, ticket, amount_cents) values (o.id, p.id, i, v_kind, v_cents);
    v_people := v_people || jsonb_build_object('person_id', p.id, 'first_name', p.first_name, 'ticket', v_kind, 'price_cents', v_cents);
  end loop;
  update public.event_vip_orders set amount_total_cents = v_total where id = o.id returning * into o;
  v_problems := public.event_vip_person_problems(o.id);
  if jsonb_array_length(v_problems) > 0 then
    -- Nothing is kept: the website shows why.
    v_refused := jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'reason', v_problems->0->>'code',
      'person_ids', (select jsonb_agg(distinct x->'person_id') from jsonb_array_elements(v_problems) x
                      where x->>'code' = v_problems->0->>'code'));
    raise exception using errcode = 'EV564', message = 'refused';
  end if;
  -- 560: with a VIP limit, only while there is a place for everyone on it (this order's own are counted; a test
  -- order's are added, as a live one's would be). They are held until it is paid or runs out. A checkout that had
  -- run out before it got here is asked the same, and if there is a place holds it from now.
  if o.expires_at <= now() and exists (select 1 from public.event_vip_limits l where l.event_id = e.id) then
    update public.event_vip_orders set expires_at = now() + interval '70 minutes' where id = o.id returning * into o; end if;
  if v_vips > 0 and public.event_vip_no_room(e.id, case when v_test then v_vips else 0 end) then  -- 564: the VIP ones on it
    v_refused := jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'reason', 'vip_off_sale', 'person_ids', '[]'::jsonb);
    raise exception using errcode = 'EV564', message = 'refused'; end if;
  exception when sqlstate 'EV564' then return v_refused; end;  -- 564
  return jsonb_build_object('ok', true, 'test', v_test, 'status', 'ok', 'order_id', o.order_id,
    'unit_price_cents', v_unit, 'total_cents', o.amount_total_cents, 'currency', 'SGD', 'expires_at', o.expires_at,
    'people', v_people);
end $function$;

CREATE OR REPLACE FUNCTION public.event_web_replace_checkouts(p_held uuid[], p_people uuid[], p_by text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare c record; v_reason text := 'Checkout closed: replaced by ' || p_by;
begin
  -- 564: of the checkouts held (event_web_hold_checkouts), each one not paid whose people are all on the new order is
  -- closed, as staff close one (444): money that comes for it after all waits for a Manager. One with somebody else on it
  -- stays, and its people have a payment waiting.
  -- 565: 'replaced' (a checkout not paid has no earlier reason to keep there) is the website's own mark: only one with it is
  -- opened again when it is asked again (event_web_vip_checkout), never one an Owner or Manager closed, whatever they wrote.
  for c in
    update public.event_vip_orders o
       set status_before_dismiss = o.status, reason_before_dismiss = 'replaced', status = 'dismissed', review_reason = v_reason,
           updated_at = now(), updated_by = auth.uid()
     where o.id = any (p_held) and o.status = 'pending' and o.provider = 'hitpay' and o.hitpay_payment_id is null
       and o.hitpay_payment_request_id is null and o.paid_at is null and o.amount_paid_cents is null
       and not exists (select 1 from public.event_vip_order_people op where op.order_ref = o.id and not (op.person_id = any (p_people)))
    returning o.id, o.order_id, o.event_id, o.expires_at, o.quantity
  loop
    perform public.write_audit_ex('event_vip_orders', c.id, 'event_vip_checkout_closed',
      jsonb_build_object('status', 'pending', 'expires_at', c.expires_at),
      jsonb_build_object('order_id', c.order_id, 'status', 'dismissed', 'review_reason', v_reason, 'people', c.quantity, 'open', true),
      'events', 'Replaced by ' || p_by, (select s.store_id from public.event_web_settings s where s.event_id = c.event_id));
  end loop;
end $function$;

do $check$
declare
  c_after constant text[] := array[
    'event_web_person_entry(uuid)',                 '4a8e2410dac26e076e63f72fa85ec9c4',
    'event_web_person_view(uuid)',                  'b5aa5d9c7b61d70e847a4fe43b385d15',
    'event_vip_person_problems(uuid)',              '8c2e50689526bbde67076e3a3a9bd3cd',
    'event_web_register(uuid,jsonb)',               '5456bf0f24fe338cc03eb6f271de1910',
    'event_web_vip_checkout(uuid,jsonb)',           '79b4702794aa9c1fbedf6d55b47f4fae',
    'event_web_replace_checkouts(uuid[],uuid[],text)','849f239b7ecbef64235235e210e74e1b'];
begin
  for i in 1 .. cardinality(c_after) by 2 loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_after[i]))) is distinct from c_after[i + 1] then
      raise exception '565: public.% is not the tested one', c_after[i]; end if;
    -- The server's own: the website's messages reach them through the service role; no visitor, customer or staff login may call them.
    if has_function_privilege('anon', 'public.' || c_after[i], 'execute')
       or has_function_privilege('authenticated', 'public.' || c_after[i], 'execute')
       or not has_function_privilege('service_role', 'public.' || c_after[i], 'execute') then
      raise exception '565: the rights on public.% are not the tested ones', c_after[i]; end if;
  end loop;
end $check$;
