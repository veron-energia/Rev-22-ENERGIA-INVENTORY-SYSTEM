-- 561_a_paid_standard_ticket_and_its_vip_upgrade.sql
--
-- THE JANUARY 2027 SEMINAR: A STANDARD TICKET FOR S$10, AND ITS UPGRADE TO VIP FOR S$84 MORE (the owner, 20 and 22 Dec 2026)
--
--   An event can have paid entry: a Standard ticket and a VIP upgrade, sold at the counter on an invoice. This file sets it
--   up for one event, the January seminar (website code JANUARY-JAN27, 2 to 4 January 2027). An event without it: as before.
--
--   * Standard, S$10: once per person, for any or all of the days. Each person on the ticket keeps the days they chose;
--     staff change them on the event's Guests page, with nothing more to pay. It is not VIP: no VIP place, gift or voucher.
--   * VIP stays S$94 for every day, with the limit of 10 people (560), at the counter and on the website.
--   * VIP upgrade, S$84: for someone whose Standard ticket is paid in full, once, while VIP has a place. They are then one
--     guest, VIP: their Standard record is put aside and comes back if the upgrade is cancelled or refunded. The Standard
--     ticket cannot be cancelled, refunded or taken off its invoice before its upgrade is.
--   * Free entry is a Standard ticket made FOC, with the FOC the app has: by whoever may give FOC on an invoice, with its
--     reason, for everyone on the line. Someone who came in free and wants VIP pays all of the S$94, not S$84: staff sell
--     them the VIP ticket under the same name and phone, and they are one guest, VIP, as after an upgrade. Their free
--     ticket can go before or after their VIP one; it comes back only if it is still on its invoice.
--   * Only staff with access to the event (event_can_run: active staff of one of its stores; an Owner or Admin always) find its
--     Standard guests, and sell, change or bring back an upgrade, make a paid Standard ticket a VIP one on its own
--     invoice, whichever store that is of, or sell VIP to someone who came in free. Anyone else is not offered the upgrade,
--     and is refused if they ask. Standard and VIP tickets are sold at every store, as before.
--   * Nobody pays twice: no second Standard ticket, no Standard ticket for someone who is VIP or on the list free, no
--     full-price VIP for someone who paid for a Standard ticket. One person: the same customer record, or the same phone
--     and name. Asked as each sale ends, one after the other, so two sales at the same moment cannot both go through.
--   * One price: neither ticket is discounted or sold at another price, by anyone; and the VIP upgrade is never FOC.
--   * No free guest is added on the Guests page for this event. The website stays as it is: free sign-ups and VIP (S$94)
--     go on, and nobody's free sign-up is charged, changed or cancelled. Someone who has a ticket from the counter is told
--     "already registered" there, with no VIP link, and their VIP checkout is refused; a payment that comes anyway waits
--     for a Manager.
--   * Payments, invoices, refunds, commission, roles: the same as every event ticket's. Every change is in the audit log.
--
-- CHANGED (the lines marked 561): event_sync_ticket_line, event_ticket_guests_follow_line, trg_event_ticket_line_removed,
--   event_vip_count, trg_event_vip_limit, event_save_guest, event_set_guest_cancelled, event_web_register,
--   event_web_person_view, event_vip_person_problems, event_vip_refund_plan, event_vip_make_invoices,
--   event_vip_invoice_items, invoice_event_guests, event_ticket_options_for_sale.
-- NEW: the table event_paid_entry, event_guests.upgrade_of, two functions for the pages (event_entry,
--   event_standard_guests), the server's own, and triggers on invoices, invoice_items, event_ticket_options,
--   event_web_settings and event_guests. January gets two tickets. No guest, order, invoice, payment or message changes.
--
-- GO-LIVE: in ONE transaction (it refuses otherwise), after the day's check-ins, before the app release (an app without it
--   can sell both tickets, but not choose days or pick the person to upgrade from a list). It waits 1 second at most for a
--   lock, and then gives up with nothing changed. It refuses, changing nothing, if it is in already, if a function it
--   changes or relies on is not production's of 22 Dec 2026, or if the January seminar is not as expected.
-- STOPPING IT: take the two tickets off sale on the event's Edit page. Those sold stay valid.
-- UNDO: scripts/events/undo-561.sql takes all of it out, as long as neither ticket is on an invoice.
-- TESTS: scripts/events/tests/standard-ticket-561.sql, standard-ticket-race-561.sh (the same moment) and
--   standard-ticket-go-live-561.sh (put in and taken out).
set local lock_timeout = '1s';
do $guard$
declare
  c_known constant text[] := array[  -- changed here, then relied on
    'event_sync_ticket_line(uuid,jsonb)',           'faebdaf867fee05f586ac4bb6250b2b2',
    'event_ticket_guests_follow_line(uuid)',        '41392f8bbf1fbb6f0e698c20598645ec',
    'trg_event_ticket_line_removed()',              '62828a42f8f88d56c8f86a744a0bf934',
    'event_vip_count(uuid,uuid)',                   'd43fada4196f0236fc018da671fcde9c',
    'trg_event_vip_limit()',                        '25aa26fdf25376e828a9a631fca31612',
    'event_save_guest(jsonb)',                      'db2c26f319f4580bddc14b2c9394401b',
    'event_set_guest_cancelled(uuid,boolean,text)', '7a70399f3f1ec6d45275e814ad868aa7',
    'event_web_register(uuid,jsonb)',               'e67e2986784f43e12b0c8fa75c4d3d3c',
    'event_web_person_view(uuid)',                  '0f70539847a69d222d1b3b39b20e0be8',
    'event_vip_person_problems(uuid)',              'bd76260bf44836f2560ac5b0f0f9dc6a',
    'event_vip_refund_plan(uuid,text,jsonb)',       'cc7b9b6c194529f760f64ca0cdb95d3f',
    'event_vip_make_invoices(uuid,boolean)',        '65f3ec39233fec346e49fde838413c42',
    'event_vip_invoice_items(uuid)',                '2acad17ed8f301738f8e76e6ddc520d6',
    'invoice_event_guests(uuid)',                   'df3aa0415c4706e039d4365824004113',
    'event_ticket_options_for_sale(uuid,date)',     '45b148beb46a9e717b23a6b89eab1c91',
    'event_ticket_line_check(jsonb,date,uuid,integer)','606f16a269f54cacd70d319dde73e2b2',
    'event_sync_ticket_names(uuid,jsonb)',          'a13b5f4c6a270faac0ec468a65eed95a',
    'event_ticket_people_given(jsonb,text,integer)','bb144f4132669808929bc5eedd90d7de',
    'event_ticket_line_refunded(uuid)',             '54b46df4e88a25df54a9ce2d9d502ea7',
    'invoice_discounted_line_value(uuid)',          '8e5617c9262781652e6c63a255766d16',
    'event_ticket_price(uuid,date)',                'bac13afa2e2fdb49e300809bc7f95701',
    'event_web_match_customer(text,text,text)',     '152f66cc65f18b4b8ef4faf947949622',
    'customer_names_match(text,text)',              'ef1af52e4888cefb6037a2291f4e011d',
    'customer_name_words(text)',                    'a7507abf0f15abd923dff59508b269c1',
    'normalize_customer_match_name(text)',          '0572764712e179dc606c66f9f3dbaa03',
    'normalize_customer_phone(text)',               'b2bfac910e0c9eff402ba44e19750bee',
    'event_can_run(uuid)',                          '24917177a9629a622554f7dac03365dc',
    'require_active_staff(text[])',                 '93662edd89c9fe60216a7756e1f1e8e9',
    'inventory_manager_guard(text)',                'c470323811ae7acd8049d51f9c2d8f6f',
    'user_has_store_access(uuid)',                  'd5a5806b9f7352d8ecc34c77fa8af1d9',
    'write_audit_ex(text,uuid,text,jsonb,jsonb,text,text,uuid,text,text)','6f3e0aa6b4b117c160d8c4e488bb29ed',
    'event_web_open_state(uuid)',                   '86f9e3903133977e65c511f27cbe5c24',
    'event_web_vip_checkout(uuid,jsonb)',           'fe81bbd17fef56fb86094a2ab630a200',
    'event_web_vip_transfer(uuid,jsonb)',           '8575dadd77556b6d33d96a21882e1996',
    'event_web_vip_paid(uuid,jsonb)',               'b0e16474c68bb80ab0af46528623b121',
    'event_vip_order_full(uuid)',                   '3a6bf04d8356314291cf24ea15f94f73',
    'event_vip_no_room(uuid,integer)',              'b7177abf3c99186ea883e12427f4a97d',
    'event_summary(uuid)',                          '1a01d60697d89d434327ee41a8439213',
    'event_save(jsonb)',                            'c22f77ebdd42ad9d843cc8ea0192063f',
    'apply_line_foc(uuid,integer,uuid,text)',       '866348032d6938d40b92fe3b4b9c0c7c',
    'remove_line_foc(uuid,text)',                   'b8fc1588a346bfb6a03655d2ceff8857',
    'confirm_foc_invoice(uuid,text)',               '3e5cbdb24584c5e2e39cf9009ba53233',
    'trg_event_guests_follow_invoice()',            '1794ab20537fea63ea772bc671bbaa11',
    'trg_event_guests_follow_refund()',             'fcde38db98b3757adcec5f0fdaac9fbe',
    'trg_event_vip_guest_follow()',                 '45b6f928ec2f35e2ec4adb2ef569f7de',
    'trg_event_vip_parked_guest()',                 'de73771eeceeddefebecf0131da967b1'];
begin
  if current_setting('lock_timeout') <> '1s' then
    raise exception '561: run it in one transaction (begin; this file; commit;). Nothing was changed.'; end if;
  if to_regclass('public.event_paid_entry') is not null
     or exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace
                 and p.proname in ('event_price_text', 'event_invoice_label', 'event_guest_phones', 'event_phone_end', 'event_same_person', 'event_ticket_held', 'event_standard_foc', 'event_upgrade_problem', 'event_entry_line_holds', 'event_sync_entry_line', 'event_entry_line_people', 'event_set_entry_days', 'event_vip_from_foc', 'trg_event_upgrade_follow', 'trg_event_one_entry', 'trg_event_entry_line', 'trg_event_entry_total', 'trg_event_entry_options', 'trg_event_entry_option_kept', 'event_entry', 'event_standard_guests')) then
    raise exception '561: it is in already. Nothing was changed.'; end if;
  if to_regclass('public.event_vip_limits') is null then raise exception '561: 560 is not in. Nothing was changed.'; end if;
  for i in 1 .. cardinality(c_known) by 2 loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_known[i]))) is distinct from c_known[i + 1] then
      raise exception '561: public.% is not the one this was tested with. Nothing was changed.', c_known[i]; end if;
  end loop;
end $guard$;

create table public.event_paid_entry (
  event_id           uuid primary key references public.events(id) on delete cascade,
  standard_option_id uuid not null unique references public.event_ticket_options(id),
  upgrade_option_id  uuid not null unique references public.event_ticket_options(id),
  created_at         timestamptz not null default now(),
  constraint event_paid_entry_two_tickets check (standard_option_id <> upgrade_option_id)
);
comment on table public.event_paid_entry is
  '561: an event whose entry is paid at the counter: its Standard ticket (once per person, any or all days) and the ticket that upgrades a paid Standard to VIP. Its VIP ticket is the one in event_web_settings. No row: an event as before. Read through event_entry.';
alter table public.event_paid_entry enable row level security;
revoke all on table public.event_paid_entry from public, anon, authenticated;

create function public.event_price_text(p_price numeric) returns text
language sql immutable parallel safe set search_path to 'public', 'pg_temp' as $function$
  -- 561: S$10, S$84, S$9.50
  select 'S$' || regexp_replace(to_char(p_price, 'FM9999999990.00'), '\.00$', '')
$function$;

create function public.event_invoice_label(p_invoice_id uuid) returns text
language sql stable security definer set search_path to 'public', 'pg_temp' as $function$
  -- 561: an invoice's number, for whoever may see its store (the event's guest list hides the others' too).
  select coalesce((select case when auth.uid() is null or public.user_has_store_access(i.store_id) then i.invoice_no else 'an invoice of another store' end
                     from public.invoices i where i.id = p_invoice_id), 'an invoice')
$function$;

create function public.event_guest_phones(p_phone text, p_customer_id uuid) returns text[]
language sql stable security definer set search_path to 'public', 'pg_temp' as $function$
  -- 561: the phones a guest can be known by: the one typed for them, and their customer record's.
  select array_remove(array[public.normalize_customer_phone(p_phone),
    (select public.normalize_customer_phone(c.phone) from public.customers c where c.id = p_customer_id)], null)
$function$;

create function public.event_phone_end(p_phone text) returns text
language sql immutable parallel safe set search_path to 'public', 'pg_temp' as $function$
  -- 561: a phone's last seven digits, the same however it is written: a quick first look, so that only the few that fit
  -- are read by the phone rules (normalize_customer_phone), which take many times as long.
  select right(regexp_replace(p_phone, '[^0-9]', '', 'g'), 7)
$function$;

create function public.event_same_person(p_name text, p_phones text[], p_customer_id uuid, q_name text, q_phones text[], q_customer_id uuid)
returns boolean language sql immutable parallel safe set search_path to 'public', 'pg_temp' as $function$
  -- 561: whether two entries of an event with paid entry are one person: the same customer record, or the same phone
  -- and the same name (its words in any order, as the website compares them). A note in brackets is part of the name,
  -- as in the VIP limit's count (560): "Kim Tan" and "Kim Tan (friend)" on one phone are two people.
  select case
    when p_customer_id = q_customer_id then true
    when not coalesce(p_phones && q_phones, false) then false
    when p_name ~ '[()]' or q_name ~ '[()]' then
      (select array_agg(w order by w) from unnest(public.customer_name_words(translate(p_name, '()', '  '))) w)
      is not distinct from (select array_agg(w order by w) from unnest(public.customer_name_words(translate(q_name, '()', '  '))) w)
    else public.normalize_customer_match_name(p_name) = public.normalize_customer_match_name(q_name)
         or public.customer_names_match(p_name, q_name) end
$function$;

create function public.event_ticket_held(p_event_id uuid, p_name text, p_phone_norm text, p_customer_id uuid) returns uuid
language plpgsql stable security definer set search_path to 'public', 'pg_temp' as $function$
begin
  -- 561: the ticket sold at the counter (Standard or VIP) that this person already has for an event with paid entry.
  -- Null: none, or the event has no paid entry. A website person's own VIP is not one of these.
  if not exists (select 1 from public.event_paid_entry r where r.event_id = p_event_id) then return null; end if;
  return (select g.id from public.event_guests g left join public.customers c on c.id = g.customer_id
           where g.event_id = p_event_id and g.source = 'ticket' and g.status = 'registered'
             and not exists (select 1 from public.event_registration_people p where p.vip_guest_id = g.id)
             and case when g.customer_id = p_customer_id or public.event_phone_end(p_phone_norm) in (public.event_phone_end(g.phone), public.event_phone_end(c.phone))
                      then public.event_same_person(p_name, array_remove(array[p_phone_norm], null), p_customer_id,
                                                    g.name, public.event_guest_phones(g.phone, g.customer_id), g.customer_id) end
           order by g.created_at, g.id limit 1);
end $function$;

create function public.event_standard_foc(p_standard uuid) returns boolean
language sql stable security definer set search_path to 'public', 'pg_temp' as $function$
  -- 561: whether someone's Standard ticket was free (FOC), so that nothing was paid which a VIP upgrade could count. A line
  -- no longer on its invoice counts as free: one that was paid for stays while an upgrade stands on it.
  select not exists (select 1 from public.event_guests s join public.invoice_items it on it.id = s.invoice_item_id
                      where s.id = p_standard and coalesce(it.foc_quantity, 0) = 0)
$function$;

create function public.event_upgrade_problem(p_standard uuid, p_upgrade uuid default null) returns text
language plpgsql stable security definer set search_path to 'public', 'pg_temp' as $function$
declare s public.event_guests%rowtype; i public.invoices%rowtype; v_vip uuid; v_qty integer; v_value numeric; v_used integer;
begin
  -- 561: why this person's Standard ticket cannot be upgraded to VIP now; null: it can. Once per person: a ticket
  -- someone is VIP on already cannot be (p_upgrade: that VIP record itself, when it is being checked again).
  select * into s from public.event_guests where id = p_standard;
  if s.id is null or s.source <> 'ticket'
     or not exists (select 1 from public.event_paid_entry r where r.event_id = s.event_id and r.standard_option_id = s.ticket_option_id) then
    return coalesce(s.name, 'This person') || ' has no Standard ticket for this event. Choose someone who has.'; end if;
  select * into i from public.invoices where id = s.invoice_id;
  if s.status <> 'registered' then
    select v.invoice_id into v_vip from public.event_guests v where v.upgrade_of = s.id and v.status = 'registered' and v.id is distinct from p_upgrade;
    if v_vip is not null then return format('%s is VIP already (%s).', s.name, public.event_invoice_label(v_vip)); end if;
    return format('%s''s Standard ticket (%s) is cancelled or refunded, so it cannot be upgraded.', s.name, public.event_invoice_label(i.id));
  end if;
  if public.event_standard_foc(s.id) then
    return format('%s came in free (FOC, %s), so they pay the full VIP price%s: sell them the VIP ticket, under the same name and phone.', s.name,
      public.event_invoice_label(i.id), (select ' of ' || public.event_price_text(o.price) from public.event_web_settings w
                                           join public.event_ticket_options o on o.id = w.vip_option_id where w.event_id = s.event_id)); end if;
  if i.deleted_at is not null or i.status::text <> 'paid' then
    return format(case when i.status::text in ('cancellation_requested', 'refund_requested')
                       then '%s''s Standard ticket (%s) has a cancellation or refund waiting for a decision. Settle that first.'
                       else '%s''s Standard ticket (%s) is not paid in full yet. Take that payment first, then sell the VIP upgrade.' end,
                  s.name, public.event_invoice_label(i.id)); end if;
  -- After a part refund, as many people can be VIP as Standard tickets are still paid for.
  select it.quantity, coalesce(public.invoice_discounted_line_value(it.id), 0) into v_qty, v_value
    from public.invoice_items it where it.id = s.invoice_item_id;
  select count(*) into v_used from public.event_guests x join public.event_guests v on v.upgrade_of = x.id and v.status = 'registered'
   where x.invoice_item_id = s.invoice_item_id and v.id is distinct from p_upgrade;
  if v_value - public.event_ticket_line_refunded(s.invoice_item_id) < round((v_used + 1) * v_value / greatest(v_qty, 1), 2) - 0.005 then
    return format('Part of %s was refunded, so it no longer pays for %s''s Standard ticket. Correct that invoice first.',
                  public.event_invoice_label(i.id), s.name); end if;
  return null;
end $function$;

create function public.event_entry_line_holds(p_item_id uuid, p_left numeric default null) returns text
language plpgsql stable security definer set search_path to 'public', 'pg_temp' as $function$
declare v_used integer; v_names text; v_docs text; v_qty integer; v_value numeric;
begin
  -- 561: why a Standard line cannot be cancelled, refunded or taken off: people on it are VIP by an upgrade that stands
  -- on it. p_left: what would be left of the line's money (null: the whole line goes). Null: nothing holds it. A free
  -- (FOC) line holds nothing: whoever is VIP after it paid the full price.
  if exists (select 1 from public.invoice_items it where it.id = p_item_id and coalesce(it.foc_quantity, 0) > 0) then return null; end if;
  select count(*), string_agg(v.name, ', ' order by v.name), string_agg(distinct public.event_invoice_label(v.invoice_id), ', ')
    into v_used, v_names, v_docs
    from public.event_guests s join public.event_guests v on v.upgrade_of = s.id and v.status = 'registered'
   where s.invoice_item_id = p_item_id;
  if v_used = 0 then return null; end if;
  if p_left is not null then
    select it.quantity, coalesce(public.invoice_discounted_line_value(it.id), 0) into v_qty, v_value from public.invoice_items it where it.id = p_item_id;
    if p_left >= round(v_used * v_value / greatest(v_qty, 1), 2) - 0.005 then return null; end if;
  end if;
  return format('%s %s VIP by an upgrade (%s) that stands on this Standard ticket. Cancel or refund %s first, then this one.',
                v_names, case when v_used = 1 then 'is' else 'are' end, v_docs, v_docs);
end $function$;

create function public.event_sync_entry_line(p_item_id uuid, p_line jsonb) returns void
language plpgsql security definer set search_path to 'public', 'pg_temp' as $function$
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
        elsif g.id is not null and public.event_standard_foc(g.upgrade_of) then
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

create function public.event_entry_line_people(p_item_id uuid) returns jsonb
language plpgsql stable security definer set search_path to 'public', 'pg_temp' as $function$
begin
  -- 561: a Standard or upgrade line's people as the audit log keeps them, with their days.
  return coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('guest_id', g.id, 'name', g.name, 'phone', g.phone, 'upgrade_of', g.upgrade_of,
                            'days', (select jsonb_agg(d.day order by d.day) from public.event_guest_days d where d.guest_id = g.id)))
                          order by g.line_position, g.id)
                     from public.event_guests g
                    where g.invoice_item_id = p_item_id
                      and (g.status = 'registered' or g.cancelled_reason in ('Invoice cancelled or refunded', 'Ticket refunded')
                           or g.cancelled_reason like 'Upgraded to VIP%')), '[]');
end $function$;

create function public.event_set_entry_days(p_guest_id uuid, p_days jsonb) returns void
language plpgsql security definer set search_path to 'public', 'pg_temp' as $function$
declare g public.event_guests%rowtype; v_days date[];
begin
  -- 561: the days a Standard guest comes on: any of the event's, one at least. A day they have checked in on stays.
  select * into g from public.event_guests where id = p_guest_id for update;
  v_days := array(select distinct (x #>> '{}')::date from jsonb_array_elements(case when jsonb_typeof(p_days) = 'array' then p_days else '[]' end) x order by 1);
  if cardinality(v_days) = 0 then raise exception 'Choose the day(s) % is coming', g.name; end if;
  if exists (select 1 from unnest(v_days) x where not exists (select 1 from public.event_days d where d.event_id = g.event_id and d.day = x)) then
    raise exception 'A chosen day is not a day of this event'; end if;
  if exists (select 1 from public.event_guest_days d where d.guest_id = g.id and d.attended_at is not null and not (d.day = any (v_days))) then
    raise exception '% has already checked in on a day being removed. Keep that day.', g.name; end if;
  delete from public.event_guest_days d where d.guest_id = g.id and not (d.day = any (v_days));
  insert into public.event_guest_days (guest_id, day) select g.id, x from unnest(v_days) x on conflict (guest_id, day) do nothing;
end $function$;

create function public.event_vip_from_foc(p_item_id uuid) returns void
language plpgsql security definer set search_path to 'public', 'pg_temp' as $function$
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

create function public.trg_event_upgrade_follow() returns trigger
language plpgsql security definer set search_path to 'public', 'pg_temp' as $function$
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
    if s.status is distinct from 'registered' or not public.event_standard_foc(s.id) then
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
     where p.guest_id = s.id and not exists (select 1 from public.event_planning_answers q where q.guest_id = new.id);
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

create function public.trg_event_one_entry() returns trigger
language plpgsql security definer set search_path to 'public', 'pg_temp' as $function$
declare r public.event_paid_entry%rowtype; g public.event_guests%rowtype; x record; v_standard boolean; v_phones text[]; v_ends text[]; v_doc text;
begin
  -- 561: in an event with paid entry nobody pays twice: one Standard ticket per person, none for someone who is on the
  -- list already (VIP, or free on the website), and no full-price VIP for someone with a Standard ticket (they upgrade).
  -- Asked as the transaction ends, under the event's VIP lock, so two sales or a sale and a website sign-up at the
  -- same moment are answered one after the other. Two full-price VIP tickets for one person, and a VIP for someone
  -- free on the website, stay as they were.
  select * into r from public.event_paid_entry p where p.event_id = new.event_id;
  if not found then return new; end if;
  if tg_op = 'UPDATE' then
    -- Back from an upgrade that was cancelled: nothing here may stop that.
    if old.status = 'cancelled' and coalesce(old.cancelled_reason, '') like 'Upgraded to VIP%' then return new; end if;
    -- Two customer records merged into one: not a sale.
    if (new.event_id, new.source, new.status, new.name, new.phone, new.ticket_option_id)
         is not distinct from (old.event_id, old.source, old.status, old.name, old.phone, old.ticket_option_id)
       and exists (select 1 from public.customers c where c.id = old.customer_id and c.deleted_at is not null) then return new; end if;
  end if;
  perform pg_advisory_xact_lock(hashtextextended('event-vip-limit:' || new.event_id::text, 0));
  select * into g from public.event_guests q where q.id = new.id;
  if g.id is null or g.source <> 'ticket' or g.event_id <> r.event_id then return new; end if;
  v_standard := g.ticket_option_id = r.standard_option_id;
  -- A Standard ticket made VIP by correcting its own invoice is an upgrade too, with what was paid for it taken off the
  -- VIP price: for staff with access to the event only. So once anything is paid on an invoice, nobody else puts VIP on it
  -- where a Standard ticket has come off, in this correction or an earlier one, whoever either is for. VIP beside a
  -- Standard ticket that stays is a new sale; and until anything is paid a wrong ticket is put right, at the full price.
  if not v_standard and g.upgrade_of is null and not public.event_can_run(r.event_id)
     and (tg_op = 'INSERT' or old.ticket_option_id is distinct from g.ticket_option_id or (old.status <> 'registered' and g.status = 'registered')) then
    if exists (
      with h as (  -- the event's tickets on the invoice, as each correction since the first payment found them
        select v.edited_at = now() as this, t.std, t.vip from public.invoice_revisions v cross join lateral (
            select coalesce(sum((i->>'quantity')::int) filter (where o.id = r.standard_option_id), 0) as std,
                   coalesce(sum((i->>'quantity')::int) filter (where o.id not in (r.standard_option_id, r.upgrade_option_id)), 0) as vip
              from jsonb_array_elements(case jsonb_typeof(v.snapshot->'items') when 'array' then v.snapshot->'items' end) i
              join public.event_ticket_options o on o.id::text = i->>'event_ticket_option_id' and o.event_id = r.event_id) t
         where v.invoice_id = g.invoice_id and v.snapshot ? 'items'
           and v.edited_at >= (select min(p.created_at) from public.invoice_payments p where p.invoice_id = g.invoice_id))
      select 1 from h, h f  -- more Standard tickets gone since than VIP ones staff with access had put in their place
       where f.this and greatest(f.vip - h.vip, 0)
             < h.std - (select coalesce(sum(i.quantity), 0) from public.invoice_items i where i.invoice_id = g.invoice_id and i.event_ticket_option_id = r.standard_option_id)) then
      raise exception 'Only staff with access to this event can turn a paid Standard ticket into VIP. Ask one of them to do it.' using errcode = '42501'; end if;
  end if;
  if g.status <> 'registered' then return new; end if;
  v_phones := public.event_guest_phones(g.phone, g.customer_id);
  v_ends := array(select public.event_phone_end(y) from unnest(v_phones) y);
  for x in select q.id, q.name, q.source, q.invoice_id, q.upgrade_of, q.ticket_option_id = r.standard_option_id as standard,
                  exists (select 1 from public.event_registration_people p where p.free_guest_id = q.id) as website
             from public.event_guests q left join public.customers c on c.id = q.customer_id
            where q.event_id = r.event_id and q.status = 'registered' and q.id <> g.id
              and (v_standard or (q.source = 'ticket' and (q.ticket_option_id = r.standard_option_id or g.upgrade_of is not null or q.upgrade_of is not null)))
              and case when q.customer_id = g.customer_id or public.event_phone_end(q.phone) = any (v_ends) or public.event_phone_end(c.phone) = any (v_ends)
                       then public.event_same_person(g.name, v_phones, g.customer_id, q.name, public.event_guest_phones(q.phone, q.customer_id), q.customer_id) end
            order by q.source desc, q.created_at, q.id loop
    v_doc := public.event_invoice_label(x.invoice_id);
    if x.source = 'free' then
      raise exception '% is on the guest list already%. No ticket was sold. If they should pay, cancel that free entry on the event''s Guests page first, then sell the ticket.',
        x.name, case when x.website then ': they signed up free on the website' else ' as a free guest' end;
    elsif x.invoice_id = g.invoice_id then
      raise exception '% is named twice on this invoice. One ticket covers one person for every day. For two people with one name, add a note to one of them, such as "(son)".', g.name;
    elsif v_standard and x.standard then
      raise exception '% has a Standard ticket already (%). It is paid once for all the days: to change their days, open them on the event''s Guests page.', x.name, v_doc;
    elsif v_standard then
      raise exception '% is VIP already (%). VIP covers every day, so they need no Standard ticket.', x.name, v_doc;
    elsif x.standard and public.event_standard_foc(x.id) then
      raise exception '% is on the guest list already, by a free (FOC) Standard ticket (%). Cancel that one first.', x.name, v_doc;
    elsif x.standard then
      raise exception '% has a Standard ticket already (%). Sell the VIP upgrade (%) instead of the full VIP ticket, once that Standard ticket is paid.%', x.name, v_doc,
        (select public.event_price_text(o.price) from public.event_ticket_options o where o.id = r.upgrade_option_id),
        case when auth.uid() is null or public.event_can_run(r.event_id) then '' else ' Staff with access to this event do that: ask one of them.' end;
    else
      raise exception '% is VIP already (%).', x.name, v_doc;
    end if;
  end loop;
  return new;
end $function$;

create function public.trg_event_entry_line() returns trigger
language plpgsql security definer set search_path to 'public', 'pg_temp' as $function$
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

create function public.trg_event_entry_total() returns trigger
language plpgsql security definer set search_path to 'public', 'pg_temp' as $function$
declare v_name text;
begin
  -- 561: an invoice discount is shared by all of an invoice's lines, so one on an invoice with a Standard or upgrade
  -- ticket would discount the ticket. Asked as the transaction ends, when the invoice's figures are final.
  select o.name into v_name
    from public.invoice_items it join public.event_paid_entry r on it.event_ticket_option_id in (r.standard_option_id, r.upgrade_option_id)
    join public.event_ticket_options o on o.id = it.event_ticket_option_id
   where it.invoice_id = new.id and coalesce(public.invoice_discounted_line_value(it.id), 0) < it.line_total - 0.005 limit 1;
  if v_name is not null then
    raise exception 'The "%" ticket takes no discount, and a discount on the whole invoice would include it. Put the ticket on an invoice of its own, or take the discount off.', v_name; end if;
  return new;
end $function$;

create function public.trg_event_entry_options() returns trigger
language plpgsql security definer set search_path to 'public', 'pg_temp' as $function$
declare r public.event_paid_entry%rowtype; s public.event_ticket_options%rowtype; u public.event_ticket_options%rowtype; v public.event_ticket_options%rowtype;
begin
  -- 561: an event's three tickets fit together, whichever is changed: the upgrade costs the VIP price less the Standard
  -- price, so whoever upgrades has paid the VIP price in all; and the website's VIP ticket is neither of the other two.
  select * into r from public.event_paid_entry p where p.event_id = new.event_id;
  if not found then return new; end if;
  select * into s from public.event_ticket_options where id = r.standard_option_id;
  select * into u from public.event_ticket_options where id = r.upgrade_option_id;
  select o.* into v from public.event_web_settings w join public.event_ticket_options o on o.id = w.vip_option_id where w.event_id = r.event_id;
  if s.event_id <> r.event_id or u.event_id <> r.event_id or v.id in (s.id, u.id) then
    raise exception 'The Standard ticket, the VIP upgrade and the VIP ticket must be three tickets of this event.'; end if;
  if s.price <= 0 or u.price <= 0 then raise exception 'The "%" and "%" tickets each need a price.', s.name, u.name; end if;
  if v.id is not null and u.price <> v.price - s.price then
    raise exception 'The "%" ticket must cost the VIP price less the "%" price: % - % = %. Change the three prices together.', u.name, s.name,
      public.event_price_text(v.price), public.event_price_text(s.price), public.event_price_text(v.price - s.price); end if;
  return new;
end $function$;

create function public.trg_event_entry_option_kept() returns trigger
language plpgsql security definer set search_path to 'public', 'pg_temp' as $function$
begin
  -- 561: an event page opened before these tickets were added would otherwise remove them when it is saved.
  if exists (select 1 from public.event_paid_entry r where old.id in (r.standard_option_id, r.upgrade_option_id))
     and exists (select 1 from public.events e where e.id = old.event_id) then
    raise exception 'The "%" ticket belongs to this event''s paid entry, so it cannot be removed. Reload the page, or take the ticket off sale instead.', old.name; end if;
  return old;
end $function$;

create function public.event_entry(p_event_id uuid) returns jsonb
language plpgsql stable security definer set search_path to 'public', 'pg_temp' as $function$
declare r public.event_paid_entry%rowtype; v_vip uuid; v_customers uuid[]; v_ends text[];
begin
  -- 561: for the event's pages: its Standard, VIP and upgrade tickets, who was upgraded from which Standard ticket, and
  -- the free website sign-ups to look at (nothing is changed or charged for them here).
  perform public.require_active_staff();
  perform public.inventory_manager_guard('stock');
  if not public.event_can_run(p_event_id) then raise exception 'You do not have access to this event' using errcode = '42501'; end if;
  select * into r from public.event_paid_entry p where p.event_id = p_event_id;
  if not found then return jsonb_build_object('paid_entry', false); end if;
  select w.vip_option_id into v_vip from public.event_web_settings w where w.event_id = p_event_id;
  -- The ticket guests' customers and phone ends, read once: only a sign-up that fits one of them is compared in full.
  select array_agg(distinct g.customer_id) filter (where g.customer_id is not null),
         array_agg(distinct public.event_phone_end(g.phone)) || array_agg(distinct public.event_phone_end(c.phone)) into v_customers, v_ends
    from public.event_guests g left join public.customers c on c.id = g.customer_id
   where g.event_id = p_event_id and g.source = 'ticket' and g.status = 'registered';
  return jsonb_build_object('paid_entry', true,
    'standard_option_id', r.standard_option_id, 'upgrade_option_id', r.upgrade_option_id, 'vip_option_id', v_vip,
    'standard_price', (select o.price from public.event_ticket_options o where o.id = r.standard_option_id),
    'upgrade_price', (select o.price from public.event_ticket_options o where o.id = r.upgrade_option_id),
    'vip_price', (select o.price from public.event_ticket_options o where o.id = v_vip),
    'standard_on_sale', (select o.is_active and e.is_active from public.event_ticket_options o join public.events e on e.id = o.event_id where o.id = r.standard_option_id),
    'upgrades', coalesce((select jsonb_agg(jsonb_build_object('guest_id', v.id, 'standard_guest_id', s.id,
                                   'standard_invoice_no', case when public.user_has_store_access(i.store_id) then i.invoice_no end, 'standard_paid', i.status::text = 'paid',
                                   'standard_foc', public.event_standard_foc(s.id)))
                            from public.event_guests v join public.event_guests s on s.id = v.upgrade_of join public.invoices i on i.id = s.invoice_id
                           where v.event_id = p_event_id and v.status = 'registered'), '[]'::jsonb),
    -- Let in free, by FOC on their Standard ticket.
    'foc', coalesce((select jsonb_agg(g.id order by g.created_at, g.id) from public.event_guests g join public.invoice_items it on it.id = g.invoice_item_id
                      where g.event_id = p_event_id and g.status = 'registered' and g.ticket_option_id = r.standard_option_id and it.foc_quantity > 0), '[]'::jsonb),
    -- Signed up free on the website and still on the list. ticket: the same person also has a ticket sold at the counter.
    'web_free', coalesce((select jsonb_agg(jsonb_build_object('guest_id', g.id, 'signed_up_at', coalesce(rg.submitted_at, p.created_at),
                                   'ticket_guest_id', case when p.customer_id = any (v_customers) or public.event_phone_end(p.phone_norm) = any (v_ends)
                                                           then public.event_ticket_held(p_event_id, p.full_name, p.phone_norm, p.customer_id) end) order by p.created_at, p.id)
                            from public.event_registration_people p join public.event_guests g on g.id = p.free_guest_id
                            join public.event_registrations rg on rg.id = p.registration_ref
                           where p.event_id = p_event_id and not p.is_test and g.status = 'registered' and g.source = 'free'), '[]'::jsonb),
    -- Signed up on the website while holding a ticket: not registered again. The days they chose there.
    'web_again', coalesce((select jsonb_agg(jsonb_build_object('guest_id', a.record_id, 'at', a.created_at, 'days', a.new_data->'days') order by a.created_at)
                             from public.event_guests g join public.audit_logs a on a.record_id = g.id and a.table_name = 'event_guests' and a.action = 'event_web_sign_up_has_ticket'
                            where g.event_id = p_event_id and g.source = 'ticket'), '[]'::jsonb));
end $function$;

create function public.event_standard_guests(p_event_id uuid, p_customer_id uuid default null, p_search text default null) returns jsonb
language plpgsql stable security definer set search_path to 'public', 'pg_temp' as $function$
declare v_search text := lower(btrim(coalesce(p_search, ''))); v_digits text := regexp_replace(coalesce(p_search, ''), '\D', '', 'g'); v_rows jsonb;
begin
  -- 561: the Standard tickets to choose a VIP upgrade for, the invoice customer's own first, 50 at most. For staff with
  -- access to the event, as its guest list is; nobody else is told of any, whoever they ask about.
  perform public.require_active_staff();
  perform public.inventory_manager_guard('invoice');
  if not public.event_can_run(p_event_id) then
    raise exception 'Only staff with access to this event can sell or change its VIP upgrades. Ask one of them to do it.' using errcode = '42501'; end if;
  select coalesce(jsonb_agg(to_jsonb(t) order by t.n), '[]') into v_rows from (
    select row_number() over (order by (g.customer_id = p_customer_id or i.customer_id = p_customer_id) is true desc, lower(g.name), g.id) as n,
           g.id as guest_id, g.name, g.phone, g.customer_id, public.event_invoice_label(g.invoice_id) as invoice_no,
           public.event_upgrade_problem(g.id) as problem
      from public.event_paid_entry r
      join public.event_guests g on g.event_id = r.event_id and g.ticket_option_id = r.standard_option_id and g.source = 'ticket' and g.status = 'registered'
      join public.invoices i on i.id = g.invoice_id
     where r.event_id = p_event_id
       and (v_search = '' or position(v_search in lower(g.name)) > 0 or position(v_search in lower(i.invoice_no)) > 0
            or (length(v_digits) >= 3 and position(v_digits in regexp_replace(coalesce(g.phone, ''), '\D', '', 'g')) > 0))
     order by n limit 51) t;
  return jsonb_build_object('guests', (select coalesce(jsonb_agg(x - 'n' order by k), '[]') from jsonb_array_elements(v_rows) with ordinality y(x, k) where k <= 50),
                            'more', jsonb_array_length(v_rows) > 50);
end $function$;

revoke all on function public.event_price_text(numeric) from public, anon, authenticated;
revoke all on function public.event_invoice_label(uuid) from public, anon, authenticated;
revoke all on function public.event_guest_phones(text,uuid) from public, anon, authenticated;
revoke all on function public.event_phone_end(text) from public, anon, authenticated;
revoke all on function public.event_same_person(text,text[],uuid,text,text[],uuid) from public, anon, authenticated;
revoke all on function public.event_ticket_held(uuid,text,text,uuid) from public, anon, authenticated;
revoke all on function public.event_standard_foc(uuid) from public, anon, authenticated;
revoke all on function public.event_upgrade_problem(uuid,uuid) from public, anon, authenticated;
revoke all on function public.event_entry_line_holds(uuid,numeric) from public, anon, authenticated;
revoke all on function public.event_sync_entry_line(uuid,jsonb) from public, anon, authenticated;
revoke all on function public.event_entry_line_people(uuid) from public, anon, authenticated;
revoke all on function public.event_set_entry_days(uuid,jsonb) from public, anon, authenticated;
revoke all on function public.event_vip_from_foc(uuid) from public, anon, authenticated;
revoke all on function public.trg_event_upgrade_follow() from public, anon, authenticated;
revoke all on function public.trg_event_one_entry() from public, anon, authenticated;
revoke all on function public.trg_event_entry_line() from public, anon, authenticated;
revoke all on function public.trg_event_entry_total() from public, anon, authenticated;
revoke all on function public.trg_event_entry_options() from public, anon, authenticated;
revoke all on function public.trg_event_entry_option_kept() from public, anon, authenticated;
revoke all on function public.event_entry(uuid) from public, anon, authenticated;
revoke all on function public.event_standard_guests(uuid,uuid,text) from public, anon, authenticated;
grant execute on function public.event_entry(uuid) to authenticated, service_role;
grant execute on function public.event_standard_guests(uuid,uuid,text) to authenticated, service_role;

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
        update public.event_guests
           set name = btrim(a->>'name'), phone = nullif(btrim(coalesce(a->>'phone', '')), ''),
               customer_id = nullif(a->>'customer_id', '')::uuid,
               event_id = o.event_id, ticket_option_id = o.id, line_position = k,
               status = 'registered', cancelled_reason = null, cancelled_at = null,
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

CREATE OR REPLACE FUNCTION public.event_vip_count(p_event_id uuid, p_order uuid DEFAULT NULL::uuid, OUT on_list integer, OUT paid integer, OUT people integer)
 RETURNS record
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 560: an event's VIP people, each counted once:
  --   on_list: on its guest list with a ticket, any of the event's tickets, whatever days it covers (an invoice not
  --            paid in full yet included: it has the place until it is cancelled);
  --   paid:    and those on website orders waiting for their invoices (recorded, needs review);
  --   people:  and those on checkouts still open (pending and not run out), who have a place while they pay.
  -- 561: a Standard ticket (event_paid_entry) is not VIP. Someone upgraded from one is, once: their Standard record is
  -- put aside (cancelled) while the upgrade stands.
  -- Not counted: free registrations, cancelled or refunded tickets, orders dismissed, refused or run out, test orders.
  -- Two records are one person when the name is the same (its words, in any order) and so is the customer, or, where
  -- one of them has no customer, the phone. Otherwise, and for two seats on one invoice or one order, they are two, so
  -- that the limit is never passed on a guess. A note in brackets is part of the name here (customer_name_words leaves
  -- it out): "Kim Tan" and "Kim Tan (friend)" on one phone are two people.
  -- With p_order (its invoices are being made): that order, and of the others only those ahead of it. An order has its
  -- place from when it was opened; one paid after its checkout ran out, from when the payment came.
  with o as (
    select x.id, x.quantity, case when x.status = 'pending' then 2 else 1 end as lvl,
           case when x.paid_at > x.expires_at then x.paid_received_at else x.created_at end as since
      from public.event_vip_orders x
     where x.event_id = p_event_id and not x.is_test
       and (x.status in ('recorded', 'needs_review') or (x.status = 'pending' and x.expires_at > now()))
  ), held as (
    select o.id, o.quantity, o.lvl from o
     where p_order is null or o.id = p_order
        or exists (select 1 from o me where me.id = p_order and (o.since, o.id) < (me.since, me.id))
  ), seat as (
    select 0 as lvl, 'i' || coalesce(g.invoice_id, g.id)::text as bought, 'g' || g.id::text as own,
           g.name, g.customer_id::text as customer, public.normalize_customer_phone(g.phone) as phone
      from public.event_guests g
     where g.event_id = p_event_id and g.source = 'ticket' and g.status = 'registered'
       and not exists (select 1 from public.event_paid_entry r where r.standard_option_id = g.ticket_option_id)  -- 561
    union all
    select h.lvl, 'o' || h.id::text, 'p' || p.id::text, p.full_name, p.customer_id::text, p.phone_norm
      from held h
      join public.event_vip_order_people op on op.order_ref = h.id
      join public.event_registration_people p on p.id = op.person_id
    union all  -- a seat paid for whose VIP link was nobody's: still a place
    select h.lvl, 'o' || h.id::text, 'x' || h.id::text || ':' || n, null, null, null
      from held h
      cross join lateral generate_series(
        1 + (select count(*) from public.event_vip_order_people op where op.order_ref = h.id), h.quantity) n
  ), named as (
    select s.*, (select string_agg(w, ' ' order by w) from unnest(public.customer_name_words(translate(s.name, '()', '  '))) w) as words from seat s
  ), known as (
    select n.lvl, n.bought,
           case when n.words is null then n.own
                else n.words || '|' || coalesce(n.customer, case when n.phone is not null then min(n.customer) over (partition by n.words, n.phone) end,
                                                n.phone, n.own) end as who
      from named n
  ), seats as (
    select k.who, k.bought, k.lvl, count(*) as n from known k group by k.who, k.bought, k.lvl
  ), person as (
    select s.who, max(s.n) filter (where s.lvl = 0) as l0, max(s.n) filter (where s.lvl <= 1) as l1, max(s.n) as l2
      from seats s group by s.who
  )
  select coalesce(sum(l0), 0)::integer, coalesce(sum(l1), 0)::integer, coalesce(sum(l2), 0)::integer from person
$function$;

CREATE OR REPLACE FUNCTION public.trg_event_vip_limit()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_limit integer; c record; v_before integer[]; v_full text; v_key text;
begin
  -- 560: an event's VIP limit, for every way someone gets a ticket: a sale, a correction, people added, a ticket moved
  -- from another event, an invoice reopened, a website order's invoices. An event without a limit: nothing.
  select l.people_limit into v_limit from public.event_vip_limits l where l.event_id = new.event_id;
  if v_limit is null then return new; end if;
  -- 561: a Standard ticket takes no VIP place (one changed from or to it is looked at as before).
  if exists (select 1 from public.event_paid_entry r where r.standard_option_id = new.ticket_option_id)
     and (tg_op = 'INSERT' or old.ticket_option_id is not distinct from new.ticket_option_id) then return new; end if;
  v_key := 'energia.vip_before_' || replace(new.event_id::text, '-', '');
  if tg_when = 'BEFORE' then
    -- The VIP people, and the limit, before this transaction's first change to the event's tickets.
    if coalesce(current_setting(v_key, true), '') = '' then
      select * into c from public.event_vip_count(new.event_id);
      perform set_config(v_key, c.on_list || ',' || c.people || ',' || v_limit, true); end if;
    return new;
  end if;
  -- As the transaction ends (event_vip_make_invoices runs it sooner), one at a time:
  --   * the VIP people on the guest list never pass the limit, whatever else changed while this ran (someone cancelled and
  --     the limit lowered while an invoice was being reopened);
  --   * nor, with the website payments and checkouts that hold a place, does a change take them past it. One that adds
  --     nobody (a name or phone put right, one person in place of another) is taken all the same, also while payments
  --     waiting hold more places than there are: what there was before is compared, unless the limit was lowered since.
  perform pg_advisory_xact_lock(hashtextextended('event-vip-limit:' || new.event_id::text, 0));
  select l.people_limit into v_limit from public.event_vip_limits l where l.event_id = new.event_id;
  if v_limit is null then return new; end if;
  if public.event_vip_paid_order_open(new.event_id) then
    v_full := public.event_vip_order_full(current_setting('energia.paid_vip_order', true)::uuid);
    if v_full is not null then raise exception 'EVENT_VIP_REVIEW: %', v_full; end if;
    perform set_config(v_key, '', true);  -- its people have their places: what follows in this transaction starts from here
    return new;
  end if;
  select * into c from public.event_vip_count(new.event_id);
  v_before := string_to_array(nullif(current_setting(v_key, true), ''), ',')::integer[];
  if c.on_list > v_limit
     or (c.people > v_limit and (c.on_list > coalesce(v_before[1], 0) or c.people > coalesce(v_before[2], 0) or v_limit < v_before[3])) then
    raise exception '%', format('VIP is full: "%s" takes %s VIP people in all, and this would make %s%s. Cancel a VIP first, or an Owner or '
      || 'Manager can raise the limit on the event''s page.', (select e.name from public.events e where e.id = new.event_id), v_limit, c.people,
      case when c.people > c.on_list then format(' (%s on the guest list, and %s on website payments or checkouts)', c.on_list, c.people - c.on_list) else '' end);
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.event_save_guest(p_guest jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_id uuid := nullif(p_guest->>'id', '')::uuid; g public.event_guests%rowtype; v_event uuid;
  v_days date[]; v_by uuid; v_old jsonb;
  v_standard boolean := false; v_was jsonb; v_now jsonb;  -- 561
begin
  perform public.inventory_manager_guard('stock');  -- 540 (security audit of 17 Nov 2026, M13; the user, 25 Nov 2026: "Stock only")
  if v_id is not null then
    select * into g from public.event_guests where id = v_id for update;
    if not found then raise exception 'Guest not found'; end if;
    v_event := g.event_id;
  else
    v_event := nullif(p_guest->>'event_id', '')::uuid;
  end if;
  if v_event is null or not exists (select 1 from public.events where id = v_event and deleted_at is null) then
    raise exception 'Event not found'; end if;
  if not public.event_can_run(v_event) then raise exception 'You do not have access to this event'; end if;
  if coalesce(btrim(p_guest->>'name'), '') = '' then raise exception 'Give the guest''s name'; end if;
  -- 561: an event with paid entry takes no free guest from staff; and a Standard ticket covers any of its days, so the
  -- days its guest comes on are changed here, with no change to the invoice.
  if v_id is null and exists (select 1 from public.event_paid_entry r where r.event_id = v_event) then
    raise exception 'Guests of this event come in with a ticket. Sell the "%" ticket (%) on an invoice: New Invoice, then Event ticket. To let someone in free, make that line FOC.',
      (select o.name from public.event_paid_entry r join public.event_ticket_options o on o.id = r.standard_option_id where r.event_id = v_event),
      (select public.event_price_text(o.price) from public.event_paid_entry r join public.event_ticket_options o on o.id = r.standard_option_id where r.event_id = v_event); end if;
  v_standard := v_id is not null and g.source = 'ticket' and p_guest ? 'days'
                and exists (select 1 from public.event_paid_entry r where r.standard_option_id = g.ticket_option_id);
  v_by := nullif(p_guest->>'registered_by', '')::uuid;
  -- 415: the registrar is checked only when it changes, so a guest whose
  -- registrar has since left can still be edited; an explicit null (Not
  -- recorded) clears it below.
  if v_by is not null and v_by is distinct from g.registered_by
     and not exists (select 1 from public.profiles p where p.id = v_by and p.is_active
                                         and p.deleted_at is null and p.role in ('owner','admin','manager','staff')) then
    raise exception 'The staff member who registered the guest was not found'; end if;
  if nullif(p_guest->>'customer_id', '') is not null
     and not exists (select 1 from public.customers where id = (p_guest->>'customer_id')::uuid and deleted_at is null) then
    raise exception 'Customer not found'; end if;

  if v_id is null or g.source = 'free' then
    v_days := array(select distinct (x #>> '{}')::date from jsonb_array_elements(coalesce(p_guest->'days', '[]')) x order by 1);
    if cardinality(v_days) = 0 then raise exception 'Choose the day(s) the guest is coming'; end if;
    if exists (select 1 from unnest(v_days) x where not exists (
                 select 1 from public.event_days d where d.event_id = v_event and d.day = x)) then
      raise exception 'A chosen day is not a day of this event'; end if;
  elsif v_standard then
    v_was := (select jsonb_agg(gd.day order by gd.day) from public.event_guest_days gd where gd.guest_id = v_id);
    v_now := (select jsonb_agg(distinct (x #>> '{}')::date order by (x #>> '{}')::date) from jsonb_array_elements(case when jsonb_typeof(p_guest->'days') = 'array' then p_guest->'days' else '[]' end) x);
    v_standard := v_now is distinct from v_was;
    if v_standard and g.status <> 'registered' then
      raise exception '%''s Standard ticket is not on the guest list now, so its days cannot change.%', g.name,
        case when g.cancelled_reason like 'Upgraded to VIP%' then ' They are VIP, which covers every day.' else '' end; end if;
  elsif p_guest ? 'days' and array(select distinct (x #>> '{}')::date from jsonb_array_elements(coalesce(p_guest->'days', '[]')) x order by 1)
        is distinct from array(select gd.day from public.event_guest_days gd where gd.guest_id = v_id order by 1) then
    raise exception 'A ticket guest''s days come from their invoice. Correct the invoice to change them.';
  end if;

  if v_id is null then
    insert into public.event_guests (event_id, name, phone, customer_id, source, registered_by, notes, created_by, updated_by)
    values (v_event, btrim(p_guest->>'name'), nullif(btrim(coalesce(p_guest->>'phone', '')), ''),
            nullif(p_guest->>'customer_id', '')::uuid, 'free', coalesce(v_by, auth.uid()),
            nullif(btrim(coalesce(p_guest->>'notes', '')), ''), auth.uid(), auth.uid())
    returning id into v_id;
    insert into public.event_guest_days (guest_id, day) select v_id, x from unnest(v_days) x;
    perform public.write_audit_ex('event_guests', v_id, 'event_guest_added', null,
      jsonb_build_object('event_id', v_event, 'days', to_jsonb(v_days)), 'events', null, null);
  else
    v_old := jsonb_build_object('name', g.name, 'phone', g.phone, 'customer_id', g.customer_id,
                                'registered_by', g.registered_by, 'notes', g.notes);
    update public.event_guests
       set name = btrim(p_guest->>'name'), phone = nullif(btrim(coalesce(p_guest->>'phone', '')), ''),
           customer_id = nullif(p_guest->>'customer_id', '')::uuid,
           registered_by = case when p_guest ? 'registered_by' then v_by else registered_by end, notes = nullif(btrim(coalesce(p_guest->>'notes', '')), ''),
           updated_at = now(), updated_by = auth.uid()
     where id = v_id;
    perform public.write_audit_ex('event_guests', v_id, 'event_guest_changed', v_old,
      (select jsonb_build_object('name', g2.name, 'phone', g2.phone, 'customer_id', g2.customer_id,
                                 'registered_by', g2.registered_by, 'notes', g2.notes)
         from public.event_guests g2 where g2.id = v_id), 'events', null, null);
    if v_standard then
      perform public.event_set_entry_days(v_id, p_guest->'days');
      perform public.write_audit_ex('event_guests', v_id, 'event_guest_days_changed', jsonb_build_object('days', v_was),
        jsonb_build_object('event_id', v_event, 'days', v_now), 'events', null, null);
    end if;
    if g.source = 'free' then
      if exists (select 1 from public.event_guest_days gd where gd.guest_id = v_id and gd.attended_at is not null
                  and not (gd.day = any(v_days))) then
        raise exception '% has already checked in on a day being removed. Keep that day.', g.name; end if;
      delete from public.event_guest_days gd where gd.guest_id = v_id and not (gd.day = any(v_days));
      insert into public.event_guest_days (guest_id, day) select v_id, x from unnest(v_days) x
      on conflict (guest_id, day) do nothing;
    end if;
  end if;

  return jsonb_build_object('guest_id', v_id,
    'over_capacity', coalesce((select jsonb_agg(jsonb_build_object('day', l.day, 'capacity', l.capacity, 'registered', l.registered) order by l.day)
                                 from public.event_day_load(v_event) l
                                where l.capacity is not null and l.registered > l.capacity
                                  and l.day in (select gd.day from public.event_guest_days gd where gd.guest_id = v_id)), '[]'));
end $function$;

CREATE OR REPLACE FUNCTION public.event_set_guest_cancelled(p_guest_id uuid, p_cancelled boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare g public.event_guests%rowtype; v_dropped date[] := '{}';
  v_p public.event_registration_people%rowtype; v_added date[] := '{}';
  v_ticket uuid;  -- 561
begin
  perform public.require_active_staff();
  if p_cancelled is null then raise exception 'Say whether the guest is cancelled or restored'; end if;
  -- 561: with paid entry, putting someone back waits for a ticket being sold (the lock first, then the guest).
  perform pg_advisory_xact_lock(hashtextextended('event-vip-limit:' || q.event_id::text, 0))
     from public.event_guests q join public.event_paid_entry r on r.event_id = q.event_id where q.id = p_guest_id and not p_cancelled;
  select * into g from public.event_guests where id = p_guest_id for update;
  if not found then raise exception 'Guest not found'; end if;
  if not public.event_can_run(g.event_id) then raise exception 'You do not have access to this event'; end if;
  if g.source <> 'free' then
    raise exception 'A ticket guest comes from an invoice. Cancel or correct the invoice to remove them.'; end if;
  -- 561: an event with paid entry has no free entry from staff: only someone who signed up free on the website is put
  -- back, and not while they have a ticket.
  if not p_cancelled and g.status = 'cancelled' and exists (select 1 from public.event_paid_entry r where r.event_id = g.event_id) then
    if not exists (select 1 from public.event_registration_people p where p.free_guest_id = g.id) then
      raise exception 'Guests of this event come in with a ticket. Sell % one on an invoice: New Invoice, then Event ticket. To let them in free, make that line FOC.', g.name; end if;
    v_ticket := public.event_ticket_held(g.event_id, g.name, public.normalize_customer_phone(g.phone), g.customer_id);
    if v_ticket is not null then
      raise exception '% has a ticket for this event (%), so they are on the guest list already.', g.name,
        (select public.event_invoice_label(t.invoice_id) from public.event_guests t where t.id = v_ticket); end if;
  end if;
  if p_cancelled then
    -- 415: a day someone attended stays (as event_save_guest keeps it), so a
    -- guest who has checked in is not cancelled.
    if g.status = 'registered' and exists (select 1 from public.event_guest_days gd
                                             where gd.guest_id = p_guest_id and gd.attended_at is not null) then
      raise exception '% has already checked in. Undo the check-in first if they did not come.', g.name; end if;
    update public.event_guests set status = 'cancelled', cancelled_reason = nullif(btrim(coalesce(p_reason, '')), ''),
           cancelled_at = now(), updated_at = now(), updated_by = auth.uid()
     where id = p_guest_id and status = 'registered';
  else
    -- 449 (the owner, 22 Oct 2026: "staff put them back or close it"): a
    -- website person's free guest who signed up again after being taken off
    -- the list (their hold under To match is open): putting them back (here,
    -- or "Put back on the list" there) first adds the days they asked for
    -- then that the event still has, and closes the hold.
    if g.status = 'cancelled' and coalesce(g.cancelled_reason, '') not like 'Upgraded to VIP%' then
      select * into v_p from public.event_registration_people
       where free_guest_id = p_guest_id and match <> 'closed' and not is_test
         and signed_up_again_at is not null and signed_up_again_resolved_at is null
         and signed_up_again_at >= coalesce(g.cancelled_at, '-infinity'::timestamptz)
         and not exists (select 1 from public.event_guests vg
                          where vg.id = event_registration_people.vip_guest_id and vg.status = 'registered')
       order by created_at limit 1
       for update;
      if v_p.id is not null then
        with ins as (
          insert into public.event_guest_days (guest_id, day)
          select p_guest_id, a.d from unnest(v_p.signed_up_again_days) a(d)
           where exists (select 1 from public.event_days ed where ed.event_id = g.event_id and ed.day = a.d)
          on conflict (guest_id, day) do nothing
          returning day)
        select coalesce(array_agg(ins.day order by ins.day), '{}') into v_added from ins;
      end if;
    end if;
    if g.status = 'cancelled' then
      -- 415: a day the event no longer has is dropped; with none left, the
      -- guest stays cancelled.
      select coalesce(array_agg(gd.day order by gd.day), '{}') into v_dropped
        from public.event_guest_days gd
       where gd.guest_id = p_guest_id
         and not exists (select 1 from public.event_days d where d.event_id = g.event_id and d.day = gd.day);
      if not exists (select 1 from public.event_guest_days gd join public.event_days d on d.event_id = g.event_id and d.day = gd.day
                      where gd.guest_id = p_guest_id) then
        raise exception 'None of %''s days are still days of this event. Add them again with the right day.', g.name; end if;
      delete from public.event_guest_days gd where gd.guest_id = p_guest_id and gd.day = any(v_dropped);
    end if;
    update public.event_guests set status = 'registered', cancelled_reason = null, cancelled_at = null,
           updated_at = now(), updated_by = auth.uid()
     where id = p_guest_id and status = 'cancelled';
    if v_p.id is not null then
      update public.event_registration_people
         set days = array(select distinct d from unnest(days || v_added) d order by 1),
             signed_up_again_resolved_at = now(), updated_at = now()
       where id = v_p.id;
    end if;
  end if;
  perform public.write_audit_ex('event_guests', p_guest_id,
    case when p_cancelled then 'event_guest_cancelled' else 'event_guest_restored' end,
    jsonb_build_object('status', g.status), jsonb_build_object('event_id', g.event_id)
      || case when cardinality(v_dropped) > 0 then jsonb_build_object('days_dropped', to_jsonb(v_dropped)) else '{}'::jsonb end
      || case when v_p.id is not null then jsonb_build_object('signed_up_again', jsonb_build_object('person_id', v_p.id,
           'held_at', v_p.signed_up_again_at, 'days_asked', to_jsonb(v_p.signed_up_again_days), 'days_added', to_jsonb(v_added)))
         else '{}'::jsonb end,
    'events', nullif(btrim(coalesce(p_reason, '')), ''), null);
  -- 415: as adding a guest answers: the days of theirs now over capacity.
  return jsonb_build_object('guest_id', g.id,
    'status', (select g2.status from public.event_guests g2 where g2.id = p_guest_id),
    'days_dropped', to_jsonb(v_dropped),
    -- 449: put back after signing up again: the days they asked for then that were added
    'days_added', to_jsonb(v_added), 'signed_up_again', v_p.id is not null,
    'over_capacity', case when p_cancelled then '[]'::jsonb else
      coalesce((select jsonb_agg(jsonb_build_object('day', l.day, 'capacity', l.capacity, 'registered', l.registered) order by l.day)
                  from public.event_day_load(g.event_id) l
                 where l.capacity is not null and l.registered > l.capacity
                   and l.day in (select gd.day from public.event_guest_days gd where gd.guest_id = p_guest_id)), '[]') end);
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
     order by p2.created_at limit 1;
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
          'already_registered', true, 'vip', null);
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
          'already_registered', true, 'vip', null);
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
        elsif v_guest.id is not null and coalesce(v_guest.cancelled_reason, '') not like 'Upgraded to VIP%' then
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
          'already_registered', true, 'vip', null);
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
    if v_m->>'kind' = 'phone_and_email' and (
         exists (select 1 from public.event_guests g
                  where g.event_id = e.id and g.customer_id = (v_m->>'customer_id')::uuid)
         or exists (select 1 from public.event_registration_people p3
                     where p3.event_id = e.id and p3.is_test = v_test and p3.id <> p.id
                       and p3.customer_id = (v_m->>'customer_id')::uuid)) then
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
      perform public.event_web_add_free_guest(p.id);
    end if;
    v_rows := v_rows || jsonb_build_object('position', i, 'person_id', p.id, 'upgrade_token', p.upgrade_token,
      'days', to_jsonb(v_days), 'already_registered', false, 'vip', 'none');
  end loop;

  -- The answer never says who was matched, made, held or referred.
  v_answer := jsonb_build_object('ok', true, 'test', v_test, 'status', 'registered', 'registration_id', v_regid,
                                 'people', v_rows);
  update public.event_registrations set answer = v_answer where id = r.id;
  return v_answer;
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
begin
  select * into p from public.event_registration_people where id = p_person_id;
  if not found then return null; end if;
  select * into fg from public.event_guests where id = p.free_guest_id;
  select * into vg from public.event_guests where id = p.vip_guest_id;
  v_state := public.event_web_person_vip_state(p.id);
  v_open := public.event_web_open_state(p.event_id);
  -- The days they are coming: their VIP record's while it stands, else their
  -- free one's, else what they chose (a test registration has no record; a
  -- test person the dry run made VIP comes every day, as a live VIP record
  -- does: the review of round 7, 21 Oct 2026).
  v_days := coalesce(
    case when p.is_test and v_state = 'paid' then
      (select jsonb_agg(d.day order by d.day) from public.event_days d where d.event_id = p.event_id) end,
    (select jsonb_agg(gd.day order by gd.day) from public.event_guest_days gd
      where gd.guest_id = case when vg.status = 'registered' then vg.id else fg.id end),
    (select jsonb_agg(d order by d) from unnest(p.days) d));
  v_reason := case
    when v_state = 'paid' then 'already_vip'
    when v_state = 'pending' then 'payment_waiting'
    when p.match = 'closed'
         or (fg.id is not null and fg.status = 'cancelled' and coalesce(fg.cancelled_reason, '') not like 'Upgraded to VIP%'
             and coalesce(vg.status, 'cancelled') <> 'registered') then 'cancelled'
    when v_open->>'closed_reason' in ('website_off', 'event_deleted', 'ended') then 'closed'
    when not coalesce((v_open->>'vip_on_sale')::boolean, false) then 'vip_off_sale' end;
  -- 561: with paid entry, someone who also has a ticket sold at the counter is offered no full-price VIP here: staff
  -- upgrade their Standard ticket; with a VIP one they are VIP.
  if v_reason is null then
    v_ticket := public.event_ticket_held(p.event_id, p.full_name, p.phone_norm, p.customer_id);
    if v_ticket is not null then
      v_reason := case when exists (select 1 from public.event_guests t join public.event_paid_entry r on r.standard_option_id = t.ticket_option_id where t.id = v_ticket)
                       then 'vip_off_sale' else 'already_vip' end; end if;
  end if;
  return jsonb_build_object('person_id', p.id, 'upgrade_token', p.upgrade_token, 'first_name', p.first_name,
    'days', coalesce(v_days, '[]'::jsonb), 'vip', v_state, 'can_upgrade', v_reason is null, 'reason', v_reason);
end $function$;

CREATE OR REPLACE FUNCTION public.event_vip_person_problems(p_order uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v jsonb := '[]'; r record; v_view jsonb; v_other text; v_inv_paid boolean;
  v_ticket uuid; v_standard boolean;  -- 561
begin
  for r in select op.position, p.* from public.event_vip_order_people op
             join public.event_registration_people p on p.id = op.person_id
            where op.order_ref = p_order order by op.position loop
    v_view := public.event_web_person_view(r.id);
    -- A VIP invoice of theirs still stands: paid (already VIP), or reopened
    -- and waiting to be paid again (a second VIP is not sold over it).
    if v_view->>'vip' in ('paid', 'pending') then
      v_other := null;
      select o.order_id, i.status::text in ('paid', 'completed_foc') into v_other, v_inv_paid
        from public.event_vip_order_people op2
        join public.event_vip_orders o on o.id = op2.order_ref
        join public.invoices i on i.id = op2.invoice_id
       where op2.person_id = r.id and o.id <> p_order and o.status = 'invoiced'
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
    select o.order_id into v_other from public.event_vip_order_people op2 join public.event_vip_orders o on o.id = op2.order_ref
     where op2.person_id = r.id and o.id <> p_order
       and ((o.status = 'pending' and o.expires_at > now()) or o.status in ('recorded', 'needs_review'))
     order by o.created_at desc limit 1;
    if v_other is not null then
      v := v || jsonb_build_object('position', r.position, 'person_id', r.id, 'code', 'payment_waiting',
        'text', format('Person %s on this order has another VIP payment waiting (%s)', r.position, v_other));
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
    elsif v_view->>'reason' = 'cancelled'
          or (not r.is_test
              and exists (select 1 from public.event_guests fg
                           where fg.id = r.free_guest_id and fg.status = 'cancelled'
                             and coalesce(fg.cancelled_reason, '') not like 'Upgraded to VIP%')
              and not exists (select 1 from public.event_guests vg
                               where vg.id = r.vip_guest_id and vg.status = 'registered')) then
      v := v || jsonb_build_object('position', r.position, 'person_id', r.id, 'code', 'person_cancelled',
        'text', format('Person %s on this order is no longer registered (cancelled or closed)', r.position));
    else
      -- 561: with paid entry, someone who has a ticket sold at the counter pays no full-price VIP on top of it: a
      -- checkout is refused; a payment or transfer that comes anyway waits for a Manager.
      v_ticket := public.event_ticket_held(r.event_id, r.full_name, r.phone_norm, r.customer_id);
      if v_ticket is not null then
        v_standard := exists (select 1 from public.event_guests t join public.event_paid_entry q on q.standard_option_id = t.ticket_option_id where t.id = v_ticket);
        v := v || jsonb_build_object('position', r.position, 'person_id', r.id, 'code', case when v_standard then 'vip_off_sale' else 'already_vip' end,
          'text', case when v_standard
                       then format(case when public.event_standard_foc(v_ticket)
                                        then 'Person %s on this order has a free (FOC) Standard ticket: cancel that ticket first, then create this order''s invoice'
                                        else 'Person %s on this order has a Standard ticket already: refund this VIP payment and sell them the VIP upgrade instead' end, r.position)
                       else format('Person %s on this order is already VIP, by a ticket sold at the counter', r.position) end);
      end if;
    end if;
  end loop;
  return v;
end $function$;

CREATE OR REPLACE FUNCTION public.event_vip_refund_plan(p_invoice_id uuid, p_action text, p_lines jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare i public.invoices%rowtype; x jsonb; r jsonb; v_refund numeric; v_lines jsonb; v_later jsonb; v_tb jsonb; v_now int;
  v_later_ov jsonb; v_take int; v_held int;
  v_sum jsonb := '[]'; v_ben jsonb := '[]'; v_used text[] := '{}'; v_back text[] := '{}'; v_holder text;
  v_stands text;  -- 561
begin
  if p_action is null or p_action not in ('cancel', 'refund_full', 'refund_partial') then return '{}'::jsonb; end if;
  select * into i from public.invoices where id = p_invoice_id;
  -- 561: a Standard ticket that someone's VIP upgrade stands on: the upgrade goes first (a part refund may leave what
  -- the upgraded people's Standard tickets cost). event_ticket_guests_follow_line holds to the same.
  select string_agg(h.t, ' ') into v_stands from (
    select public.event_entry_line_holds(it.id, case when p_action = 'refund_partial' then
             coalesce(public.invoice_discounted_line_value(it.id), 0) - public.event_ticket_line_refunded(it.id)
             - coalesce((select sum((l->>'amount')::numeric) from jsonb_array_elements(case when jsonb_typeof(p_lines) = 'array' then p_lines else '[]'::jsonb end) l
                          where l->>'invoice_item_id' = it.id::text), 0) end) as t
      from public.invoice_items it join public.event_paid_entry r on r.standard_option_id = it.event_ticket_option_id
     where it.invoice_id = i.id) h;
  if v_stands is not null then
    return jsonb_build_object('summary', '[]'::jsonb, 'benefits', '[]'::jsonb, 'overrides', '[]'::jsonb,
      'blockers', jsonb_build_array(jsonb_build_object('code', 'event_upgrade_stands', 'message', v_stands))); end if;
  if not found or i.deleted_at is not null or i.status::text in ('cancelled', 'refunded')
     or not exists (select 1 from public.event_vip_invoice_items(i.id) x where x.kind = 'voucher') then
    return '{}'::jsonb; end if;
  v_lines := case when jsonb_typeof(p_lines) = 'array' then p_lines else '[]'::jsonb end;
  select coalesce(sum(coalesce((l->>'amount')::numeric, 0)), 0) into v_refund from jsonb_array_elements(v_lines) l;
  -- Once this is recorded: the VIP tickets refunded in full (the invoice
  -- owing nothing counts every one), against those refunded in full now.
  -- The trigger below reads the same.
  v_now := (public.event_vip_take_back(i.id, '[]', false)->>'full')::int;
  v_tb := public.event_vip_take_back(i.id, v_lines, v_refund > 0.005 and public.invoice_charge_total(i.id) - v_refund <= 0);
  if (v_tb->>'full')::int <= v_now then return '{}'::jsonb; end if;
  -- A VIP voucher kind given as a discount on a later invoice (round 3): not
  -- refunded in full automatically. The owner, 21 Oct 2026: an Owner or
  -- Manager may allow it, giving a reason (this override; 417's approval
  -- asks them for it and records it), or refund less; staff cannot.
  v_later := public.event_vip_used_later(i.id);
  v_later_ov := case when v_later is null then '[]'::jsonb else jsonb_build_array(jsonb_build_object('code', 'vip_voucher_used_later',
      'invoice_no', v_later->>'invoice_no',
      'message', 'A discount with the ' || (v_later->>'voucher') || ' was given' || coalesce(' to ' || (v_later->>'holder'), '')
        || ' on ' || (v_later->>'invoice_no') || ', an invoice made after this VIP invoice (' || i.invoice_no || '), so the VIP ticket '
        || 'is not refunded in full automatically. An Owner or Manager may allow the full refund, giving a reason (it is '
        || 'recorded); or refunds less, as a part refund in the Finance panel, less than the ticket (the customer then stays '
        || 'VIP and keeps the unused VIP vouchers).')) end;
  if p_action = 'cancel' then return jsonb_build_object('overrides', v_later_ov, 'blockers', '[]'::jsonb); end if;
  for x in select * from jsonb_array_elements(v_tb->'lines') loop
    for r in select * from jsonb_array_elements(x->'rows') loop
      v_take := (r->>'take')::int; v_held := (r->>'held')::int;
      if not (x->>'voucher') = any (v_back) then v_back := v_back || (x->>'voucher'); end if;
      v_sum := v_sum || to_jsonb(case when v_take = v_held and v_held = 1 then 'Take back the unused '
                                      when v_take = v_held then 'Take back the ' || v_held || ' unused '
                                      else 'Take back ' || v_take || ' of the ' || v_held || ' unused ' end
                                 || (x->>'voucher') || ' that came with VIP' || coalesce(' from ' || (r->>'holder'), '') || '.');
      v_ben := v_ben || jsonb_build_array(jsonb_build_object('kind', 'voucher', 'holder', r->>'holder', 'holder_id', r->>'customer_id',
                 'credit_removed', null, 'units_revoked', v_take, 'accounting_value', 0,
                 'line', (x->>'voucher') || ', included with VIP'));
    end loop;
    -- Used: a unit it should take back is no longer held.
    if (x->>'short')::int > 0 then
      v_used := v_used || (x->>'voucher');
      v_holder := coalesce(v_holder, x->>'user');
    end if;
  end loop;
  return jsonb_build_object('summary', v_sum, 'benefits', v_ben, 'overrides', v_later_ov ||
    case when cardinality(v_used) = 0 then '[]'::jsonb else jsonb_build_array(jsonb_build_object('code', 'vip_voucher_used',
      'message', coalesce(v_holder, 'This customer') || ' has already used the ' || array_to_string(v_used, ' and the ')
        || ' that came with VIP (' || i.invoice_no || '). '
        || case when cardinality(v_used) = 1 then 'It stays' else 'They stay' end || ' recorded as used and cannot be taken back'
        || case when cardinality(v_back) > 0 then '; only the unused ' || array_to_string(v_back, ' and the ')
                  || case when cardinality(v_back) = 1 then ' is' else ' are' end || ' taken back with this refund'
                else '' end
        || '. Give a reason to go ahead with this refund, or refund less.')) end,
    'blockers', '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.event_vip_make_invoices(p_order_id uuid, p_reviewed boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  o public.event_vip_orders%rowtype; s public.event_web_settings%rowtype; e public.events%rowtype;
  opt public.event_ticket_options%rowtype; r record; v_prev text; v_state text; v_reason text; v_method uuid;
  v_days date[]; v_items jsonb; v_inv uuid; v_inv_no text; v_total numeric; v_line uuid; v_vipg uuid; v_paid date;
  v_unmatched boolean := false; v_count integer; x uuid; v_vname text; v_foc text; v_today date := public.sg_today();
  v_full text;  -- 560
begin
  select * into o from public.event_vip_orders where id = p_order_id for update;
  if not found then raise exception 'VIP order not found'; end if;
  if o.status = 'invoiced' or o.is_test or o.status not in ('recorded', 'needs_review') then
    return jsonb_build_object('status', o.status, 'review_reason', o.review_reason,
      'invoice_nos', coalesce((select jsonb_agg(i.invoice_no order by op.position) from public.event_vip_order_people op
                                 join public.invoices i on i.id = op.invoice_id where op.order_ref = o.id), '[]'::jsonb));
  end if;
  select * into s from public.event_web_settings where event_id = o.event_id;
  select * into e from public.events where id = o.event_id;
  v_prev := current_setting('request.jwt.claim.sub', true);
  perform set_config('request.jwt.claim.sub', s.acting_profile_id::text, true);
  begin
    -- Times that do not hang together wait for a person (373), unless a
    -- Manager has looked (Create invoices).
    if not p_reviewed and o.provider = 'hitpay' and public.event_vip_time_reason(o.id) is not null then
      raise exception 'EVENT_VIP_REVIEW: %', public.event_vip_time_reason(o.id); end if;
    if not exists (select 1 from public.profiles pr where pr.id = s.acting_profile_id and pr.is_active and pr.deleted_at is null
                     and coalesce(pr.invitation_status, 'accepted') = 'accepted' and pr.role in ('owner', 'admin', 'manager'))
       or not public.user_has_store_access(s.store_id) then
      raise exception 'EVENT_VIP_REVIEW: The person who raises the website''s invoices is not an active Owner, Admin or Manager of the store'; end if;
    select * into opt from public.event_ticket_options where id = s.vip_option_id and event_id = e.id;
    select array_agg(d.day order by d.day) into v_days from public.event_days d where d.event_id = e.id;
    if opt.id is null then raise exception 'EVENT_VIP_REVIEW: The website settings have no VIP ticket'; end if;
    if opt.days_count <> coalesce(cardinality(v_days), 0) then
      raise exception 'EVENT_VIP_REVIEW: The VIP ticket does not cover every day of the event'; end if;
    foreach x in array s.vip_voucher_ids loop
      select v.name into v_vname from public.vouchers v where v.id = x and v.is_active and v.deleted_at is null;
      if v_vname is null then raise exception 'EVENT_VIP_REVIEW: A VIP voucher is no longer active'; end if;
      if not coalesce((public.voucher_price_for(s.store_id, x, true)->>'has_price')::boolean, false) then
        raise exception 'EVENT_VIP_REVIEW: "%" has no price at the store. Give it one on the Vouchers page, then Create invoices', v_vname; end if;
    end loop;
    v_method := case o.provider when 'hitpay' then s.hitpay_payment_method_id
                                when 'paynow' then s.paynow_payment_method_id else s.bank_payment_method_id end;
    if v_method is null or not exists (select 1 from public.payment_methods pm where pm.id = v_method and pm.is_active and pm.deleted_at is null) then
      raise exception 'EVENT_VIP_REVIEW: The website settings have no active % payment method',
        case o.provider when 'hitpay' then 'HitPay' when 'paynow' then 'PayNow' else 'bank transfer' end; end if;
    select count(*) into v_count from public.event_vip_order_people where order_ref = o.id;
    if v_count = 0 or v_count <> o.quantity then
      raise exception 'EVENT_VIP_REVIEW: The order''s people are not all people of this event'; end if;
    -- 560: the event's VIP limit, before any invoice is made (and again below, once their places are taken).
    v_full := public.event_vip_order_full(o.id);
    if v_full is not null then raise exception 'EVENT_VIP_REVIEW: %', v_full; end if;
    if coalesce(o.amount_paid_cents, -1) <> o.unit_amount_cents * o.quantity then
      raise exception 'EVENT_VIP_REVIEW: The invoices would be S$% but S$% was paid, so nothing was invoiced%',
        to_char(o.unit_amount_cents * o.quantity / 100.0, 'FM999990.00'), to_char(coalesce(o.amount_paid_cents, 0) / 100.0, 'FM999990.00'),
        case when o.provider in ('paynow', 'bank')
             then '. If the buyer typed the amount wrong, enter what arrived when you create the invoices; if what arrived is not '
                  || o.quantity || ' × S$' || to_char(o.unit_amount_cents / 100.0, 'FM999990.00')
                  || ', dismiss this order and send the VIP link again for the people actually paid for'
             else '' end; end if;
    for r in select op.position, p.* from public.event_vip_order_people op
               join public.event_registration_people p on p.id = op.person_id
              where op.order_ref = o.id order by op.position loop
      if r.match = 'closed' then
        raise exception 'EVENT_VIP_REVIEW: Person % on this order was closed by staff', r.position; end if;
      if r.customer_id is null or not exists (select 1 from public.customers c where c.id = r.customer_id and c.deleted_at is null) then
        v_unmatched := true;
        raise exception 'EVENT_VIP_REVIEW: Person % on this order is still to be matched to a customer (Guests, To match). It is invoiced once they are', r.position; end if;
      if exists (select 1 from public.event_vip_order_people op2 join public.event_vip_orders o2 on o2.id = op2.order_ref
                   join public.invoices i on i.id = op2.invoice_id
                  where op2.person_id = r.id and o2.id <> o.id and o2.status = 'invoiced'
                    and i.deleted_at is null and i.status::text not in ('cancelled', 'refunded')) then
        raise exception 'EVENT_VIP_REVIEW: Person % on this order is already VIP', r.position; end if;
    end loop;

    -- The money is taken: this order's VIP tickets pass the On sale check
    -- (event_ticket_line_check, 415's rule) while its invoices are made.
    perform set_config('energia.paid_vip_order', o.id::text, true);
    v_paid := least(case when o.provider = 'hitpay' then (o.paid_at at time zone 'Asia/Singapore')::date else o.paid_on end, v_today);
    v_foc := 'Included with VIP · ' || e.name;
    for r in select op.position, p.* from public.event_vip_order_people op
               join public.event_registration_people p on p.id = op.person_id
              where op.order_ref = o.id order by op.position loop
      -- One invoice per person, made out to them: the VIP ticket covering
      -- every day, and the VIP vouchers free.
      v_items := jsonb_build_array(jsonb_build_object(
          'kind', 'event_ticket', 'event_ticket_option_id', opt.id, 'quantity', 1, 'event_days', to_jsonb(v_days),
          'attendees', jsonb_build_array(jsonb_build_object('name', r.full_name, 'phone', r.phone_norm, 'customer_id', r.customer_id))))
        || coalesce((select jsonb_agg(jsonb_build_object('kind', 'voucher', 'voucher_id', vid, 'quantity', 1,
                                                         'is_foc', true, 'foc_reason', v_foc) order by n)
                       from unnest(s.vip_voucher_ids) with ordinality u(vid, n)), '[]'::jsonb);
      v_inv := public.create_invoice_with_details(s.store_id, r.customer_id, v_items, jsonb_build_object(
        'business_date', v_paid::text,
        'notes', 'Website VIP · ' || o.order_id || ' · '
                 || case o.provider when 'hitpay' then 'HitPay ' || coalesce(o.hitpay_payment_id, o.hitpay_payment_request_id)
                                    when 'paynow' then 'PayNow ref ' || coalesce(o.reference, '')
                                    else 'Bank ref ' || coalesce(o.reference, '') end
                 || ' · ' || r.position || ' of ' || o.quantity,
        'manual_discount', 0,
        'request_id', public.web_order_uuid('event-vip-invoice:' || o.order_id || ':' || r.id::text)));
      select total_amount, invoice_no into v_total, v_inv_no from public.invoices where id = v_inv;
      if v_total <> round(o.unit_amount_cents / 100.0, 2) then
        raise exception 'EVENT_VIP_REVIEW: The invoice would be S$% but S$% was paid for each person, so nothing was invoiced',
          to_char(v_total, 'FM999990.00'), to_char(o.unit_amount_cents / 100.0, 'FM999990.00'); end if;
      if v_total > 0 then
        perform public.record_invoice_payment(v_inv, jsonb_build_array(jsonb_build_object(
          'payment_method_id', v_method, 'amount', v_total,
          'reference', case when o.provider = 'hitpay' then coalesce(o.hitpay_payment_id, o.hitpay_payment_request_id) else o.reference end,
          'payment_date', v_paid)),
          public.web_order_uuid('event-vip-payment:' || o.order_id || ':' || r.id::text));
      end if;
      select ii.id into v_line from public.invoice_items ii
       where ii.invoice_id = v_inv and ii.line_kind = 'event_ticket' limit 1;
      select g.id into v_vipg from public.event_guests g where g.invoice_item_id = v_line order by g.line_position limit 1;
      -- Their free record's check-ins go onto the VIP record, which is now
      -- theirs; the free one is parked (it comes back if the VIP is cancelled).
      update public.event_guest_days vd
         set attended_at = fd.attended_at, checked_in_by = fd.checked_in_by, check_in_code = fd.check_in_code
        from public.event_guest_days fd
       where fd.guest_id = r.free_guest_id and vd.guest_id = v_vipg and vd.day = fd.day
         and fd.attended_at is not null and vd.attended_at is null;
      update public.event_guests g set notes = coalesce(g.notes, (select f.notes from public.event_guests f where f.id = r.free_guest_id))
       where g.id = v_vipg;
      perform set_config('energia.vip_guest_follow', '1', true);
      update public.event_guests
         set status = 'cancelled', cancelled_reason = 'Upgraded to VIP · ' || v_inv_no, cancelled_at = now(),
             updated_at = now(), updated_by = auth.uid()
       where id = r.free_guest_id and status = 'registered';
      perform set_config('energia.vip_guest_follow', '', true);
      update public.event_registration_people set vip_guest_id = v_vipg, updated_at = now() where id = r.id;
      update public.event_vip_order_people set invoice_id = v_inv, invoice_item_id = v_line
       where order_ref = o.id and person_id = r.id;
    end loop;
    -- 560: the VIP limit's own check (trg_event_vip_limit) runs here, not when the transaction ends: if two
    -- payments came for the last place, the second is kept for a Manager with its reason, and never lost.
    -- 561: and that nobody on it has a ticket sold at the counter (trg_event_one_entry).
    set constraints public.event_guests_vip_limit, public.event_guests_one_entry immediate;
    set constraints public.event_guests_vip_limit, public.event_guests_one_entry deferred;
    perform set_config('energia.paid_vip_order', '', true);
    update public.event_vip_orders
       set status = 'invoiced', review_reason = null, waiting_for_match = false, updated_at = now(), updated_by = auth.uid()
     where id = o.id;
  exception when others then
    get stacked diagnostics v_state = returned_sqlstate, v_reason = message_text;
    perform set_config('energia.paid_vip_order', '', true);
    perform set_config('energia.vip_guest_follow', '', true);
    -- Passing faults: the caller tries again.
    if v_state in ('23505', '40001', '40P01', '55P03', '57014', '53300') and v_reason not like 'EVENT_VIP_REVIEW:%' then
      perform set_config('request.jwt.claim.sub', coalesce(v_prev, ''), true);
      raise;
    end if;
    update public.event_vip_orders
       set status = 'needs_review', review_reason = regexp_replace(v_reason, '^EVENT_VIP_REVIEW:\s*', ''),
           waiting_for_match = v_unmatched, updated_at = now()
     where id = o.id;
  end;
  perform set_config('request.jwt.claim.sub', coalesce(v_prev, ''), true);
  select * into o from public.event_vip_orders where id = p_order_id;
  return jsonb_build_object('status', o.status, 'review_reason', o.review_reason,
    'invoice_nos', coalesce((select jsonb_agg(i.invoice_no order by op.position) from public.event_vip_order_people op
                               join public.invoices i on i.id = op.invoice_id where op.order_ref = o.id), '[]'::jsonb));
end $function$;

CREATE OR REPLACE FUNCTION public.event_vip_invoice_items(p_invoice_id uuid)
 RETURNS TABLE(invoice_item_id uuid, kind text, voucher_id uuid)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  with web as (
    select exists (select 1 from public.event_vip_order_people op where op.invoice_id = p_invoice_id) as yes),
  counter as (
    select it.id, it.line_kind::text as line_kind, it.voucher_id
      from public.invoice_items it
     where it.invoice_id = p_invoice_id
       and ((it.line_kind = 'event_ticket'
             and (exists (select 1 from public.event_web_settings s where s.vip_option_id = it.event_ticket_option_id)
                  -- 561: or the VIP upgrade of an event with paid entry
                  or exists (select 1 from public.event_paid_entry r where r.upgrade_option_id = it.event_ticket_option_id)))
            or (it.line_kind = 'voucher' and coalesce(it.is_foc, false)
                and exists (select 1 from public.invoice_items t
                              join public.event_web_settings s on s.vip_option_id = t.event_ticket_option_id
                                or s.event_id = (select r.event_id from public.event_paid_entry r where r.upgrade_option_id = t.event_ticket_option_id)  -- 561
                             where t.invoice_id = p_invoice_id and t.line_kind = 'event_ticket'
                               and it.voucher_id = any (s.vip_voucher_ids)))))
  select it.id, case when it.line_kind = 'event_ticket' then 'ticket' else 'voucher' end, it.voucher_id
    from public.invoice_items it, web
   where web.yes and it.invoice_id = p_invoice_id
     and (it.line_kind = 'event_ticket' or (it.line_kind = 'voucher' and coalesce(it.is_foc, false)))
  union all
  select c.id, case when c.line_kind = 'event_ticket' then 'ticket' else 'voucher' end, c.voucher_id
    from counter c, web
   where not web.yes and exists (select 1 from counter c2 where c2.line_kind = 'voucher')
$function$;

CREATE OR REPLACE FUNCTION public.invoice_event_guests(p_invoice_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare inv public.invoices%rowtype;
begin
  perform public.inventory_manager_guard('stock');  -- 540 (security audit of 17 Nov 2026, M13; the user, 25 Nov 2026: "Stock only")
  select * into inv from public.invoices where id = p_invoice_id;
  if not found then raise exception 'Invoice not found'; end if;
  if public.current_user_role() is null or not public.user_has_store_access(inv.store_id) then
    raise exception 'You do not have access to this invoice'; end if;
  return jsonb_build_object(
    'event', (select jsonb_build_object('event_id', m.event_id, 'event_name', e.name, 'source', m.source,
                                        'override', exists (select 1 from public.event_invoice_overrides ov where ov.invoice_id = p_invoice_id))
                from public.event_invoice_membership(array[p_invoice_id]) m join public.events e on e.id = m.event_id),
    'marked_not_event', exists (select 1 from public.event_invoice_overrides ov
                                 where ov.invoice_id = p_invoice_id and ov.event_id is null),
    'lines', coalesce((
      select jsonb_agg(jsonb_build_object(
               'invoice_item_id', ii.id, 'event_id', e.id, 'event_name', e.name,
               'option_id', o.id, 'option_name', o.name, 'days_count', o.days_count,
               'days', to_jsonb(ii.event_days),
               -- 561: 'standard' or 'upgrade' (an event with paid entry); else null
               'kind', (select case ii.event_ticket_option_id when r.standard_option_id then 'standard' when r.upgrade_option_id then 'upgrade' end
                          from public.event_paid_entry r where r.event_id = e.id),
               'event_days', (select jsonb_agg(d.day order by d.day) from public.event_days d where d.event_id = e.id),
               -- The people on the line, including those off only while the
               -- invoice is cancelled or the ticket refunded.
               'guests', coalesce((select jsonb_agg(jsonb_build_object('guest_id', g.id, 'name', g.name, 'phone', g.phone,
                                     'customer_id', g.customer_id, 'status', g.status,
                                     -- 561: the days they come on; the Standard record an upgrade stands on; and, on a
                                     -- Standard line, the upgrade someone is VIP by (they stay one of its people).
                                     'days', (select jsonb_agg(gd.day order by gd.day) from public.event_guest_days gd where gd.guest_id = g.id),
                                     'upgrade_of', g.upgrade_of,
                                     'upgraded_by', (select public.event_invoice_label(v.invoice_id) from public.event_guests v
                                                      where v.upgrade_of = g.id and v.status = 'registered')) order by g.line_position, g.created_at)
                                   from public.event_guests g where g.invoice_item_id = ii.id
                                    and (g.status = 'registered' or g.cancelled_reason in ('Invoice cancelled or refunded', 'Ticket refunded')
                                         or exists (select 1 from public.event_guests v where v.upgrade_of = g.id and v.status = 'registered'))), '[]'))
             order by ii.id)
        from public.invoice_items ii
        join public.event_ticket_options o on o.id = ii.event_ticket_option_id
        join public.events e on e.id = o.event_id
       where ii.invoice_id = p_invoice_id and ii.line_kind = 'event_ticket'), '[]'));
end $function$;

CREATE OR REPLACE FUNCTION public.event_ticket_options_for_sale(p_store_id uuid, p_business_date date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  if public.current_user_role() is null then raise exception 'No profile for current user'; end if;
  if not public.user_has_store_access(p_store_id) then raise exception 'You do not have access to this store'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'option_id', o.id, 'option_name', o.name, 'days_count', o.days_count, 'price', o.price,
             'unit_price', public.event_ticket_price(o.id, public.event_ticket_price_date(p_business_date)),
             'early_bird', e.early_bird_until is not null and public.event_ticket_price_date(p_business_date) <= e.early_bird_until,
             'early_bird_until', e.early_bird_until,
             'event_id', e.id, 'event_name', e.name,
             -- 561: in an event with paid entry, which ticket it is: 'standard', 'upgrade' or 'vip'; else null
             'kind', (select case o.id when r.standard_option_id then 'standard' when r.upgrade_option_id then 'upgrade'
                              when (select w.vip_option_id from public.event_web_settings w where w.event_id = e.id) then 'vip' end
                        from public.event_paid_entry r where r.event_id = e.id),
             'days', (select jsonb_agg(jsonb_build_object('day', l.day, 'capacity', l.capacity, 'registered', l.registered)
                                       order by l.day) from public.event_day_load(e.id) l))
           order by (select min(d.day) from public.event_days d where d.event_id = e.id), e.name, o.sort_order, o.name)
      from public.event_ticket_options o join public.events e on e.id = o.event_id
     where o.is_active and e.is_active and e.deleted_at is null
       and (select max(d.day) from public.event_days d where d.event_id = e.id) >= p_business_date
       -- 561: a VIP upgrade is offered only to staff with access to its event, who alone can sell it.
       and not exists (select 1 from public.event_paid_entry r where r.upgrade_option_id = o.id and not public.event_can_run(r.event_id))), '[]');
end $function$;

-- The triggers, in the order a sale takes these tables, so that none of them is held long.
create constraint trigger event_entry_invoice_total after insert or update of subtotal, discount_total, total_amount on public.invoices
  deferrable initially deferred for each row when (new.discount_total > 0) execute function public.trg_event_entry_total();
create trigger event_entry_line_price before insert or update on public.invoice_items
  for each row when (new.line_kind = 'event_ticket') execute function public.trg_event_entry_line();
create constraint trigger event_entry_tickets_fit after insert or update of price, event_id on public.event_ticket_options
  deferrable initially deferred for each row execute function public.trg_event_entry_options();
create trigger event_entry_option_kept before delete on public.event_ticket_options
  for each row execute function public.trg_event_entry_option_kept();
create constraint trigger event_entry_tickets_fit after insert or update of vip_option_id, event_id on public.event_web_settings
  deferrable initially deferred for each row execute function public.trg_event_entry_options();
create constraint trigger event_entry_tickets_fit after insert or update on public.event_paid_entry
  deferrable initially deferred for each row execute function public.trg_event_entry_options();

-- The January seminar's two tickets. Found by its website code and its three days, and only if there is exactly one.
do $january$
declare v_ids uuid[]; v_before jsonb; v_sort integer; v_standard uuid; v_upgrade uuid;
begin
  select array_agg(s.event_id) into v_ids
    from public.event_web_settings s join public.events e on e.id = s.event_id
   where s.code = 'JANUARY-JAN27' and e.deleted_at is null
     and (select array_agg(d.day order by d.day) from public.event_days d where d.event_id = e.id)
         = array['2027-01-02', '2027-01-03', '2027-01-04']::date[]
     and not exists (select 1 from public.web_order_channels w where w.event_id = e.id);
  if coalesce(cardinality(v_ids), 0) <> 1 then
    raise exception '561: the January seminar was not found as expected (% found). Nothing was changed.', coalesce(cardinality(v_ids), 0); end if;
  perform 1 from public.events e where e.id = v_ids[1] for update;
  if not exists (select 1 from public.event_web_settings s join public.event_ticket_options o on o.id = s.vip_option_id and o.event_id = s.event_id
                  where s.event_id = v_ids[1] and o.is_active and o.days_count = 3 and o.price = 94)
     or exists (select 1 from public.event_ticket_options o where o.event_id = v_ids[1] and lower(btrim(o.name)) in ('standard', 'vip upgrade')) then
    raise exception '561: the January seminar''s tickets are not as expected (a 3-day VIP ticket for S$94, and none named Standard or VIP upgrade). Nothing was changed.'; end if;
  v_before := public.event_summary(v_ids[1]);
  select coalesce(max(o.sort_order), 0) into v_sort from public.event_ticket_options o where o.event_id = v_ids[1];
  insert into public.event_ticket_options (event_id, name, days_count, price, is_active, sort_order) values (v_ids[1], 'Standard', 3, 10, true, v_sort + 1) returning id into v_standard;
  insert into public.event_ticket_options (event_id, name, days_count, price, is_active, sort_order) values (v_ids[1], 'VIP upgrade', 3, 84, true, v_sort + 2) returning id into v_upgrade;
  insert into public.event_paid_entry (event_id, standard_option_id, upgrade_option_id) values (v_ids[1], v_standard, v_upgrade);
  perform public.write_audit_ex('events', v_ids[1], 'event_changed', v_before, public.event_summary(v_ids[1]), 'events',
    'Paid entry: the Standard ticket (S$10) and the VIP upgrade (S$84), set up with 561 as the owner asked on 20 and 22 Dec 2026', null);
  set constraints all immediate;
  set constraints all deferred;
end $january$;

-- The guest list last of all: check-ins and sales wait for it only until this ends.
alter table public.event_guests add column upgrade_of uuid references public.event_guests(id);
comment on column public.event_guests.upgrade_of is '561: a VIP record of someone who had a Standard ticket (paid, and upgraded; or free by FOC, and the full VIP ticket): that Standard guest record, put aside while this one is on the list.';
create unique index event_guests_one_upgrade on public.event_guests (upgrade_of) where upgrade_of is not null and status = 'registered';
create trigger event_guests_upgrade_check before insert or update of status, upgrade_of on public.event_guests
  for each row when (new.upgrade_of is not null) execute function public.trg_event_upgrade_follow();
create trigger event_guests_upgrade_follow after insert or update of status, upgrade_of on public.event_guests
  for each row when (new.upgrade_of is not null) execute function public.trg_event_upgrade_follow();
create constraint trigger event_guests_one_entry after insert or update of event_id, source, status, name, phone, customer_id, ticket_option_id on public.event_guests
  deferrable initially deferred
  for each row when (new.source = 'ticket' and new.status = 'registered') execute function public.trg_event_one_entry();

do $check$
declare
  c_after constant text[] := array[
    'event_sync_ticket_line(uuid,jsonb)',           '5f170ec20b653b535cda19b97191359d',
    'event_ticket_guests_follow_line(uuid)',        '6f60e68281de6177c3ab09e4b5402d3e',
    'trg_event_ticket_line_removed()',              '459e296267ccf7c45f9d7e1a7b833223',
    'event_vip_count(uuid,uuid)',                   '04a38d3ebf7ee74ba09e7bf1f46d188e',
    'trg_event_vip_limit()',                        '19f440b13e13e4c0e8cb6b05e2816359',
    'event_save_guest(jsonb)',                      '71a590a3bc9b92836ad80bd97a1107b9',
    'event_set_guest_cancelled(uuid,boolean,text)', '0fa24b0ce33552800e70007a9b925137',
    'event_web_register(uuid,jsonb)',               '0ddf8b21dabeaf6a8420c94f2742690b',
    'event_web_person_view(uuid)',                  '54b8cadba39bf9410e2ec8e5862d11f1',
    'event_vip_person_problems(uuid)',              'a0e33f555397f274a49488032430fafb',
    'event_vip_refund_plan(uuid,text,jsonb)',       'f7a82f2364ed1bcad88c754acb550a73',
    'event_vip_make_invoices(uuid,boolean)',        '1c3a9b6179f0e1818e0f77832ff0ef98',
    'event_vip_invoice_items(uuid)',                'ad84557fb5da9f80f03f754264ec7295',
    'invoice_event_guests(uuid)',                   '025b1106faf034b9673756ad4119d4a2',
    'event_ticket_options_for_sale(uuid,date)',     '3c85d07bae911a72bf280f64375a2fcb',
    'event_price_text(numeric)',                    '1106379bf099f9f2a710d2a590e4f10f',
    'event_invoice_label(uuid)',                    '586a41748a138faa234c8a8ebaf0b311',
    'event_guest_phones(text,uuid)',                'a057cf092151fa0eef2c9459f63e5d09',
    'event_phone_end(text)',                        '66533200d8dcdbe72c89cbed09282b58',
    'event_same_person(text,text[],uuid,text,text[],uuid)','45d4f04e0f18f8e2b62ee962ca51c496',
    'event_ticket_held(uuid,text,text,uuid)',       '6c07fa5b4201a46df2e0a4b0581408dc',
    'event_standard_foc(uuid)',                     'ea6a15bbd723dd90d8e6e45dc45ceb87',
    'event_upgrade_problem(uuid,uuid)',             'e3f2eee4b19a10643dff9f49823978f5',
    'event_entry_line_holds(uuid,numeric)',         '5e9ae61e6eae8c39d8f79cc8b40a345e',
    'event_sync_entry_line(uuid,jsonb)',            '5935b495d8b9862dea90d25c8757b627',
    'event_entry_line_people(uuid)',                '8cb7ffda70b52d31cc36cf9b6f2c65de',
    'event_set_entry_days(uuid,jsonb)',             'a61c188837c7bd85cdead4bbd6661529',
    'event_vip_from_foc(uuid)',                     '20e107d54adf94dca61971839a293d1e',
    'trg_event_upgrade_follow()',                   '43e3adf6759a7113c073425f9da0d6a4',
    'trg_event_one_entry()',                        '987e1921d850d3d1c97c0a0ecf8d9373',
    'trg_event_entry_line()',                       '0fd1c8cd1d16933231f549f8286025b3',
    'trg_event_entry_total()',                      '1f5df80316efaf4b097a2ed8a004fe46',
    'trg_event_entry_options()',                    '9b91b67db3f240deda79a9ca974fed76',
    'trg_event_entry_option_kept()',                '03d6f89cb9fe1074344763ec1afe3654',
    'event_entry(uuid)',                            'c5932c7af373d311853256a7c52a9b95',
    'event_standard_guests(uuid,uuid,text)',        'fa56bf226fd85fd2bfba6f3b5b7e5880'];
  v_page boolean; v_new boolean;
begin
  for i in 1 .. cardinality(c_after) by 2 loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_after[i]))) is distinct from c_after[i + 1] then
      raise exception '561: public.% is not the tested one', c_after[i]; end if;
    v_new := split_part(c_after[i], '(', 1) in ('event_price_text', 'event_invoice_label', 'event_guest_phones', 'event_phone_end', 'event_same_person', 'event_ticket_held', 'event_standard_foc', 'event_upgrade_problem', 'event_entry_line_holds', 'event_sync_entry_line', 'event_entry_line_people', 'event_set_entry_days', 'event_vip_from_foc', 'trg_event_upgrade_follow', 'trg_event_one_entry', 'trg_event_entry_line', 'trg_event_entry_total', 'trg_event_entry_options', 'trg_event_entry_option_kept', 'event_entry', 'event_standard_guests');
    v_page := not v_new and has_function_privilege('authenticated', 'public.' || c_after[i], 'execute')
              or c_after[i] in ('event_entry(uuid)', 'event_standard_guests(uuid,uuid,text)');
    if has_function_privilege('anon', 'public.' || c_after[i], 'execute')
       or has_function_privilege('authenticated', 'public.' || c_after[i], 'execute') is distinct from v_page
       or not has_function_privilege('service_role', 'public.' || c_after[i], 'execute') then
      raise exception '561: the rights on public.% are not the tested ones', c_after[i]; end if;
  end loop;
  if exists (select 1 from unnest(array['anon', 'authenticated']) r, unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) p
              where has_table_privilege(r, 'public.event_paid_entry', p))
     or not (select c.relrowsecurity from pg_class c where c.oid = 'public.event_paid_entry'::regclass) then
    raise exception '561: the rights on event_paid_entry are not the tested ones'; end if;
  if (select count(*) from public.event_paid_entry) <> 1 then raise exception '561: more than the January seminar has paid entry'; end if;
  perform pg_notify('pgrst', 'reload schema');
end $check$;
