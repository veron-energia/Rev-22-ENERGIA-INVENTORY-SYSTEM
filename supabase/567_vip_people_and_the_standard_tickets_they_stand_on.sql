-- 567_vip_people_and_the_standard_tickets_they_stand_on.sql
--
-- AN EVENT WITH PAID ENTRY: VIP PEOPLE AND THE STANDARD TICKETS THEY STAND ON (the audit's four notes on 561, 22 Dec 2026, and
-- two found while testing them)
--
--   Someone with a Standard ticket who becomes VIP is one guest with two tickets: the VIP one stands on the Standard one, which
--   is put aside and comes back if the VIP one ends (561). Nobody paid twice before this file either. What changes:
--
--   1. WHO CHANGES THE NAME. On an S$84 upgrade another name, phone or customer is for staff with access to the event only. On
--      the full VIP ticket of someone who came in free (FOC) any staff who could correct that invoice could do it, and so give
--      that person's place to somebody else. It is the same rule now. Everything else on such an invoice they correct as before.
--   2. A CANCELLED OR REFUNDED VIP INVOICE, CORRECTED. Its people were put on the list and taken off again within the
--      correction: staff without access to the event were refused, the free ticket was put aside, brought back and renamed, and
--      the log had two moves that never were. They simply stay off the list now, as those of an upgrade's invoice do.
--   3. THE WORDS. An upgrade that was cancelled and whose S$10 ticket is off its invoice since: whoever put them back on it, or
--      only corrected that invoice, was told that they "came in free (FOC)". The first is told now that their Standard ticket is
--      cancelled or refunded; the second is not refused.
--   4. THE SAME MOMENT. Two people with Standard tickets on one invoice are made VIP (or their VIP is cancelled, or taken off)
--      on another, while the first is cancelled or corrected, or its FOC taken off: each side could wait for the other, and one
--      was ended with "deadlock detected". Both hold everyone with a Standard ticket on that invoice first now, in one order,
--      and are answered one after the other.
--   5. ANOTHER EVENT'S TICKET. A cancelled VIP invoice of someone who came in free, its ticket changed to another event's, and
--      reopened: they went off this event's list, as if they were VIP here still. That ticket is on its own now, and their free
--      entry here stays.
--   6. ON THE LIST TWICE. In every event with a website: staff take someone who signed up free off the list, and a Manager makes
--      their VIP invoice all the same (or a cancelled one is reopened). Their free entry could then be put back beside the VIP
--      one, and they counted as two (since 436). It is refused now, as it is for a free entry that became VIP: "... is a VIP
--      guest: their VIP record is on the list".
--
--   As before: prices, the VIP limit, who can sell or cancel what, the website, check-in, and, but for 6, events without paid entry.
--
-- CHANGED (the lines marked 567): event_sync_ticket_line, event_sync_entry_line, event_vip_from_foc,
--   event_ticket_guests_follow_line, trg_event_ticket_line_removed, trg_event_entry_line, trg_event_upgrade_follow,
--   trg_event_vip_parked_guest.
-- NEW: event_hold_standard_tickets. No table, event, guest, order, invoice, payment or message changes. No page changes.
--
-- GO-LIVE: in ONE transaction (it refuses otherwise), at any time: it waits for no table. It refuses, changing nothing, if it is
--   in already, or if a function it changes or relies on is not production's with 566 in.
-- UNDO: scripts/events/undo-567.sql, at any time.
-- TESTS: scripts/events/tests/standard-notes-567.sql, standard-notes-race-567.sh (the same moment) and
--   standard-notes-go-live-567.sh (put in and taken out).
set local lock_timeout = '240ms';
do $guard$
declare
  c_known constant text[] := array[  -- changed here, then relied on
    'event_sync_ticket_line(uuid,jsonb)',           '5f170ec20b653b535cda19b97191359d',
    'event_sync_entry_line(uuid,jsonb)',            '5935b495d8b9862dea90d25c8757b627',
    'event_vip_from_foc(uuid)',                     '20e107d54adf94dca61971839a293d1e',
    'event_ticket_guests_follow_line(uuid)',        '6f60e68281de6177c3ab09e4b5402d3e',
    'trg_event_ticket_line_removed()',              '459e296267ccf7c45f9d7e1a7b833223',
    'trg_event_upgrade_follow()',                   '891fdb17d61e2ffce44aa7939fb113f8',
    'trg_event_entry_line()',                       '0fd1c8cd1d16933231f549f8286025b3',
    'trg_event_vip_parked_guest()',                 'de73771eeceeddefebecf0131da967b1',
    'event_ticket_line_refunded(uuid)',             '54b46df4e88a25df54a9ce2d9d502ea7',
    'invoice_discounted_line_value(uuid)',          '8e5617c9262781652e6c63a255766d16',
    'event_ticket_people_given(jsonb,text,integer)','bb144f4132669808929bc5eedd90d7de',
    'event_standard_foc(uuid)',                     'ea6a15bbd723dd90d8e6e45dc45ceb87',
    'event_upgrade_problem(uuid,uuid)',             'e3f2eee4b19a10643dff9f49823978f5',
    'event_same_person(text,text[],uuid,text,text[],uuid)','45d4f04e0f18f8e2b62ee962ca51c496',
    'event_guest_phones(text,uuid)',                'a057cf092151fa0eef2c9459f63e5d09',
    'event_can_run(uuid)',                          '24917177a9629a622554f7dac03365dc',
    'event_invoice_label(uuid)',                    '586a41748a138faa234c8a8ebaf0b311',
    'event_entry_line_holds(uuid,numeric)',         '5e9ae61e6eae8c39d8f79cc8b40a345e',
    'event_entry_line_people(uuid)',                '8cb7ffda70b52d31cc36cf9b6f2c65de',
    'event_set_entry_days(uuid,jsonb)',             'a61c188837c7bd85cdead4bbd6661529',
    'event_sync_ticket_names(uuid,jsonb)',          'a13b5f4c6a270faac0ec468a65eed95a',
    'invoice_event_guests(uuid)',                   '025b1106faf034b9673756ad4119d4a2',
    'trg_event_one_entry()',                        '987e1921d850d3d1c97c0a0ecf8d9373',
    'trg_event_guests_follow_invoice()',            '1794ab20537fea63ea772bc671bbaa11',
    'trg_event_guests_follow_refund()',             'fcde38db98b3757adcec5f0fdaac9fbe',
    'trg_event_vip_guest_follow()',                 '548cb9a29e767e3c41155db4bc53b145',
    'trg_event_vip_limit()',                        'c06fceed383bb7bc1f0168ac0c8c66e0',
    'event_vip_held(uuid,uuid)',                    'bf9e9b9ee9bbe0492d7879b07c09ff4c',
    'event_vip_make_invoices(uuid,boolean)',        '54d37504bcbb92152faab1c2a66483d8',
    'web_order_rename_people(uuid)',                'd5a9f8d3906a9b9e9fe7260540249583',
    'apply_line_foc(uuid,integer,uuid,text)',       '866348032d6938d40b92fe3b4b9c0c7c',
    'remove_line_foc(uuid,text)',                   'b8fc1588a346bfb6a03655d2ceff8857',
    'correct_invoice(uuid,jsonb,jsonb,text,uuid)',  '8de40251441091ec08e72499c49adc50',
    'write_audit_ex(text,uuid,text,jsonb,jsonb,text,text,uuid,text,text)','6f3e0aa6b4b117c160d8c4e488bb29ed'];
begin
  if current_setting('lock_timeout') <> '240ms' then
    raise exception '567: run it in one transaction (begin; this file; commit;). Nothing was changed.'; end if;
  if to_regprocedure('public.event_hold_standard_tickets(uuid,uuid[])') is not null then raise exception '567: it is in already. Nothing was changed.'; end if;
  if to_regprocedure('public.event_vip_held(uuid,uuid)') is null then raise exception '567: 566 is not in. Nothing was changed.'; end if;
  for i in 1 .. cardinality(c_known) by 2 loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_known[i]))) is distinct from c_known[i + 1] then
      raise exception '567: public.% is not the one this was tested with. Nothing was changed.', c_known[i]; end if;
  end loop;
end $guard$;

CREATE FUNCTION public.event_hold_standard_tickets(p_item_id uuid, p_more uuid[] DEFAULT NULL::uuid[])
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  -- 567: first of all, whenever people on a ticket line change: everyone with a Standard ticket on the same invoice as the
  -- line's own people, or as the Standard tickets its VIP people stand on, is held, at once and by guest id. (p_more: Standard
  -- guest records about to be stood on.) So a Standard ticket and the VIP ones on it are changed one after the other. Held one
  -- by one, in the order of each line, one side could wait for somebody the other had, and the other for somebody it had, and
  -- PostgreSQL ended one of the two ("deadlock detected"). Nobody is held for other tickets.
  perform 1 from public.event_guests g
    where g.invoice_id in (select s.invoice_id from public.event_guests s
                            where s.id in (select coalesce(v.upgrade_of, v.id) from public.event_guests v where v.invoice_item_id = p_item_id
                                           union select m from unnest(p_more) m))
      and exists (select 1 from public.event_paid_entry r where r.standard_option_id = g.ticket_option_id)
    order by g.id for update;
end $function$;

revoke all on function public.event_hold_standard_tickets(uuid,uuid[]) from public, anon, authenticated;
grant execute on function public.event_hold_standard_tickets(uuid,uuid[]) to service_role;

CREATE OR REPLACE FUNCTION public.event_sync_ticket_line(p_item_id uuid, p_line jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  it public.invoice_items%rowtype; o public.event_ticket_options%rowtype; inv public.invoices%rowtype;
  a jsonb; k integer := 0; v_gid uuid; v_keep uuid[] := '{}'; g record;
  v_before jsonb; v_after jsonb;
  v_off text;  -- 567
begin
  select * into it from public.invoice_items where id = p_item_id;
  if not found or it.line_kind <> 'event_ticket' then return; end if;
  select * into o from public.event_ticket_options where id = it.event_ticket_option_id;
  select * into inv from public.invoices where id = it.invoice_id;
  -- 561: the Standard ticket and the VIP upgrade of an event with paid entry keep their people their own way.
  if exists (select 1 from public.event_paid_entry r where o.id in (r.standard_option_id, r.upgrade_option_id)) then
    perform public.event_sync_entry_line(p_item_id, p_line);
    return; end if;
  if exists (select 1 from public.event_guests g2 left join public.event_guests v on v.upgrade_of = g2.id and v.status = 'registered'
              where g2.invoice_item_id = p_item_id
                and (v.id is not null or (g2.upgrade_of is not null and g2.status = 'registered'
                                          -- the full VIP ticket of someone who came in free is what it was
                                          and not (g2.ticket_option_id = o.id and public.event_standard_foc(g2.upgrade_of))))) then
    raise exception 'Someone on this ticket line went from a Standard ticket to VIP, so it cannot become another ticket. Cancel their VIP ticket first.'; end if;
  -- 567: as event_sync_entry_line has it. While its invoice, or the line, is cancelled or refunded its people stay off the list.
  v_off := case when inv.deleted_at is not null or inv.status in ('cancelled', 'refunded') then 'Invoice cancelled or refunded'
                when public.event_ticket_line_refunded(p_item_id) > 0
                     and public.event_ticket_line_refunded(p_item_id) >= coalesce(public.invoice_discounted_line_value(p_item_id), 0) - 0.005 then 'Ticket refunded' end;
  perform public.event_hold_standard_tickets(p_item_id);
  select coalesce(jsonb_agg(jsonb_build_object('guest_id', g2.id, 'name', g2.name, 'phone', g2.phone) order by g2.line_position, g2.id), '[]')
    into v_before from public.event_guests g2
   where g2.invoice_item_id = p_item_id
     and (g2.status = 'registered' or g2.cancelled_reason in ('Invoice cancelled or refunded', 'Ticket refunded'));

  if jsonb_typeof(p_line->'attendees') = 'array' then
    -- The line's people must still be one name per person, whatever else changed.
    perform public.event_ticket_people_given(p_line->'attendees', o.name, it.quantity);
    for a in select x from jsonb_array_elements(p_line->'attendees') x loop
      k := k + 1;
      v_gid := null;
      if nullif(a->>'guest_id', '') is not null then
        select g2.id into v_gid from public.event_guests g2
         where g2.id = (a->>'guest_id')::uuid and g2.invoice_item_id = p_item_id;
        if v_gid is null then
          raise exception 'A person on this ticket line belongs to another ticket. Reload the invoice and try again.'; end if;
        if v_gid = any(v_keep) then raise exception 'A person is listed twice on one ticket line'; end if;
        -- 567: the VIP ticket of someone who came in free: another name, phone or customer on it is for staff with access to
        -- that event only, as on an upgrade. It gives that person's place on the list to somebody else.
        if exists (select 1 from public.event_guests g2 join public.event_guests s on s.id = g2.upgrade_of
                    where g2.id = v_gid and not public.event_can_run(s.event_id)
                      and (g2.name, g2.phone, g2.customer_id) is distinct from
                          (btrim(a->>'name'), nullif(btrim(coalesce(a->>'phone', '')), ''), nullif(a->>'customer_id', '')::uuid)) then
          raise exception 'Only staff with access to this event can sell or change its VIP upgrades. Ask one of them to do it.' using errcode = '42501'; end if;
        update public.event_guests
           set name = btrim(a->>'name'), phone = nullif(btrim(coalesce(a->>'phone', '')), ''),
               customer_id = nullif(a->>'customer_id', '')::uuid,
               event_id = o.event_id, ticket_option_id = o.id, line_position = k,
               status = case when v_off is null then 'registered' else 'cancelled' end, cancelled_reason = v_off,  -- 567
               cancelled_at = case when v_off is not null then coalesce(cancelled_at, now()) end,
               updated_at = now(), updated_by = auth.uid()
         where id = v_gid;
      else
        insert into public.event_guests
          (event_id, name, phone, customer_id, source, invoice_id, invoice_item_id, ticket_option_id,
           line_position, registered_by, created_by, updated_by)
        values (o.event_id, btrim(a->>'name'), nullif(btrim(coalesce(a->>'phone', '')), ''),
                nullif(a->>'customer_id', '')::uuid, 'ticket', it.invoice_id, p_item_id, o.id,
                k, coalesce(inv.created_by, auth.uid()), auth.uid(), auth.uid())
        returning id into v_gid;
      end if;
      v_keep := v_keep || v_gid;
    end loop;
    update public.event_guests
       set status = 'cancelled', cancelled_reason = 'Taken off the ticket line', cancelled_at = now(),
           line_position = null, updated_at = now(), updated_by = auth.uid()
     where invoice_item_id = p_item_id and not (id = any(v_keep))
       and (status = 'registered' or cancelled_reason in ('Invoice cancelled or refunded', 'Ticket refunded'));
  else
    -- Unnamed in this payload (an unchanged line): the people follow the line's option.
    update public.event_guests set event_id = o.event_id, ticket_option_id = o.id
     where invoice_item_id = p_item_id
       and (status = 'registered' or cancelled_reason in ('Invoice cancelled or refunded', 'Ticket refunded'))
       and (event_id, ticket_option_id) is distinct from (o.event_id, o.id);
  end if;

  -- Every person on the line comes on the line's days.
  for g in select g3.id, g3.name from public.event_guests g3
            where g3.invoice_item_id = p_item_id
              and (g3.status = 'registered' or g3.cancelled_reason in ('Invoice cancelled or refunded', 'Ticket refunded')) loop
    if exists (select 1 from public.event_guest_days d
                where d.guest_id = g.id and d.attended_at is not null and not (d.day = any(it.event_days))) then
      raise exception '% has already checked in on a day this ticket no longer covers. Keep that day on the ticket.', g.name; end if;
    delete from public.event_guest_days d where d.guest_id = g.id and not (d.day = any(it.event_days));
    insert into public.event_guest_days (guest_id, day)
    select g.id, x from unnest(it.event_days) x
    on conflict (guest_id, day) do nothing;
  end loop;

  -- A cancelled, refunded or deleted invoice, or a refunded line, keeps its people off.
  perform public.event_ticket_guests_follow_line(p_item_id);
  -- 561: whoever on it came in free by an FOC Standard ticket is one guest, VIP.
  perform public.event_vip_from_foc(p_item_id);

  select coalesce(jsonb_agg(jsonb_build_object('guest_id', g2.id, 'name', g2.name, 'phone', g2.phone) order by g2.line_position, g2.id), '[]')
    into v_after from public.event_guests g2
   where g2.invoice_item_id = p_item_id
     and (g2.status = 'registered' or g2.cancelled_reason in ('Invoice cancelled or refunded', 'Ticket refunded'));
  if v_after is distinct from v_before then
    perform public.write_audit_ex('invoices', it.invoice_id, 'event_ticket_people_changed',
      jsonb_build_object('invoice_item_id', p_item_id, 'people', v_before),
      jsonb_build_object('invoice_item_id', p_item_id, 'invoice_no', inv.invoice_no, 'people', v_after),
      'events', null, inv.store_id);
  end if;
end $function$;

CREATE OR REPLACE FUNCTION public.event_sync_entry_line(p_item_id uuid, p_line jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  it public.invoice_items%rowtype; inv public.invoices%rowtype; o public.event_ticket_options%rowtype; r public.event_paid_entry%rowtype;
  v_upgrade boolean; v_option uuid; v_off text; a jsonb; k integer := 0; g public.event_guests%rowtype; s public.event_guests%rowtype;
  v_keep uuid[] := '{}'; v_days jsonb := '{}'; v_name text; v_phone text; v_customer uuid; v_std uuid; v_found uuid[]; v_parked text; x record;
  v_before jsonb; v_after jsonb; v_foc boolean;
begin
  -- 561: event_sync_ticket_line for a Standard or VIP upgrade line: its people on the event's guest list.
  --   * Standard: each person keeps the days they chose ("days"; none given: every day), and is known by a phone or a
  --     customer record. Someone upgraded to VIP since stays on the line, and their place is the VIP one.
  --   * VIP upgrade: each person is someone with a paid Standard ticket ("upgrade_of", their guest record; not given:
  --     found by customer, or phone and name). Their VIP record stands on it (trg_event_upgrade_follow).
  select * into it from public.invoice_items where id = p_item_id;
  select * into o from public.event_ticket_options where id = it.event_ticket_option_id;
  select * into inv from public.invoices where id = it.invoice_id;
  select * into r from public.event_paid_entry e where e.event_id = o.event_id;
  v_upgrade := o.id = r.upgrade_option_id;
  v_foc := coalesce(it.foc_quantity, 0) > 0;  -- a Standard line let in free: nobody's VIP stands on its payment
  v_option := o.id;
  if v_upgrade then
    select w.vip_option_id into v_option from public.event_web_settings w where w.event_id = o.event_id;
    if v_option is null then raise exception 'This event has no VIP ticket set, so there is nothing to upgrade to.'; end if;
  end if;
  v_off := case when inv.deleted_at is not null or inv.status in ('cancelled', 'refunded') then 'Invoice cancelled or refunded'
                when public.event_ticket_line_refunded(p_item_id) > 0
                     and public.event_ticket_line_refunded(p_item_id) >= coalesce(public.invoice_discounted_line_value(p_item_id), 0) - 0.005 then 'Ticket refunded' end;
  -- 567: (Someone sent without upgrade_of, as no page of the app does, is found and held below.)
  perform public.event_hold_standard_tickets(p_item_id, array(select nullif(y->>'upgrade_of', '')::uuid
    from jsonb_array_elements(case when v_upgrade and jsonb_typeof(p_line->'attendees') = 'array' then p_line->'attendees' else '[]' end) y));
  perform 1 from public.event_guests g2 where g2.invoice_item_id = p_item_id order by g2.id for update;
  v_before := public.event_entry_line_people(p_item_id);

  if jsonb_typeof(p_line->'attendees') = 'array' then
    perform public.event_ticket_people_given(p_line->'attendees', o.name, it.quantity);
    for a in select y from jsonb_array_elements(p_line->'attendees') y loop
      k := k + 1;
      g := null; s := null; v_parked := null;
      v_name := btrim(a->>'name'); v_phone := nullif(btrim(coalesce(a->>'phone', '')), ''); v_customer := nullif(a->>'customer_id', '')::uuid;
      if nullif(a->>'guest_id', '') is not null then
        select * into g from public.event_guests g2 where g2.id = (a->>'guest_id')::uuid and g2.invoice_item_id = p_item_id;
        if g.id is null then raise exception 'A person on this ticket line belongs to another ticket. Reload the invoice and try again.'; end if;
        if g.id = any (v_keep) then raise exception 'A person is listed twice on one ticket line'; end if;
        select public.event_invoice_label(v.invoice_id) into v_parked from public.event_guests v where v.upgrade_of = g.id and v.status = 'registered';
      end if;
      if v_upgrade then
        v_std := nullif(a->>'upgrade_of', '')::uuid;
        -- Someone added, or another name, phone or customer: for staff with access to the event only, and asked before
        -- anyone is looked up, so that a refusal tells nothing about them. People left as they are: no change.
        if (g.id is null or (v_name, v_phone, v_customer) is distinct from (g.name, g.phone, g.customer_id)) and not public.event_can_run(o.event_id) then
          raise exception 'Only staff with access to this event can sell or change its VIP upgrades. Ask one of them to do it.' using errcode = '42501'; end if;
        if g.id is not null and g.upgrade_of is null then
          raise exception '%''s ticket on this invoice is not an upgrade. Sell the VIP upgrade on an invoice of its own.', g.name;
        elsif g.id is not null and public.event_standard_foc(g.upgrade_of)
              -- 567: a cancelled upgrade's Standard ticket may be off its invoice by now, and was a paid one. Put back on the
              -- list, they are told so (event_upgrade_problem).
              and (g.status = 'registered' or exists (select 1 from public.event_guests g2 join public.invoice_items i2 on i2.id = g2.invoice_item_id where g2.id = g.upgrade_of)) then
          raise exception '% came in free (FOC), so they pay the full VIP price. Keep the VIP ticket on this line.', g.name;
        elsif g.id is not null and v_std is distinct from g.upgrade_of and v_std is not null then
          raise exception 'This upgrade is %''s. To upgrade someone else, take % off this line and add the other person.', g.name, g.name;
        elsif g.id is null then
          if v_std is null then
            select array_agg(g2.id) into v_found from public.event_guests g2
             where g2.event_id = o.event_id and g2.source = 'ticket' and g2.status = 'registered' and g2.ticket_option_id = r.standard_option_id
               and public.event_same_person(v_name, public.event_guest_phones(v_phone, v_customer), v_customer,
                                            g2.name, public.event_guest_phones(g2.phone, g2.customer_id), g2.customer_id);
            if v_found is null then
              raise exception '% has no Standard ticket found under this name and phone. Choose the person from the list of Standard tickets, or sell the full VIP ticket.', v_name;
            elsif cardinality(v_found) > 1 then raise exception 'More than one Standard ticket fits %. Choose the right one from the list.', v_name; end if;
            v_std := v_found[1];
          end if;
          select * into s from public.event_guests where id = v_std for update;
          if s.id is null or s.event_id <> o.event_id then raise exception 'That Standard ticket was not found for this event. Choose the person again.'; end if;
          v_name := s.name; v_phone := s.phone; v_customer := s.customer_id;  -- the person whose Standard ticket it is
        end if;
      elsif g.upgrade_of is not null then
        raise exception '% went from a Standard ticket to VIP, so this line cannot become another ticket. Cancel their VIP ticket first.', g.name;
      elsif v_parked is not null then
        if (v_name, v_phone, v_customer) is distinct from (g.name, g.phone, g.customer_id) then
          raise exception '% is VIP now (%). Change their name or phone there.', g.name, v_parked; end if;
      elsif v_customer is null and public.normalize_customer_phone(v_phone) is null then
        raise exception 'Give %''s phone number: it keeps each person to one "%" ticket. A family can share one; a number from abroad needs its country code.', v_name, o.name;
      end if;

      if g.id is not null then
        update public.event_guests
           set name = v_name, phone = v_phone, customer_id = v_customer, event_id = o.event_id, ticket_option_id = v_option, line_position = k,
               status = case when v_parked is not null or v_off is not null then status else 'registered' end,
               cancelled_reason = case when v_parked is not null or v_off is not null then cancelled_reason end,
               cancelled_at = case when v_parked is not null or v_off is not null then cancelled_at end,
               updated_at = now(), updated_by = auth.uid()
         where id = g.id;
      else
        insert into public.event_guests
          (event_id, name, phone, customer_id, source, invoice_id, invoice_item_id, ticket_option_id, line_position, upgrade_of,
           registered_by, created_by, updated_by)
        values (o.event_id, v_name, v_phone, v_customer, 'ticket', it.invoice_id, p_item_id, v_option, k, case when v_upgrade then v_std end,
                coalesce(inv.created_by, auth.uid()), auth.uid(), auth.uid())
        returning * into g;
      end if;
      v_keep := v_keep || g.id;
      if not v_upgrade and jsonb_typeof(a->'days') = 'array' then v_days := v_days || jsonb_build_object(g.id::text, a->'days'); end if;
    end loop;
    -- Taken off the line.
    for x in select g2.id, g2.name, (select public.event_invoice_label(v.invoice_id) from public.event_guests v where v.upgrade_of = g2.id and v.status = 'registered') as vip
               from public.event_guests g2
              where g2.invoice_item_id = p_item_id and not (g2.id = any (v_keep))
                and (g2.status = 'registered' or coalesce(g2.cancelled_reason, '') <> 'Taken off the ticket line') loop
      if x.vip is not null and not v_foc then
        raise exception '% is VIP by an upgrade (%) that stands on this Standard ticket. Cancel or refund % first, then take them off.', x.name, x.vip, x.vip; end if;
      update public.event_guests
         set status = 'cancelled', cancelled_reason = 'Taken off the ticket line', cancelled_at = now(), line_position = null, updated_at = now(), updated_by = auth.uid()
       where id = x.id;
    end loop;
  elsif exists (select 1 from public.event_guests g2 where g2.invoice_item_id = p_item_id and g2.status = 'registered'
                   and ((g2.event_id, g2.ticket_option_id) is distinct from (o.event_id, v_option)
                        or (v_upgrade and (g2.upgrade_of is null or public.event_standard_foc(g2.upgrade_of))))) then
    perform public.event_ticket_people_given(null, o.name, it.quantity);  -- made another ticket: its people are named again
  end if;

  -- Their days: VIP, every day; Standard, the ones given now, or else those they have, or else every day.
  for x in select g2.id from public.event_guests g2
            where g2.invoice_item_id = p_item_id
              and (g2.status = 'registered' or g2.cancelled_reason in ('Invoice cancelled or refunded', 'Ticket refunded'))
            order by g2.line_position, g2.id loop
    perform public.event_set_entry_days(x.id, case
      when v_upgrade then to_jsonb(it.event_days)
      when v_days ? x.id::text then v_days->(x.id::text)
      else coalesce((select jsonb_agg(d.day) from public.event_guest_days d join public.event_days e on e.event_id = o.event_id and e.day = d.day where d.guest_id = x.id),
                    to_jsonb(it.event_days)) end);
  end loop;

  perform public.event_ticket_guests_follow_line(p_item_id);
  v_after := public.event_entry_line_people(p_item_id);
  if v_after is distinct from v_before then
    perform public.write_audit_ex('invoices', it.invoice_id, 'event_ticket_people_changed',
      jsonb_build_object('invoice_item_id', p_item_id, 'people', v_before),
      jsonb_build_object('invoice_item_id', p_item_id, 'invoice_no', inv.invoice_no, 'ticket', o.name, 'people', v_after), 'events', null, inv.store_id);
  end if;
end $function$;

CREATE OR REPLACE FUNCTION public.event_vip_from_foc(p_item_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare r public.event_paid_entry%rowtype; g public.event_guests%rowtype; s public.event_guests%rowtype;
begin
  -- 561: the full VIP ticket, sold to someone who is on the list by a free (FOC) Standard ticket: nothing was paid that an
  -- upgrade could count, so they pay the full VIP price (the owner, 22 Dec 2026). They are one guest all the same: their
  -- VIP record stands on the Standard one (upgrade_of), as an upgrade's does. For staff with access to the event, as an
  -- upgrade is. Someone whose Standard ticket was paid is not looked at here: trg_event_one_entry sends them to the upgrade.
  select p.* into r from public.event_paid_entry p join public.invoice_items it on it.id = p_item_id
    join public.event_ticket_options o on o.id = it.event_ticket_option_id and o.event_id = p.event_id
   where o.id not in (p.standard_option_id, p.upgrade_option_id);
  if not found then return; end if;
  -- 567: with the free tickets of whoever here came in free.
  perform public.event_hold_standard_tickets(p_item_id, array(
    select q.id from public.event_guests v
      join public.event_guests q on q.event_id = r.event_id and q.source = 'ticket' and q.status = 'registered' and q.ticket_option_id = r.standard_option_id
       and q.invoice_id <> v.invoice_id
       and public.event_same_person(v.name, public.event_guest_phones(v.phone, v.customer_id), v.customer_id,
                                    q.name, public.event_guest_phones(q.phone, q.customer_id), q.customer_id)
      join public.invoice_items qi on qi.id = q.invoice_item_id and qi.foc_quantity > 0
     where v.invoice_item_id = p_item_id and v.status = 'registered' and v.upgrade_of is null));
  for g in select * from public.event_guests q where q.invoice_item_id = p_item_id and q.status = 'registered' and q.upgrade_of is null
            order by q.line_position, q.id loop
    select q.* into s from public.event_guests q join public.invoice_items qi on qi.id = q.invoice_item_id and qi.foc_quantity > 0
     where q.event_id = r.event_id and q.source = 'ticket' and q.status = 'registered' and q.ticket_option_id = r.standard_option_id
       and q.invoice_id <> g.invoice_id
       and public.event_same_person(g.name, public.event_guest_phones(g.phone, g.customer_id), g.customer_id,
                                    q.name, public.event_guest_phones(q.phone, q.customer_id), q.customer_id)
     order by q.created_at, q.id limit 1;
    if not found then continue; end if;
    if not public.event_can_run(r.event_id) then
      raise exception '% is on the guest list already, by a free (FOC) Standard ticket (%). Staff with access to this event sell them VIP: ask one of them.',
        s.name, public.event_invoice_label(s.invoice_id) using errcode = '42501'; end if;
    -- (Whether it is still free and on the list is asked again there, once it is held: trg_event_upgrade_follow.)
    update public.event_guests set upgrade_of = s.id, updated_at = now(), updated_by = auth.uid() where id = g.id;
  end loop;
end $function$;

CREATE OR REPLACE FUNCTION public.event_ticket_guests_follow_line(p_item_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare it public.invoice_items%rowtype; inv public.invoices%rowtype; v_reason text;
  v_held text;  -- 561
begin
  select * into it from public.invoice_items where id = p_item_id;
  if not found or it.line_kind <> 'event_ticket' then return; end if;
  perform public.event_hold_standard_tickets(p_item_id);  -- 567
  select * into inv from public.invoices where id = it.invoice_id;
  v_reason := case
    when inv.deleted_at is not null or inv.status in ('cancelled','refunded') then 'Invoice cancelled or refunded'
    when public.event_ticket_line_refunded(p_item_id) > 0
         and public.event_ticket_line_refunded(p_item_id) >= coalesce(public.invoice_discounted_line_value(p_item_id), 0) - 0.005
      then 'Ticket refunded' end;
  -- 561: a Standard ticket that someone's VIP upgrade stands on is not cancelled, refunded or deleted before the upgrade
  -- is (its people are held first, so an upgrade being sold at this moment is seen).
  if exists (select 1 from public.event_paid_entry r where r.standard_option_id = it.event_ticket_option_id) then
    perform 1 from public.event_guests g where g.invoice_item_id = p_item_id order by g.id for update;
    v_held := public.event_entry_line_holds(p_item_id, case when v_reason is null
      then coalesce(public.invoice_discounted_line_value(p_item_id), 0) - public.event_ticket_line_refunded(p_item_id) end);
    if v_held is not null then raise exception '%', v_held; end if;
  end if;
  if v_reason is not null then
    update public.event_guests
       set status = 'cancelled', cancelled_reason = v_reason, cancelled_at = now(), updated_at = now()
     where invoice_item_id = p_item_id
       and (status = 'registered' or cancelled_reason in ('Invoice cancelled or refunded', 'Ticket refunded'))
       and cancelled_reason is distinct from v_reason;
  else
    update public.event_guests
       set status = 'registered', cancelled_reason = null, cancelled_at = null, updated_at = now()
     where invoice_item_id = p_item_id and status = 'cancelled'
       and cancelled_reason in ('Invoice cancelled or refunded', 'Ticket refunded');
  end if;
end $function$;

CREATE OR REPLACE FUNCTION public.trg_event_ticket_line_removed()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_held text;  -- 561
begin
  if old.line_kind = 'event_ticket' then
    perform public.event_hold_standard_tickets(old.id);  -- 567
    -- 561: not while someone's VIP upgrade stands on it (on a free one, FOC, none does).
    if coalesce(old.foc_quantity, 0) = 0 and exists (select 1 from public.event_paid_entry r where r.standard_option_id = old.event_ticket_option_id) then
      perform 1 from public.event_guests g where g.invoice_item_id = old.id order by g.id for update;
      v_held := public.event_entry_line_holds(old.id);
      if v_held is not null then raise exception '%', v_held; end if;
    end if;
    update public.event_guests
       set status = 'cancelled', cancelled_reason = 'Ticket line removed from the invoice', cancelled_at = now(),
           line_position = null, updated_at = now()
     where invoice_item_id = old.id
       and (status = 'registered' or cancelled_reason in ('Invoice cancelled or refunded', 'Ticket refunded'));
  end if;
  return old;
end $function$;

CREATE OR REPLACE FUNCTION public.trg_event_entry_line()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare o public.event_ticket_options%rowtype; v_until date; v_foc boolean; v_names text; v_docs text;
begin
  -- 561: the Standard ticket and the VIP upgrade have one price: no discount on the line and no other price (a line sold
  -- before the price was changed keeps its own). An invoice's own discount: trg_event_entry_total.
  -- Someone is let in free only by FOC on their Standard ticket (the owner, 22 Dec 2026), by whoever may give FOC and with
  -- its reason, as on any line. It is for everyone on the line: so it is always clear who paid the Standard price, and
  -- upgrades for the rest of the VIP price, and who came in free, and pays all of it (event_vip_from_foc).
  if not exists (select 1 from public.event_paid_entry r where new.event_ticket_option_id in (r.standard_option_id, r.upgrade_option_id)) then return new; end if;
  select * into o from public.event_ticket_options where id = new.event_ticket_option_id;
  if coalesce(new.line_discount, 0) <> 0 or new.line_discount_type is not null or new.line_voucher_id is not null then
    raise exception 'The "%" ticket takes no discount. Take the discount off that line.', o.name; end if;
  v_foc := coalesce(new.is_foc, false) or coalesce(new.foc_quantity, 0) > 0 or coalesce(new.foc_amount, 0) <> 0;
  if v_foc and exists (select 1 from public.event_paid_entry r where r.upgrade_option_id = o.id) then
    raise exception 'The "%" ticket is never free. Take the FOC off that line.', o.name; end if;
  if v_foc and coalesce(new.foc_quantity, 0) <> new.quantity then
    raise exception 'FOC on the "%" ticket is for everyone on its line. Put the people who pay on a line of their own.', o.name; end if;
  -- Free or paid, it stays as it is while someone's VIP stands on it (the people are held first, so that a VIP ticket being
  -- sold to one of them at this moment is seen).
  if tg_op = 'UPDATE' and old.event_ticket_option_id = new.event_ticket_option_id and v_foc <> (coalesce(old.foc_quantity, 0) > 0) then
    perform public.event_hold_standard_tickets(new.id);  -- 567
    perform 1 from public.event_guests g where g.invoice_item_id = new.id order by g.id for update;
    select string_agg(v.name, ', ' order by v.name), string_agg(distinct public.event_invoice_label(v.invoice_id), ', ') into v_names, v_docs
      from public.event_guests s join public.event_guests v on v.upgrade_of = s.id and v.status = 'registered' where s.invoice_item_id = new.id;
    if v_names is not null and v_foc then
      raise exception 'VIP by an upgrade of this Standard ticket: % (%). It stays paid while they are. Cancel or refund the upgrade first.', v_names, v_docs;
    elsif v_names is not null then
      raise exception 'VIP at the full price: % (%). This Standard ticket stays free (FOC), so that they do not pay twice.', v_names, v_docs; end if;
  end if;
  if tg_op = 'UPDATE' and old.event_ticket_option_id = new.event_ticket_option_id and old.unit_price = new.unit_price then return new; end if;
  select e.early_bird_until into v_until from public.events e where e.id = o.event_id;
  if new.unit_price <> o.price and (v_until is null or new.unit_price <> public.event_ticket_price(o.id, v_until)) then
    raise exception 'The "%" ticket is % for everyone. Take the other price off that line.', o.name, public.event_price_text(o.price); end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.trg_event_upgrade_follow()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare s public.event_guests%rowtype; v_problem text; v_full boolean;
begin
  -- 561: a VIP record made by an upgrade (upgrade_of: the Standard guest record it stands on).
  --   On the list: the Standard one is put aside ("Upgraded to VIP · INV-…"), so the person is on the list once. Their
  --     check-ins, notes and answers come with them, and so does a VIP gift given on an earlier upgrade of the same ticket.
  --   Cancelled, refunded or taken off: the Standard one is back, with all of it.
  --   Before it goes on the list: the Standard ticket must be paid, on the list, on another invoice and not upgraded yet.
  -- The full VIP ticket of someone who came in free (event_vip_from_foc) is one of these too: their Standard ticket is FOC,
  -- and stays so. If that is gone by the time a cancelled VIP comes back, the VIP is on its own: it was paid for in full.
  if tg_op = 'UPDATE' and (new.status, new.upgrade_of) is not distinct from (old.status, old.upgrade_of) then return new; end if;
  v_full := not exists (select 1 from public.invoice_items it join public.event_paid_entry r on r.upgrade_option_id = it.event_ticket_option_id
                         where it.id = new.invoice_item_id);
  if tg_when = 'BEFORE' and new.status = 'registered' and v_full then
    select * into s from public.event_guests where id = new.upgrade_of for update;
    if s.status is distinct from 'registered' or not public.event_standard_foc(s.id)
       or s.event_id is distinct from new.event_id then  -- 567: a cancelled one can be another event's ticket by now
      new.upgrade_of := null;
      return new; end if;
  end if;
  -- Only staff with access to the event make someone VIP by an upgrade, whichever way: sold, put on an invoice later, or
  -- back after a cancellation or refund. Ending one is the invoice's matter, as for every ticket.
  if tg_when = 'BEFORE' and new.status = 'registered' and not public.event_can_run(new.event_id) then
    raise exception 'Only staff with access to this event can sell or change its VIP upgrades. Ask one of them to do it.' using errcode = '42501'; end if;
  select * into s from public.event_guests where id = new.upgrade_of for update;
  if tg_when = 'BEFORE' then
    if new.status = 'registered' then
      if s.invoice_id = new.invoice_id then
        raise exception '%''s Standard ticket is on this same invoice. Sell the VIP upgrade on an invoice of its own.', new.name; end if;
      v_problem := case when not v_full then public.event_upgrade_problem(new.upgrade_of, new.id) end;
      if v_problem is not null then raise exception '%', v_problem; end if;
    end if;
    return new;
  end if;
  if new.status = 'registered' then
    insert into public.event_guest_days as d (guest_id, day, attended_at, checked_in_by, check_in_code)
    select new.id, sd.day, sd.attended_at, sd.checked_in_by, sd.check_in_code from public.event_guest_days sd where sd.guest_id = s.id and sd.attended_at is not null
    on conflict (guest_id, day) do update set attended_at = excluded.attended_at, checked_in_by = excluded.checked_in_by, check_in_code = excluded.check_in_code
      where d.attended_at is null;
    update public.event_guest_staff_notes n set guest_id = new.id
     where n.guest_id = s.id and not exists (select 1 from public.event_guest_staff_notes m where m.guest_id = new.id and m.day = n.day);
    update public.event_planning_answers p set guest_id = new.id
     where p.guest_id = s.id and not exists (select 1 from public.event_planning_answers q where q.guest_id = new.id)
       and not exists (select 1 from public.event_registration_people w where w.free_guest_id = s.id);  -- 564: a website person's stay on their first record
    -- 564: whoever bought that Standard ticket on the website: this is their VIP record now, sold there or by staff.
    update public.event_registration_people w set vip_guest_id = new.id, updated_at = now() where w.free_guest_id = s.id and w.vip_guest_id is distinct from new.id;
    update public.event_vip_gifts gf set guest_id = new.id
     where gf.undone_at is null and gf.guest_id in (select v.id from public.event_guests v where v.upgrade_of = s.id and v.id <> new.id)
       and not exists (select 1 from public.event_vip_gifts h where h.guest_id = new.id and h.undone_at is null);
    update public.event_guests set notes = coalesce(notes, s.notes) where id = new.id and notes is null and s.notes is not null;
    update public.event_guests
       set status = 'cancelled', cancelled_reason = 'Upgraded to VIP · ' || (select i.invoice_no from public.invoices i where i.id = new.invoice_id),
           cancelled_at = now(), updated_at = now(), updated_by = auth.uid()
     where id = s.id;
    perform public.write_audit_ex('event_guests', s.id, 'event_guest_upgraded', jsonb_build_object('status', s.status, 'name', s.name),
      jsonb_build_object('event_id', s.event_id, 'vip_guest_id', new.id, 'vip_invoice_id', new.invoice_id, 'after_foc', v_full), 'events', null, null);
  elsif s.status = 'cancelled' and s.cancelled_reason like 'Upgraded to VIP%'
        and exists (select 1 from public.invoice_items it where it.id = s.invoice_item_id) then  -- a free line may be off its invoice by now
    insert into public.event_guest_days as d (guest_id, day, attended_at, checked_in_by, check_in_code)
    select s.id, vd.day, vd.attended_at, vd.checked_in_by, vd.check_in_code from public.event_guest_days vd where vd.guest_id = new.id and vd.attended_at is not null
    on conflict (guest_id, day) do update set attended_at = excluded.attended_at, checked_in_by = excluded.checked_in_by, check_in_code = excluded.check_in_code;
    -- A check-in undone while they were VIP stays undone.
    update public.event_guest_days d set attended_at = null, checked_in_by = null, check_in_code = null
     where d.guest_id = s.id and d.attended_at is not null
       and exists (select 1 from public.event_guest_days vd where vd.guest_id = new.id and vd.day = d.day and vd.attended_at is null);
    update public.event_guest_staff_notes n set guest_id = s.id
     where n.guest_id = new.id and not exists (select 1 from public.event_guest_staff_notes m where m.guest_id = s.id and m.day = n.day);
    update public.event_planning_answers p set guest_id = s.id
     where p.guest_id = new.id and not exists (select 1 from public.event_planning_answers q where q.guest_id = s.id);
    update public.event_guests  -- under the name and phone they are known by now
       set status = 'registered', cancelled_reason = null, cancelled_at = null, name = new.name, phone = new.phone, customer_id = new.customer_id,
           notes = coalesce(new.notes, notes), updated_at = now(), updated_by = auth.uid()
     where id = s.id;
    perform public.write_audit_ex('event_guests', s.id, 'event_guest_upgrade_ended', jsonb_build_object('status', s.status, 'cancelled_reason', s.cancelled_reason, 'name', s.name),
      jsonb_build_object('event_id', s.event_id, 'vip_guest_id', new.id, 'why', new.cancelled_reason, 'name', new.name), 'events', null, null);
    perform public.event_ticket_guests_follow_line(s.invoice_item_id);
  end if;
  return null;
end $function$;

CREATE OR REPLACE FUNCTION public.trg_event_vip_parked_guest()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_newer text;
begin
  if old.status = 'cancelled' and new.status = 'registered'
     and coalesce(current_setting('energia.vip_guest_follow', true), '') <> '1'
     -- 567: a free entry whatever took it off the list: staff may have, before the VIP invoice was made or reopened.
     and (old.source = 'free' or coalesce(old.cancelled_reason, '') like 'Upgraded to VIP%')
     and exists (select 1 from public.event_registration_people p
                   join public.event_guests vg on vg.id = p.vip_guest_id
                  where p.free_guest_id = old.id and vg.status = 'registered') then
    raise exception '% is a VIP guest: their VIP record is on the list', old.name;
  end if;
  if old.status = 'cancelled' and new.status = 'registered' and old.source = 'ticket' and old.invoice_item_id is not null then
    select coalesce(i.invoice_no, 'another invoice') into v_newer
      from public.event_vip_order_people op
      join public.event_registration_people p on p.id = op.person_id
      join public.event_guests vg on vg.id = p.vip_guest_id
      left join public.invoices i on i.id = vg.invoice_id
     where op.invoice_item_id = old.invoice_item_id and p.vip_guest_id <> old.id and vg.status = 'registered'
     limit 1;
    if v_newer is not null then
      raise exception '% already has a newer VIP record (%). Cancel or refund it before reopening this invoice.', old.name, v_newer;
    end if;
  end if;
  return new;
end $function$;

do $check$
declare
  c_after constant text[] := array[
    'event_sync_ticket_line(uuid,jsonb)',           'dfa47ebbbcd9c351157747be652960fe',
    'event_sync_entry_line(uuid,jsonb)',            '401a31b36a1ff0e0c99c8b19ca2c7dd5',
    'event_vip_from_foc(uuid)',                     'b6f199f55538947feb4bc4844f4cd52d',
    'event_ticket_guests_follow_line(uuid)',        '28dd8192e0c1c4c8f8af1959e6841a7c',
    'trg_event_ticket_line_removed()',              'c5a1ccb2825190adf314bf2f20c7546c',
    'trg_event_upgrade_follow()',                   '9c515f8aa807585e3a36367a3bbe35a2',
    'trg_event_entry_line()',                       'f516af824737c063ac2ab3243543ec8e',
    'trg_event_vip_parked_guest()',                 '431e93f1c6cf124878c337d0da9ab01e',
    'event_hold_standard_tickets(uuid,uuid[])',     '399d0a02adb82cfbb10355daad55a7cb'];
begin
  for i in 1 .. cardinality(c_after) by 2 loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_after[i]))) is distinct from c_after[i + 1] then
      raise exception '567: public.% is not the tested one', c_after[i]; end if;
    -- None of them is called by the app or the website: the functions they call reach them.
    if has_function_privilege('anon', 'public.' || c_after[i], 'execute') or has_function_privilege('authenticated', 'public.' || c_after[i], 'execute')
       or not has_function_privilege('service_role', 'public.' || c_after[i], 'execute') then
      raise exception '567: the rights on public.% are not the tested ones', c_after[i]; end if;
  end loop;
end $check$;
