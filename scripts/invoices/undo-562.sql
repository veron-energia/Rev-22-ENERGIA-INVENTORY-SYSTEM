-- Undoes supabase/562_someone_who_left_stays_on_the_invoices_they_served.sql: update_invoice_internal is production's
-- of 20 Dec 2026 again, so an invoice served by someone whose login is off is refused again when its lines change.
-- No invoice, payment, stock or commission changes, and corrections saved meanwhile stay as they are.
-- In ONE transaction (begin; this file; commit;). It refuses, changing nothing, if 562 is not in or the function was
-- changed after it. The 562 line in supabase_migrations.schema_migrations stays: take it out, or note this beside it.
set local lock_timeout = '5s';
do $undo562$
declare
  c_sig   constant text := 'update_invoice_internal(uuid,uuid,uuid,jsonb,numeric,text,uuid,jsonb,text,boolean)';
  c_now   constant text := '5eb6b5454d902616cad9696d2fb47a8b';  -- 562's
  c_after constant text := 'cb4e74753473e6765a737b37432b3b26';  -- production's of 20 Dec 2026, before 562
  c_acl   constant text := 'postgres=X/postgres,service_role=X/postgres';
  c_old constant text[] := array[
$a$  v_ss jsonb; v_ss_id uuid; v_ss_role user_role;
  v562_on uuid[];  -- 562: who is on Served by before this save
$a$,
$a$  v562_on := array(select staff_id from public.invoice_service_staff where invoice_id = p_invoice_id);  -- 562
  delete from public.invoice_service_staff where invoice_id = p_invoice_id;
$a$,
$a$    -- 562 (the owner, 20 Dec 2026): someone already on this invoice stays on it, also once their login is
    -- off or their role has changed: they did serve it. Only a person being added is checked.
    if not v_ss_id = any(v562_on) then
      select role into v_ss_role from public.profiles where id = v_ss_id and is_active = true and deleted_at is null;
      if v_ss_role is null then raise exception 'A selected service staff was not found or is inactive'; end if;
      if v_ss_role not in ('owner','manager','staff') then
        raise exception 'Service staff must be Owner, Manager, or Staff (got %)', v_ss_role;
      end if;
    end if;
$a$];
  c_new constant text[] := array[
$n$  v_ss jsonb; v_ss_id uuid; v_ss_role user_role;
$n$,
$n$  delete from public.invoice_service_staff where invoice_id = p_invoice_id;
$n$,
$n$    select role into v_ss_role from public.profiles where id = v_ss_id and is_active = true and deleted_at is null;
    if v_ss_role is null then raise exception 'A selected service staff was not found or is inactive'; end if;
    if v_ss_role not in ('owner','manager','staff') then
      raise exception 'Service staff must be Owner, Manager, or Staff (got %)', v_ss_role;
    end if;
$n$];
  f oid := to_regprocedure('public.' || c_sig);
  d text := pg_get_functiondef(to_regprocedure('public.' || c_sig));
  v_acl text := (select string_agg(x::text, ',' order by x::text collate "C") from pg_proc p, unnest(p.proacl) x where p.oid = f);
begin
  if current_setting('lock_timeout') <> '5s' then
    raise exception 'undo-562: run it in one transaction (begin; this file; commit;). Nothing was changed.'; end if;
  if md5(d) = c_after then raise exception 'undo-562: 562 is not in. Nothing was changed.'; end if;
  if md5(d) is distinct from c_now then
    raise exception 'undo-562: public.update_invoice_internal is not the one this was tested with (md5 %). Nothing was changed.', coalesce(md5(d), 'missing'); end if;
  if v_acl is distinct from c_acl then
    raise exception 'undo-562: the rights on public.update_invoice_internal are not as tested (%). Nothing was changed.', v_acl; end if;
  for i in 1 .. cardinality(c_old) loop
    if (length(d) - length(replace(d, c_old[i], ''))) / length(c_old[i]) <> 1 then
      raise exception 'undo-562: part % is not in the function exactly once. Nothing was changed.', i; end if;
    d := replace(d, c_old[i], c_new[i]);
  end loop;
  if md5(d) <> c_after then raise exception 'undo-562: the new text is not the tested one (md5 %). Nothing was changed.', md5(d); end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> c_after
     or (select string_agg(x::text, ',' order by x::text collate "C") from pg_proc p, unnest(p.proacl) x where p.oid = f) is distinct from c_acl then
    raise exception 'undo-562: it was not installed as tested. Nothing was changed.'; end if;
end $undo562$;
