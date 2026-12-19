-- Undoes supabase/560_an_event_can_have_a_vip_limit.sql: its triggers, functions and table go, and the four functions it
-- changed are production's of 19 Dec 2026 again. Every event then sells VIP without a limit. No guest, order, invoice,
-- payment or message changes, and the audit log keeps who set which limit. The app hides the VIP places line.
-- To stop the limit without this: clear it on the event's page (an Owner or Manager).
-- While an event has a limit it refuses, unless the same transaction first runs:
--   select set_config('energia.undo560_drop_limits', 'on', true);
-- In ONE transaction (it refuses otherwise), at a quiet moment: taking out the triggers and the table needs event_guests,
-- events and profiles to itself, so every request of the app waits for its last moment. It asks for them in the order a
-- request does and waits 0.2 seconds at most for each, so nobody's request is ended by it: it gives up instead, with
-- nothing changed. Then run it again.
set local lock_timeout = '200ms';
do $undo$
declare
  c_now constant text[] := array[
    'event_web_open_state(uuid)',             '86f9e3903133977e65c511f27cbe5c24',
    'event_web_vip_checkout(uuid,jsonb)',     'fe81bbd17fef56fb86094a2ab630a200',
    'event_web_vip_transfer(uuid,jsonb)',     '8575dadd77556b6d33d96a21882e1996',
    'event_vip_make_invoices(uuid,boolean)',  '65f3ec39233fec346e49fde838413c42'];
begin
  if current_setting('lock_timeout') <> '200ms' then
    raise exception 'undo-560: run it in one transaction (begin; this file; commit;). Nothing was changed.'; end if;
  if to_regclass('public.event_vip_limits') is null then raise exception 'undo-560: 560 is not in'; end if;
  for i in 1 .. cardinality(c_now) by 2 loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_now[i]))) is distinct from c_now[i + 1] then
      raise exception 'undo-560: public.% was changed after 560, so this would undo that too. Nothing was changed.', c_now[i]; end if;
  end loop;
  if exists (select 1 from public.event_vip_limits) and coalesce(current_setting('energia.undo560_drop_limits', true), '') <> 'on' then
    raise exception 'undo-560: an event has a VIP limit, and this ends it. Nothing was changed.'; end if;
end $undo$;

CREATE OR REPLACE FUNCTION public.event_web_open_state(p_event_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  e public.events%rowtype; s public.event_web_settings%rowtype; o public.event_ticket_options%rowtype;
  v_now timestamp := now() at time zone 'Asia/Singapore';
  v_days jsonb; v_last date; v_count integer; v_open integer; v_reason text;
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
    'vip_on_sale', v_reason is null and o.id is not null and o.is_active and o.days_count = v_count);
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
  if not (v_state->>'vip_on_sale')::boolean then v_reasons := v_reasons || 'VIP is off sale'::text; end if;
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

-- All it needs to itself, at once; and the limits looked at again now that nobody can set one.
lock table public.profiles, public.events, public.event_guests, public.event_vip_limits in access exclusive mode;
do $limits$
begin
  if exists (select 1 from public.event_vip_limits) and coalesce(current_setting('energia.undo560_drop_limits', true), '') <> 'on' then
    raise exception 'undo-560: an event has a VIP limit, and this ends it. Nothing was changed.'; end if;
end $limits$;
drop trigger event_guests_vip_limit on public.event_guests;
drop trigger event_guests_vip_limit_before on public.event_guests;
drop function public.event_vip_limit_save(uuid, integer);
drop function public.event_vip_places(uuid);
drop function public.trg_event_vip_limit();
drop function public.event_vip_order_full(uuid);
drop function public.event_vip_no_room(uuid, integer);
drop function public.event_vip_count(uuid, uuid);
drop table public.event_vip_limits;

do $check$
declare
  c_was constant text[] := array[
    'event_web_open_state(uuid)',             '1eedb951b6b5f4e4420090a670b8b7be',
    'event_web_vip_checkout(uuid,jsonb)',     '6361286d51711f27daf87c3b08b4ca2b',
    'event_web_vip_transfer(uuid,jsonb)',     'c6971fdea4b9e599ad136fc862d66694',
    'event_vip_make_invoices(uuid,boolean)',  '9568ba74dbc14b435e12e73fdabcc577'];
begin
  for i in 1 .. cardinality(c_was) by 2 loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_was[i]))) is distinct from c_was[i + 1] then
      raise exception 'undo-560: public.% did not come back as it was', c_was[i]; end if;
  end loop;
  perform pg_notify('pgrst', 'reload schema');
end $check$;
