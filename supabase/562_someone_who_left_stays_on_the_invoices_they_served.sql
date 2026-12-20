-- 562_someone_who_left_stays_on_the_invoices_they_served.sql
--
-- SOMEONE WHO SERVED AN INVOICE STAYS ON IT WHEN IT IS CORRECTED, ALSO AFTER THEY HAVE LEFT (the owner, 20 Dec 2026)
--
-- WHAT WAS WRONG
--   Correct Invoice and Edit Invoice write the invoice's Served by again whenever a line, a discount or Served by
--   changes, and took only people who are active today. An invoice served by someone whose login had since been
--   switched off was refused ("A selected service staff was not found or is inactive"). The form had no chip for
--   that person, so nobody could untick them either. 341 invoices were stuck on 20 Dec 2026, and everyone who leaves
--   would have added theirs.
--
-- THE RULE
--   * Someone already on the invoice's Served by stays on it, whatever has become of their login or their role since.
--     They did serve it, and Sales by Service Staff shares the sale among the people listed.
--   * Someone being ADDED must be an active Owner, Manager or Staff member, as before, with the same two messages.
--     Someone unticked is off the invoice once it is saved; after that, putting them back is adding them.
--
-- CHANGED: update_invoice_internal, the lines marked 562. correct_invoice is its only caller.
-- LEFT ALONE: new invoices and split packages (everyone on them must be active), exchanges (their staff are chosen
--   afresh each time), set_invoice_service_staff (no page uses it), and staff commission (shared among the store's
--   active staff, whoever served). Applying this changes no invoice, payment, stock or commission.
-- PAGE: src/pages/InvoicesPage.tsx shows that person as a ticked chip that can be unticked. Either part can go first:
--   the page alone is refused as before; this alone saves the person without showing them.
-- GO-LIVE: in ONE transaction (it refuses otherwise). It refuses, changing nothing, if it is in already, or if the
--   function or its rights are not production's of 20 Dec 2026.
-- UNDO: scripts/invoices/undo-562.sql.
-- TESTS: scripts/invoices/tests/former-staff-served-by-562.sql, former-staff-served-by-562.test.mjs.
set local lock_timeout = '5s';
do $m562$
declare
  c_sig   constant text := 'update_invoice_internal(uuid,uuid,uuid,jsonb,numeric,text,uuid,jsonb,text,boolean)';
  c_now   constant text := 'cb4e74753473e6765a737b37432b3b26';  -- production's of 20 Dec 2026
  c_after constant text := '5eb6b5454d902616cad9696d2fb47a8b';  -- with the lines marked 562
  c_acl   constant text := 'postgres=X/postgres,service_role=X/postgres';
  c_old constant text[] := array[
$a$  v_ss jsonb; v_ss_id uuid; v_ss_role user_role;
$a$,
$a$  delete from public.invoice_service_staff where invoice_id = p_invoice_id;
$a$,
$a$    select role into v_ss_role from public.profiles where id = v_ss_id and is_active = true and deleted_at is null;
    if v_ss_role is null then raise exception 'A selected service staff was not found or is inactive'; end if;
    if v_ss_role not in ('owner','manager','staff') then
      raise exception 'Service staff must be Owner, Manager, or Staff (got %)', v_ss_role;
    end if;
$a$];
  c_new constant text[] := array[
$n$  v_ss jsonb; v_ss_id uuid; v_ss_role user_role;
  v562_on uuid[];  -- 562: who is on Served by before this save
$n$,
$n$  v562_on := array(select staff_id from public.invoice_service_staff where invoice_id = p_invoice_id);  -- 562
  delete from public.invoice_service_staff where invoice_id = p_invoice_id;
$n$,
$n$    -- 562 (the owner, 20 Dec 2026): someone already on this invoice stays on it, also once their login is
    -- off or their role has changed: they did serve it. Only a person being added is checked.
    if not v_ss_id = any(v562_on) then
      select role into v_ss_role from public.profiles where id = v_ss_id and is_active = true and deleted_at is null;
      if v_ss_role is null then raise exception 'A selected service staff was not found or is inactive'; end if;
      if v_ss_role not in ('owner','manager','staff') then
        raise exception 'Service staff must be Owner, Manager, or Staff (got %)', v_ss_role;
      end if;
    end if;
$n$];
  f oid := to_regprocedure('public.' || c_sig);
  d text := pg_get_functiondef(to_regprocedure('public.' || c_sig));
  v_acl text := (select string_agg(x::text, ',' order by x::text collate "C") from pg_proc p, unnest(p.proacl) x where p.oid = f);
begin
  if current_setting('lock_timeout') <> '5s' then
    raise exception '562: run it in one transaction (begin; this file; commit;). Nothing was changed.'; end if;
  if md5(d) = c_after then raise exception '562: it is in already. Nothing was changed.'; end if;
  if md5(d) is distinct from c_now then
    raise exception '562: public.update_invoice_internal is not the one this was tested with (md5 %). Nothing was changed.', coalesce(md5(d), 'missing'); end if;
  if v_acl is distinct from c_acl then
    raise exception '562: the rights on public.update_invoice_internal are not as tested (%). Nothing was changed.', v_acl; end if;
  for i in 1 .. cardinality(c_old) loop
    if (length(d) - length(replace(d, c_old[i], ''))) / length(c_old[i]) <> 1 then
      raise exception '562: part % is not in the function exactly once. Nothing was changed.', i; end if;
    d := replace(d, c_old[i], c_new[i]);
  end loop;
  if md5(d) <> c_after then raise exception '562: the new text is not the tested one (md5 %). Nothing was changed.', md5(d); end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> c_after
     or (select string_agg(x::text, ',' order by x::text collate "C") from pg_proc p, unnest(p.proacl) x where p.oid = f) is distinct from c_acl then
    raise exception '562: it was not installed as tested. Nothing was changed.'; end if;
end $m562$;
