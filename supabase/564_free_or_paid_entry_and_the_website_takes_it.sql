-- 564_free_or_paid_entry_and_the_website_takes_it.sql
--
-- ANY EVENT'S ENTRY WITHOUT VIP CAN BE FREE OR PAID, AND ITS WEBSITE CAN TAKE THE FEE WHEN PEOPLE SIGN UP (the owner, 22 Dec 2026)
--
--   561 gave one event (the January 2027 seminar) paid entry at the counter: a Standard ticket, and a VIP upgrade for the
--   rest of the VIP price. This file makes that a setting of every event, and lets the event's website take the fee.
--
--   * The setting (event_entry_save), on the event's page: entry without VIP is free, or paid at a price; and, when paid,
--     whether the website takes it at sign-up. By an Owner, Admin or Manager with access to the event. The VIP upgrade's
--     price follows: VIP less entry. Once somebody holds one of the two tickets, or is paying for one online, the price
--     stays and so does paid entry; the website's part can be switched on and off at any time.
--   * While the website takes the fee, somebody who signs up there is not on the guest list until they have paid it, or
--     VIP: online, or by a transfer that staff confirm, as VIP is today. Then the invoice is made (a Standard ticket for the
--     days they chose, or VIP), and they are on the list. Until then they are listed on the event's page as signed up and
--     not paid. Nobody is charged by this file, and nobody's free sign-up is changed: who is on the list free stays so.
--   * Somebody who paid the entry fee on the website can become VIP there for the rest of the VIP price, once. Somebody who
--     signed up free, or was let in free (FOC), pays the full VIP price. Nobody pays twice: the checks of 560 and 561 are
--     asked for a website payment too, and money that comes for nothing waits for a Manager.
--   * A person who has not paid and signs up again is somebody new; one who did pay is told they are registered already.
--     Somebody who changes their mind before paying (Standard to VIP, HitPay to PayNow) pays the last thing they chose: the
--     checkout left open before is closed, and money that comes for it anyway waits for a Manager.
--   * An event with free entry, and one whose website does not take the fee, work as before.
--
-- CHANGED (the lines marked 564): event_web_open_state, event_web_info, event_web_person_vip_state, event_web_person_view, event_web_person,
--   event_web_register, event_web_vip_checkout, event_vip_person_problems, event_web_vip_paid,
--   event_web_vip_transfer, event_vip_make_invoices, event_web_order_answer, event_vip_dry_run,
--   event_vip_orders_list, event_web_sync, event_web_guest_extras, event_web_readiness, event_web_vip_link_request,
--   event_vip_count, event_vip_holders, trg_event_vip_guest_follow, trg_event_upgrade_follow,
--   event_registration_close, event_entry, event_registration_attach, event_registration_create_customer.
-- NEW: columns event_paid_entry.website, updated_at, updated_by; event_vip_order_people.ticket, amount_cents (what a website
--   payment buys each person, and for how much; VIP for every one there is); event_entry_save for the page, and the
--   server's own functions. No event's setting, guest, order, invoice, payment or message changes.
--
-- GO-LIVE: in ONE transaction (it refuses otherwise). It waits less than a second in all for the tables it changes, and then
--   gives up with nothing changed: run it again. It refuses, changing nothing, if it is in already, or if a function it changes or relies on is not
--   production's of 22 Dec 2026. Then the event-website function, the app, and the website. Only when the website shows
--   the price does staff tick "the website takes this payment" for an event: until then nothing is different on it.
-- STOPPING IT: untick it: the website signs people up free again. Those who paid stay on the list.
-- UNDO: scripts/events/undo-564.sql, as long as the website has sold no Standard ticket or upgrade and takes no fee.
-- TESTS: scripts/events/tests/free-or-paid-entry-564.sql, free-or-paid-entry-race-564.sh (the same moment) and
--   free-or-paid-entry-go-live-564.sh (put in and taken out).
set local lock_timeout = '240ms';
do $guard$
declare
  c_known constant text[] := array[  -- changed here, then relied on
    'event_web_open_state(uuid)',                   '86f9e3903133977e65c511f27cbe5c24',
    'event_web_info(uuid,jsonb)',                   'fb72c468dbf6bb7e372f05de484936cc',
    'event_web_person_vip_state(uuid)',             'a8722b6bfd1bd7caba56057388254a0c',
    'event_web_person_view(uuid)',                  '54b8cadba39bf9410e2ec8e5862d11f1',
    'event_web_person(uuid,jsonb)',                 '834c140591a5864bf5338706b19682bf',
    'event_web_register(uuid,jsonb)',               '0ddf8b21dabeaf6a8420c94f2742690b',
    'event_web_vip_checkout(uuid,jsonb)',           'fe81bbd17fef56fb86094a2ab630a200',
    'event_vip_person_problems(uuid)',              'a0e33f555397f274a49488032430fafb',
    'event_web_vip_paid(uuid,jsonb)',               'b0e16474c68bb80ab0af46528623b121',
    'event_web_vip_transfer(uuid,jsonb)',           '8575dadd77556b6d33d96a21882e1996',
    'event_vip_make_invoices(uuid,boolean)',        '1c3a9b6179f0e1818e0f77832ff0ef98',
    'event_web_order_answer(uuid)',                 'ec19101582cc8727b318e4c4676ab5d5',
    'event_vip_dry_run(uuid)',                      '8d7d407392abec46db8816c517f6eac6',
    'event_vip_orders_list(uuid)',                  'e6cc53375cb246b45d599709af7d21f2',
    'event_web_sync(uuid,jsonb)',                   '04a94fe40f0e0985019a2572b1575c4c',
    'event_web_guest_extras(uuid)',                 'b12e24f9faea67fe716d3c53f78eaae0',
    'event_web_readiness(uuid)',                    '4dbb91b3ead4fdbf6246ecb631e0be08',
    'event_web_vip_link_request(text,uuid,jsonb)',  '673e56356ebc96c2b2377b24076627c9',
    'event_vip_count(uuid,uuid)',                   '04a38d3ebf7ee74ba09e7bf1f46d188e',
    'event_vip_holders(uuid)',                      'ca6277e7cd0ea19ec7e3f2c90a093531',
    'trg_event_vip_guest_follow()',                 '45b6f928ec2f35e2ec4adb2ef569f7de',
    'trg_event_upgrade_follow()',                   '43e3adf6759a7113c073425f9da0d6a4',
    'event_registration_close(uuid,text)',          '2a517b8176663e01defc35cef835a2f9',
    'event_entry(uuid)',                            'c5932c7af373d311853256a7c52a9b95',
    'event_registration_attach(uuid,uuid,text)',    '04b6b9c6bb4d6d88a79dd96e81fc7b73',
    'event_registration_create_customer(uuid,text)','7e826d007f9559ec8012d2e0d39ff234',
    'event_upgrade_problem(uuid,uuid)',             'e3f2eee4b19a10643dff9f49823978f5',
    'event_standard_foc(uuid)',                     'ea6a15bbd723dd90d8e6e45dc45ceb87',
    'event_ticket_held(uuid,text,text,uuid)',       '6c07fa5b4201a46df2e0a4b0581408dc',
    'event_same_person(text,text[],uuid,text,text[],uuid)','45d4f04e0f18f8e2b62ee962ca51c496',
    'event_guest_phones(text,uuid)',                'a057cf092151fa0eef2c9459f63e5d09',
    'event_phone_end(text)',                        '66533200d8dcdbe72c89cbed09282b58',
    'event_ticket_price(uuid,date)',                'bac13afa2e2fdb49e300809bc7f95701',
    'event_price_text(numeric)',                    '1106379bf099f9f2a710d2a590e4f10f',
    'event_summary(uuid)',                          '1a01d60697d89d434327ee41a8439213',
    'event_can_run(uuid)',                          '24917177a9629a622554f7dac03365dc',
    'is_manager_or_above()',                        '9fdd2dcad6fcf13afaee1dfc0deed771',
    'event_vip_order_full(uuid)',                   '3a6bf04d8356314291cf24ea15f94f73',
    'event_vip_no_room(uuid,integer)',              'b7177abf3c99186ea883e12427f4a97d',
    'event_web_match_customer(text,text,text)',     '152f66cc65f18b4b8ef4faf947949622',
    'event_web_add_free_guest(uuid)',               '7ad9990881812b7163e24b50c7cf9c6f',
    'event_sync_ticket_line(uuid,jsonb)',           '5f170ec20b653b535cda19b97191359d',
    'create_invoice_with_details(uuid,uuid,jsonb,jsonb)','c620e1ed4182dff0852e427bb6bea9b6',
    'event_planning_anchor(uuid)',                  '08c0ac4f5dd327ac749f77a9db9fa73a',
    'event_vip_refund_plan(uuid,text,jsonb)',       'f7a82f2364ed1bcad88c754acb550a73',
    'customer_names_match(text,text)',              'ef1af52e4888cefb6037a2291f4e011d',
    'normalize_customer_match_name(text)',          '0572764712e179dc606c66f9f3dbaa03',
    'write_audit_ex(text,uuid,text,jsonb,jsonb,text,text,uuid,text,text)','6f3e0aa6b4b117c160d8c4e488bb29ed',
    'trg_event_one_entry()',                        '987e1921d850d3d1c97c0a0ecf8d9373',
    'trg_event_entry_line()',                       '0fd1c8cd1d16933231f549f8286025b3',
    'trg_event_entry_total()',                      '1f5df80316efaf4b097a2ed8a004fe46',
    'trg_event_entry_options()',                    '9b91b67db3f240deda79a9ca974fed76',
    'event_web_vip_link(uuid,uuid)',                '767cda3457d1e350c6ab2f3258d6a4d8'];
begin
  if current_setting('lock_timeout') <> '240ms' then
    raise exception '564: run it in one transaction (begin; this file; commit;). Nothing was changed.'; end if;
  if to_regclass('public.event_paid_entry') is null then raise exception '564: 561 is not in. Nothing was changed.'; end if;
  if exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace
              and p.proname in ('event_web_takes_entry', 'event_web_ticket_cents', 'event_web_place', 'event_web_person_entry', 'event_web_ticket_kind',
                 'event_web_signed_up_again', 'event_order_tickets', 'event_web_hold_checkouts', 'event_web_replace_checkouts', 'event_entry_problem',
                 'event_entry_save')) then
    raise exception '564: it is in already. Nothing was changed.'; end if;
  for i in 1 .. cardinality(c_known) by 2 loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_known[i]))) is distinct from c_known[i + 1] then
      raise exception '564: public.% is not the one this was tested with. Nothing was changed.', c_known[i]; end if;
  end loop;
end $guard$;
-- The three tables at once, in the order a payment takes them. These waits and the one for profiles (the new column that
-- points at it) are less than the second after which the database stops one of two that wait for each other: so it is always
-- this file that gives up, never a visitor.
lock table public.event_vip_orders, public.event_vip_order_people, public.event_paid_entry in access exclusive mode;

alter table public.event_paid_entry
  add column website boolean not null default false,
  add column updated_at timestamptz,
  add column updated_by uuid references public.profiles(id) on delete set null;
comment on column public.event_paid_entry.website is '564: the event''s website takes the entry fee when people sign up. False: it signs them up free.';
alter table public.event_vip_order_people
  add column ticket text not null default 'vip' constraint event_vip_order_people_ticket_check check (ticket in ('standard', 'vip', 'upgrade')),
  add column amount_cents integer constraint event_vip_order_people_amount_check check (amount_cents >= 0);
comment on column public.event_vip_order_people.ticket is '564: what the payment buys this person: standard (the entry fee), vip, or upgrade (VIP after a Standard ticket paid for on the website).';
comment on column public.event_vip_order_people.amount_cents is '564: for how much. Null (every order from before 564): the order''s unit_amount_cents, the VIP price.';
alter table public.event_vip_orders drop constraint event_vip_orders_refusal_check;
alter table public.event_vip_orders add constraint event_vip_orders_refusal_check
  check (refusal is null or refusal in ('vip_off_sale', 'closed', 'already_vip', 'payment_waiting', 'person_cancelled', 'person_not_found',
                                        'livemode_mismatch', 'id_reused', 'entry_off_sale', 'nothing_to_pay'));

create function public.event_web_takes_entry(p_event_id uuid)
 returns boolean
 language sql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
  -- 564: whether this event's website takes the entry fee (its Standard ticket) when people sign up. No: they sign up free.
  select exists (select 1 from public.event_paid_entry r where r.event_id = p_event_id and r.website)
$function$;

create function public.event_web_ticket_cents(p_event_id uuid, p_ticket text)
 returns integer
 language sql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
  -- 564: what a website payment costs one person today, in cents, by what it buys them: 'standard' (the entry fee),
  -- 'upgrade' (VIP after a paid Standard ticket) or 'vip' (its full price). Null: the event has no such ticket.
  select round(public.event_ticket_price(case p_ticket when 'standard' then r.standard_option_id when 'upgrade' then r.upgrade_option_id
                                                       else s.vip_option_id end, public.sg_today()) * 100)::integer
    from public.event_web_settings s left join public.event_paid_entry r on r.event_id = s.event_id
   where s.event_id = p_event_id
$function$;

create function public.event_web_place(p_person_id uuid)
 returns uuid
 language plpgsql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare p public.event_registration_people%rowtype; v uuid;
begin
  -- 564: the guest record by which someone who signed up on the website is on the event's list now. Null: they are not.
  -- Their own: the VIP one, else the first one (free, or the Standard ticket they paid for on the website). With paid
  -- entry, else any other record of the same person, as trg_event_one_entry compares them: a ticket sold at the counter,
  -- or one they got by signing up again.
  select * into p from public.event_registration_people where id = p_person_id;
  if p.id is null or p.is_test then return null; end if;
  select g.id into v from public.event_guests g
   where g.id in (p.vip_guest_id, p.free_guest_id) and g.status = 'registered'
   order by (g.id = p.vip_guest_id) is true desc limit 1;
  if v is not null or not exists (select 1 from public.event_paid_entry r where r.event_id = p.event_id) then return v; end if;
  return (select g.id from public.event_guests g left join public.customers c on c.id = g.customer_id
           where g.event_id = p.event_id and g.status = 'registered'
             and case when g.customer_id = p.customer_id
                           or public.event_phone_end(p.phone_norm) in (public.event_phone_end(g.phone), public.event_phone_end(c.phone))
                      then public.event_same_person(p.full_name, array_remove(array[p.phone_norm], null), p.customer_id,
                                                    g.name, public.event_guest_phones(g.phone, g.customer_id), g.customer_id) end
           order by g.source = 'ticket' desc,  -- VIP first, then Standard, then free
                    exists (select 1 from public.event_paid_entry r where r.standard_option_id = g.ticket_option_id), g.created_at, g.id
           limit 1);
end $function$;

create function public.event_web_person_entry(p_person_id uuid)
 returns text
 language plpgsql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare p public.event_registration_people%rowtype; g public.event_guests%rowtype; v_status text; v_foc boolean;
begin
  -- 564: what the place of someone who signed up on the website stands on (the contract's EntryState):
  --   free       on the list, with nothing to pay (signed up free, or let in by FOC)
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
    if g.source = 'free' then return 'free'; end if;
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

create function public.event_web_ticket_kind(p_person_id uuid)
 returns text
 language sql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
  -- 564: what VIP is for someone who signed up on the website: 'upgrade' (the rest of the VIP price) while their own
  -- Standard ticket, paid for there, can be upgraded; else 'vip', at its full price. A Standard ticket sold at the
  -- counter is upgraded by staff.
  select case when public.event_web_takes_entry(p.event_id)
                   and case when p.is_test
                            then exists (select 1 from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                                          where op.person_id = p.id and op.ticket = 'standard' and o.status = 'test' and o.test_would = 'invoiced')
                            else exists (select 1 from public.event_guests g join public.event_paid_entry r on r.standard_option_id = g.ticket_option_id
                                          where g.id = p.free_guest_id and g.status = 'registered')
                                 and public.event_upgrade_problem(p.free_guest_id) is null end
              then 'upgrade' else 'vip' end
    from public.event_registration_people p where p.id = p_person_id
$function$;

create function public.event_web_signed_up_again(p_person_id uuid)
 returns boolean
 language sql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
  -- 564: whether the same person (this phone, the same words) signed up on the website again later. Only while the entry
  -- fee was still to be paid can someone do so and be new: the later sign-up is the one that stands for them.
  select exists (select 1 from public.event_registration_people p join public.event_registration_people q
                    on q.event_id = p.event_id and q.is_test = p.is_test and q.phone_norm = p.phone_norm and q.id <> p.id
                   where p.id = p_person_id and q.match <> 'closed' and (q.created_at, q.id) > (p.created_at, p.id)
                     and (public.normalize_customer_match_name(q.full_name) = public.normalize_customer_match_name(p.full_name)
                          or public.customer_names_match(q.full_name, p.full_name)))
$function$;

create function public.event_order_tickets(p_order uuid)
 returns text
 language sql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
  -- 564: what a website order buys, in words: "2 × VIP", "1 × VIP, 2 × Standard".
  select coalesce(string_agg(t.n || ' × ' || t.name, ', ' order by t.sort), o.quantity || ' × VIP')
    from public.event_vip_orders o
    left join lateral (
      select case op.ticket when 'standard' then 'Standard' when 'upgrade' then 'VIP upgrade' else 'VIP' end as name,
             case op.ticket when 'vip' then 1 when 'upgrade' then 2 else 3 end as sort,
             -- a seat paid for whose link was nobody's is counted with the VIP ones, as in the VIP limit's count
             count(*) + case when op.ticket = 'vip' then o.quantity - (select count(*) from public.event_vip_order_people a where a.order_ref = o.id) else 0 end as n
        from public.event_vip_order_people op where op.order_ref = o.id group by op.ticket) t on true
   where o.id = p_order group by o.quantity
$function$;

create function public.event_web_hold_checkouts(p_tokens text[], p_order_id text)
 returns uuid[]
 language plpgsql
 security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare v uuid[];
begin
  -- 564: a buyer may change their mind before they pay (Standard to VIP, or a transfer instead of HitPay). Their checkouts
  -- still open are held together with the order being asked for now, always in the same order and as a HitPay payment
  -- takes them (444), so that none of them is paid while it is being replaced. The answer: the ones held. Before that, the
  -- same people's requests of the same moment (two tabs, two phones) wait for each other, so the later one sees the earlier.
  perform pg_advisory_xact_lock(hashtextextended('event-web-buyer:' || x.id, 0))
     from (select p.id from public.event_registration_people p where p.upgrade_token = any (p_tokens) order by p.id) x;
  select array_agg(distinct o.id) into v
    from public.event_registration_people p join public.event_vip_order_people op on op.person_id = p.id join public.event_vip_orders o on o.id = op.order_ref
   where p.upgrade_token = any (p_tokens) and o.status = 'pending' and o.expires_at > now() and o.order_id <> p_order_id;
  perform pg_advisory_xact_lock(hashtextextended('event-vip-order:' || x.order_id, 0))
     from (select p_order_id as order_id union select o.order_id from public.event_vip_orders o where o.id = any (v) order by 1) x;
  perform 1 from public.event_vip_orders o where o.id = any (v) order by o.id for update;
  return coalesce(v, '{}');
end $function$;

create function public.event_web_replace_checkouts(p_held uuid[], p_people uuid[], p_by text)
 returns void
 language plpgsql
 security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare c record; v_reason text := 'Checkout closed: replaced by ' || p_by;
begin
  -- 564: of the checkouts held (event_web_hold_checkouts), each one not paid whose people are all on the new order is
  -- closed, as staff close one (444): money that comes for it after all waits for a Manager. One with somebody else on it
  -- stays, and its people have a payment waiting.
  for c in
    update public.event_vip_orders o
       set status_before_dismiss = o.status, reason_before_dismiss = o.review_reason, status = 'dismissed', review_reason = v_reason,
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

create function public.event_entry_problem(p_event_id uuid)
 returns text
 language sql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
  -- 564: why an event's entry cannot be made paid yet; null: it can. The upgrade to VIP is the VIP price less the entry
  -- price, so the event's VIP ticket (chosen on its Website tab) comes first.
  select case
    when exists (select 1 from public.web_order_channels w where w.event_id = p_event_id)
      then 'This event''s tickets are sold on an older website order page, which has no entry price.'
    when o.id is null then 'Choose the event''s VIP ticket on its Website tab first: the VIP upgrade costs the VIP price less the entry price.'
    when o.days_count <> (select count(*) from public.event_days d where d.event_id = p_event_id) or o.price <= 0
      then 'The VIP ticket needs a price and must cover every day of the event first.' end
    from (select 1) x left join public.event_web_settings s on s.event_id = p_event_id
    left join public.event_ticket_options o on o.id = s.vip_option_id and o.event_id = p_event_id
$function$;

create function public.event_entry_save(p_event_id uuid, p_paid boolean, p_price numeric default null, p_website boolean default false)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare
  e public.events%rowtype; r public.event_paid_entry%rowtype; s public.event_ticket_options%rowtype; u public.event_ticket_options%rowtype;
  v_vip numeric; v_days integer; v_sort integer; v_before jsonb; v_problem text; v_sold integer; v_open integer; v_change boolean;
begin
  -- 564: an event's entry for people who are not VIP: free, or paid (once per person, for any or all of the days), and
  -- whether its website takes the fee when they sign up. Paid entry is two tickets: "Standard" at that price and "VIP
  -- upgrade" at the rest of the VIP price (561). By whoever sets up events, with access to this one.
  if not public.is_manager_or_above() then raise exception 'Only an Owner, Admin or Manager can set up events' using errcode = '42501'; end if;
  select * into e from public.events where id = p_event_id for update;
  if not found or e.deleted_at is not null then raise exception 'Event not found'; end if;
  if not public.event_can_run(e.id) then raise exception 'You do not have access to this event' using errcode = '42501'; end if;
  select * into r from public.event_paid_entry q where q.event_id = e.id for update;
  if r.event_id is null and not coalesce(p_paid, false) then return public.event_entry(e.id); end if;
  v_before := public.event_summary(e.id) || jsonb_build_object('paid_entry', r.event_id is not null, 'website_takes_entry', coalesce(r.website, false));
  if r.event_id is not null then
    select * into s from public.event_ticket_options where id = r.standard_option_id;
    select * into u from public.event_ticket_options where id = r.upgrade_option_id;
  end if;
  if coalesce(p_paid, false) then
    v_problem := public.event_entry_problem(e.id);
    if v_problem is not null then raise exception '%', v_problem; end if;
    select o.price into v_vip from public.event_web_settings w join public.event_ticket_options o on o.id = w.vip_option_id where w.event_id = e.id;
    if p_price is null or p_price <= 0 or p_price <> round(p_price, 2) then raise exception 'Give the entry price in dollars and cents, more than zero.'; end if;
    if p_price >= v_vip then raise exception 'The entry price must be less than the VIP price (%).', public.event_price_text(v_vip); end if;
  end if;
  -- While someone holds one of the two tickets, or is paying for one on the website, the price stays, and so does paid entry:
  -- nobody pays another total for VIP than was agreed, and nobody's ticket is left without its event's rules.
  v_change := r.event_id is not null and (not coalesce(p_paid, false) or s.price <> p_price or u.price <> v_vip - p_price);
  if v_change then
    perform pg_advisory_xact_lock(hashtextextended('event-vip-limit:' || e.id::text, 0));
    select count(*) into v_sold from public.event_guests g join public.invoice_items it on it.id = g.invoice_item_id
     where g.event_id = e.id and g.source = 'ticket' and (g.status = 'registered' or g.cancelled_reason like 'Upgraded to VIP%')
       and it.event_ticket_option_id in (r.standard_option_id, r.upgrade_option_id);
    select count(distinct o.id) into v_open from public.event_vip_orders o join public.event_vip_order_people op on op.order_ref = o.id
     where o.event_id = e.id and not o.is_test and op.ticket <> 'vip' and (o.status in ('recorded', 'needs_review') or (o.status = 'pending' and o.expires_at > now()));
    if v_sold > 0 then
      raise exception '% already % a "%" or "%" ticket, so the entry price stays as it is, and the entry stays paid. Cancel or refund those first.',
        case when v_sold = 1 then '1 person' else v_sold || ' people' end, case when v_sold = 1 then 'has' else 'have' end, s.name, u.name; end if;
    if v_open > 0 then
      raise exception 'The entry fee is being paid on the website, or waits on Website orders, for % order(s). Deal with those first.', v_open; end if;
  end if;
  if not coalesce(p_paid, false) then
    delete from public.event_paid_entry where event_id = e.id;
    update public.event_ticket_options set is_active = false, updated_at = now() where id in (s.id, u.id);
  else
    if coalesce(p_website, false) and not exists (select 1 from public.event_web_settings w where w.event_id = e.id) then
      raise exception 'This event has no website settings yet.'; end if;
    select count(*) into v_days from public.event_days d where d.event_id = e.id;
    if r.event_id is null then
      -- Its two tickets: those of an earlier paid entry of this event, or new ones.
      select coalesce(max(o.sort_order), 0) into v_sort from public.event_ticket_options o where o.event_id = e.id;
      select * into s from public.event_ticket_options o where o.event_id = e.id and lower(btrim(o.name)) = 'standard' for update;
      select * into u from public.event_ticket_options o where o.event_id = e.id and lower(btrim(o.name)) = 'vip upgrade' for update;
      if exists (select 1 from public.event_ticket_options o where o.id in (s.id, u.id)
                  and (exists (select 1 from public.event_web_settings w where w.vip_option_id = o.id)
                       or (exists (select 1 from public.invoice_items it where it.event_ticket_option_id = o.id)
                           and (o.days_count <> v_days or exists (select 1 from public.event_guests g where g.ticket_option_id = o.id and g.status = 'registered'))))) then
        raise exception 'This event already sells a ticket named "Standard" or "VIP upgrade" of its own. Give that ticket another name on the event''s Edit page first.'; end if;
      if s.id is null then
        insert into public.event_ticket_options (event_id, name, days_count, price, is_active, sort_order) values (e.id, 'Standard', v_days, p_price, true, v_sort + 1) returning * into s;
      else update public.event_ticket_options set days_count = v_days, price = p_price, is_active = true, updated_at = now() where id = s.id; end if;
      if u.id is null then
        insert into public.event_ticket_options (event_id, name, days_count, price, is_active, sort_order) values (e.id, 'VIP upgrade', v_days, v_vip - p_price, true, v_sort + 2) returning * into u;
      else update public.event_ticket_options set days_count = v_days, price = v_vip - p_price, is_active = true, updated_at = now() where id = u.id; end if;
      insert into public.event_paid_entry (event_id, standard_option_id, upgrade_option_id, website, updated_at, updated_by)
      values (e.id, s.id, u.id, coalesce(p_website, false), now(), auth.uid());
    else
      if v_change then
        update public.event_ticket_options set price = p_price, updated_at = now() where id = s.id;
        update public.event_ticket_options set price = v_vip - p_price, updated_at = now() where id = u.id;
      end if;
      update public.event_paid_entry set website = coalesce(p_website, false), updated_at = now(), updated_by = auth.uid() where event_id = e.id;
    end if;
  end if;
  perform public.write_audit_ex('events', e.id, 'event_changed', v_before,
    public.event_summary(e.id) || jsonb_build_object('paid_entry', coalesce(p_paid, false), 'website_takes_entry', coalesce(p_paid, false) and coalesce(p_website, false)),
    'events', case when not coalesce(p_paid, false) then 'Entry made free'
                   else format('Entry without VIP: %s, %s', public.event_price_text(p_price), case when coalesce(p_website, false) then 'taken on the website at sign-up' else 'taken at the counter' end) end, null);
  return public.event_entry(e.id);
end $function$;

revoke all on function public.event_web_takes_entry(uuid) from public, anon, authenticated;
revoke all on function public.event_web_ticket_cents(uuid,text) from public, anon, authenticated;
revoke all on function public.event_web_place(uuid) from public, anon, authenticated;
revoke all on function public.event_web_person_entry(uuid) from public, anon, authenticated;
revoke all on function public.event_web_ticket_kind(uuid) from public, anon, authenticated;
revoke all on function public.event_web_signed_up_again(uuid) from public, anon, authenticated;
revoke all on function public.event_order_tickets(uuid) from public, anon, authenticated;
revoke all on function public.event_web_hold_checkouts(text[],text) from public, anon, authenticated;
revoke all on function public.event_web_replace_checkouts(uuid[],uuid[],text) from public, anon, authenticated;
revoke all on function public.event_entry_problem(uuid) from public, anon, authenticated;
revoke all on function public.event_entry_save(uuid,boolean,numeric,boolean) from public, anon, authenticated;
grant execute on function public.event_web_takes_entry(uuid) to service_role;
grant execute on function public.event_web_ticket_cents(uuid,text) to service_role;
grant execute on function public.event_web_place(uuid) to service_role;
grant execute on function public.event_web_person_entry(uuid) to service_role;
grant execute on function public.event_web_ticket_kind(uuid) to service_role;
grant execute on function public.event_web_signed_up_again(uuid) to service_role;
grant execute on function public.event_order_tickets(uuid) to service_role;
grant execute on function public.event_web_hold_checkouts(text[],text) to service_role;
grant execute on function public.event_web_replace_checkouts(uuid[],uuid[],text) to service_role;
grant execute on function public.event_entry_problem(uuid) to service_role;
grant execute on function public.event_entry_save(uuid,boolean,numeric,boolean) to service_role;
grant execute on function public.event_entry_save(uuid,boolean,numeric,boolean) to authenticated;

CREATE OR REPLACE FUNCTION public.event_web_open_state(p_event_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  e public.events%rowtype; s public.event_web_settings%rowtype; o public.event_ticket_options%rowtype;
  v_now timestamp := now() at time zone 'Asia/Singapore';
  v_days jsonb; v_last date; v_count integer; v_open integer; v_reason text; v_sale boolean; v_full boolean := false;  -- 560
  v_paid public.event_paid_entry%rowtype; v_entry jsonb := '{}'; v_entry_sale boolean;  -- 564
begin
  -- 436: judged in Singapore. A day can be chosen until its daily end (the
  -- whole day when the event has none); the event has ended once its last
  -- day has. "Tickets on sale" off closes registration and VIP alike; the
  -- VIP ticket's own On sale closes VIP alone; mode Off closes both.
  select * into e from public.events where id = p_event_id;
  select * into s from public.event_web_settings where event_id = p_event_id;
  if s.vip_option_id is not null then
    select * into o from public.event_ticket_options where id = s.vip_option_id and event_id = p_event_id;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
           'date', d.day, 'label', 'Day ' || d.n,
           'open', v_now < d.day + coalesce(e.daily_end, time '00:00')
                           + case when e.daily_end is null then interval '1 day' else interval '0' end)
           order by d.day), '[]'::jsonb),
         max(d.day), count(*)
    into v_days, v_last, v_count
    from (select dd.day, row_number() over (order by dd.day) as n
            from public.event_days dd where dd.event_id = p_event_id) d;
  select count(*) into v_open from jsonb_array_elements(v_days) x where (x->>'open')::boolean;
  v_reason := case
    when e.id is null or e.deleted_at is not null then 'event_deleted'
    when s.event_id is null or s.mode = 'off' then 'website_off'
    when not e.is_active then 'off_sale'
    when v_open = 0 then 'ended' end;
  -- 560: VIP closes at the event's VIP limit: its VIP guests and the website payments waiting for their
  -- invoices. A checkout still open does not close it here, so that whoever holds the last place can go back
  -- and pay; anyone else is refused by event_web_vip_checkout. vip_full is for the app: no answer carries it.
  v_sale := v_reason is null and o.id is not null and o.is_active and o.days_count = v_count;
  if v_sale then
    v_full := exists (select 1 from public.event_vip_limits l cross join lateral public.event_vip_count(l.event_id) c
                       where l.event_id = p_event_id and c.paid >= l.people_limit); end if;
  -- 564: while the website takes the entry fee: what a place costs today, what VIP costs whoever has paid it, and whether
  -- each is on sale (these keys are there only then). The Standard ticket's own On sale closes signing up, not VIP for
  -- those on the list.
  select * into v_paid from public.event_paid_entry x where x.event_id = p_event_id and x.website;
  if v_paid.event_id is not null then
    v_entry_sale := v_reason is null and exists (select 1 from public.event_ticket_options t where t.id = v_paid.standard_option_id and t.is_active and t.days_count = v_count);
    v_entry := jsonb_build_object(
      'entry_price_cents', public.event_web_ticket_cents(p_event_id, 'standard'), 'entry_on_sale', v_entry_sale,
      'entry_upgrade_price_cents', public.event_web_ticket_cents(p_event_id, 'upgrade'),
      'entry_upgrade_on_sale', v_sale and not v_full
         and exists (select 1 from public.event_ticket_options t where t.id = v_paid.upgrade_option_id and t.is_active and t.days_count = v_count));
    if v_reason is null and not v_entry_sale then v_reason := 'off_sale'; end if;
  end if;
  return v_entry || jsonb_build_object(
    'closed_reason', v_reason,
    'registration_open', v_reason is null,
    'days', (select coalesce(jsonb_agg(x || jsonb_build_object('open', (x->>'open')::boolean and v_reason is null)
                                       order by x->>'date'), '[]'::jsonb)
               from jsonb_array_elements(v_days) x),
    'last_day', v_last,
    'mode', coalesce(s.mode, 'off'),
    'vip_option_id', o.id,
    'vip_price_cents', case when o.id is null then 0
                            else round(public.event_ticket_price(o.id, public.sg_today()) * 100)::integer end,
    'vip_on_sale', v_sale and not v_full, 'vip_full', v_full);
end $function$;

CREATE OR REPLACE FUNCTION public.event_web_info(p_key_id uuid, p_body jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare k public.event_web_keys%rowtype; s public.event_web_settings%rowtype; e public.events%rowtype; v jsonb;
begin
  select * into k from public.event_web_keys where id = p_key_id;
  select * into s from public.event_web_settings where event_id = k.event_id;
  select * into e from public.events where id = k.event_id;
  v := public.event_web_open_state(e.id);
  return jsonb_build_object('ok', true, 'test', k.kind = 'test', 'status', 'ok', 'event', jsonb_build_object(
    'code', s.code, 'title', e.name, 'days', v->'days',
    'daily_start', to_char(e.daily_start, 'HH24:MI'), 'daily_end', to_char(e.daily_end, 'HH24:MI'),
    'time_zone', 'Asia/Singapore', 'venue', s.venue,
    -- 436 (round 7): the talks the website asks about (null until saved: it offers the suggested
    -- list) and whether planning answers can be saved (until the event has ended).
    'talk_titles', to_jsonb(s.talk_titles), 'planning_open', public.event_web_planning_closed(e.id) is null,
    'registration_open', (v->>'registration_open')::boolean, 'closed_reason', v->'closed_reason',
    'vip', jsonb_build_object('price_cents', (v->>'vip_price_cents')::integer, 'currency', 'SGD',
                              'on_sale', (v->>'vip_on_sale')::boolean, 'covers', 'all_days'),
    -- 564: the entry fee, while the website takes it; null: signing up is free.
    'entry', case when v ? 'entry_price_cents' then jsonb_build_object('price_cents', v->'entry_price_cents', 'currency', 'SGD',
                                                                       'vip_upgrade_price_cents', v->'entry_upgrade_price_cents') end));
end $function$;

CREATE OR REPLACE FUNCTION public.event_web_person_vip_state(p_person_id uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 436: paid while their VIP invoice is paid (not deleted); pending while a
  -- payment for them waits (a checkout not expired, an order a Manager has
  -- not dealt with, or their VIP invoice reopened and not paid again yet);
  -- refunded when their VIP invoice was cancelled or refunded and nothing
  -- else holds them. A test key's dry run counts as what a live key would
  -- have done.
  -- 564: a payment for the entry fee alone (a Standard ticket) is no VIP payment. The VIP upgrade of a Standard ticket
  -- bought on the website may be sold by staff: it is their VIP record, with no website order.
  select case
    when exists (select 1 from public.event_vip_order_people op
                   join public.event_vip_orders o on o.id = op.order_ref
                   join public.invoices i on i.id = op.invoice_id
                  where op.person_id = p_person_id and o.status = 'invoiced' and op.ticket <> 'standard'
                    and i.deleted_at is null and i.status::text in ('paid', 'completed_foc'))
      or exists (select 1 from public.event_vip_order_people op
                   join public.event_vip_orders o on o.id = op.order_ref
                  where op.person_id = p_person_id and o.status = 'test' and o.test_would = 'invoiced' and op.ticket <> 'standard')
      or exists (select 1 from public.event_registration_people p join public.event_guests g on g.id = p.vip_guest_id
                   join public.invoices i on i.id = g.invoice_id
                  where p.id = p_person_id and g.upgrade_of is not null and g.status = 'registered'
                    and i.deleted_at is null and i.status::text in ('paid', 'completed_foc'))
      then 'paid'
    when exists (select 1 from public.event_vip_order_people op
                   join public.event_vip_orders o on o.id = op.order_ref
                  where op.person_id = p_person_id and op.ticket <> 'standard'
                    and ((o.status = 'pending' and o.expires_at > now())
                         or o.status in ('recorded', 'needs_review')
                         or (o.status = 'test' and o.test_would in ('recorded', 'needs_review'))))
      -- A VIP invoice reopened (or part paid) and not paid in full again.
      or exists (select 1 from public.event_vip_order_people op
                   join public.event_vip_orders o on o.id = op.order_ref
                   join public.invoices i on i.id = op.invoice_id
                  where op.person_id = p_person_id and o.status = 'invoiced' and op.ticket <> 'standard'
                    and i.deleted_at is null and i.status::text not in ('paid', 'completed_foc', 'cancelled', 'refunded'))
      or exists (select 1 from public.event_registration_people p join public.event_guests g on g.id = p.vip_guest_id
                  where p.id = p_person_id and g.upgrade_of is not null and g.status = 'registered')
      then 'pending'
    when exists (select 1 from public.event_vip_order_people op
                   join public.event_vip_orders o on o.id = op.order_ref
                  where op.person_id = p_person_id and o.status = 'invoiced' and op.ticket <> 'standard')
      or exists (select 1 from public.event_registration_people p join public.event_guests g on g.id = p.vip_guest_id
                  where p.id = p_person_id and g.upgrade_of is not null)
      then 'refunded'
    else 'none' end
$function$;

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
  -- The days they are coming: their VIP record's while it stands, else their
  -- free one's, else what they chose (a test registration has no record; a
  -- test person the dry run made VIP comes every day, as a live VIP record
  -- does: the review of round 7, 21 Oct 2026).
  v_days := coalesce(
    case when p.is_test and v_state = 'paid' then
      (select jsonb_agg(d.day order by d.day) from public.event_days d where d.event_id = p.event_id) end,
    (select jsonb_agg(gd.day order by gd.day) from public.event_guest_days gd
      where gd.guest_id = case when v_pay or v_place.id is not null then v_place.id  -- 564
                               when vg.status = 'registered' then vg.id else fg.id end),
    (select jsonb_agg(d order by d) from unnest(p.days) d));
  v_reason := case
    when v_state = 'paid' then 'already_vip'
    when v_state = 'pending' or (v_pay and v_entry = 'pending')  -- 564: or for the entry fee
         or exists (select 1 from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                     where op.person_id = p.id and op.ticket = 'standard' and ((o.status = 'pending' and o.expires_at > now()) or o.status in ('recorded', 'needs_review'))) then 'payment_waiting'
    when case when v_pay then v_entry = 'cancelled' else p.match = 'closed'  -- 564: a refunded entry fee can be paid again
         or (fg.id is not null and fg.status = 'cancelled' and coalesce(fg.cancelled_reason, '') not like 'Upgraded to VIP%'
             and coalesce(vg.status, 'cancelled') <> 'registered') end then 'cancelled'
    when v_open->>'closed_reason' in ('website_off', 'event_deleted', 'ended') then 'closed'
    when not coalesce((v_open->>'vip_on_sale')::boolean, false) then 'vip_off_sale'
    when v_kind = 'upgrade' and not (v_open->>'entry_upgrade_on_sale')::boolean then 'vip_off_sale' end;  -- 564
  -- 561: with paid entry, someone who also has a ticket sold at the counter is offered no full-price VIP here: staff
  -- upgrade their Standard ticket; with a VIP one they are VIP.
  -- 564: nor is it on top of a Standard ticket of theirs that cannot be upgraded here, or of any other record of theirs.
  if v_reason is null and v_pay and v_kind = 'vip' then
    if v_place.id is not null and not (v_place.source = 'free' and v_place.id is not distinct from p.free_guest_id) then
      v_reason := case when v_place.source = 'ticket' and not exists (select 1 from public.event_paid_entry r where r.standard_option_id = v_place.ticket_option_id)
                       then 'already_vip' else 'vip_off_sale' end; end if;
  elsif v_reason is null and not v_pay then
    v_ticket := public.event_ticket_held(p.event_id, p.full_name, p.phone_norm, p.customer_id);
    if v_ticket is not null then
      v_reason := case when exists (select 1 from public.event_guests t join public.event_paid_entry r on r.standard_option_id = t.ticket_option_id where t.id = v_ticket)
                       then 'vip_off_sale' else 'already_vip' end; end if;
  end if;
  return jsonb_build_object('person_id', p.id, 'upgrade_token', p.upgrade_token, 'first_name', p.first_name,
    'days', coalesce(v_days, '[]'::jsonb), 'vip', v_state, 'can_upgrade', v_reason is null, 'reason', v_reason,
    -- 564
    'entry', v_entry, 'can_pay_entry', v_pay and v_entry = 'unpaid' and (v_open->>'entry_on_sale')::boolean,
    'entry_price_cents', case when v_pay and v_entry in ('unpaid', 'pending') then v_open->'entry_price_cents' end,
    'vip_price_cents', case v_kind when 'upgrade' then v_open->'entry_upgrade_price_cents' else v_open->'vip_price_cents' end);
end $function$;

CREATE OR REPLACE FUNCTION public.event_web_person(p_key_id uuid, p_body jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare k public.event_web_keys%rowtype; p public.event_registration_people%rowtype; r public.event_registrations%rowtype;
  v_group jsonb;
begin
  select * into k from public.event_web_keys where id = p_key_id;
  select * into p from public.event_registration_people
   where upgrade_token = p_body->>'upgrade_token' and event_id = k.event_id and is_test = (k.kind = 'test');
  if not found then
    return jsonb_build_object('ok', true, 'test', k.kind = 'test', 'status', 'not_found'); end if;
  select * into r from public.event_registrations where id = p.registration_ref;
  select coalesce(jsonb_agg(jsonb_build_object('position', x.pos, 'first_name', v.v->>'first_name', 'days', v.v->'days',
                                               'vip', v.v->'vip', 'can_upgrade', v.v->'can_upgrade',
                                               'entry', v.v->'entry', 'can_pay_entry', v.v->'can_pay_entry',  -- 564
                                               'entry_price_cents', v.v->'entry_price_cents', 'vip_price_cents', v.v->'vip_price_cents') order by x.pos), '[]'::jsonb)
    into v_group
    from (select distinct (a->>'person_id')::uuid as id, (a->>'position')::integer as pos
            from jsonb_array_elements(coalesce(r.answer->'people', '[]'::jsonb)) a
           where a->>'person_id' is not null) x
    cross join lateral (select public.event_web_person_view(x.id) as v) v
   where x.id <> p.id
     and exists (select 1 from public.event_registration_people q where q.id = x.id and q.match <> 'closed');
  return jsonb_build_object('ok', true, 'test', k.kind = 'test', 'status', 'ok',
    'person', public.event_web_person_view(p.id), 'group', v_group,
    'vip_price_cents', (public.event_web_open_state(k.event_id)->>'vip_price_cents')::integer,
    -- 436 (round 7): this person's own planning answers (never the others'), and whether they can answer.
    'planning', case when p.is_test then null
                     else public.event_planning_record(coalesce(p.free_guest_id, p.vip_guest_id), p.id) - 'plan_id' - 'staff_id' end,
    'planning_open', public.event_web_planning_state(p.id) = 'open');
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
       -- 564: with paid entry, someone who signed up and never paid is not registered: they sign up as someone new. While
       -- the website takes the fee, so does someone staff took off the list (they pay for their place now); not someone
       -- whose money, or transfer, already waits for staff.
       and case when not v_paid_entry then true
                when not v_pay then public.event_web_person_entry(p2.id) <> 'unpaid'
                else public.event_web_person_entry(p2.id) in ('free', 'paid')
                     or exists (select 1 from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                                 where op.person_id = p2.id and (o.status in ('recorded', 'needs_review')
                                                                 or (o.status = 'test' and o.test_would in ('recorded', 'needs_review')))) end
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
        elsif v_pay then  -- 564: their payment waits for staff: the days asked are on the ticket it will be made
          update public.event_registration_people set days = v_union, updated_at = now() where id = v_prev.id;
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
    -- 564: while the website takes the entry fee, only who is on the list now, and not an earlier sign-up of their own
    -- (this phone, the same words) that was never paid.
    if v_m->>'kind' = 'phone_and_email' and (
         exists (select 1 from public.event_guests g
                  where g.event_id = e.id and g.customer_id = (v_m->>'customer_id')::uuid and (not v_pay or g.status = 'registered'))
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
      -- website starts a new order, which is asked on its own.
      if v_pay and not (o.status = 'pending' and o.expires_at > now()) then
        if (o.status = 'pending' or (o.status = 'dismissed' and o.status_before_dismiss = 'pending' and o.review_reason like 'Checkout closed: replaced by %'))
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
    elsif v_view->>'reason' = 'cancelled'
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
      -- 564: while the website takes the entry fee, that is any record of theirs but their own free one.
      v_ticket := public.event_ticket_held(r.event_id, r.full_name, r.phone_norm, r.customer_id);
      v_free := false;
      if v_ticket is null and public.event_web_takes_entry(r.event_id) then
        select g.id, g.source = 'free' into v_ticket, v_free from public.event_guests g
         where g.id = public.event_web_place(r.id) and not (g.source = 'free' and g.id is not distinct from r.free_guest_id); end if;
      if v_ticket is not null then
        v_standard := exists (select 1 from public.event_guests t join public.event_paid_entry q on q.standard_option_id = t.ticket_option_id where t.id = v_ticket);
        v := v || jsonb_build_object('position', r.position, 'person_id', r.id, 'code', case when v_standard or v_free then 'vip_off_sale' else 'already_vip' end,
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

CREATE OR REPLACE FUNCTION public.event_web_vip_paid(p_key_id uuid, p_body jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  k public.event_web_keys%rowtype; s public.event_web_settings%rowtype; e public.events%rowtype;
  o public.event_vip_orders%rowtype; v jsonb := p_body->'payment'; v_test boolean; v_tokens text[]; v_state jsonb;
  v_unit integer; v_ids uuid[]; t text; i integer := 0; v_pid uuid; v_reasons text[] := '{}'; v_dry jsonb; x jsonb;
  v_missing integer; v_new boolean := false; v_closed text;
  v_entry text[]; v_all text[]; v_kind text; v_cents integer; v_total integer := 0;  -- 564
begin
  select * into k from public.event_web_keys where id = p_key_id;
  select * into s from public.event_web_settings where event_id = k.event_id;
  select * into e from public.events where id = k.event_id;
  v_test := k.kind = 'test';
  v_tokens := array(select x2 #>> '{}' from jsonb_array_elements(v->'upgrade_tokens') x2);
  v_entry := array(select x2 #>> '{}' from jsonb_array_elements(coalesce(nullif(v->'entry_tokens', 'null'::jsonb), '[]'::jsonb)) x2);  -- 564
  v_all := v_tokens || v_entry;
  perform pg_advisory_xact_lock(hashtextextended('event-vip-order:' || (v->>'order_id'), 0));
  select * into o from public.event_vip_orders where order_id = v->>'order_id' for update;
  if found and (o.event_id <> e.id or o.is_test <> v_test or o.provider <> 'hitpay') then
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'order_id', v->>'order_id',
      'review_reason', 'This order id belongs to another order', 'reason', 'id_reused', 'test_note', null, 'people', '[]'::jsonb);
  end if;
  if found and o.hitpay_payment_request_id is not null then
    if o.hitpay_payment_request_id = v->>'payment_request_id' then
      return public.event_web_order_answer(o.id); end if;
    -- A second payment for one order: kept for a Manager, never invoiced twice.
    perform public.write_audit_ex('event_vip_orders', o.id, 'event_vip_second_payment', null,
      jsonb_build_object('order_id', o.order_id, 'payment_request_id', v->>'payment_request_id',
                         'amount_cents', (v->>'amount_cents')::integer), 'events', null, s.store_id);
    if o.status <> 'invoiced' then
      update public.event_vip_orders set status = 'needs_review', updated_at = now(),
             review_reason = concat_ws('. ', review_reason, 'A second HitPay payment came for this order: refund one in HitPay')
       where id = o.id;
    end if;
    return public.event_web_order_answer(o.id);
  end if;
  -- 444 (the owner, 21 Oct 2026: "Staff can close it"): a checkout staff
  -- closed before HitPay reported its payment (event_registration_close or
  -- Website orders: dismissed from pending, "Checkout closed: ..."). Money was
  -- taken, so it is kept for a Manager (needs review: refund it in HitPay, or
  -- create its invoices by hand), never invoiced by itself.
  v_closed := case when o.status = 'dismissed' and o.status_before_dismiss = 'pending'
                   then coalesce(o.review_reason, 'Checkout closed') end;
  if not found then
    -- The checkout's message was lost: the order is recorded now from the
    -- payment (money was taken, so a failed check waits for a Manager).
    v_new := true;
    v_unit := (public.event_web_open_state(e.id)->>'vip_price_cents')::integer;
    insert into public.event_vip_orders (event_id, order_id, provider, status, is_test, livemode, key_id, unit_amount_cents,
        quantity, amount_total_cents, payer_name, payer_email, payer_phone, checkout_opened_at, expires_at)
    values (e.id, v->>'order_id', 'hitpay', 'pending', v_test, (v->>'livemode')::boolean, k.id, v_unit,
            greatest(cardinality(v_all), 1), v_unit * greatest(cardinality(v_all), 1), btrim(v->'payer'->>'name'),
            lower(btrim(v->'payer'->>'email')), nullif(btrim(coalesce(v->'payer'->>'phone', '')), ''), null, null)
    returning * into o;
    foreach t in array v_all loop
      i := i + 1;
      v_pid := (select p.id from public.event_registration_people p
                 where p.upgrade_token = t and p.event_id = e.id and p.is_test = v_test);
      -- 564: what it buys each of them, as the checkout would have said (a link that is nobody's: the price of its kind).
      v_kind := case when i > cardinality(v_tokens) then 'standard' when v_pid is null then 'vip' else public.event_web_ticket_kind(v_pid) end;
      v_cents := coalesce(public.event_web_ticket_cents(e.id, v_kind), 0);
      v_total := v_total + v_cents;
      if v_pid is not null then
        insert into public.event_vip_order_people (order_ref, person_id, position, ticket, amount_cents) values (o.id, v_pid, i, v_kind, v_cents)
        on conflict do nothing;
      end if;
    end loop;
    if cardinality(v_all) > 0 then update public.event_vip_orders set amount_total_cents = v_total where id = o.id; end if;  -- 564
    v_missing := cardinality(v_all) - (select count(*) from public.event_vip_order_people where order_ref = o.id);
  end if;
  update public.event_vip_orders
     set hitpay_payment_request_id = v->>'payment_request_id', hitpay_payment_id = nullif(v->>'payment_id', ''),
         amount_paid_cents = (v->>'amount_cents')::integer, livemode = (v->>'livemode')::boolean,
         paid_at = (v->>'paid_at')::timestamptz, paid_received_at = now(),
         paid_on = ((v->>'paid_at')::timestamptz at time zone 'Asia/Singapore')::date,
         reference = v->>'payment_request_id', updated_at = now(),
         status_before_dismiss = case when v_closed is null then status_before_dismiss end,
         reason_before_dismiss = case when v_closed is null then reason_before_dismiss end
   where id = o.id
  returning * into o;

  if not o.livemode and not v_test then
    update public.event_vip_orders set status = 'refused', refusal = 'livemode_mismatch', review_reason = 'A HitPay test payment'
     where id = o.id;
  elsif o.livemode and v_test then
    update public.event_vip_orders set status = 'needs_review',
           review_reason = 'A real payment came through the website''s TEST key: refund it in HitPay, or have an Owner switch the website to its live key'
     where id = o.id;
  elsif v_test then
    v_dry := public.event_vip_dry_run(o.id);
    update public.event_vip_orders set status = 'test', test_would = v_dry->>'would', test_note = v_dry->>'note' where id = o.id;
    -- 444: as a live key would: kept for a Manager (staff's close reason gives way to the note).
    if v_closed is not null then
      update public.event_vip_orders set test_would = 'needs_review', review_reason = null,
             test_note = 'A live key would have kept this for a Manager: the checkout was closed before HitPay reported this '
                         || 'payment (refund it in HitPay, or create its invoices by hand).'
       where id = o.id;
    end if;
  elsif s.mode = 'off' or e.deleted_at is not null then
    update public.event_vip_orders set status = 'refused', review_reason = 'The website is off' where id = o.id;
  else
    if v_closed is not null then
      v_reasons := v_reasons || ('The checkout was closed before HitPay reported this payment: refund it in HitPay, or create '
                                 || 'its invoices by hand if they should still have '
                                 || case when exists (select 1 from public.event_vip_order_people op where op.order_ref = o.id and op.ticket <> 'vip')  -- 564
                                         then 'what it bought' else 'VIP' end)::text; end if;
    if v_new and v_missing > 0 then
      v_reasons := v_reasons || format('%s VIP link(s) in this payment are not people of this event', v_missing); end if;
    for x in select y from jsonb_array_elements(public.event_vip_person_problems(o.id)) y loop
      v_reasons := v_reasons || (x->>'text');
    end loop;
    if public.event_vip_time_reason(o.id) is not null then v_reasons := v_reasons || public.event_vip_time_reason(o.id); end if;
    if o.amount_paid_cents <> o.amount_total_cents then
      v_reasons := v_reasons || format('HitPay charged S$%s, but %s costs S$%s',
        to_char(o.amount_paid_cents / 100.0, 'FM999990.00'), public.event_order_tickets(o.id), to_char(o.amount_total_cents / 100.0, 'FM999990.00'));  -- 564
    end if;
    if cardinality(v_reasons) > 0 then
      update public.event_vip_orders set status = 'needs_review', review_reason = array_to_string(v_reasons, '. ') where id = o.id;
    elsif s.mode = 'record_only' then
      update public.event_vip_orders set status = 'recorded', review_reason = null where id = o.id;
    else
      update public.event_vip_orders set status = 'recorded' where id = o.id;
      perform public.event_vip_make_invoices(o.id, false);
    end if;
  end if;
  return public.event_web_order_answer(o.id);
end $function$;

CREATE OR REPLACE FUNCTION public.event_web_vip_transfer(p_key_id uuid, p_body jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  k public.event_web_keys%rowtype; e public.events%rowtype; o public.event_vip_orders%rowtype; v jsonb := p_body->'order';
  v_test boolean; v_tokens text[]; v_state jsonb; v_ids uuid[]; v_unit integer; v_total integer; v_reasons text[] := '{}';
  t text; i integer := 0; x jsonb; v_dry jsonb; v_paid_on date; v_day date; v_same text; v_status text;
  v_entry text[]; v_all text[]; v_held uuid[] := '{}'; v_pid uuid; v_kind text; v_cents integer; v_vips integer := 0;  -- 564
begin
  select * into k from public.event_web_keys where id = p_key_id;
  select * into e from public.events where id = k.event_id;
  v_test := k.kind = 'test';
  v_tokens := array(select y #>> '{}' from jsonb_array_elements(v->'upgrade_tokens') y);
  v_paid_on := (v->>'paid_on')::date;
  -- 564: as in event_web_vip_checkout: who pays the entry fee alone; and, while the website takes it, their checkouts still
  -- open are held with this order, which replaces them.
  v_entry := array(select y #>> '{}' from jsonb_array_elements(coalesce(nullif(v->'entry_tokens', 'null'::jsonb), '[]'::jsonb)) y);
  v_all := v_tokens || v_entry;
  if public.event_web_takes_entry(e.id) then v_held := public.event_web_hold_checkouts(v_all, v->>'order_id');
  else perform pg_advisory_xact_lock(hashtextextended('event-vip-order:' || (v->>'order_id'), 0)); end if;
  select * into o from public.event_vip_orders where order_id = v->>'order_id';
  if found then
    -- 436: the same order again (the same people, method, amount, reference
    -- and day; submitted_at or the payer's details may differ) answers as the
    -- first did; anything else under its id is id_reused.
    if o.event_id = e.id and o.is_test = v_test and o.provider = v->>'method'
       and (o.body_md5 = md5(v::text)
            or (o.amount_paid_cents is not distinct from (v->>'amount_cents')::integer
                and o.reference is not distinct from btrim(v->>'reference')
                and o.paid_on is not distinct from v_paid_on
                and array(select y from unnest(v_tokens) y union all select y || ' entry' from unnest(v_entry) y order by 1)  -- 564
                    = array(select p2.upgrade_token || case when op.ticket = 'standard' then ' entry' else '' end from public.event_vip_order_people op
                              join public.event_registration_people p2 on p2.id = op.person_id
                             where op.order_ref = o.id order by 1))) then
      return public.event_web_order_answer(o.id); end if;
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'order_id', v->>'order_id',
      'review_reason', null, 'reason', 'id_reused', 'test_note', null, 'people', '[]'::jsonb);
  end if;
  v_state := public.event_web_open_state(e.id);
  if v_state->>'closed_reason' in ('website_off', 'event_deleted', 'ended') then
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'order_id', v->>'order_id',
      'review_reason', null, 'reason', 'closed', 'test_note', null, 'people', '[]'::jsonb); end if;
  select array_agg(p.id) into v_ids from public.event_registration_people p
   where p.upgrade_token = any (v_all) and p.event_id = e.id and p.is_test = v_test;
  if coalesce(cardinality(v_ids), 0) <> cardinality(v_all) then
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'order_id', v->>'order_id',
      'review_reason', null, 'reason', 'person_not_found', 'test_note', null, 'people', '[]'::jsonb); end if;
  -- 564: an event with no entry fee at all.
  if cardinality(v_entry) > 0 and public.event_web_ticket_cents(e.id, 'standard') is null then
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'order_id', v->>'order_id',
      'review_reason', null, 'reason', 'entry_off_sale', 'test_note', null, 'people', '[]'::jsonb); end if;
  perform 1 from public.event_registration_people where id = any (v_ids) order by id for update;
  perform public.event_web_replace_checkouts(v_held, v_ids, v->>'order_id');  -- 564
  v_unit := (v_state->>'vip_price_cents')::integer;
  v_total := v_unit * cardinality(v_all);
  insert into public.event_vip_orders (event_id, order_id, provider, status, is_test, livemode, key_id, unit_amount_cents,
      quantity, amount_total_cents, amount_paid_cents, payer_name, payer_email, payer_phone, checkout_opened_at,
      paid_received_at, paid_on, reference, body_md5)
  values (e.id, v->>'order_id', v->>'method', 'recorded', v_test, not v_test, k.id, v_unit, cardinality(v_all), v_total,
          (v->>'amount_cents')::integer, btrim(v->'payer'->>'name'), lower(btrim(v->'payer'->>'email')),
          nullif(btrim(coalesce(v->'payer'->>'phone', '')), ''), (v->>'submitted_at')::timestamptz, now(), v_paid_on,
          btrim(v->>'reference'), md5(v::text))
  returning * into o;
  v_total := 0;
  foreach t in array v_all loop
    i := i + 1;
    v_pid := (select p.id from public.event_registration_people p where p.upgrade_token = t);
    v_kind := case when i > cardinality(v_tokens) then 'standard' else public.event_web_ticket_kind(v_pid) end;  -- 564
    v_cents := public.event_web_ticket_cents(e.id, v_kind);
    v_cents := case when v_kind = 'vip' then v_unit else v_cents end;
    v_total := v_total + v_cents;
    if v_kind <> 'standard' then v_vips := v_vips + 1; end if;
    insert into public.event_vip_order_people (order_ref, person_id, position, ticket, amount_cents) values (o.id, v_pid, i, v_kind, v_cents);
  end loop;
  update public.event_vip_orders set amount_total_cents = v_total where id = o.id returning * into o;  -- 564
  if v_test then
    v_dry := public.event_vip_dry_run(o.id);
    update public.event_vip_orders set status = 'test', test_would = v_dry->>'would', test_note = v_dry->>'note' where id = o.id;
    return public.event_web_order_answer(o.id);
  end if;
  -- Every reason it waits for a Manager (as 380's staff link).
  if o.amount_paid_cents <> v_total then
    v_reasons := v_reasons || format('S$%s was paid, but %s costs S$%s', to_char(o.amount_paid_cents / 100.0, 'FM999990.00'),
      public.event_order_tickets(o.id), to_char(v_total / 100.0, 'FM999990.00')); end if;  -- 564
  v_day := ((v->>'submitted_at')::timestamptz at time zone 'Asia/Singapore')::date;
  if v_paid_on > public.sg_today() then
    v_reasons := v_reasons || format('The date paid (%s) is after today', to_char(v_paid_on, 'DD Mon YYYY'));
  elsif v_paid_on < v_day - 60 then
    v_reasons := v_reasons || format('The date paid (%s) is more than 60 days before the order', to_char(v_paid_on, 'DD Mon YYYY'));
  end if;
  select o2.order_id into v_same from public.event_vip_orders o2
   where o2.event_id = e.id and o2.id <> o.id and o2.provider in ('paynow', 'bank') and not o2.is_test
     and o2.status not in ('refused', 'dismissed') and o2.created_at > now() - interval '24 hours'
     and public.normalize_customer_phone(o2.payer_phone) = public.normalize_customer_phone(o.payer_phone)
     and array(select op.person_id || op.ticket from public.event_vip_order_people op where op.order_ref = o2.id order by 1)  -- 564: for the same tickets
         = array(select op.person_id || op.ticket from public.event_vip_order_people op where op.order_ref = o.id order by 1)
   order by o2.created_at limit 1;
  if v_same is not null then v_reasons := v_reasons || ('Possibly the same as ' || v_same); end if;
  for x in select y from jsonb_array_elements(public.event_vip_person_problems(o.id)) y loop
    v_reasons := v_reasons || (x->>'text');
  end loop;
  select v_reasons || coalesce(array_agg(format('Person %s on this order is still to be matched to a customer (Guests, To match)', op.position)
                                         order by op.position), '{}')
    into v_reasons
    from public.event_vip_order_people op join public.event_registration_people p on p.id = op.person_id
   where op.order_ref = o.id and p.match = 'held';
  -- 560: the money may be on its way, so it is kept, and says when the event's VIP limit leaves no place for it.
  if v_vips > 0 and public.event_vip_no_room(e.id) then  -- 564: someone on it buys VIP
    v_reasons := v_reasons || ('VIP is full (the event''s VIP limit). If the money arrived, refund it and close this order as refunded, '
      || 'or free a VIP place, or an Owner or Manager raises the limit, and then create the invoices')::text; end if;
  if v_vips > 0 and not (v_state->>'vip_on_sale')::boolean and not (v_state->>'vip_full')::boolean then
    v_reasons := v_reasons || 'VIP is off sale'::text; end if;
  if cardinality(v_entry) > 0 and not coalesce((v_state->>'entry_on_sale')::boolean, false) then  -- 564
    v_reasons := v_reasons || 'The website does not take the entry fee now'::text; end if;
  v_status := case when cardinality(v_reasons) > 0 then 'needs_review' else 'recorded' end;
  update public.event_vip_orders set status = v_status,
         review_reason = case when cardinality(v_reasons) > 0 then array_to_string(v_reasons, '. ') end
   where id = o.id;
  return public.event_web_order_answer(o.id);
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
  -- 564
  v_entry public.event_paid_entry%rowtype; v_vip boolean; v_std boolean; v_their date[];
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
    -- 564: what its people buy: VIP (its full price, or the rest of it), or the entry fee alone (a Standard ticket). The
    -- VIP ticket and its vouchers matter only for the first.
    select * into v_entry from public.event_paid_entry q where q.event_id = e.id;
    v_vip := not exists (select 1 from public.event_vip_order_people op where op.order_ref = o.id)
             or exists (select 1 from public.event_vip_order_people op where op.order_ref = o.id and op.ticket <> 'standard');
    v_std := exists (select 1 from public.event_vip_order_people op where op.order_ref = o.id and op.ticket <> 'vip');
    if v_std and v_entry.event_id is null then raise exception 'EVENT_VIP_REVIEW: This event has no Standard ticket any more'; end if;
    if exists (select 1 from public.event_ticket_options q join public.event_vip_order_people op on op.order_ref = o.id
                where q.id = case op.ticket when 'standard' then v_entry.standard_option_id when 'upgrade' then v_entry.upgrade_option_id end
                  and q.days_count <> coalesce(cardinality(v_days), 0)) then
      raise exception 'EVENT_VIP_REVIEW: The Standard ticket or the VIP upgrade does not cover every day of the event'; end if;
    if v_vip then
    if opt.id is null then raise exception 'EVENT_VIP_REVIEW: The website settings have no VIP ticket'; end if;
    if opt.days_count <> coalesce(cardinality(v_days), 0) then
      raise exception 'EVENT_VIP_REVIEW: The VIP ticket does not cover every day of the event'; end if;
    foreach x in array s.vip_voucher_ids loop
      select v.name into v_vname from public.vouchers v where v.id = x and v.is_active and v.deleted_at is null;
      if v_vname is null then raise exception 'EVENT_VIP_REVIEW: A VIP voucher is no longer active'; end if;
      if not coalesce((public.voucher_price_for(s.store_id, x, true)->>'has_price')::boolean, false) then
        raise exception 'EVENT_VIP_REVIEW: "%" has no price at the store. Give it one on the Vouchers page, then Create invoices', v_vname; end if;
    end loop;
    end if;  -- 564
    v_method := case o.provider when 'hitpay' then s.hitpay_payment_method_id
                                when 'paynow' then s.paynow_payment_method_id else s.bank_payment_method_id end;
    if v_method is null or not exists (select 1 from public.payment_methods pm where pm.id = v_method and pm.is_active and pm.deleted_at is null) then
      raise exception 'EVENT_VIP_REVIEW: The website settings have no active % payment method',
        case o.provider when 'hitpay' then 'HitPay' when 'paynow' then 'PayNow' else 'bank transfer' end; end if;
    select count(*) into v_count from public.event_vip_order_people where order_ref = o.id;
    if v_count = 0 or v_count <> o.quantity then
      raise exception 'EVENT_VIP_REVIEW: The order''s people are not all people of this event'; end if;
    -- 560: the event's VIP limit, before any invoice is made (and again below, once their places are taken).
    v_full := case when v_vip then public.event_vip_order_full(o.id) end;
    if v_full is not null then raise exception 'EVENT_VIP_REVIEW: %', v_full; end if;
    if coalesce(o.amount_paid_cents, -1) <> o.amount_total_cents then  -- 564: each at what it buys them
      raise exception 'EVENT_VIP_REVIEW: The invoices would be S$% but S$% was paid, so nothing was invoiced%',
        to_char(o.amount_total_cents / 100.0, 'FM999990.00'), to_char(coalesce(o.amount_paid_cents, 0) / 100.0, 'FM999990.00'),
        case when o.provider in ('paynow', 'bank')
             then '. If the buyer typed the amount wrong, enter what arrived when you create the invoices; if what arrived is not '
                  || case when v_std then 'S$' || to_char(o.amount_total_cents / 100.0, 'FM999990.00') || ' (' || public.event_order_tickets(o.id) || ')'  -- 564
                          else o.quantity || ' × S$' || to_char(o.unit_amount_cents / 100.0, 'FM999990.00') end
                  || ', dismiss this order and send the ' || case when v_std then 'person''s own link' else 'VIP link' end || ' again for the people actually paid for'  -- 564
             else '' end; end if;
    for r in select op.position, op.ticket as buys, p.* from public.event_vip_order_people op
               join public.event_registration_people p on p.id = op.person_id
              where op.order_ref = o.id order by op.position loop
      if r.match = 'closed' then
        raise exception 'EVENT_VIP_REVIEW: Person % on this order was closed by staff', r.position; end if;
      if r.customer_id is null or not exists (select 1 from public.customers c where c.id = r.customer_id and c.deleted_at is null) then
        v_unmatched := true;
        raise exception 'EVENT_VIP_REVIEW: Person % on this order is still to be matched to a customer (Guests, To match). It is invoiced once they are', r.position; end if;
      if r.buys <> 'standard' and exists (select 1 from public.event_vip_order_people op2 join public.event_vip_orders o2 on o2.id = op2.order_ref
                   join public.invoices i on i.id = op2.invoice_id
                  where op2.person_id = r.id and o2.id <> o.id and o2.status = 'invoiced' and op2.ticket <> 'standard'
                    and i.deleted_at is null and i.status::text not in ('cancelled', 'refunded')) then
        raise exception 'EVENT_VIP_REVIEW: Person % on this order is already VIP', r.position; end if;
      -- 564: said here without a name (the website sees it), before the invoices' own checks would.
      if r.buys = 'standard' and public.event_web_place(r.id) is not null then
        raise exception 'EVENT_VIP_REVIEW: Person % on this order is on the guest list already, so no Standard ticket was made: refund the entry fee paid for them', r.position; end if;
      if r.buys = 'upgrade' and public.event_upgrade_problem(r.free_guest_id) is not null then
        raise exception 'EVENT_VIP_REVIEW: Person % on this order has no paid Standard ticket to upgrade any more: refund this payment, or put their Standard ticket right and then create the invoice', r.position; end if;
    end loop;

    -- The money is taken: this order's VIP tickets pass the On sale check
    -- (event_ticket_line_check, 415's rule) while its invoices are made.
    perform set_config('energia.paid_vip_order', o.id::text, true);
    v_paid := least(case when o.provider = 'hitpay' then (o.paid_at at time zone 'Asia/Singapore')::date else o.paid_on end, v_today);
    v_foc := 'Included with VIP · ' || e.name;
    for r in select op.position, op.ticket as buys, coalesce(op.amount_cents, o.unit_amount_cents) as cents, p.* from public.event_vip_order_people op
               join public.event_registration_people p on p.id = op.person_id
              where op.order_ref = o.id order by op.position loop
      -- 564: a Standard ticket is for the days they chose (if those are over by now, for every day: it covers them all).
      v_their := array(select d from unnest(r.days) d where d = any (v_days) order by d);
      if not exists (select 1 from unnest(v_their) d where d >= v_today) then v_their := v_days; end if;
      -- One invoice per person, made out to them: the VIP ticket covering
      -- every day, and the VIP vouchers free.
      -- 564: or the VIP upgrade of their Standard ticket, with them; or the Standard ticket, without.
      v_items := jsonb_build_array(jsonb_build_object(
          'kind', 'event_ticket', 'event_ticket_option_id', case r.buys when 'standard' then v_entry.standard_option_id when 'upgrade' then v_entry.upgrade_option_id else opt.id end,
          'quantity', 1, 'event_days', to_jsonb(v_days),
          'attendees', jsonb_build_array(jsonb_build_object('name', r.full_name, 'phone', r.phone_norm, 'customer_id', r.customer_id)
                         || case r.buys when 'standard' then jsonb_build_object('days', to_jsonb(v_their)) when 'upgrade' then jsonb_build_object('upgrade_of', r.free_guest_id) else '{}'::jsonb end)))
        || coalesce((select jsonb_agg(jsonb_build_object('kind', 'voucher', 'voucher_id', vid, 'quantity', 1,
                                                         'is_foc', true, 'foc_reason', v_foc) order by n)
                       from unnest(s.vip_voucher_ids) with ordinality u(vid, n) where r.buys <> 'standard'), '[]'::jsonb);
      v_inv := public.create_invoice_with_details(s.store_id, r.customer_id, v_items, jsonb_build_object(
        'business_date', v_paid::text,
        'notes', case when r.buys = 'standard' then 'Website entry · ' else 'Website VIP · ' end || o.order_id || ' · '  -- 564
                 || case o.provider when 'hitpay' then 'HitPay ' || coalesce(o.hitpay_payment_id, o.hitpay_payment_request_id)
                                    when 'paynow' then 'PayNow ref ' || coalesce(o.reference, '')
                                    else 'Bank ref ' || coalesce(o.reference, '') end
                 || ' · ' || r.position || ' of ' || o.quantity,
        'manual_discount', 0,
        'request_id', public.web_order_uuid('event-vip-invoice:' || o.order_id || ':' || r.id::text)));
      select total_amount, invoice_no into v_total, v_inv_no from public.invoices where id = v_inv;
      if v_total <> round(r.cents / 100.0, 2) then  -- 564
        raise exception 'EVENT_VIP_REVIEW: The invoice would be S$% but S$% was paid for %, so nothing was invoiced',
          to_char(v_total, 'FM999990.00'), to_char(r.cents / 100.0, 'FM999990.00'), case when v_std then 'person ' || r.position else 'each person' end; end if;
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
      -- 564: who comes onto the list only now gets the note a free sign-up has.
      if r.free_guest_id is null then
        update public.event_guests g set notes = coalesce(g.notes, (select 'Website · ' || rg.registration_id || ' · ' || p2.position || ' of ' || rg.people_count
             from public.event_registration_people p2 join public.event_registrations rg on rg.id = p2.registration_ref where p2.id = r.id)) where g.id = v_vipg; end if;
      -- 564: a Standard ticket's guest is their first record, as a free sign-up's is: a VIP one takes its place and gives it
      -- back. The answers they gave the website stay with them.
      if r.buys = 'standard' then
        update public.event_guests g set notes = coalesce(g.notes, (select f.notes from public.event_guests f where f.id = r.free_guest_id)) where g.id = v_vipg;
        update public.event_registration_people set free_guest_id = v_vipg, updated_at = now() where id = r.id;
        update public.event_planning_answers a set guest_id = v_vipg
         where a.person_id = r.id and a.guest_id <> v_vipg and not exists (select 1 from public.event_planning_answers b where b.guest_id = v_vipg);
        update public.event_vip_order_people set invoice_id = v_inv, invoice_item_id = v_line where order_ref = o.id and person_id = r.id;
        continue; end if;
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
      -- 564: with no first record of theirs, the answers they gave the website are on this one.
      if r.free_guest_id is null then
        update public.event_planning_answers a set guest_id = v_vipg
         where a.person_id = r.id and a.guest_id <> v_vipg and not exists (select 1 from public.event_planning_answers b where b.guest_id = v_vipg); end if;
      update public.event_vip_order_people set invoice_id = v_inv, invoice_item_id = v_line
       where order_ref = o.id and person_id = r.id;
    end loop;
    -- 560: the VIP limit's own check (trg_event_vip_limit) runs here, not when the transaction ends: if two
    -- payments came for the last place, the second is kept for a Manager with its reason, and never lost.
    -- 561: and that nobody on it has a ticket sold at the counter (trg_event_one_entry).
    set constraints public.event_guests_vip_limit, public.event_guests_one_entry, public.event_entry_invoice_total immediate;  -- 564: and 561's third
    set constraints public.event_guests_vip_limit, public.event_guests_one_entry, public.event_entry_invoice_total deferred;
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

CREATE OR REPLACE FUNCTION public.event_web_order_answer(p_order uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select jsonb_build_object('ok', true, 'test', o.is_test, 'status', o.status, 'order_id', o.order_id,
    'review_reason', case when o.status in ('needs_review', 'refused', 'dismissed') then o.review_reason end,
    'reason', o.refusal, 'test_note', o.test_note,
    'people', coalesce((select jsonb_agg(jsonb_build_object('person_id', p.id, 'first_name', p.first_name,
                          'invoice_no', i.invoice_no, 'vip', public.event_web_person_vip_state(p.id),
                          'ticket', op.ticket, 'price_cents', coalesce(op.amount_cents, o.unit_amount_cents),  -- 564
                          'entry', public.event_web_person_entry(p.id)) order by op.position)
                          from public.event_vip_order_people op
                          join public.event_registration_people p on p.id = op.person_id
                          left join public.invoices i on i.id = op.invoice_id
                         where op.order_ref = o.id), '[]'::jsonb))
    from public.event_vip_orders o where o.id = p_order
$function$;

CREATE OR REPLACE FUNCTION public.event_vip_dry_run(p_order uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare o public.event_vip_orders%rowtype; s public.event_web_settings%rowtype; v_reasons text[] := '{}'; r record;
  v_would text; v_note text; v_ready jsonb; v_method text;
  v_vip boolean; v_std boolean;  -- 564: someone on it buys VIP; someone on it pays the entry fee, or the rest after it
begin
  select * into o from public.event_vip_orders where id = p_order;
  select * into s from public.event_web_settings where event_id = o.event_id;
  v_vip := not exists (select 1 from public.event_vip_order_people op where op.order_ref = o.id)
           or exists (select 1 from public.event_vip_order_people op where op.order_ref = o.id and op.ticket <> 'standard');
  v_std := exists (select 1 from public.event_vip_order_people op where op.order_ref = o.id and op.ticket <> 'vip');
  v_ready := public.event_web_readiness(o.event_id);
  select v_reasons || coalesce(array_agg(x #>> '{}'), '{}') into v_reasons
    from jsonb_array_elements(v_ready->'errors') x where (x #>> '{}') not like 'No live key%'
     and (v_vip or ((x #>> '{}') not like '%VIP%' and (x #>> '{}') not like '%has no price at the store%'));  -- 564
  if o.amount_paid_cents is distinct from o.amount_total_cents then
    v_reasons := v_reasons || format('S$%s was paid, but %s costs S$%s', to_char(coalesce(o.amount_paid_cents, 0) / 100.0, 'FM999990.00'),
      public.event_order_tickets(o.id), to_char(o.amount_total_cents / 100.0, 'FM999990.00')); end if;  -- 564
  if o.provider = 'hitpay' and public.event_vip_time_reason(o.id) is not null then
    v_reasons := v_reasons || public.event_vip_time_reason(o.id); end if;
  for r in select op.position, p.test_outcome from public.event_vip_order_people op
             join public.event_registration_people p on p.id = op.person_id where op.order_ref = o.id order by op.position loop
    if r.test_outcome->>'match' = 'held' then
      v_reasons := v_reasons || format('Person %s would wait for staff to match them to a customer', r.position); end if;
  end loop;
  v_method := (select pm.name from public.payment_methods pm
                where pm.id = case o.provider when 'hitpay' then s.hitpay_payment_method_id
                                              when 'paynow' then s.paynow_payment_method_id else s.bank_payment_method_id end);
  if cardinality(v_reasons) > 0 then
    v_would := 'needs_review';
    v_note := 'A live key would have kept this for a Manager: ' || array_to_string(v_reasons, '; ') || '.';
  elsif o.provider <> 'hitpay' then
    v_would := 'recorded';
    v_note := format('A live key would have kept this %s for a Manager to confirm the money arrived, then made %s invoice(s) %s paid by %s.',
      case o.provider when 'paynow' then 'PayNow transfer' else 'bank transfer' end, o.quantity,
      case when v_std then format('(%s: S$%s in all)', public.event_order_tickets(o.id), to_char(o.amount_total_cents / 100.0, 'FM999990.00'))  -- 564
           else 'of S$' || to_char(o.unit_amount_cents / 100.0, 'FM999990.00') end, coalesce(v_method, 'its method'));
  elsif s.mode = 'record_only' then
    v_would := 'recorded';
    v_note := 'A live key would have recorded this payment (the website is Record only): no invoice yet.';
  else
    v_would := 'invoiced';
    v_note := case when v_std then format('A live key would have made %s invoice(s) (%s: S$%s in all%s), paid by %s.',  -- 564
        o.quantity, public.event_order_tickets(o.id), to_char(o.amount_total_cents / 100.0, 'FM999990.00'),
        case when v_vip then format('; %s voucher(s) free with VIP', cardinality(s.vip_voucher_ids)) else '' end, coalesce(v_method, 'HitPay'))
      else format('A live key would have made %s invoice(s) of S$%s (VIP ticket, with %s voucher(s) free), paid by %s.',
        o.quantity, to_char(o.unit_amount_cents / 100.0, 'FM999990.00'), cardinality(s.vip_voucher_ids), coalesce(v_method, 'HitPay')) end;
  end if;
  return jsonb_build_object('would', v_would, 'note', v_note);
end $function$;

CREATE OR REPLACE FUNCTION public.event_vip_orders_list(p_event_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare s public.event_web_settings%rowtype; v_access boolean;
begin
  perform public.require_active_staff('{owner,admin,manager}');
  if not public.event_can_run(p_event_id) then
    raise exception 'You do not have access to this event' using errcode = '42501'; end if;
  select * into s from public.event_web_settings where event_id = p_event_id;
  if not found then return jsonb_build_object('settings', null, 'orders', '[]'::jsonb, 'can_close', public.is_owner_or_manager()); end if;
  v_access := public.user_has_store_access(s.store_id);
  return jsonb_build_object(
    'settings', jsonb_build_object('mode', s.mode, 'code', s.code,
      'store_name', (select st.name from public.stores st where st.id = s.store_id),
      'hitpay_method_name', (select pm.name from public.payment_methods pm where pm.id = s.hitpay_payment_method_id),
      'paynow_method_name', (select pm.name from public.payment_methods pm where pm.id = s.paynow_payment_method_id),
      'bank_method_name', (select pm.name from public.payment_methods pm where pm.id = s.bank_payment_method_id)),
    'can_close', public.is_owner_or_manager(),
    'orders', coalesce((select jsonb_agg(jsonb_build_object(
        'id', o.id, 'order_id', o.order_id, 'provider', o.provider, 'status', o.status, 'is_test', o.is_test,
        'livemode', o.livemode, 'unit_amount', o.unit_amount_cents / 100.0, 'quantity', o.quantity,
        'amount_total', o.amount_total_cents / 100.0, 'amount_paid', o.amount_paid_cents / 100.0,
        'payer_name', o.payer_name, 'payer_email', o.payer_email, 'payer_phone', o.payer_phone,
        'checkout_opened_at', o.checkout_opened_at, 'expires_at', o.expires_at,
        'expired', o.status = 'pending' and o.expires_at <= now(),
        'paid_at', o.paid_at, 'paid_on', o.paid_on, 'reference', o.reference,
        'hitpay_payment_request_id', o.hitpay_payment_request_id, 'hitpay_payment_id', o.hitpay_payment_id,
        'review_reason', o.review_reason, 'refusal', o.refusal, 'waiting_for_match', o.waiting_for_match,
        'test_note', o.test_note, 'test_would', o.test_would,
        'refunded_total', o.refunded_cents_total / 100.0, 'refund_noted_at', o.refund_noted_at,
        -- HitPay's refund is covered once the order's invoices are cancelled,
        -- refunded or deleted for that much, or (round 3: an Owner or Manager
        -- refunding part of a VIP whose voucher was used) that much money is
        -- recorded as refunded on them since they were last reopened.
        'refund_covered', o.refunded_cents_total <= coalesce((select round(sum(
                                                                case when i.deleted_at is not null or i.status::text in ('cancelled', 'refunded')
                                                                     then i.total_amount
                                                                     else coalesce((select sum(rf.amount) from public.invoice_refunds rf
                                                                                     where rf.invoice_id = i.id
                                                                                       and (i.reopened_at is null or rf.created_at > i.reopened_at)), 0) end) * 100)
                                                              from public.event_vip_order_people op
                                                              join public.invoices i on i.id = op.invoice_id
                                                             where op.order_ref = o.id), 0),
        'created_at', o.created_at,
        'people', coalesce((select jsonb_agg(jsonb_build_object('person_id', p.id, 'position', op.position,
                     'name', p.full_name, 'phone', p.phone, 'email', p.email, 'match', p.match, 'hold_reason', p.hold_reason,
                     'customer_id', p.customer_id, 'customer_name', c.full_name, 'days', to_jsonb(p.days),
                     'ticket', op.ticket, 'amount', coalesce(op.amount_cents, o.unit_amount_cents) / 100.0,  -- 564
                     'invoice_id', case when v_access then i.id end, 'invoice_no', case when v_access then i.invoice_no end,
                     'invoice_status', i.status) order by op.position)
                    from public.event_vip_order_people op
                    join public.event_registration_people p on p.id = op.person_id
                    left join public.customers c on c.id = p.customer_id
                    left join public.invoices i on i.id = op.invoice_id
                   where op.order_ref = o.id), '[]'::jsonb))
        order by o.created_at desc)
        from public.event_vip_orders o where o.event_id = p_event_id), '[]'::jsonb));
end $function$;

CREATE OR REPLACE FUNCTION public.event_web_sync(p_key_id uuid, p_body jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare k public.event_web_keys%rowtype; s public.event_web_settings%rowtype; e public.events%rowtype; v_test boolean;
  v_people jsonb; v_orders jsonb; v_free jsonb := '[]'; v_counter jsonb := '[]';
begin
  select * into k from public.event_web_keys where id = p_key_id;
  select * into e from public.events where id = k.event_id;
  v_test := k.kind = 'test';
  update public.event_web_settings
     set last_sync_at = case when v_test then last_sync_at else now() end,
         last_test_sync_at = case when v_test then now() else last_test_sync_at end
   where event_id = k.event_id
     and coalesce(case when v_test then last_test_sync_at else last_sync_at end, '-infinity'::timestamptz)
         <= now() - interval '60 seconds'
  returning * into s;
  if not found then
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'too_soon'); end if;

  select coalesce(jsonb_agg(jsonb_build_object(
      'key', p.id::text, 'source', 'website', 'registration_id', r.registration_id, 'position', p.position,
      'group_size', r.people_count, 'registered_at', coalesce(r.submitted_at, p.created_at),
      'name', p.full_name, 'phone', p.phone, 'email', p.email,
      'days', coalesce((select jsonb_agg(gd.day order by gd.day) from public.event_guest_days gd where gd.guest_id = g.id and not y.unpaid),
                       (select jsonb_agg(d order by d) from unnest(p.days) d)),
      'status', case when y.unpaid then 'unpaid'  -- 564: signed up, not on the list
                     when p.match = 'closed' or g.status = 'cancelled' or y.elsewhere then 'cancelled' else 'registered' end,
      'cancelled_reason', case when p.match = 'closed' then coalesce(p.resolution_note, 'Closed by staff')
                               when g.status = 'cancelled' and not y.unpaid then g.cancelled_reason
                               when y.elsewhere then 'On the guest list by another sign-up or ticket' end,  -- 564
      'vip', public.event_web_person_vip_state(p.id),
      'vip_invoice_no', coalesce(vo.invoice_no, case when vg.upgrade_of is not null then (select i.invoice_no from public.invoices i where i.id = vg.invoice_id) end),
      'vip_method', vo.method, 'vip_order_id', vo.order_id,
      -- 564: their place, and the payment of their entry fee (a Standard ticket).
      'entry', case when y.elsewhere then 'cancelled' else y.entry end,
      'entry_invoice_no', eo.invoice_no, 'entry_method', eo.method, 'entry_order_id', eo.order_id,
      'referral_code', case when r.referral_state <> 'none' then r.referral_code end,
      'registered_by', null,
      -- 436 (round 7): a website person's planning answers, by person (a test key's: none)
      'planning', case when p.is_test then null
                       else public.event_planning_record(coalesce(p.free_guest_id, p.vip_guest_id), p.id) - 'plan_id' - 'staff_id' end)
      order by r.created_at, p.position), '[]'::jsonb)
    into v_people
    from public.event_registration_people p
    join public.event_registrations r on r.id = p.registration_ref
    left join public.event_guests vg on vg.id = p.vip_guest_id
    left join public.event_guests g on g.id = case when vg.status = 'registered' then vg.id else p.free_guest_id end
    left join lateral (select o.order_id, i.invoice_no,
                              case o.provider when 'hitpay' then 'HitPay' when 'paynow' then 'PayNow' else 'Bank Transfer' end as method
                         from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                         left join public.invoices i on i.id = op.invoice_id
                        where op.person_id = p.id and op.ticket <> 'standard'  -- 564
                          and (o.status in ('invoiced', 'recorded', 'needs_review', 'test')
                               or (o.status = 'pending' and o.expires_at > now()))
                        order by (o.status = 'invoiced') desc, o.created_at desc limit 1) vo on true
    -- 564: the same for the entry fee; whether they are on the list, and by whose record (another of the same person's: a
    -- ticket from the counter, or a later sign-up, which has its own row here).
    left join lateral (select o.order_id, i.invoice_no,
                              case o.provider when 'hitpay' then 'HitPay' when 'paynow' then 'PayNow' else 'Bank Transfer' end as method
                         from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                         left join public.invoices i on i.id = op.invoice_id
                        where op.person_id = p.id and op.ticket = 'standard'
                          and (o.status in ('invoiced', 'recorded', 'needs_review', 'test')
                               or (o.status = 'pending' and o.expires_at > now()))
                        order by (o.status = 'invoiced') desc, o.created_at desc limit 1) eo on true
    cross join lateral (select public.event_web_person_entry(p.id) as entry, public.event_web_place(p.id) as place) z
    cross join lateral (select z.entry, p.match <> 'closed' and z.entry in ('unpaid', 'pending')
                                        and (p.is_test or (z.place is null and coalesce(g.source, 'ticket') = 'ticket')) as unpaid,
                               p.match <> 'closed' and z.place is not null and z.place is distinct from g.id as elsewhere) y
   where p.event_id = e.id and p.is_test = v_test;

  if not v_test then
    select coalesce(jsonb_agg(jsonb_build_object(
        'key', public.event_web_guest_key(case when g.source = 'free' then 'GUEST' else 'TICKET' end, g.id),
        'source', case when g.source = 'free' then 'staff' else 'counter' end,
        'registration_id', null, 'position', null, 'group_size', null, 'registered_at', g.created_at,
        'name', g.name, 'phone', g.phone, 'email', c.email,
        'days', coalesce((select jsonb_agg(gd.day order by gd.day) from public.event_guest_days gd where gd.guest_id = g.id), '[]'::jsonb),
        'status', g.status, 'cancelled_reason', g.cancelled_reason,
        'vip', case when g.source = 'ticket' and g.ticket_option_id = s.vip_option_id then
                      case when i.deleted_at is not null or i.status::text in ('cancelled', 'refunded') then 'refunded'
                           when i.status::text in ('paid', 'completed_foc') then 'paid' else 'pending' end
                    else 'none' end,
        'vip_invoice_no', case when g.source = 'ticket' and g.ticket_option_id = s.vip_option_id then i.invoice_no end,
        'vip_method', null, 'vip_order_id', null, 'referral_code', null,
        -- 564
        'entry', case when g.status <> 'registered' then 'cancelled'
                      when g.source = 'free' or i.status::text = 'completed_foc' or it.foc_quantity > 0 then 'free'
                      when i.status::text in ('paid', 'cancellation_requested', 'refund_requested') or g.upgrade_of is not null then 'paid' else 'pending' end,
        'entry_invoice_no', case when exists (select 1 from public.event_paid_entry q where q.standard_option_id = g.ticket_option_id) then i.invoice_no end,
        'entry_method', null, 'entry_order_id', null,
        'registered_by', rb.full_name,
        -- 436 (round 7): staff and counter guests' answers stay in the app (the sheet never lists them)
        'planning', null) order by g.created_at, g.id), '[]'::jsonb)
      into v_free
      from public.event_guests g
      left join public.customers c on c.id = g.customer_id
      left join public.invoices i on i.id = g.invoice_id
      left join public.invoice_items it on it.id = g.invoice_item_id  -- 564
      left join public.profiles rb on rb.id = g.registered_by
     where g.event_id = e.id
       -- 564: an entry fee paid on the website, refunded, and paid again: the person's own row has the new ticket
       and not exists (select 1 from public.event_vip_order_people op where op.invoice_item_id = g.invoice_item_id and op.ticket = 'standard')
       and not exists (select 1 from public.event_registration_people p
                        where p.free_guest_id = g.id or p.vip_guest_id = g.id);
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
      'order_id', o.order_id, 'provider', o.provider, 'status', o.status,
      'amount_cents', coalesce(o.amount_paid_cents, o.amount_total_cents),
      'paid_at', o.paid_at, 'paid_on', o.paid_on, 'reference', o.reference,
      'invoice_nos', coalesce((select jsonb_agg(i.invoice_no order by op.position) from public.event_vip_order_people op
                                 join public.invoices i on i.id = op.invoice_id where op.order_ref = o.id), '[]'::jsonb),
      'refunded_cents_total', o.refunded_cents_total,
      'person_ids', coalesce((select jsonb_agg(op.person_id order by op.position) from public.event_vip_order_people op
                               where op.order_ref = o.id), '[]'::jsonb),
      -- 564: what it buys each of them
      'people', coalesce((select jsonb_agg(jsonb_build_object('person_id', op.person_id, 'ticket', op.ticket,
                                    'price_cents', coalesce(op.amount_cents, o.unit_amount_cents), 'invoice_no', i.invoice_no) order by op.position)
                            from public.event_vip_order_people op left join public.invoices i on i.id = op.invoice_id
                           where op.order_ref = o.id), '[]'::jsonb)) order by o.created_at), '[]'::jsonb)
    into v_orders
    from public.event_vip_orders o
   where o.event_id = e.id and o.is_test = v_test and (o.status <> 'pending' or o.expires_at > now());

  return jsonb_build_object('ok', true, 'test', v_test, 'status', 'ok',
    'event', jsonb_build_object('code', s.code, 'title', e.name,
               'days', coalesce((select jsonb_agg(d.day order by d.day) from public.event_days d where d.event_id = e.id), '[]'::jsonb),
               'venue', s.venue),
    'people', v_people || v_free, 'vip_orders', v_orders);
end $function$;

CREATE OR REPLACE FUNCTION public.event_web_guest_extras(p_event_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare s public.event_web_settings%rowtype; v_access boolean; v_vh jsonb; v_dbl uuid[];
begin
  perform public.require_active_staff();
  if not public.event_can_run(p_event_id) then
    raise exception 'You do not have access to this event' using errcode = '42501'; end if;
  select * into s from public.event_web_settings where event_id = p_event_id;
  if not found then
    return jsonb_build_object('settings', null, 'guests', '[]'::jsonb, 'holds', '[]'::jsonb, 'gift_choices', '[]'::jsonb,
                              'vip_doubles', '[]'::jsonb,
                              'can_close_holds', public.is_owner_or_manager(), 'can_undo_gifts', public.is_owner_or_manager());
  end if;
  v_access := public.user_has_store_access(s.store_id);
  -- 436 round 8 (the owner, 21 Oct 2026: P1): the VIP payments customers hold (paid or
  -- waiting); a customer with two is flagged (one to refund) and counted once.
  select coalesce(jsonb_agg(to_jsonb(h)), '[]'::jsonb) into v_vh from public.event_vip_holders(p_event_id) h;
  select coalesce(array_agg(d.customer_id), '{}'::uuid[]) into v_dbl
    from (select h.customer_id from jsonb_to_recordset(v_vh) h(customer_id uuid)
           group by h.customer_id having count(*) > 1) d;
  return jsonb_build_object(
    'settings', jsonb_build_object('store_id', s.store_id,
                  'store_name', (select st.name from public.stores st where st.id = s.store_id),
                  'vip_option_id', s.vip_option_id, 'mode', s.mode, 'code', s.code, 'venue', s.venue,
                  'site_url', substring(s.sync_url from '^(https://[^/]+)'), 'gift_store_access', v_access),
    'guests', coalesce((
      select jsonb_agg(x.j) from (
        -- website people: their free and VIP records
        select jsonb_build_object('guest_id', g.id, 'person_id', p.id, 'website', true, 'is_test', p.is_test,
                 'registration_id', r.registration_id, 'position', p.position, 'group_size', r.people_count,
                 'parked', g.id = p.free_guest_id and g.status = 'cancelled' and coalesce(g.cancelled_reason, '') like 'Upgraded to VIP%',
                 'vip', public.event_web_person_vip_state(p.id),
                 'vip_guest', g.id = p.vip_guest_id,
                 'vip_double', coalesce(p.customer_id = any (v_dbl), false),
                 -- 564: a VIP upgrade of their website Standard ticket, sold by staff, has no order; the entry fee's is not VIP's.
                 'vip_invoice_no', case when v_access then coalesce(
                                     (select i.invoice_no from public.event_guests vu join public.invoices i on i.id = vu.invoice_id
                                       where vu.id = p.vip_guest_id and vu.upgrade_of is not null),
                                     (select i.invoice_no from public.event_vip_order_people op
                                     join public.event_vip_orders o on o.id = op.order_ref join public.invoices i on i.id = op.invoice_id
                                    where op.person_id = p.id and o.status = 'invoiced' and op.ticket <> 'standard' order by o.created_at desc limit 1)) end,
                 'vip_waiting', (select o.provider from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                                  where op.person_id = p.id and o.status in ('recorded', 'needs_review') and op.ticket <> 'standard' order by o.created_at desc limit 1),
                 -- 444 (the owner, 21 Oct 2026): an online payment started and not paid: a HitPay
                 -- checkout still open that HitPay has reported no payment for (until expires_at; people: how
                 -- many it is for, all of whom it closes for)
                 'vip_checkout', (select jsonb_build_object('order_id', o.order_id,
                                           'opened_at', coalesce(o.checkout_opened_at, o.created_at), 'expires_at', o.expires_at,
                                           'people', o.quantity)
                                    from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                                   where op.person_id = p.id and o.status = 'pending' and o.provider = 'hitpay' and o.expires_at > now()
                                     and o.hitpay_payment_id is null and o.hitpay_payment_request_id is null and o.paid_at is null
                                     and o.amount_paid_cents is null and op.ticket <> 'standard'  -- 564
                                   order by o.expires_at desc limit 1),
                 'hold', case when p.match = 'held' then jsonb_build_object('reason', p.hold_reason, 'held_at', p.created_at) end,
                 'closed', p.match = 'closed',
                 -- 449 (the owner, 22 Oct 2026): on their free record while they wait for staff after
                 -- signing up again once taken off the list (To match: put back, or closed)
                 'signed_up_again', case when g.id = p.free_guest_id and p.match <> 'closed' and not p.is_test
                                          and p.signed_up_again_at is not null and p.signed_up_again_resolved_at is null
                                          and g.status = 'cancelled' and coalesce(g.cancelled_reason, '') not like 'Upgraded to VIP%'
                                          and p.signed_up_again_at >= coalesce(g.cancelled_at, '-infinity'::timestamptz)
                                          and not exists (select 1 from public.event_guests vg
                                                           where vg.id = p.vip_guest_id and vg.status = 'registered')
                                    then jsonb_build_object('held_at', p.signed_up_again_at, 'days', to_jsonb(p.signed_up_again_days)) end,
                 'match', p.match,
                 'typed_email', p.email,
                 'referral', case when r.referral_state <> 'none' then jsonb_build_object('code', r.referral_code,
                               'state', r.referral_state, 'outcome', p.referral_outcome,
                               'affiliate_name', (select c.full_name from public.customers c where c.id = r.referrer_customer_id),
                               'note', public.event_web_referral_note(p.id)) end,
                 -- 526 (security audit of 17 Nov 2026, L11; the user, 18 Nov 2026): the list carries no
                 -- one's VIP link token any more (every staff login that can run the event could read
                 -- them all). vip_link_ready says "Copy VIP link" may be offered (not closed, not VIP, a
                 -- token); the page asks event_web_vip_link for one person's token per click, which
                 -- writes an Audit Log row. upgrade_token stays, always null, so an older page simply
                 -- hides its button.
                 'upgrade_token', null,
                 'vip_link_ready', coalesce(p.match <> 'closed' and public.event_web_person_vip_state(p.id) in ('none', 'refunded')
                                            and p.upgrade_token is not null, false),
                 'gift', (select jsonb_build_object('gift_id', gf.id, 'product_id', gf.product_id, 'product_name', pr.name,
                             'use_no', gf.use_no, 'day', gf.day, 'given_at', gf.given_at, 'given_by_name', gb.full_name)
                            from public.event_vip_gifts gf join public.products pr on pr.id = gf.product_id
                            left join public.profiles gb on gb.id = gf.given_by
                           where gf.guest_id = g.id and gf.undone_at is null)) as j
          from public.event_registration_people p
          join public.event_registrations r on r.id = p.registration_ref
          join public.event_guests g on g.id in (p.free_guest_id, p.vip_guest_id)
         where p.event_id = p_event_id
        union all
        -- VIP tickets sold at the counter
        select jsonb_build_object('guest_id', g.id, 'person_id', null, 'website', false, 'is_test', false,
                 'registration_id', null, 'position', null, 'group_size', null, 'parked', false,
                 'vip', case when i.deleted_at is not null or i.status::text in ('cancelled', 'refunded') then 'refunded'
                             when i.status::text in ('paid', 'completed_foc') then 'paid' else 'pending' end,
                 'vip_guest', true, 'vip_invoice_no', case when v_access then i.invoice_no end, 'vip_waiting', null,
                 'vip_double', coalesce(g.customer_id = any (v_dbl), false),
                 'hold', null, 'closed', false, 'match', null, 'typed_email', null, 'referral', null, 'upgrade_token', null,
                 'vip_link_ready', false, -- 526: a VIP sold at the counter has no VIP link
                 'gift', (select jsonb_build_object('gift_id', gf.id, 'product_id', gf.product_id, 'product_name', pr.name,
                             'use_no', gf.use_no, 'day', gf.day, 'given_at', gf.given_at, 'given_by_name', gb.full_name)
                            from public.event_vip_gifts gf join public.products pr on pr.id = gf.product_id
                            left join public.profiles gb on gb.id = gf.given_by
                           where gf.guest_id = g.id and gf.undone_at is null))
          from public.event_guests g
          left join public.invoices i on i.id = g.invoice_id
         where g.event_id = p_event_id and g.source = 'ticket' and g.ticket_option_id = s.vip_option_id
           and not exists (select 1 from public.event_registration_people p where p.vip_guest_id = g.id)) x), '[]'::jsonb),
    -- The customers a held person may be: those they were held for (425's
    -- holders, old numbers included, read once at registration), and whoever
    -- has their phone or their email's inbox now (as 433's list). 439 (the
    -- owner, 21 Oct 2026, answer 1): one a merge has since retired is listed
    -- as the record that kept it (event_web_kept_customer, along a chain),
    -- with the retired record it stands for (merged_from).
    'holds', coalesce((
      with keys as materialized (
        select x.id, public.customer_email_match_key(x.email) as k
          from public.customers x where x.deleted_at is null and x.email is not null)
      select jsonb_agg(jsonb_build_object('person_id', p.id, 'guest_id', p.free_guest_id, 'registration_id', r.registration_id,
               'position', p.position, 'group_size', r.people_count,
               -- 449 (the owner, 22 Oct 2026): someone staff took off the list who signed up again waits here
               -- too (reason signed_up_again, unless they also wait to be matched), until put back or closed
               'held_at', case when p.match = 'held' then p.created_at else p.signed_up_again_at end,
               'reason', case when p.match = 'held' then p.hold_reason else 'signed_up_again' end,
               'full_name', p.full_name, 'phone', p.phone, 'phone_norm', p.phone_norm, 'email', p.email, 'days', to_jsonb(p.days),
               'referral_note', public.event_web_referral_note(p.id),
               'signed_up_again', case when again.open then jsonb_build_object('held_at', p.signed_up_again_at,
                                    'days', to_jsonb(p.signed_up_again_days), 'removed_reason', fg.cancelled_reason,
                                    'removed_at', fg.cancelled_at) end,
               'vip_waiting', exists (select 1 from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                                       where op.person_id = p.id and o.status in ('recorded', 'needs_review', 'pending')),
               -- round 8: a VIP payment of theirs (paid, or a transfer sent) waits for the match
               'vip_payment', exists (select 1 from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                                       where op.person_id = p.id and o.status in ('recorded', 'needs_review')),
               -- 564: what that payment buys them ('standard': the entry fee alone); on_list: whether they are on the guest
               -- list while they wait (someone whose entry fee was taken online is not, until they are matched)
               'payment_ticket', (select op.ticket from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                                   where op.person_id = p.id and o.status in ('recorded', 'needs_review') order by o.created_at desc limit 1),
               'on_list', public.event_web_place(p.id) is not null,
               -- 444 (the owner, 21 Oct 2026): an online payment started and not paid (a HitPay checkout
               -- still open that HitPay has reported no payment for): it does not stop them being closed
               -- (it closes with them, for everyone on it: people)
               'vip_checkout', (select jsonb_build_object('order_id', o.order_id,
                                         'opened_at', coalesce(o.checkout_opened_at, o.created_at), 'expires_at', o.expires_at,
                                         'people', o.quantity)
                                  from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                                 where op.person_id = p.id and o.status = 'pending' and o.provider = 'hitpay' and o.expires_at > now()
                                   and o.hitpay_payment_id is null and o.hitpay_payment_request_id is null and o.paid_at is null
                                   and o.amount_paid_cents is null
                                 order by o.expires_at desc limit 1),
               'candidates', case when p.match <> 'held' then '[]'::jsonb else coalesce((
                 select jsonb_agg(jsonb_build_object('customer_id', c.id, 'full_name', c.full_name, 'phone', c.phone,
                          'email', c.email, 'created_at', c.created_at,
                          'phone_matches', coalesce(public.normalize_customer_phone(c.phone) = p.phone_norm, false)
                                           or (public.normalize_customer_phone(c.phone) is null and c.id = any (p.candidate_customer_ids)
                                               and p.hold_reason in ('phone_in_use', 'phone_and_email_in_use')),
                          'email_matches', coalesce(public.customer_email_match_key(c.email) = public.customer_email_match_key(p.email), false),
                          'name_matches', coalesce(public.normalize_customer_match_name(c.full_name) = public.normalize_customer_match_name(p.full_name)
                                                   or public.customer_names_match(c.full_name, p.full_name), false),
                          -- round 8: already a guest of this event: their days, and each VIP payment
                          -- they hold (paid with its invoice, or waiting)
                          'guest', (select case when gd.days is not null or gv.vips is not null
                                                then jsonb_build_object('days', coalesce(gd.days, '[]'::jsonb),
                                                                        'vips', coalesce(gv.vips, '[]'::jsonb)) end
                                      from (select jsonb_agg(distinct d.day order by d.day) as days
                                              from public.event_guests g2 join public.event_guest_days d on d.guest_id = g2.id
                                             where g2.event_id = p_event_id and g2.customer_id = c.id and g2.status = 'registered') gd,
                                           (select jsonb_agg(jsonb_build_object('state', h.state,
                                                     'invoice_no', case when v_access then h.invoice_no end)
                                                     order by h.since, h.invoice_no) as vips
                                              from jsonb_to_recordset(v_vh) h(customer_id uuid, state text, invoice_no text, since timestamptz)
                                             where h.customer_id = c.id) gv))
                          || coalesce((select jsonb_build_object('merged_from', jsonb_agg(jsonb_build_object(
                                                 'customer_id', mf.id, 'full_name', mf.full_name, 'phone', mf.phone, 'email', mf.email,
                                                 'phone_matches', coalesce(public.normalize_customer_phone(mf.phone) = p.phone_norm
                                                                           or (public.normalize_customer_phone(mf.phone) is null and mf.phone ~ '^[\s().0-9-]+$'
                                                                               and (public.inspect_customer_phone(mf.phone)->'candidates') ? p.phone_norm), false),
                                                 'email_matches', coalesce(public.customer_email_match_key(mf.email)
                                                                           = public.customer_email_match_key(p.email), false))
                                               order by mf.created_at, mf.id))
                                         from public.customers mf
                                        where mf.id = any (p.candidate_customer_ids) and mf.deleted_at is not null
                                          and public.event_web_kept_customer(mf.id) = c.id
                                       having count(*) > 0), '{}'::jsonb)
                          order by c.created_at)
                   -- 436: three lookups joined (the phone by its index), not one
                   -- scan of every customer per held person.
                   from (select public.event_web_kept_customer(u.id) as id from unnest(p.candidate_customer_ids) u(id)
                         union
                         select c2.id from public.customers c2
                          where c2.deleted_at is null and public.normalize_customer_phone(c2.phone) = p.phone_norm
                         union
                         select keys.id from keys where keys.k = (select public.customer_email_match_key(p.email))) m
                   join public.customers c on c.id = m.id
                  where c.deleted_at is null), '[]'::jsonb) end)
             order by case when p.match = 'held' then p.created_at else p.signed_up_again_at end, p.position)
        from public.event_registration_people p
        join public.event_registrations r on r.id = p.registration_ref
        -- 449: their free record, and whether they wait for staff after signing up again once taken off
        -- (not while their VIP record stands: they are on the list as VIP, as 436's sign-up has it)
        left join public.event_guests fg on fg.id = p.free_guest_id
        cross join lateral (select p.match <> 'closed' and p.signed_up_again_at is not null and p.signed_up_again_resolved_at is null
                                   and fg.status = 'cancelled' and coalesce(fg.cancelled_reason, '') not like 'Upgraded to VIP%'
                                   and p.signed_up_again_at >= coalesce(fg.cancelled_at, '-infinity'::timestamptz)
                                   and not exists (select 1 from public.event_guests vg
                                                    where vg.id = p.vip_guest_id and vg.status = 'registered') as open) again
       where p.event_id = p_event_id and not p.is_test and (p.match = 'held' or coalesce(again.open, false))
         -- 564: someone whose entry fee is still to be paid waits for nothing here until a payment of theirs has come
         and (p.free_guest_id is not null or p.vip_guest_id is not null
              or exists (select 1 from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                          where op.person_id = p.id and o.status in ('recorded', 'needs_review')))), '[]'::jsonb),
    'gift_choices', coalesce((select jsonb_agg(jsonb_build_object('product_id', pr.id, 'name', pr.name,
                       'stock', coalesce((select si.current_qty from public.store_inventory si
                                           where si.store_id = s.store_id and si.product_id = pr.id), 0)) order by u.n)
                     from unnest(s.gift_product_ids) with ordinality u(id, n)
                     join public.products pr on pr.id = u.id), '[]'::jsonb),
    -- round 8: customers holding two VIP payments for this event (paid or waiting): refund one
    'vip_doubles', coalesce((
      select jsonb_agg(jsonb_build_object('customer_id', c.id, 'full_name', c.full_name, 'vips', d.vips) order by c.full_name, c.id)
        from (select h.customer_id, jsonb_agg(jsonb_build_object('state', h.state,
                       'invoice_no', case when v_access then h.invoice_no end) order by h.since, h.invoice_no) as vips
                from jsonb_to_recordset(v_vh) h(customer_id uuid, state text, invoice_no text, since timestamptz)
               where h.customer_id = any (v_dbl)
               group by h.customer_id) d
        join public.customers c on c.id = d.customer_id), '[]'::jsonb),
    'can_close_holds', public.is_owner_or_manager(),
    'can_undo_gifts', public.is_owner_or_manager());
end $function$;

CREATE OR REPLACE FUNCTION public.event_web_readiness(p_event_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare s public.event_web_settings%rowtype; e public.events%rowtype; o public.event_ticket_options%rowtype;
  v_blocking jsonb := '[]'; v_errors jsonb := '[]'; v_warnings jsonb := '[]'; v_days integer; x uuid; v_name text;
  v_pj jsonb;
  q public.event_paid_entry%rowtype; n public.event_ticket_options%rowtype;  -- 564
begin
  select * into e from public.events where id = p_event_id;
  select * into s from public.event_web_settings where event_id = p_event_id;
  if s.event_id is null then
    return jsonb_build_object('blocking', '[]'::jsonb, 'errors', jsonb_build_array('The website settings are not saved yet.'),
                              'warnings', '[]'::jsonb);
  end if;
  select count(*) into v_days from public.event_days where event_id = p_event_id;
  if not exists (select 1 from public.event_stores es where es.event_id = p_event_id and es.store_id = s.store_id) then
    v_blocking := v_blocking || to_jsonb('The store is not one of the event''s stores.'::text); end if;
  if not exists (select 1 from public.profiles pr
                  where pr.id = s.acting_profile_id and pr.is_active and pr.deleted_at is null
                    and coalesce(pr.invitation_status, 'accepted') = 'accepted'
                    and pr.role in ('owner', 'admin', 'manager')
                    and (pr.role in ('owner', 'admin')
                         or exists (select 1 from public.user_store_assignments usa
                                     where usa.user_id = pr.id and usa.store_id = s.store_id))) then
    v_errors := v_errors || to_jsonb('The person who raises the invoices must be an active Owner, Admin or Manager of the store.'::text); end if;
  if s.vip_option_id is null then
    v_errors := v_errors || to_jsonb('Choose the VIP ticket.'::text);
  else
    select * into o from public.event_ticket_options where id = s.vip_option_id;
    if o.id is null or o.event_id <> p_event_id then
      v_blocking := v_blocking || to_jsonb('The VIP ticket is not a ticket of this event.'::text);
    else
      if o.days_count <> v_days then
        v_errors := v_errors || to_jsonb(format('The VIP ticket covers %s day(s), but the event has %s: VIP covers every day.', o.days_count, v_days)); end if;
      if o.price <= 0 then v_errors := v_errors || to_jsonb('The VIP ticket has no price.'::text); end if;
      if not o.is_active then v_warnings := v_warnings || to_jsonb('The VIP ticket is off sale: the website does not sell VIP.'::text); end if;
    end if;
  end if;
  -- 564: the entry fee.
  select * into q from public.event_paid_entry x2 where x2.event_id = p_event_id;
  if q.event_id is not null and not q.website then
    v_warnings := v_warnings || to_jsonb('Entry is paid at the counter, but the website still signs people up free.'::text);
  elsif q.event_id is not null then
    select * into n from public.event_ticket_options where id = q.standard_option_id;
    if n.days_count <> v_days then
      v_errors := v_errors || to_jsonb(format('The "%s" ticket covers %s day(s), but the event has %s: it covers every day.', n.name, n.days_count, v_days)); end if;
    if not n.is_active then
      v_warnings := v_warnings || to_jsonb(format('The "%s" ticket is off sale: the website takes no sign-ups.', n.name)); end if;
    select * into n from public.event_ticket_options where id = q.upgrade_option_id;
    if not n.is_active or n.days_count <> v_days then
      v_warnings := v_warnings || to_jsonb(format('The "%s" ticket is off sale, or does not cover every day: the website offers no VIP to someone who paid the entry fee.', n.name)); end if;
  end if;
  if cardinality(s.vip_voucher_ids) = 0 then
    v_warnings := v_warnings || to_jsonb('No vouchers come with VIP.'::text); end if;
  foreach x in array s.vip_voucher_ids loop
    select v.name into v_name from public.vouchers v where v.id = x and v.is_active and v.deleted_at is null;
    if v_name is null then
      v_blocking := v_blocking || to_jsonb('A VIP voucher is not an active voucher.'::text);
    else
      v_pj := public.voucher_price_for(s.store_id, x, true);
      if not coalesce((v_pj->>'has_price')::boolean, false) then
        v_errors := v_errors || to_jsonb(format('"%s" has no price at the store: give it one on the Vouchers page (it is free on the VIP invoice, but needs a price there).', v_name)); end if;
    end if;
  end loop;
  foreach x in array s.gift_product_ids loop
    select pr.name into v_name from public.products pr where pr.id = x and pr.is_active and pr.deleted_at is null;
    if v_name is null then
      v_blocking := v_blocking || to_jsonb('A gift is not an active product.'::text);
    elsif coalesce((select si.current_qty from public.store_inventory si where si.store_id = s.store_id and si.product_id = x), 0) <= 0 then
      v_warnings := v_warnings || to_jsonb(format('"%s" has no stock at the store.', v_name));
    end if;
  end loop;
  if cardinality(s.gift_product_ids) = 0 then
    v_warnings := v_warnings || to_jsonb('No gifts (socks or gloves) are chosen for VIPs.'::text); end if;
  if s.hitpay_payment_method_id is null
     or not exists (select 1 from public.payment_methods pm where pm.id = s.hitpay_payment_method_id and pm.is_active and pm.deleted_at is null) then
    v_errors := v_errors || to_jsonb('Choose an active payment method for HitPay payments.'::text); end if;
  if s.paynow_payment_method_id is not null
     and not exists (select 1 from public.payment_methods pm where pm.id = s.paynow_payment_method_id and pm.is_active and pm.deleted_at is null) then
    v_errors := v_errors || to_jsonb('The PayNow payment method is not active.'::text); end if;
  if s.bank_payment_method_id is not null
     and not exists (select 1 from public.payment_methods pm where pm.id = s.bank_payment_method_id and pm.is_active and pm.deleted_at is null) then
    v_errors := v_errors || to_jsonb('The bank transfer payment method is not active.'::text); end if;
  if s.paynow_payment_method_id is null then
    v_warnings := v_warnings || to_jsonb('No PayNow method: PayNow VIP orders cannot be invoiced until one is chosen.'::text); end if;
  if s.bank_payment_method_id is null then
    v_warnings := v_warnings || to_jsonb('No bank transfer method: bank transfer VIP orders cannot be invoiced until one is chosen.'::text); end if;
  if s.source_option_id is not null then
    if not exists (select 1 from public.customer_source_options so where so.id = s.source_option_id and so.is_active) then
      v_errors := v_errors || to_jsonb('The customer source is not active.'::text);
    elsif exists (select 1 from public.customer_source_options so where so.id = s.source_option_id and so.requires_details)
          and nullif(btrim(coalesce(s.source_details, '')), '') is null then
      v_blocking := v_blocking || to_jsonb('The customer source needs its details.'::text);
    end if;
  else
    v_warnings := v_warnings || to_jsonb('No customer source: new customers from the website get none.'::text);
  end if;
  if not exists (select 1 from public.event_web_keys k where k.event_id = p_event_id and k.kind = 'live' and k.revoked_at is null) then
    v_warnings := v_warnings || to_jsonb('No live key yet.'::text); end if;
  if s.sync_url is null then
    v_warnings := v_warnings || to_jsonb('No sync URL: the app does not nudge the website to update its sheet.'::text); end if;
  if exists (select 1 from public.event_days d where d.event_id = p_event_id and d.capacity is not null) then
    v_warnings := v_warnings || to_jsonb('A day has a capacity. The website never shows it, and does not stop at it.'::text); end if;
  if e.daily_start is null or e.daily_end is null then
    v_warnings := v_warnings || to_jsonb('The event has no start or finish time, so the website shows no hours: set them with Edit event.'::text); end if;
  if not e.is_active then
    v_warnings := v_warnings || to_jsonb('The event''s Tickets on sale is off: the website takes no registrations.'::text); end if;
  if s.talk_titles is null then
    v_warnings := v_warnings || to_jsonb('The talk titles are the suggested list: set the real ones under Talk titles once the speakers'' titles are known.'::text); end if;
  if s.mode = 'off' then
    v_warnings := v_warnings || to_jsonb('The website is Off: it takes no registrations or payments.'::text); end if;
  return jsonb_build_object('blocking', v_blocking, 'errors', v_blocking || v_errors, 'warnings', v_warnings);
end $function$;

CREATE OR REPLACE FUNCTION public.event_web_vip_link_request(p_key_hash text, p_request_id uuid, p_body jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  k public.event_web_keys%rowtype; s public.event_web_settings%rowtype;
  v_test boolean; v_answer jsonb; v_salt text; v_phone_in text; v_email_in text; v_phone text; v_email text;
  v_phone_key text; v_email_key text; v_outcome text; v_n integer; v_oldest timestamptz; v_site text;
  v_found boolean := false; v_ids uuid[] := '{}'; v_tokens text[] := '{}'; v_to text; v_sub text;
  v_row uuid := gen_random_uuid(); r record;
begin
  -- 554 ("Already registered? Get VIP", the owner, 3 Dec 2026): someone typed the phone and the
  -- email they registered with on the event's website. When both are those of people registered
  -- for this event (a live key: live people; a test key: test people) whose VIP state is 'none'
  -- and whose own VIP page would offer VIP now, the answer hands the event-website function what
  -- it needs to email their own VIP links to the email STORED on their registration (never the
  -- typed one). The edge function passes on nothing of this answer: the website always gets
  -- { ok, test, status: 'received' }. Every try is recorded with the phone and the email only as
  -- salted hashes. The limits (3 an hour and 5 a day per phone and per email, counting every try;
  -- 30 emails a day per event) say nothing to the caller; only the key's budget (60 tries in 10
  -- minutes) does, and it does not depend on what was typed.
  if jsonb_typeof(p_body) is distinct from 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_request', 'field', 'body'); end if;
  -- The key, as event_web_call checks it: by its SHA-256, one answer for unknown and revoked, a
  -- key of an event without website settings, a key of a deleted event.
  select * into k from public.event_web_keys where key_hash = p_key_hash and revoked_at is null;
  if not found then return jsonb_build_object('ok', false, 'error', 'bad_key'); end if;
  select * into s from public.event_web_settings where event_id = k.event_id;
  if not found then return jsonb_build_object('ok', false, 'error', 'bad_key'); end if;
  if exists (select 1 from public.events e where e.id = k.event_id and e.deleted_at is not null) then
    return jsonb_build_object('ok', false, 'error', 'bad_key'); end if;
  if (p_body->>'event') is distinct from s.code then
    return jsonb_build_object('ok', false, 'error', 'wrong_event'); end if;
  if k.last_used_at is null or k.last_used_at < now() - interval '1 minute' then
    update public.event_web_keys set last_used_at = now() where id = k.id;
  end if;
  if p_request_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_request', 'field', 'x-energia-request-id'); end if;
  -- The shape (the edge function checked it already): the field's path, never its value.
  if (p_body->>'type') is distinct from 'vip_link_request' then
    return jsonb_build_object('ok', false, 'error', 'invalid_request', 'field', 'type'); end if;
  if jsonb_typeof(p_body->'request') is distinct from 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_request', 'field', 'request'); end if;
  v_phone_in := case when jsonb_typeof(p_body #> '{request,phone}') = 'string' then btrim(p_body #>> '{request,phone}') end;
  if v_phone_in is null or char_length(v_phone_in) not between 1 and 20 or v_phone_in !~ '^[+0-9 ()-]+$'
     or v_phone_in !~ '[0-9]' then
    return jsonb_build_object('ok', false, 'error', 'invalid_request', 'field', 'request.phone'); end if;
  v_email_in := case when jsonb_typeof(p_body #> '{request,email}') = 'string' then btrim(p_body #>> '{request,email}') end;
  if v_email_in is null or char_length(v_email_in) not between 3 and 254
     or v_email_in !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_request', 'field', 'request.email'); end if;

  v_test := k.kind = 'test';
  v_answer := jsonb_build_object('ok', true, 'test', v_test, 'status', 'received');
  -- No salt: refuse whole (the edge function answers 503); never a key made without it.
  select x.salt into v_salt from public.event_vip_link_salt x where x.id;
  if v_salt is null then
    raise exception '554: the salt (public.event_vip_link_salt) is missing, so no try can be counted';
  end if;
  -- One at a time per event, so counting and recording cannot be raced.
  perform pg_advisory_xact_lock(hashtextextended('event-vip-link:' || k.event_id::text, 0));
  -- The same request again (a retry of one press): the same answer, and never a second email.
  if exists (select 1 from public.event_vip_link_requests q where q.key_id = k.id and q.request_id = p_request_id) then
    return v_answer; end if;
  -- The key's own budget, on this table alone: 60 tries in 10 minutes. Nothing is recorded.
  select count(*), min(q.created_at) into v_n, v_oldest from public.event_vip_link_requests q
   where q.key_id = k.id and q.created_at > now() - interval '10 minutes';
  if v_n >= 60 then
    return jsonb_build_object('ok', false, 'error', 'too_many_requests',
      'retry_after_seconds', greatest(1, ceil(600 - extract(epoch from now() - v_oldest)))::integer);
  end if;

  -- As registration keeps them: the phone by the customer phone policy (phone_norm), the email as
  -- sign-up compares it. An unreadable phone matches no one; its key is made of the digits typed.
  v_phone := public.normalize_customer_phone(v_phone_in);
  v_email := public.customer_email_match_key(v_email_in);
  v_phone_key := encode(sha256(convert_to(v_salt || '|phone|'
                   || coalesce(v_phone, 'typed:' || regexp_replace(v_phone_in, '[^0-9]', '', 'g')), 'UTF8')), 'hex');
  v_email_key := encode(sha256(convert_to(v_salt || '|email|' || coalesce(v_email, 'typed:' || lower(v_email_in)), 'UTF8')), 'hex');

  -- The limits count every earlier try of this event with the same key, whatever came of it.
  if (select count(*) from public.event_vip_link_requests q
       where q.event_id = k.event_id and q.phone_key = v_phone_key and q.created_at > now() - interval '1 hour') >= 3
     or (select count(*) from public.event_vip_link_requests q
          where q.event_id = k.event_id and q.phone_key = v_phone_key and q.created_at > now() - interval '24 hours') >= 5 then
    v_outcome := 'phone_limit';
  elsif (select count(*) from public.event_vip_link_requests q
          where q.event_id = k.event_id and q.email_key = v_email_key and q.created_at > now() - interval '1 hour') >= 3
     or (select count(*) from public.event_vip_link_requests q
          where q.event_id = k.event_id and q.email_key = v_email_key and q.created_at > now() - interval '24 hours') >= 5 then
    v_outcome := 'email_limit';
  end if;

  if v_outcome is null then
    -- Both must be theirs. A link goes only where the person's own page would offer VIP now
    -- (event_web_person_view's can_upgrade) and their VIP state is 'none'; never to someone closed
    -- by staff or waiting under To match; at most 10 (one form's people).
    for r in
      select p.id, p.email, p.upgrade_token, p.match, public.event_web_person_view(p.id) as view
        from public.event_registration_people p
       where p.event_id = k.event_id and p.is_test = v_test
         and v_phone is not null and p.phone_norm = v_phone
         and v_email is not null and p.email is not null and public.customer_email_match_key(p.email) = v_email
       order by p.created_at, p.position, p.id
    loop
      v_found := true;
      if r.match not in ('closed', 'held') and r.view->>'vip' = 'none'
         -- 564: someone whose entry fee is still to be paid has this link too (their page takes it, or VIP): the last one
         -- they signed up with, if they did so more than once
         and not (r.view->>'entry' = 'unpaid' and public.event_web_signed_up_again(r.id))
         and coalesce((r.view->>'can_upgrade')::boolean, false) and cardinality(v_ids) < 10 then
        v_ids := v_ids || r.id;
        v_tokens := v_tokens || r.upgrade_token;
        v_to := coalesce(v_to, btrim(r.email));
      end if;
    end loop;
    v_outcome := case when not v_found then 'no_match' when cardinality(v_ids) = 0 then 'not_available' end;
  end if;
  if v_outcome is null then
    -- Where the links point: the site of the Website tab's Sync URL, as the Guests tab shows it.
    v_site := substring(s.sync_url from '^(https://[^/]+)');
    if v_site is null then v_outcome := 'no_site'; end if;
  end if;
  if v_outcome is null then
    -- 30 emails a day per event; only emails count here.
    if (select count(*) from public.event_vip_link_requests q
         where q.event_id = k.event_id and q.outcome = 'queued' and q.created_at > now() - interval '24 hours') >= 30 then
      v_outcome := 'day_limit';
    else
      v_outcome := 'queued';
    end if;
  end if;

  -- One row for every try that got this far, matched or not.
  insert into public.event_vip_link_requests (id, event_id, key_id, request_id, is_test, phone_key, email_key, outcome, person_ids)
  values (v_row, k.event_id, k.id, p_request_id, v_test, v_phone_key, v_email_key, v_outcome,
          case when v_outcome = 'queued' then v_ids else '{}'::uuid[] end);
  -- A live key's email: one Audit Log row per person (as 526's Copy VIP link), as the settings'
  -- acting profile. Never the token, the phone or the email. A test key writes none.
  if v_outcome = 'queued' and not v_test then
    v_sub := current_setting('request.jwt.claim.sub', true);
    perform set_config('request.jwt.claim.sub', s.acting_profile_id::text, true);
    perform public.write_audit_ex('event_registration_people', p.id, 'event_web_vip_link_emailed', null,
              jsonb_build_object('event_id', k.event_id, 'person_id', p.id, 'free_guest_id', p.free_guest_id,
                                 'vip_guest_id', p.vip_guest_id, 'position', p.position, 'request', v_row),
              'events', null, s.store_id)
       from public.event_registration_people p where p.id = any (v_ids);
    perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
  end if;
  -- A few hundred old rows at a time: tries are kept 30 days.
  delete from public.event_vip_link_requests
   where ctid in (select ctid from public.event_vip_link_requests where created_at < now() - interval '30 days' limit 300);

  if v_outcome = 'queued' then
    return v_answer || jsonb_build_object('deliver', jsonb_build_object(
      'id', v_row, 'to', v_to, 'site_url', v_site,
      'event_title', (select e.name from public.events e where e.id = k.event_id),
      'tokens', to_jsonb(v_tokens)));
  end if;
  return v_answer;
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
      join public.event_vip_order_people op on op.order_ref = h.id and op.ticket <> 'standard'  -- 564: the entry fee alone is no VIP place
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

CREATE OR REPLACE FUNCTION public.event_vip_holders(p_event_id uuid)
 RETURNS TABLE(customer_id uuid, state text, invoice_id uuid, invoice_no text, person_id uuid, guest_id uuid, since timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 436 (round 8, the owner 21 Oct 2026: P1): each VIP payment of the event that a customer
  -- holds, paid or waiting, so the Event page can say when one customer has two (one to
  -- refund): a website person's VIP invoice still standing (paid; or reopened or part paid:
  -- waiting) and each of their VIP payments not invoiced yet (a HitPay payment or a transfer
  -- waiting for a Manager; a checkout opened but not paid is not a payment); and a VIP ticket
  -- sold at the counter still on the guest list (paid, or its invoice not paid yet: waiting).
  -- Not a test key's, a closed person's, or someone held (no customer yet: the To match panel
  -- shows their own payment).
  select p.customer_id, case when i.status::text in ('paid', 'completed_foc') then 'paid' else 'waiting' end,
         i.id, i.invoice_no, p.id, coalesce(p.vip_guest_id, p.free_guest_id), o.created_at
    from public.event_registration_people p
    join public.event_vip_order_people op on op.person_id = p.id
    join public.event_vip_orders o on o.id = op.order_ref
    left join public.invoices i on i.id = op.invoice_id and o.status = 'invoiced'
   where p.event_id = p_event_id and not p.is_test and p.match <> 'closed' and p.customer_id is not null
     and op.ticket <> 'standard'  -- 564: the entry fee alone is no VIP payment
     and ((o.status = 'invoiced' and i.id is not null and i.deleted_at is null
           and i.status::text not in ('cancelled', 'refunded'))
          or o.status in ('recorded', 'needs_review'))
  union all
  select g.customer_id, case when i.status::text in ('paid', 'completed_foc') then 'paid' else 'waiting' end,
         i.id, i.invoice_no, null::uuid, g.id, g.created_at
    from public.event_web_settings s
    join public.event_guests g on g.event_id = s.event_id and g.source = 'ticket' and g.ticket_option_id = s.vip_option_id
    join public.invoices i on i.id = g.invoice_id
   where s.event_id = p_event_id and g.status = 'registered' and g.customer_id is not null
     and i.deleted_at is null and i.status::text not in ('cancelled', 'refunded')
     and not exists (select 1 from public.event_registration_people p2 where p2.vip_guest_id = g.id
                        -- 564: an upgrade staff sold to someone of the website is theirs, with no website order
                        and (g.upgrade_of is null or exists (select 1 from public.event_vip_order_people op2
                                                              where op2.person_id = p2.id and op2.invoice_item_id = g.invoice_item_id)))
$function$;

CREATE OR REPLACE FUNCTION public.trg_event_vip_guest_follow()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare p public.event_registration_people%rowtype;
  v_ticket text;  -- 564
begin
  if new.status is not distinct from old.status then return null; end if;
  select * into p from public.event_registration_people where vip_guest_id = new.id;
  if not found and new.status = 'registered' and new.source = 'ticket' and new.invoice_item_id is not null then
    -- 436: an older VIP invoice of theirs reopened once a newer one was
    -- cancelled (the parked-guest trigger refuses it while a newer one
    -- stands): that ticket's record is their VIP record again.
    select p2.* into p from public.event_vip_order_people op
      join public.event_registration_people p2 on p2.id = op.person_id
     where op.invoice_item_id = new.invoice_item_id
     order by p2.created_at limit 1;
    -- 564: their entry fee's ticket (Standard) is their first record, not a VIP one: it is that again if an older one
    -- comes back while no other stands.
    select op.ticket into v_ticket from public.event_vip_order_people op where op.person_id = p.id and op.invoice_item_id = new.invoice_item_id;
    if v_ticket = 'standard' then
      update public.event_registration_people set free_guest_id = new.id, updated_at = now()
       where id = p.id and free_guest_id is distinct from new.id
         and not exists (select 1 from public.event_guests f where f.id = p.free_guest_id and f.status = 'registered');
      return null; end if;
    if p.id is not null then
      update public.event_registration_people set vip_guest_id = new.id, updated_at = now() where id = p.id;
    end if;
  end if;
  if p.id is null or p.free_guest_id is null then return null; end if;
  -- 564: a VIP record that stands on a Standard ticket: trg_event_upgrade_follow puts that one aside and brings it back.
  if new.upgrade_of is not null then return null; end if;
  perform set_config('energia.vip_guest_follow', '1', true);
  if new.status = 'cancelled' then
    insert into public.event_guest_days (guest_id, day, attended_at, checked_in_by, check_in_code)
    select p.free_guest_id, d.day, d.attended_at, d.checked_in_by, d.check_in_code
      from public.event_guest_days d where d.guest_id = new.id and d.attended_at is not null
    on conflict (guest_id, day) do update
      set attended_at = coalesce(event_guest_days.attended_at, excluded.attended_at),
          checked_in_by = case when event_guest_days.attended_at is null then excluded.checked_in_by else event_guest_days.checked_in_by end,
          check_in_code = case when event_guest_days.attended_at is null then excluded.check_in_code else event_guest_days.check_in_code end;
    update public.event_guests
       set status = 'registered', cancelled_reason = null, cancelled_at = null, updated_at = now()
     where id = p.free_guest_id and status = 'cancelled' and cancelled_reason like 'Upgraded to VIP%';
  else
    update public.event_guest_days vd
       set attended_at = fd.attended_at, checked_in_by = fd.checked_in_by, check_in_code = fd.check_in_code
      from public.event_guest_days fd
     where fd.guest_id = p.free_guest_id and vd.guest_id = new.id and vd.day = fd.day
       and fd.attended_at is not null and vd.attended_at is null;
    update public.event_guests
       set status = 'cancelled', cancelled_at = now(), updated_at = now(),
           cancelled_reason = 'Upgraded to VIP · ' || coalesce((select i.invoice_no from public.invoices i where i.id = new.invoice_id), '')
     where id = p.free_guest_id and status = 'registered';
  end if;
  perform set_config('energia.vip_guest_follow', '', true);
  return null;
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

CREATE OR REPLACE FUNCTION public.event_registration_close(p_person_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare p public.event_registration_people%rowtype; v_state text; v_inv_no text;
  v_closed jsonb := '[]'::jsonb; c record; v_again boolean;
begin
  perform public.require_active_staff('{owner,manager}');
  -- 444 (the owner, 21 Oct 2026: "Staff can close it"): their checkouts not
  -- paid are taken first, as a HitPay payment takes them (the order's lock,
  -- then its row), so a payment arriving now is either seen below or waits
  -- until this is done (and then finds the checkout closed).
  perform pg_advisory_xact_lock(hashtextextended('event-vip-order:' || x.order_id, 0))
     from (select o.order_id from public.event_vip_order_people op
             join public.event_vip_orders o on o.id = op.order_ref
            where op.person_id = p_person_id and o.status = 'pending' order by o.order_id) x;
  perform 1 from public.event_vip_orders o
   where o.status = 'pending' and o.id in (select op.order_ref from public.event_vip_order_people op where op.person_id = p_person_id)
   order by o.id for update;
  select * into p from public.event_registration_people where id = p_person_id for update;
  if not found then raise exception 'Registration not found'; end if;
  if not public.event_can_run(p.event_id) then
    raise exception 'You do not have access to this event' using errcode = '42501'; end if;
  if not public.user_has_store_access((select s.store_id from public.event_web_settings s where s.event_id = p.event_id)) then
    raise exception 'You do not have access to this event''s store' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason'; end if;
  if p.match = 'closed' then raise exception 'This registration is already closed.'; end if;
  -- 449 (the owner, 22 Oct 2026: "staff put them back or close it"): someone
  -- staff took off the list who signed up again (not waiting to be matched):
  -- Close leaves them off. Their guest record stays cancelled and their
  -- registration as it is (so signing up again holds them again); the hold is
  -- closed, and each HitPay checkout of theirs not paid closes with it, as
  -- below (444). A Close from a page that did not see the hold dealt with
  -- (put back, or closed) changes nothing. While their VIP record stands they
  -- are not held (as below: "is VIP").
  if p.match <> 'held' and p.signed_up_again_at is not null then
    v_again := p.signed_up_again_resolved_at is null and not p.is_test
               and exists (select 1 from public.event_guests fg
                            where fg.id = p.free_guest_id and fg.status = 'cancelled'
                              and coalesce(fg.cancelled_reason, '') not like 'Upgraded to VIP%'
                              and p.signed_up_again_at >= coalesce(fg.cancelled_at, '-infinity'::timestamptz))
               and not exists (select 1 from public.event_guests vg where vg.id = p.vip_guest_id and vg.status = 'registered');
    if not v_again and p.signed_up_again_resolved_at is not null then
      raise exception 'This registration is not waiting for staff any more.'; end if;
    if v_again then
      -- 450 (the owner, 22 Oct 2026: "Small follow-up after 449"): as 444's
      -- Close of a registration (below), not while a VIP payment of theirs
      -- waits on Website orders (money taken or a transfer sent: needs review
      -- or recorded, or a HitPay payment not dealt with yet, whatever its
      -- expiry). Only an online checkout not paid does not stop it: it closes
      -- with the hold (below).
      if exists (select 1 from public.event_vip_order_people op
                   join public.event_vip_orders o on o.id = op.order_ref
                  where op.person_id = p.id
                    and (o.status in ('recorded', 'needs_review')
                         or (o.status = 'pending'
                             and not (o.provider = 'hitpay' and o.hitpay_payment_id is null and o.hitpay_payment_request_id is null
                                      and o.paid_at is null and o.amount_paid_cents is null)))) then
        raise exception 'A VIP payment for % is waiting: deal with it on Website orders first.', p.full_name; end if;
      update public.event_registration_people
         set signed_up_again_resolved_at = now(), updated_at = now()
       where id = p.id;
      -- 444's: their HitPay checkouts not paid (the order locks were taken above) are dismissed, audited.
      for c in
        update public.event_vip_orders o
           set status_before_dismiss = o.status, reason_before_dismiss = o.review_reason, status = 'dismissed',
               review_reason = 'Checkout closed: ' || btrim(p_reason), updated_at = now(), updated_by = auth.uid()
         where o.status = 'pending' and o.provider = 'hitpay' and o.hitpay_payment_id is null and o.hitpay_payment_request_id is null
           and o.paid_at is null and o.amount_paid_cents is null
           and o.id in (select op.order_ref from public.event_vip_order_people op where op.person_id = p.id)
        returning o.id, o.order_id, o.expires_at, o.quantity, o.is_test
      loop
        perform public.write_audit_ex('event_vip_orders', c.id, 'event_vip_checkout_closed',
          jsonb_build_object('status', 'pending', 'expires_at', c.expires_at),
          jsonb_build_object('order_id', c.order_id, 'status', 'dismissed', 'review_reason', 'Checkout closed: ' || btrim(p_reason),
                             'people', c.quantity, 'with_registration', p.id, 'open', c.expires_at > now()),
          'events', btrim(p_reason), (select s.store_id from public.event_web_settings s where s.event_id = p.event_id));
        v_closed := v_closed || jsonb_build_object('order_id', c.order_id, 'people', c.quantity, 'open', c.expires_at > now());
      end loop;
      perform public.write_audit_ex('event_registration_people', p.id, 'event_registration_signed_up_again_closed',
        jsonb_build_object('signed_up_again_at', p.signed_up_again_at, 'days_asked', to_jsonb(p.signed_up_again_days)),
        jsonb_build_object('left_off', true, 'guest_id', p.free_guest_id)
        || case when jsonb_array_length(v_closed) > 0 then jsonb_build_object('checkouts_closed', v_closed) else '{}'::jsonb end,
        'events', btrim(p_reason), (select s.store_id from public.event_web_settings s where s.event_id = p.event_id));
      return jsonb_build_object('ok', true, 'checkouts_closed', v_closed, 'signed_up_again', 'closed');
    end if;
  end if;
  v_state := public.event_web_person_vip_state(p.id);
  if v_state = 'paid' then raise exception '% is VIP: cancel or refund their VIP invoice instead.', p.full_name; end if;
  if v_state = 'pending' then
    -- Their VIP invoice not paid in full (reopened): that invoice, not Website orders.
    select i.invoice_no into v_inv_no from public.event_vip_order_people op
      join public.event_vip_orders o on o.id = op.order_ref
      join public.invoices i on i.id = op.invoice_id
     where op.person_id = p.id and o.status = 'invoiced' and i.deleted_at is null
       and i.status::text not in ('paid', 'completed_foc', 'cancelled', 'refunded')
     order by i.created_at desc limit 1;
    if v_inv_no is not null then
      raise exception '%''s VIP invoice % is waiting to be paid: cancel or refund it instead.', p.full_name, v_inv_no; end if;
    -- 444: an online payment started and not paid (a HitPay checkout HitPay
    -- has reported no payment for) does not stop it: it is closed with the
    -- registration, below. Anything else waiting (money taken, a transfer
    -- sent, a test's) is dealt with on Website orders first, as before.
    if exists (select 1 from public.event_vip_order_people op
                 join public.event_vip_orders o on o.id = op.order_ref
                where op.person_id = p.id
                  and ((o.status = 'pending' and o.expires_at > now()
                        and not (o.provider = 'hitpay' and o.hitpay_payment_id is null and o.hitpay_payment_request_id is null
                                 and o.paid_at is null and o.amount_paid_cents is null))
                       or o.status in ('recorded', 'needs_review')
                       or (o.status = 'test' and o.test_would in ('recorded', 'needs_review')))) then
      raise exception 'A VIP payment for % is waiting: deal with it on Website orders first.', p.full_name; end if;
  end if;
  -- 564: the same for the entry fee: a Standard ticket of theirs stands (its invoice is cancelled or refunded instead), or
  -- a payment for one waits.
  select public.event_invoice_label(g.invoice_id) into v_inv_no from public.event_guests g
   where g.id = p.free_guest_id and g.source = 'ticket' and g.status = 'registered';
  if v_inv_no is not null then
    raise exception '% has a Standard ticket (%): cancel or refund its invoice instead.', p.full_name, v_inv_no; end if;
  if exists (select 1 from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
              where op.person_id = p.id and op.ticket = 'standard'
                and (o.status in ('recorded', 'needs_review') or (o.status = 'test' and o.test_would in ('recorded', 'needs_review')))) then
    raise exception 'A payment for % is waiting: deal with it on Website orders first.', p.full_name; end if;
  if exists (select 1 from public.event_guest_days gd where gd.guest_id = p.free_guest_id and gd.attended_at is not null) then
    raise exception '% has already checked in. Undo the check-in first if they did not come.', p.full_name; end if;
  update public.event_guests set status = 'cancelled', cancelled_reason = 'Closed: ' || btrim(p_reason), cancelled_at = now(),
         updated_at = now(), updated_by = auth.uid()
   where id = p.free_guest_id and status = 'registered';
  update public.event_registration_people
     set match = 'closed', resolved_by = auth.uid(), resolved_at = now(), resolution_note = btrim(p_reason), updated_at = now()
   where id = p.id;
  -- 444: each HitPay checkout of theirs not paid (open, or expired) is closed
  -- with it: dismissed, "Checkout closed: <reason>", and audited. A checkout
  -- for several people closes for all of them (the others may start a new
  -- one). A payment HitPay reports for it later waits on Website orders
  -- (needs review: refund it, or invoice it by hand), never invoiced by
  -- itself.
  for c in
    update public.event_vip_orders o
       set status_before_dismiss = o.status, reason_before_dismiss = o.review_reason, status = 'dismissed',
           review_reason = 'Checkout closed: ' || btrim(p_reason), updated_at = now(), updated_by = auth.uid()
     where o.status = 'pending' and o.provider = 'hitpay' and o.hitpay_payment_id is null and o.hitpay_payment_request_id is null
       and o.paid_at is null and o.amount_paid_cents is null
       and o.id in (select op.order_ref from public.event_vip_order_people op where op.person_id = p.id)
    returning o.id, o.order_id, o.expires_at, o.quantity, o.is_test
  loop
    perform public.write_audit_ex('event_vip_orders', c.id, 'event_vip_checkout_closed',
      jsonb_build_object('status', 'pending', 'expires_at', c.expires_at),
      jsonb_build_object('order_id', c.order_id, 'status', 'dismissed', 'review_reason', 'Checkout closed: ' || btrim(p_reason),
                         'people', c.quantity, 'with_registration', p.id, 'open', c.expires_at > now()),
      'events', btrim(p_reason), (select s.store_id from public.event_web_settings s where s.event_id = p.event_id));
    v_closed := v_closed || jsonb_build_object('order_id', c.order_id, 'people', c.quantity, 'open', c.expires_at > now());
  end loop;
  perform public.write_audit_ex('event_registration_people', p.id, 'event_registration_closed',
    jsonb_build_object('match', p.match, 'hold_reason', p.hold_reason),
    jsonb_build_object('match', 'closed')
    || case when jsonb_array_length(v_closed) > 0 then jsonb_build_object('checkouts_closed', v_closed) else '{}'::jsonb end,
    'events', btrim(p_reason), (select s.store_id from public.event_web_settings s where s.event_id = p.event_id));
  return jsonb_build_object('ok', true, 'checkouts_closed', v_closed);
end $function$;

CREATE OR REPLACE FUNCTION public.event_entry(p_event_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare r public.event_paid_entry%rowtype; v_vip uuid; v_customers uuid[]; v_ends text[];
  v_set jsonb;  -- 564
begin
  -- 561: for the event's pages: its Standard, VIP and upgrade tickets, who was upgraded from which Standard ticket, and
  -- the free website sign-ups to look at (nothing is changed or charged for them here).
  perform public.require_active_staff();
  perform public.inventory_manager_guard('stock');
  if not public.event_can_run(p_event_id) then raise exception 'You do not have access to this event' using errcode = '42501'; end if;
  select * into r from public.event_paid_entry p where p.event_id = p_event_id;
  -- 564: free or paid is a setting now (event_entry_save): who may change it, and why it cannot be paid yet. website: the
  -- website takes the entry fee at sign-up. unpaid: signed up there and still to pay, one line for each person (their last
  -- sign-up); waiting: what of theirs waits, if anything.
  select w.vip_option_id into v_vip from public.event_web_settings w where w.event_id = p_event_id;
  v_set := jsonb_build_object('website', coalesce(r.website, false), 'can_set', public.is_manager_or_above(),
    'set_problem', public.event_entry_problem(p_event_id),
    'vip_price', (select o.price from public.event_ticket_options o where o.id = v_vip),
    'unpaid', coalesce((select jsonb_agg(jsonb_build_object('person_id', p.id, 'name', p.full_name, 'phone', p.phone, 'email', p.email, 'days', to_jsonb(p.days),
                                 'signed_up_at', coalesce(rg.submitted_at, p.created_at), 'vip_wanted', p.vip_requested, 'entry', x.entry,
                                 'waiting', (select o.provider from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
                                              where op.person_id = p.id and o.status in ('recorded', 'needs_review') order by o.created_at desc limit 1))
                               order by p.created_at desc, p.position)
                          from public.event_registration_people p join public.event_registrations rg on rg.id = p.registration_ref
                          cross join lateral (select public.event_web_person_entry(p.id) as entry) x
                         where p.event_id = p_event_id and not p.is_test and p.match <> 'closed' and x.entry in ('unpaid', 'pending')
                           and not exists (select 1 from public.event_guests f where f.id = p.free_guest_id and f.source = 'free')
                           and public.event_web_place(p.id) is null and not public.event_web_signed_up_again(p.id)), '[]'::jsonb));
  if r.event_id is null then return jsonb_build_object('paid_entry', false) || v_set; end if;
  -- The ticket guests' customers and phone ends, read once: only a sign-up that fits one of them is compared in full.
  select array_agg(distinct g.customer_id) filter (where g.customer_id is not null),
         array_agg(distinct public.event_phone_end(g.phone)) || array_agg(distinct public.event_phone_end(c.phone)) into v_customers, v_ends
    from public.event_guests g left join public.customers c on c.id = g.customer_id
   where g.event_id = p_event_id and g.source = 'ticket' and g.status = 'registered';
  return v_set || jsonb_build_object('paid_entry', true,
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

CREATE OR REPLACE FUNCTION public.event_registration_attach(p_person_id uuid, p_customer_id uuid, p_note text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare p public.event_registration_people%rowtype; c public.customers%rowtype; r public.event_registrations%rowtype;
  v_outcome text; v_retry jsonb; v_kept uuid;
begin
  perform public.require_active_staff('{owner,admin,manager,staff}');
  select * into p from public.event_registration_people where id = p_person_id;
  if not found then raise exception 'Registration not found'; end if;
  if not public.event_can_run(p.event_id) then
    raise exception 'You do not have access to this event' using errcode = '42501'; end if;
  -- 436: as 415's web_order_resolve: the store the website's customers and
  -- invoices are made at (a match may invoice a waiting VIP payment).
  if not public.user_has_store_access((select s.store_id from public.event_web_settings s where s.event_id = p.event_id)) then
    raise exception 'You do not have access to this event''s store' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_note, ''))) < 3 then
    raise exception 'Add a short note on how you confirmed this is the same person.'; end if;
  -- 564: their open checkouts' locks first, as a HitPay payment takes them (444): a payment arriving at this moment is
  -- either kept before this, and invoiced below, or comes after it and finds them matched.
  perform pg_advisory_xact_lock(hashtextextended('event-vip-order:' || x.order_id, 0))
     from (select o.order_id from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
            where op.person_id = p_person_id and o.status = 'pending' order by o.order_id) x;
  perform pg_advisory_xact_lock(hashtextextended('customer-identity:' || p.phone_norm, 0));
  perform pg_advisory_xact_lock(hashtextextended('event-registration:' || p.event_id::text, 0));
  select * into p from public.event_registration_people where id = p_person_id for update;
  if p.match <> 'held' then raise exception 'This registration is not waiting to be matched.'; end if;
  select * into c from public.customers where id = p_customer_id for update;
  if not found then raise exception 'Customer not found.'; end if;
  -- 439 (the owner, 21 Oct 2026, answer 1): a record a merge has retired (the
  -- page listed it before the merge) is the record that kept it, along a chain.
  if c.deleted_at is not null then
    -- each pass takes a fresh look: a record merged while this one waited for its lock is followed again
    for i in 1 .. 20 loop
      v_kept := public.event_web_kept_customer(c.id);
      if v_kept is null then raise exception 'Customer not found.'; end if;
      select * into c from public.customers where id = v_kept for update;
      if not found then raise exception 'Customer not found.'; end if;
      exit when c.deleted_at is null;
    end loop;
    if c.deleted_at is not null then raise exception 'Customer not found.'; end if;
  end if;
  select * into r from public.event_registrations where id = p.registration_ref;
  perform public.event_web_fill_customer(c.id, p.id);
  update public.event_guests set customer_id = c.id, updated_at = now(), updated_by = auth.uid()
   where id in (p.free_guest_id, p.vip_guest_id);
  v_outcome := public.event_web_apply_referral(p.id, c.id);
  update public.event_registration_people
     set customer_id = c.id, match = 'staff_attached', resolved_by = auth.uid(), resolved_at = now(),
         resolution_note = btrim(p_note), referral_outcome = v_outcome, updated_at = now()
   where id = p.id;
  perform public.write_audit_ex('event_registration_people', p.id, 'event_registration_matched',
    jsonb_build_object('typed_name', p.full_name, 'typed_phone', p.phone, 'typed_email', p.email),
    jsonb_build_object('customer_id', c.id, 'hold_reason', p.hold_reason, 'registration_id', r.registration_id,
                       'suggested_customer', c.id = any (p.candidate_customer_ids)
                                             or exists (select 1 from public.customers m
                                                         where m.id = any (p.candidate_customer_ids) and m.deleted_at is not null
                                                           and public.event_web_kept_customer(m.id) = c.id),
                       'referral_outcome', v_outcome)
    || case when v_kept is not null then jsonb_build_object('asked_customer_id', p_customer_id, 'merged_into', v_kept) else '{}'::jsonb end,
    'events', btrim(p_note), (select s.store_id from public.event_web_settings s where s.event_id = p.event_id));
  v_retry := public.event_vip_retry_after_match(p.id);
  return jsonb_build_object('ok', true, 'customer_id', c.id, 'vip_orders', v_retry);
end $function$;

CREATE OR REPLACE FUNCTION public.event_registration_create_customer(p_person_id uuid, p_note text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare p public.event_registration_people%rowtype; r public.event_registrations%rowtype; v_new jsonb; v_retry jsonb;
begin
  perform public.require_active_staff('{owner,admin,manager,staff}');
  select * into p from public.event_registration_people where id = p_person_id;
  if not found then raise exception 'Registration not found'; end if;
  if not public.event_can_run(p.event_id) then
    raise exception 'You do not have access to this event' using errcode = '42501'; end if;
  if not public.user_has_store_access((select s.store_id from public.event_web_settings s where s.event_id = p.event_id)) then
    raise exception 'You do not have access to this event''s store' using errcode = '42501'; end if;
  -- 564: their open checkouts' locks first, as a HitPay payment takes them (444): a payment arriving at this moment is
  -- either kept before this, and invoiced below, or comes after it and finds them matched.
  perform pg_advisory_xact_lock(hashtextextended('event-vip-order:' || x.order_id, 0))
     from (select o.order_id from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref
            where op.person_id = p_person_id and o.status = 'pending' order by o.order_id) x;
  perform pg_advisory_xact_lock(hashtextextended('customer-identity:' || p.phone_norm, 0));
  perform pg_advisory_xact_lock(hashtextextended('event-registration:' || p.event_id::text, 0));
  select * into p from public.event_registration_people where id = p_person_id for update;
  if p.match <> 'held' then raise exception 'This registration is not waiting to be matched.'; end if;
  select * into r from public.event_registrations where id = p.registration_ref;
  -- Q19 = A: on a phone in use under another customer's name, or on the
  -- affiliate's own phone or email inbox under another name, her referral
  -- only once an Owner or Manager checks them (the owner, 20 and 21 Oct
  -- 2026); her name: not referred (someone else with her name, as staff
  -- make a customer of them here).
  v_new := public.event_web_new_customer(p.id);
  update public.event_guests set customer_id = (v_new->>'customer_id')::uuid, updated_at = now(), updated_by = auth.uid()
   where id in (p.free_guest_id, p.vip_guest_id);
  update public.event_registration_people
     set customer_id = (v_new->>'customer_id')::uuid, match = 'staff_created', resolved_by = auth.uid(), resolved_at = now(),
         resolution_note = nullif(btrim(coalesce(p_note, '')), ''), referral_outcome = v_new->>'referral_outcome',
         updated_at = now()
   where id = p.id;
  perform public.write_audit_ex('event_registration_people', p.id, 'event_registration_customer_created', null,
    jsonb_build_object('customer_id', v_new->>'customer_id', 'hold_reason', p.hold_reason, 'held_for', to_jsonb(p.candidate_customer_ids),
                       'registration_id', r.registration_id, 'referral_outcome', v_new->>'referral_outcome'),
    'events', nullif(btrim(coalesce(p_note, '')), ''), (select s.store_id from public.event_web_settings s where s.event_id = p.event_id));
  v_retry := public.event_vip_retry_after_match(p.id);
  return jsonb_build_object('ok', true, 'customer_id', v_new->>'customer_id', 'vip_orders', v_retry);
end $function$;

do $check$
declare
  c_after constant text[] := array[
    'event_web_open_state(uuid)',                   'bbca73c95fc5f0de37196ab817905a82',
    'event_web_info(uuid,jsonb)',                   '2f94fe9b9aff87e8676c934bd93f2b60',
    'event_web_person_vip_state(uuid)',             '53ee3be8b98cd5885c48e2efc9b05617',
    'event_web_person_view(uuid)',                  '8ca792800c00fdc296b0fa423dfa4dd5',
    'event_web_person(uuid,jsonb)',                 'f0b4c09efcb6af944a8d73cd9f1f555b',
    'event_web_register(uuid,jsonb)',               'dfd38f735e0589248cd8860990cbd414',
    'event_web_vip_checkout(uuid,jsonb)',           '96a7cd85e8e04706ac1275b166a6ff84',
    'event_vip_person_problems(uuid)',              '5d8ed93b8a534cd166fad5dc86227fc8',
    'event_web_vip_paid(uuid,jsonb)',               '3f96341736b510881f5e672a2bee8bf7',
    'event_web_vip_transfer(uuid,jsonb)',           '440f0cf7ed8e0cbd633c8a3296023c13',
    'event_vip_make_invoices(uuid,boolean)',        '54d37504bcbb92152faab1c2a66483d8',
    'event_web_order_answer(uuid)',                 '619785f04110f1b6541348225f124417',
    'event_vip_dry_run(uuid)',                      '827e4ecbe027e849ea5ed46f01480496',
    'event_vip_orders_list(uuid)',                  '71810d5a54034fe829d6f29926d47d2b',
    'event_web_sync(uuid,jsonb)',                   '57b1397c306771f86370e9060b47116c',
    'event_web_guest_extras(uuid)',                 '96e8c035abc6bd211267fa8f58cf9a36',
    'event_web_readiness(uuid)',                    '67d8f77a702154fa4e9d2fc63637c200',
    'event_web_vip_link_request(text,uuid,jsonb)',  'de09119f956a04f3277bec8df12e669d',
    'event_vip_count(uuid,uuid)',                   'c67bbb030f90692f4b6d1e3b2e7deac1',
    'event_vip_holders(uuid)',                      '73b26c21afd31ade2ed7afb6aa2cf541',
    'trg_event_vip_guest_follow()',                 '548cb9a29e767e3c41155db4bc53b145',
    'trg_event_upgrade_follow()',                   '891fdb17d61e2ffce44aa7939fb113f8',
    'event_registration_close(uuid,text)',          'd4f37a11748fb4e6b23776c518b79fc2',
    'event_entry(uuid)',                            'a5bc2dd7a62f6cd7a66f083cc46eee91',
    'event_registration_attach(uuid,uuid,text)',    'fb97b3b86dc10a2ad3a47b64fef93d89',
    'event_registration_create_customer(uuid,text)','327ba6980b22a58af4dcc44ef67e116a',
    'event_web_takes_entry(uuid)',                  'afbf6dd832f612075157dd34dc45684e',
    'event_web_ticket_cents(uuid,text)',            'c29d4ca87111f02c4a9f03620f608d41',
    'event_web_place(uuid)',                        'f65af0d4d80741d82aa21b1c5a623d3d',
    'event_web_person_entry(uuid)',                 '17984d007dc3963036c0c478efb55901',
    'event_web_ticket_kind(uuid)',                  'fded2212ea0da2ee7857a02b9d02c00c',
    'event_web_signed_up_again(uuid)',              'b1bc30f5bd9c9ed0b905ad8f675d969f',
    'event_order_tickets(uuid)',                    '69321626d66d282d75f0fd4e67d1274c',
    'event_web_hold_checkouts(text[],text)',        'd39c91155073c753fd1305faf90a3c9c',
    'event_web_replace_checkouts(uuid[],uuid[],text)','5032663d1b3f67ef6c0984d63112cd21',
    'event_entry_problem(uuid)',                    '6d55f889af51aa415d230b04e0792db2',
    'event_entry_save(uuid,boolean,numeric,boolean)','5b237a2fa44ebd4b482218222dc24342'];
  v_page boolean; v_new boolean;
begin
  for i in 1 .. cardinality(c_after) by 2 loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_after[i]))) is distinct from c_after[i + 1] then
      raise exception '564: public.% is not the tested one', c_after[i]; end if;
    v_new := split_part(c_after[i], '(', 1) in ('event_web_takes_entry', 'event_web_ticket_cents', 'event_web_place', 'event_web_person_entry', 'event_web_ticket_kind',
                 'event_web_signed_up_again', 'event_order_tickets', 'event_web_hold_checkouts', 'event_web_replace_checkouts', 'event_entry_problem',
                 'event_entry_save');
    v_page := case when v_new then c_after[i] = 'event_entry_save(uuid,boolean,numeric,boolean)'
                   else has_function_privilege('authenticated', 'public.' || c_after[i], 'execute') end;
    if has_function_privilege('anon', 'public.' || c_after[i], 'execute')
       or has_function_privilege('authenticated', 'public.' || c_after[i], 'execute') is distinct from v_page
       or not has_function_privilege('service_role', 'public.' || c_after[i], 'execute') then
      raise exception '564: the rights on public.% are not the tested ones', c_after[i]; end if;
  end loop;
  if exists (select 1 from public.event_paid_entry where website) or exists (select 1 from public.event_vip_order_people where ticket <> 'vip') then
    raise exception '564: a website takes an entry fee already'; end if;
  perform pg_notify('pgrst', 'reload schema');
end $check$;
