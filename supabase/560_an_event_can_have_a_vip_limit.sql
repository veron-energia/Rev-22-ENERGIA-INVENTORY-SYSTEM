-- 560_an_event_can_have_a_vip_limit.sql
--
-- A VIP LIMIT FOR ONE EVENT: THE JANUARY 2027 SEMINAR TAKES 10 VIP PEOPLE IN ALL (the owner, 19 Dec 2026)
--
--   An event can have a limit on its VIP people. No event has one until an Owner or Manager sets it on the event's
--   page; this file sets one, 10 for the January seminar (website code JANUARY-JAN27, 2 to 4 January 2027).
--
--   * People, not days or tickets: a VIP who comes on all three days is one. Someone with two VIP records (the same
--     name, and the same customer, or the same phone where a record has no customer) is one too. When the app cannot
--     tell, they are two, so the limit is never passed on a guess: so are "Kim Tan" and "Kim Tan (friend)" on one phone.
--   * Counted: everyone on the guest list with a ticket (an unpaid invoice's too, until it is cancelled), website
--     payments waiting for their invoices, and checkouts still open (they run out after 70 minutes). Not counted: free
--     registrations (the standard seats), cancelled or refunded tickets, test orders. Every ticket of the event counts
--     as VIP: the January seminar sells no other (checked below).
--   * Kept by the database at the end of every transaction that gives someone a ticket, whatever made it: a sale at the
--     counter, a correction, people added to a ticket, a ticket moved from another event, an invoice reopened, a
--     website order's invoices. One at a time, so two sales for the last place cannot both go through, and the guest
--     list never has more VIP people than the limit, also when the limit is lowered meanwhile. A change that adds
--     nobody is taken.
--   * The website: VIP shows as not on sale once the limit is reached; a checkout for more people than there are places
--     is refused before anyone pays (vip_off_sale, as when VIP is off sale). Free registration stays open. A payment
--     that comes when VIP is full is kept for a Manager with its reason (Website orders), never lost.
--   * Who: an Owner or Manager of one of the event's stores sets or clears it (not an Admin, not staff), never below
--     the VIP people there are. Every change is in the audit log.
--
-- CHANGED: event_web_open_state, event_web_vip_checkout, event_web_vip_transfer, event_vip_make_invoices (the lines
--   marked 560; an event without a limit takes none of them). NEW: the table event_vip_limits, its two functions for
--   the page (event_vip_places, event_vip_limit_save), three for the server, and two triggers on event_guests.
--   No guest, order, invoice, payment, price, right or message changes. The website and its edge function stay as they are.
--
-- GO-LIVE: in ONE transaction (it refuses otherwise), before the app release (an app without it hides the VIP places
--   line). It waits 1 second at most for a lock, and then gives up with nothing changed. Check-in does not wait for it:
--   for its last moment it holds event_guests against new and changed guests only, and a check-in writes event_guest_days.
--   It refuses, changing nothing, if it is in already, if a function it changes or relies on is not production's of
--   19 Dec 2026, or if the January seminar is not as expected or has more than 10 VIP people.
-- UNDO: clearing the limit on the event's page is enough to sell as before. scripts/events/undo-560.sql takes all of it out.
-- TESTS: scripts/events/tests/vip-limit-560.sql, vip-limit-race-560.sh (the last place, asked for at the same moment) and
--   vip-limit-go-live-560.sh (put in and taken out while guests are being checked in).
set local lock_timeout = '1s';
do $guard$
declare
  c_known constant text[] := array[  -- changed here, then relied on
    'event_web_open_state(uuid)',             '1eedb951b6b5f4e4420090a670b8b7be',
    'event_web_vip_checkout(uuid,jsonb)',     '6361286d51711f27daf87c3b08b4ca2b',
    'event_web_vip_transfer(uuid,jsonb)',     'c6971fdea4b9e599ad136fc862d66694',
    'event_vip_make_invoices(uuid,boolean)',  '9568ba74dbc14b435e12e73fdabcc577',
    'event_web_vip_paid(uuid,jsonb)',         'b0e16474c68bb80ab0af46528623b121',
    'event_vip_paid_order_open(uuid)',        'c879ec369daa1086f9b12987e963f4fa',
    'event_ticket_line_check(jsonb,date,uuid,integer)', '606f16a269f54cacd70d319dde73e2b2',
    'event_sync_ticket_line(uuid,jsonb)',     'faebdaf867fee05f586ac4bb6250b2b2',
    'event_ticket_guests_follow_line(uuid)',  '41392f8bbf1fbb6f0e698c20598645ec',
    'event_web_info(uuid,jsonb)',             'fb72c468dbf6bb7e372f05de484936cc',
    'event_can_run(uuid)',                    '24917177a9629a622554f7dac03365dc',
    'require_active_staff(text[])',           '93662edd89c9fe60216a7756e1f1e8e9',
    'inventory_manager_guard(text)',          'c470323811ae7acd8049d51f9c2d8f6f',
    'is_owner_or_manager()',                  '98600ad0a0afb459eae90645dac27b08',
    'customer_name_words(text)',              'a7507abf0f15abd923dff59508b269c1',
    'normalize_customer_phone(text)',         'b2bfac910e0c9eff402ba44e19750bee',
    'write_audit_ex(text,uuid,text,jsonb,jsonb,text,text,uuid,text,text)', '6f3e0aa6b4b117c160d8c4e488bb29ed'];
begin
  if current_setting('lock_timeout') <> '1s' then
    raise exception '560: run it in one transaction (begin; this file; commit;). Nothing was changed.'; end if;
  if to_regclass('public.event_vip_limits') is not null
     or exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace
                 and p.proname in ('event_vip_count', 'event_vip_no_room', 'event_vip_order_full', 'trg_event_vip_limit',
                                   'event_vip_places', 'event_vip_limit_save')) then
    raise exception '560: it is in already. Nothing was changed.'; end if;
  for i in 1 .. cardinality(c_known) by 2 loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_known[i]))) is distinct from c_known[i + 1] then
      raise exception '560: public.% is not the one this was tested with. Nothing was changed.', c_known[i]; end if;
  end loop;
end $guard$;

create table public.event_vip_limits (
  event_id     uuid primary key references public.events(id) on delete cascade,
  people_limit integer not null constraint event_vip_limits_people check (people_limit between 1 and 10000),
  updated_by   uuid references public.profiles(id) on delete set null,
  updated_at   timestamptz not null default now()
);
comment on table public.event_vip_limits is
  '560: the most VIP people an event takes in all, each counted once whatever days they come on. No row: no limit. Set through event_vip_limit_save (Owner or Manager), read through event_vip_places.';
alter table public.event_vip_limits enable row level security;
revoke all on table public.event_vip_limits from public, anon, authenticated;

create function public.event_vip_count(p_event_id uuid, p_order uuid default null, out on_list integer, out paid integer, out people integer)
language sql stable security definer set search_path to 'public', 'pg_temp' as $function$
  -- 560: an event's VIP people, each counted once:
  --   on_list: on its guest list with a ticket, any of the event's tickets, whatever days it covers (an invoice not
  --            paid in full yet included: it has the place until it is cancelled);
  --   paid:    and those on website orders waiting for their invoices (recorded, needs review);
  --   people:  and those on checkouts still open (pending and not run out), who have a place while they pay.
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

create function public.event_vip_no_room(p_event_id uuid, p_more integer default 0) returns boolean
language plpgsql security definer set search_path to 'public', 'pg_temp' as $function$
begin
  -- 560: whether the event's VIP people, with p_more to come, pass its VIP limit (no limit: never). The event's lock is
  -- kept to the end of the transaction, so two asking for the last place are answered one after the other.
  if not exists (select 1 from public.event_vip_limits l where l.event_id = p_event_id) then return false; end if;
  perform pg_advisory_xact_lock(hashtextextended('event-vip-limit:' || p_event_id::text, 0));
  return coalesce((select c.people + coalesce(p_more, 0) > l.people_limit
                     from public.event_vip_limits l cross join lateral public.event_vip_count(l.event_id) c
                    where l.event_id = p_event_id), false);
end $function$;

create function public.event_vip_order_full(p_order uuid) returns text
language sql stable security definer set search_path to 'public', 'pg_temp' as $function$
  -- 560: why a paid order's invoices cannot be made now: its people, after those ahead of them, would pass the event's
  -- VIP limit. Null when they fit, or the event has none. The website sees this text, so it carries no number.
  select 'VIP is full (the event''s VIP limit), so no invoice was made. Refund the payment and close this order as refunded, '
         || 'or free a VIP place, or an Owner or Manager raises the limit, and then create the invoices'
    from public.event_vip_orders o
    join public.event_vip_limits l on l.event_id = o.event_id
    cross join lateral public.event_vip_count(o.event_id, o.id) c
   where o.id = p_order and c.people > l.people_limit
$function$;

create function public.trg_event_vip_limit() returns trigger
language plpgsql security definer set search_path to 'public', 'pg_temp' as $function$
declare v_limit integer; c record; v_before integer[]; v_full text; v_key text;
begin
  -- 560: an event's VIP limit, for every way someone gets a ticket: a sale, a correction, people added, a ticket moved
  -- from another event, an invoice reopened, a website order's invoices. An event without a limit: nothing.
  select l.people_limit into v_limit from public.event_vip_limits l where l.event_id = new.event_id;
  if v_limit is null then return new; end if;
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

create function public.event_vip_places(p_event_id uuid) returns jsonb
language plpgsql stable security definer set search_path to 'public', 'pg_temp' as $function$
declare v_limit integer; c record;
begin
  -- 560: the event's VIP people and its limit, for whoever sees the event's guest list. can_edit: an Owner or Manager,
  -- for an event whose tickets are all sold through what keeps the limit (not an older website order page: 373).
  perform public.require_active_staff();
  perform public.inventory_manager_guard('stock');
  if not public.event_can_run(p_event_id) then
    raise exception 'You do not have access to this event' using errcode = '42501'; end if;
  select l.people_limit into v_limit from public.event_vip_limits l where l.event_id = p_event_id;
  select * into c from public.event_vip_count(p_event_id);
  return jsonb_build_object('limit', v_limit, 'people', c.people, 'on_list', c.on_list,
    'payments', c.paid - c.on_list, 'checkouts', c.people - c.paid,
    'left', case when v_limit is not null then greatest(v_limit - c.people, 0) end,
    'can_edit', public.is_owner_or_manager()
                and not exists (select 1 from public.web_order_channels w where w.event_id = p_event_id));
end $function$;

create function public.event_vip_limit_save(p_event_id uuid, p_limit integer) returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $function$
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
    select * into c from public.event_vip_count(p_event_id);
    if p_limit < c.on_list or (p_limit < c.people and p_limit <= coalesce(v_was, p_limit)) then
      raise exception 'There are % VIP people already%, so the limit cannot be %', c.people,
        case when c.people > c.on_list then format(' (%s on the guest list, and %s on website payments or checkouts)', c.on_list, c.people - c.on_list) else '' end,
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

revoke all on function public.event_vip_count(uuid, uuid) from public, anon, authenticated;
revoke all on function public.event_vip_no_room(uuid, integer) from public, anon, authenticated;
revoke all on function public.event_vip_order_full(uuid) from public, anon, authenticated;
revoke all on function public.trg_event_vip_limit() from public, anon, authenticated;
revoke all on function public.event_vip_places(uuid) from public, anon;
revoke all on function public.event_vip_limit_save(uuid, integer) from public, anon;
grant execute on function public.event_vip_places(uuid) to authenticated, service_role;
grant execute on function public.event_vip_limit_save(uuid, integer) to authenticated, service_role;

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
  return jsonb_build_object(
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
begin
  select * into k from public.event_web_keys where id = p_key_id;
  select * into e from public.events where id = k.event_id;
  v_test := k.kind = 'test';
  v_order_id := v->>'order_id';
  v_tokens := array(select x #>> '{}' from jsonb_array_elements(v->'upgrade_tokens') x);
  perform pg_advisory_xact_lock(hashtextextended('event-vip-order:' || v_order_id, 0));
  select * into o from public.event_vip_orders where order_id = v_order_id;
  if found then
    if o.event_id = e.id and o.is_test = v_test and o.provider = 'hitpay'
       and array(select x from unnest(v_tokens) x order by 1)
           = array(select p2.upgrade_token from public.event_vip_order_people op join public.event_registration_people p2 on p2.id = op.person_id
                    where op.order_ref = o.id order by 1) then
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
        'people', (select jsonb_agg(jsonb_build_object('person_id', p2.id, 'first_name', p2.first_name) order by op.position)
                     from public.event_vip_order_people op join public.event_registration_people p2 on p2.id = op.person_id
                    where op.order_ref = o.id));
    end if;
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'reason', 'id_reused', 'person_ids', '[]'::jsonb);
  end if;
  if coalesce((v->>'livemode')::boolean, false) = v_test then
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'reason', 'livemode_mismatch', 'person_ids', '[]'::jsonb); end if;
  v_state := public.event_web_open_state(e.id);
  if v_state->>'closed_reason' in ('website_off', 'event_deleted', 'ended') then
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'reason', 'closed', 'person_ids', '[]'::jsonb); end if;
  if not (v_state->>'vip_on_sale')::boolean then
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'reason', 'vip_off_sale', 'person_ids', '[]'::jsonb); end if;
  -- The people, held while this runs, so two checkouts cannot both take them.
  select array_agg(p2.id order by p2.id) into v_ids from public.event_registration_people p2
   where p2.upgrade_token = any (v_tokens) and p2.event_id = e.id and p2.is_test = v_test;
  v_missing := cardinality(v_tokens) - coalesce(cardinality(v_ids), 0);
  if v_missing > 0 then
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'reason', 'person_not_found', 'person_ids', '[]'::jsonb); end if;
  perform 1 from public.event_registration_people where id = any (v_ids) order by id for update;
  v_unit := (v_state->>'vip_price_cents')::integer;
  insert into public.event_vip_orders (event_id, order_id, provider, status, is_test, livemode, key_id, unit_amount_cents,
      quantity, amount_total_cents, payer_name, payer_email, payer_phone, checkout_opened_at, expires_at, body_md5)
  values (e.id, v_order_id, 'hitpay', 'pending', v_test, (v->>'livemode')::boolean, k.id, v_unit, cardinality(v_tokens),
          v_unit * cardinality(v_tokens), btrim(v->'payer'->>'name'), lower(btrim(v->'payer'->>'email')),
          nullif(btrim(coalesce(v->'payer'->>'phone', '')), ''), (v->>'checkout_opened_at')::timestamptz,
          (v->>'checkout_opened_at')::timestamptz + interval '70 minutes', md5(v::text))
  returning * into o;
  foreach t in array v_tokens loop
    i := i + 1;
    select * into p from public.event_registration_people where upgrade_token = t;
    insert into public.event_vip_order_people (order_ref, person_id, position) values (o.id, p.id, i);
    v_people := v_people || jsonb_build_object('person_id', p.id, 'first_name', p.first_name);
  end loop;
  v_problems := public.event_vip_person_problems(o.id);
  if jsonb_array_length(v_problems) > 0 then
    -- Nothing is kept: the website shows why.
    delete from public.event_vip_orders where id = o.id;
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'reason', v_problems->0->>'code',
      'person_ids', (select jsonb_agg(distinct x->'person_id') from jsonb_array_elements(v_problems) x
                      where x->>'code' = v_problems->0->>'code'));
  end if;
  -- 560: with a VIP limit, only while there is a place for everyone on it (this order's own are counted; a test
  -- order's are added, as a live one's would be). They are held until it is paid or runs out. A checkout that had
  -- run out before it got here is asked the same, and if there is a place holds it from now.
  if o.expires_at <= now() and exists (select 1 from public.event_vip_limits l where l.event_id = e.id) then
    update public.event_vip_orders set expires_at = now() + interval '70 minutes' where id = o.id returning * into o; end if;
  if public.event_vip_no_room(e.id, case when v_test then o.quantity else 0 end) then
    delete from public.event_vip_orders where id = o.id;
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'reason', 'vip_off_sale', 'person_ids', '[]'::jsonb); end if;
  return jsonb_build_object('ok', true, 'test', v_test, 'status', 'ok', 'order_id', o.order_id,
    'unit_price_cents', v_unit, 'total_cents', o.amount_total_cents, 'currency', 'SGD', 'expires_at', o.expires_at,
    'people', v_people);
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
begin
  select * into k from public.event_web_keys where id = p_key_id;
  select * into e from public.events where id = k.event_id;
  v_test := k.kind = 'test';
  v_tokens := array(select y #>> '{}' from jsonb_array_elements(v->'upgrade_tokens') y);
  v_paid_on := (v->>'paid_on')::date;
  perform pg_advisory_xact_lock(hashtextextended('event-vip-order:' || (v->>'order_id'), 0));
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
                and array(select y from unnest(v_tokens) y order by 1)
                    = array(select p2.upgrade_token from public.event_vip_order_people op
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
   where p.upgrade_token = any (v_tokens) and p.event_id = e.id and p.is_test = v_test;
  if coalesce(cardinality(v_ids), 0) <> cardinality(v_tokens) then
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'refused', 'order_id', v->>'order_id',
      'review_reason', null, 'reason', 'person_not_found', 'test_note', null, 'people', '[]'::jsonb); end if;
  perform 1 from public.event_registration_people where id = any (v_ids) order by id for update;
  v_unit := (v_state->>'vip_price_cents')::integer;
  v_total := v_unit * cardinality(v_tokens);
  insert into public.event_vip_orders (event_id, order_id, provider, status, is_test, livemode, key_id, unit_amount_cents,
      quantity, amount_total_cents, amount_paid_cents, payer_name, payer_email, payer_phone, checkout_opened_at,
      paid_received_at, paid_on, reference, body_md5)
  values (e.id, v->>'order_id', v->>'method', 'recorded', v_test, not v_test, k.id, v_unit, cardinality(v_tokens), v_total,
          (v->>'amount_cents')::integer, btrim(v->'payer'->>'name'), lower(btrim(v->'payer'->>'email')),
          nullif(btrim(coalesce(v->'payer'->>'phone', '')), ''), (v->>'submitted_at')::timestamptz, now(), v_paid_on,
          btrim(v->>'reference'), md5(v::text))
  returning * into o;
  foreach t in array v_tokens loop
    i := i + 1;
    insert into public.event_vip_order_people (order_ref, person_id, position)
    select o.id, p.id, i from public.event_registration_people p where p.upgrade_token = t;
  end loop;
  if v_test then
    v_dry := public.event_vip_dry_run(o.id);
    update public.event_vip_orders set status = 'test', test_would = v_dry->>'would', test_note = v_dry->>'note' where id = o.id;
    return public.event_web_order_answer(o.id);
  end if;
  -- Every reason it waits for a Manager (as 380's staff link).
  if o.amount_paid_cents <> v_total then
    v_reasons := v_reasons || format('S$%s was paid, but %s × VIP costs S$%s', to_char(o.amount_paid_cents / 100.0, 'FM999990.00'),
      o.quantity, to_char(v_total / 100.0, 'FM999990.00')); end if;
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
     and array(select op.person_id from public.event_vip_order_people op where op.order_ref = o2.id order by 1)
         = array(select op.person_id from public.event_vip_order_people op where op.order_ref = o.id order by 1)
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
  if public.event_vip_no_room(e.id) then
    v_reasons := v_reasons || ('VIP is full (the event''s VIP limit). If the money arrived, refund it and close this order as refunded, '
      || 'or free a VIP place, or an Owner or Manager raises the limit, and then create the invoices')::text; end if;
  if not (v_state->>'vip_on_sale')::boolean and not (v_state->>'vip_full')::boolean then
    v_reasons := v_reasons || 'VIP is off sale'::text; end if;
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
    set constraints public.event_guests_vip_limit immediate;
    set constraints public.event_guests_vip_limit deferred;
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

-- The triggers last of all, so that event_guests is held against other writers only until this ends.
create trigger event_guests_vip_limit_before before insert or update on public.event_guests
  for each row when (new.source = 'ticket') execute function public.trg_event_vip_limit();
create constraint trigger event_guests_vip_limit after insert or update of event_id, source, status, name, phone, customer_id on public.event_guests
  deferrable initially deferred
  for each row when (new.source = 'ticket' and new.status = 'registered') execute function public.trg_event_vip_limit();

-- The January seminar: 10. Found by its website code and its three days, and only if there is exactly one.
do $january$
declare v_ids uuid[]; c record;
begin
  select array_agg(s.event_id) into v_ids
    from public.event_web_settings s join public.events e on e.id = s.event_id
   where s.code = 'JANUARY-JAN27' and e.deleted_at is null
     and (select array_agg(d.day order by d.day) from public.event_days d where d.event_id = e.id)
         = array['2027-01-02', '2027-01-03', '2027-01-04']::date[]
     and not exists (select 1 from public.web_order_channels w where w.event_id = e.id);
  if coalesce(cardinality(v_ids), 0) <> 1 then
    raise exception '560: the January seminar was not found as expected (% found). Nothing was changed.', coalesce(cardinality(v_ids), 0); end if;
  if (select count(*) from public.event_ticket_options o where o.event_id = v_ids[1] and o.is_active) <> 1
     or not exists (select 1 from public.event_web_settings s join public.event_ticket_options o on o.id = s.vip_option_id and o.event_id = s.event_id
                     where s.event_id = v_ids[1] and o.is_active and o.days_count = 3) then
    raise exception '560: the January seminar sells something else than its 3-day VIP ticket, and every ticket counts as VIP. Nothing was changed.'; end if;
  select * into c from public.event_vip_count(v_ids[1]);
  if c.people > 10 then
    raise exception '560: the January seminar has % VIP people already, more than 10. Nothing was changed.', c.people; end if;
  insert into public.event_vip_limits (event_id, people_limit) values (v_ids[1], 10);
  perform public.write_audit_ex('events', v_ids[1], 'event_vip_limit_set', jsonb_build_object('vip_limit', null),
    jsonb_build_object('vip_limit', 10, 'vip_people', c.people), 'events', 'Set with the VIP limit itself (560), as the owner asked on 19 Dec 2026', null);
end $january$;

do $check$
declare
  c_after constant text[] := array[
    'event_web_open_state(uuid)',             '86f9e3903133977e65c511f27cbe5c24',
    'event_web_vip_checkout(uuid,jsonb)',     'fe81bbd17fef56fb86094a2ab630a200',
    'event_web_vip_transfer(uuid,jsonb)',     '8575dadd77556b6d33d96a21882e1996',
    'event_vip_make_invoices(uuid,boolean)',  '65f3ec39233fec346e49fde838413c42',
    'event_vip_count(uuid,uuid)',             'd43fada4196f0236fc018da671fcde9c',
    'event_vip_no_room(uuid,integer)',        'b7177abf3c99186ea883e12427f4a97d',
    'event_vip_order_full(uuid)',             '3a6bf04d8356314291cf24ea15f94f73',
    'trg_event_vip_limit()',                  '25aa26fdf25376e828a9a631fca31612',
    'event_vip_places(uuid)',                 'bc1e62058a3ad70acdff2e60be6dfecb',
    'event_vip_limit_save(uuid,integer)',     'e4b694852da8d6f7a018f39695c3dbe5'];
  v_page boolean;
begin
  for i in 1 .. cardinality(c_after) by 2 loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_after[i]))) is distinct from c_after[i + 1] then
      raise exception '560: public.% is not the tested one', c_after[i]; end if;
    v_page := c_after[i] in ('event_vip_places(uuid)', 'event_vip_limit_save(uuid,integer)');
    if has_function_privilege('anon', 'public.' || c_after[i], 'execute')
       or has_function_privilege('authenticated', 'public.' || c_after[i], 'execute') is distinct from v_page
       or not has_function_privilege('service_role', 'public.' || c_after[i], 'execute') then
      raise exception '560: the rights on public.% are not the tested ones', c_after[i]; end if;
  end loop;
  if exists (select 1 from unnest(array['anon', 'authenticated']) r, unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) p
              where has_table_privilege(r, 'public.event_vip_limits', p))
     or not (select c.relrowsecurity from pg_class c where c.oid = 'public.event_vip_limits'::regclass) then
    raise exception '560: the rights on event_vip_limits are not the tested ones'; end if;
  if (select count(*) from public.event_vip_limits) <> 1 then raise exception '560: more than the January seminar has a limit'; end if;
  perform pg_notify('pgrst', 'reload schema');
end $check$;
