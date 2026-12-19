-- 559_staff_notes_on_the_check_in_list.sql
--
-- STAFF NOTES ON THE CHECK-IN LIST: ONE SHARED NOTE PER EVENT, GUEST AND DAY (the owner, 19 Dec 2026)
--
--   A new table and two new functions; no existing function, table, row or grant changes. The Events
--   page's Check-in tab shows a "Staff notes" box on each guest's row, saved as staff type.
--
--   * One note per guest and event day: a guest who comes on two days has two notes.
--   * It is not the Code and not the registration Note (event_guests.notes), and a save writes only
--     here: never a check-in, a code, a count or a gift. Undoing a check-in leaves it.
--   * A website guest's two records (free, then VIP) share their notes, as they share their planning
--     answers (event_planning_anchor): an upgrade, or its undoing, does not lose a note. One written
--     on a VIP record before it was matched to their free one is still shown after.
--   * A save names the version it was typed on. If someone else has changed the note since, it is not
--     overwritten: the answer is { saved: false } with the note as it is now, and the page asks. The
--     same text again answers saved (a retry after a lost answer).
--   * Who: exactly who works the check-in list (require_active_staff, inventory_manager_guard and
--     event_can_run, as event_guest_list and event_check_in). The table gives anon and authenticated
--     nothing (row level security on, no policy); the event's website, the guests and the affiliates
--     have no way to it.
--   * The audit log records who added, changed or cleared a note and for which day, never its text
--     (managers of any store read the log): one row for a run of saves by one person.
--
-- GO-LIVE: before the app release (an app without it hides the box). It refuses, changing nothing, if
--   it is in already or a function it relies on is not production's of 19 Dec 2026.
-- UNDO: scripts/events/undo-559.sql (it deletes the notes; it refuses while there are any unless told).
-- TESTS: scripts/events/tests/staff-notes-559.sql.
do $guard$
declare
  c_relied constant text[] := array[
    'require_active_staff(text[])',    '93662edd89c9fe60216a7756e1f1e8e9',
    'inventory_manager_guard(text)',   'c470323811ae7acd8049d51f9c2d8f6f',
    'event_can_run(uuid)',             '24917177a9629a622554f7dac03365dc',
    'event_planning_anchor(uuid)',     '08c0ac4f5dd327ac749f77a9db9fa73a',
    'write_audit_ex(text,uuid,text,jsonb,jsonb,text,text,uuid,text,text)', '6f3e0aa6b4b117c160d8c4e488bb29ed'];
begin
  if to_regclass('public.event_guest_staff_notes') is not null
     or exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace
                 and p.proname in ('event_staff_notes_list', 'event_staff_note_save')) then
    raise exception '559: it is in already. Nothing was changed.'; end if;
  for i in 1 .. cardinality(c_relied) by 2 loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_relied[i]))) is distinct from c_relied[i + 1] then
      raise exception '559: public.% is not the one this was tested with. Nothing was changed.', c_relied[i]; end if;
  end loop;
end $guard$;

create table public.event_guest_staff_notes (
  guest_id   uuid not null references public.event_guests(id) on delete cascade,
  day        date not null,
  note       text not null default '' constraint event_guest_staff_notes_length check (char_length(note) <= 2000),
  version    integer not null default 1 constraint event_guest_staff_notes_version check (version >= 1),
  updated_by uuid references public.profiles(id) on delete set null,
  updated_at timestamptz not null default now(),
  primary key (guest_id, day)
);
comment on table public.event_guest_staff_notes is
  '559: staff''s own note about a guest on one event day, from the Check-in list. Private to staff: only event_staff_notes_list and event_staff_note_save reach it.';
alter table public.event_guest_staff_notes enable row level security;
revoke all on table public.event_guest_staff_notes from public, anon, authenticated;

create function public.event_staff_notes_list(p_event_id uuid) returns jsonb
language plpgsql stable security definer set search_path to 'public', 'pg_temp' as $function$
begin
  -- 559: the staff notes of an event's guests, per guest record shown and day, for whoever sees the
  -- guest list. A cleared note is listed too (''), so that the page knows its version.
  perform public.require_active_staff();
  perform public.inventory_manager_guard('stock');
  if not public.event_can_run(p_event_id) then
    raise exception 'You do not have access to this event' using errcode = '42501'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('guest_id', s.id, 'day', s.day, 'note', s.note, 'version', s.version,
                                        'updated_at', s.updated_at, 'updated_by_name', s.full_name) order by s.id, s.day)
      from (select distinct on (g.id, n.day) g.id, n.day, n.note, n.version, n.updated_at, pr.full_name
              from public.event_guests g
              cross join lateral (select public.event_planning_anchor(g.id) as anchor offset 0) an
              join public.event_guest_staff_notes n on n.guest_id in (an.anchor, g.id)
              left join public.profiles pr on pr.id = n.updated_by
             where g.event_id = p_event_id
             order by g.id, n.day, (n.guest_id = an.anchor) desc) s), '[]'::jsonb);
end $function$;

create function public.event_staff_note_save(p_guest_id uuid, p_day date, p_note text, p_version integer) returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $function$
declare g public.event_guests%rowtype; o public.event_guest_staff_notes%rowtype; n public.event_guest_staff_notes%rowtype;
  v_anchor uuid; v_note text;
begin
  -- 559: one guest's staff note for one event day, typed on version p_version (0: none yet). It writes
  -- this note and nothing else. Changed by someone else since: { saved: false } and the note as it is.
  perform public.require_active_staff();
  perform public.inventory_manager_guard('stock');
  select * into g from public.event_guests where id = p_guest_id;
  if not found then raise exception 'Guest not found'; end if;
  if not exists (select 1 from public.events e where e.id = g.event_id and e.deleted_at is null) then
    raise exception 'Event not found'; end if;
  if not public.event_can_run(g.event_id) then
    raise exception 'You do not have access to this event' using errcode = '42501'; end if;
  if p_day is null or not exists (select 1 from public.event_days d where d.event_id = g.event_id and d.day = p_day) then
    raise exception 'That day is not one of this event''s days'; end if;
  v_note := coalesce(p_note, '');
  if v_note !~ '\S' then v_note := ''; end if;
  if char_length(v_note) > 2000 then raise exception 'Staff notes are at most 2,000 characters'; end if;

  v_anchor := public.event_planning_anchor(g.id);
  perform pg_advisory_xact_lock(hashtextextended('event-staff-note:' || v_anchor::text || ':' || p_day::text, 0));
  -- The note shown (as event_staff_notes_list): the person's, or the one on this record from before they were matched.
  select * into o from public.event_guest_staff_notes x where x.day = p_day and x.guest_id in (v_anchor, g.id)
   order by (x.guest_id = v_anchor) desc limit 1;
  if coalesce(o.note, '') = v_note then
    n := o;
  elsif coalesce(o.version, 0) <> coalesce(p_version, 0) then
    return jsonb_build_object('saved', false, 'guest_id', g.id, 'day', p_day, 'note', coalesce(o.note, ''),
      'version', coalesce(o.version, 0), 'updated_at', o.updated_at,
      'updated_by_name', (select pr.full_name from public.profiles pr where pr.id = o.updated_by));
  else
    insert into public.event_guest_staff_notes (guest_id, day, note, version, updated_by)
    values (v_anchor, p_day, v_note, coalesce(o.version, 0) + 1, auth.uid())
    on conflict (guest_id, day) do update
       set note = excluded.note, version = excluded.version, updated_by = excluded.updated_by, updated_at = now()
    returning * into n;
    -- The page saves as staff type: one audit row for a run of saves by one person, and never the text.
    if o.guest_id is null or v_note = '' or o.note = '' or o.updated_by is distinct from auth.uid()
       or o.updated_at < now() - interval '10 minutes' then
      perform public.write_audit_ex('event_guest_staff_notes', v_anchor,
        case when v_note = '' then 'event_staff_note_cleared' when coalesce(o.note, '') = '' then 'event_staff_note_added'
             else 'event_staff_note_changed' end,
        null, jsonb_build_object('event_id', g.event_id, 'guest_id', g.id, 'day', p_day, 'version', n.version), 'events', null, null);
    end if;
  end if;
  return jsonb_build_object('saved', true, 'guest_id', g.id, 'day', p_day, 'note', v_note, 'version', coalesce(n.version, 0),
    'updated_at', n.updated_at, 'updated_by_name', (select pr.full_name from public.profiles pr where pr.id = n.updated_by));
end $function$;

revoke all on function public.event_staff_notes_list(uuid) from public, anon;
revoke all on function public.event_staff_note_save(uuid, date, text, integer) from public, anon;
grant execute on function public.event_staff_notes_list(uuid) to authenticated, service_role;
grant execute on function public.event_staff_note_save(uuid, date, text, integer) to authenticated, service_role;

do $check$
begin
  if exists (select 1 from unnest(array['anon', 'authenticated']) r, unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) p
              where has_table_privilege(r, 'public.event_guest_staff_notes', p))
     or not (select c.relrowsecurity from pg_class c where c.oid = 'public.event_guest_staff_notes'::regclass)
     or has_function_privilege('anon', 'public.event_staff_notes_list(uuid)', 'execute')
     or has_function_privilege('anon', 'public.event_staff_note_save(uuid,date,text,integer)', 'execute')
     or not has_function_privilege('authenticated', 'public.event_staff_notes_list(uuid)', 'execute')
     or not has_function_privilege('authenticated', 'public.event_staff_note_save(uuid,date,text,integer)', 'execute') then
    raise exception '559: the grants are not the tested ones'; end if;
  perform pg_notify('pgrst', 'reload schema');
end $check$;
