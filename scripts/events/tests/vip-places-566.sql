-- 566: an event's VIP places go to who has paid. At the counter an unpaid website order holds none; on the website a transfer
-- nobody confirms holds them for 24 hours.
--   A the counter, and a website checkout nobody has paid: sold, paid too late, money received
--   B every way a ticket changes at the counter: with the last place held by an unpaid order, and by a payment received
--   C a change that adds nobody, while more payments came than there are places
--   D the counter, and a transfer: reported, confirmed too late, confirmed in time
--   E a transfer's time: from when it was sent, over, sent again
--   F confirmed after its time: who is ahead of it, what it holds from then on
--   G confirmed, and not invoiced for another reason; the amount; dismissed, restored, closed as refunded
--   H what never runs out, what holds nothing, an event without a limit, a message from before 566
--   I what staff see, and the limit itself
--   J who may call what; nothing sent; nothing left over
-- Each statement is its own transaction, as each press in the app is. The same moment twice is vip-places-race-566.sh.
-- It COMMITS what it makes (every person invented, ACMA's fictional +61 2 5550 phones): throwaway copy only, with 566 in.
--   psql -X -v throwaway=1 -f scripts/events/tests/vip-places-566.sql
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
$$ select pg_temp.call(key, format('select public.correct_invoice(%L, %L::jsonb, %L::jsonb, %L, %L)', pg_temp.fx(tag), items, '{}', 'VP566 correction', gen_random_uuid())) $$;
-- Cancel or refund as the app does it: staff ask, an Owner or Manager allows it, and any money is recorded as paid back.
create function pg_temp.cancel(key text, tag text, act text default 'cancel', lines jsonb default '[]') returns jsonb language plpgsql as
$$declare r jsonb; begin
  r := pg_temp.call('staff', format('select public.request_invoice_action_v2(%L, %L, %L::jsonb, %L, null, %L)', pg_temp.fx(tag), act, lines, 'VP566 cancel', gen_random_uuid()));
  if r ? 'err' then return r; end if;
  return pg_temp.call(key, format('select public.resolve_invoice_action_v2(%L, true, %L, %L, %L::jsonb, null, %L)', r->>'request_id', 'VP566 cancelled', r->'plan'->>'plan_hash', '[]',
    (select paid_amount > 0 from public.invoices where id = pg_temp.fx(tag))));
end$$;
create function pg_temp.plan_block(tag text, act text default 'cancel', lines jsonb default '[]') returns text language plpgsql as
$$declare v jsonb; begin
  perform set_config('request.jwt.claim.sub', pg_temp.fx('owner')::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  v := public.invoice_action_plan(pg_temp.fx(tag), act, lines);
  return (select string_agg((b->>'code') || ': ' || (b->>'message'), ' | ') from jsonb_array_elements(v->'blockers') b);
end$$;
create function pg_temp.reopen(key text, tag text) returns jsonb language sql as
$$ select pg_temp.call(key, format('select to_jsonb(public.reopen_invoice(%L, %L, %L))', pg_temp.fx(tag), 'VP566 reopen', gen_random_uuid())) $$;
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
      'phone', pg_temp.ph(ph + n::int - 1), 'email', coalesce(mail, 'vp566-' || lower(f) || '-' || lower(pg_temp.tx('sfx')) || '@example.com'), 'days', (select jsonb_agg(pg_temp.d(13 + x)) from unnest(days) x), 'vip', false) order by n)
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
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', 'vp566-payer@example.com', 'phone', null), 'livemode', key = 'live', 'checkout_opened_at', now() - ago) || pg_temp.buys(vips, entries))) $$;
create function pg_temp.uid(s text) returns text language sql as
$$ select substr(md5(s), 1, 8) || '-' || substr(md5(s), 9, 4) || '-4' || substr(md5(s), 14, 3) || '-a' || substr(md5(s), 18, 3) || '-' || substr(md5(s), 21, 12) $$;
create function pg_temp.paid(tag text, vips text[], entries text[], cents int, key text default 'live') returns jsonb language sql as
$$ select pg_temp.web(key, 'vip_paid', jsonb_build_object('payment', jsonb_build_object('order_id', pg_temp.bid('VIP', tag), 'provider', 'hitpay',
     'payment_request_id', pg_temp.uid('r' || tag || pg_temp.tx('sfx')), 'payment_id', pg_temp.uid('p' || tag || pg_temp.tx('sfx')), 'amount_cents', cents,
     'currency', 'SGD', 'livemode', key = 'live', 'paid_at', now(),
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', 'vp566-payer@example.com', 'phone', null)) || pg_temp.buys(vips, entries))) $$;
create function pg_temp.transfer(tag text, vips text[], entries text[], cents int, key text default 'live') returns jsonb language sql as
$$ select pg_temp.web(key, 'vip_transfer', jsonb_build_object('order', jsonb_build_object('order_id', pg_temp.bid('VIP', tag),
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', 'vp566-payer@example.com', 'phone', pg_temp.ph(8000 + length(tag))), 'method', 'paynow', 'reference', 'REF ' || tag,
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
create function pg_temp.close(key text, first text) returns jsonb language sql as $$ select pg_temp.call(key, format('select public.event_registration_close(%L, %L)', (pg_temp.person_of(first)).id, 'VP566 closed')) $$;
create function pg_temp.dismiss(key text, tag text, why text) returns jsonb language sql as $$ select pg_temp.call(key, format('select public.event_vip_order_dismiss(%L, %L, true)', (pg_temp.o(tag)).id, why)) $$;
create function pg_temp.closed_refunded(key text, tag text) returns jsonb language sql as $$ select pg_temp.call(key, format('select public.event_vip_order_close_refunded(%L, %L, true)', (pg_temp.o(tag)).id, 'VP566 refunded in HitPay')) $$;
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
  if to_regprocedure('public.event_vip_held(uuid,uuid)') is null then raise exception '566 is not in on this database'; end if;
  insert into tx values ('sfx', sfx), ('phbase', (floor(random() * 1500))::int::text);
  foreach k in array array['owner', 'manager', 'admin', 'staff', 'stock', 'elsewhere', 'left', 'customer'] loop
    u := gen_random_uuid();
    insert into auth.users(id, email) values (u, 'vp566-' || k || '-' || lower(sfx) || '@example.invalid');
    insert into fx values (k, u);
  end loop;
  insert into public.profiles(id, full_name, email, role, is_active)
  select f.v, 'VP566 ' || f.k, 'vp566-' || f.k || '-' || lower(sfx) || '@example.invalid',
         case f.k when 'stock' then 'inventory_manager' when 'elsewhere' then 'manager' when 'left' then 'owner' else f.k end::public.user_role, f.k <> 'left' from fx f where f.k <> 'customer';
  insert into public.app_settings(id) values (true) on conflict (id) do nothing;
  perform set_config('request.jwt.claim.sub', pg_temp.fx('owner')::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  insert into public.stores(name, code, country_code) values ('VP566 Hall ' || sfx, 'VP566H' || sfx, 'SG') returning id into st;
  insert into public.stores(name, code, country_code) values ('VP566 Shop ' || sfx, 'VP566S' || sfx, 'SG') returning id into st2;
  insert into fx values ('store', st), ('shop', st2);
  insert into public.user_store_assignments(user_id, store_id) select pg_temp.fx(q), st from unnest(array['manager', 'staff', 'stock', 'left']) q union all select pg_temp.fx('elsewhere'), st2;
  insert into public.payment_methods(name, is_active) values ('VP566 Cash ' || sfx, true) returning id into x; insert into fx values ('cash', x);
  foreach n in array array['HitPay (online)', 'PayNow', 'Bank Transfer'] loop
    x := null;
    select id into x from public.payment_methods where lower(btrim(name)) = lower(n) and deleted_at is null order by created_at limit 1;
    if x is null then insert into public.payment_methods(name, is_active) values (n, true) returning id into x; else update public.payment_methods set is_active = true where id = x; end if;
    pm := pm || x;
  end loop;
  insert into public.customer_source_options(label, is_active, requires_details, sort_order) values ('VP566 ' || sfx, true, true, 9999) returning id into src;
  insert into public.vouchers(name, code, voucher_kind, qty_type, selling_price, is_active) values ('VP566 3-in-1 ' || sfx, 'VP5663IN1' || sfx, 'normal', 'unlimited', 216, true) returning id into v1;
  insert into public.voucher_store_prices(voucher_id, store_id, selling_price, available_at_store) values (v1, st, 216, true);
  insert into fx values ('three', v1);
  -- The seminar with the limit (three days, VIP covers all; one free day too), another seminar, and one with no website.
  e := public.event_save(jsonb_build_object('name', 'VP566 Winter ' || sfx, 'daily_start', '10:00', 'daily_end', '19:00',
    'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(14)), jsonb_build_object('day', pg_temp.d(15)), jsonb_build_object('day', pg_temp.d(16))), 'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', '3 Days', 'days_count', 3, 'price', 94))));
  insert into fx values ('ev', e);
  insert into fx select 'vip', id from public.event_ticket_options where event_id = e;
  insert into public.products(name, sku, product_type) values ('VP566 Socks', 'VP566-S-' || sfx, 'own') returning id into x; insert into fx values ('socks', x);
  insert into public.store_inventory(store_id, product_id, current_qty) values (st, x, 5);
  perform public.event_web_settings_save(e, jsonb_build_object('code', 'VP566-' || sfx, 'mode', 'live', 'venue', null, 'store_id', st, 'acting_profile_id', pg_temp.fx('owner'),
    'vip_option_id', pg_temp.fx('vip'), 'vip_voucher_ids', jsonb_build_array(v1), 'gift_product_ids', jsonb_build_array(pg_temp.fx('socks')), 'hitpay_payment_method_id', pm[1],
    'paynow_payment_method_id', pm[2], 'bank_payment_method_id', pm[3], 'source_option_id', src, 'source_details', 'VP566 (website)', 'sync_url', null));
  insert into tx values ('code', 'VP566-' || sfx);
  foreach k in array array['live', 'test'] loop
    r := public.event_web_key_create(e, k, 'VP566 ' || k);
    insert into tx values ('hash:' || k, encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
  end loop;
  e := public.event_save(jsonb_build_object('name', 'VP566 Autumn ' || sfx, 'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(0)), jsonb_build_object('day', pg_temp.d(1))), 'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', '2 Day', 'days_count', 2, 'price', 94))));
  insert into fx values ('other', e); insert into fx select 'other_vip', id from public.event_ticket_options where event_id = e;
  insert into public.customers(full_name, phone) values ('Vlimit Buyer', pg_temp.ph(1)) returning id into x; insert into fx values ('buyer', x);
  insert into public.customers(full_name, phone) values ('Ana Vlimit', pg_temp.ph(2)) returning id into x; insert into fx values ('ana', x);
  insert into public.customers(full_name, phone) values ('Ana Vlimit', pg_temp.ph(3)) returning id into x; insert into fx values ('ana_other', x);
  -- 526's and 555's website flows ask for no more here; the message tables as they are now:
  insert into tx values ('messages', (select (select count(*) from public.affiliate_whatsapp_outbox) || '/' || (select count(*) from public.auth_email_deliveries) || '/' || (select count(*) from public.affiliate_email_codes)
                                            || '/' || (select count(*) from net.http_request_queue)));
end $$;

-- ═════ 566's own helpers ═════
-- On the guest list / and website payments received / and transfers reported / and open checkouts.
create function pg_temp.h(ev text default 'ev') returns text language sql as $$ select concat_ws('/', on_list, received, reported, people) from public.event_vip_held(pg_temp.fx(ev)) $$;
-- What is left of the limit: at the counter, on the page, for a website order (below nothing: over it).
create function pg_temp.free(ev text default 'ev') returns text language sql as
$$ select concat_ws(' ', l.people_limit - c.received, l.people_limit - c.reported, l.people_limit - c.people) from public.event_vip_limits l cross join lateral public.event_vip_held(l.event_id) c where l.event_id = pg_temp.fx(ev) $$;
-- The limit, set to the places taken now (with the money received) and n more.
-- (And, each time it is, the guest list is still within the limit there was.)
create function pg_temp.room(n int, ev text default 'ev') returns void language sql as
$$ insert into failed(msg) select format('the guest list passed the limit: %s of %s', c.on_list, l.people_limit) from public.event_vip_limits l cross join lateral public.event_vip_held(l.event_id) c where l.event_id = pg_temp.fx(ev) and c.on_list > l.people_limit;
   insert into public.event_vip_limits (event_id, people_limit) select pg_temp.fx(ev), c.received + n from public.event_vip_held(pg_temp.fx(ev)) c on conflict (event_id) do update set people_limit = excluded.people_limit $$;
-- The website orders still open or waiting are out of the way for what follows; and its limit of messages in ten minutes.
create function pg_temp.clear() returns void language sql as
$$ update public.event_vip_orders set status_before_dismiss = status, status = 'dismissed', review_reason = 'VP566 cleared' where event_id = pg_temp.fx('ev') and status in ('pending', 'recorded', 'needs_review');
   update public.event_web_requests set received_at = received_at - interval '15 minutes' where received_at > now() - interval '15 minutes' $$;
-- As if an order had come so much earlier.
create function pg_temp.older(tag text, ago interval) returns void language sql as
$$ update public.event_vip_orders set created_at = created_at - ago, paid_received_at = paid_received_at - ago, vip_held_until = vip_held_until - ago, money_confirmed_at = money_confirmed_at - ago,
          checkout_opened_at = checkout_opened_at - ago, expires_at = expires_at - ago, paid_at = paid_at - ago where order_id = pg_temp.bid('VIP', tag) $$;
-- How long a transfer holds its places from when it was sent, to the second.
create function pg_temp.holds(tag text) returns text language sql as $$ select make_interval(secs => round(extract(epoch from vip_held_until - created_at)))::text from pg_temp.o(tag) $$;
-- A transfer whose message carries a time of its own.
create function pg_temp.sent(tag text, vips text[], cents int, says timestamptz) returns jsonb language sql as
$$ select pg_temp.web('live', 'vip_transfer', jsonb_build_object('order', jsonb_build_object('order_id', pg_temp.bid('VIP', tag),
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', 'vp566-payer@example.com', 'phone', null), 'method', 'bank', 'reference', 'REF ' || tag,
     'paid_on', (says at time zone 'Asia/Singapore')::date, 'amount_cents', cents, 'submitted_at', says) || pg_temp.buys(vips, '{}'))) $$;
create function pg_temp.arrived(key text, tag text, cents int) returns jsonb language sql as $$ select pg_temp.call(key, format('select public.event_vip_order_invoice(%L, %L)', (pg_temp.o(tag)).id, cents)) $$;
create function pg_temp.restore(key text, tag text) returns jsonb language sql as $$ select pg_temp.call(key, format('select public.event_vip_order_dismiss(%L, null, false)', (pg_temp.o(tag)).id)) $$;
create function pg_temp.reopen_refunded(key text, tag text) returns jsonb language sql as $$ select pg_temp.call(key, format('select public.event_vip_order_close_refunded(%L, null, false)', (pg_temp.o(tag)).id)) $$;
-- An order as Website orders lists it.
create function pg_temp.ord(tag text) returns jsonb language sql as $$ select x from jsonb_array_elements(pg_temp.orders()) x where x->>'order_id' = pg_temp.bid('VIP', tag) $$;
create function pg_temp.waits(tag text, why text) returns boolean language sql as
$$ select o.status = 'needs_review' and o.review_reason ~ why and pg_temp.invoices_of(tag) = 0 from pg_temp.o(tag) o $$;
create function pg_temp.full_text(taken int, more text default '') returns text language sql as
$$ select format('VIP is full: "%s" takes %s VIP people in all, and this would make %s%s. Cancel a VIP first, or an Owner or Manager can raise the limit on the event''s page.', e.name, pg_temp.limit_is('ev'), taken, more)
     from public.events e where e.id = pg_temp.fx('ev') $$;
-- One name, one phone, sold and paid at the counter; or only asked for: what is said.
create function pg_temp.vip(tag text, first text, ph int) returns boolean language sql as $$ select pg_temp.sold(tag, 'vip', jsonb_build_array(pg_temp.person(first || ' Vlimit', ph))) $$;
create function pg_temp.asks(first text, ph int, opt text default 'vip') returns text language sql as $$ select coalesce(v->>'msg', 'sold') from pg_temp.sell('staff', 'x', opt, jsonb_build_array(pg_temp.person(first || ' Vlimit', ph))) v $$;
-- A HitPay payment received that waits for staff to match its person (their phone is another customer's): it holds its place.
create function pg_temp.waiting(first text, tag text) returns boolean language sql as
$$ select pg_temp.reg('live', array[first], 2) @> '{"status": "registered"}' and pg_temp.checkout(tag, array[first], '{}') @> '{"status": "ok"}' and pg_temp.paid(tag, array[first], '{}', 9400) @> '{"status": "needs_review"}' and pg_temp.waits(tag, 'to be matched') $$;

-- ═════ A The counter, and a checkout nobody has paid ═════
select pg_temp.check(pg_temp.ok(pg_temp.setting('manager', true, 10, true)), 'A0 the event: Standard S$10, VIP S$94, the upgrade S$84; its website takes them');
insert into fx select case name when 'Standard' then 'std' else 'up' end, id from public.event_ticket_options where event_id = pg_temp.fx('ev') and name in ('Standard', 'VIP upgrade');
select pg_temp.check(pg_temp.vip('a1', 'Abe', 10) and pg_temp.set_limit('owner', 'ev', 3) - 'can_edit' = '{"limit": 3, "people": 1, "on_list": 1, "payments": 0, "checkouts": 0, "left": 2, "received": 0, "transfers": 0, "counter_left": 2, "transfer_hours": 24.0}', 'A1 three VIP places, one of them sold');
select pg_temp.check(pg_temp.reg('live', array['Ada', 'Ava', 'Amy'], 11) @> '{"status": "registered"}' and pg_temp.checkout('a', array['Ada', 'Ava'], '{}') @> '{"status": "ok", "total_cents": 18800}' and pg_temp.h() = '1/1/1/3' and pg_temp.free() = '2 2 0', 'A2 a website checkout for the other two, not paid');
select pg_temp.check(pg_temp.checkout('a_no', array['Amy'], '{}')->>'reason' = 'vip_off_sale' and pg_temp.sale() = 'true', 'A2 on the website nobody else gets them, and VIP still shows for whoever is paying');
select pg_temp.check(pg_temp.places('staff', 'ev') @> '{"people": 3, "on_list": 1, "payments": 0, "checkouts": 2, "left": 0, "received": 0, "transfers": 0, "counter_left": 2}', 'A2 staff read two left at the counter, and two held by checkouts');
select pg_temp.check(pg_temp.vip('a2', 'Art', 14) and pg_temp.free() = '1 1 -1', 'A3 the counter sells one of the two all the same');
select pg_temp.check(pg_temp.sold('a_s', 'std', jsonb_build_array(pg_temp.person('Alf Vlimit', 15))) and pg_temp.sold('a3', 'up', jsonb_build_array(pg_temp.person('Alf Vlimit', 15, null, null, null, pg_temp.guest('a_s', 'Alf Vlimit')))) and pg_temp.free() = '0 0 -2', 'A3 and the other as an upgrade');
select pg_temp.check(pg_temp.asks('Ann', 16) = pg_temp.full_text(4) and pg_temp.sale() = 'false' and pg_temp.places('staff', 'ev') @> '{"counter_left": 0, "left": 0}', 'A4 then VIP is full: the next is refused, in words that name no checkout; the page sells none');
select pg_temp.check(pg_temp.paid('a', array['Ada', 'Ava'], '{}', 18800) @> '{"status": "needs_review"}' and pg_temp.waits('a', '^VIP is full') and (pg_temp.o('a')).amount_paid_cents = 18800 and pg_temp.h() = '3/5/5/5', 'A5 the two pay after all: no invoice, their payment waits for a Manager');
select pg_temp.check(pg_temp.ok(pg_temp.cancel('manager', 'a2')) and pg_temp.h() = '2/4/4/4', 'A6 a VIP cancels');
select pg_temp.check(pg_temp.asks('Ann', 16) = pg_temp.full_text(5, ' (3 on the guest list, and 2 with a website payment received)') and pg_temp.h() = '2/4/4/4', 'A6 the place is not sold over the money received, and the refusal says so');
select pg_temp.check(pg_temp.sold('a_s2', 'std', jsonb_build_array(pg_temp.person('Ann Vlimit', 16))), 'A6 a Standard ticket sells on');
select pg_temp.check(v->>'msg' = pg_temp.full_text(5, ' (3 on the guest list, and 2 with a website payment received)') and pg_temp.listed('Ann Vlimit') = 1, 'A6 its upgrade is refused the same way')
  from pg_temp.sell('staff', 'x', 'up', jsonb_build_array(pg_temp.person('Ann Vlimit', 16, null, null, null, pg_temp.guest('a_s2', 'Ann Vlimit')))) v;
select pg_temp.check(pg_temp.make('manager', 'a') @> '{"status": "needs_review"}' and pg_temp.waits('a', '^VIP is full'), 'A7 two paid, one place: neither is invoiced');
select pg_temp.check(pg_temp.set_limit('owner', 'ev', 4) @> '{"counter_left": 0}' and pg_temp.make('manager', 'a') @> '{"status": "invoiced"}' and pg_temp.h() = '4/4/4/4' and pg_temp.listed('Ada Vlimit') + pg_temp.listed('Ava Vlimit') = 2, 'A7 with one more place, both are');

-- ═════ B Every way at the counter ═════
select pg_temp.clear();
select pg_temp.check(pg_temp.sold('b_up', 'std', jsonb_build_array(pg_temp.person('Bay Vlimit', 20))) and pg_temp.sold('b_line', 'vip', jsonb_build_array(pg_temp.person('Bob Vlimit', 21))) and pg_temp.sold('b_std', 'std', jsonb_build_array(pg_temp.person('Bim Vlimit', 22)))
    and pg_temp.sold('b_move', 'other_vip', jsonb_build_array(pg_temp.person('Bud Vlimit', 23))) and pg_temp.sold('b_back', 'vip', jsonb_build_array(pg_temp.person('Bix Vlimit', 24))) and pg_temp.ok(pg_temp.cancel('manager', 'b_back')), 'B0 six people to come, each in another way')
  from (select public.event_vip_limit_save(pg_temp.fx('ev'), 60) from (select set_config('request.jwt.claim.sub', pg_temp.fx('owner')::text, true), set_config('request.jwt.claim.role', 'authenticated', true)) q) z;
create function pg_temp.way(w text) returns jsonb language sql as $$ select case w
  when 'a sale' then pg_temp.sell('staff', 'b_sale', 'vip', jsonb_build_array(pg_temp.person('Bea Vlimit', 25)))
  when 'an upgrade' then pg_temp.sell('staff', 'b_upg', 'up', jsonb_build_array(pg_temp.person('Bay Vlimit', 20, null, null, null, pg_temp.guest('b_up', 'Bay Vlimit'))))
  when 'one more on the invoice' then pg_temp.correct('manager', 'b_line', pg_temp.back('b_line', null, jsonb_build_array(pg_temp.person('Bob Vlimit', 21, null, pg_temp.guest('b_line', 'Bob Vlimit')), pg_temp.person('Bel Vlimit', 26))))
  when 'Standard made VIP' then pg_temp.correct('manager', 'b_std', pg_temp.back('b_std', 'vip'))
  when 'moved from another event' then pg_temp.correct('manager', 'b_move', pg_temp.back('b_move', 'vip'))
  when 'an invoice reopened' then pg_temp.reopen('manager', 'b_back') end $$;
-- First with the last place held by money received: refused, and nothing is left behind.
select pg_temp.check(pg_temp.waiting('Ben', 'b_paid') and pg_temp.room(0) is null and pg_temp.free() = '0 0 0', 'B1 the last place is a HitPay payment''s that waits for staff to match its person');
select pg_temp.put('b_state', pg_temp.state());
select pg_temp.check(v->>'msg' ~ '^VIP is full: .* with a website payment received\)' and pg_temp.state() = pg_temp.tx('b_state'), 'B2 a sale: refused for the payment received, and nothing changed ' || coalesce(v->>'msg', v::text)) from pg_temp.way('a sale') v;
select pg_temp.check(v->>'msg' ~ '^VIP is full: .* with a website payment received\)' and pg_temp.state() = pg_temp.tx('b_state'), 'B2 an upgrade: refused for the payment received, and nothing changed ' || coalesce(v->>'msg', v::text)) from pg_temp.way('an upgrade') v;
select pg_temp.check(v->>'msg' ~ '^VIP is full: .* with a website payment received\)' and pg_temp.state() = pg_temp.tx('b_state'), 'B2 one more on the invoice: refused for the payment received, and nothing changed ' || coalesce(v->>'msg', v::text)) from pg_temp.way('one more on the invoice') v;
select pg_temp.check(v->>'msg' ~ '^VIP is full: .* with a website payment received\)' and pg_temp.state() = pg_temp.tx('b_state'), 'B2 Standard made VIP: refused for the payment received, and nothing changed ' || coalesce(v->>'msg', v::text)) from pg_temp.way('Standard made VIP') v;
select pg_temp.check(v->>'msg' ~ '^VIP is full: .* with a website payment received\)' and pg_temp.state() = pg_temp.tx('b_state'), 'B2 moved from another event: refused for the payment received, and nothing changed ' || coalesce(v->>'msg', v::text)) from pg_temp.way('moved from another event') v;
select pg_temp.check(v->>'msg' ~ '^VIP is full: .* with a website payment received\)' and pg_temp.state() = pg_temp.tx('b_state'), 'B2 an invoice reopened: refused for the payment received, and nothing changed ' || coalesce(v->>'msg', v::text)) from pg_temp.way('an invoice reopened') v;
-- Then by a checkout nobody has paid, and by a transfer nobody has confirmed: each way goes through.
select pg_temp.clear();
select pg_temp.check(pg_temp.reg('live', array['Bram', 'Bess'], 27) @> '{"status": "registered"}', 'B3 two more on the website');
select pg_temp.clear() where 0 > 0; select pg_temp.room(1);
select pg_temp.check(pg_temp.checkout('b_open0', array['Bram'], '{}') @> '{"status": "ok"}' and pg_temp.free() = '1 1 0' and pg_temp.ok(pg_temp.way('a sale')) and pg_temp.free() = '0 0 -1', 'B4 a sale: goes through while a checkout holds the last place on the website');
select pg_temp.clear() where 1 > 0; select pg_temp.room(1);
select pg_temp.check(pg_temp.transfer('b_tr1', array['Bess'], '{}', 9400) @> '{"status": "recorded"}' and pg_temp.free() = '1 0 0' and pg_temp.ok(pg_temp.way('an upgrade')) and pg_temp.free() = '0 -1 -1', 'B4 an upgrade: goes through while a transfer holds the last place on the website');
select pg_temp.clear() where 2 > 0; select pg_temp.room(1);
select pg_temp.check(pg_temp.checkout('b_open2', array['Bram'], '{}') @> '{"status": "ok"}' and pg_temp.free() = '1 1 0' and pg_temp.ok(pg_temp.way('one more on the invoice')) and pg_temp.free() = '0 0 -1', 'B4 one more on the invoice: goes through while a checkout holds the last place on the website');
select pg_temp.clear() where 3 > 0; select pg_temp.room(1);
select pg_temp.check(pg_temp.transfer('b_tr3', array['Bess'], '{}', 9400) @> '{"status": "recorded"}' and pg_temp.free() = '1 0 0' and pg_temp.ok(pg_temp.way('Standard made VIP')) and pg_temp.free() = '0 -1 -1', 'B4 Standard made VIP: goes through while a transfer holds the last place on the website');
select pg_temp.clear() where 4 > 0; select pg_temp.room(1);
select pg_temp.check(pg_temp.checkout('b_open4', array['Bram'], '{}') @> '{"status": "ok"}' and pg_temp.free() = '1 1 0' and pg_temp.ok(pg_temp.way('moved from another event')) and pg_temp.free() = '0 0 -1', 'B4 moved from another event: goes through while a checkout holds the last place on the website');
select pg_temp.clear() where 5 > 0; select pg_temp.room(1);
select pg_temp.check(pg_temp.transfer('b_tr5', array['Bess'], '{}', 9400) @> '{"status": "recorded"}' and pg_temp.free() = '1 0 0' and pg_temp.ok(pg_temp.way('an invoice reopened')) and pg_temp.free() = '0 -1 -1', 'B4 an invoice reopened: goes through while a transfer holds the last place on the website');

-- ═════ C A change that adds nobody, while more payments came than there are places ═════
select pg_temp.clear();
select pg_temp.room(2);
select pg_temp.check(pg_temp.reg('live', array['Cal', 'Cyd'], 30) @> '{"status": "registered"}' and pg_temp.checkout('c1', array['Cal'], '{}') @> '{"status": "ok"}', 'C1 a checkout for one of the last two places');
select pg_temp.check(pg_temp.checkout('c2', array['Cyd'], '{}') @> '{"status": "ok"}' and pg_temp.free() = '2 2 0', 'C1 and one for the other');
select pg_temp.check(pg_temp.vip('c_one', 'Cam', 32), 'C1 the counter sells one');
select pg_temp.check(pg_temp.vip('c_two', 'Cat', 33) and pg_temp.free() = '0 0 -2', 'C1 and the other');
select pg_temp.check(pg_temp.paid('c1', array['Cal'], '{}', 9400) @> '{"status": "needs_review"}' and pg_temp.waits('c1', '^VIP is full') and pg_temp.paid('c2', array['Cyd'], '{}', 9400) @> '{"status": "needs_review"}' and pg_temp.waits('c2', '^VIP is full') and pg_temp.free() = '-2 -2 -2', 'C1 both pay: two payments received more than there are places');
select pg_temp.check(pg_temp.ok(pg_temp.correct('manager', 'c_one', pg_temp.back('c_one', null, jsonb_build_array(pg_temp.person('Cam Vlimit', 34, null, pg_temp.guest('c_one', 'Cam Vlimit')))))) and pg_temp.free() = '-2 -2 -2', 'C2 a phone put right goes through');
select pg_temp.check(pg_temp.ok(pg_temp.correct('manager', 'c_one', pg_temp.back('c_one', null, jsonb_build_array(pg_temp.person('Cob Vlimit', 35))))) and pg_temp.listed('Cob Vlimit') = 1 and pg_temp.listed('Cam Vlimit') = 0 and pg_temp.free() = '-2 -2 -2', 'C2 one person in place of another too');
select pg_temp.check(v->>'msg' ~ '^VIP is full: .* and 2 with a website payment received\)' and pg_temp.free() = '-2 -2 -2', 'C3 one person more does not')
  from pg_temp.correct('manager', 'c_one', pg_temp.back('c_one', null, jsonb_build_array(pg_temp.person('Cob Vlimit', 35, null, pg_temp.guest('c_one', 'Cob Vlimit')), pg_temp.person('Cis Vlimit', 36)))) v;
select pg_temp.check(pg_temp.ok(pg_temp.cancel('manager', 'c_two')) and pg_temp.free() = '-1 -1 -1', 'C4 one of the two cancels');
select pg_temp.check(pg_temp.asks('Cis', 36) = pg_temp.full_text(pg_temp.limit_is('ev') + 2, format(' (%s on the guest list, and 2 with a website payment received)', pg_temp.limit_is('ev'))), 'C4 the counter does not get that place');
select pg_temp.check(pg_temp.make('manager', 'c2') @> '{"status": "needs_review"}' and pg_temp.waits('c2', '^VIP is full'), 'C5 nor the second in line');
select pg_temp.check(pg_temp.make('manager', 'c1') @> '{"status": "invoiced"}' and pg_temp.listed('Cal Vlimit') = 1 and pg_temp.free() = '-1 -1 -1', 'C5 the first gets it');
-- Somebody whose own payment waits, and who bought at the counter too, is one person; another in their place there is one more.
select pg_temp.clear();
select pg_temp.room(2);
select pg_temp.check(pg_temp.waiting('Cia', 'c3') and pg_temp.reg('live', array['Con'], 37) @> '{"status": "registered"}' and pg_temp.checkout('c4', array['Con'], '{}') @> '{"status": "ok"}' and pg_temp.free() = '1 1 0', 'C6 a payment that waits, and a checkout open');
select pg_temp.check(pg_temp.vip('c_cia', 'Cia', 2) and pg_temp.free() = '1 1 0', 'C6 they buy at the counter as well: still one place');
select pg_temp.check(pg_temp.vip('c_last', 'Cox', 38) and pg_temp.free() = '0 0 -1', 'C6 and the last place is sold');
select pg_temp.check(v->>'msg' ~ '^VIP is full: .* and 1 with a website payment received\)' and pg_temp.listed('Cia Vlimit') = 1 and pg_temp.free() = '0 0 -1', 'C6 another person in their place at the counter would be one too many ' || coalesce(v->>'msg', v::text))
  from pg_temp.correct('manager', 'c_cia', pg_temp.back('c_cia', null, jsonb_build_array(pg_temp.person('Cup Vlimit', 39)))) v;

-- ═════ D The counter, and a transfer ═════
select pg_temp.clear();
select pg_temp.room(1);
select pg_temp.check(pg_temp.reg('live', array['Dan', 'Dot', 'Did', 'Dov'], 40) @> '{"status": "registered"}' and pg_temp.transfer('d1', array['Dan'], '{}', 9400) @> '{"status": "recorded"}' and pg_temp.free() = '1 0 0', 'D1 a transfer reported for the last place holds it on the website, and not at the counter');
select pg_temp.check(pg_temp.sale() = 'false' and pg_temp.checkout('d_no', array['Dot'], '{}')->>'reason' = 'vip_off_sale' and pg_temp.places('staff', 'ev') @> '{"payments": 1, "received": 0, "transfers": 1, "checkouts": 0, "left": 0, "counter_left": 1}', 'D1 the page sells none meanwhile, and staff read one left at the counter');
select pg_temp.check(pg_temp.vip('d_c', 'Dee', 45) and pg_temp.free() = '0 -1 -1', 'D2 the counter sells it');
select pg_temp.check(pg_temp.make('manager', 'd1') @> '{"status": "needs_review"}' and pg_temp.waits('d1', '^VIP is full') and (pg_temp.o('d1')).money_confirmed_at is not null and pg_temp.free() = '-1 -1 -1', 'D3 its money confirmed after that: no invoice, and it is money received from then on');
select pg_temp.check(pg_temp.ok(pg_temp.cancel('manager', 'd_c')) and pg_temp.free() = '0 0 0', 'D4 the counter''s one cancels');
select pg_temp.check(pg_temp.asks('Dee', 45) = pg_temp.full_text(pg_temp.limit_is('ev') + 1, format(' (%s on the guest list, and 1 with a website payment received)', pg_temp.limit_is('ev'))), 'D4 the place is not sold again');
select pg_temp.check(pg_temp.make('manager', 'd1') @> '{"status": "invoiced"}' and pg_temp.listed('Dan Vlimit') = 1 and pg_temp.free() = '0 0 0', 'D4 the transfer''s invoice is made');
select pg_temp.room(1);
select pg_temp.check(pg_temp.transfer('d2', array['Dot'], '{}', 9400) @> '{"status": "recorded"}', 'D5 another transfer');
select pg_temp.check(pg_temp.arrived('admin', 'd2', 9400) @> '{"status": "invoiced"}' and pg_temp.listed('Dot Vlimit') = 1 and pg_temp.free() = '0 0 0', 'D5 confirmed in time, with a place: invoiced');
select pg_temp.room(1);
select pg_temp.check(pg_temp.checkout('d3', array['Did'], '{}') @> '{"status": "ok"}', 'D6 a checkout holds the last place');
select pg_temp.check(pg_temp.transfer('d4', array['Dov'], '{}', 9400) @> '{"status": "needs_review"}' and pg_temp.waits('d4', '^VIP is full') and pg_temp.free() = '1 0 -1', 'D6 a transfer reported then is kept, says so, and holds its place on the website, as before');
select pg_temp.check(pg_temp.vip('d_c2', 'Dee', 45) and pg_temp.free() = '0 -1 -2', 'D6 the counter sells past both');

-- ═════ E A transfer's time ═════
select pg_temp.clear();
select pg_temp.room(1);
select pg_temp.check(pg_temp.reg('live', array['Eve', 'Edd', 'Eli', 'Ema', 'Ern', 'Eda', 'Emi', 'Evi'], 50) @> '{"status": "registered"}' and pg_temp.transfer('e1', array['Eve'], '{}', 9400) @> '{"status": "recorded"}' and pg_temp.holds('e1') = '24:00:00' and pg_temp.val('select public.event_vip_transfer_hold()') = '24:00:00', 'E1 a transfer holds its place for 24 hours from when it was sent');
select pg_temp.put('e_page', pg_temp.page('Eve')), pg_temp.older('e1', '23 hours 59 minutes');
select pg_temp.check(pg_temp.free() = '1 0 0' and pg_temp.sale() = 'false' and pg_temp.checkout('e_no', array['Edd'], '{}')->>'reason' = 'vip_off_sale', 'E2 a minute before its time is over it does');
select pg_temp.older('e1', '2 minutes');
select pg_temp.check(pg_temp.free() = '1 1 1' and pg_temp.sale() = 'true' and pg_temp.places('staff', 'ev') @> '{"payments": 0, "transfers": 0, "left": 1, "counter_left": 1}', 'E3 a minute after, it holds nothing: the page sells VIP again');
select pg_temp.check((pg_temp.o('e1')).status = 'recorded' and pg_temp.page('Eve') = pg_temp.tx('e_page') and pg_temp.tx('e_page') like '%payment_waiting', 'E3 it is not closed, and its own page says that the payment waits, as before: ' || pg_temp.page('Eve'));
select pg_temp.check(pg_temp.checkout('e_edd', array['Edd'], '{}') @> '{"status": "ok"}' and pg_temp.free() = '1 1 0', 'E3 somebody else can pay for the place');
select pg_temp.check(pg_temp.transfer('e1_full', array['Eve'], '{}', 9400) @> '{"status": "needs_review"}' and (pg_temp.o('e1_full')).review_reason ~ 'VIP is full' and pg_temp.free() = '1 1 0', 'E4 sent again under a new id while there is no room: it says so, and holds nothing');
select pg_temp.check(pg_temp.ok(pg_temp.dismiss('manager', 'e_edd', 'not today')) and pg_temp.free() = '1 1 1', 'E4 the other one is closed');
select pg_temp.check(pg_temp.transfer('e1_again', array['Eve'], '{}', 9400) @> '{"status": "needs_review"}' and (pg_temp.o('e1_again')).review_reason !~ 'VIP is full' and (pg_temp.o('e1_again')).vip_held_until = (pg_temp.o('e1')).vip_held_until and pg_temp.free() = '1 1 1' and pg_temp.sale() = 'true', 'E4 and again with room: its time does not start again ' || (pg_temp.o('e1_again')).review_reason);
select pg_temp.check(pg_temp.transfer('e1', array['Eve'], '{}', 9400) @> '{"status": "recorded"}' and pg_temp.free() = '1 1 1', 'E4 the first one sent again as it was: the same answer, and no new time');
select pg_temp.check(pg_temp.transfer('e2', array['Eli'], '{}', 9400) @> '{"status": "recorded"}', 'E5 another person''s transfer');
select pg_temp.older('e2', '10 hours');
select pg_temp.check(pg_temp.transfer('e2_again', array['Eli'], '{}', 9400) @> '{"status": "needs_review"}' and (pg_temp.o('e2_again')).review_reason ~ 'another' and pg_temp.holds('e2_again') = '14:00:00' and pg_temp.free() = '1 0 0', 'E5 sent again after 10 hours: 14 are left, for one place');
select pg_temp.check(pg_temp.transfer('e3', array['Eli', 'Ema'], '{}', 18800) @> '{"status": "needs_review"}' and pg_temp.holds('e3') = '14:00:00' and pg_temp.free() = '1 -1 -1', 'E6 for them and somebody new: the same end for both');
select pg_temp.check(pg_temp.transfer('e4', array['Ema'], '{}', 9400) @> '{"status": "needs_review"}' and pg_temp.holds('e4') = '14:00:00', 'E6 and for the new one alone after that');
select pg_temp.older('e2', '14 hours 1 minute'), pg_temp.older('e2_again', '14 hours 1 minute'), pg_temp.older('e3', '14 hours 1 minute'), pg_temp.older('e4', '14 hours 1 minute');
select pg_temp.check(pg_temp.free() = '1 1 1' and pg_temp.sale() = 'true', 'E6 then all of them are over together');
select pg_temp.check(pg_temp.sent('e5', array['Ern'], 9400, now() - interval '3 days')->>'status' in ('recorded', 'needs_review') and pg_temp.holds('e5') = '24:00:00' and pg_temp.free() = '1 0 0', 'E7 the time is the database''s, whatever time the message carries; and a new person has 24 hours of their own');
select pg_temp.older('e5', '10 hours');
select pg_temp.check(pg_temp.ok(pg_temp.dismiss('manager', 'e5', 'no money came')) and pg_temp.free() = '1 1 1' and pg_temp.transfer('e5_again', array['Ern'], '{}', 9400)->>'status' in ('recorded', 'needs_review') and pg_temp.holds('e5_again') = '24:00:00', 'E8 one that staff dismissed is out of it: what comes after has its own time');
select pg_temp.clear();
select pg_temp.check(pg_temp.transfer('e6', '{}', array['Eda'], 1000) @> '{"status": "recorded"}' and (pg_temp.o('e6')).vip_held_until is null and pg_temp.free() = '1 1 1', 'E9 the entry fee alone takes no VIP place and has no such time');
select pg_temp.check(pg_temp.transfer('e7', array['Emi'], array['Evi'], 10400) @> '{"status": "recorded"}' and pg_temp.holds('e7') = '24:00:00' and pg_temp.free() = '1 0 0', 'E9 VIP for one and entry for another: one place');

-- ═════ F Confirmed after its time ═════
select pg_temp.clear();
select pg_temp.room(1);
select pg_temp.check(pg_temp.reg('live', array['Fay', 'Flo', 'Fern', 'Fox', 'Fin', 'Fil', 'Fia', 'Fyn', 'Fae'], 70) @> '{"status": "registered"}' and pg_temp.transfer('f1', array['Fay'], '{}', 9400) @> '{"status": "recorded"}', 'F1 a transfer');
select pg_temp.older('f1', '25 hours');
select pg_temp.check(pg_temp.make('manager', 'f1') @> '{"status": "invoiced"}' and pg_temp.listed('Fay Vlimit') = 1 and pg_temp.free() = '0 0 0', 'F1 confirmed after its time, with a place free: invoiced');
select pg_temp.room(1);
select pg_temp.check(pg_temp.transfer('f2', array['Flo'], '{}', 9400) @> '{"status": "recorded"}', 'F2 a second');
select pg_temp.older('f2', '25 hours');
select pg_temp.check(pg_temp.checkout('f3', array['Fern'], '{}') @> '{"status": "ok"}' and pg_temp.free() = '1 1 0', 'F2 its time over, somebody is paying for the last place');
select pg_temp.check(pg_temp.make('manager', 'f2') @> '{"status": "needs_review"}' and pg_temp.waits('f2', '^VIP is full') and pg_temp.free() = '0 0 -1', 'F2 confirmed now, it does not take it from them; it is money received');
select pg_temp.check(pg_temp.paid('f3', array['Fern'], '{}', 9400) @> '{"status": "invoiced"}' and pg_temp.listed('Fern Vlimit') = 1 and pg_temp.free() = '-1 -1 -1', 'F3 they pay, and have it');
select pg_temp.check(pg_temp.make('manager', 'f2') @> '{"status": "needs_review"}', 'F4 the confirmed one waits on');
select pg_temp.check(pg_temp.transfer('f2_later', array['Fia'], '{}', 9400) @> '{"status": "needs_review"}' and pg_temp.waits('f2_later', '^VIP is full'), 'F4 a transfer reported after that');
select pg_temp.check(pg_temp.set_limit('owner', 'ev', pg_temp.limit_is('ev') + 1) @> '{"counter_left": 0, "left": 0}' and pg_temp.checkout('f_no', array['Fia'], '{}')->>'reason' = 'vip_off_sale', 'F4 one more place: nobody else gets it, on the website');
select pg_temp.check(pg_temp.asks('Fred', 80) ~ 'and 1 with a website payment received', 'F4 the counter is refused');
select pg_temp.check(pg_temp.arrived('admin', 'f2_later', 9400) @> '{"status": "needs_review"}' and pg_temp.waits('f2_later', '^VIP is full') and pg_temp.free() = '-1 -1 -1', 'F4 the later transfer, confirmed first now, is behind them');
select pg_temp.check(pg_temp.make('manager', 'f2') @> '{"status": "invoiced"}' and pg_temp.listed('Flo Vlimit') = 1 and pg_temp.free() = '-1 -1 -1', 'F4 and they get it');
select pg_temp.clear();
-- The payment of somebody who still has to be matched is not among the guests: it must be counted all the same.
select pg_temp.room(1);
select pg_temp.check(pg_temp.transfer('f4', array['Fox'], '{}', 9400) @> '{"status": "recorded"}', 'F5 a transfer');
select pg_temp.older('f4', '25 hours');
select pg_temp.check(pg_temp.waiting('Gus', 'f5') and pg_temp.free() = '0 0 0', 'F5 its time over, a HitPay payment has the last place and waits for its person to be matched');
select pg_temp.check(pg_temp.make('manager', 'f4') @> '{"status": "needs_review"}' and pg_temp.waits('f4', '^VIP is full') and pg_temp.listed('Fox Vlimit') = 0 and pg_temp.free() = '-1 -1 -1', 'F5 the transfer confirmed now does not take that place');
with c as (insert into public.customers(full_name, phone) values ('Gus Vlimit', pg_temp.ph(81)) returning id) select pg_temp.putx('gus', id) from c;
select pg_temp.check(pg_temp.ok(pg_temp.call('manager', format('select to_jsonb(public.event_registration_attach(%L, %L, %L))', (pg_temp.person_of('Gus')).id, pg_temp.fx('gus'), 'VP566 the same person'))) and (pg_temp.o('f5')).status = 'invoiced' and pg_temp.listed('Gus Vlimit') = 1 and pg_temp.free() = '-1 -1 -1', 'F5 matched, the payment is invoiced');
-- Two transfers: one over, one in its time.
select pg_temp.clear();
select pg_temp.room(1);
select pg_temp.check(pg_temp.transfer('f6', array['Fin'], '{}', 9400) @> '{"status": "recorded"}', 'F6 a transfer');
select pg_temp.older('f6', '25 hours');
select pg_temp.check(pg_temp.transfer('f7', array['Fil'], '{}', 9400) @> '{"status": "recorded"}', 'F6 and, its time over, another');
select pg_temp.check(pg_temp.make('manager', 'f6') @> '{"status": "needs_review"}' and pg_temp.waits('f6', '^VIP is full'), 'F6 the first confirmed now is behind the second');
select pg_temp.check(pg_temp.make('manager', 'f7') @> '{"status": "invoiced"}' and pg_temp.listed('Fil Vlimit') = 1, 'F6 which has the place');
-- Both in their time: who came first, as before.
select pg_temp.clear();
select pg_temp.room(1);
select pg_temp.check(pg_temp.transfer('f8', array['Fyn'], '{}', 9400) @> '{"status": "recorded"}', 'F7 a transfer');
select pg_temp.older('f8', '2 hours');
select pg_temp.check(pg_temp.transfer('f9', array['Fae'], '{}', 9400) @> '{"status": "needs_review"}' and pg_temp.waits('f9', '^VIP is full'), 'F7 another in its time: VIP is full');
select pg_temp.check(pg_temp.make('manager', 'f9') @> '{"status": "needs_review"}' and pg_temp.waits('f9', '^VIP is full'), 'F7 confirmed first, it is still behind the one that came first');
select pg_temp.check(pg_temp.make('manager', 'f8') @> '{"status": "invoiced"}' and pg_temp.listed('Fyn Vlimit') = 1, 'F7 which has the place');
-- An order past its time is no part of the count, but in its own: there it is behind everyone who holds a place.
select pg_temp.clear();
select pg_temp.room(2);
select pg_temp.check(pg_temp.reg('live', array['Fred', 'Flip', 'Fuzz', 'Fitz'], 83) @> '{"status": "registered"}' and pg_temp.transfer('f10', array['Fred'], '{}', 9400) @> '{"status": "recorded"}', 'F8 a transfer');
select pg_temp.older('f10', '25 hours');
select pg_temp.check(pg_temp.waiting('Fay2', 'f11'), 'F8 its time over: a payment that waits');
select pg_temp.check(pg_temp.checkout('f12', array['Flip'], '{}') @> '{"status": "ok"}' and pg_temp.free() = '1 1 0', 'F8 and, opened after it, a checkout');
select pg_temp.check(pg_temp.val(format('select c.people - l.people_limit from public.event_vip_limits l cross join lateral public.event_vip_held(l.event_id, %L) c where l.event_id = %L', (pg_temp.o('f10')).id, pg_temp.fx('ev'))) = '1'
    and pg_temp.val(format('select c.people - l.people_limit from public.event_vip_limits l cross join lateral public.event_vip_held(l.event_id, %L) c where l.event_id = %L', (pg_temp.o('f12')).id, pg_temp.fx('ev'))) = '0', 'F8 asked for itself, it is counted after both of them; they are not after it');
-- A checkout paid after it ran out, as before 566: from when the payment came.
select pg_temp.clear();
select pg_temp.room(1);
select pg_temp.check(pg_temp.checkout('f13', array['Fuzz'], '{}') @> '{"status": "ok"}', 'F9 a checkout');
select pg_temp.run_out('f13');
select pg_temp.check(pg_temp.checkout('f14', array['Fitz'], '{}') @> '{"status": "ok"}', 'F9 it ran out, and another is open');
select pg_temp.check(pg_temp.paid('f13', array['Fuzz'], '{}', 9400) @> '{"status": "needs_review"}' and pg_temp.waits('f13', 'VIP is full|ran out|after'), 'F9 it is paid after all: it waits: ' || coalesce((pg_temp.o('f13')).review_reason, '-'));
select pg_temp.check(pg_temp.paid('f14', array['Fitz'], '{}', 9400) @> '{"status": "invoiced"}' and pg_temp.listed('Fitz Vlimit') = 1 and pg_temp.listed('Fuzz Vlimit') = 0, 'F9 the open one is paid, and has the place');

-- ═════ G Confirmed, and not invoiced for another reason; the amount; dismissed, restored, closed as refunded ═════
select pg_temp.clear();
select pg_temp.room(1);
select pg_temp.check(pg_temp.reg('live', array['Hon'], 2) @> '{"status": "registered"}' and pg_temp.transfer('g1', array['Hon'], '{}', 9400) @> '{"status": "needs_review"}' and pg_temp.free() = '1 0 0', 'G1 a transfer for somebody still to be matched');
select pg_temp.check(pg_temp.make('manager', 'g1') @> '{"status": "needs_review"}' and pg_temp.waits('g1', 'to be matched') and pg_temp.free() = '0 0 0', 'G1 its money confirmed: it waits for the match, and has its place at the counter too');
select pg_temp.older('g1', '30 days');
select pg_temp.check(pg_temp.free() = '0 0 0' and pg_temp.sale() = 'false' and pg_temp.asks('Hue', 90) ~ 'and 1 with a website payment received', 'G1 for as long as it waits');
with c as (insert into public.customers(full_name, phone) values ('Hon Vlimit', pg_temp.ph(91)) returning id) select pg_temp.putx('hon', id) from c;
select pg_temp.check(pg_temp.ok(pg_temp.call('manager', format('select to_jsonb(public.event_registration_attach(%L, %L, %L))', (pg_temp.person_of('Hon')).id, pg_temp.fx('hon'), 'VP566 the same person'))) and pg_temp.make('manager', 'g1') @> '{"status": "invoiced"}' and pg_temp.free() = '0 0 0', 'G1 matched, it is invoiced');
select pg_temp.room(1);
select pg_temp.check(pg_temp.reg('live', array['Hew', 'Hal'], 92) @> '{"status": "registered"}' and pg_temp.transfer('g2', array['Hew'], '{}', 5000) @> '{"status": "needs_review"}' and pg_temp.free() = '1 0 0', 'G2 a transfer of S$50 for a place that costs S$94 holds it on the website');
select pg_temp.check(pg_temp.make('manager', 'g2') @> '{"status": "needs_review"}' and (pg_temp.o('g2')).review_reason ~ 'S\$50.00 was paid' and (pg_temp.o('g2')).money_confirmed_at is null and pg_temp.free() = '1 0 0', 'G2 Create invoices with that amount confirms nothing');
select pg_temp.older('g2', '25 hours');
select pg_temp.check(pg_temp.make('manager', 'g2') @> '{"status": "needs_review"}' and (pg_temp.o('g2')).money_confirmed_at is null and pg_temp.free() = '1 1 1', 'G2 nor after its time');
select pg_temp.room(0);
select pg_temp.check(pg_temp.arrived('manager', 'g2', 9400) @> '{"status": "needs_review"}' and pg_temp.waits('g2', '^VIP is full') and (pg_temp.o('g2')).money_confirmed_at is not null and pg_temp.free() = '-1 -1 -1', 'G3 the whole amount arrived, after its time, with VIP full: money received');
select pg_temp.check(pg_temp.arrived('manager', 'g2', 9000) @> '{"status": "needs_review"}' and (pg_temp.o('g2')).money_confirmed_at is null and pg_temp.free() = '0 0 0', 'G3 put right to another amount: it is not');
select pg_temp.check(pg_temp.arrived('manager', 'g2', 9400) @> '{"status": "needs_review"}' and pg_temp.free() = '-1 -1 -1', 'G4 and back');
select pg_temp.put('g2', (pg_temp.o('g2')).money_confirmed_at::text), pg_temp.put('g2_end', (pg_temp.o('g2')).vip_held_until::text);
select pg_temp.check(pg_temp.make('manager', 'g2') @> '{"status": "needs_review"}' and (pg_temp.o('g2')).money_confirmed_at::text = pg_temp.tx('g2'), 'G4 confirmed a second time, it keeps the time of the first');
select pg_temp.check(pg_temp.ok(pg_temp.closed_refunded('manager', 'g2')) and pg_temp.free() = '0 0 0', 'G5 closed as refunded, it holds nothing');
select pg_temp.check(pg_temp.ok(pg_temp.reopen_refunded('manager', 'g2')) and pg_temp.free() = '-1 -1 -1' and (pg_temp.o('g2')).money_confirmed_at::text = pg_temp.tx('g2'), 'G5 that undone, it is money received again');
select pg_temp.check(pg_temp.ok(pg_temp.dismiss('manager', 'g2', 'it was another transfer')) and pg_temp.free() = '0 0 0' and (pg_temp.o('g2')).money_confirmed_at is null, 'G6 dismissed, it holds nothing and is confirmed no more');
select pg_temp.check(pg_temp.ok(pg_temp.restore('manager', 'g2')) and (pg_temp.o('g2')).status = 'needs_review' and pg_temp.free() = '0 0 0' and (pg_temp.o('g2')).vip_held_until::text = pg_temp.tx('g2_end'), 'G6 restored, its money is to be confirmed again, and its time is over as before');

-- ═════ H What never runs out, and what holds nothing ═════
select pg_temp.clear();
select pg_temp.room(3);
select pg_temp.check(pg_temp.waiting('Ian', 'h1') and pg_temp.reg('live', array['Ira', 'Ivo', 'Isa', 'Ivy', 'Ike'], 100) @> '{"status": "registered"}', 'H1 a HitPay payment that waits for a match');
select pg_temp.check(pg_temp.checkout('h2', array['Ira'], '{}') @> '{"status": "ok"}' and pg_temp.paid('h2', array['Ira'], '{}', 5000) @> '{"status": "needs_review"}' and pg_temp.waits('h2', 'HitPay charged'), 'H1 one of another amount');
select pg_temp.check(pg_temp.checkout('h3', array['Ivo'], '{}') @> '{"status": "ok"}' and pg_temp.ok(pg_temp.dismiss('manager', 'h3', 'they asked to')) and pg_temp.paid('h3', array['Ivo'], '{}', 9400) @> '{"status": "needs_review"}' and pg_temp.waits('h3', 'closed before HitPay'), 'H1 and one for a checkout staff had closed');
select pg_temp.older('h1', '40 days'), pg_temp.older('h2', '40 days'), pg_temp.older('h3', '40 days');
select pg_temp.check(pg_temp.free() = '0 0 0' and pg_temp.asks('Ike', 104) ~ 'and 3 with a website payment received', 'H1 after 40 days they hold their three places all the same, at the counter and on the website');
select pg_temp.check(pg_temp.make('manager', 'h1') @> '{"status": "needs_review"}' and (pg_temp.o('h1')).amount_paid_cents = (pg_temp.o('h1')).amount_total_cents and (pg_temp.o('h1')).money_confirmed_at is null, 'H1 only a transfer is confirmed by staff');
select pg_temp.clear();
select pg_temp.room(1);
select pg_temp.check(pg_temp.checkout('h4', array['Isa'], '{}') @> '{"status": "ok"}' and pg_temp.free() = '1 1 0', 'H2 a checkout');
select pg_temp.run_out('h4');
select pg_temp.check(pg_temp.free() = '1 1 1', 'H2 run out, it holds nothing');
select pg_temp.check(pg_temp.reg('test', array['Tia', 'Tom'], 105) @> '{"status": "registered"}' and pg_temp.checkout('h5', array['Tia'], '{}', 'test') @> '{"status": "ok"}' and (pg_temp.o('h5')).status = 'pending' and (pg_temp.o('h5')).is_test and pg_temp.free() = '1 1 1', 'H2 nor does a test key''s checkout');
select pg_temp.check(pg_temp.transfer('h5t', array['Tom'], '{}', 9400, 'test') @> '{"ok": true, "status": "test"}' and (pg_temp.o('h5t')).vip_held_until is null and pg_temp.free() = '1 1 1', 'H2 or a test key''s transfer');
-- A transfer message from before 566 has no time of its own: it counts from when it came.
select pg_temp.check(pg_temp.transfer('h6', array['Ivy'], '{}', 9400) @> '{"status": "recorded"}', 'H3 a transfer');
update public.event_vip_orders set vip_held_until = null where order_id = pg_temp.bid('VIP', 'h6');
select pg_temp.older('h6', '23 hours');
select pg_temp.check(pg_temp.free() = '1 0 0' and (pg_temp.ord('h6')->>'vip_held_until')::timestamptz = (pg_temp.o('h6')).created_at + interval '24 hours', 'H3 from before 566, 23 hours old: it holds its place');
select pg_temp.check(pg_temp.transfer('h6_again', array['Ivy'], '{}', 9400) @> '{"status": "needs_review"}' and pg_temp.holds('h6_again') = '01:00:00', 'H3 sent again: one hour is left');
select pg_temp.older('h6', '2 hours'), pg_temp.older('h6_again', '2 hours');
select pg_temp.check(pg_temp.free() = '1 1 1' and pg_temp.ord('h6') @> '{"vip_hold_over": true}', 'H3 25 hours old: it holds nothing');
-- An event without a limit.
select pg_temp.check(pg_temp.set_limit('owner', 'ev', null) @> '{"limit": null, "left": null, "counter_left": null}' and pg_temp.sale() = 'true' and pg_temp.vip('h_c', 'Ike', 104), 'H4 no limit: VIP is on sale here and there');
select pg_temp.check(pg_temp.transfer('h7', array['Isa'], '{}', 9400) @> '{"status": "recorded"}' and pg_temp.ord('h7')->>'vip_held_until' is null and pg_temp.ord('h7')->>'vip_hold_over' is null, 'H4 and Website orders speaks of no place held');
select pg_temp.older('h7', '9 days');
select pg_temp.check(pg_temp.make('manager', 'h7') @> '{"status": "invoiced"}', 'H4 a transfer is confirmed whenever it comes');

-- ═════ I What staff see, and the limit itself ═════
select pg_temp.clear();
select pg_temp.room(9);
select pg_temp.check(pg_temp.waiting('Jan', 'i1') and pg_temp.reg('live', array['Jay', 'Jeb', 'Jed', 'Jim', 'Joe', 'Jon', 'Joy', 'Jude'], 120) @> '{"status": "registered"}', 'I1 one HitPay payment that waits');
select pg_temp.check(pg_temp.reg('live', array['Jax'], 2) @> '{"status": "registered"}' and pg_temp.transfer('i2', array['Jax'], '{}', 9400) @> '{"status": "needs_review"}' and pg_temp.make('manager', 'i2') @> '{"status": "needs_review"}', 'I1 one transfer confirmed');
select pg_temp.check(pg_temp.transfer('i3', array['Jay'], '{}', 9400) @> '{"status": "recorded"}' and pg_temp.transfer('i4', array['Jeb'], '{}', 9400) @> '{"status": "recorded"}' and pg_temp.transfer('i5', '{}', array['Jed'], 1000) @> '{"status": "recorded"}', 'I1 two not, and one for the entry fee');
select pg_temp.older('i4', '25 hours');
select pg_temp.check(pg_temp.checkout('i6', array['Jim', 'Joe'], '{}') @> '{"status": "ok"}' and pg_temp.free() = '7 6 4', 'I1 and a checkout for two');
select pg_temp.check(pg_temp.places('staff', 'ev') = jsonb_build_object('limit', pg_temp.limit_is('ev'), 'people', pg_temp.limit_is('ev') - 4, 'on_list', pg_temp.limit_is('ev') - 9, 'payments', 3, 'checkouts', 2, 'left', 4,
    'received', 2, 'transfers', 1, 'counter_left', 7, 'transfer_hours', 24.0, 'can_edit', false), 'I2 the places line: 7 left at the counter; 2 payments received, 1 transfer and 2 checkouts held by the website alone');
select pg_temp.check(pg_temp.ord('i3') @> '{"vip_hold_over": false, "money_confirmed_at": null}' and (pg_temp.ord('i3')->>'vip_held_until')::timestamptz = (pg_temp.o('i3')).created_at + interval '24 hours'
    and pg_temp.ord('i4') @> '{"vip_hold_over": true}' and (pg_temp.ord('i4')->>'vip_held_until')::timestamptz < now(), 'I3 Website orders: until when a transfer holds its place, and that it does no more');
select pg_temp.check(pg_temp.ord('i2') @> '{"vip_held_until": null, "vip_hold_over": null}' and (pg_temp.ord('i2')->>'money_confirmed_at')::timestamptz = (pg_temp.o('i2')).money_confirmed_at
    and (select bool_and(pg_temp.ord(t) @> '{"vip_held_until": null, "vip_hold_over": null, "money_confirmed_at": null}') from unnest(array['i1', 'i5', 'i6']) t), 'I3 a confirmed one: since when; a payment, a checkout and the entry fee alone: nothing');
select pg_temp.check(pg_temp.set_limit('manager', 'ev', pg_temp.limit_is('ev') - 5)->>'msg' = format('There are %s VIP people already (%s on the guest list, 2 with a website payment received, 3 on website orders with no confirmed payment), so the limit cannot be %s',
    pg_temp.limit_is('ev') - 4, pg_temp.limit_is('ev') - 9, pg_temp.limit_is('ev') - 5), 'I4 the limit is not lowered below what is held, and says what holds it');
select pg_temp.check(pg_temp.set_limit('manager', 'ev', pg_temp.limit_is('ev') - 4) @> '{"left": 0, "counter_left": 3}', 'I4 down to that it is');
select pg_temp.check(pg_temp.vip('i_c1', 'Jon', 125) and pg_temp.places('staff', 'ev') @> '{"left": 0, "counter_left": 2}', 'I5 the counter sells on');
select pg_temp.check(pg_temp.val(format('select l.people_limit - c.people from public.event_vip_limits l cross join lateral public.event_vip_held(l.event_id) c where l.event_id = %L', pg_temp.fx('ev'))) = '-1' and pg_temp.set_limit('manager', 'ev', pg_temp.limit_is('ev') - 1)->>'msg' ~ 'so the limit cannot be'
    and pg_temp.ok(pg_temp.set_limit('manager', 'ev', pg_temp.limit_is('ev') + 1)), 'I5 with more held than there are places, the limit may go up, not down');
select pg_temp.check(pg_temp.denied(pg_temp.places('customer', 'ev')) and pg_temp.denied(pg_temp.places('anon', 'ev')) and pg_temp.denied(pg_temp.places('left', 'ev')) and pg_temp.denied(pg_temp.set_limit('staff', 'ev', 50)), 'I6 who may read the places and set the limit is as it was');

-- ═════ J Who may, and what is left ═════
select pg_temp.check(not has_function_privilege('anon', f, 'execute') and not has_function_privilege('authenticated', f, 'execute') and has_function_privilege('service_role', f, 'execute'), 'J1 the server''s own: ' || f)
  from unnest(array['public.event_vip_held(uuid,uuid)', 'public.event_vip_transfer_hold()', 'public.event_vip_count(uuid,uuid)', 'public.event_web_vip_transfer(uuid,jsonb)', 'public.trg_event_vip_limit()']) f;
select pg_temp.check(not has_column_privilege('authenticated', 'public.event_vip_orders', c, 'select') and not has_column_privilege('anon', 'public.event_vip_orders', c, 'select'), 'J1 no login reads ' || c) from unnest(array['vip_held_until', 'money_confirmed_at']) c;
select pg_temp.check(pg_temp.denied(pg_temp.make('staff', 'i3')) and pg_temp.denied(pg_temp.make('elsewhere', 'i3')) and pg_temp.denied(pg_temp.arrived('anon', 'i3', 9400)) and pg_temp.denied(pg_temp.arrived('admin', 'i3', 9000)) and (pg_temp.o('i3')).money_confirmed_at is null, 'J2 staff, another store''s Manager and nobody confirm no money; an Admin changes no amount');
select pg_temp.check((select (select count(*) from public.affiliate_whatsapp_outbox) || '/' || (select count(*) from public.auth_email_deliveries) || '/' || (select count(*) from public.affiliate_email_codes) || '/' || (select count(*) from net.http_request_queue)) = pg_temp.tx('messages'), 'J3 nothing was sent to anyone');
select pg_temp.check(not exists (select 1 from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref join public.invoices i on i.id = op.invoice_id where o.status = 'invoiced' and not o.is_test and i.total_amount <> op.amount_cents / 100.0)
    and not exists (select 1 from public.event_vip_orders o where o.status <> 'invoiced' and exists (select 1 from public.event_vip_order_people op where op.order_ref = o.id and op.invoice_id is not null)), 'J4 every website invoice is for what was paid for it, and an order that waits has none');
select pg_temp.check((select string_agg(x.name, ', ' order by x.name) from (select g.name from public.event_guests g where g.event_id = pg_temp.fx('ev') and g.status = 'registered' group by g.name, g.phone having count(*) > 1) x) is null, 'J5 nobody is on the list twice');

\o
select case when count(*) = 0 then 'ALL PASSED' else 'FAILED: ' || string_agg(msg, ' ;; ' order by n) end as vip_places_566 from failed;
do $$ begin if exists (select 1 from failed) then raise exception '% check(s) failed', (select count(*) from failed); end if; end $$;
