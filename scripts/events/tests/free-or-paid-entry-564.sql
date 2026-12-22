-- 564: any event's entry without VIP is free or paid, by a setting; and its website can take the fee at sign-up.
--   A the setting: who may, what it needs, the two tickets it makes, when the price stays
--   B paid at the counter, the website still free: nothing is different there
--   C the website takes the fee: the price is shown first, nobody is on the list before they paid
--   D the entry fee paid by HitPay: a Standard ticket for the days chosen, one invoice; no VIP place, gift or voucher
--   E VIP at sign-up, and a mixed order
--   F from Standard to VIP for the rest of the price: on the website, and by staff
--   G a change of mind before paying: the last choice counts
--   H someone waiting to be matched: paid first, then matched
--   I nobody pays twice: signed up twice, sold at the counter, on the list free, taken off the list
--   J VIP full, tickets off sale
--   K by transfer
--   L refunds: off the list, and paid again
--   M a test key; N the website's part switched off again; O who may see and do what; P no message, and nothing left over
-- Each statement is its own transaction, as each press in the app is. The same moment twice is free-or-paid-entry-race-564.sh.
-- It COMMITS what it makes (every person invented, ACMA's fictional +61 2 5550 phones): throwaway copy only, with 564 in.
--   psql -X -v throwaway=1 -f scripts/events/tests/free-or-paid-entry-564.sql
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
$$ select pg_temp.call(key, format('select public.correct_invoice(%L, %L::jsonb, %L::jsonb, %L, %L)', pg_temp.fx(tag), items, '{}', 'FP564 correction', gen_random_uuid())) $$;
-- Cancel or refund as the app does it: staff ask, an Owner or Manager allows it, and any money is recorded as paid back.
create function pg_temp.cancel(key text, tag text, act text default 'cancel', lines jsonb default '[]') returns jsonb language plpgsql as
$$declare r jsonb; begin
  r := pg_temp.call('staff', format('select public.request_invoice_action_v2(%L, %L, %L::jsonb, %L, null, %L)', pg_temp.fx(tag), act, lines, 'FP564 cancel', gen_random_uuid()));
  if r ? 'err' then return r; end if;
  return pg_temp.call(key, format('select public.resolve_invoice_action_v2(%L, true, %L, %L, %L::jsonb, null, %L)', r->>'request_id', 'FP564 cancelled', r->'plan'->>'plan_hash', '[]',
    (select paid_amount > 0 from public.invoices where id = pg_temp.fx(tag))));
end$$;
create function pg_temp.plan_block(tag text, act text default 'cancel', lines jsonb default '[]') returns text language plpgsql as
$$declare v jsonb; begin
  perform set_config('request.jwt.claim.sub', pg_temp.fx('owner')::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  v := public.invoice_action_plan(pg_temp.fx(tag), act, lines);
  return (select string_agg((b->>'code') || ': ' || (b->>'message'), ' | ') from jsonb_array_elements(v->'blockers') b);
end$$;
create function pg_temp.reopen(key text, tag text) returns jsonb language sql as
$$ select pg_temp.call(key, format('select to_jsonb(public.reopen_invoice(%L, %L, %L))', pg_temp.fx(tag), 'FP564 reopen', gen_random_uuid())) $$;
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
      'phone', pg_temp.ph(ph + n::int - 1), 'email', coalesce(mail, 'fp564-' || lower(f) || '-' || lower(pg_temp.tx('sfx')) || '@example.com'), 'days', (select jsonb_agg(pg_temp.d(13 + x)) from unnest(days) x), 'vip', false) order by n)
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
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', 'fp564-payer@example.com', 'phone', null), 'livemode', key = 'live', 'checkout_opened_at', now() - ago) || pg_temp.buys(vips, entries))) $$;
create function pg_temp.uid(s text) returns text language sql as
$$ select substr(md5(s), 1, 8) || '-' || substr(md5(s), 9, 4) || '-4' || substr(md5(s), 14, 3) || '-a' || substr(md5(s), 18, 3) || '-' || substr(md5(s), 21, 12) $$;
create function pg_temp.paid(tag text, vips text[], entries text[], cents int, key text default 'live') returns jsonb language sql as
$$ select pg_temp.web(key, 'vip_paid', jsonb_build_object('payment', jsonb_build_object('order_id', pg_temp.bid('VIP', tag), 'provider', 'hitpay',
     'payment_request_id', pg_temp.uid('r' || tag || pg_temp.tx('sfx')), 'payment_id', pg_temp.uid('p' || tag || pg_temp.tx('sfx')), 'amount_cents', cents,
     'currency', 'SGD', 'livemode', key = 'live', 'paid_at', now(),
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', 'fp564-payer@example.com', 'phone', null)) || pg_temp.buys(vips, entries))) $$;
create function pg_temp.transfer(tag text, vips text[], entries text[], cents int, key text default 'live') returns jsonb language sql as
$$ select pg_temp.web(key, 'vip_transfer', jsonb_build_object('order', jsonb_build_object('order_id', pg_temp.bid('VIP', tag),
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', 'fp564-payer@example.com', 'phone', pg_temp.ph(8000 + length(tag))), 'method', 'paynow', 'reference', 'REF ' || tag,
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
create function pg_temp.close(key text, first text) returns jsonb language sql as $$ select pg_temp.call(key, format('select public.event_registration_close(%L, %L)', (pg_temp.person_of(first)).id, 'FP564 closed')) $$;
create function pg_temp.dismiss(key text, tag text, why text) returns jsonb language sql as $$ select pg_temp.call(key, format('select public.event_vip_order_dismiss(%L, %L, true)', (pg_temp.o(tag)).id, why)) $$;
create function pg_temp.closed_refunded(key text, tag text) returns jsonb language sql as $$ select pg_temp.call(key, format('select public.event_vip_order_close_refunded(%L, %L, true)', (pg_temp.o(tag)).id, 'FP564 refunded in HitPay')) $$;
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
  if to_regprocedure('public.event_entry_save(uuid,boolean,numeric,boolean)') is null then raise exception '564 is not in on this database'; end if;
  insert into tx values ('sfx', sfx), ('phbase', (floor(random() * 1500))::int::text);
  foreach k in array array['owner', 'manager', 'admin', 'staff', 'stock', 'elsewhere', 'left', 'customer'] loop
    u := gen_random_uuid();
    insert into auth.users(id, email) values (u, 'fp564-' || k || '-' || lower(sfx) || '@example.invalid');
    insert into fx values (k, u);
  end loop;
  insert into public.profiles(id, full_name, email, role, is_active)
  select f.v, 'FP564 ' || f.k, 'fp564-' || f.k || '-' || lower(sfx) || '@example.invalid',
         case f.k when 'stock' then 'inventory_manager' when 'elsewhere' then 'manager' when 'left' then 'owner' else f.k end::public.user_role, f.k <> 'left' from fx f where f.k <> 'customer';
  insert into public.app_settings(id) values (true) on conflict (id) do nothing;
  perform set_config('request.jwt.claim.sub', pg_temp.fx('owner')::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  insert into public.stores(name, code, country_code) values ('FP564 Hall ' || sfx, 'FP564H' || sfx, 'SG') returning id into st;
  insert into public.stores(name, code, country_code) values ('FP564 Shop ' || sfx, 'FP564S' || sfx, 'SG') returning id into st2;
  insert into fx values ('store', st), ('shop', st2);
  insert into public.user_store_assignments(user_id, store_id) select pg_temp.fx(q), st from unnest(array['manager', 'staff', 'stock', 'left']) q union all select pg_temp.fx('elsewhere'), st2;
  insert into public.payment_methods(name, is_active) values ('FP564 Cash ' || sfx, true) returning id into x; insert into fx values ('cash', x);
  foreach n in array array['HitPay (online)', 'PayNow', 'Bank Transfer'] loop
    x := null;
    select id into x from public.payment_methods where lower(btrim(name)) = lower(n) and deleted_at is null order by created_at limit 1;
    if x is null then insert into public.payment_methods(name, is_active) values (n, true) returning id into x; else update public.payment_methods set is_active = true where id = x; end if;
    pm := pm || x;
  end loop;
  insert into public.customer_source_options(label, is_active, requires_details, sort_order) values ('FP564 ' || sfx, true, true, 9999) returning id into src;
  insert into public.vouchers(name, code, voucher_kind, qty_type, selling_price, is_active) values ('FP564 3-in-1 ' || sfx, 'FP5643IN1' || sfx, 'normal', 'unlimited', 216, true) returning id into v1;
  insert into public.voucher_store_prices(voucher_id, store_id, selling_price, available_at_store) values (v1, st, 216, true);
  insert into fx values ('three', v1);
  -- The seminar with the limit (three days, VIP covers all; one free day too), another seminar, and one with no website.
  e := public.event_save(jsonb_build_object('name', 'FP564 Winter ' || sfx, 'daily_start', '10:00', 'daily_end', '19:00',
    'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(14)), jsonb_build_object('day', pg_temp.d(15)), jsonb_build_object('day', pg_temp.d(16))), 'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', '3 Days', 'days_count', 3, 'price', 94))));
  insert into fx values ('ev', e);
  insert into fx select 'vip', id from public.event_ticket_options where event_id = e;
  insert into public.products(name, sku, product_type) values ('FP564 Socks', 'FP564-S-' || sfx, 'own') returning id into x; insert into fx values ('socks', x);
  insert into public.store_inventory(store_id, product_id, current_qty) values (st, x, 5);
  perform public.event_web_settings_save(e, jsonb_build_object('code', 'FP564-' || sfx, 'mode', 'live', 'venue', null, 'store_id', st, 'acting_profile_id', pg_temp.fx('owner'),
    'vip_option_id', pg_temp.fx('vip'), 'vip_voucher_ids', jsonb_build_array(v1), 'gift_product_ids', jsonb_build_array(pg_temp.fx('socks')), 'hitpay_payment_method_id', pm[1],
    'paynow_payment_method_id', pm[2], 'bank_payment_method_id', pm[3], 'source_option_id', src, 'source_details', 'FP564 (website)', 'sync_url', null));
  insert into tx values ('code', 'FP564-' || sfx);
  foreach k in array array['live', 'test'] loop
    r := public.event_web_key_create(e, k, 'FP564 ' || k);
    insert into tx values ('hash:' || k, encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
  end loop;
  e := public.event_save(jsonb_build_object('name', 'FP564 Autumn ' || sfx, 'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(0)), jsonb_build_object('day', pg_temp.d(1))), 'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', '2 Day', 'days_count', 2, 'price', 94))));
  insert into fx values ('other', e); insert into fx select 'other_vip', id from public.event_ticket_options where event_id = e;
  insert into public.customers(full_name, phone) values ('Vlimit Buyer', pg_temp.ph(1)) returning id into x; insert into fx values ('buyer', x);
  insert into public.customers(full_name, phone) values ('Ana Vlimit', pg_temp.ph(2)) returning id into x; insert into fx values ('ana', x);
  insert into public.customers(full_name, phone) values ('Ana Vlimit', pg_temp.ph(3)) returning id into x; insert into fx values ('ana_other', x);
  -- 526's and 555's website flows ask for no more here; the message tables as they are now:
  insert into tx values ('messages', (select (select count(*) from public.affiliate_whatsapp_outbox) || '/' || (select count(*) from public.auth_email_deliveries) || '/' || (select count(*) from public.affiliate_email_codes)
                                            || '/' || (select count(*) from net.http_request_queue)));
end $$;


-- ═════ A The setting ═════
select pg_temp.check(pg_temp.entry('owner') @> '{"paid_entry": false, "website": false, "can_set": true, "set_problem": null, "vip_price": 94, "unpaid": []}', 'A1 an event starts with free entry; its page can offer the setting');
select pg_temp.check((pg_temp.entry('staff')->>'can_set') = 'false' and pg_temp.denied(pg_temp.setting('staff', true, 10)) and pg_temp.denied(pg_temp.setting('stock', true, 10))
    and pg_temp.denied(pg_temp.setting('elsewhere', true, 10)) and pg_temp.denied(pg_temp.setting('left', true, 10)) and pg_temp.denied(pg_temp.setting('customer', true, 10)) and pg_temp.denied(pg_temp.setting('anon', true, 10)),
  'A2 not by staff, an Inventory Manager, another store''s Manager, someone who left, a customer or nobody');
select pg_temp.check(pg_temp.entry('owner', 'other')->>'set_problem' like 'Choose the event''s VIP ticket on its Website tab first%' and pg_temp.setting('owner', true, 10, false, 'other')->>'msg' like 'Choose the event''s VIP ticket%'
    and not exists (select 1 from public.event_paid_entry where event_id = pg_temp.fx('other')), 'A3 an event without a VIP ticket on its Website tab cannot have paid entry yet, and is told why');
select pg_temp.check(pg_temp.setting('manager', true, null)->>'msg' like 'Give the entry price%' and pg_temp.setting('manager', true, 0)->>'msg' like 'Give the entry price%' and pg_temp.setting('manager', true, 10.005)->>'msg' like 'Give the entry price%'
    and pg_temp.setting('manager', true, -1)->>'msg' like 'Give the entry price%' and pg_temp.setting('manager', true, 94)->>'msg' = 'The entry price must be less than the VIP price (S$94).', 'A4 a price: more than nothing, in cents, below VIP');
select pg_temp.check(pg_temp.setting('manager', false) @> '{"paid_entry": false}' and not exists (select 1 from public.event_paid_entry where event_id = pg_temp.fx('ev')), 'A5 free made free: nothing happens');
select pg_temp.check(pg_temp.setting('manager', true, 12.5) @> '{"paid_entry": true, "website": false}', 'A6 a Manager of the event''s store makes entry paid');
insert into fx select case name when 'Standard' then 'std' else 'up' end, id from public.event_ticket_options where event_id = pg_temp.fx('ev') and name in ('Standard', 'VIP upgrade');
select pg_temp.check((select string_agg(name || ' ' || price || ' ' || days_count || ' ' || is_active, ', ' order by sort_order) from public.event_ticket_options where event_id = pg_temp.fx('ev')) = '3 Days 94.00 3 true, Standard 12.50 3 true, VIP upgrade 81.50 3 true',
  'A6 its two tickets are made: every day, the upgrade at the rest of the VIP price');
select pg_temp.check((select string_agg(reason, '; ' order by created_at) from public.audit_logs where record_id = pg_temp.fx('ev') and action = 'event_changed' and reason like 'Entry%') = 'Entry without VIP: S$12.50, taken at the counter', 'A7 it is in the audit log');
select pg_temp.check(pg_temp.ok(pg_temp.setting('admin', true, 10)) and pg_temp.tickets() = '3 Days 94.00 on, Standard 10.00 on, VIP upgrade 84.00 on', 'A8 the price changed while nobody has a ticket');
select pg_temp.check(pg_temp.ok(pg_temp.setting('owner', false)) and pg_temp.entry('owner') @> '{"paid_entry": false}' and pg_temp.tickets() = '3 Days 94.00 on, Standard 10.00 off, VIP upgrade 84.00 off',
  'A9 back to free: the two tickets are off sale');
select pg_temp.check(pg_temp.ok(pg_temp.setting('manager', true, 10)) and pg_temp.tickets() = '3 Days 94.00 on, Standard 10.00 on, VIP upgrade 84.00 on' and pg_temp.val(format('select standard_option_id || ''/'' || upgrade_option_id from public.event_paid_entry where event_id = %L', pg_temp.fx('ev'))) = pg_temp.fx('std') || '/' || pg_temp.fx('up'), 'A9 and paid again: the same two tickets, on sale');

-- ═════ B At the counter only ═════
select pg_temp.check(pg_temp.web('live', 'event_info', '{}') @> '{"event": {"entry": null, "closed_reason": null, "vip": {"price_cents": 9400}}}', 'B1 the website is told of no entry fee');
select pg_temp.check((select v @> '{"status": "registered", "people": [{"already_registered": false, "vip": "none", "entry": "free"}]}' from pg_temp.reg('live', array['Fay'], 10, null) v) and pg_temp.listed('Fay Vlimit') = 1, 'B2 it signs people up free, on the list at once');
select pg_temp.check(pg_temp.page('Fay') = 'free none vip:9400', 'B3 their page: free, VIP at its full price');
select pg_temp.check(pg_temp.sold('c_cleo', 'std', jsonb_build_array(pg_temp.person('Cleo Vlimit', 11, days => '{2}'))) and pg_temp.money('c_cleo') = 'paid/10.00/10.00', 'B4 the counter sells the Standard ticket');
select pg_temp.check(pg_temp.setting('owner', true, 12)->>'msg' like '1 person already has a "Standard" or "VIP upgrade" ticket%' and pg_temp.setting('owner', false)->>'msg' like '1 person already has%'
    and (select price from public.event_ticket_options where id = pg_temp.fx('std')) = 10, 'B5 now the price stays, and so does paid entry');
select pg_temp.check((select v @> '{"status": "registered", "people": [{"entry": "free"}]}' from pg_temp.reg('live', array['Gus'], 12, 0) v) and pg_temp.ok(pg_temp.call('manager', format('select public.event_set_guest_cancelled(%L, true, %L)', (pg_temp.person_of('Gus')).free_guest_id, 'FP564 not coming'))) and pg_temp.listed('Gus Vlimit') = 0, 'B6 a free sign-up taken off the list');
select pg_temp.check((select v @> '{"status": "registered", "people": [{"already_registered": true, "person_id": null, "upgrade_token": null, "entry": null}]}' from pg_temp.reg('live', array['Gus'], 12, null, id => 'gus2') v) and (pg_temp.person_of('Gus')).signed_up_again_at is not null, 'B6 signing up again they wait for staff, as before');

-- ═════ C The website takes the fee ═════
select pg_temp.check(pg_temp.setting('manager', true, 10, true) @> '{"paid_entry": true, "website": true}' and pg_temp.web('live', 'event_info', '{}') @> '{"event": {"closed_reason": null, "entry": {"price_cents": 1000, "currency": "SGD", "vip_upgrade_price_cents": 8400}}}',
  'C1 switched on (also with tickets sold): the website is told the price');
select pg_temp.check((select reason from public.audit_logs where record_id = pg_temp.fx('ev') and action = 'event_changed' order by created_at desc limit 1) = 'Entry without VIP: S$10, taken on the website at sign-up', 'C1 in the audit log');
select pg_temp.check((select v = '{"ok": true, "test": false, "status": "price_changed", "entry_price_cents": 1000}' from pg_temp.reg('live', array['Hana', 'Hiro'], 20, null) v) and (select v @> '{"status": "price_changed"}' from pg_temp.reg('live', array['Hana', 'Hiro'], 20, 999) v)
    and not exists (select 1 from public.event_registrations where registration_id = pg_temp.bid('REG', 'liveHana')) and not exists (select 1 from public.customers where full_name = 'Hana Vlimit'), 'C2 a form that showed no price, or a lower one, is told the price first; nothing is kept');
select pg_temp.check((select v @> '{"status": "registered", "people": [{"position": 1, "already_registered": false, "vip": "none", "entry": "unpaid"}, {"position": 2, "entry": "unpaid"}]}' and v->'people'->0->>'upgrade_token' is not null from pg_temp.reg('live', array['Hana', 'Hiro'], 20, 1000, '{1,3}') v),
  'C3 sent again with the price, the same form signs both up: to be paid');
select pg_temp.check(pg_temp.listed('Hana Vlimit') + pg_temp.listed('Hiro Vlimit') = 0 and (pg_temp.person_of('Hana')).free_guest_id is null and (pg_temp.person_of('Hana')).customer_id is not null, 'C4 neither is on the guest list; the team knows them');
select pg_temp.check(pg_temp.page('Hana') = 'unpaid none entry:1000 vip:9400' and pg_temp.unpaid('Hana Vlimit') = 'unpaid/2' and pg_temp.unpaid('Hiro Vlimit') = 'unpaid/2', 'C5 their page offers the entry fee or VIP; the event''s page lists them as not paid');
select pg_temp.check(pg_temp.web('live', 'person', jsonb_build_object('upgrade_token', pg_temp.tx('t:Hana'))) @> '{"group": [{"first_name": "Hiro", "entry": "unpaid", "can_pay_entry": true, "entry_price_cents": 1000, "vip_price_cents": 9400}], "planning_open": false, "vip_price_cents": 9400}', 'C5 and whoever signed up with them');
select pg_temp.check((pg_temp.web('live', 'planning_answers', jsonb_build_object('planning', jsonb_build_object('submitted_at', now(), 'people', jsonb_build_array(jsonb_build_object('upgrade_token', pg_temp.tx('t:Hana'), 'version', 0,
    'answers', '{"food": "vegan"}'::jsonb))))))->'people'->0 @> '{"status": "refused", "reason": "person_cancelled"}', 'C6 planning answers wait until they are on the list');
select pg_temp.check(pg_temp.row_of(pg_temp.sync(), 'Hana Vlimit') = 'website/unpaid/unpaid/none/2' and pg_temp.row_of(pg_temp.sync(), 'Fay Vlimit') = 'website/registered/free/none/1' and pg_temp.row_of(pg_temp.sync(), 'Cleo Vlimit') = 'counter/registered/paid/none/1/E',
  'C7 the team''s sheet: unpaid, free, and a ticket from the counter');
select pg_temp.check(pg_temp.page('Fay') = 'free none vip:9400' and pg_temp.listed('Fay Vlimit') = 1 and (select v @> '{"people": [{"already_registered": true, "person_id": null, "upgrade_token": null, "entry": null}]}' from pg_temp.reg('live', array['Fay'], 10, 1000, id => 'fay2') v) and pg_temp.unpaid('Fay Vlimit') is null,
  'C8 who signed up free stays on the list, free, and is not asked to pay');
select pg_temp.check((select v @> '{"people": [{"already_registered": true, "person_id": null, "entry": null}]}' from pg_temp.reg('live', array['Cleo'], 11, 1000) v), 'C9 who has a ticket from the counter is registered already');

-- ═════ D The entry fee, by HitPay ═════
select pg_temp.put('n', pg_temp.n('ev'));
select pg_temp.check((select v @> '{"status": "ok", "unit_price_cents": 9400, "total_cents": 1000, "people": [{"first_name": "Hana", "ticket": "standard", "price_cents": 1000}]}' from pg_temp.checkout('hana', '{}', array['Hana']) v) and pg_temp.page('Hana') = 'pending none payment_waiting' and pg_temp.unpaid('Hana Vlimit') = 'pending/2'
    and pg_temp.n('ev') = pg_temp.tx('n'), 'D1 a checkout for S$10; no VIP place is held');
select pg_temp.check((select v @> '{"status": "invoiced", "reason": null, "people": [{"ticket": "standard", "price_cents": 1000, "vip": "none", "entry": "paid"}]}' and v->'people'->0->>'invoice_no' is not null from pg_temp.paid('hana', '{}', array['Hana'], 1000) v), 'D2 paid: invoiced at once');
select pg_temp.invoice_as('hana', 'Hana', 'i_hana');
select pg_temp.check(pg_temp.money('i_hana') = 'paid/10.00/10.00' and (select count(*) = 1 and bool_and(line_kind = 'event_ticket' and event_ticket_option_id = pg_temp.fx('std') and quantity = 1) from public.invoice_items where invoice_id = pg_temp.fx('i_hana'))
    and (select notes like 'Website entry · VIP-%' from public.invoices where id = pg_temp.fx('i_hana')) and (select customer_id from public.invoices where id = pg_temp.fx('i_hana')) = (pg_temp.person_of('Hana')).customer_id, 'D3 one invoice of S$10 in their name: the ticket alone, no voucher');
select pg_temp.check(pg_temp.listed('Hana Vlimit') = 1 and pg_temp.g((pg_temp.person_of('Hana')).free_guest_id) = 'registered 1,3' and (select notes like 'Website · REG-%1 of 2' from public.event_guests where id = (pg_temp.person_of('Hana')).free_guest_id), 'D4 on the list once, for the days they chose');
select pg_temp.check(pg_temp.page('Hana') = 'paid none vip:8400' and pg_temp.unpaid('Hana Vlimit') is null and pg_temp.unpaid('Hiro Vlimit') = 'unpaid/2' and pg_temp.n('ev') = pg_temp.tx('n'), 'D5 their page offers the rest of VIP; the other one still has to pay');
select pg_temp.check((select v @> '{"people": [{"already_registered": true, "upgrade_token": null, "entry": null}]}' from pg_temp.reg('live', array['Hana'], 20, 1000, '{2}', id => 'hana2') v) and pg_temp.g((pg_temp.person_of('Hana')).free_guest_id) = 'registered 1,2,3', 'D6 signing up again: registered already, and the day is added, with nothing to pay');
select pg_temp.check((select v @> '{"status": "refused", "reason": "nothing_to_pay"}' from pg_temp.checkout('hana_more', '{}', array['Hana']) v) and (pg_temp.o('hana_more')).id is null and (select v @> '{"status": "invoiced"}' from pg_temp.paid('hana', '{}', array['Hana'], 1000) v) and pg_temp.invoices_of('hana') = 1, 'D7 no second fee; the same payment told twice is one invoice');
select pg_temp.check(pg_temp.web('live', 'planning_answers', jsonb_build_object('planning', jsonb_build_object('submitted_at', now(), 'people', jsonb_build_array(jsonb_build_object('upgrade_token', pg_temp.tx('t:Hana'), 'version', 0, 'answers', pg_temp.food('vegan'))))))->'people'->0 @> '{"status": "saved"}',
  'D8 on the list, their planning answers are kept');
select pg_temp.check(pg_temp.row_of(pg_temp.sync(), 'Hana Vlimit') = 'website/registered/paid/none/3/E/HitPay' and (select x @> '{"status": "invoiced", "amount_cents": 1000, "people": [{"ticket": "standard", "price_cents": 1000}]}' from jsonb_array_elements(pg_temp.sync()->'vip_orders') x where x->>'order_id' = pg_temp.bid('VIP', 'hana')), 'D9 the sheet: paid, with its invoice');
select pg_temp.check((select (g->>'vip') || '/' || (g->>'vip_waiting' is null)::text || '/' || (g->>'vip_link_ready') from jsonb_array_elements(pg_temp.extras()->'guests') g where g->>'guest_id' = (pg_temp.person_of('Hana')).free_guest_id::text) = 'none/true/true'
    and (select o->>'status' || ' ' || (o->'people'->0->>'ticket') || ' ' || (o->'people'->0->>'amount') from jsonb_array_elements(pg_temp.orders()) o where o->>'order_id' = pg_temp.bid('VIP', 'hana')) = 'invoiced standard 10.0000000000000000', 'D10 the event''s page: a guest, not VIP; the order says what it bought');
select pg_temp.check(pg_temp.ok(pg_temp.set_days('staff', (pg_temp.person_of('Hana')).free_guest_id, '{2}')) and pg_temp.g((pg_temp.person_of('Hana')).free_guest_id) = 'registered 2', 'D11 staff change their days as any Standard guest''s');

-- ═════ E VIP at sign-up, and a mixed order ═════
select pg_temp.check((select v @> '{"status": "registered"}' from pg_temp.reg('live', array['Ida', 'Ivo', 'Ima'], 30, 1000, '{2}') v), 'E1 three on one form');
select pg_temp.check((select v @> '{"status": "ok", "unit_price_cents": 9400, "total_cents": 11400, "people": [{"first_name": "Ivo", "ticket": "vip", "price_cents": 9400}, {"first_name": "Ida", "ticket": "standard", "price_cents": 1000}, {"first_name": "Ima", "ticket": "standard", "price_cents": 1000}]}'
    from pg_temp.checkout('mix', array['Ivo'], array['Ida', 'Ima']) v) and pg_temp.page('Ivo') = 'pending pending payment_waiting' and pg_temp.n('ev') = '0/0/1', 'E2 one payment of S$114: one VIP, two Standard; one VIP place is held');
select pg_temp.check((select v @> '{"status": "needs_review", "reason": null}' and v->>'review_reason' = 'HitPay charged S$104.00, but 1 × VIP, 2 × Standard costs S$114.00' from pg_temp.paid('mix', array['Ivo'], array['Ida', 'Ima'], 10400) v) and pg_temp.listed('Ida Vlimit') = 0, 'E3 another amount than the tickets cost waits for a Manager, who is told both');
select pg_temp.check((pg_temp.call('manager', format('select public.event_vip_order_invoice(%L)', (pg_temp.o('mix')).id)))::text like '%S$114.00 but S$104.00 was paid%' and pg_temp.invoices_of('mix') = 0, 'E3 and nothing is invoiced for it');
select pg_temp.check((select v @> '{"status": "registered"}' from pg_temp.reg('live', array['Jan', 'Joy', 'Jun'], 40, 1000, '{2}') v) and pg_temp.checkout('mix2', array['Joy'], array['Jan', 'Jun']) @> '{"total_cents": 11400}' and pg_temp.paid('mix2', array['Joy'], array['Jan', 'Jun'], 11400) @> '{"status": "invoiced"}'
    and pg_temp.bought('mix2') = 'vip 9400 paid/94.00/94.00, standard 1000 paid/10.00/10.00, standard 1000 paid/10.00/10.00', 'E4 the right amount: one invoice each');
select pg_temp.invoice_as('mix2', 'Joy', 'i_joy'); select pg_temp.invoice_as('mix2', 'Jan', 'i_jan');
select pg_temp.check((select string_agg(line_kind::text || ' ' || quantity || ' ' || line_total, ', ' order by line_kind::text) from public.invoice_items where invoice_id = pg_temp.fx('i_joy')) = 'event_ticket 1 94.00, voucher 1 0.00' and (select count(*) from public.invoice_items where invoice_id = pg_temp.fx('i_jan')) = 1
    and (select notes like 'Website VIP · %' from public.invoices where id = pg_temp.fx('i_joy')), 'E5 the VIP voucher is on the VIP invoice alone');
select pg_temp.check(pg_temp.page('Joy') = 'paid paid already_vip' and pg_temp.g((pg_temp.person_of('Joy')).vip_guest_id) = 'registered 1,2,3' and (pg_temp.person_of('Joy')).free_guest_id is null and pg_temp.listed('Joy Vlimit') = 1 and pg_temp.page('Jun') = 'paid none vip:8400' and pg_temp.n('ev') = '1/2/2',
  'E6 VIP for every day and one VIP place; the others Standard for their day');
select pg_temp.check(pg_temp.row_of(pg_temp.sync(), 'Joy Vlimit') = 'website/registered/paid/paid/3/V/HitPay' and pg_temp.row_of(pg_temp.sync(), 'Jan Vlimit') = 'website/registered/paid/none/1/E/HitPay', 'E7 the sheet knows them apart');
select pg_temp.check((select v @> '{"status": "refused", "reason": "nothing_to_pay"}' from pg_temp.checkout('joy_std', '{}', array['Joy']) v) and (select v @> '{"status": "refused", "reason": "already_vip"}' from pg_temp.checkout('joy_vip', array['Joy']) v), 'E8 VIP pays nothing more');

-- ═════ F From Standard to VIP ═════
select pg_temp.check((select v @> '{"status": "ok", "unit_price_cents": 9400, "total_cents": 8400, "people": [{"first_name": "Jan", "ticket": "upgrade", "price_cents": 8400}]}' from pg_temp.checkout('jan_up', array['Jan']) v) and pg_temp.page('Jan') = 'paid pending payment_waiting', 'F1 after the entry fee, VIP is the rest: S$84');
select pg_temp.check(pg_temp.paid('jan_up', array['Jan'], null, 8400) @> '{"status": "invoiced", "people": [{"ticket": "upgrade", "price_cents": 8400, "vip": "paid", "entry": "paid"}]}' and pg_temp.bought('jan_up') = 'upgrade 8400 paid/84.00/84.00' and pg_temp.listed('Jan Vlimit') = 1
    and pg_temp.g((pg_temp.person_of('Jan')).vip_guest_id) = 'registered 1,2,3' and pg_temp.g((pg_temp.person_of('Jan')).free_guest_id) = 'cancelled (Upgraded to VIP) 2', 'F2 paid: VIP for every day, once on the list; the Standard record is put aside');
select pg_temp.invoice_as('jan_up', 'Jan', 'i_jan_up');
select pg_temp.check((select string_agg(line_kind::text, ',' order by line_kind::text) from public.invoice_items where invoice_id = pg_temp.fx('i_jan_up')) = 'event_ticket,voucher' and (select notes like 'Website VIP · %' from public.invoices where id = pg_temp.fx('i_jan_up')) and pg_temp.page('Jan') = 'paid paid already_vip', 'F3 with the VIP voucher');
select pg_temp.check(pg_temp.row_of(pg_temp.sync(), 'Jan Vlimit') = 'website/registered/paid/paid/3/E/HitPay/V/HitPay', 'F3 the sheet has both invoices on their one row');
select pg_temp.check(pg_temp.ok(pg_temp.cancel('manager', 'i_jan_up', 'refund_full')) and pg_temp.page('Jan') = 'paid refunded vip:8400' and pg_temp.g((pg_temp.person_of('Jan')).free_guest_id) = 'registered 2' and pg_temp.listed('Jan Vlimit') = 1, 'F4 the upgrade refunded: Standard again, for their day, and VIP is offered at S$84 again');
select pg_temp.check((select v @> '{"status": "ok", "total_cents": 8400}' from pg_temp.checkout('jan_up2', array['Jan']) v) and pg_temp.paid('jan_up2', array['Jan'], null, 8400) @> '{"status": "invoiced"}' and pg_temp.listed('Jan Vlimit') = 1 and pg_temp.page('Jan') = 'paid paid already_vip', 'F5 and bought again');
-- By staff, for someone who paid the fee online.
select pg_temp.check(pg_temp.sold('up_jun', 'up', jsonb_build_array(pg_temp.person('Jun Vlimit', 42, up => (pg_temp.person_of('Jun')).free_guest_id))) and pg_temp.money('up_jun') = 'paid/84.00/84.00' and pg_temp.page('Jun') = 'paid paid already_vip' and (pg_temp.person_of('Jun')).vip_guest_id = pg_temp.guest('up_jun', 'Jun Vlimit') and pg_temp.listed('Jun Vlimit') = 1,
  'F6 staff sell the S$84 upgrade to someone who paid the fee online: their page knows');
select pg_temp.check(pg_temp.row_of(pg_temp.sync(), 'Jun Vlimit') = 'website/registered/paid/paid/3/E/HitPay/V' and (select v @> '{"status": "refused", "reason": "already_vip"}' from pg_temp.checkout('jun_vip', array['Jun']) v)
    and (select count(*) from jsonb_array_elements(pg_temp.extras()->'vip_doubles')) = 0 and (select g->>'vip' || '/' || (g->>'vip_invoice_no' = (select invoice_no from public.invoices where id = pg_temp.fx('up_jun')))::text from jsonb_array_elements(pg_temp.extras()->'guests') g where g->>'guest_id' = pg_temp.guest('up_jun', 'Jun Vlimit')::text) = 'paid/true', 'F6 and so do the sheet and the guest list; no second VIP');
select pg_temp.check(pg_temp.ok(pg_temp.cancel('manager', 'up_jun', 'refund_full')) and pg_temp.page('Jun') = 'paid refunded vip:8400' and pg_temp.listed('Jun Vlimit') = 1, 'F7 refunded: Standard again');
select pg_temp.check(pg_temp.reg('live', array['Kay'], 50) @> '{"status": "registered"}' and pg_temp.checkout('kay', '{}', array['Kay']) @> '{"status": "ok"}' and pg_temp.paid('kay', '{}', array['Kay'], 1000) @> '{"status": "invoiced"}' and pg_temp.ok(pg_temp.check_in((pg_temp.person_of('Kay')).free_guest_id, 1)), 'F8 paid, and checked in');
select pg_temp.check(pg_temp.checkout('kay_up', array['Kay']) @> '{"total_cents": 8400}' and pg_temp.paid('kay_up', array['Kay'], null, 8400) @> '{"status": "invoiced"}' and pg_temp.g((pg_temp.person_of('Kay')).vip_guest_id) = 'registered 1*,2,3', 'F8 an upgrade online keeps the check-in');

-- ═════ G A change of mind ═════
select pg_temp.check(pg_temp.reg('live', array['Lea', 'Leo'], 60, 1000, '{1}') @> '{"status": "registered"}' and pg_temp.checkout('lea_a', '{}', array['Lea', 'Leo']) @> '{"total_cents": 2000}', 'G1 two Standard, the checkout open');
select pg_temp.check((select v @> '{"status": "ok", "total_cents": 10400}' from pg_temp.checkout('lea_b', array['Lea'], array['Leo']) v) and (pg_temp.o('lea_a')).status = 'dismissed' and (pg_temp.o('lea_a')).review_reason = 'Checkout closed: replaced by ' || pg_temp.bid('VIP', 'lea_b') and (pg_temp.o('lea_b')).status = 'pending',
  'G2 one becomes VIP before paying: the new checkout takes the place of the open one');
select pg_temp.check((select count(*) = 1 and bool_and(reason = 'Replaced by ' || pg_temp.bid('VIP', 'lea_b')) from public.audit_logs where record_id = (pg_temp.o('lea_a')).id and action = 'event_vip_checkout_closed'), 'G2 in the audit log');
select pg_temp.check((select v @> '{"status": "ok", "total_cents": 2000, "people": [{"ticket": "standard"}, {"ticket": "standard"}]}' from pg_temp.checkout('lea_a', '{}', array['Lea', 'Leo']) v) and (pg_temp.o('lea_a')).status = 'pending' and (pg_temp.o('lea_a')).review_reason is null and (pg_temp.o('lea_b')).status = 'dismissed', 'G3 back to the first choice, by its own order: it is open again, the other closed');
select pg_temp.check((select v @> '{"status": "ok", "total_cents": 2000}' from pg_temp.checkout('lea_a', '{}', array['Lea', 'Leo']) v) and (select count(*) from public.event_vip_order_people where order_ref = (pg_temp.o('lea_a')).id) = 2, 'G3 asked twice: one answer');
select pg_temp.check((select v @> '{"status": "refused", "reason": "id_reused"}' from pg_temp.checkout('lea_a', array['Lea'], array['Leo']) v) and (pg_temp.o('lea_a')).status = 'pending', 'G4 the same order for other tickets is refused');
select pg_temp.check((select v @> '{"status": "refused", "reason": "payment_waiting"}' from pg_temp.checkout('lea_c', '{}', array['Lea']) v) and (pg_temp.o('lea_a')).status = 'pending' and (pg_temp.o('lea_c')).id is null, 'G5 a checkout that someone else is on is not replaced: a payment is waiting');
select pg_temp.check((select v @> '{"status": "needs_review", "reason": null}' and v->>'review_reason' like 'The checkout was closed before HitPay reported this payment: refund it in HitPay%what it bought%' from pg_temp.paid('lea_b', array['Lea'], array['Leo'], 10400) v) and pg_temp.listed('Lea Vlimit') = 0, 'G6 money for the closed one after all waits for a Manager');
select pg_temp.check(pg_temp.paid('lea_a', '{}', array['Lea', 'Leo'], 2000) @> '{"status": "needs_review"}' and (pg_temp.o('lea_a')).review_reason like '%another payment waiting%' and pg_temp.listed('Lea Vlimit') = 0, 'G7 with two payments there, staff decide which stands');
select pg_temp.check(pg_temp.ok(pg_temp.closed_refunded('manager', 'lea_b')) and pg_temp.make('manager', 'lea_a') @> '{"status": "invoiced"}' and pg_temp.listed('Lea Vlimit') = 1 and pg_temp.listed('Leo Vlimit') = 1 and pg_temp.page('Lea') = 'paid none vip:8400', 'G8 one refunded and set aside, the other is invoiced');
select pg_temp.check(pg_temp.reg('live', array['Mae'], 65) @> '{"status": "registered"}' and pg_temp.checkout('mae', '{}', array['Mae'], ago => '69 minutes') @> '{"status": "ok"}', 'G9 a checkout about to run out');
select pg_temp.run_out('mae');
select pg_temp.check(pg_temp.page('Mae') = 'unpaid none entry:1000 vip:9400' and (select v @> '{"status": "ok", "total_cents": 1000}' and (v->>'expires_at')::timestamptz > now() + interval '69 minutes' from pg_temp.checkout('mae', '{}', array['Mae']) v) and pg_temp.paid('mae', '{}', array['Mae'], 1000) @> '{"status": "invoiced"}', 'G9 run out, it is asked again by the same order, and paid');
select pg_temp.check((select v @> '{"status": "refused", "reason": "nothing_to_pay"}' from pg_temp.checkout('mae', '{}', array['Mae']) v), 'G10 an order paid already is not opened again');
select pg_temp.check(pg_temp.reg('live', array['Mia'], 66) @> '{"status": "registered"}' and pg_temp.checkout('mia', '{}', array['Mia']) @> '{"status": "ok"}' and pg_temp.transfer('mia_t', array['Mia'], '{}', 9400) @> '{"status": "recorded"}' and (pg_temp.o('mia')).status = 'dismissed' and pg_temp.page('Mia') = 'pending pending payment_waiting', 'G11 a transfer instead of HitPay, for VIP instead of Standard');

-- ═════ H Someone waiting to be matched ═════
do $$ declare x uuid; begin
  insert into public.customers(full_name, phone, email) values ('Nora Oldname', pg_temp.ph(70), 'fp564-nora@example.com') returning id into x; insert into fx values ('nora', x);
end $$;
select pg_temp.check(pg_temp.reg('live', array['Nadia'], 70) @> '{"status": "registered"}' and (pg_temp.person_of('Nadia')).match = 'held' and not exists (select 1 from jsonb_array_elements(pg_temp.extras()->'holds') h where h->>'full_name' = 'Nadia Vlimit') and pg_temp.unpaid('Nadia Vlimit') = 'unpaid/1', 'H1 another name on a customer''s phone: staff have nothing to match before a payment');
select pg_temp.check(pg_temp.checkout('nadia', '{}', array['Nadia']) @> '{"status": "ok"}' and pg_temp.paid('nadia', '{}', array['Nadia'], 1000) @> '{"status": "needs_review"}' and pg_temp.page('Nadia') = 'pending none payment_waiting' and pg_temp.unpaid('Nadia Vlimit') = 'pending/hitpay/1', 'H2 paid: the place is to be confirmed');
select pg_temp.check((select h @> '{"vip_payment": true, "payment_ticket": "standard", "on_list": false, "guest_id": null}' from jsonb_array_elements(pg_temp.extras()->'holds') h where h->>'full_name' = 'Nadia Vlimit') and (pg_temp.o('nadia')).review_reason is not null, 'H3 now under To match, with what was paid');
select pg_temp.check(pg_temp.close('manager', 'Nadia')->>'msg' like 'A payment for Nadia Vlimit is waiting%' and (pg_temp.person_of('Nadia')).match = 'held', 'H4 they cannot be closed while their money waits');
select pg_temp.check(pg_temp.ok(pg_temp.call('manager', format('select public.event_registration_create_customer(%L, null)', (pg_temp.person_of('Nadia')).id))) and pg_temp.bought('nadia') = 'standard 1000 paid/10.00/10.00' and pg_temp.listed('Nadia Vlimit') = 1 and pg_temp.page('Nadia') = 'paid none vip:8400', 'H5 matched: the invoice is made at once, and they are on the list');
select pg_temp.check(pg_temp.close('manager', 'Nadia')->>'msg' like 'Nadia Vlimit has a Standard ticket (%): cancel or refund its invoice instead.' and pg_temp.listed('Nadia Vlimit') = 1, 'H6 nor closed with a paid ticket');
select pg_temp.check(pg_temp.reg('live', array['Nils'], 71) @> '{"status": "registered"}' and pg_temp.close('staff', 'Nils') ? 'err' and pg_temp.ok(pg_temp.close('manager', 'Nils')) and pg_temp.page('Nils') = 'cancelled none cancelled' and pg_temp.unpaid('Nils Vlimit') is null, 'H7 one who has not paid can be closed by a Manager');

-- ═════ I Nobody pays twice ═════
select pg_temp.check(pg_temp.reg('live', array['Oda'], 80) @> '{"status": "registered"}' and pg_temp.putx('oda1', (pg_temp.person_of('Oda')).id) is not null and pg_temp.put('t:Oda1', pg_temp.tx('t:Oda')) is not null and (select v @> '{"people": [{"already_registered": false, "entry": "unpaid"}]}' from pg_temp.reg('live', array['Oda'], 80, 1000, '{2}', id => 'oda2') v)
    and (pg_temp.person_of('Oda')).id <> pg_temp.fx('oda1') and (pg_temp.person_of('Oda')).customer_id = (pg_temp.person_of('Oda1')).customer_id and pg_temp.unpaid('Oda Vlimit') = 'unpaid/1', 'I1 signed up twice without paying: the later sign-up is new, and the page lists them once');
select pg_temp.check((select count(*) from public.customers where full_name = 'Oda Vlimit') = 1, 'I1 one customer');
select pg_temp.check(pg_temp.checkout('oda', '{}', array['Oda']) @> '{"status": "ok"}' and pg_temp.checkout('oda1', '{}', array['Oda1']) @> '{"status": "ok"}' and pg_temp.paid('oda', '{}', array['Oda'], 1000) @> '{"status": "invoiced"}' and pg_temp.paid('oda1', '{}', array['Oda1'], 1000) @> '{"status": "needs_review"}'
    and (pg_temp.o('oda1')).review_reason = 'Person 1 on this order is on the guest list already (Standard ticket): refund the entry fee paid for them' and pg_temp.listed('Oda Vlimit') = 1, 'I2 both paid: one ticket, and the other payment waits to be refunded');
select pg_temp.check(pg_temp.page('Oda1') = 'free none other_record', 'I3 the older page sells nothing more while that waits (since 565 it says only that they are registered)');
select pg_temp.check(pg_temp.ok(pg_temp.closed_refunded('manager', 'oda1')) and pg_temp.page('Oda1') = 'free none other_record' and (select v @> '{"status": "refused", "reason": "nothing_to_pay"}' from pg_temp.checkout('oda1v', array['Oda1']) v), 'I3 refunded: still nothing to buy there');
select pg_temp.check((select count(*) from jsonb_array_elements(pg_temp.sync()->'people') x where x->>'name' = 'Oda Vlimit' and x->>'status' = 'registered') = 1, 'I4 one line in the sheet says registered');
select pg_temp.check(pg_temp.reg('live', array['Pia'], 81) @> '{"status": "registered"}' and pg_temp.sold('c_pia', 'std', jsonb_build_array(pg_temp.person('Pia Vlimit', 81))) and pg_temp.unpaid('Pia Vlimit') is null and pg_temp.page('Pia') = 'free none other_record' and (select v @> '{"status": "refused", "reason": "nothing_to_pay"}' from pg_temp.checkout('pia', '{}', array['Pia']) v),
  'I5 signed up online, then paid at the counter: nothing to pay online');
select pg_temp.check(pg_temp.reg('live', array['Pat'], 82) @> '{"status": "registered"}' and pg_temp.checkout('pat', '{}', array['Pat']) @> '{"status": "ok"}' and pg_temp.sold('c_pat', 'std', jsonb_build_array(pg_temp.person('Pat Vlimit', 82))) and pg_temp.paid('pat', '{}', array['Pat'], 1000) @> '{"status": "needs_review"}' and pg_temp.listed('Pat Vlimit') = 1,
  'I6 paid online while the counter sold them one: the money waits to be refunded');
select pg_temp.check((select v @> '{"people": [{"already_registered": true, "person_id": null, "upgrade_token": null, "entry": null}]}' from pg_temp.reg('live', array['Gus'], 12, 1000, '{1,2}', id => 'gus3') v) and pg_temp.listed('Gus Vlimit') = 0 and pg_temp.unpaid('Gus Vlimit') is null
    and (select v @> '{"status": "refused", "reason": "person_cancelled"}' from pg_temp.checkout('gus', '{}', array['Gus']) v) and (pg_temp.o('gus')).id is null,
  'I7 a free sign-up staff took off the list signs up again: they wait for staff, and pay nothing (565)');
select pg_temp.check(pg_temp.ok(pg_temp.call('manager', format('select public.event_set_guest_cancelled(%L, false, null)', (select g.id from public.event_guests g where g.event_id = pg_temp.fx('ev') and g.name = 'Gus Vlimit' and g.source = 'free')))) and pg_temp.listed('Gus Vlimit') = 1
    and pg_temp.page('Gus') = 'free none vip:9400' and pg_temp.page_days('Gus') = '1,2', 'I7 put back by staff they come free, on the days asked');
select pg_temp.check(jsonb_typeof(pg_temp.sell('staff', 'c_foc', 'std', jsonb_build_array(pg_temp.person('Quin Vlimit', 83)), null, '{"foc_quantity": 1, "foc_reason": "FP564 guest of the house"}')) = 'string' and (select v @> '{"people": [{"already_registered": true}]}' from pg_temp.reg('live', array['Quin'], 83) v), 'I8 let in free by FOC: registered already');
select pg_temp.check((select v @> '{"status": "ok", "total_cents": 9400, "people": [{"ticket": "vip"}]}' from pg_temp.checkout('fay', array['Fay']) v) and pg_temp.paid('fay', array['Fay'], '{}', 9400) @> '{"status": "invoiced"}' and pg_temp.listed('Fay Vlimit') = 1 and pg_temp.page('Fay') = 'paid paid already_vip', 'I9 who signed up free pays the full VIP price');
select pg_temp.check((select v @> '{"status": "refused", "reason": "person_not_found"}' from pg_temp.web('live', 'vip_checkout', jsonb_build_object('order', jsonb_build_object('order_id', pg_temp.bid('VIP', 'nobody'), 'upgrade_tokens', '[]'::jsonb, 'entry_tokens', jsonb_build_array(repeat('0', 64)),
     'payer', jsonb_build_object('name', 'Payer', 'email', 'fp564-payer@example.com', 'phone', null), 'livemode', true, 'checkout_opened_at', now()))) v), 'I10 a link that is nobody''s');
select pg_temp.check(pg_temp.reg('live', array['Ola'], 86, 1000, '{1}') @> '{"status": "registered"}' and pg_temp.put('t:Ola1', pg_temp.tx('t:Ola')) is not null and pg_temp.page_days('Ola1') = '1' and pg_temp.reg('live', array['Ola'], 86, 1000, '{2,3}', id => 'ola2') @> '{"status": "registered"}', 'I11 signed up again for other days');
select pg_temp.check(pg_temp.checkout('ola', '{}', array['Ola']) @> '{"status": "ok"}' and pg_temp.paid('ola', '{}', array['Ola'], 1000) @> '{"status": "invoiced"}' and pg_temp.page_days('Ola1') = '1' and pg_temp.page_days('Ola') = '2,3' and pg_temp.page('Ola1') = 'free none other_record',
  'I11 paid for: their page says the days of the ticket; the earlier sign-up''s says its own days, and that they are registered (565)');

-- ═════ J VIP full, tickets off sale ═════
select pg_temp.check(pg_temp.reg('live', array['Rae', 'Rex', 'Roy'], 90) @> '{"status": "registered"}' and pg_temp.checkout('rex', '{}', array['Rex']) @> '{"status": "ok"}' and pg_temp.ok(pg_temp.set_limit('manager', 'ev', (select people from public.event_vip_count(pg_temp.fx('ev'))))) and pg_temp.sale() = 'false', 'J1 VIP is full');
select pg_temp.check(pg_temp.page('Rae') = 'unpaid none entry:1000 vip_off_sale' and (select v @> '{"status": "refused", "reason": "vip_off_sale"}' from pg_temp.checkout('rae_v', array['Rae'], array['Roy']) v) and (pg_temp.o('rae_v')).id is null and (select v @> '{"status": "refused", "reason": "vip_off_sale"}' from pg_temp.checkout('rex_v', array['Rex']) v)
    and (pg_temp.o('rex')).status = 'pending', 'J2 the entry fee is still taken; a checkout with VIP in it is refused whole, and an open one stays');
select pg_temp.check(pg_temp.checkout('rae', '{}', array['Rae', 'Roy']) @> '{"status": "ok", "total_cents": 2000}' and pg_temp.paid('rae', '{}', array['Rae', 'Roy'], 2000) @> '{"status": "invoiced"}' and pg_temp.page('Rae') = 'paid none vip_off_sale', 'J3 Standard sells on, and offers no VIP');
select pg_temp.check(pg_temp.ok(pg_temp.set_limit('manager', 'ev', null)) and pg_temp.page('Rae') = 'paid none vip:8400', 'J4 with room again it does');
select pg_temp.check(pg_temp.ok(pg_temp.sale_of('std', false)) and pg_temp.web('live', 'event_info', '{}') @> '{"event": {"closed_reason": "off_sale", "registration_open": false, "vip": {"on_sale": true}, "entry": {"price_cents": 1000}}}' and pg_temp.reg('live', array['Sue'], 93) @> '{"status": "closed", "reason": "off_sale"}'
    and (select v @> '{"status": "refused", "reason": "entry_off_sale"}' from pg_temp.checkout('rex2', '{}', array['Rex']) v) and (pg_temp.o('rex')).status = 'pending', 'J5 the Standard ticket off sale: no sign-ups and no entry fee');
select pg_temp.check(pg_temp.checkout('rae_up', array['Rae']) @> '{"status": "ok", "total_cents": 8400}' and pg_temp.paid('rex', '{}', array['Rex'], 1000) @> '{"status": "invoiced"}', 'J6 VIP for who is on the list goes on, and a checkout opened before is honoured');
select pg_temp.check(pg_temp.ok(pg_temp.sale_of('std', true)) and pg_temp.ok(pg_temp.sale_of('up', false)) and pg_temp.page('Roy') = 'paid none vip_off_sale' and (select v @> '{"status": "refused", "reason": "vip_off_sale"}' from pg_temp.checkout('roy_up', array['Roy']) v) and pg_temp.reg('live', array['Sam'], 94) @> '{"status": "registered"}' and pg_temp.page('Sam') = 'unpaid none entry:1000 vip:9400' and pg_temp.ok(pg_temp.sale_of('up', true)),
  'J7 the upgrade off sale closes only itself');
select pg_temp.check((select string_agg(x, ' | ') from jsonb_array_elements_text(public.event_web_readiness(pg_temp.fx('ev'))->'warnings') x where x like '%entry%' or x like '%Standard%') is null, 'J8 nothing to warn about on the Website tab');

-- ═════ K By transfer ═════
select pg_temp.check((select v @> '{"status": "recorded", "reason": null, "people": [{"ticket": "standard", "price_cents": 1000, "entry": "pending"}]}' from pg_temp.transfer('sam', '{}', array['Sam'], 1000) v) and pg_temp.page('Sam') = 'pending none payment_waiting' and pg_temp.listed('Sam Vlimit') = 0 and pg_temp.unpaid('Sam Vlimit') = 'pending/paynow/1', 'K1 PayNow for the entry fee waits for a Manager');
select pg_temp.check((select v @> '{"people": [{"already_registered": true, "entry": null}]}' from pg_temp.reg('live', array['Sam'], 94, 1000, '{3}', id => 'sam2') v) and (select count(*) from public.event_registration_people where full_name = 'Sam Vlimit') = 1, 'K2 signing up again meanwhile: registered already, the day added');
select pg_temp.check(pg_temp.make('manager', 'sam') @> '{"status": "invoiced"}' and pg_temp.bought('sam') = 'standard 1000 paid/10.00/10.00' and pg_temp.g((pg_temp.person_of('Sam')).free_guest_id) = 'registered 1,3' and pg_temp.page('Sam') = 'paid none vip:8400', 'K3 confirmed: invoiced, on the list for both days');
select pg_temp.check(pg_temp.reg('live', array['Tea'], 95) @> '{"status": "registered"}' and pg_temp.transfer('tea', '{}', array['Tea'], 9400) @> '{"status": "needs_review"}' and (pg_temp.o('tea')).review_reason = 'S$94.00 was paid, but 1 × Standard costs S$10.00' and pg_temp.make('manager', 'tea')::text like '%would be S$10.00 but S$94.00 was paid%is not S$10.00 (1 × Standard)%' and pg_temp.ok(pg_temp.dismiss('manager', 'tea', 'FP564 never arrived')) and pg_temp.page('Tea') = 'unpaid none entry:1000 vip:9400',
  'K4 another amount: nothing is made; set aside, they can pay again');
select pg_temp.check(pg_temp.transfer('sam_up', array['Sam'], '{}', 8400) @> '{"status": "recorded", "people": [{"ticket": "upgrade", "price_cents": 8400, "vip": "pending", "entry": "paid"}]}' and pg_temp.make('manager', 'sam_up') @> '{"status": "invoiced"}' and pg_temp.page('Sam') = 'paid paid already_vip' and pg_temp.listed('Sam Vlimit') = 1, 'K5 the upgrade by PayNow');

-- ═════ L Refunds ═════
select pg_temp.check(pg_temp.ok(pg_temp.cancel('manager', 'i_hana', 'refund_full')) and pg_temp.listed('Hana Vlimit') = 0 and pg_temp.page('Hana') = 'unpaid none entry:1000 vip:9400' and pg_temp.unpaid('Hana Vlimit') = 'unpaid/3', 'L1 the entry fee refunded: off the list; they can pay again');
select pg_temp.check(pg_temp.row_of(pg_temp.sync(), 'Hana Vlimit') like 'website/unpaid/unpaid/none/%', 'L1 the sheet says so');
select pg_temp.check((select v @> '{"people": [{"already_registered": false, "entry": "unpaid"}]}' from pg_temp.reg('live', array['Hana'], 20, 1000, '{1}', id => 'hana3', mail => 'fp564-other@example.com') v), 'L2 or sign up again as new');
select pg_temp.check(pg_temp.ok(pg_temp.reopen('owner', 'i_hana')) is not null and pg_temp.reg('live', array['Una'], 96, 1000, '{2}') @> '{"status": "registered"}' and pg_temp.checkout('una', '{}', array['Una']) @> '{"status": "ok"}' and pg_temp.paid('una', '{}', array['Una'], 1000) @> '{"status": "invoiced"}', 'L3 another one pays');
select pg_temp.invoice_as('una', 'Una', 'i_una');
select pg_temp.check(pg_temp.ok(pg_temp.cancel('manager', 'i_una', 'refund_full')) and pg_temp.checkout('una2', '{}', array['Una']) @> '{"status": "ok", "total_cents": 1000}' and pg_temp.paid('una2', '{}', array['Una'], 1000) @> '{"status": "invoiced"}' and pg_temp.listed('Una Vlimit') = 1 and pg_temp.page('Una') = 'paid none vip:8400' and pg_temp.g((pg_temp.person_of('Una')).free_guest_id) = 'registered 2', 'L4 refunded, then paid again from the same page');
select pg_temp.check((select count(*) from jsonb_array_elements(pg_temp.sync()->'people') x where x->>'name' = 'Una Vlimit') = 1, 'L4 one line in the sheet');
select pg_temp.check((select v @> '{"status": "refused", "reason": "nothing_to_pay"}' or v @> '{"status": "refused", "reason": "id_reused"}' from pg_temp.checkout('una', '{}', array['Una']) v), 'L5 the first order is not opened again');
select pg_temp.check(pg_temp.checkout('una_up', array['Una']) @> '{"total_cents": 8400}' and pg_temp.paid('una_up', array['Una'], null, 8400) @> '{"status": "invoiced"}' and pg_temp.page('Una') = 'paid paid already_vip', 'L6 upgraded');
select pg_temp.invoice_as('una2', 'Una', 'i_una2');
select pg_temp.check(pg_temp.plan_block('i_una2', 'refund_full') is not null and pg_temp.listed('Una Vlimit') = 1, 'L6 the Standard ticket is not refunded before its upgrade: ' || coalesce(pg_temp.plan_block('i_una2', 'refund_full'), '-'));

-- ═════ M A test key ═════
select pg_temp.put('real', pg_temp.state());
select pg_temp.check(pg_temp.reg('test', array['Tim'], 97, null) @> '{"test": true, "status": "price_changed"}' and pg_temp.reg('test', array['Tim', 'Tom'], 97, 1000, '{1,2}') @> '{"test": true, "status": "registered", "people": [{"entry": "unpaid"}, {"entry": "unpaid"}]}' and pg_temp.page('Tim', 'test') = 'unpaid none entry:1000 vip:9400', 'M1 a test sign-up has a fee to pay too');
select pg_temp.check(pg_temp.checkout('tim', array['Tom'], array['Tim'], 'test') @> '{"test": true, "status": "ok", "total_cents": 10400}' and pg_temp.page('Tim', 'test') = 'pending none payment_waiting' and pg_temp.paid('tim', array['Tom'], array['Tim'], 10400, 'test') @> '{"test": true, "status": "test"}' and (pg_temp.o('tim')).test_would = 'invoiced', 'M2 paid in the sandbox');
select pg_temp.check((pg_temp.o('tim')).test_note like 'A live key would have made 2 invoice(s) (1 × VIP, 1 × Standard: S$104.00 in all; 1 voucher(s) free with VIP), paid by %', 'M2 with what a live key would have made: ' || coalesce((pg_temp.o('tim')).test_note, '-'));
select pg_temp.check(pg_temp.page('Tim', 'test') = 'paid none vip:8400' and pg_temp.page('Tom', 'test') = 'paid paid already_vip' and pg_temp.checkout('tim_up', array['Tim'], null, 'test') @> '{"status": "ok", "total_cents": 8400, "people": [{"ticket": "upgrade"}]}' and pg_temp.paid('tim_up', array['Tim'], null, 8400, 'test') @> '{"status": "test"}' and pg_temp.page('Tim', 'test') = 'paid paid already_vip', 'M3 and the upgrade');
select pg_temp.check(pg_temp.checkout('tim_more', '{}', array['Tim'], 'test') @> '{"status": "refused", "reason": "nothing_to_pay"}', 'M4 nor does a test person pay the fee twice');
select pg_temp.check(pg_temp.reg('test', array['Tad'], 99) @> '{"status": "registered"}' and pg_temp.transfer('tad', '{}', array['Tad'], 1000, 'test') @> '{"status": "test"}' and pg_temp.page('Tad', 'test') = 'pending none payment_waiting' and (pg_temp.o('tad')).test_note like 'A live key would have kept this PayNow transfer for a Manager%made 1 invoice(s) (1 × Standard: S$10.00 in all) paid by %',
  'M4 a test transfer: ' || coalesce((pg_temp.o('tad')).test_note, '-'));
select pg_temp.check(not exists (select 1 from public.event_guests where name in ('Tim Vlimit', 'Tom Vlimit', 'Tad Vlimit')) and not exists (select 1 from public.customers where full_name in ('Tim Vlimit', 'Tom Vlimit', 'Tad Vlimit')), 'M5 nobody real comes of it');

-- ═════ N The website's part off again ═════
select pg_temp.check(pg_temp.ok(pg_temp.setting('manager', true, 10, false)) and pg_temp.web('live', 'event_info', '{}') @> '{"event": {"entry": null}}', 'N1 switched off, with tickets sold');
select pg_temp.check((select v @> '{"people": [{"already_registered": false, "entry": "free"}]}' from pg_temp.reg('live', array['Tea'], 95, null, '{2}', id => 'tea2') v) and pg_temp.listed('Tea Vlimit') = 1 and pg_temp.unpaid('Tea Vlimit') is null, 'N2 who had not paid signs up free now');
select pg_temp.check(pg_temp.page('Leo') = 'paid none vip_off_sale' and (select v @> '{"status": "refused", "reason": "entry_off_sale"}' from pg_temp.checkout('n3', '{}', array['Hiro']) v), 'N3 who paid stays paid; their VIP is staff''s to sell; no entry fee is taken');
select pg_temp.check(pg_temp.page_days('Ola1') = '1' and pg_temp.page_days('Ola') = '2,3' and pg_temp.page_days('Hiro') = '1,3', 'N3 the days are those of the ticket, and for who has not paid those they chose');
select pg_temp.check(pg_temp.ok(pg_temp.setting('manager', true, 10, true)) and pg_temp.page('Leo') = 'paid none vip:8400' and pg_temp.page('Tea') = 'free none vip:9400', 'N4 and on again');

-- ═════ O Who may ═════
select pg_temp.check((select bool_and(pg_temp.denied(pg_temp.call(k, format('select to_jsonb(public.%s)', f)))) from unnest(array['anon', 'customer', 'staff', 'owner']) k,
    unnest(array[format('event_web_place(%L)', (pg_temp.person_of('Leo')).id), format('event_web_person_entry(%L)', (pg_temp.person_of('Leo')).id), format('event_web_ticket_kind(%L)', (pg_temp.person_of('Leo')).id), format('event_web_signed_up_again(%L)', (pg_temp.person_of('Leo')).id),
      format('event_web_takes_entry(%L)', pg_temp.fx('ev')), format('event_web_ticket_cents(%L, %L)', pg_temp.fx('ev'), 'standard'), format('event_entry_problem(%L)', pg_temp.fx('ev')), format('event_order_tickets(%L)', (pg_temp.o('mix')).id), 'event_web_hold_checkouts(''{}'', ''x'')'])  f), 'O1 the server''s own functions are nobody''s to call');
select pg_temp.check(pg_temp.denied(pg_temp.entry('elsewhere')) and pg_temp.denied(pg_temp.entry('customer')) and pg_temp.denied(pg_temp.entry('anon')) and jsonb_array_length(pg_temp.entry('staff')->'unpaid') > 0, 'O2 the unpaid list is for staff with access to the event');
select pg_temp.check(pg_temp.entry('staff')::text !~ pg_temp.tx('t:Hiro'), 'O3 it carries nobody''s link');

-- ═════ P Left over ═════
select pg_temp.check((select (select count(*) from public.affiliate_whatsapp_outbox) || '/' || (select count(*) from public.auth_email_deliveries) || '/' || (select count(*) from public.affiliate_email_codes) || '/' || (select count(*) from net.http_request_queue)) = pg_temp.tx('messages'), 'P1 nothing was sent to anyone');
select pg_temp.check((select count(*) from (select 1 from public.event_guests g where g.event_id = pg_temp.fx('ev') and g.status = 'registered' group by g.name, g.phone having count(*) > 1) x) = 0, 'P2 nobody is on the list twice');
select pg_temp.check(not exists (select 1 from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref join public.invoices i on i.id = op.invoice_id where o.status = 'invoiced' and not o.is_test and i.total_amount <> op.amount_cents / 100.0), 'P3 every website invoice is for what was paid for it');
select pg_temp.check(not exists (select 1 from public.event_vip_orders o where o.amount_total_cents <> (select sum(op.amount_cents) from public.event_vip_order_people op where op.order_ref = o.id)), 'P4 and every order for the sum of its tickets');

\o
select case when count(*) = 0 then 'ALL PASSED' else 'FAILED: ' || string_agg(msg, ' ;; ' order by n) end as free_or_paid_entry_564 from failed;
do $$ begin if exists (select 1 from failed) then raise exception '% check(s) failed', (select count(*) from failed); end if; end $$;
