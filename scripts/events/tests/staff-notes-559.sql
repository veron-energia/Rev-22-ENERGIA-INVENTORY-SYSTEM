-- 559: staff notes on the Check-in list. One shared note per event, guest and day.
--   N1 two days and two guests never share a note; N2 add, edit and clear before and after check-in and
--   after an Undo, and a save touches no attendance, code, count, guest or gift; N3 another device sees
--   it, a save on an old version is not written over, the same text again answers saved; N4 who may and
--   who may not; N5 refusals; N6 a website guest's free and VIP records share; N7 the audit log never
--   holds the text; N8 nothing else reaches the table; N9 a second install and the UNDO.
-- Local copy of production's schema only; everything is rolled back; every person is invented.
--   psql -X -v ON_ERROR_STOP=1 -f scripts/events/tests/staff-notes-559.sql        (add -v skip_install=1 with 559 in)
\set ON_ERROR_STOP on
begin;
set local lock_timeout = '10s';
\if :{?skip_install}
\else
\ir ../../../supabase/559_staff_notes_on_the_check_in_list.sql
\endif
create temp table failed(n serial, msg text);
create function pg_temp.check(ok boolean, msg text) returns void language plpgsql as
$$begin if ok is distinct from true then insert into failed(msg) values (msg); raise notice 'FAIL  %', msg; else raise notice 'PASS  %', msg; end if; end$$;
create temp table fx(k text primary key, v uuid);
create function pg_temp.fx(key text) returns uuid language sql as $$ select v from fx where k = key $$;
create function pg_temp.d(n int) returns date language sql as $$ select public.sg_today() + n $$;
create function pg_temp.as_user(key text) returns void language plpgsql as
$$begin
  perform set_config('request.jwt.claim.sub', coalesce(pg_temp.fx(key)::text, ''), true);
  perform set_config('request.jwt.claim.role', case when key = 'anon' then 'anon' else 'authenticated' end, true);
  perform set_config('request.jwt.claims', json_build_object('sub', pg_temp.fx(key), 'role', case when key = 'anon' then 'anon' else 'authenticated' end)::text, true);
end$$;
-- q as that login, the way a page reaches it: its answer, or { err: SQLSTATE, msg }.
create function pg_temp.call(key text, q text) returns jsonb language plpgsql as
$$declare v jsonb; st text; m text;
begin
  perform pg_temp.as_user(key);
  begin
    execute 'set local role ' || case when key = 'anon' then 'anon' else 'authenticated' end;
    execute q into v;
    execute 'reset role';
    return v;
  exception when others then
    get stacked diagnostics st = returned_sqlstate, m = message_text;
    return jsonb_build_object('err', st, 'msg', m);
  end;
end$$;
create function pg_temp.save(key text, g text, n int, txt text, ver int) returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.event_staff_note_save(p_guest_id => %L, p_day => %L, p_note => %L, p_version => %s)', pg_temp.fx(g), pg_temp.d(n), txt, ver)) $$;
create function pg_temp.notes(key text) returns jsonb language sql as
$$ select pg_temp.call(key, format('select public.event_staff_notes_list(p_event_id => %L)', pg_temp.fx('ev'))) $$;
-- What the list says of one guest and day, as a login reads it.
create function pg_temp.note(key text, g text, n int) returns jsonb language sql as
$$ select x from jsonb_array_elements(pg_temp.notes(key)) x where x->>'guest_id' = pg_temp.fx(g)::text and (x->>'day')::date = pg_temp.d(n) $$;
-- Everything a note must never change, in one fingerprint.
create function pg_temp.state() returns text language sql as $$
  select md5(coalesce((select jsonb_agg(to_jsonb(d) order by d.guest_id, d.day)::text from public.event_guest_days d join public.event_guests g on g.id = d.guest_id where g.event_id = pg_temp.fx('ev')), '')
    || coalesce((select jsonb_agg(to_jsonb(g) order by g.id)::text from public.event_guests g where g.event_id = pg_temp.fx('ev')), '')
    || public.event_summary(pg_temp.fx('ev'))::text
    || (select count(*)::text from public.stock_movements) || '/' || (select count(*)::text from public.stock_uses)
    || (select count(*)::text from public.event_vip_gifts)) $$;

do $$
declare sfx text := lower(substr(md5(random()::text || clock_timestamp()::text), 1, 6)); u uuid; k text; st uuid; st2 uuid; r jsonb;
begin
  foreach k in array array['owner','staff','staff2','elsewhere','stock','left','customer'] loop
    u := gen_random_uuid();
    insert into auth.users(id, email) values (u, 'd559-' || k || '-' || sfx || '@tests.invalid');
    insert into fx values (k, u);
  end loop;
  insert into public.profiles(id, full_name, email, role, is_active)
  select f.v, 'D559 ' || f.k, 'd559-' || f.k || '-' || sfx || '@tests.invalid',
         case f.k when 'owner' then 'owner' when 'stock' then 'inventory_manager' else 'staff' end::public.user_role, f.k <> 'left'
    from fx f where f.k <> 'customer';
  perform set_config('request.jwt.claim.sub', pg_temp.fx('owner')::text, true);
  insert into public.stores(name, code, country_code) values ('D559 Hall ' || sfx, 'D559H' || sfx, 'SG') returning id into st;
  insert into public.stores(name, code, country_code) values ('D559 Shop ' || sfx, 'D559S' || sfx, 'SG') returning id into st2;
  insert into public.user_store_assignments(user_id, store_id)
  select pg_temp.fx(x), st from unnest(array['staff','staff2','stock','left']) x union all select pg_temp.fx('elsewhere'), st2;
  u := public.event_save(jsonb_build_object('name', 'D559 Open Days ' || sfx,
    'days', jsonb_build_array(jsonb_build_object('day', pg_temp.d(0)), jsonb_build_object('day', pg_temp.d(1))),
    'store_ids', jsonb_build_array(st),
    'options', jsonb_build_array(jsonb_build_object('name', '1 Day', 'days_count', 1, 'price', 61, 'sort_order', 1))));
  insert into fx values ('ev', u);
  foreach k in array array['g1','g2','vip'] loop
    r := public.event_save_guest(jsonb_build_object('event_id', u, 'name', 'D559 Guest ' || k, 'notes', 'registration note ' || k,
           'days', jsonb_build_array(pg_temp.d(0), pg_temp.d(1))));
    insert into fx values (k, (r->>'guest_id')::uuid);
  end loop;
end $$;

-- ═════ N1 two days, two guests ═════
select pg_temp.check(pg_temp.notes('staff') = '[]'::jsonb, 'N1 an event with no staff notes answers an empty list');
select pg_temp.state() as s0 \gset
select pg_temp.check(pg_temp.save('staff', 'g1', 0, 'Saturday: front seat', 0) @> '{"saved": true, "version": 1}', 'N1 a first note is saved');
select pg_temp.check(pg_temp.save('staff', 'g1', 1, 'Sunday: brings a friend', 0) @> '{"saved": true, "version": 1}', 'N1 the same guest''s other day has its own note');
select pg_temp.check(pg_temp.save('staff', 'g2', 0, 'Another guest', 0) @> '{"saved": true, "version": 1}', 'N1 another guest, the same day');
select pg_temp.check(pg_temp.note('staff', 'g1', 0)->>'note' = 'Saturday: front seat' and pg_temp.note('staff', 'g1', 1)->>'note' = 'Sunday: brings a friend'
    and pg_temp.note('staff', 'g2', 0)->>'note' = 'Another guest' and pg_temp.note('staff', 'g2', 1) is null
    and jsonb_array_length(pg_temp.notes('staff')) = 3, 'N1 each guest and day keeps its own note; a day with none has none');
select pg_temp.save('staff', 'g1', 0, 'Saturday: edited', 1) \g /dev/null
select pg_temp.check(pg_temp.note('staff', 'g1', 0)->>'note' = 'Saturday: edited' and pg_temp.note('staff', 'g1', 1)->>'note' = 'Sunday: brings a friend'
    and pg_temp.note('staff', 'g2', 0)->>'note' = 'Another guest', 'N1 editing one day leaves the other day and the other guest alone');
select pg_temp.check(pg_temp.state() = :'s0', 'N1 four saves changed no attendance, code, guest, registration note, count, stock or gift');

-- ═════ N2 before and after check-in, and after an Undo ═════
select pg_temp.check((pg_temp.call('staff', format('select public.event_check_in(p_guest_id => %L, p_day => %L, p_attended => true, p_code => ''W12'')', pg_temp.fx('g1'), pg_temp.d(0)))->>'check_in_code') = 'W12', 'N2 a check-in works as before');
select pg_temp.check(pg_temp.note('staff', 'g1', 0) @> '{"note": "Saturday: edited", "version": 2}', 'N2 the check-in left the note as it was');
select pg_temp.state() as s1 \gset
select pg_temp.check(pg_temp.save('staff', 'g1', 0, E'After check-in\nline two', 2) @> '{"saved": true, "version": 3}', 'N2 edited after check-in, with a line break');
select pg_temp.check(pg_temp.save('staff', 'g1', 0, '  ', 3) @> '{"saved": true, "version": 4, "note": ""}', 'N2 cleared after check-in (spaces alone are no note)');
select pg_temp.check(pg_temp.note('staff', 'g1', 0) @> '{"note": "", "version": 4}', 'N2 a cleared note stays cleared, with its version');
select pg_temp.check(pg_temp.save('staff', 'g1', 0, 'Written again', 4) @> '{"saved": true, "version": 5}', 'N2 written again after it was cleared');
select pg_temp.check(pg_temp.state() = :'s1' and (select (d.check_in_code, d.checked_in_by) = ('W12', pg_temp.fx('staff')) and d.attended_at is not null
    from public.event_guest_days d where d.guest_id = pg_temp.fx('g1') and d.day = pg_temp.d(0)), 'N2 the check-in, its code and its checker are untouched by the notes');
select pg_temp.check((pg_temp.call('staff', format('select public.event_check_in(p_guest_id => %L, p_day => %L, p_attended => false, p_code => null)', pg_temp.fx('g1'), pg_temp.d(0)))->>'changed')::boolean
    and pg_temp.note('staff', 'g1', 0)->>'note' = 'Written again', 'N2 Undo clears the check-in and leaves the note');
select pg_temp.check((select count(*) = 0 from public.event_guest_days d join public.event_guests g on g.id = d.guest_id where g.event_id = pg_temp.fx('ev') and d.attended_at is not null), 'N2 nobody is checked in by a note');

-- ═════ N3 two devices ═════
select pg_temp.check(pg_temp.note('staff2', 'g1', 0) @> '{"note": "Written again", "version": 5, "updated_by_name": "D559 staff"}', 'N3 another staff member''s device reads the same note, and who wrote it');
select pg_temp.check(pg_temp.save('staff2', 'g1', 0, 'Second device', 5) @> '{"saved": true, "version": 6, "updated_by_name": "D559 staff2"}', 'N3 and can change it');
select pg_temp.check(pg_temp.save('staff', 'g1', 0, 'Typed on the old one', 5) @> '{"saved": false, "note": "Second device", "version": 6, "updated_by_name": "D559 staff2"}', 'N3 a save typed on an older version is not written: it answers the note as it is now');
select pg_temp.check(pg_temp.note('staff', 'g1', 0) @> '{"note": "Second device", "version": 6}', 'N3 and the newer note stands');
select pg_temp.check(pg_temp.save('staff2', 'g1', 0, 'Second device', 5) @> '{"saved": true, "version": 6}', 'N3 the same text sent again (the answer was lost) answers saved, with nothing written twice');
select pg_temp.check(pg_temp.save('staff', 'g2', 1, 'New here', 3) @> '{"saved": false, "note": "", "version": 0}', 'N3 a version for a note that does not exist is not written either');
select pg_temp.check(pg_temp.save('staff', 'g2', 1, '', 0) @> '{"saved": true, "version": 0}' and pg_temp.note('staff', 'g2', 1) is null, 'N3 an empty note where there is none makes no row');

-- ═════ N4 who ═════
select pg_temp.check(pg_temp.notes('owner') is not null and pg_temp.notes('owner')->'err' is null, 'N4 an Owner reads them');
select pg_temp.check(pg_temp.notes(k)->>'err' = '42501' and pg_temp.save(k, 'g1', 0, 'No', 6)->>'err' = '42501', 'N4 refused, reading and saving: ' || k)
  from unnest(array['elsewhere', 'stock', 'left', 'customer', 'anon']) k;
select pg_temp.check(pg_temp.call(k, 'select to_jsonb(count(*)) from public.event_guest_staff_notes')->>'err' = '42501'
    and pg_temp.call(k, 'with d as (delete from public.event_guest_staff_notes returning 1) select to_jsonb(count(*)) from d')->>'err' = '42501', 'N4 the table itself is closed to ' || k)
  from unnest(array['owner', 'staff', 'customer', 'anon']) k;
select pg_temp.check(pg_temp.note('staff', 'g1', 0)->>'note' = 'Second device', 'N4 and the note is as it was');

-- ═════ N5 refusals ═════
select pg_temp.check(pg_temp.save('staff', 'g1', 5, 'Wrong day', 0)->>'msg' ~ 'not one of this event', 'N5 a day the event does not have');
select pg_temp.check(pg_temp.call('staff', format('select public.event_staff_note_save(%L, %L, ''x'', 0)', gen_random_uuid(), pg_temp.d(0)))->>'msg' = 'Guest not found', 'N5 a guest who does not exist');
select pg_temp.check(pg_temp.save('staff', 'g1', 0, repeat('x', 2001), 6)->>'msg' ~ 'at most 2,000' and pg_temp.save('staff', 'g2', 1, repeat('é', 2000), 0) @> '{"saved": true}', 'N5 2,000 characters at most');

-- ═════ N6 a website guest's two records ═════
-- Their free record (cancelled when they upgrade) and their VIP record, linked as the website links them.
select pg_temp.check(pg_temp.save('staff', 'vip', 0, 'Told us at registration', 0) @> '{"saved": true, "version": 1}', 'N6 a note on the free record');
do $$
declare r uuid; v jsonb;
begin
  perform pg_temp.as_user('staff');
  v := public.event_save_guest(jsonb_build_object('event_id', pg_temp.fx('ev'), 'name', 'D559 Guest vip', 'days', jsonb_build_array(pg_temp.d(0), pg_temp.d(1))));
  insert into fx values ('vip2', (v->>'guest_id')::uuid);
  -- Sunday's note is written on the VIP record before anyone has matched it to the free one.
  perform public.event_staff_note_save(pg_temp.fx('vip2'), pg_temp.d(1), 'Before the match', 0);
  insert into public.event_registrations (event_id, registration_id, is_test, submitted_at, people_count, people_md5, referral_state)
  values (pg_temp.fx('ev'), 'REG-20261219-' || upper(substr(md5(random()::text), 1, 8)), false, now(), 1, md5('d559'), 'none') returning id into r;
  insert into public.event_registration_people (registration_ref, event_id, position, first_name, last_name, full_name, phone, phone_norm, days,
      match, upgrade_token, free_guest_id, vip_guest_id)
  values (r, pg_temp.fx('ev'), 1, 'D559', 'Guest', 'D559 Guest vip', '+6591230000', '+6591230000', array[pg_temp.d(0), pg_temp.d(1)],
      'exact', public.event_web_new_token(), pg_temp.fx('vip'), pg_temp.fx('vip2'));
  perform public.event_set_guest_cancelled(pg_temp.fx('vip'), true, 'Upgraded to VIP');
end $$;
select pg_temp.check(pg_temp.note('staff', 'vip2', 0) @> '{"note": "Told us at registration", "version": 1}', 'N6 after the upgrade the VIP record shows the note');
select pg_temp.check(pg_temp.save('staff', 'vip2', 0, 'Sits in front', 1) @> '{"saved": true, "version": 2}' and pg_temp.note('staff', 'vip', 0)->>'note' = 'Sits in front', 'N6 and edits the same note');
select pg_temp.check(pg_temp.save('staff2', 'vip', 0, 'From a page opened before the upgrade', 1) @> '{"saved": false, "note": "Sits in front"}', 'N6 a page still on the free record cannot write over it');
select pg_temp.check(pg_temp.note('staff', 'vip2', 1) @> '{"note": "Before the match", "version": 1}', 'N6 a note written on the VIP record before the match is still shown');
select pg_temp.check(pg_temp.save('staff', 'vip2', 1, 'And edited after', 1) @> '{"saved": true, "version": 2}' and pg_temp.note('staff', 'vip2', 1) @> '{"note": "And edited after", "version": 2}'
    and pg_temp.note('staff', 'vip', 1)->>'note' = 'And edited after', 'N6 and, once edited, is on both records');
select pg_temp.check(pg_temp.note('staff', 'g2', 0)->>'note' = 'Another guest', 'N6 nobody else''s note moved');

-- ═════ N7 the audit log ═════
create temp table au as select * from public.audit_logs a where a.table_name = 'event_guest_staff_notes' and a.new_data->>'event_id' = pg_temp.fx('ev')::text;
select pg_temp.check((select count(*) > 0 and bool_and(a.old_data is null and (select array_agg(k order by k) from jsonb_object_keys(a.new_data) k) = '{day,event_id,guest_id,version}'
    and a.reason is null and a.changed_by is not null and a.module = 'events') from au a), 'N7 each row names the guest, the day and who, and never holds the text');
select pg_temp.check((select string_agg(replace(a.action, 'event_staff_note_', ''), ',' order by a.action) from au a
    where a.record_id = pg_temp.fx('g1') and a.new_data->>'day' = pg_temp.d(0)::text) = 'added,added,changed,cleared',
  'N7 added, cleared, added again and changed by someone else are recorded; one person''s run of edits is one row: '
  || (select string_agg(a.action || ' v' || (a.new_data->>'version'), ', ') from au a where a.record_id = pg_temp.fx('g1') and a.new_data->>'day' = pg_temp.d(0)::text));

-- ═════ N8 nothing else reaches the notes ═════
select pg_temp.check((select string_agg(p.proname, ',' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosrc ~ 'event_guest_staff_notes') in ('event_staff_note_save,event_staff_notes_list',
    'event_staff_note_save,event_staff_notes_list,trg_event_upgrade_follow'),
  'N8 only the two staff functions name the table, and 561''s, which takes a person''s notes along when they become VIP');
select pg_temp.check(position('Second device' in pg_temp.call('staff', format('select public.event_guest_list(%L)', pg_temp.fx('ev')))::text) = 0, 'N8 the guest list (Guests tab, exports) is as before, without them');
select pg_temp.check(not exists (select 1 from pg_policies where tablename = 'event_guest_staff_notes')
    and not exists (select 1 from pg_publication_tables where tablename = 'event_guest_staff_notes')
    and not exists (select 1 from pg_depend d join pg_rewrite r on r.oid = d.objid where d.refobjid = 'public.event_guest_staff_notes'::regclass), 'N8 no policy, no realtime feed and no view gives them out');

-- ═════ N9 again, and the UNDO ═════
select set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claim.role', '', true), set_config('request.jwt.claims', '', true) \g /dev/null
select md5(string_agg(md5(pg_get_functiondef(p.oid)), '' order by p.oid::regprocedure::text)) || '/' || count(*) as fp from pg_proc p
 where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.proname not in ('event_staff_notes_list', 'event_staff_note_save') \gset
\set ON_ERROR_STOP off
savepoint again;
\ir ../../../supabase/559_staff_notes_on_the_check_in_list.sql
rollback to savepoint again;
savepoint refuse;
\ir ../undo-559.sql
rollback to savepoint refuse;
\set ON_ERROR_STOP on
select pg_temp.check(to_regclass('public.event_guest_staff_notes') is not null and pg_temp.note('staff', 'g2', 0)->>'note' = 'Another guest', 'N9 a second install and a plain UNDO change nothing while there are notes');
select set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claim.role', '', true), set_config('request.jwt.claims', '', true) \g /dev/null
select set_config('energia.undo559_delete_notes', 'on', true) \g /dev/null
\ir ../undo-559.sql
select pg_temp.check(to_regclass('public.event_guest_staff_notes') is null
    and not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('event_staff_notes_list', 'event_staff_note_save'))
    and (select md5(string_agg(md5(pg_get_functiondef(p.oid)), '' order by p.oid::regprocedure::text)) || '/' || count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f') = :'fp',
  'N9 the UNDO takes out the table and the two functions, and every other function is as it was');

do $$ declare v_n int; v_m text; begin
  select count(*), string_agg(f.msg, '; ' order by f.n) into v_n, v_m from failed f;
  if v_n > 0 then raise exception '% check(s) failed: %', v_n, v_m; end if;
  raise notice 'All 559 staff note checks passed.';
end $$;
rollback;
