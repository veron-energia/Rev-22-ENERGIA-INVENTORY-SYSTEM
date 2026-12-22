-- Undoes supabase/561_a_paid_standard_ticket_and_its_vip_upgrade.sql: the January seminar's Standard and VIP upgrade tickets,
-- the triggers, functions, table and column of 561 go, and the functions it changed are production's of 22 Dec 2026 again.
-- Staff can then add free guests to the January seminar again. No guest, order, invoice, payment or message changes.
-- ONLY WHILE NEITHER TICKET IS ON AN INVOICE (a deleted one counts too): it refuses otherwise, and changes nothing. Once one
-- is sold, stop selling instead: take both tickets off sale on the event's Edit page. Those sold stay valid, and the app
-- from before 561 works with this database.
-- In ONE transaction (it refuses otherwise), at a quiet moment: it needs invoices and the guest list to itself for its last
-- moment. It waits 0.2 seconds at most for each, so nobody's request is ended by it: it gives up instead, with nothing
-- changed. Then run it again.
-- The older test files that begin by undoing 555 stop on a copy with 561 in: run this file on that copy first.
set local lock_timeout = '200ms';
do $undo$
declare
  c_now constant text[] := array[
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
    'event_ticket_options_for_sale(uuid,date)',     '3c85d07bae911a72bf280f64375a2fcb'];
  v_sold text;
begin
  if current_setting('lock_timeout') <> '200ms' then
    raise exception 'undo-561: run it in one transaction (begin; this file; commit;). Nothing was changed.'; end if;
  if to_regclass('public.event_paid_entry') is null then raise exception 'undo-561: 561 is not in'; end if;
  for i in 1 .. cardinality(c_now) by 2 loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_now[i]))) is distinct from c_now[i + 1] then
      raise exception 'undo-561: public.% was changed after 561, so this would undo that too. Nothing was changed.', c_now[i]; end if;
  end loop;
  select string_agg(distinct i.invoice_no, ', ') into v_sold
    from public.event_paid_entry r join public.invoice_items it on it.event_ticket_option_id in (r.standard_option_id, r.upgrade_option_id) join public.invoices i on i.id = it.invoice_id;
  if v_sold is not null then
    raise exception 'undo-561: a Standard ticket or VIP upgrade is on an invoice (%). Take both tickets off sale instead. Nothing was changed.', v_sold; end if;
end $undo$;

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
begin
  select * into it from public.invoice_items where id = p_item_id;
  if not found or it.line_kind <> 'event_ticket' then return; end if;
  select * into inv from public.invoices where id = it.invoice_id;
  v_reason := case
    when inv.deleted_at is not null or inv.status in ('cancelled','refunded') then 'Invoice cancelled or refunded'
    when public.event_ticket_line_refunded(p_item_id) > 0
         and public.event_ticket_line_refunded(p_item_id) >= coalesce(public.invoice_discounted_line_value(p_item_id), 0) - 0.005
      then 'Ticket refunded' end;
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
begin
  if old.line_kind = 'event_ticket' then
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
begin
  perform public.require_active_staff();
  if p_cancelled is null then raise exception 'Say whether the guest is cancelled or restored'; end if;
  select * into g from public.event_guests where id = p_guest_id for update;
  if not found then raise exception 'Guest not found'; end if;
  if not public.event_can_run(g.event_id) then raise exception 'You do not have access to this event'; end if;
  if g.source <> 'free' then
    raise exception 'A ticket guest comes from an invoice. Cancel or correct the invoice to remove them.'; end if;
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
begin
  if p_action is null or p_action not in ('cancel', 'refund_full', 'refund_partial') then return '{}'::jsonb; end if;
  select * into i from public.invoices where id = p_invoice_id;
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
             and exists (select 1 from public.event_web_settings s where s.vip_option_id = it.event_ticket_option_id))
            or (it.line_kind = 'voucher' and coalesce(it.is_foc, false)
                and exists (select 1 from public.invoice_items t
                              join public.event_web_settings s on s.vip_option_id = t.event_ticket_option_id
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
               'event_days', (select jsonb_agg(d.day order by d.day) from public.event_days d where d.event_id = e.id),
               -- The people on the line, including those off only while the
               -- invoice is cancelled or the ticket refunded.
               'guests', coalesce((select jsonb_agg(jsonb_build_object('guest_id', g.id, 'name', g.name, 'phone', g.phone,
                                     'customer_id', g.customer_id, 'status', g.status) order by g.line_position, g.created_at)
                                   from public.event_guests g where g.invoice_item_id = ii.id
                                    and (g.status = 'registered' or g.cancelled_reason in ('Invoice cancelled or refunded', 'Ticket refunded'))), '[]'))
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
             'days', (select jsonb_agg(jsonb_build_object('day', l.day, 'capacity', l.capacity, 'registered', l.registered)
                                       order by l.day) from public.event_day_load(e.id) l))
           order by (select min(d.day) from public.event_days d where d.event_id = e.id), e.name, o.sort_order, o.name)
      from public.event_ticket_options o join public.events e on e.id = o.event_id
     where o.is_active and e.is_active and e.deleted_at is null
       and (select max(d.day) from public.event_days d where d.event_id = e.id) >= p_business_date), '[]');
end $function$;

-- All it needs to itself, at once, in the order a sale takes them; and the invoices looked at again now that nobody can make one.
lock table public.invoices, public.invoice_items, public.event_ticket_options, public.event_web_settings, public.event_guests, public.event_paid_entry in access exclusive mode;
do $sold$
begin
  if exists (select 1 from public.event_paid_entry r join public.invoice_items it on it.event_ticket_option_id in (r.standard_option_id, r.upgrade_option_id))
     or exists (select 1 from public.event_guests where upgrade_of is not null) then
    raise exception 'undo-561: a Standard ticket or VIP upgrade was sold meanwhile. Take both tickets off sale instead. Nothing was changed.'; end if;
end $sold$;
drop trigger event_guests_one_entry on public.event_guests;
drop trigger event_guests_upgrade_follow on public.event_guests;
drop trigger event_guests_upgrade_check on public.event_guests;
drop trigger event_entry_tickets_fit on public.event_paid_entry;
drop trigger event_entry_tickets_fit on public.event_web_settings;
drop trigger event_entry_tickets_fit on public.event_ticket_options;
drop trigger event_entry_option_kept on public.event_ticket_options;
drop trigger event_entry_line_price on public.invoice_items;
drop trigger event_entry_invoice_total on public.invoices;
do $tickets$
declare r record; v_before jsonb;
begin
  for r in select * from public.event_paid_entry loop
    v_before := public.event_summary(r.event_id);
    delete from public.event_paid_entry where event_id = r.event_id;
    delete from public.event_ticket_options where id in (r.standard_option_id, r.upgrade_option_id);
    perform public.write_audit_ex('events', r.event_id, 'event_changed', v_before, public.event_summary(r.event_id), 'events', 'Paid entry taken out again (undo-561)', null);
  end loop;
end $tickets$;
drop index public.event_guests_one_upgrade;
alter table public.event_guests drop column upgrade_of;
drop table public.event_paid_entry;
drop function public.event_standard_guests(uuid,uuid,text);
drop function public.event_entry(uuid);
drop function public.trg_event_entry_option_kept();
drop function public.trg_event_entry_options();
drop function public.trg_event_entry_total();
drop function public.trg_event_entry_line();
drop function public.trg_event_one_entry();
drop function public.trg_event_upgrade_follow();
drop function public.event_vip_from_foc(uuid);
drop function public.event_set_entry_days(uuid,jsonb);
drop function public.event_entry_line_people(uuid);
drop function public.event_sync_entry_line(uuid,jsonb);
drop function public.event_entry_line_holds(uuid,numeric);
drop function public.event_upgrade_problem(uuid,uuid);
drop function public.event_standard_foc(uuid);
drop function public.event_ticket_held(uuid,text,text,uuid);
drop function public.event_same_person(text,text[],uuid,text,text[],uuid);
drop function public.event_phone_end(text);
drop function public.event_guest_phones(text,uuid);
drop function public.event_invoice_label(uuid);
drop function public.event_price_text(numeric);

do $check$
declare
  c_was constant text[] := array[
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
    'event_ticket_options_for_sale(uuid,date)',     '45b148beb46a9e717b23a6b89eab1c91'];
begin
  for i in 1 .. cardinality(c_was) by 2 loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_was[i]))) is distinct from c_was[i + 1] then
      raise exception 'undo-561: public.% did not come back as it was', c_was[i]; end if;
  end loop;
  perform pg_notify('pgrst', 'reload schema');
end $check$;
