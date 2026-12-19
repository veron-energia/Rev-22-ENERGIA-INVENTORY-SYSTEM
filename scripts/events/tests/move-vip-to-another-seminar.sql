-- Rehearses scripts/events/move-vip-to-another-seminar.sql on invented people and two invented seminars built like the
-- real ones: a two-day one now, and a three-day one in two weeks with a VIP limit of 10 and one VIP already.
--   Vera  bought VIP on the first seminar's website (registered free, then paid by HitPay; two free voucher lines)
--   Petra bought VIP at the counter (PayNow; five service staff)
--   Nora  a twin of Petra, moved with the app's own Correct instead, to compare
-- Each sale paid three staff; the store has two of them by the time of the move, as happened in the shop.
--   A what is checked, and that checking changes nothing    B everything that stops a move
--   C the counter VIP moved    D the website VIP moved, and what each website and list then says
--   E afterwards: HitPay's messages again, signing up again, a correction, a cancellation, a reopening
--   F back again    G against the app's own Correct    H the three-day seminar's limit, and no message to anyone
-- It COMMITS what it makes: throwaway copy only, with 560 in.
--   psql -X -v throwaway=1 -f scripts/events/tests/move-vip-to-another-seminar.sql     (-v only_fixture=1: the people only)
-- See also move-vip-race.sh: the door checks the guest in at the same moment.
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
\ir ../move-vip-to-another-seminar.sql
create temp sequence fails;   -- a sequence, so that a check failed inside begin ... rollback still counts
create function pg_temp.check(ok boolean, msg text) returns void language plpgsql as
$$begin if ok is distinct from true then perform nextval('fails'); raise notice 'FAIL  %', msg; else raise notice 'PASS  %', msg; end if; end$$;
create temp table fx(k text primary key, v uuid);
create temp table tx(k text primary key, v text);
create function pg_temp.fx(key text) returns uuid language sql as $$ select v from fx where k = key $$;
create function pg_temp.tx(key text) returns text language sql as $$ select v from tx where k = key $$;
create function pg_temp.putx(key text, val uuid) returns uuid language sql as $$ insert into fx values (key, val) on conflict (k) do update set v = excluded.v returning v $$;
create function pg_temp.put(key text, val text) returns text language sql as $$ insert into tx values (key, val) on conflict (k) do update set v = excluded.v returning v $$;
create function pg_temp.d(n int) returns date language sql as $$ select public.sg_today() + n $$;
create function pg_temp.ph(n int) returns text language sql as $$ select '+6125550' || lpad(((pg_temp.tx('phbase')::int + n) % 10000)::text, 4, '0') $$;
create function pg_temp.call(key text, q text) returns jsonb language plpgsql as
$$declare v jsonb; st text; m text; r text := case when key = 'service' then 'service_role' else 'authenticated' end;
begin
  perform set_config('request.jwt.claim.sub', coalesce(pg_temp.fx(key)::text, ''), true), set_config('request.jwt.claim.role', r, true),
          set_config('request.jwt.claims', json_build_object('sub', pg_temp.fx(key), 'role', r)::text, true);
  begin
    execute 'set local role ' || r; execute q into v; execute 'reset role';
    set constraints all immediate; set constraints all deferred;
    return coalesce(v, 'null'::jsonb);
  exception when others then get stacked diagnostics st = returned_sqlstate, m = message_text; return jsonb_build_object('err', st, 'msg', m); end;
end$$;
create function pg_temp.val(q text) returns text language plpgsql as $$declare v text; begin execute q into v; return v; end$$;
-- The script's own functions, run as the database's owner does; a refusal comes back as { err, msg }.
create function pg_temp.try(q text) returns jsonb language plpgsql as
$$declare v jsonb; st text; m text; begin execute q into v; return v; exception when others then get stacked diagnostics st = returned_sqlstate, m = message_text; return jsonb_build_object('err', st, 'msg', m); end$$;
create function pg_temp.chk(tag text) returns jsonb language sql as $$ select pg_temp.vip_move_check(pg_temp.fx('g:' || tag), pg_temp.tx('code:jan')) $$;
create function pg_temp.holds(tag text) returns text language sql as $$ select coalesce((select string_agg(x, '; ') from jsonb_array_elements_text(pg_temp.chk(tag)->'holds') x), 'none') $$;
create function pg_temp.move(tag text) returns jsonb language sql as
$$ select pg_temp.try(format('select pg_temp.vip_move(%L, %L, %L, %L)', pg_temp.fx('g:' || tag), pg_temp.tx('code:jan'), pg_temp.fx('owner'), 'MV rehearsal: asked to come in January instead')) $$;
create function pg_temp.back(tag text) returns jsonb language sql as
$$ select pg_temp.try(format('select pg_temp.vip_move_back(%L, %L, %L)', pg_temp.fx('g:' || tag), pg_temp.fx('owner'), 'MV rehearsal: back again')) $$;
-- Every table of the app, each in a fingerprint; and those that differ between two of these.
create function pg_temp.all_tables() returns jsonb language plpgsql as
$$declare t text; v text; r jsonb := '{}'; begin
  for t in select table_name from information_schema.tables where table_schema = 'public' and table_type = 'BASE TABLE' loop
    execute format('select count(*) || '':'' || md5(coalesce(string_agg(md5(to_jsonb(x)::text), '''' order by md5(to_jsonb(x)::text) collate "C"), '''')) from public.%I x', t) into v;
    r := r || jsonb_build_object(t, v); end loop;
  return r; end$$;
create function pg_temp.differ(a text, b text) returns text language sql as
$$ select coalesce(string_agg(k, ', ' order by k collate "C"), 'nothing') from jsonb_object_keys(pg_temp.tx(a)::jsonb) k where pg_temp.tx(a)::jsonb->k is distinct from pg_temp.tx(b)::jsonb->k $$;
-- A guest, their invoice and website records as they stand, without what any edit marks (when, by whom, how often).
create function pg_temp.core(tag text) returns text language sql as $$
  select md5(concat_ws('|',
    (select to_jsonb(g) - array['updated_at', 'updated_by'] from public.event_guests g where g.id = pg_temp.fx('g:' || tag)),
    (select string_agg(to_jsonb(d)::text, '|' order by d.day) from public.event_guest_days d where d.guest_id = pg_temp.fx('g:' || tag)),
    (select to_jsonb(i) - array['edited_at', 'edited_by', 'edit_count'] from public.invoices i where i.id = pg_temp.fx('i:' || tag)),
    (select string_agg(to_jsonb(x)::text, '|' order by x.id) from public.invoice_items x where x.invoice_id = pg_temp.fx('i:' || tag)),
    (select string_agg((to_jsonb(p) - 'updated_at')::text || (to_jsonb(f) - array['updated_at', 'updated_by'])::text, '|' order by p.id) from public.event_registration_people p left join public.event_guests f on f.id = p.free_guest_id where p.id = pg_temp.fx('p:' || tag)),
    (select string_agg((to_jsonb(o) - array['updated_at', 'updated_by'])::text || to_jsonb(op)::text, '|' order by o.id) from public.event_vip_order_people op join public.event_vip_orders o on o.id = op.order_ref where op.person_id = pg_temp.fx('p:' || tag)))) $$;
create function pg_temp.money(tag text) returns text language sql as $$
  select (select concat_ws('/', i.invoice_no, i.business_date, i.status, i.total_amount, i.paid_amount) from public.invoices i where i.id = pg_temp.fx('i:' || tag))
    || ' paid by ' || (select string_agg(x.amount || ' ' || m.name, ', ' order by x.created_at) from public.invoice_payments x join public.payment_methods m on m.id = x.payment_method_id where x.invoice_id = pg_temp.fx('i:' || tag)) $$;
create function pg_temp.commission(tag text) returns text language sql as $$
  select coalesce(string_agg(n || ' x ' || commission_amount || ' ' || status, ', ' order by status, commission_amount), 'none')
    from (select count(*) n, commission_amount, status from public.staff_commissions where invoice_id = pg_temp.fx('i:' || tag) group by 2, 3) s $$;
create function pg_temp.people(ev text) returns int language sql as $$ select people from public.event_vip_count(pg_temp.fx(ev)) $$;
create function pg_temp.messages() returns text language sql as $$ select (select count(*) from public.affiliate_whatsapp_outbox) || '/' || (select count(*) from public.auth_email_deliveries) || '/'
  || (select count(*) from public.affiliate_email_codes) || '/' || (select count(*) from net.http_request_queue) || '/' || (select count(*) from public.ads_messages) $$;
-- Each seminar's website: one message, as the edge function hands it in.
create function pg_temp.web(ev text, typ text, body jsonb) returns jsonb language sql as
$$ select pg_temp.call('service', format('select public.event_web_call(%L, %L, %L, %L::jsonb)', pg_temp.tx('hash:' || ev), case when typ in ('event_info', 'person', 'sync') then null else gen_random_uuid() end, typ,
     jsonb_build_object('type', typ, 'event', pg_temp.tx('code:' || ev)) || body)) $$;
create function pg_temp.bid(prefix text, tag text) returns text language sql as
$$ select prefix || '-' || to_char(public.sg_today(), 'YYYYMMDD') || '-' || upper(substr(md5(pg_temp.tx('sfx') || prefix || tag), 1, 8)) $$;
create function pg_temp.reg(ev text, first text, last text, ph int, days int[], again text default '') returns jsonb language sql as
$$ select pg_temp.web(ev, 'register', jsonb_build_object('registration', jsonb_build_object('registration_id', pg_temp.bid('REG', ev || first || again), 'submitted_at', now(), 'referral_code', null,
     'people', jsonb_build_array(jsonb_build_object('position', 1, 'first_name', first, 'last_name', last, 'phone', pg_temp.ph(ph), 'email', 'mv-' || lower(first) || '-' || lower(pg_temp.tx('sfx')) || '@example.com',
       'days', (select jsonb_agg(pg_temp.d(x) order by x) from unnest(days) x), 'vip', false))))) $$;
create function pg_temp.uid(s text) returns text language sql as
$$ select substr(md5(s), 1, 8) || '-' || substr(md5(s), 9, 4) || '-4' || substr(md5(s), 14, 3) || '-a' || substr(md5(s), 18, 3) || '-' || substr(md5(s), 21, 12) $$;
create function pg_temp.paid(ev text, tag text) returns jsonb language sql as
$$ select pg_temp.web(ev, 'vip_paid', jsonb_build_object('payment', jsonb_build_object('order_id', pg_temp.bid('VIP', tag), 'provider', 'hitpay', 'payment_request_id', pg_temp.uid('r' || tag || pg_temp.tx('sfx')),
     'payment_id', pg_temp.uid('p' || tag || pg_temp.tx('sfx')), 'amount_cents', 9400, 'currency', 'SGD', 'livemode', true, 'paid_at', pg_temp.tx('paid_at'), 'upgrade_tokens', jsonb_build_array(pg_temp.tx('t:' || tag)),
     'payer', jsonb_build_object('name', 'Payer ' || tag, 'email', 'mv-payer@example.com', 'phone', null)))) $$;
create function pg_temp.row_of(ev text, who text) returns jsonb language sql as   -- what a seminar's sheet is sent about someone
$$ select coalesce(jsonb_agg(x - array['phone', 'email', 'registered_at', 'planning', 'registered_by']), '[]') from jsonb_array_elements(pg_temp.tx('sync:' || ev)::jsonb->'people') x where x->>'name' = who $$;
create function pg_temp.sync(ev text) returns text language plpgsql as
$$begin update public.event_web_settings set last_sync_at = null where event_id = pg_temp.fx(ev); return pg_temp.put('sync:' || ev, (pg_temp.web(ev, 'sync', '{}'))::text); end$$;
create function pg_temp.extras(ev text, guest uuid) returns jsonb language sql as
$$ select x from jsonb_array_elements(pg_temp.call('owner', format('select public.event_web_guest_extras(%L)', pg_temp.fx(ev)))->'guests') x where x->>'guest_id' = guest::text $$;
create function pg_temp.on_list(ev text, who text) returns text language sql as   -- the Event page's guest list: status and days
$$ select coalesce(string_agg(g.source || ' ' || g.status || ' ' || (select count(*) from public.event_guest_days d where d.guest_id = g.id) || 'd', ', ' order by g.source), 'not there') from public.event_guests g where g.event_id = pg_temp.fx(ev) and g.name = who $$;

-- ═════ Fixtures ═════
do $$
declare sfx text := upper(substr(md5(random()::text || clock_timestamp()::text), 1, 6)); u uuid; k text; st uuid; x uuid; n text; pm uuid[] := '{}'; v1 uuid; v2 uuid; src uuid; e uuid; r jsonb;
begin
  if not exists (select 1 from pg_trigger where tgname = 'event_guests_vip_limit') then raise exception '560 is not in on this database'; end if;
  insert into tx values ('sfx', sfx), ('phbase', (3000 + floor(random() * 1500))::int::text), ('paid_at', now()::text);
  foreach k in array array['owner', 'manager', 'staff', 'staff2', 'staff3'] loop
    u := gen_random_uuid(); insert into auth.users(id, email) values (u, 'mv-' || k || '-' || lower(sfx) || '@example.invalid'); insert into fx values (k, u);
  end loop;
  insert into public.profiles(id, full_name, email, role, is_active) select f.v, 'MV ' || f.k, 'mv-' || f.k || '-' || lower(sfx) || '@example.invalid', rtrim(f.k, '23')::public.user_role, true from fx f;
  insert into public.app_settings(id) values (true) on conflict (id) do nothing;
  perform set_config('request.jwt.claim.sub', pg_temp.fx('owner')::text, true), set_config('request.jwt.claim.role', 'authenticated', true);
  insert into public.stores(name, code, country_code) values ('MV Hall ' || sfx, 'MV' || sfx, 'SG') returning id into st; insert into fx values ('store', st);
  insert into public.user_store_assignments(user_id, store_id) select pg_temp.fx(q), st from unnest(array['manager', 'staff', 'staff2', 'staff3']) q;
  foreach n in array array['HitPay (online)', 'PayNow', 'Bank Transfer'] loop
    x := null; select id into x from public.payment_methods where lower(btrim(name)) = lower(n) and deleted_at is null order by created_at limit 1;
    if x is null then insert into public.payment_methods(name, is_active) values (n, true) returning id into x; else update public.payment_methods set is_active = true where id = x; end if;
    pm := pm || x;
  end loop;
  insert into fx values ('paynow', pm[2]);
  insert into public.customer_source_options(label, is_active, requires_details, sort_order) values ('MV ' || sfx, true, true, 9999) returning id into src;
  insert into public.vouchers(name, code, voucher_kind, qty_type, selling_price, is_active) values ('MV 3-in-1 ' || sfx, 'MV3' || sfx, 'normal', 'unlimited', 216, true) returning id into v1;
  insert into public.vouchers(name, code, voucher_kind, qty_type, selling_price, is_active) values ('MV S$72 ' || sfx, 'MV72' || sfx, 'normal', 'unlimited', 72, true) returning id into v2;
  insert into public.voucher_store_prices(voucher_id, store_id, selling_price, available_at_store) values (v1, st, 216, true), (v2, st, 72, true);
  foreach k in array array['xmas', 'jan'] loop
    e := public.event_save(case k when 'xmas' then jsonb_build_object('name', 'MV Christmas ' || sfx, 'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(0)), jsonb_build_object('day', pg_temp.d(1))), 'store_ids', jsonb_build_array(st),
        'options', jsonb_build_array(jsonb_build_object('name', '2 Day', 'days_count', 2, 'price', 94), jsonb_build_object('name', '1 Day', 'days_count', 1, 'price', 61)))
      else jsonb_build_object('name', 'MV January ' || sfx, 'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(14)), jsonb_build_object('day', pg_temp.d(15)), jsonb_build_object('day', pg_temp.d(16))), 'store_ids', jsonb_build_array(st),
        'options', jsonb_build_array(jsonb_build_object('name', '3 Days', 'days_count', 3, 'price', 94))) end);
    insert into fx values (k, e);
    insert into fx select case name when '1 Day' then 'one' else k || ':vip' end, id from public.event_ticket_options where event_id = e;
    insert into tx values ('code:' || k, 'MV' || upper(k) || '-' || sfx);
    perform public.event_web_settings_save(e, jsonb_build_object('code', pg_temp.tx('code:' || k), 'mode', 'live', 'venue', null, 'store_id', st, 'acting_profile_id', pg_temp.fx('owner'), 'vip_option_id', pg_temp.fx(k || ':vip'),
      'vip_voucher_ids', jsonb_build_array(v1, v2), 'gift_product_ids', '[]'::jsonb, 'hitpay_payment_method_id', pm[1], 'paynow_payment_method_id', pm[2], 'bank_payment_method_id', pm[3],
      'source_option_id', src, 'source_details', 'MV (website)', 'sync_url', null));
    r := public.event_web_key_create(e, 'live', 'MV live ' || k);
    insert into tx values ('hash:' || k, encode(extensions.digest(r->>'key', 'sha256'), 'hex'));
  end loop;
  insert into public.customers(full_name, phone) values ('Petra Counter', pg_temp.ph(1)) returning id into x; insert into fx values ('c:petra', x);
  insert into public.customers(full_name, phone) values ('Nora Twin', pg_temp.ph(2)) returning id into x; insert into fx values ('c:nora', x);
  insert into public.customers(full_name, phone) values ('Jan Already', pg_temp.ph(3)) returning id into x; insert into fx values ('c:already', x);
  insert into tx values ('messages', pg_temp.messages());
end $$;
-- A VIP sold at the counter and paid by PayNow, with five service staff on the invoice.
create function pg_temp.sell(tag text, nm text, ph int, ev text, opt text default null, qty int default 1) returns text language plpgsql as
$$declare v jsonb; i uuid; begin
  v := pg_temp.call('staff', format('select to_jsonb(public.create_invoice_with_details(%L, %L, %L::jsonb, %L::jsonb))', pg_temp.fx('store'), pg_temp.fx('c:' || tag),
    jsonb_build_array(jsonb_build_object('kind', 'event_ticket', 'event_ticket_option_id', pg_temp.fx(coalesce(opt, ev || ':vip')), 'quantity', qty,
      'event_days', (select jsonb_agg(day order by day) from (select d.day from public.event_days d where d.event_id = pg_temp.fx(ev) order by d.day limit (select days_count from public.event_ticket_options where id = pg_temp.fx(coalesce(opt, ev || ':vip')))) q),
      'attendees', (select jsonb_agg(jsonb_build_object('name', nm || case when n > 1 then ' ' || n else '' end, 'phone', pg_temp.ph(ph + (n - 1) * 100), 'customer_id', case when n = 1 then pg_temp.fx('c:' || tag) end)) from generate_series(1, qty) n))),
    jsonb_build_object('business_date', pg_temp.d(-25), 'manual_discount', 0, 'request_id', gen_random_uuid(), 'service_staff', (select jsonb_agg(f.v) from fx f where f.k in ('owner', 'manager', 'staff', 'staff2', 'staff3')))));
  if jsonb_typeof(v) <> 'string' then return v::text; end if;
  i := pg_temp.putx('i:' || tag, (v #>> '{}')::uuid);
  v := pg_temp.call('staff', format('select public.record_invoice_settlement(%L, %L::jsonb, %L)', i, jsonb_build_object('arrangements', '[]'::jsonb, 'receipts', jsonb_build_array(jsonb_build_object('key', 'line-0',
    'payment_method_id', pg_temp.fx('paynow'), 'amount', (select total_amount from public.invoices where id = i), 'payment_date', pg_temp.d(-25)))), gen_random_uuid()));
  return coalesce(v->>'msg', 'sold');
end$$;
create function pg_temp.keep_guest(tag text, nm text) returns uuid language sql as $$ select pg_temp.putx('g:' || tag, (select id from public.event_guests where invoice_id = pg_temp.fx('i:' || tag) and name = nm)) $$;
select pg_temp.check(pg_temp.sell('petra', 'Petra Counter', 1, 'xmas') = 'sold' and pg_temp.sell('nora', 'Nora Twin', 2, 'xmas') = 'sold' and pg_temp.sell('already', 'Jan Already', 3, 'jan') = 'sold', '0 three VIPs sold and paid at the counter, one of them for January');
select pg_temp.keep_guest('petra', 'Petra Counter'), pg_temp.keep_guest('nora', 'Nora Twin'), pg_temp.keep_guest('already', 'Jan Already');
select pg_temp.put('t:vera', pg_temp.reg('xmas', 'Vera', 'Online', 11, array[0, 1])->'people'->0->>'upgrade_token');
select pg_temp.check(pg_temp.paid('xmas', 'vera') @> '{"status": "invoiced"}', '0 a guest registered free on the first website, and her HitPay payment made her VIP');
select pg_temp.putx('p:vera', (select id from public.event_registration_people where upgrade_token = pg_temp.tx('t:vera')));
select pg_temp.putx('g:vera', (select vip_guest_id from public.event_registration_people where id = pg_temp.fx('p:vera')));
select pg_temp.putx('f:vera', (select free_guest_id from public.event_registration_people where id = pg_temp.fx('p:vera')));
select pg_temp.putx('i:vera', (select invoice_id from public.event_guests where id = pg_temp.fx('g:vera')));
update public.event_guests set notes = 'VIP, asks about parking' where id = pg_temp.fx('g:vera');
select pg_temp.check(pg_temp.call('owner', format('select public.event_vip_limit_save(%L, 10)', pg_temp.fx('jan'))) @> '{"people": 1, "left": 9}', '0 the January seminar takes 10 VIP people and has 1');
select pg_temp.check(pg_temp.commission('petra') = '3 x 0.94 earned' and pg_temp.commission('vera') = '3 x 0.94 earned', '0 each sale earned three staff S$0.94: ' || pg_temp.commission('petra') || '; ' || pg_temp.commission('vera'));
delete from public.user_store_assignments where user_id = pg_temp.fx('staff3');   -- the store has two of the three staff now

\if :{?only_fixture}
\o
select 'fixture only' as move_vip, (select last_value from fails where is_called) as failed;
\q
\endif

-- ═════ A The check ═════
select pg_temp.put('start', pg_temp.all_tables()::text), pg_temp.put('petra:core', pg_temp.core('petra')), pg_temp.put('vera:core', pg_temp.core('vera')), pg_temp.put('petra:money', pg_temp.money('petra')), pg_temp.put('vera:money', pg_temp.money('vera'));
select pg_temp.check(pg_temp.chk('petra') @> '{"ok": true, "holds": [], "bought": "at the counter", "vip_people": {"first": 3, "other": 1, "other_limit": 10}}', 'A the counter VIP may move');
select pg_temp.check(pg_temp.chk('vera') @> '{"ok": true, "holds": [], "bought": "on the website"}', 'A the website VIP may move');
select pg_temp.put('after', pg_temp.all_tables()::text);
select pg_temp.check(pg_temp.differ('start', 'after') = 'nothing', 'A checking changes nothing');

-- ═════ B What stops it (each undone again) ═════
create function pg_temp.stops(tag text, why text, msg text) returns void language plpgsql as
$$declare v_holds text := pg_temp.holds(tag); v_before jsonb := pg_temp.all_tables(); r jsonb; begin
  r := pg_temp.move(tag);
  perform pg_temp.check(v_holds = why and r->>'msg' = 'Not moved: ' || why || '. Nothing was changed.' and pg_temp.all_tables() = v_before, msg || case when v_holds <> why then ' [' || v_holds || ']' else '' end || coalesce(' {' || nullif(r->>'msg', 'Not moved: ' || why || '. Nothing was changed.') || '}', ''));
end$$;
begin; select pg_temp.call('staff', format('select public.event_check_in(p_guest_id => %L, p_day => %L, p_attended => true, p_code => %L)', pg_temp.fx('g:petra'), pg_temp.d(0), 'K1'));
select pg_temp.stops('petra', 'the guest has checked in at the first seminar', 'B checked in (counter)'); rollback;
begin; select pg_temp.call('staff', format('select public.event_check_in(p_guest_id => %L, p_day => %L, p_attended => true, p_code => %L)', pg_temp.fx('g:vera'), pg_temp.d(0), 'K2'));
select pg_temp.stops('vera', 'the guest has checked in at the first seminar', 'B checked in (website)'); rollback;
begin; select pg_temp.call('staff', format('select public.event_staff_note_save(%L, %L, %L, 0)', pg_temp.fx('g:petra'), pg_temp.d(1), 'comes late'));
select pg_temp.stops('petra', 'the guest has staff notes for the first seminar''s days, which would stay behind', 'B a staff note (counter)'); rollback;
begin; select pg_temp.call('staff', format('select public.event_staff_note_save(%L, %L, %L, 0)', pg_temp.fx('g:vera'), pg_temp.d(0), 'comes late'));
select pg_temp.stops('vera', 'the guest has staff notes for the first seminar''s days, which would stay behind', 'B a staff note (website)'); rollback;
begin; select pg_temp.call('staff', format('select public.request_invoice_action_v2(%L, %L, %L::jsonb, %L, null, %L)', pg_temp.fx('i:petra'), 'cancel', '[]', 'MV asked to cancel', gen_random_uuid()));
select pg_temp.stops('petra', 'a refund or a request stands on the invoice', 'B someone asked to cancel or refund it'); rollback;
begin; update public.invoices set status = 'partially_paid', paid_amount = 50 where id = pg_temp.fx('i:petra');
select pg_temp.stops('petra', 'the invoice is not simply paid in full', 'B not paid in full'); rollback;
begin; select pg_temp.reg('jan', 'Someone', 'Else', 1, array[14]);
select pg_temp.stops('petra', 'the other seminar already has someone with the same customer, phone or name', 'B the same phone is on the January list'); rollback;
begin; select pg_temp.reg('jan', 'Petra', 'Counter', 55, array[14, 15]);
select pg_temp.stops('petra', 'the other seminar already has someone with the same customer, phone or name', 'B the same name is on the January list, with another phone'); rollback;
begin; select pg_temp.reg('jan', 'Vera', 'Online', 11, array[14]);
select pg_temp.stops('vera', 'the other seminar already has someone with the same customer, phone or name', 'B she has signed up for January herself'); rollback;
begin; select pg_temp.reg('xmas', 'Petra', 'Counter', 1, array[1]);
select pg_temp.stops('petra', 'the first seminar has another record with the same customer, phone or name', 'B she is on the Christmas list twice'); rollback;
begin; select pg_temp.call('owner', format('select public.event_vip_limit_save(%L, 1)', pg_temp.fx('jan')));
select pg_temp.stops('petra', 'VIP is full at the other seminar', 'B January is full'); rollback;
begin; update public.event_web_settings set mode = 'off' where event_id = pg_temp.fx('jan');
select pg_temp.stops('petra', 'the other seminar, or its website or VIP ticket, is not open', 'B the January website is off'); rollback;
begin; update public.event_ticket_options set is_active = false where id = pg_temp.fx('jan:vip');
select pg_temp.stops('petra', 'the other seminar, or its website or VIP ticket, is not open', 'B the January VIP ticket is off sale'); rollback;
begin; update public.event_ticket_options set price = 99 where id = pg_temp.fx('jan:vip');
select pg_temp.stops('petra', 'the two tickets do not cost the same on the invoice''s date', 'B January costs more: no charge and no refund is made up'); rollback;
begin; update public.event_vip_orders set refunded_cents_total = 9400 where id = (select order_ref from public.event_vip_order_people where person_id = pg_temp.fx('p:vera'));
select pg_temp.stops('vera', 'the website''s records of this VIP are not one plain, paid HitPay order for one person', 'B HitPay says it was refunded'); rollback;
begin; update public.event_registration_people set vip_guest_id = null where id = pg_temp.fx('p:vera');
select pg_temp.check(pg_temp.holds('vera') ~ 'the website''s records of this VIP are not one plain' and pg_temp.move('vera') ? 'err', 'B a website order that is not linked to the ticket'); rollback;
begin; insert into public.customers(full_name, phone) values ('One Day', pg_temp.ph(21)); select pg_temp.putx('c:one', (select id from public.customers where phone = pg_temp.ph(21))), pg_temp.putx('c:two', (select id from public.customers where phone = pg_temp.ph(21)));
select pg_temp.sell('one', 'One Day', 21, 'xmas', 'one'), pg_temp.keep_guest('one', 'One Day');
select pg_temp.check(pg_temp.holds('one') ~ 'the ticket is not the first seminar''s VIP ticket' and pg_temp.move('one') ? 'err', 'B a ticket that is not the VIP one'); rollback;
begin; insert into public.customers(full_name, phone) values ('Two People', pg_temp.ph(22)); select pg_temp.putx('c:two', (select id from public.customers where phone = pg_temp.ph(22)));
select pg_temp.sell('two', 'Two People', 22, 'xmas', null, 2), pg_temp.keep_guest('two', 'Two People');
select pg_temp.stops('two', 'the invoice is not for one person''s one full-price ticket', 'B a ticket for two'); rollback;
select pg_temp.check(pg_temp.try(format('select pg_temp.vip_move_check(%L, %L)', pg_temp.fx('f:vera'), pg_temp.tx('code:jan')))->'holds'->>0 = 'this is not a guest with a ticket on a guest list'
  and not (pg_temp.vip_move_check(gen_random_uuid(), pg_temp.tx('code:jan'))->>'ok')::boolean and not (pg_temp.vip_move_check(pg_temp.fx('g:petra'), 'NO-SUCH')->>'ok')::boolean, 'B a free place, nobody, or no such seminar');
select pg_temp.check(pg_temp.try(format('select pg_temp.vip_move(%L, %L, %L, %L)', pg_temp.fx('g:petra'), pg_temp.tx('code:jan'), pg_temp.fx('staff'), 'a good reason'))->>'msg' = 'Give the Owner or Manager it is done for'
  and pg_temp.try(format('select pg_temp.vip_move(%L, %L, %L, %L)', pg_temp.fx('g:petra'), pg_temp.tx('code:jan'), pg_temp.fx('manager'), ' '))->>'msg' = 'Give the reason', 'B not on a staff member''s name, nor without a reason');
select pg_temp.put('after', pg_temp.all_tables()::text);
select pg_temp.check(pg_temp.differ('start', 'after') = 'nothing', 'B and after all of these everything is as it was');

-- ═════ C The counter VIP ═════
select pg_temp.put('r', pg_temp.move('petra')::text);
select pg_temp.check(pg_temp.tx('r')::jsonb @> '{"moved": true, "bought": "at the counter", "invoice_revision": 1, "amount": 94.00, "vip_people": {"first": [3, 2], "other": [1, 2], "other_limit": 10}}', 'C moved: ' || pg_temp.tx('r'));
select pg_temp.put('after', pg_temp.all_tables()::text);
select pg_temp.check(pg_temp.differ('start', 'after') = 'audit_logs, event_guest_days, event_guests, invoice_items, invoice_revisions, invoices', 'C written to: ' || pg_temp.differ('start', 'after') || '; nothing else in the app');
select pg_temp.check(pg_temp.on_list('xmas', 'Petra Counter') = 'not there' and pg_temp.on_list('jan', 'Petra Counter') = 'ticket registered 3d' and (select event_id from public.event_guests where id = pg_temp.fx('g:petra')) = pg_temp.fx('jan'), 'C the same guest record, now on January''s list for all three days and not on Christmas''s');
select pg_temp.check(pg_temp.money('petra') = pg_temp.tx('petra:money') and pg_temp.commission('petra') = '3 x 0.94 earned' and (select count(*) from public.invoice_service_staff where invoice_id = pg_temp.fx('i:petra')) = 5, 'C the same invoice, payment, service staff and commission: ' || pg_temp.commission('petra'));
select pg_temp.check((select array_agg(line_kind || ' ' || item_name_snapshot || ' ' || unit_price || ' ' || line_total || ' ' || cardinality(event_days) || 'd') from public.invoice_items where invoice_id = pg_temp.fx('i:petra'))
  = array['event_ticket MV January ' || pg_temp.tx('sfx') || ' — 3 Days 94.00 94.00 3d'], 'C the invoice''s line reads as the January VIP ticket, S$94');
select pg_temp.check((select count(*) = 1 and bool_and(r.edited_by = pg_temp.fx('owner') and r.edit_reason ~ '^MV rehearsal' and r.snapshot->'items'->0->>'item_name_snapshot' ~ 'Christmas' and r.after_snapshot->'items'->0->>'item_name_snapshot' ~ 'January') from public.invoice_revisions r where r.invoice_id = pg_temp.fx('i:petra'))
  and (select string_agg(a.action, ', ' order by a.action) from public.audit_logs a where a.record_id in (pg_temp.fx('i:petra'), pg_temp.fx('g:petra')) and a.reason ~ '^MV rehearsal' and a.changed_by = pg_temp.fx('owner')) = 'event_vip_moved, invoice_corrected', 'C the invoice''s history and the audit log say what it was, what it is, who and why');
select pg_temp.check(pg_temp.extras('jan', pg_temp.fx('g:petra')) @> '{"vip": "paid", "vip_guest": true, "website": false, "vip_double": false, "gift": null}' and pg_temp.extras('xmas', pg_temp.fx('g:petra')) is null
  and pg_temp.call('staff', format('select public.event_guest_list(%L)', pg_temp.fx('jan')))::text ~ pg_temp.fx('g:petra')::text, 'C staff see her as a paid VIP on January''s page, once');
select pg_temp.check(pg_temp.move('petra')->>'msg' ~ '^Not moved: the guest is on that seminar''s list already' and pg_temp.people('jan') = 2, 'C asked a second time, it does nothing');

-- ═════ F Back again ═════
select pg_temp.check((pg_temp.back('petra'))->>'moved_back' = 'true', 'F the counter VIP moved back');
select pg_temp.check(pg_temp.core('petra') = pg_temp.tx('petra:core') and pg_temp.money('petra') = pg_temp.tx('petra:money') and pg_temp.commission('petra') = '3 x 0.94 earned' and pg_temp.people('jan') = 1 and pg_temp.people('xmas') = 3
  and (select count(*) from public.invoice_revisions where invoice_id = pg_temp.fx('i:petra')) = 2, 'F her guest, days, invoice and lines are as they were, and the history keeps both moves');
select pg_temp.check(pg_temp.back('petra')->>'msg' ~ 'was not moved, or is back already', 'F a second time it does nothing');
select pg_temp.check((pg_temp.move('petra'))->>'moved' = 'true', 'F and she can be moved again');

-- ═════ D The website VIP ═════
select pg_temp.check(pg_temp.web('xmas', 'person', jsonb_build_object('upgrade_token', pg_temp.tx('t:vera')))::text ~ '"vip": "paid"', 'D before: her link on the Christmas website says VIP');
select pg_temp.put('start', pg_temp.all_tables()::text);
select pg_temp.put('r', pg_temp.move('vera')::text);
select pg_temp.check(pg_temp.tx('r')::jsonb @> '{"moved": true, "bought": "on the website", "invoice_revision": 1, "amount": 94.00, "vip_people": {"first": [2, 1], "other": [2, 3], "other_limit": 10}}', 'D moved: ' || pg_temp.tx('r'));
select pg_temp.put('after', pg_temp.all_tables()::text);
select pg_temp.check(pg_temp.differ('start', 'after') = 'audit_logs, event_guest_days, event_guests, event_registration_people, event_vip_order_people, event_vip_orders, invoice_items, invoice_revisions, invoices', 'D written to: ' || pg_temp.differ('start', 'after') || '; nothing else in the app');
select pg_temp.check(pg_temp.on_list('xmas', 'Vera Online') = 'free cancelled 2d' and pg_temp.on_list('jan', 'Vera Online') = 'ticket registered 3d' and (select notes from public.event_guests where id = pg_temp.fx('g:vera')) = 'VIP, asks about parking', 'D the same VIP record and its note on January''s list; at Christmas only the free sign-up is left, cancelled');
select pg_temp.check((select cancelled_reason from public.event_guests where id = pg_temp.fx('f:vera')) = 'Moved to MV January ' || pg_temp.tx('sfx') || ' · ' || (select invoice_no from public.invoices where id = pg_temp.fx('i:vera')), 'D which says where she went');
select pg_temp.check(pg_temp.money('vera') = pg_temp.tx('vera:money') and pg_temp.commission('vera') = '3 x 0.94 earned' and (select string_agg(status::text || quantity, ',') from public.customer_reward_vouchers v where v.id in (select reward_voucher_id from public.invoice_benefit_values where invoice_id = pg_temp.fx('i:vera'))) = 'held1,held1', 'D the same invoice, HitPay payment, vouchers and commission: ' || pg_temp.commission('vera'));
select pg_temp.put('v', (pg_temp.web('xmas', 'person', jsonb_build_object('upgrade_token', pg_temp.tx('t:vera'))))::text);
select pg_temp.check(pg_temp.tx('v')::jsonb->'person' @> '{"vip": "none", "can_upgrade": false, "reason": "cancelled"}', 'D her link on the Christmas website: no VIP there, and none to buy');
select pg_temp.check(pg_temp.web('xmas', 'vip_checkout', jsonb_build_object('order', jsonb_build_object('order_id', pg_temp.bid('VIP', 'again'), 'upgrade_tokens', jsonb_build_array(pg_temp.tx('t:vera')), 'payer', jsonb_build_object('name', 'Payer', 'email', 'mv-payer@example.com', 'phone', null),
  'livemode', true, 'checkout_opened_at', now()))) @> '{"status": "refused", "reason": "person_cancelled"}', 'D she cannot pay for Christmas a second time by mistake');
select pg_temp.sync('xmas'), pg_temp.sync('jan');
select pg_temp.check(jsonb_array_length(pg_temp.row_of('xmas', 'Vera Online')) = 1 and pg_temp.row_of('xmas', 'Vera Online')->0 @> '{"status": "cancelled", "vip": "none", "vip_invoice_no": null, "vip_order_id": null, "source": "website"}', 'D Christmas''s sheet: cancelled, no VIP');
select pg_temp.check(jsonb_array_length(pg_temp.row_of('jan', 'Vera Online')) = 1 and pg_temp.row_of('jan', 'Vera Online')->0 @> jsonb_build_object('status', 'registered', 'vip', 'paid', 'source', 'counter', 'vip_invoice_no', (select invoice_no from public.invoices where id = pg_temp.fx('i:vera'))) and pg_temp.row_of('jan', 'Vera Online')->0->>'key' ~ '^TICKET-'
  and jsonb_array_length(pg_temp.row_of('jan', 'Petra Counter')) = 1 and jsonb_array_length(pg_temp.row_of('xmas', 'Petra Counter')) = 0, 'D January''s sheet: one line each, registered, VIP paid, with the invoice');
select pg_temp.check((select count(*) from public.event_vip_holders(pg_temp.fx('xmas')) h where h.customer_id = (select customer_id from public.event_guests where id = pg_temp.fx('g:vera'))) = 0
  and (select count(*) from public.event_vip_holders(pg_temp.fx('jan')) h where h.customer_id = (select customer_id from public.event_guests where id = pg_temp.fx('g:vera'))) = 1 and pg_temp.extras('jan', pg_temp.fx('g:vera')) @> '{"vip": "paid", "vip_double": false}', 'D one VIP of hers in all, January''s');
select pg_temp.check((pg_temp.back('vera'))->>'moved_back' = 'true', 'F the website VIP moved back');
select pg_temp.check(pg_temp.core('vera') = pg_temp.tx('vera:core') and pg_temp.money('vera') = pg_temp.tx('vera:money') and pg_temp.people('jan') = 2 and pg_temp.people('xmas') = 2 and pg_temp.web('xmas', 'person', jsonb_build_object('upgrade_token', pg_temp.tx('t:vera')))->'person' @> '{"vip": "paid"}', 'F her guest, invoice, order and link are as they were');
select pg_temp.check((pg_temp.move('vera'))->>'moved' = 'true' and pg_temp.people('jan') = 3 and pg_temp.people('xmas') = 1, 'F and she is moved again');

-- ═════ E Afterwards ═════
select pg_temp.put('n', pg_temp.val('select (select count(*) from public.invoices) || ''/'' || (select count(*) from public.event_guests) || ''/'' || (select count(*) from public.customer_reward_vouchers) || ''/'' || (select count(*) from public.invoice_payments)'));
select pg_temp.put('v', pg_temp.paid('xmas', 'vera')::text);
select pg_temp.check(pg_temp.tx('v')::jsonb->>'ok' = 'true' and pg_temp.tx('n') = pg_temp.val('select (select count(*) from public.invoices) || ''/'' || (select count(*) from public.event_guests) || ''/'' || (select count(*) from public.customer_reward_vouchers) || ''/'' || (select count(*) from public.invoice_payments)')
  and pg_temp.people('xmas') = 1 and pg_temp.people('jan') = 3, 'E HitPay tells the Christmas website of the same payment again: nothing is made twice');
select pg_temp.putx('o:vera', (select id from public.event_vip_orders where order_id = pg_temp.bid('VIP', 'vera')));
select pg_temp.put('v', (select string_agg(coalesce(pg_temp.call('manager', format(q, pg_temp.fx('o:vera')))->>'msg', 'DONE'), ' | ' order by n) from (values
  (1, 'select public.event_vip_order_dismiss(%L, ''MV restore'', false)'), (2, 'select public.event_vip_order_invoice(%L)'),
  (3, 'select public.event_vip_order_close_refunded(%L, ''MV close'', true)'), (4, 'select public.event_vip_order_close_refunded(%L, ''MV reopen'', false)')) x(n, q)));
select pg_temp.check(pg_temp.tx('v') !~ 'DONE' and pg_temp.people('xmas') = 1 and pg_temp.people('jan') = 3, 'E nobody can restore, invoice, close or reopen her closed Christmas order by mistake: ' || pg_temp.tx('v'));
begin;
select pg_temp.put('v', (pg_temp.call('manager', format('select public.event_set_guest_cancelled(%L, false, %L)', pg_temp.fx('f:vera'), 'MV comes to both')))::text);
select pg_temp.check(not (pg_temp.tx('v')::jsonb ? 'err') and pg_temp.on_list('xmas', 'Vera Online') = 'free registered 2d' and pg_temp.people('xmas') = 1 and pg_temp.people('jan') = 3
  and pg_temp.web('xmas', 'person', jsonb_build_object('upgrade_token', pg_temp.tx('t:vera')))->'person'->>'vip' = 'none', 'E staff put her Christmas sign-up back: a free place only, her VIP stays January''s');
rollback;
select pg_temp.put('v', pg_temp.reg('xmas', 'Vera', 'Online', 11, array[1], 'again')::text);
select pg_temp.check(pg_temp.people('xmas') = 1 and pg_temp.on_list('xmas', 'Vera Online') = 'free cancelled 2d' and pg_temp.call('owner', format('select public.event_web_guest_extras(%L)', pg_temp.fx('xmas')))->'holds' @> '[{"reason": "signed_up_again"}]', 'E she signs up for Christmas again: it waits for staff (To match), no place and no VIP by itself');
select pg_temp.put('v', pg_temp.reg('jan', 'Vera', 'Online', 11, array[14, 15, 16])::text);
select pg_temp.check(pg_temp.people('jan') = 3 and pg_temp.on_list('jan', 'Vera Online') = 'free registered 3d, ticket registered 3d', 'E she signs up on the January website too: a free place beside her VIP, which takes no second VIP place');
select pg_temp.put('v', (pg_temp.call('manager', format('select public.correct_invoice(%L, %L::jsonb, %L::jsonb, %L, %L)', pg_temp.fx('i:petra'), (select jsonb_build_array(jsonb_build_object('kind', 'event_ticket', 'invoice_item_id', it.id, 'unit_price', it.unit_price, 'event_ticket_option_id', it.event_ticket_option_id,
    'event_days', to_jsonb(it.event_days), 'quantity', 1, 'attendees', jsonb_build_array(jsonb_build_object('guest_id', pg_temp.fx('g:petra'), 'name', 'Petra Counter', 'phone', pg_temp.ph(31), 'customer_id', pg_temp.fx('c:petra'))))) from public.invoice_items it where it.invoice_id = pg_temp.fx('i:petra')), '{}', 'MV phone put right', gen_random_uuid())))::text);
select pg_temp.check(pg_temp.tx('v')::jsonb->>'success' = 'true' and (select phone from public.event_guests where id = pg_temp.fx('g:petra')) = pg_temp.ph(31) and pg_temp.commission('petra') = '3 x 0.94 earned', 'E the app''s Correct works on the moved invoice (her phone)');
create function pg_temp.act(tag text, what text) returns text language plpgsql as
$$declare r jsonb; begin
  r := pg_temp.call('staff', format('select public.request_invoice_action_v2(%L, %L, %L::jsonb, %L, null, %L)', pg_temp.fx('i:' || tag), what, '[]', 'MV ' || what, gen_random_uuid()));
  if r ? 'err' then return r->>'msg'; end if;
  r := pg_temp.call('manager', format('select public.resolve_invoice_action_v2(%L, true, %L, %L, %L::jsonb, null, true)', r->>'request_id', 'MV allowed', r->'plan'->>'plan_hash', '[]'));
  return coalesce(r->>'msg', 'done'); end$$;
select pg_temp.put('v', pg_temp.act('vera', 'refund_full'));
select pg_temp.check(pg_temp.tx('v') = 'done' and pg_temp.on_list('jan', 'Vera Online') = 'free registered 3d, ticket cancelled 3d' and pg_temp.on_list('xmas', 'Vera Online') = 'free cancelled 2d' and pg_temp.people('jan') = 2 and pg_temp.people('xmas') = 1
  and (select string_agg(status::text, ',') from public.customer_reward_vouchers v where v.id in (select reward_voucher_id from public.invoice_benefit_values where invoice_id = pg_temp.fx('i:vera'))) = 'revoked,revoked', 'E her invoice refunded in full later: off January''s list, the unused vouchers taken back, and no place at Christmas comes back');
select pg_temp.put('v', pg_temp.web('xmas', 'vip_refund', jsonb_build_object('refund', jsonb_build_object('order_id', pg_temp.bid('VIP', 'vera'), 'payment_request_id', pg_temp.uid('rvera' || pg_temp.tx('sfx')), 'refunded_cents_total', 9400, 'refunded_at', now())))::text);
select pg_temp.check(pg_temp.tx('v')::jsonb @> '{"status": "noted"}' and (select status || refunded_cents_total from public.event_vip_orders where order_id = pg_temp.bid('VIP', 'vera')) = 'dismissed9400', 'E and HitPay''s word of that refund still finds her order');
select pg_temp.check(pg_temp.act('petra', 'cancel') = 'done' and pg_temp.on_list('jan', 'Petra Counter') = 'ticket cancelled 3d' and pg_temp.people('jan') = 1, 'E the counter VIP''s invoice cancelled later: off January''s list');
select pg_temp.check(not (pg_temp.call('manager', format('select to_jsonb(public.reopen_invoice(%L, %L, %L))', pg_temp.fx('i:petra'), 'MV reopened', gen_random_uuid())) ? 'err') and pg_temp.on_list('jan', 'Petra Counter') = 'ticket registered 3d' and pg_temp.people('jan') = 2 and pg_temp.on_list('xmas', 'Petra Counter') = 'not there', 'E and reopened: back on January''s, not Christmas''s');
select pg_temp.put('v', (pg_temp.call('manager', format('select to_jsonb(public.reopen_invoice(%L, %L, %L))', pg_temp.fx('i:vera'), 'MV reopened', gen_random_uuid())))::text);
select pg_temp.check(not (pg_temp.tx('v')::jsonb ? 'err') and pg_temp.on_list('jan', 'Vera Online') = 'free registered 3d, ticket registered 3d' and pg_temp.on_list('xmas', 'Vera Online') = 'free cancelled 2d'
  and (select vip_guest_id is null from public.event_registration_people where id = pg_temp.fx('p:vera')) and pg_temp.people('jan') = 3, 'E the website VIP''s reopened: January''s only, and Christmas''s website does not take it back');

-- ═════ G The app's own Correct, to compare ═════
select pg_temp.put('v', (pg_temp.call('manager', format('select public.correct_invoice(%L, %L::jsonb, %L::jsonb, %L, %L)', pg_temp.fx('i:nora'), (select jsonb_build_array(jsonb_build_object('kind', 'event_ticket', 'invoice_item_id', it.id, 'unit_price', it.unit_price, 'event_ticket_option_id', pg_temp.fx('jan:vip'),
  'event_days', jsonb_build_array(pg_temp.d(14), pg_temp.d(15), pg_temp.d(16)), 'quantity', 1, 'attendees', jsonb_build_array(jsonb_build_object('guest_id', pg_temp.fx('g:nora'), 'name', 'Nora Twin', 'phone', pg_temp.ph(2), 'customer_id', pg_temp.fx('c:nora'))))) from public.invoice_items it where it.invoice_id = pg_temp.fx('i:nora')), '{}', 'MV by Correct', gen_random_uuid())))::text);
select pg_temp.check(pg_temp.tx('v')::jsonb->>'success' = 'true' and pg_temp.on_list('jan', 'Nora Twin') = 'ticket registered 3d' and pg_temp.on_list('xmas', 'Nora Twin') = 'not there' and pg_temp.people('jan') = 4, 'G the app''s Correct moves her ticket as well');
select pg_temp.check((with x as (select it.invoice_id, (to_jsonb(it) - array['id', 'invoice_id', 'created_at'])::text as line from public.invoice_items it where it.invoice_id in (pg_temp.fx('i:petra'), pg_temp.fx('i:nora'))) select count(distinct line) = 1 and count(*) = 2 from x)
  and (with r as (select r.invoice_id, (select array_agg(k order by k) from jsonb_object_keys(r.snapshot) k)::text || (select array_agg(k order by k) from jsonb_object_keys(r.after_snapshot) k)::text as shape from public.invoice_revisions r where r.revision_no = 1 and r.invoice_id in (pg_temp.fx('i:petra'), pg_temp.fx('i:nora'))) select count(distinct shape) = 1 and count(*) = 2 from r),
  'G and leaves the same invoice line and the same form of history as this script does');
select pg_temp.check(pg_temp.commission('nora') like '%2 x 1.41 earned%' and pg_temp.commission('nora') <> pg_temp.commission('petra'), 'G but it takes the sale''s commission from the three staff and gives it to today''s two: ' || pg_temp.commission('nora') || ' (with this script: 3 x 0.94 earned)');

-- ═════ H ═════
select pg_temp.check(pg_temp.call('owner', format('select public.event_vip_limit_save(%L, 4)', pg_temp.fx('jan'))) @> '{"people": 4, "left": 0}', 'H January is full at 4');
select pg_temp.check(pg_temp.messages() = pg_temp.tx('messages'), 'H no message to anyone, from any of it: ' || pg_temp.messages());
\o
do $$ begin if (select is_called from fails) then raise exception '% check(s) failed', (select last_value from fails); end if; end $$;
select 'ALL PASSED' as move_vip;
