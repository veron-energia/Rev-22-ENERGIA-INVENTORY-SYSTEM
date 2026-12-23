-- 566_vip_places_go_to_who_has_paid.sql
--
-- AN EVENT'S VIP PLACES GO TO WHO HAS PAID: AN UNPAID WEBSITE ORDER HOLDS THEM AT THE COUNTER NO MORE, AND A TRANSFER NOBODY
-- CONFIRMS HOLDS THEM ON THE WEBSITE FOR 24 HOURS (the owner, 22 Dec 2026: "Change it" and "Limit it"; the audit's L25)
--
--   An event can have a VIP limit (560). Until now everything the website held counted against it everywhere: a checkout
--   somebody opened and left, for 70 minutes; and a message that a transfer had been made, for good. Whoever sent such
--   messages could close VIP, on the page and at the counter, without paying.
--
--   1. AT THE COUNTER (a sale, an upgrade, any change of a ticket or an invoice by staff) the limit is compared with the
--      places that are taken: the VIP people on the guest list, and the website payments whose money has arrived and which
--      wait for their invoices. Not with a checkout nobody has paid, nor with a transfer staff have not confirmed.
--      The guest list never passes the limit, as before. Somebody who pays online for a place the counter sold meanwhile is
--      not invoiced: their payment waits for a Manager ("VIP is full"), as a late one does today, and is money received from
--      then on: the next free place is not sold over it.
--   2. ON THE WEBSITE a transfer message (PayNow or bank) holds its VIP places for 24 hours from when it was sent (the time
--      is kept in event_vip_transfer_hold), by the database's own clock. After that it holds nothing: the page sells VIP
--      again if there is room. It is not closed: it stays on Website orders, and staff can still create its invoices, if a
--      place is free then after everyone who holds one. Sending it again does not start the time again.
--      Once staff have confirmed its money (Create invoices, with the amount the order costs) it is a payment received: if it
--      cannot be invoiced yet, it holds its places without an end, at the counter too. Dismissed, it is confirmed no more.
--      A HitPay payment received never runs out, whatever it waits for.
--   3. STAFF SEE IT: the VIP places line has what the counter has left, and what only the website holds; Website orders says
--      until when a transfer holds its places, and when that is over.
--
--   As before: website orders among themselves (a checkout holds its places for its 70 minutes, and the first in line has the
--   last place), the entry fee alone and Standard tickets, which take no VIP place, and events without a VIP limit.
--
-- CHANGED (the lines marked 566): event_vip_count, trg_event_vip_limit, event_vip_places, event_vip_limit_save (its words),
--   event_vip_orders_list, event_web_vip_transfer, event_vip_order_invoice, event_vip_order_dismiss.
-- NEW: event_vip_held (what event_vip_count counted, with money received told apart), event_vip_transfer_hold; two empty columns on
--   event_vip_orders: vip_held_until, money_confirmed_at. No event, guest, order, invoice, payment or message changes. A
--   transfer message from before this file holds its places for the same time from when it was sent.
--
-- GO-LIVE: in ONE transaction (it refuses otherwise). It waits a moment for event_vip_orders, and then gives up with nothing
--   changed: run it again. It refuses, changing nothing, if it is in already, or if a function it changes or relies on is not
--   production's with 565 in. Then the app (it reads the answers of before, too).
-- UNDO: scripts/events/undo-566.sql, at any time.
-- TESTS: scripts/events/tests/vip-places-566.sql, vip-places-race-566.sh (the same moment) and vip-places-go-live-566.sh (put
--   in and taken out).
set local lock_timeout = '240ms';
do $guard$
declare
  c_known constant text[] := array[  -- changed here, then relied on
    'event_vip_count(uuid,uuid)',                   'c67bbb030f90692f4b6d1e3b2e7deac1',
    'trg_event_vip_limit()',                        '19f440b13e13e4c0e8cb6b05e2816359',
    'event_vip_places(uuid)',                       'bc1e62058a3ad70acdff2e60be6dfecb',
    'event_vip_limit_save(uuid,integer)',           'e4b694852da8d6f7a018f39695c3dbe5',
    'event_vip_orders_list(uuid)',                  '71810d5a54034fe829d6f29926d47d2b',
    'event_web_vip_transfer(uuid,jsonb)',           '440f0cf7ed8e0cbd633c8a3296023c13',
    'event_vip_order_invoice(uuid,integer)',        '157c33d71d1af2a1680f52f9ea43bbec',
    'event_vip_order_dismiss(uuid,text,boolean)',   '545f05f7883f42056a27440a70bb30c2',
    'event_vip_no_room(uuid,integer)',              'b7177abf3c99186ea883e12427f4a97d',
    'event_vip_order_full(uuid)',                   '3a6bf04d8356314291cf24ea15f94f73',
    'event_vip_paid_order_open(uuid)',              'c879ec369daa1086f9b12987e963f4fa',
    'event_vip_make_invoices(uuid,boolean)',        '54d37504bcbb92152faab1c2a66483d8',
    'event_web_open_state(uuid)',                   'bbca73c95fc5f0de37196ab817905a82',
    'event_web_vip_checkout(uuid,jsonb)',           '79b4702794aa9c1fbedf6d55b47f4fae',
    'event_web_vip_paid(uuid,jsonb)',               '3f96341736b510881f5e672a2bee8bf7',
    'event_vip_retry_after_match(uuid)',            '6c8c0b5ca442a4dcce409789886872f3',
    'event_vip_order_close_refunded(uuid,text,boolean)','0d82eb8bcc0c3777f63f83306d728a95',
    'event_vip_person_problems(uuid)',              '8c2e50689526bbde67076e3a3a9bd3cd',
    'event_web_hold_checkouts(text[],text)',        'd39c91155073c753fd1305faf90a3c9c',
    'event_web_replace_checkouts(uuid[],uuid[],text)','849f239b7ecbef64235235e210e74e1b',
    'event_web_takes_entry(uuid)',                  'afbf6dd832f612075157dd34dc45684e',
    'event_web_ticket_kind(uuid)',                  'fded2212ea0da2ee7857a02b9d02c00c',
    'event_web_ticket_cents(uuid,text)',            'c29d4ca87111f02c4a9f03620f608d41',
    'event_web_order_answer(uuid)',                 '619785f04110f1b6541348225f124417',
    'event_order_tickets(uuid)',                    '69321626d66d282d75f0fd4e67d1274c',
    'event_vip_dry_run(uuid)',                      '827e4ecbe027e849ea5ed46f01480496',
    'event_web_person_vip_state(uuid)',             '53ee3be8b98cd5885c48e2efc9b05617',
    'event_web_person_entry(uuid)',                 '4a8e2410dac26e076e63f72fa85ec9c4',
    'event_web_guest_extras(uuid)',                 '96e8c035abc6bd211267fa8f58cf9a36',
    'event_web_sync(uuid,jsonb)',                   '57b1397c306771f86370e9060b47116c',
    'event_registration_close(uuid,text)',          'd4f37a11748fb4e6b23776c518b79fc2',
    'event_can_run(uuid)',                          '24917177a9629a622554f7dac03365dc',
    'user_has_store_access(uuid)',                  'd5a5806b9f7352d8ecc34c77fa8af1d9',
    'is_owner_or_manager()',                        '98600ad0a0afb459eae90645dac27b08',
    'customer_name_words(text)',                    'a7507abf0f15abd923dff59508b269c1',
    'normalize_customer_phone(text)',               'b2bfac910e0c9eff402ba44e19750bee',
    'trg_event_one_entry()',                        '987e1921d850d3d1c97c0a0ecf8d9373',
    'write_audit_ex(text,uuid,text,jsonb,jsonb,text,text,uuid,text,text)','6f3e0aa6b4b117c160d8c4e488bb29ed'];
begin
  if current_setting('lock_timeout') <> '240ms' then
    raise exception '566: run it in one transaction (begin; this file; commit;). Nothing was changed.'; end if;
  if to_regprocedure('public.event_vip_held(uuid,uuid)') is not null then raise exception '566: it is in already. Nothing was changed.'; end if;
  if coalesce(pg_get_functiondef(to_regprocedure('public.event_web_person_view(uuid)')), '') not like '%other\_record%' then
    raise exception '566: 565 is not in. Nothing was changed.'; end if;
  for i in 1 .. cardinality(c_known) by 2 loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_known[i]))) is distinct from c_known[i + 1] then
      raise exception '566: public.% is not the one this was tested with. Nothing was changed.', c_known[i]; end if;
  end loop;
end $guard$;

alter table public.event_vip_orders
  add column vip_held_until timestamptz,
  add column money_confirmed_at timestamptz;
comment on column public.event_vip_orders.vip_held_until is
  '566: a PayNow or bank transfer: until when it holds its VIP places while nobody has confirmed its money (event_vip_held)';
comment on column public.event_vip_orders.money_confirmed_at is
  '566: a PayNow or bank transfer: when staff confirmed that its money arrived (Create invoices)';

CREATE FUNCTION public.event_vip_transfer_hold()
 RETURNS interval
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 566: how long a transfer message (PayNow or bank, sent on the website) holds its VIP places while nobody has confirmed
  -- its money. This is the one place the time is kept: the messages sent from now on take it from here, and so do the texts
  -- staff read.
  select interval '24 hours'
$function$;

CREATE FUNCTION public.event_vip_held(p_event_id uuid, p_order uuid DEFAULT NULL::uuid, OUT on_list integer, OUT received integer, OUT reported integer, OUT people integer)
 RETURNS record
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 560: an event's VIP people, each counted once; 566: told apart by what they have done:
  --   on_list:  on its guest list with a ticket, any of the event's tickets, whatever days it covers (an invoice not
  --             paid in full yet included: it has the place until it is cancelled);
  --   received: and those on website orders whose money has arrived and which wait for their invoices (recorded, needs
  --             review): a HitPay payment, or a transfer staff have confirmed (Create invoices). These never run out;
  --   reported: and those on transfers nobody has confirmed, for as long as such a message holds its places (vip_held_until);
  --   people:   and those on checkouts still open (pending and not run out), who have a place while they pay.
  -- A change at the counter is compared with received (trg_event_vip_limit); the website's page with reported, and its
  -- checkouts, transfers and invoices with people (event_vip_count).
  -- 561: a Standard ticket (event_paid_entry) is not VIP. Someone upgraded from one is, once: their Standard record is
  -- put aside (cancelled) while the upgrade stands.
  -- Not counted: free registrations, cancelled or refunded tickets, orders dismissed, refused or run out, test orders.
  -- Two records are one person when the name is the same (its words, in any order) and so is the customer, or, where
  -- one of them has no customer, the phone. Otherwise, and for two seats on one invoice or one order, they are two, so
  -- that the limit is never passed on a guess. A note in brackets is part of the name here (customer_name_words leaves
  -- it out): "Kim Tan" and "Kim Tan (friend)" on one phone are two people.
  -- With p_order (its invoices are being made): that order, and of the others only those ahead of it. An order has its
  -- place from when it was opened; one paid after its checkout ran out, from when the payment came. 566: and a transfer
  -- confirmed after its time, from when staff confirmed it; while they do, everyone who holds a place then is ahead of it.
  with o as (
    select x.id, x.quantity,
           case when x.status = 'pending' then 3 when x.provider = 'hitpay' or x.money_confirmed_at is not null then 1 else 2 end as lvl,
           case when x.paid_at > x.expires_at then x.paid_received_at
                when x.provider <> 'hitpay' and coalesce(x.money_confirmed_at, now()) >= u.held_until
                  then case when x.money_confirmed_at < now() then x.money_confirmed_at else 'infinity'::timestamptz end
                else x.created_at end as since
      from public.event_vip_orders x
      cross join lateral (select coalesce(x.vip_held_until, x.created_at + public.event_vip_transfer_hold()) as held_until) u
     where x.event_id = p_event_id and not x.is_test
       and ((x.status = 'pending' and x.expires_at > now())
            or (x.status in ('recorded', 'needs_review')
                and (x.provider = 'hitpay' or x.money_confirmed_at is not null or u.held_until > now() or x.id = p_order)))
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
    select s.who, max(s.n) filter (where s.lvl = 0) as l0, max(s.n) filter (where s.lvl <= 1) as l1, max(s.n) filter (where s.lvl <= 2) as l2, max(s.n) as l3
      from seats s group by s.who
  )
  select coalesce(sum(l0), 0)::integer, coalesce(sum(l1), 0)::integer, coalesce(sum(l2), 0)::integer, coalesce(sum(l3), 0)::integer from person
$function$;

revoke all on function public.event_vip_held(uuid, uuid), public.event_vip_transfer_hold() from public, anon, authenticated;
grant execute on function public.event_vip_held(uuid, uuid), public.event_vip_transfer_hold() to service_role;

CREATE OR REPLACE FUNCTION public.event_vip_count(p_event_id uuid, p_order uuid DEFAULT NULL::uuid, OUT on_list integer, OUT paid integer, OUT people integer)
 RETURNS record
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 560: an event's VIP people, each counted once: on its guest list; with those whose website payment waits for its invoice
  -- (paid); and with those on checkouts still open (people). With p_order (its invoices are being made): that order, and of
  -- the others only those ahead of it.
  -- 566: counted in event_vip_held, which also tells money received from a transfer only reported.
  select h.on_list, h.reported, h.people from public.event_vip_held(p_event_id, p_order) h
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
      select * into c from public.event_vip_held(new.event_id);
      perform set_config(v_key, c.on_list || ',' || c.received || ',' || v_limit, true); end if;  -- 566: received
    return new;
  end if;
  -- As the transaction ends (event_vip_make_invoices runs it sooner), one at a time:
  --   * the VIP people on the guest list never pass the limit, whatever else changed while this ran (someone cancelled and
  --     the limit lowered while an invoice was being reopened);
  --   * nor, with the website payments received that wait for their invoices, does a change take them past it. One that
  --     adds nobody (a name or phone put right, one person in place of another) is taken all the same, also while payments
  --     waiting hold more places than there are: what there was before is compared, unless the limit was lowered since.
  --     566 (the owner, 22 Dec 2026: "Change it"): a website checkout nobody has paid, and a transfer staff have not
  --     confirmed, keep nobody at the counter from a place. Paid after the counter took it, such an order waits for a
  --     Manager ("VIP is full"), and is money received from then on.
  perform pg_advisory_xact_lock(hashtextextended('event-vip-limit:' || new.event_id::text, 0));
  select l.people_limit into v_limit from public.event_vip_limits l where l.event_id = new.event_id;
  if v_limit is null then return new; end if;
  if public.event_vip_paid_order_open(new.event_id) then
    v_full := public.event_vip_order_full(current_setting('energia.paid_vip_order', true)::uuid);
    if v_full is not null then raise exception 'EVENT_VIP_REVIEW: %', v_full; end if;
    perform set_config(v_key, '', true);  -- its people have their places: what follows in this transaction starts from here
    return new;
  end if;
  select * into c from public.event_vip_held(new.event_id);
  v_before := string_to_array(nullif(current_setting(v_key, true), ''), ',')::integer[];
  if c.on_list > v_limit
     or (c.received > v_limit and (c.on_list > coalesce(v_before[1], 0) or c.received > coalesce(v_before[2], 0) or v_limit < v_before[3])) then
    raise exception '%', format('VIP is full: "%s" takes %s VIP people in all, and this would make %s%s. Cancel a VIP first, or an Owner or '
      || 'Manager can raise the limit on the event''s page.', (select e.name from public.events e where e.id = new.event_id), v_limit, c.received,
      case when c.received > c.on_list then format(' (%s on the guest list, and %s with a website payment received)', c.on_list, c.received - c.on_list) else '' end);
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.event_vip_places(p_event_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_limit integer; c record;
begin
  -- 560: the event's VIP people and its limit, for whoever sees the event's guest list. can_edit: an Owner or Manager,
  -- for an event whose tickets are all sold through what keeps the limit (not an older website order page: 373).
  perform public.require_active_staff();
  perform public.inventory_manager_guard('stock');
  if not public.event_can_run(p_event_id) then
    raise exception 'You do not have access to this event' using errcode = '42501'; end if;
  select l.people_limit into v_limit from public.event_vip_limits l where l.event_id = p_event_id;
  select * into c from public.event_vip_held(p_event_id);
  return jsonb_build_object('limit', v_limit, 'people', c.people, 'on_list', c.on_list,
    'payments', c.reported - c.on_list, 'checkouts', c.people - c.reported,
    'left', case when v_limit is not null then greatest(v_limit - c.people, 0) end,
    -- 566: what the counter is compared with, and what only the website holds: 'received' (of the payments, those whose
    -- money has arrived) counts at the counter; 'transfers' (reported, not confirmed, within their time) and the checkouts
    -- do not. 'left' is what the website has left, 'counter_left' what the counter has.
    'received', c.received - c.on_list, 'transfers', c.reported - c.received,
    'counter_left', case when v_limit is not null then greatest(v_limit - c.received, 0) end,
    'transfer_hours', round(extract(epoch from public.event_vip_transfer_hold()) / 3600, 1),
    'can_edit', public.is_owner_or_manager()
                and not exists (select 1 from public.web_order_channels w where w.event_id = p_event_id));
end $function$;

CREATE OR REPLACE FUNCTION public.event_vip_limit_save(p_event_id uuid, p_limit integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_was integer; c record;
begin
  -- 560: the most VIP people an event takes in all (null: no limit). An Owner or Manager alone. Never below the VIP
  -- people on the guest list, nor lowered below them and the places held for website payments; with more payments
  -- waiting than places it may be raised part of the way towards them.
  perform public.require_active_staff('{owner,manager}');
  if not public.event_can_run(p_event_id) then
    raise exception 'You do not have access to this event' using errcode = '42501'; end if;
  perform 1 from public.events e where e.id = p_event_id and e.deleted_at is null for update;  -- waits for a sale being made
  if not found then raise exception 'Event not found'; end if;
  if p_limit is not null and p_limit not between 1 and 10000 then
    raise exception 'The VIP limit is a whole number of people, from 1 to 10,000'; end if;
  if p_limit is not null and exists (select 1 from public.web_order_channels w where w.event_id = p_event_id) then
    raise exception 'This event also sells tickets through an older website order page, which does not keep a VIP limit, so it cannot have one'; end if;
  perform pg_advisory_xact_lock(hashtextextended('event-vip-limit:' || p_event_id::text, 0));
  select l.people_limit into v_was from public.event_vip_limits l where l.event_id = p_event_id;
  if p_limit is distinct from v_was then
    select * into c from public.event_vip_held(p_event_id);
    if p_limit < c.on_list or (p_limit < c.people and p_limit <= coalesce(v_was, p_limit)) then
      raise exception 'There are % VIP people already%, so the limit cannot be %', c.people,
        case when c.people > c.on_list then ' (' || concat_ws(', ', c.on_list || ' on the guest list',  -- 566: told apart
                    case when c.received > c.on_list then (c.received - c.on_list) || ' with a website payment received' end,
                    case when c.people > c.received then (c.people - c.received) || ' on website orders with no confirmed payment' end) || ')' else '' end,
        p_limit; end if;
    if p_limit is null then
      delete from public.event_vip_limits where event_id = p_event_id;
    else
      insert into public.event_vip_limits (event_id, people_limit, updated_by) values (p_event_id, p_limit, auth.uid())
      on conflict (event_id) do update set people_limit = excluded.people_limit, updated_by = excluded.updated_by, updated_at = now();
    end if;
    perform public.write_audit_ex('events', p_event_id, 'event_vip_limit_set', jsonb_build_object('vip_limit', v_was),
      jsonb_build_object('vip_limit', p_limit, 'vip_people', c.people), 'events', null, null);
  end if;
  return public.event_vip_places(p_event_id);
end $function$;

CREATE OR REPLACE FUNCTION public.event_vip_orders_list(p_event_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare s public.event_web_settings%rowtype; v_access boolean; v_limited boolean;
begin
  perform public.require_active_staff('{owner,admin,manager}');
  if not public.event_can_run(p_event_id) then
    raise exception 'You do not have access to this event' using errcode = '42501'; end if;
  select * into s from public.event_web_settings where event_id = p_event_id;
  if not found then return jsonb_build_object('settings', null, 'orders', '[]'::jsonb, 'can_close', public.is_owner_or_manager()); end if;
  v_access := public.user_has_store_access(s.store_id);
  v_limited := exists (select 1 from public.event_vip_limits l where l.event_id = p_event_id);  -- 566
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
        -- 566: for an event with a VIP limit: until when a transfer that waits to be confirmed holds its VIP places on the
        -- website, and whether that time is over; and when staff confirmed a transfer's money.
        'vip_held_until', h.held_until, 'vip_hold_over', h.held_until <= now(), 'money_confirmed_at', o.money_confirmed_at,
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
        from public.event_vip_orders o
        left join lateral (select coalesce(o.vip_held_until, o.created_at + public.event_vip_transfer_hold()) as held_until
                            where v_limited and o.provider <> 'hitpay' and not o.is_test and o.status in ('recorded', 'needs_review') and o.money_confirmed_at is null
                              and exists (select 1 from public.event_vip_order_people op where op.order_ref = o.id and op.ticket <> 'standard')) h on true  -- 566
       where o.event_id = p_event_id), '[]'::jsonb));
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
  -- 566 (the owner, 22 Dec 2026: "Limit it"): it holds its VIP places for a time (event_vip_transfer_hold) from now, by the
  -- database's own clock. Sent again for any of the same people, that does not start again: an earlier message nobody has
  -- confirmed gives this one its own end.
  update public.event_vip_orders
     set amount_total_cents = v_total,  -- 564
         vip_held_until = case when v_vips > 0 and not v_test then least(o.created_at + public.event_vip_transfer_hold(),
           (select min(coalesce(o2.vip_held_until, o2.created_at + public.event_vip_transfer_hold())) from public.event_vip_orders o2
             where o2.event_id = e.id and o2.id <> o.id and o2.provider in ('paynow', 'bank') and not o2.is_test
               and o2.status in ('recorded', 'needs_review') and o2.money_confirmed_at is null
               and exists (select 1 from public.event_vip_order_people a join public.event_vip_order_people b on b.person_id = a.person_id
                            where a.order_ref = o2.id and a.ticket <> 'standard' and b.order_ref = o.id and b.ticket <> 'standard'))) end
   where id = o.id returning * into o;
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
  -- 566: one that holds no place any more (sent again after its time) is not in the count itself: its people are added.
  if v_vips > 0 and public.event_vip_no_room(e.id, case when o.vip_held_until <= now() then v_vips else 0 end) then  -- 564: someone on it buys VIP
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

CREATE OR REPLACE FUNCTION public.event_vip_order_invoice(p_order_id uuid, p_amount_cents integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare o public.event_vip_orders%rowtype; v jsonb;
begin
  perform public.require_active_staff('{owner,admin,manager}');
  select * into o from public.event_vip_orders where id = p_order_id for update;
  if not found then raise exception 'VIP order not found'; end if;
  if not public.event_can_run(o.event_id) then
    raise exception 'You do not have access to this event' using errcode = '42501'; end if;
  if not public.user_has_store_access((select s.store_id from public.event_web_settings s where s.event_id = o.event_id)) then
    raise exception 'You do not have access to this event''s store' using errcode = '42501'; end if;
  if o.is_test then raise exception 'A test order is never invoiced'; end if;
  if o.status not in ('recorded', 'needs_review') then raise exception 'This order is not waiting for its invoices'; end if;
  if p_amount_cents is not null and p_amount_cents is distinct from o.amount_paid_cents then
    if o.provider not in ('paynow', 'bank') then
      raise exception 'Only a PayNow or bank transfer''s amount is entered here: HitPay''s is what HitPay charged'; end if;
    perform public.require_active_staff('{owner,manager}');
    if p_amount_cents < 0 or p_amount_cents > 1000000 then raise exception 'Enter the amount that arrived'; end if;
    update public.event_vip_orders set amount_paid_cents = p_amount_cents, updated_at = now(), updated_by = auth.uid()
     where id = o.id;
    perform public.write_audit_ex('event_vip_orders', o.id, 'event_vip_order_amount_corrected',
      jsonb_build_object('amount_paid_cents', o.amount_paid_cents),
      jsonb_build_object('order_id', o.order_id, 'amount_paid_cents', p_amount_cents, 'amount_total_cents', o.amount_total_cents),
      'events', 'The amount that arrived, entered when creating the invoices',
      (select s.store_id from public.event_web_settings s where s.event_id = o.event_id));
  end if;
  -- 566: whoever creates a transfer's invoices has seen its money arrive (all of what the order costs). If they cannot be
  -- made yet, it is money received from then on: its VIP places run out no more, and count at the counter too.
  if o.provider in ('paynow', 'bank') then
    update public.event_vip_orders
       set money_confirmed_at = case when amount_paid_cents = amount_total_cents then coalesce(money_confirmed_at, now()) end,
           updated_at = now(), updated_by = auth.uid()
     where id = o.id;
  end if;
  v := public.event_vip_make_invoices(o.id, true);
  perform public.write_audit_ex('event_vip_orders', o.id, 'event_vip_order_invoiced',
    jsonb_build_object('status', o.status, 'review_reason', o.review_reason),
    jsonb_build_object('order_id', o.order_id, 'status', v->>'status', 'invoice_nos', v->'invoice_nos', 'review_reason', v->>'review_reason'),
    'events', null, (select s.store_id from public.event_web_settings s where s.event_id = o.event_id));
  return v;
end $function$;

CREATE OR REPLACE FUNCTION public.event_vip_order_dismiss(p_order_id uuid, p_reason text, p_dismiss boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare o public.event_vip_orders%rowtype;
begin
  perform public.require_active_staff('{owner,admin,manager}');
  -- 444: the order's lock first, as a HitPay payment takes it, so a payment
  -- arriving while an unpaid checkout is closed finds it closed.
  perform pg_advisory_xact_lock(hashtextextended('event-vip-order:' || x.order_id, 0))
     from public.event_vip_orders x where x.id = p_order_id;
  select * into o from public.event_vip_orders where id = p_order_id for update;
  if not found then raise exception 'VIP order not found'; end if;
  if not public.event_can_run(o.event_id) then
    raise exception 'You do not have access to this event' using errcode = '42501'; end if;
  if not public.user_has_store_access((select s.store_id from public.event_web_settings s where s.event_id = o.event_id)) then
    raise exception 'You do not have access to this event''s store' using errcode = '42501'; end if;
  -- 444 (the owner, 21 Oct 2026: "Staff can close it"): a HitPay checkout
  -- started and not paid (HitPay has reported no payment for it) is closed
  -- with a reason: dismissed, "Checkout closed: <reason>", and audited. A
  -- payment HitPay reports for it later waits here (needs review). A closed
  -- checkout is not restored: the person starts a new one.
  if o.provider = 'hitpay' and o.status = 'pending' and coalesce(p_dismiss, true) then
    if o.hitpay_payment_id is not null or o.hitpay_payment_request_id is not null or o.paid_at is not null
       or o.amount_paid_cents is not null then
      raise exception 'HitPay reported a payment for this order: create its invoices, or close it as refunded.'; end if;
    -- The owner, 22 Oct 2026: only an Owner or Manager closes an unpaid
    -- checkout, not an Admin. An Admin still dismisses and restores
    -- transfers below, as 436 lets them.
    if public.require_active_staff() not in ('owner', 'manager') then
      raise exception 'Only an Owner or Manager can close an unpaid checkout.' using errcode = '42501'; end if;
    if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason (at least 3 characters)'; end if;
    update public.event_vip_orders
       set status_before_dismiss = status, reason_before_dismiss = review_reason, status = 'dismissed',
           review_reason = 'Checkout closed: ' || btrim(p_reason), updated_at = now(), updated_by = auth.uid()
     where id = o.id;
    perform public.write_audit_ex('event_vip_orders', o.id, 'event_vip_checkout_closed',
      jsonb_build_object('status', o.status, 'expires_at', o.expires_at),
      jsonb_build_object('order_id', o.order_id, 'status', 'dismissed', 'review_reason', 'Checkout closed: ' || btrim(p_reason),
                         'people', o.quantity, 'open', o.expires_at > now()),
      'events', btrim(p_reason), (select s.store_id from public.event_web_settings s where s.event_id = o.event_id));
    return jsonb_build_object('ok', true, 'checkout_closed', true);
  end if;
  if o.status = 'dismissed' and o.status_before_dismiss = 'pending' then
    if coalesce(p_dismiss, true) then raise exception 'This checkout is already closed.'; end if;
    raise exception 'A closed checkout is not reopened: the person can start a new one on the website.';
  end if;
  if o.provider = 'hitpay' and not o.is_test then
    raise exception 'A HitPay payment took money: create its invoices, or close it as refunded.'; end if;
  if coalesce(p_dismiss, true) then
    if o.status not in ('recorded', 'needs_review', 'test') then raise exception 'This order cannot be dismissed now'; end if;
    if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason (at least 3 characters)'; end if;
    if btrim(p_reason) ilike 'Refunded outside the app:%' then raise exception 'Use Close as refunded for a refund'; end if;
    if btrim(p_reason) ilike 'Checkout closed:%' then raise exception 'Give the reason in your own words'; end if;
    update public.event_vip_orders
       set status_before_dismiss = status, reason_before_dismiss = review_reason, status = 'dismissed',
           review_reason = btrim(p_reason), updated_at = now(), updated_by = auth.uid(),
           money_confirmed_at = null  -- 566: restored, its money is to be confirmed again
     where id = o.id;
  else
    if o.status <> 'dismissed' or coalesce(o.review_reason, '') like 'Refunded outside the app:%' then
      raise exception 'This order is not dismissed'; end if;
    update public.event_vip_orders
       set status = coalesce(status_before_dismiss, 'needs_review'), review_reason = reason_before_dismiss,
           status_before_dismiss = null, reason_before_dismiss = null, updated_at = now(), updated_by = auth.uid()
     where id = o.id;
  end if;
  perform public.write_audit_ex('event_vip_orders', o.id,
    case when coalesce(p_dismiss, true) then 'event_vip_order_dismissed' else 'event_vip_order_restored' end,
    jsonb_build_object('status', o.status, 'review_reason', o.review_reason),
    (select jsonb_build_object('order_id', x.order_id, 'status', x.status, 'review_reason', x.review_reason)
       from public.event_vip_orders x where x.id = o.id),
    'events', nullif(btrim(coalesce(p_reason, '')), ''), (select s.store_id from public.event_web_settings s where s.event_id = o.event_id));
  return jsonb_build_object('ok', true);
end $function$;

do $check$
declare
  c_after constant text[] := array[
    'event_vip_count(uuid,uuid)',                   '9ccde6ce1d0eec12c3e9e43564a56530',
    'trg_event_vip_limit()',                        'c06fceed383bb7bc1f0168ac0c8c66e0',
    'event_vip_places(uuid)',                       'bdd054806512308d0a6ef0805287ca89',
    'event_vip_limit_save(uuid,integer)',           'e8683cbeb18182288c177c5f67866a7f',
    'event_vip_orders_list(uuid)',                  'e32ca337c33023eee344556bbf3eefb0',
    'event_web_vip_transfer(uuid,jsonb)',           'cc4500f9c49def71c9a15656644b784c',
    'event_vip_order_invoice(uuid,integer)',        '9524dfdb28f49b256671772a141284f6',
    'event_vip_order_dismiss(uuid,text,boolean)',   'd3fcb3293f9bf96df0446747bbeda2f9',
    'event_vip_held(uuid,uuid)',                    'bf9e9b9ee9bbe0492d7879b07c09ff4c',
    'event_vip_transfer_hold()',                    '8bf1fe13898c593abd0b7306db005c90'];
  c_staff constant text[] := array['event_vip_places(uuid)', 'event_vip_limit_save(uuid,integer)', 'event_vip_orders_list(uuid)',
    'event_vip_order_invoice(uuid,integer)', 'event_vip_order_dismiss(uuid,text,boolean)'];  -- called by the app; each checks who asks
begin
  for i in 1 .. cardinality(c_after) by 2 loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_after[i]))) is distinct from c_after[i + 1] then
      raise exception '566: public.% is not the tested one', c_after[i]; end if;
    if has_function_privilege('anon', 'public.' || c_after[i], 'execute')
       or has_function_privilege('authenticated', 'public.' || c_after[i], 'execute') is distinct from (c_after[i] = any (c_staff))
       or not has_function_privilege('service_role', 'public.' || c_after[i], 'execute') then
      raise exception '566: the rights on public.% are not the tested ones', c_after[i]; end if;
  end loop;
  if has_table_privilege('anon', 'public.event_vip_orders', 'select') or has_table_privilege('authenticated', 'public.event_vip_orders', 'select')
     or not (select c.relrowsecurity from pg_class c where c.oid = 'public.event_vip_orders'::regclass) then
    raise exception '566: event_vip_orders can be read from outside the server'; end if;
  if public.event_vip_transfer_hold() <> interval '24 hours' then raise exception '566: a transfer does not hold its places for 24 hours'; end if;
end $check$;
