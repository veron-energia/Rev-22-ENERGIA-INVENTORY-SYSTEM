-- Undoes supabase/559_staff_notes_on_the_check_in_list.sql: the two functions and the table, and the
-- notes with it. The app hides the Staff notes box when the functions are gone.
-- While there are notes it refuses, unless the same session first runs:
--   select set_config('energia.undo559_delete_notes', 'on', true);
do $undo$
begin
  if to_regclass('public.event_guest_staff_notes') is null then raise exception 'undo-559: 559 is not in'; end if;
  lock table public.event_guest_staff_notes in access exclusive mode;
  if exists (select 1 from public.event_guest_staff_notes where note <> '')
     and coalesce(current_setting('energia.undo559_delete_notes', true), '') <> 'on' then
    raise exception 'undo-559: there are staff notes, and this deletes them. Nothing was changed.'; end if;
  drop function public.event_staff_note_save(uuid, date, text, integer);
  drop function public.event_staff_notes_list(uuid);
  drop table public.event_guest_staff_notes;
  perform pg_notify('pgrst', 'reload schema');
end $undo$;
