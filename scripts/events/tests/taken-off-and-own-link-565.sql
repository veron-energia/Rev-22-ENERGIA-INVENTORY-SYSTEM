-- 565: who staff took off the guest list waits for staff again, also while the website takes the entry fee; and a personal
-- link tells only what its own sign-up is.
--   A on the list by another record (counter Standard, VIP, FOC, another sign-up): one answer, whatever that record is
--   B the same for somebody registered free here, with the website's part off, and on
--   C taken off, or closed, here; and on the list by a ticket
--   D by their own sign-up: everything as it was
--   E taken off by staff, and signing up again while the website takes the fee
--   F a checkout staff closed stays closed, whatever words they used
--   G who may call what; nothing sent; nothing left over
-- Each statement is its own transaction, as each press in the app is. The same moment twice is taken-off-and-own-link-race-565.sh.
-- It COMMITS what it makes (every person invented, ACMA's fictional +61 2 5550 phones): throwaway copy only, with 565 in.
--   psql -X -v throwaway=1 -f scripts/events/tests/taken-off-and-own-link-565.sql
\set ON_ERROR_STOP on
\if :{?throwaway}
\else
do $$ begin raise exception 'not run: this file commits what it makes. Use a throwaway copy, with -v throwaway=1'; end $$;
\endif
select current_database() = 'postgres' as on_hosted \gset
\if :on_hosted
do $$ begin raise exception 'not run: a database named postgres may be a hosted project''s'; end $$;
\endif
\o /dev/null
set lock_timeout = '10s';
set statement_timeout = '120s';
set check_function_bodies = off;  -- some helpers below name later ones
create temp table failed(n serial, msg text);
create function pg_temp.check(ok boolean, msg text) returns void language plpgsql as
$$begin if ok is distinct from true then insert into failed(msg) values (msg); raise notice 'FAIL  %', msg; else raise notice 'PASS  %', msg; end if; end$$;
create temp table fx(k text primary key, v uuid);
create temp table tx(k text primary key, v text);
create function pg_temp.fx(key text) returns uuid language sql as $$ select v from fx where k = key $$;
create function pg_temp.tx(key text) returns text language sql as $$ select v from tx where k = key $$;
create function pg_temp.putx(key text, val uuid) returns uuid language sql as
$$ insert into fx values (key, val) on conflict (k) do update set v = excluded.v returning v $$;
create function pg_temp.put(key text, val text) returns text language sql as
$$ insert into tx values (key, val) on conflict (k) do update set v = excluded.v returning v $$;
create function pg_temp.d(n int) returns date language sql as $$ select public.sg_today() + n $$;
create function pg_temp.ph(n int) returns text language sql as $$ select '+6125550' || lpad(((pg_temp.tx('phbase')::int + n) % 10000)::text, 4, '0') $$;

-- q as that login, the way a page reaches it, with the checks a commit makes; its answer, or { err: SQLSTATE, msg }.
create function pg_temp.call(key text, q text) returns jsonb language plpgsql as
$$declare v jsonb; st text; m text; r text := case when key in ('anon', 'service') then case key when 'anon' then 'anon' else 'service_role' end else 'authenticated' end;
begin
  perform set_config('request.jwt.claim.sub', coalesce(pg_temp.fx(key)::text, ''), true), set_config('request.jwt.claim.role', r, true),
          set_config('request.jwt.claims', json_build_object('sub', pg_temp.fx(key), 'role', r)::text, true);
  begin
    execute 'set local role ' || r;
    execute q into v;
    execute 'reset role';
    set constraints all immediate;
    set constraints all deferred;
    return coalesce(v, 'null'::jsonb);
  exception when others then
    get stacked diagnostics st = returned_sqlstate, m = message_text;
    return jsonb_build_object('err', st, 'msg', m);
  end;
end$$;
-- A read in its own right: one written into the statement that made the change would see what was there before it.
create function pg_temp.val(q text) returns text language plpgsql as $$declare v text; begin execute q into v; return v; end$$;
create function pg_temp.limit_is(ev text) returns integer language sql as $$ select people_limit from public.event_vip_limits where event_id = pg_temp.fx(ev) $$;
create function pg_temp.set_limit(key text, ev text, n int) returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.event_vip_limit_save(p_event_id => %L, p_limit => %L)', pg_temp.fx(ev), n)) $$;
create function pg_temp.places(key text, ev text) returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.event_vip_places(p_event_id => %L)', pg_temp.fx(ev))) $$;
-- On the list / with payments waiting / with open checkouts.
create function pg_temp.n(ev text) returns text language sql as $$ select on_list || '/' || paid || '/' || people from public.event_vip_count(pg_temp.fx(ev)) $$;
-- What stands on an event and its money, in one fingerprint: a refusal must change none of it.
create function pg_temp.state() returns text language sql as $$
  select md5(coalesce((select string_agg(to_jsonb(g)::text, '|' order by g.id) from public.event_guests g), '')
    || coalesce((select string_agg(to_jsonb(d)::text, '|' order by d.guest_id, d.day) from public.event_guest_days d), '')
    || coalesce((select string_agg(to_jsonb(i)::text, '|' order by i.id) from public.invoices i), '')
    || coalesce((select string_agg(to_jsonb(i)::text, '|' order by i.id) from public.invoice_items i), '')
    || (select count(*) from public.invoice_payments) || '/' || (select count(*) from public.invoice_revisions) || '/' || (select count(*) from public.audit_logs)
    || coalesce((select string_agg(to_jsonb(o)::text, '|' order by o.id) from public.event_vip_orders o), '')) $$;
-- A person on a ticket: their days (1 to 3: the event's first, second, third) and, on an upgrade, their Standard record.
create function pg_temp.person(nm text, ph int default null, cust uuid default null, guest uuid default null, days int[] default null, up uuid default null) returns jsonb language sql as
$$ select jsonb_strip_nulls(jsonb_build_object('name', nm, 'phone', case when ph is not null then pg_temp.ph(ph) end, 'customer_id', cust, 'guest_id', guest, 'upgrade_of', up,
     'days', case when days is not null then (select coalesce(jsonb_agg(pg_temp.d(13 + x)), '[]') from unnest(days) x) end)) $$;
create function pg_temp.days_of(opt text) returns jsonb language sql as
$$ select to_jsonb(array(select d.day from public.event_days d join public.event_ticket_options o on o.event_id = d.event_id where o.id = pg_temp.fx(opt) order by d.day limit (select days_count from public.event_ticket_options where id = pg_temp.fx(opt)))) $$;
create function pg_temp.line(opt text, people jsonb) returns jsonb language sql as
$$ select jsonb_build_object('kind', 'event_ticket', 'event_ticket_option_id', pg_temp.fx(opt), 'quantity', jsonb_array_length(people), 'event_days', pg_temp.days_of(opt), 'attendees', people) $$;
-- A sale at the counter by that login; the invoice is kept as fx(tag). more: extra keys of the line; hdr: of the invoice.
create function pg_temp.sell(key text, tag text, opt text, people jsonb, cust uuid default null, more jsonb default '{}', hdr jsonb default '{}', others jsonb default '[]') returns jsonb language plpgsql as
$$declare v jsonb; begin
  v := pg_temp.call(key, format('select to_jsonb(public.create_invoice_with_details(%L, %L, %L::jsonb, %L::jsonb))', pg_temp.fx('store'), coalesce(cust, pg_temp.fx('buyer')),
         jsonb_build_array(pg_temp.line(opt, people) || more) || others, jsonb_build_object('business_date', public.sg_today(), 'manual_discount', 0, 'request_id', gen_random_uuid()) || hdr));
  if jsonb_typeof(v) = 'string' then perform pg_temp.putx(tag, (v #>> '{}')::uuid); end if;
  return v;
end$$;
create function pg_temp.ok(v jsonb) returns boolean language sql as $$ select case when jsonb_typeof(v) = 'object' then not (v ? 'err') else true end $$;
-- Sold and paid.
create function pg_temp.sold(tag text, opt text, people jsonb, cust uuid default null) returns boolean language plpgsql as
$$declare v jsonb; begin
  v := pg_temp.sell('staff', tag, opt, people, cust); if jsonb_typeof(v) <> 'string' then raise notice 'sell %: %', tag, v; return false; end if;
  v := pg_temp.pay('staff', tag); if not pg_temp.ok(v) then raise notice 'pay %: %', tag, v; return false; end if;
  return pg_temp.money(tag) like 'paid/%';
end$$;
create function pg_temp.pay(key text, tag text) returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.record_invoice_settlement(%L, %L::jsonb, %L)', pg_temp.fx(tag),
     jsonb_build_object('arrangements', '[]'::jsonb, 'receipts', jsonb_build_array(jsonb_build_object('key', 'line-0', 'payment_method_id', pg_temp.fx('cash'),
       'amount', (select total_amount from public.invoices where id = pg_temp.fx(tag)), 'payment_date', public.sg_today()))), gen_random_uuid())) $$;
-- The invoice's ticket line as a correction sends it back, with the people given (or its own, as invoice_event_guests gives them).
create function pg_temp.back(tag text, opt text default null, people jsonb default null) returns jsonb language sql as
$$ select jsonb_build_array(jsonb_build_object('kind', 'event_ticket', 'invoice_item_id', it.id, 'unit_price', it.unit_price,
      'event_ticket_option_id', coalesce(pg_temp.fx(opt), it.event_ticket_option_id),
      'event_days', case when opt is null then to_jsonb(it.event_days) else pg_temp.days_of(opt) end,
      'quantity', jsonb_array_length(p.x), 'attendees', p.x))
     from public.invoice_items it
     cross join lateral (select coalesce(people, (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('guest_id', g.id, 'name', g.name, 'phone', g.phone, 'customer_id', g.customer_id,
                                                           'days', (select jsonb_agg(d.day order by d.day) from public.event_guest_days d where d.guest_id = g.id), 'upgrade_of', g.upgrade_of)) order by g.line_position)
                                                    from public.event_guests g where g.invoice_item_id = it.id and (g.status = 'registered' or g.cancelled_reason like 'Upgraded to VIP%'))) as x) p
    where it.invoice_id = pg_temp.fx(tag) and it.line_kind = 'event_ticket' $$;
create function pg_temp.correct(key text, tag text, items jsonb) returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.correct_invoice(%L, %L::jsonb, %L::jsonb, %L, %L)', pg_temp.fx(tag), items, '{}', 'TL565 correction', gen_random_uuid())) $$;
-- Cancel or refund as the app does it: staff ask, an Owner or Manager allows it, and any money is recorded as paid back.
create function pg_temp.cancel(key text, tag text, act text default 'cancel', lines jsonb default '[]') returns jsonb language plpgsql as
$$declare r jsonb; begin
  r := pg_temp.call('staff', format('select public.request_invoice_action_v2(%L, %L, %L::jsonb, %L, null, %L)', pg_temp.fx(tag), act, lines, 'TL565 cancel', gen_random_uuid()));
  if r ? 'err' then return r; end if;
  return pg_temp.call(key, format('select public.resolve_invoice_action_v2(%L, true, %L, %L, %L::jsonb, null, %L)', r->>'request_id', 'TL565 cancelled', r->'plan'->>'plan_hash', '[]',
    (select paid_amount > 0 from public.invoices where id = pg_temp.fx(tag))));
end$$;
create function pg_temp.plan_block(tag text, act text default 'cancel', lines jsonb default '[]') returns text language plpgsql as
$$declare v jsonb; begin
  perform set_config('request.jwt.claim.sub', pg_temp.fx('owner')::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  v := public.invoice_action_plan(pg_temp.fx(tag), act, lines);
  return (select string_agg((b->>'code') || ': ' || (b->>'message'), ' | ') from jsonb_array_elements(v->'blockers') b);
end$$;
create function pg_temp.reopen(key text, tag text) returns jsonb language sql as
$$ select pg_temp.call(key, format('select to_jsonb(public.reopen_invoice(%L, %L, %L))', pg_temp.fx(tag), 'TL565 reopen', gen_random_uuid())) $$;
create function pg_temp.guest(tag text, nm text) returns uuid language sql as $$ select id from public.event_guests where invoice_id = pg_temp.fx(tag) and name = nm order by created_at desc limit 1 $$;
-- status/total/paid of an invoice; status, reason and days (1, 2, 3; * checked in) of a guest; how often someone is on the list.
create function pg_temp.money(tag text) returns text language sql as $$ select status || '/' || total_amount || '/' || paid_amount from public.invoices where id = pg_temp.fx(tag) $$;
create function pg_temp.g(gid uuid) returns text language sql as
$$ select g.status || coalesce(' (' || split_part(g.cancelled_reason, ' ·', 1) || ')', '') || ' '
       || coalesce((select string_agg((d.day - pg_temp.d(13)) || case when d.attended_at is not null then '*' else '' end, ',' order by d.day) from public.event_guest_days d where d.guest_id = g.id), '-')
     from public.event_guests g where g.id = gid $$;
create function pg_temp.listed(nm text, ev text default 'ev') returns bigint language sql as $$ select count(*) from public.event_guests where event_id = pg_temp.fx(ev) and name = nm and status = 'registered' $$;
create function pg_temp.entry(key text default 'staff', ev text default 'ev') returns jsonb language sql as $$ select pg_temp.call(key, format('select public.event_entry(%L)', pg_temp.fx(ev))) $$;
create function pg_temp.set_days(key text, gid uuid, days int[], ev text default 'ev') returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.event_save_guest(%L::jsonb)', (select jsonb_build_object('id', g.id, 'event_id', pg_temp.fx(ev), 'name', g.name, 'phone', g.phone, 'customer_id', g.customer_id,
     'days', (select coalesce(jsonb_agg(pg_temp.d(13 + x)), '[]') from unnest(days) x)) from public.event_guests g where g.id = gid))) $$;
create function pg_temp.check_in(gid uuid, n int, yes boolean default true) returns jsonb language sql as
$$ select pg_temp.call('staff', format('select public.event_check_in(%L, %L, %L, %L)', gid, pg_temp.d(13 + n), yes, case when yes then 'D' || n end)) $$;

-- The event's website: one message, as the edge function hands it in.
create function pg_temp.web(key text, typ text, body jsonb) returns jsonb language sql as
$$ select pg_temp.call('service', format('select public.event_web_call(%L, %L, %L, %L::jsonb)', pg_temp.tx('hash:' || key),
     case when typ in ('event_info', 'person', 'sync') then null else gen_random_uuid() end, typ,
     jsonb_build_object('type', typ, 'event', pg_temp.tx('code')) || body)) $$;
create function pg_temp.bid(prefix text, tag text) returns text language sql as
$$ select prefix || '-' || to_char(public.sg_today(), 'YYYYMMDD') || '-' || upper(substr(md5(pg_temp.tx('sfx') || prefix || tag), 1, 8)) $$;
-- One form, signed up: the first person on phone ph, the next on ph + 1, ...; price: what the form showed, in cents (null: an
-- older website, which sends none). Their tokens are kept as tx('t:<first name>').
create function pg_temp.reg(key text, firsts text[], ph int, price int default 1000, days int[] default '{1}', surname text default 'Vlimit', id text default null, mail text default null) returns jsonb language plpgsql as
$$declare v jsonb; begin
  v := pg_temp.web(key, 'register', jsonb_build_object('registration', jsonb_build_object('registration_id', pg_temp.bid('REG', coalesce(id, key || firsts[1])),
    'submitted_at', now(), 'referral_code', null, 'people', (select jsonb_agg(jsonb_build_object('position', n, 'first_name', f, 'last_name', surname,
      'phone', pg_temp.ph(ph + n::int - 1), 'email', coalesce(mail, 'tl565-' || lower(f) || '-' || lower(pg_temp.tx('sfx')) || '@example.com'), 'days', (select jsonb_agg(pg_temp.d(13 + x)) from unnest(days) x), 'vip', false) order by n)
        from unnest(firsts) with ordinality u(f, n))) || case when price is null then '{}'::jsonb else jsonb_build_object('entry_price_cents', price) end));
  for i in 1 .. cardinality(firsts) loop
    if v->'people'->(i - 1)->>'upgrade_token' is not null then perform pg_temp.put('t:' || firsts[i], v->'people'->(i - 1)->>'upgrade_token'); end if; end loop;
  return v;
end$$;
create function pg_temp.person_of(first text) returns public.event_registration_people language sql as
$$ select * from public.event_registration_people where upgrade_token = pg_temp.tx('t:' || first) $$;
create function pg_temp.toks(firsts text[]) returns jsonb language sql as $$ select coalesce(jsonb_agg(pg_temp.tx('t:' || f) order by n), '[]') from unnest(firsts) with ordinality u(f, n) $$;
-- What an order buys: vips get VIP, entries pay the entry fee alone (null: an older website, which has no such list).
create function pg_temp.buys(vips text[], entries text[]) returns jsonb language sql as
$$ select jsonb_build_object('upgrade_tokens', pg_temp.toks(vips)) || case when entries is null then '{}'::jsonb else jsonb_build_object('entry_tokens', pg_temp.toks(entries)) end $$;
create function pg_temp.checkout(tag text, vips text[], entries text[] default null, key text default 'live', ago interval default '0') returns jsonb language sql as
$$ select pg_temp.web(key, 'vip_checkout', jsonb_build_object('order', jsonb_build_object('order_id', pg_temp.bid('VIP', tag),
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', 'tl565-payer@example.com', 'phone', null), 'livemode', key = 'live', 'checkout_opened_at', now() - ago) || pg_temp.buys(vips, entries))) $$;
create function pg_temp.uid(s text) returns text language sql as
$$ select substr(md5(s), 1, 8) || '-' || substr(md5(s), 9, 4) || '-4' || substr(md5(s), 14, 3) || '-a' || substr(md5(s), 18, 3) || '-' || substr(md5(s), 21, 12) $$;
create function pg_temp.paid(tag text, vips text[], entries text[], cents int, key text default 'live') returns jsonb language sql as
$$ select pg_temp.web(key, 'vip_paid', jsonb_build_object('payment', jsonb_build_object('order_id', pg_temp.bid('VIP', tag), 'provider', 'hitpay',
     'payment_request_id', pg_temp.uid('r' || tag || pg_temp.tx('sfx')), 'payment_id', pg_temp.uid('p' || tag || pg_temp.tx('sfx')), 'amount_cents', cents,
     'currency', 'SGD', 'livemode', key = 'live', 'paid_at', now(),
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', 'tl565-payer@example.com', 'phone', null)) || pg_temp.buys(vips, entries))) $$;
create function pg_temp.transfer(tag text, vips text[], entries text[], cents int, key text default 'live') returns jsonb language sql as
$$ select pg_temp.web(key, 'vip_transfer', jsonb_build_object('order', jsonb_build_object('order_id', pg_temp.bid('VIP', tag),
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', 'tl565-payer@example.com', 'phone', pg_temp.ph(8000 + length(tag))), 'method', 'paynow', 'reference', 'REF ' || tag,
     'paid_on', public.sg_today(), 'amount_cents', cents, 'submitted_at', now()) || pg_temp.buys(vips, entries))) $$;
-- A person's own page, in short: entry / VIP / what they can do now and at what price.
create function pg_temp.page(first text, key text default 'live') returns text language sql as
$$ select concat_ws(' ', v->>'entry', v->>'vip', case when (v->>'can_pay_entry')::boolean then 'entry:' || (v->>'entry_price_cents') end,
     case when (v->>'can_upgrade')::boolean then 'vip:' || (v->>'vip_price_cents') else v->>'reason' end)
     from (select coalesce(a->'person', a) || case when a ? 'vip_price_cents' and not (a->'person') ? 'vip_price_cents' then jsonb_build_object('vip_price_cents', a->'vip_price_cents') else '{}' end as v
             from pg_temp.web(key, 'person', jsonb_build_object('upgrade_token', pg_temp.tx('t:' || first))) a) x $$;
-- The days a person's own page says they come.
create function pg_temp.page_days(first text) returns text language sql as
$$ select string_agg((d::date - pg_temp.d(13))::text, ',' order by d) from jsonb_array_elements_text(pg_temp.web('live', 'person', jsonb_build_object('upgrade_token', pg_temp.tx('t:' || first)))->'person'->'days') d $$;
create function pg_temp.setting(key text, paid boolean, price numeric default null, web boolean default false, ev text default 'ev') returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.event_entry_save(p_event_id => %L, p_paid => %L, p_price => %L, p_website => %L)', pg_temp.fx(ev), paid, price, web)) $$;
-- What an order bought: each person's ticket, price and invoice's state, in order.
create function pg_temp.bought(tag text) returns text language sql as
$$ select string_agg(op.ticket || ' ' || coalesce(op.amount_cents::text, '-') || coalesce(' ' || i.status || '/' || i.total_amount || '/' || i.paid_amount, ''), ', ' order by op.position)
     from public.event_vip_order_people op left join public.invoices i on i.id = op.invoice_id where op.order_ref = (pg_temp.o(tag)).id $$;
create function pg_temp.tickets() returns text language sql as
$$ select string_agg(name || ' ' || price || case when is_active then ' on' else ' off' end, ', ' order by sort_order) from public.event_ticket_options where event_id = pg_temp.fx('ev') $$;
create function pg_temp.sync() returns jsonb language plpgsql as
$$begin update public.event_web_settings set last_sync_at = now() - interval '2 minutes' where event_id = pg_temp.fx('ev'); return pg_temp.web('live', 'sync', '{}'); end$$;
create function pg_temp.row_of(v jsonb, nm text) returns text language sql as
$$ select string_agg(concat_ws('/', x->>'source', x->>'status', x->>'entry', x->>'vip', jsonb_array_length(x->'days'),
     case when x->>'entry_invoice_no' is not null then 'E' end, x->>'entry_method', case when x->>'vip_invoice_no' is not null then 'V' end, x->>'vip_method'), ' + ' order by x->>'registered_at')
     from jsonb_array_elements(v->'people') x where x->>'name' = nm $$;
create function pg_temp.unpaid(nm text) returns text language sql as
$$ select string_agg(concat_ws('/', x->>'entry', x->>'waiting', jsonb_array_length(x->'days')), ' + ') from jsonb_array_elements(pg_temp.entry()->'unpaid') x where x->>'name' = nm $$;
create function pg_temp.invoice_as(tag text, first text, key text) returns uuid language sql as
$$ select pg_temp.putx(key, (select op.invoice_id from public.event_vip_order_people op where op.order_ref = (pg_temp.o(tag)).id and op.person_id = (pg_temp.person_of(first)).id)) $$;
create function pg_temp.o(tag text) returns public.event_vip_orders language sql as $$ select * from public.event_vip_orders where order_id = pg_temp.bid('VIP', tag) $$;
create function pg_temp.invoices_of(tag text) returns bigint language sql as
$$ select count(*) from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref where o.order_id = pg_temp.bid('VIP', tag) and op.invoice_id is not null $$;
create function pg_temp.make(key text, tag text) returns jsonb language sql as $$ select pg_temp.call(key, format('select public.event_vip_order_invoice(%L)', (pg_temp.o(tag)).id)) $$;
-- The checkout opened longer ago than it lasts (70 minutes).
create function pg_temp.run_out(tag text) returns void language sql as
$$ update public.event_vip_orders set created_at = created_at - interval '71 minutes', checkout_opened_at = checkout_opened_at - interval '71 minutes',
          expires_at = expires_at - interval '71 minutes' where order_id = pg_temp.bid('VIP', tag) $$;
create function pg_temp.sale() returns text language sql as $$ select (pg_temp.web('live', 'event_info', '{}')->'event'->'vip'->>'on_sale') $$;

-- Refused for who asks (42501, however it is said).
create function pg_temp.denied(v jsonb) returns boolean language sql as $$ select coalesce(v->>'err' = '42501', false) $$;
create function pg_temp.food(what text) returns jsonb language sql as
$$ select jsonb_build_object('food', what, 'food_other', null, 'allergy', null, 'allergy_details', null, 'timing', '[]'::jsonb, 'talks', '[]'::jsonb, 'access', '[]'::jsonb, 'access_other', null, 'heard_from', null, 'heard_from_other', null, 'question', null) $$;
create function pg_temp.extras() returns jsonb language sql as $$ select pg_temp.call('staff', format('select public.event_web_guest_extras(%L)', pg_temp.fx('ev'))) $$;
create function pg_temp.orders() returns jsonb language sql as $$ select case when jsonb_typeof(v) = 'array' then v else v->'orders' end from pg_temp.call('manager', format('select public.event_vip_orders_list(%L)', pg_temp.fx('ev'))) v $$;
create function pg_temp.close(key text, first text) returns jsonb language sql as $$ select pg_temp.call(key, format('select public.event_registration_close(%L, %L)', (pg_temp.person_of(first)).id, 'TL565 closed')) $$;
create function pg_temp.dismiss(key text, tag text, why text) returns jsonb language sql as $$ select pg_temp.call(key, format('select public.event_vip_order_dismiss(%L, %L, true)', (pg_temp.o(tag)).id, why)) $$;
create function pg_temp.closed_refunded(key text, tag text) returns jsonb language sql as $$ select pg_temp.call(key, format('select public.event_vip_order_close_refunded(%L, %L, true)', (pg_temp.o(tag)).id, 'TL565 refunded in HitPay')) $$;
-- A ticket's On sale, as the event's Edit page saves it.
create function pg_temp.sale_of(opt text, yes boolean) returns jsonb language sql as
$$ select pg_temp.call('manager', format('select to_jsonb(public.event_save(%L::jsonb))', jsonb_build_object('id', e.id, 'name', e.name, 'daily_start', e.daily_start, 'daily_end', e.daily_end, 'is_active', e.is_active,
     'days', (select jsonb_agg(jsonb_build_object('day', d.day, 'capacity', d.capacity) order by d.day) from public.event_days d where d.event_id = e.id),
     'store_ids', (select jsonb_agg(s.store_id) from public.event_stores s where s.event_id = e.id),
     'options', (select jsonb_agg(jsonb_build_object('id', o.id, 'name', o.name, 'days_count', o.days_count, 'price', o.price, 'is_active', case when o.id = pg_temp.fx(opt) then yes else o.is_active end) order by o.sort_order) from public.event_ticket_options o where o.event_id = e.id))))
     from public.events e where e.id = pg_temp.fx('ev') $$;

-- ═════ Fixtures ═════
do $$
declare sfx text := upper(substr(md5(random()::text || clock_timestamp()::text), 1, 6)); u uuid; k text; st uuid; st2 uuid; x uuid; n text; pm uuid[] := '{}'; v1 uuid; v2 uuid; src uuid; e uuid; r jsonb;
begin
  if pg_get_functiondef('public.event_web_person_view(uuid)'::regprocedure) not like '%other\_record%' then raise exception '565 is not in on this database'; end if;
  insert into tx values ('sfx', sfx), ('phbase', (floor(random() * 1500))::int::text);
  foreach k in array array['owner', 'manager', 'admin', 'staff', 'stock', 'elsewhere', 'left', 'customer'] loop
    u := gen_random_uuid();
    insert into auth.users(id, email) values (u, 'tl565-' || k || '-' || lower(sfx) || '@example.invalid');
    insert into fx values (k, u);
  end loop;
  insert into public.profiles(id, full_name, email, role, is_active)
  select f.v, 'TL565 ' || f.k, 'tl565-' || f.k || '-' || lower(sfx) || '@example.invalid',
         case f.k when 'stock' then 'inventory_manager' when 'elsewhere' then 'manager' when 'left' then 'owner' else f.k end::public.user_role, f.k <> 'left' from fx f where f.k <> 'customer';
  insert into public.app_settings(id) values (true) on conflict (id) do nothing;
  perform set_config('request.jwt.claim.sub', pg_temp.fx('owner')::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  insert into public.stores(name, code, country_code) values ('TL565 Hall ' || sfx, 'TL565H' || sfx, 'SG') returning id into st;
  insert into public.stores(name, code, country_code) values ('TL565 Shop ' || sfx, 'TL565S' || sfx, 'SG') returning id into st2;
  insert into fx values ('store', st), ('shop', st2);
  insert into public.user_store_assignments(user_id, store_id) select pg_temp.fx(q), st from unnest(array['manager', 'staff', 'stock', 'left']) q union all select pg_temp.fx('elsewhere'), st2;
  insert into public.payment_methods(name, is_active) values ('TL565 Cash ' || sfx, true) returning id into x; insert into fx values ('cash', x);
  foreach n in array array['HitPay (online)', 'PayNow', 'Bank Transfer'] loop
    x := null;
    select id into x from public.payment_methods where lower(btrim(name)) = lower(n) and deleted_at is null order by created_at limit 1;
    if x is null then insert into public.payment_methods(name, is_active) values (n, true) returning id into x; else update public.payment_methods set is_active = true where id = x; end if;
    pm := pm || x;
  end loop;
  insert into public.customer_source_options(label, is_active, requires_details, sort_order) values ('TL565 ' || sfx, true, true, 9999) returning id into src;
  insert into public.vouchers(name, code, voucher_kind, qty_type, selling_price, is_active) values ('TL565 3-in-1 ' || sfx, 'TL5653IN1' || sfx, 'normal', 'unlimited', 216, true) returning id into v1;
  insert into public.voucher_store_prices(voucher_id, store_id, selling_price, available_at_store) values (v1, st, 216, true);
  insert into fx values ('three', v1);
  -- The seminar with the limit (three days, VIP covers all; one free day too), another seminar, and one with no website.
  e := public.event_save(jsonb_build_object('name', 'TL565 Winter ' || sfx, 'daily_start', '10:00', 'daily_end', '19:00',
    'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(14)), jsonb_build_object('day', pg_temp.d(15)), jsonb_build_object('day', pg_temp.d(16))), 'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', '3 Days', 'days_count', 3, 'price', 94))));
  insert into fx values ('ev', e);
  insert into fx select 'vip', id from public.event_ticket_options where event_id = e;
  insert into public.products(name, sku, product_type) values ('TL565 Socks', 'TL565-S-' || sfx, 'own') returning id into x; insert into fx values ('socks', x);
  insert into public.store_inventory(store_id, product_id, current_qty) values (st, x, 5);
  perform public.event_web_settings_save(e, jsonb_build_object('code', 'TL565-' || sfx, 'mode', 'live', 'venue', null, 'store_id', st, 'acting_profile_id', pg_temp.fx('owner'),
    'vip_option_id', pg_temp.fx('vip'), 'vip_voucher_ids', jsonb_build_array(v1), 'gift_product_ids', jsonb_build_array(pg_temp.fx('socks')), 'hitpay_payment_method_id', pm[1],
    'paynow_payment_method_id', pm[2], 'bank_payment_method_id', pm[3], 'source_option_id', src, 'source_details', 'TL565 (website)', 'sync_url', null));
  insert into tx values ('code', 'TL565-' || sfx);
  foreach k in array array['live', 'test'] loop
    r := public.event_web_key_create(e, k, 'TL565 ' || k);
    insert into tx values ('hash:' || k, encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
  end loop;
  e := public.event_save(jsonb_build_object('name', 'TL565 Autumn ' || sfx, 'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(0)), jsonb_build_object('day', pg_temp.d(1))), 'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', '2 Day', 'days_count', 2, 'price', 94))));
  insert into fx values ('other', e); insert into fx select 'other_vip', id from public.event_ticket_options where event_id = e;
  insert into public.customers(full_name, phone) values ('Vlimit Buyer', pg_temp.ph(1)) returning id into x; insert into fx values ('buyer', x);
  insert into public.customers(full_name, phone) values ('Ana Vlimit', pg_temp.ph(2)) returning id into x; insert into fx values ('ana', x);
  insert into public.customers(full_name, phone) values ('Ana Vlimit', pg_temp.ph(3)) returning id into x; insert into fx values ('ana_other', x);
  -- 526's and 555's website flows ask for no more here; the message tables as they are now:
  insert into tx values ('messages', (select (select count(*) from public.affiliate_whatsapp_outbox) || '/' || (select count(*) from public.auth_email_deliveries) || '/' || (select count(*) from public.affiliate_email_codes)
                                            || '/' || (select count(*) from net.http_request_queue)));
end $$;

-- ═════ 565's own helpers ═════
-- All that a person's own page is told, but for who they are.
create function pg_temp.tells(first text) returns jsonb language sql as
$$ select (a->'person') - array['person_id', 'upgrade_token', 'first_name'] || jsonb_build_object('group', a->'group', 'planning', a->'planning', 'planning_open', a->'planning_open')
     from pg_temp.web('live', 'person', jsonb_build_object('upgrade_token', pg_temp.tx('t:' || first))) a $$;
-- What it is told of somebody who is on the list by a record that is not this sign-up's own.
create function pg_temp.other(days int[], answers boolean default false) returns jsonb language sql as
$$ select jsonb_build_object('days', (select jsonb_agg(pg_temp.d(13 + x)) from unnest(days) x), 'vip', 'none', 'can_upgrade', false, 'reason', 'other_record', 'entry', 'free', 'can_pay_entry', false,
     'entry_price_cents', null, 'vip_price_cents', 9400, 'group', '[]'::jsonb, 'planning', null, 'planning_open', answers) $$;
-- VIP, then the entry fee, asked for them on the website: both answers but the person's id. Nothing of it may be kept.
create function pg_temp.asked(first text) returns text language plpgsql as
$$declare v jsonb; e jsonb; me jsonb := jsonb_build_array((pg_temp.person_of(first)).id); begin
  v := pg_temp.checkout('v-' || first, array[first], '{}'); e := pg_temp.checkout('e-' || first, '{}', array[first]);
  return case when v->'person_ids' = me and (e->'person_ids' = me or e->>'reason' = 'entry_off_sale') and v - array['person_ids', 'reason'] = '{"ok": true, "test": false, "status": "refused"}'
                   and (pg_temp.o('v-' || first)).id is null and (pg_temp.o('e-' || first)).id is null then concat_ws(' ', v->>'reason', e->>'reason') else v::text || e::text end;
end$$;
create function pg_temp.off(key text, first text, yes boolean default true) returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.event_set_guest_cancelled(%L, %L, %L)', (pg_temp.person_of(first)).free_guest_id, yes, case when yes then 'TL565 taken off' end)) $$;
-- The one answer to a repeated registration (555): nothing of the person.
create function pg_temp.again(v jsonb) returns boolean language sql as
$$ select v - 'registration_id' = '{"ok": true, "test": false, "status": "registered", "people": [{"position": 1, "person_id": null, "upgrade_token": null, "days": null, "already_registered": true, "vip": null, "entry": null}]}' $$;
-- Held for staff: open or not, and the days asked (1, 2, 3).
create function pg_temp.held(first text) returns text language sql as
$$ select case when p.signed_up_again_at is null then 'never' when p.signed_up_again_resolved_at is null then 'open' else 'done' end
       || coalesce(' ' || (select string_agg((x - pg_temp.d(13))::text, ',' order by x) from unnest(p.signed_up_again_days) x), '') from pg_temp.person_of(first) p $$;
create function pg_temp.to_match(nm text) returns text language sql as
$$ select string_agg(x->>'reason', ' + ') from jsonb_array_elements(pg_temp.extras()->'holds') x where x->>'full_name' = nm or x->>'name' = nm $$;
create function pg_temp.signups(nm text) returns bigint language sql as $$ select count(*) from public.event_registration_people where event_id = pg_temp.fx('ev') and full_name = nm $$;
create function pg_temp.audits(act text, first text) returns bigint language sql as
$$ select count(*) from public.audit_logs where action = act and record_id in ((pg_temp.person_of(first)).id, (pg_temp.person_of(first)).free_guest_id) $$;
create function pg_temp.customer(key text, nm text, ph int) returns uuid language plpgsql as
$$declare x uuid; begin insert into public.customers(full_name, phone) values (nm, pg_temp.ph(ph)) returning id into x; return pg_temp.putx(key, x); end$$;
-- Staff find out later that this sign-up is that customer (one record of theirs is on another phone).
create function pg_temp.matched(first text, cust text) returns void language plpgsql as
$$begin
  update public.event_registration_people set customer_id = pg_temp.fx(cust) where id = (pg_temp.person_of(first)).id;
  update public.event_guests set customer_id = pg_temp.fx(cust) where id = (pg_temp.person_of(first)).free_guest_id;
end$$;
-- "Already registered? Get your VIP link", by their phone and the email they signed up with: what came of it.
insert into public.event_vip_link_salt(salt) select 'tl565-made-up-salt-for-a-throwaway-copy' where not exists (select 1 from public.event_vip_link_salt);
create function pg_temp.link(first text, ph int) returns text language plpgsql as
$$declare v jsonb; r uuid := gen_random_uuid(); begin
  v := pg_temp.call('service', format('select public.event_web_vip_link_request(%L, %L, %L::jsonb)', pg_temp.tx('hash:live'), r, jsonb_build_object('type', 'vip_link_request', 'event', pg_temp.tx('code'),
         'request', jsonb_build_object('phone', pg_temp.ph(ph), 'email', (pg_temp.person_of(first)).email))));
  return (v - 'expires_at')::text || ' ' || coalesce((select q.outcome || ' ' || cardinality(q.person_ids) from public.event_vip_link_requests q where q.request_id = r), 'none');
end$$;
create function pg_temp.foc(tag text, people jsonb, cust uuid default null) returns boolean language sql as
$$ select jsonb_typeof(pg_temp.sell('staff', tag, 'std', people, cust, '{"foc_quantity": 1, "foc_reason": "TL565 guest of the house"}')) = 'string' $$;
-- A quarter of an hour later: a website may ask 120 times in ten minutes.
create function pg_temp.later() returns void language sql as $$ update public.event_web_requests set received_at = received_at - interval '15 minutes' where received_at > now() - interval '15 minutes' $$;

-- Someone's rows of the team's sheet, in no order (564's row_of puts them by the second they signed up).
create function pg_temp.sheet(v jsonb, nm text) returns text language sql as $$ select string_agg(y, ' + ' order by y) from unnest(string_to_array(pg_temp.row_of(v, nm), ' + ')) y $$;

-- A guest staff added themselves, while the event had no paid entry.
insert into public.customers(full_name, phone, email) select 'Hope Vlimit', pg_temp.ph(218), 'tl565-hope-' || lower(pg_temp.tx('sfx')) || '@example.com';
select pg_temp.putx('hope', (select id from public.customers where full_name = 'Hope Vlimit' and phone = pg_temp.ph(218)));
select pg_temp.check(pg_temp.ok(pg_temp.call('staff', format('select public.event_save_guest(%L::jsonb)', jsonb_build_object('event_id', pg_temp.fx('ev'), 'name', 'Hope Vlimit', 'phone', pg_temp.ph(218), 'customer_id', pg_temp.fx('hope'), 'days', jsonb_build_array(pg_temp.d(14))))))
    and pg_temp.listed('Hope Vlimit') = 1, '0 a guest added by staff');
-- Paid entry, taken at the counter; the website takes no fee yet. These sign up free.
select pg_temp.check(pg_temp.ok(pg_temp.setting('manager', true, 10)), '0 the event has paid entry, its website is free');
insert into fx select case name when 'Standard' then 'std' else 'up' end, id from public.event_ticket_options where event_id = pg_temp.fx('ev') and name in ('Standard', 'VIP upgrade');
select pg_temp.check(bool_and(pg_temp.reg('live', array[f], ph, 0) @> '{"status": "registered", "people": [{"entry": "free"}]}'), '0 free sign-ups for day 1')
  from (values ('Jan', 100), ('Joy', 101), ('Jed', 102), ('Kim', 103), ('Kit', 104), ('Kay', 105), ('Pam', 110), ('Pip', 111), ('Peg', 112), ('Prue', 113), ('Ray', 114), ('Rob', 115), ('Sue', 116), ('Una', 117), ('Mae', 118), ('Max', 119)) t(f, ph);

-- ═════ A On the list by another record, while the website takes the fee ═════
select pg_temp.check(pg_temp.ok(pg_temp.setting('manager', true, 10, true)), 'A0 the website takes the fee');
select pg_temp.check(bool_and(pg_temp.reg('live', array[f], ph) @> '{"status": "registered", "people": [{"entry": "unpaid"}]}' and pg_temp.page(f) = 'unpaid none entry:1000 vip:9400' and pg_temp.page_days(f) = '1'), 'A0 signed up for day 1, not paid')
  from (values ('Ada', 10), ('Bea', 11), ('Cora', 12), ('Dot', 13), ('Eve', 14), ('Fern', 15), ('Nia', 17)) t(f, ph);
select pg_temp.check(pg_temp.sold('c_ada', 'std', jsonb_build_array(pg_temp.person('Ada Vlimit', 10, days => '{2}'))) and pg_temp.sold('c_bea', 'vip', jsonb_build_array(pg_temp.person('Bea Vlimit', 11)))
    and pg_temp.foc('c_cora', jsonb_build_array(pg_temp.person('Cora Vlimit', 12, days => '{3}'))), 'A1 then, at the counter: a Standard ticket for day 2, a VIP one, and a free (FOC) one for day 3');
select pg_temp.check(pg_temp.sold('c_dot', 'vip', jsonb_build_array(pg_temp.person('Dot Vlimit', 13))) and pg_temp.ok(pg_temp.cancel('manager', 'c_dot')) and pg_temp.ok(pg_temp.reopen('manager', 'c_dot')), 'A1 a VIP ticket, cancelled and opened again');
select pg_temp.check(pg_temp.money('c_dot') like 'unpaid/%' and pg_temp.listed('Dot Vlimit') = 1, 'A1 it is not paid, and holds the place: ' || pg_temp.money('c_dot'));
select pg_temp.check(pg_temp.put('t:' || f || '1', pg_temp.tx('t:' || f)) is not null and pg_temp.reg('live', array[f], ph, 1000, d, id => f || '-2') @> '{"people": [{"already_registered": false, "entry": "unpaid"}]}', 'A1 ' || f || ' signs up a second time')
  from (values ('Eve', 14, '{2,3}'::int[]), ('Fern', 15, '{2}')) t(f, ph, d);
select pg_temp.check(pg_temp.checkout('eve', '{}', array['Eve']) @> '{"status": "ok"}' and pg_temp.paid('eve', '{}', array['Eve'], 1000) @> '{"status": "invoiced"}' and pg_temp.checkout('fern', array['Fern'], '{}') @> '{"status": "ok"}' and pg_temp.paid('fern', array['Fern'], '{}', 9400) @> '{"status": "invoiced"}',
  'A1 and pays by that one: the entry fee, and VIP');
-- Free by another sign-up: signed up again while the website was free for a moment.
select pg_temp.check(pg_temp.reg('live', array['Gia'], 16) @> '{"status": "registered"}' and pg_temp.put('t:Gia1', pg_temp.tx('t:Gia')) is not null and pg_temp.ok(pg_temp.setting('manager', true, 10, false)) and pg_temp.reg('live', array['Gia'], 16, 0, '{2}', id => 'gia-2') @> '{"people": [{"entry": "free"}]}'
    and pg_temp.ok(pg_temp.setting('manager', true, 10, true)) and pg_temp.listed('Gia Vlimit') = 1, 'A1 and somebody free by a later sign-up');
select pg_temp.check(pg_temp.tells(f) = pg_temp.other('{1}'), 'A2 the link of the sign-up for day 1 says day 1, registered, nothing to buy: ' || w || coalesce(nullif(pg_temp.tells(f)::text, pg_temp.other('{1}')::text), ''))
  from (values ('Ada', 'a Standard ticket'), ('Bea', 'VIP'), ('Cora', 'FOC'), ('Dot', 'VIP, invoice open'), ('Eve1', 'their own paid sign-up'), ('Fern1', 'their own VIP sign-up'), ('Gia1', 'their own free sign-up')) t(f, w);
select pg_temp.check(pg_temp.asked(f) = 'nothing_to_pay nothing_to_pay', 'A3 VIP and the fee are refused with one code: ' || f || ' ' || pg_temp.asked(f)) from unnest(array['Ada', 'Bea', 'Cora', 'Dot', 'Eve1', 'Fern1', 'Gia1']) f;
select pg_temp.check(pg_temp.tells('Eve') @> jsonb_build_object('entry', 'paid', 'reason', null, 'vip_price_cents', 8400, 'days', jsonb_build_array(pg_temp.d(15), pg_temp.d(16)), 'planning_open', true)
    and pg_temp.tells('Fern') @> '{"entry": "paid", "vip": "paid", "reason": "already_vip"}' and jsonb_array_length(pg_temp.tells('Fern')->'days') = 3 and pg_temp.page('Gia') = 'free none vip:9400' and pg_temp.page_days('Gia') = '2', 'A4 the sign-up they paid by, or are free by, says what it did');
-- Signed up a third time, for one more day: it is added to the sign-up they are on the list by.
select pg_temp.check(pg_temp.again(pg_temp.reg('live', array['Eve'], 14, 1000, '{1}', id => 'eve-3')) and pg_temp.again(pg_temp.reg('live', array['Gia'], 16, 1000, '{3}', id => 'gia-3')) and pg_temp.page_days('Eve') = '1,2,3' and pg_temp.page_days('Gia') = '2,3' and pg_temp.page('Eve') = 'paid none vip:8400',
  'A4 one more day asked for is added to that one: ' || pg_temp.page_days('Eve') || ' and ' || pg_temp.page_days('Gia'));
select pg_temp.check(pg_temp.tells('Eve1') = pg_temp.other('{1}') and pg_temp.tells('Gia1') = pg_temp.other('{1}'), 'A4 and nothing of it is said by the first link');
select pg_temp.check(count(distinct split_part(pg_temp.link(f, ph), '} ', 1)) = 1 and bool_and(pg_temp.link(f, ph) like '%} not_available 0'), 'A4 no link is emailed to who has a ticket from the counter, whichever; the answer is the same for all: ' || string_agg(pg_temp.link(f, ph), ' | '))
  from (values ('Ada', 10), ('Bea', 11), ('Cora', 12), ('Dot', 13)) t(f, ph);
-- Others on one form see no more of them.
select pg_temp.check(pg_temp.reg('live', array['Hana', 'Hal', 'Hux'], 20) @> '{"status": "registered"}' and pg_temp.sold('c_hal', 'vip', jsonb_build_array(pg_temp.person('Hal Vlimit', 21))) and pg_temp.sold('c_hux', 'std', jsonb_build_array(pg_temp.person('Hux Vlimit', 22, days => '{3}'))), 'A5 three on one form; two get tickets at the counter');
select pg_temp.check((select count(*) = 2 and count(distinct x - 'position' - 'first_name') = 1 and bool_and(x @> jsonb_build_object('days', jsonb_build_array(pg_temp.d(14)), 'vip', 'none', 'can_upgrade', false, 'entry', 'free', 'can_pay_entry', false, 'entry_price_cents', null))
    from jsonb_array_elements(pg_temp.tells('Hana')->'group') x), 'A5 on the third one''s link the two read alike, whichever ticket each has');
select pg_temp.check((pg_temp.checkout('hana', array['Hana'], array['Hal', 'Hux'])) @> jsonb_build_object('status', 'refused', 'reason', 'nothing_to_pay', 'person_ids', jsonb_build_array((pg_temp.person_of('Hal')).id, (pg_temp.person_of('Hux')).id)) and pg_temp.checkout('hana', '{}', array['Hana']) @> '{"status": "ok", "total_cents": 1000}',
  'A5 nothing is sold for them; the third one pays for herself');
-- Money that comes all the same waits for staff; the answer to the website says of each the same.
select pg_temp.check(count(distinct (v#>'{people,0}') - 'person_id' - 'first_name') = 1 and bool_and(v @> '{"status": "needs_review", "people": [{"entry": "free", "vip": "none", "ticket": "standard", "price_cents": 1000, "invoice_no": null}]}'), 'A6 an entry fee paid for them waits to be refunded, and the answer is the same for all three')
  from unnest(array['Ada', 'Bea', 'Cora']) f cross join lateral (select pg_temp.paid('m-' || f, '{}', array[f], 1000) as v) p;
select pg_temp.check((select string_agg(split_part((pg_temp.o('m-' || f)).review_reason, ' on this order ', 2), ' | ' order by f) from unnest(array['Ada', 'Bea', 'Cora']) f) = 'is on the guest list already (Standard ticket): refund the entry fee paid for them | is on the guest list already (VIP): refund the entry fee paid for them | is on the guest list already (Standard ticket): refund the entry fee paid for them',
  'A6 staff are told which');
select pg_temp.check(pg_temp.tells(f) = pg_temp.other('{1}'), 'A6 and the link says what it said: ' || f) from unnest(array['Ada', 'Bea', 'Cora']) f;
-- What staff and the team's sheet see is as it was.
select pg_temp.put('sync', pg_temp.sync()::text);
select pg_temp.check(pg_temp.sheet(pg_temp.tx('sync')::jsonb, nm) = want, 'A7 in the team''s sheet: ' || nm || ' ' || coalesce(pg_temp.sheet(pg_temp.tx('sync')::jsonb, nm), '-'))
  from (values ('Cora Vlimit', 'counter/registered/free/none/1/E + website/cancelled/cancelled/none/1/HitPay'), ('Dot Vlimit', 'counter/registered/pending/pending/3/V + website/cancelled/cancelled/none/1'),
               ('Gia Vlimit', 'website/cancelled/cancelled/none/1 + website/registered/free/none/2')) t(nm, want);
select pg_temp.check(pg_temp.unpaid(n || ' Vlimit') is null, 'A7 they are not on the list of who has not paid: ' || n) from unnest(array['Ada', 'Bea', 'Cora', 'Dot', 'Eve', 'Fern', 'Gia']) n;
select pg_temp.check(pg_temp.page('Nia') = 'unpaid none entry:1000 vip:9400' and pg_temp.checkout('nia', '{}', array['Nia']) @> '{"status": "ok"}' and pg_temp.page('Nia') = 'pending none payment_waiting' and pg_temp.paid('nia', '{}', array['Nia'], 1000) @> '{"status": "invoiced"}' and pg_temp.page('Nia') = 'paid none vip:8400', 'A8 who is on the list by nothing else pays as before');
-- The ticket cancelled again: this sign-up is on its own again.
select pg_temp.check(pg_temp.ok(pg_temp.closed_refunded('manager', 'm-Ada')) and pg_temp.ok(pg_temp.cancel('manager', 'c_ada')) and pg_temp.page('Ada') = 'unpaid none entry:1000 vip:9400' and pg_temp.page_days('Ada') = '1', 'A9 the ticket refunded, the link takes the entry fee again');

-- ═════ B Registered free here, and a ticket at the counter ═════
select pg_temp.later();
select pg_temp.check(pg_temp.sold('c_jan', 'vip', jsonb_build_array(pg_temp.person('Jan Vlimit', 100))), 'B1 VIP is sold beside a free place');
select pg_temp.customer('joy', 'Joya Vlimit', 201), pg_temp.customer('jed', 'Jedd Vlimit', 202);
select pg_temp.check(pg_temp.sold('c_joy', 'std', jsonb_build_array(pg_temp.person('Joya Vlimit', 201, pg_temp.fx('joy'), days => '{2}')), pg_temp.fx('joy')) and pg_temp.foc('c_jed', jsonb_build_array(pg_temp.person('Jedd Vlimit', 202, pg_temp.fx('jed'), days => '{3}')), pg_temp.fx('jed')), 'B1 a Standard and a free (FOC) ticket on another phone');
select pg_temp.matched('Joy', 'joy'), pg_temp.matched('Jed', 'jed');
select pg_temp.check(pg_temp.tells(f) = pg_temp.other('{1}', true) and pg_temp.asked(f) = 'nothing_to_pay nothing_to_pay', 'B2 while the website takes the fee: one answer (their own answers for the day stay open): ' || f || ' ' || pg_temp.asked(f)) from unnest(array['Jan', 'Joy', 'Jed']) f;
select pg_temp.check(pg_temp.ok(pg_temp.setting('manager', true, 10, false)), 'B3 the website free again');
select pg_temp.check(pg_temp.tells(f) = pg_temp.other('{1}', true) and pg_temp.asked(f) = 'nothing_to_pay entry_off_sale', 'B3 the same answer: ' || f || ' ' || pg_temp.asked(f)) from unnest(array['Jan', 'Joy', 'Jed']) f;
select pg_temp.check(pg_temp.tells('Bea') = pg_temp.other('{1}') and pg_temp.tells('Cora') = pg_temp.other('{1}') and pg_temp.tells('Eve1') = pg_temp.other('{1}') and pg_temp.asked('Dot') = 'nothing_to_pay entry_off_sale' and pg_temp.asked('Eve1') = 'nothing_to_pay entry_off_sale' and pg_temp.asked('Fern1') = 'nothing_to_pay entry_off_sale', 'B4 and for those who signed up while there was a fee');
select pg_temp.check(pg_temp.page('Mae') = 'free none vip:9400' and pg_temp.checkout('mae', array['Mae'], '{}') @> '{"status": "ok", "total_cents": 9400}' and pg_temp.paid('mae', array['Mae'], '{}', 9400) @> '{"status": "invoiced"}' and pg_temp.page('Mae') = 'free paid already_vip' is not true, 'B5 free, and nothing else: VIP as before');
select pg_temp.check(pg_temp.page('Mae') = 'paid paid already_vip' and pg_temp.page_days('Mae') = '1,2,3', 'B5 their own VIP is said: ' || pg_temp.page('Mae'));

-- ═════ C Taken off, or closed, here; and on the list by a ticket ═════
select pg_temp.later();
select pg_temp.check(pg_temp.ok(pg_temp.off('staff', f)), 'C1 the free place cancelled: ' || f) from unnest(array['Kim', 'Kit', 'Kay']) f;
select pg_temp.check(pg_temp.sold('c_kim', 'std', jsonb_build_array(pg_temp.person('Kim Vlimit', 103, days => '{2}'))) and pg_temp.sold('c_kit', 'vip', jsonb_build_array(pg_temp.person('Kit Vlimit', 104))), 'C1 one buys Standard at the counter, one VIP; the third buys nothing');
select pg_temp.check(pg_temp.tells(f) = pg_temp.other('{1}') and pg_temp.asked(f) = 'person_cancelled entry_off_sale', 'C2 the website free: one answer for both tickets: ' || f || ' ' || pg_temp.asked(f)) from unnest(array['Kim', 'Kit']) f;
select pg_temp.check(pg_temp.page('Kay') = 'cancelled none cancelled' and pg_temp.page_days('Kay') = '1', 'C2 without a ticket: not registered any more');
select pg_temp.check(pg_temp.ok(pg_temp.setting('manager', true, 10, true)), 'C3 the website takes the fee');
select pg_temp.check(pg_temp.tells(f) = pg_temp.other('{1}') and pg_temp.asked(f) = 'person_cancelled person_cancelled', 'C3 the same: ' || f || ' ' || pg_temp.asked(f)) from unnest(array['Kim', 'Kit']) f;
select pg_temp.check(pg_temp.page('Kay') = 'cancelled none cancelled', 'C3 and without a ticket');
select pg_temp.check(bool_and(pg_temp.reg('live', array[f], ph) @> '{"status": "registered"}') , 'C4 three more sign up') from (values ('Lea', 30), ('Leo', 31), ('Lou', 32)) t(f, ph);
select pg_temp.check(pg_temp.ok(pg_temp.close('manager', 'Lea')) and pg_temp.ok(pg_temp.close('manager', 'Leo')) and pg_temp.ok(pg_temp.close('manager', 'Lou')) and pg_temp.sold('c_lea', 'vip', jsonb_build_array(pg_temp.person('Lea Vlimit', 30))) and pg_temp.sold('c_leo', 'std', jsonb_build_array(pg_temp.person('Leo Vlimit', 31, days => '{3}'))),
  'C4 a Manager closes all three; two buy tickets at the counter');
select pg_temp.check(count(distinct pg_temp.tells(f)) = 1 and bool_and(pg_temp.page(f) = 'cancelled none cancelled' and pg_temp.page_days(f) = '1' and pg_temp.asked(f) = 'person_cancelled person_cancelled'), 'C4 a closed sign-up''s link says the same, and takes no payment, with and without a ticket') from unnest(array['Lea', 'Leo', 'Lou']) f;

-- ═════ D By their own sign-up: as it was ═════
select pg_temp.later();
select pg_temp.check(pg_temp.reg('live', array['Mia', 'Moe'], 40, days => '{1,3}') @> '{"status": "registered"}' and pg_temp.checkout('mia', array['Moe'], array['Mia']) @> '{"status": "ok", "total_cents": 10400}' and pg_temp.paid('mia', array['Moe'], array['Mia'], 10400) @> '{"status": "invoiced"}', 'D1 a Standard and a VIP ticket bought on one form');
select pg_temp.check(pg_temp.page('Mia') = 'paid none vip:8400' and pg_temp.page_days('Mia') = '1,3' and pg_temp.page('Moe') = 'paid paid already_vip' and pg_temp.page_days('Moe') = '1,2,3'
    and (select x->>'entry' || (x->>'vip') || jsonb_array_length(x->'days') from jsonb_array_elements(pg_temp.tells('Mia')->'group') x) = 'paidpaid3', 'D1 each link says its own ticket, and the others'' on that form');
select pg_temp.check((select v @> '{"reason": "nothing_to_pay"}' from pg_temp.checkout('mia2', '{}', array['Mia']) v) and (select v @> '{"reason": "already_vip"}' from pg_temp.checkout('moe2', array['Moe'], '{}') v), 'D2 refused for what they have, in the words of before');
select pg_temp.check(pg_temp.ok(pg_temp.sell('staff', 'up_mia', 'up', jsonb_build_array(pg_temp.person('Mia Vlimit', 40, up => (pg_temp.person_of('Mia')).free_guest_id)))) and pg_temp.ok(pg_temp.pay('staff', 'up_mia')) and pg_temp.page('Mia') = 'paid paid already_vip' and pg_temp.page_days('Mia') = '1,2,3', 'D3 upgraded by staff, it is their own VIP: the link says so');
select pg_temp.check(pg_temp.page('Max') = 'free none vip:9400' and pg_temp.checkout('max', array['Max'], '{}') @> '{"status": "ok", "total_cents": 9400}', 'D4 registered free before the fee: VIP at its full price, as before');

-- The website's part off, with pages still open from before: what they do not offer, the checkout does not sell either.
select pg_temp.check(pg_temp.ok(pg_temp.setting('manager', true, 10, false)) and pg_temp.page('Mia') = 'paid paid already_vip' and pg_temp.checkout('mia3', array['Mia'], '{}') @> '{"status": "refused", "reason": "already_vip"}' and pg_temp.checkout('moe3', array['Moe'], '{}') @> '{"status": "refused", "reason": "already_vip"}'
    and pg_temp.checkout('max2', array['Max'], '{}')->>'reason' = 'payment_waiting', 'D5 the website free again: no VIP is sold twice, by an upgrade from staff or by the website');
select pg_temp.check(pg_temp.ok(pg_temp.setting('manager', true, 10, true)), 'D5 and it takes the fee again');

-- ═════ E Taken off by staff, and signing up again while the website takes the fee ═════
select pg_temp.later();
select pg_temp.put('people', (select count(*)::text from public.event_registration_people)), pg_temp.put('cust', (select count(*)::text from public.customers));
select pg_temp.check(pg_temp.ok(pg_temp.off('staff', 'Pam')) and pg_temp.again(pg_temp.reg('live', array['Pam'], 110, 1000, '{2}', id => 'pam-2')), 'E1 taken off, she signs up again: "already registered", and no word of money');
select pg_temp.check((select count(*)::text from public.event_registration_people) = pg_temp.tx('people') and (select count(*)::text from public.customers) = pg_temp.tx('cust') and pg_temp.held('Pam') = 'open 2' and pg_temp.listed('Pam Vlimit') = 0 and pg_temp.unpaid('Pam Vlimit') is null and pg_temp.to_match('Pam Vlimit') = 'signed_up_again' and pg_temp.audits('event_guest_register_again_refused', 'Pam') = 1,
  'E1 held for staff under To match with the day she asks for; nothing new is made: ' || pg_temp.held('Pam') || ' ' || coalesce(pg_temp.to_match('Pam Vlimit'), '-'));
select pg_temp.check(pg_temp.page('Pam') = 'cancelled none cancelled' and pg_temp.asked('Pam') = 'person_cancelled person_cancelled', 'E2 her link takes no payment meanwhile: ' || pg_temp.page('Pam'));
select pg_temp.check(pg_temp.link('Pam', 110) like '%} not_available 0', 'E2 nor is a link emailed to her: ' || pg_temp.link('Pam', 110));
select pg_temp.check(pg_temp.again(pg_temp.reg('live', array['Pam'], 110, 1000, '{3}', id => 'pam-3')) and pg_temp.held('Pam') = 'open 2,3' and pg_temp.audits('event_guest_register_again_refused', 'Pam') = 2 and pg_temp.to_match('Pam Vlimit') = 'signed_up_again', 'E2 once more for another day: the same hold, with both days');
select pg_temp.check(pg_temp.ok(pg_temp.off('staff', 'Pam', false)) and pg_temp.held('Pam') = 'done 2,3' and pg_temp.listed('Pam Vlimit') = 1 and pg_temp.page('Pam') = 'free none vip:9400' and pg_temp.page_days('Pam') = '1,2,3' and pg_temp.to_match('Pam Vlimit') is null, 'E3 put back by staff: free, as she was, with the days asked');
select pg_temp.check(pg_temp.ok(pg_temp.off('staff', 'Pip')) and pg_temp.again(pg_temp.reg('live', array['Pip'], 111, 1000, '{2}', id => 'pip-2')) and pg_temp.ok(pg_temp.close('manager', 'Pip')) and pg_temp.held('Pip') = 'done 2' and pg_temp.listed('Pip Vlimit') = 0
    and pg_temp.again(pg_temp.reg('live', array['Pip'], 111, 1000, '{3}', id => 'pip-3')) and pg_temp.held('Pip') = 'open 3' and pg_temp.signups('Pip Vlimit') = 1, 'E4 a Manager closes the hold: he stays off, and waits again when he signs up again');
select pg_temp.check(pg_temp.ok(pg_temp.off('staff', 'Peg')) and pg_temp.again(pg_temp.reg('live', array['Peg'], 112, 1000, '{2}', id => 'peg-2', mail => 'tl565-somebody-else@example.com')) and pg_temp.held('Peg') = 'never' and pg_temp.signups('Peg Vlimit') = 1, 'E5 with another email: the same answer, and no hold, as before');
select pg_temp.check(pg_temp.ok(pg_temp.off('staff', 'Prue')) and pg_temp.reg('live', array['Una-Lou'], 113, 1000, '{2}', id => 'prue-2', mail => 'tl565-prue-' || lower(pg_temp.tx('sfx')) || '@example.com') @> '{"people": [{"already_registered": false, "entry": "unpaid"}]}'
    and (pg_temp.person_of('Una-Lou')).match = 'held' and (pg_temp.person_of('Una-Lou')).hold_reason = 'phone_and_email_in_use' and (pg_temp.person_of('Una-Lou')).candidate_customer_ids = array[(pg_temp.person_of('Prue')).customer_id], 'E6 another name with her phone and email: held for staff to match, not linked to her');
select pg_temp.check(pg_temp.ok(pg_temp.call('staff', format('select public.event_set_guest_cancelled(%L, true, %L)', (select id from public.event_guests where name = 'Hope Vlimit'), 'TL565 taken off'))) and pg_temp.reg('live', array['Joan-Lou'], 218, 1000, '{2}', id => 'hope-2', mail => 'tl565-hope-' || lower(pg_temp.tx('sfx')) || '@example.com') @> '{"people": [{"already_registered": false, "entry": "unpaid"}]}'
    and (pg_temp.person_of('Joan-Lou')).match = 'held' and (pg_temp.person_of('Joan-Lou')).hold_reason = 'phone_and_email_in_use' and (pg_temp.person_of('Joan-Lou')).candidate_customer_ids = array[pg_temp.fx('hope')], 'E6 the same with the phone and email of a guest staff had added themselves, and taken off');
select pg_temp.check(pg_temp.ok(pg_temp.off('staff', 'Ray')) and pg_temp.sold('c_ray', 'std', jsonb_build_array(pg_temp.person('Ray Vlimit', 114, days => '{2}'))) and pg_temp.again(pg_temp.reg('live', array['Ray'], 114, 1000, '{3}', id => 'ray-2')) and pg_temp.held('Ray') = 'never' and pg_temp.listed('Ray Vlimit') = 1, 'E7 taken off, then sold a ticket: he is on the list, so nothing is held');
select pg_temp.check(count(*) = 1 and bool_and(new_data->'days' = jsonb_build_array(pg_temp.d(16))), 'E7 staff see the try, with the day') from public.audit_logs where action = 'event_web_sign_up_has_ticket' and record_id = pg_temp.guest('c_ray', 'Ray Vlimit');
-- On the list by another sign-up of theirs (VIP online, on another phone), the first one taken off as a duplicate.
select pg_temp.check(pg_temp.reg('live', array['Robin'], 215) @> '{"status": "registered"}' and pg_temp.checkout('robin', array['Robin'], '{}') @> '{"status": "ok"}' and pg_temp.paid('robin', array['Robin'], '{}', 9400) @> '{"status": "invoiced"}', 'E8 VIP by a sign-up on another phone');
select pg_temp.customer('robin', 'Robin Vlimit', 216);
select pg_temp.matched('Rob', 'robin'); update public.event_registration_people set customer_id = pg_temp.fx('robin') where id = (pg_temp.person_of('Robin')).id; update public.event_guests set customer_id = pg_temp.fx('robin') where id = (pg_temp.person_of('Robin')).vip_guest_id;
select pg_temp.check(pg_temp.ok(pg_temp.off('staff', 'Rob')) and pg_temp.tells('Rob') = pg_temp.other('{1}') and pg_temp.again(pg_temp.reg('live', array['Rob'], 115, 1000, '{2}', id => 'rob-2')) and pg_temp.held('Rob') = 'never' and pg_temp.to_match('Rob Vlimit') is null and pg_temp.signups('Rob Vlimit') = 1,
  'E8 taken off as a duplicate, he signs up again: he is on the list by the other one, so nothing is held: ' || pg_temp.held('Rob'));
-- Taken off, and signed up and paid as somebody new while 564 let them: that sign-up is theirs now.
select pg_temp.check(pg_temp.reg('live', array['Val'], 217, 1000, '{1}') @> '{"status": "registered"}' and pg_temp.checkout('val', '{}', array['Val']) @> '{"status": "ok"}' and pg_temp.paid('val', '{}', array['Val'], 1000) @> '{"status": "invoiced"}', 'E8 paid by a later sign-up');
with r as (insert into public.event_registrations (event_id, registration_id, is_test, key_id, submitted_at, referral_state, people_count, people_md5) select event_id, 'REG-20261201-7A15650F', false, key_id, now() - interval '5 days', 'none', 1, people_md5 from public.event_registrations where id = (pg_temp.person_of('Val')).registration_ref returning id),
     g as (insert into public.event_guests (event_id, source, status, name, phone, customer_id, cancelled_reason, cancelled_at) select event_id, 'free', 'cancelled', name, phone, customer_id, 'TL565 taken off', now() - interval '4 days' from public.event_guests where id = (pg_temp.person_of('Val')).free_guest_id returning id)
insert into public.event_registration_people (registration_ref, event_id, position, is_test, first_name, last_name, full_name, phone, phone_norm, email, days, vip_requested, match, customer_id, free_guest_id, upgrade_token, created_at)
select r.id, p.event_id, 1, false, p.first_name, p.last_name, p.full_name, p.phone, p.phone_norm, p.email, array[pg_temp.d(14)], false, p.match, p.customer_id, g.id, pg_temp.put('t:Val0', 'vip_' || reverse(substr(p.upgrade_token, 5))), now() - interval '5 days' from pg_temp.person_of('Val') p, r, g;
select pg_temp.check(pg_temp.page('Val0') = 'free none other_record' and pg_temp.again(pg_temp.reg('live', array['Val'], 217, 1000, '{3}', id => 'val-3')) and pg_temp.held('Val0') = 'never' and pg_temp.page_days('Val') = '1,3' and pg_temp.page_days('Val0') = '1', 'E8 one more day is added to it, and nothing is held: ' || pg_temp.held('Val0') || ' ' || pg_temp.page_days('Val'));
-- Not taken off by staff: as anyone.
select pg_temp.later();
select pg_temp.check(pg_temp.reg('live', array['Quin', 'Quen', 'Tom'], 50) @> '{"status": "registered"}' and pg_temp.ok(pg_temp.close('manager', 'Quin')) and pg_temp.reg('live', array['Quin'], 50, 1000, '{2}', id => 'quin-2') @> '{"people": [{"already_registered": false, "entry": "unpaid"}]}'
    and pg_temp.checkout('quin', '{}', array['Quin']) @> '{"status": "ok"}' and pg_temp.paid('quin', '{}', array['Quin'], 1000) @> '{"status": "invoiced"}' and pg_temp.listed('Quin Vlimit') = 1, 'E9 whose registration a Manager closed signs up as anyone, and pays');
select pg_temp.check(pg_temp.checkout('quen', '{}', array['Quen']) @> '{"status": "ok"}' and pg_temp.paid('quen', '{}', array['Quen'], 1000) @> '{"status": "invoiced"}' and pg_temp.invoice_as('quen', 'Quen', 'i_quen') is not null and pg_temp.ok(pg_temp.cancel('manager', 'i_quen')) and pg_temp.listed('Quen Vlimit') = 0
    and pg_temp.page('Quen') = 'unpaid none entry:1000 vip:9400' and pg_temp.reg('live', array['Quen'], 51, 1000, '{2}', id => 'quen-2') @> '{"people": [{"already_registered": false, "entry": "unpaid"}]}', 'E9 whose entry fee was refunded can sign up and pay again');
select pg_temp.check(pg_temp.transfer('tom', '{}', array['Tom'], 1000) @> '{"status": "recorded"}' and pg_temp.again(pg_temp.reg('live', array['Tom'], 52, 1000, '{2}', id => 'tom-2')) and pg_temp.held('Tom') = 'never' and pg_temp.page_days('Tom') = '1,2' and pg_temp.page('Tom') = 'pending none payment_waiting', 'E9 whose transfer waits is told "already registered", and the day is added to it');
select pg_temp.check(pg_temp.ok(pg_temp.setting('manager', true, 10, false)) and pg_temp.ok(pg_temp.off('staff', 'Sue')) and pg_temp.again(pg_temp.reg('live', array['Sue'], 116, 0, '{2}', id => 'sue-2')) and pg_temp.held('Sue') = 'open 2' and pg_temp.ok(pg_temp.setting('manager', true, 10, true))
    and pg_temp.again(pg_temp.reg('live', array['Sue'], 116, 1000, '{3}', id => 'sue-3')) and pg_temp.held('Sue') = 'open 2,3', 'E10 the website free, then not: one hold through both');

-- ═════ F A checkout staff closed ═════
select pg_temp.later();
select pg_temp.check(pg_temp.reg('live', array['Uma', 'Ugo'], 60) @> '{"status": "registered"}' and pg_temp.checkout('uma', '{}', array['Uma']) @> '{"status": "ok"}' and pg_temp.ok(pg_temp.dismiss('manager', 'uma', 'replaced by mistake')) and (pg_temp.o('uma')).review_reason = 'Checkout closed: replaced by mistake', 'F1 a Manager closes an unpaid checkout, in words like the website''s own');
select pg_temp.put('uma', to_jsonb(pg_temp.o('uma'))::text);
select pg_temp.check((select v @> '{"status": "refused", "reason": "id_reused"}' from pg_temp.checkout('uma', '{}', array['Uma']) v) and to_jsonb(pg_temp.o('uma'))::text = pg_temp.tx('uma'), 'F1 asked again, it stays closed');
select pg_temp.check(pg_temp.checkout('uma2', '{}', array['Uma']) @> '{"status": "ok"}' and pg_temp.checkout('uma3', array['Uma'], '{}') @> '{"status": "ok"}' and (pg_temp.o('uma2')).status = 'dismissed' and (pg_temp.o('uma2')).review_reason = 'Checkout closed: replaced by ' || pg_temp.bid('VIP', 'uma3') and (pg_temp.o('uma2')).reason_before_dismiss = 'replaced',
  'F2 a new one is started, and replaced by a change of mind');
select pg_temp.check(pg_temp.checkout('uma2', '{}', array['Uma']) @> '{"status": "ok", "total_cents": 1000}' and (pg_temp.o('uma2')).status = 'pending' and (pg_temp.o('uma2')).reason_before_dismiss is null and (pg_temp.o('uma2')).status_before_dismiss is null and (pg_temp.o('uma3')).status = 'dismissed', 'F2 back to the first choice: that one is open again, the other closed');
select pg_temp.check(pg_temp.ok(pg_temp.dismiss('manager', 'uma2', 'replaced by ' || pg_temp.bid('VIP', 'uma3'))) and (select v @> '{"status": "refused", "reason": "id_reused"}' from pg_temp.checkout('uma2', '{}', array['Uma']) v) and (pg_temp.o('uma2')).status = 'dismissed', 'F3 closed by staff in exactly the website''s words, it stays closed');
select pg_temp.check(pg_temp.checkout('uma3', array['Uma'], '{}') @> '{"status": "ok", "total_cents": 9400}' and (pg_temp.o('uma3')).status = 'pending', 'F3 and the one the website closed can still be gone back to');
select pg_temp.check(pg_temp.checkout('ugo', '{}', array['Ugo']) @> '{"status": "ok"}' and pg_temp.ok(pg_temp.call('manager', format('select public.event_registration_close(%L, %L)', (pg_temp.person_of('Ugo')).id, 'replaced by the other form'))) and (pg_temp.o('ugo')).status = 'dismissed'
    and (select v->>'status' = 'refused' from pg_temp.checkout('ugo', '{}', array['Ugo']) v) and (pg_temp.o('ugo')).status = 'dismissed', 'F4 closed with the registration: not opened either');
select pg_temp.check(pg_temp.paid('ugo', '{}', array['Ugo'], 1000) @> '{"status": "needs_review"}' and pg_temp.listed('Ugo Vlimit') = 0, 'F4 money for it waits for staff');
select pg_temp.check(pg_temp.orders()::text !~ '"replaced"', 'F5 the mark is on no list');

-- ═════ G Who may, and what is left ═════
select pg_temp.check(not has_function_privilege('anon', f, 'execute') and not has_function_privilege('authenticated', f, 'execute') and has_function_privilege('service_role', f, 'execute'), 'G1 the server''s own: ' || f)
  from unnest(array['public.event_web_person_entry(uuid)', 'public.event_web_person_view(uuid)', 'public.event_vip_person_problems(uuid)', 'public.event_web_register(uuid,jsonb)', 'public.event_web_vip_checkout(uuid,jsonb)', 'public.event_web_replace_checkouts(uuid[],uuid[],text)']) f;
select pg_temp.check((select (select count(*) from public.affiliate_whatsapp_outbox) || '/' || (select count(*) from public.auth_email_deliveries) || '/' || (select count(*) from public.affiliate_email_codes) || '/' || (select count(*) from net.http_request_queue)) = pg_temp.tx('messages'), 'G2 nothing was sent to anyone');
select pg_temp.check((select string_agg(x.name, ', ' order by x.name) from (select g.name from public.event_guests g where g.event_id = pg_temp.fx('ev') and g.status = 'registered' group by g.name, g.phone having count(*) > 1) x) = 'Jan Vlimit', 'G3 on the list twice: only who was sold VIP beside a free place, as before');
select pg_temp.check(not exists (select 1 from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref join public.invoices i on i.id = op.invoice_id where o.status = 'invoiced' and not o.is_test and i.total_amount <> op.amount_cents / 100.0)
    and not exists (select 1 from public.event_vip_orders o where o.amount_total_cents <> (select sum(op.amount_cents) from public.event_vip_order_people op where op.order_ref = o.id)), 'G4 every website invoice is for what was paid for it');

\o
select case when count(*) = 0 then 'ALL PASSED' else 'FAILED: ' || string_agg(msg, ' ;; ' order by n) end as taken_off_and_own_link_565 from failed;
do $$ begin if exists (select 1 from failed) then raise exception '% check(s) failed', (select count(*) from failed); end if; end $$;
