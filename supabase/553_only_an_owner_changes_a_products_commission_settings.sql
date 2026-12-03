-- 553_only_an_owner_changes_a_products_commission_settings.sql
--
-- ONLY AN OWNER CHANGES A PRODUCT'S COMMISSION SETTINGS: ITS TYPE AND "NO COMMISSION FOR AFFILIATES"
--
--   The Owner's decision, 3 Dec 2026. The function fingerprint pinned below is production's after
--   552 (head 20261203082631, read with plan-backup/affiliate_rules_489/e2e493/fingerprint.sql). If
--   production differs when this is applied, it refuses and changes nothing.
--   (The number 553 is this file's name and its errors' prefix; if it changes at commit, change it
--   here, in the 553 comments inside save_product (and so its AFTER md5, also in
--   scripts/products/undo-553.sql and in the suite), and in the suite's name.)
--
-- WHAT WAS WRONG
--
--   save_product let anyone who may edit products (can_edit_products: Owner, Manager, Inventory
--   Manager) change a product's type (own / third_party / no_commission) and its No commission for
--   affiliates switch (551), and so what affiliates earn on it. Commission rates are the Owner's
--   alone since 535 (set_commission_rates).
--
-- THE RULE (the Owner, 3 Dec 2026)
--
--   1. On a product that exists, a change of product_type or of no_affiliate_commission by anyone but
--      an active Owner is refused, 42501: "Only an Owner can change a product's commission settings
--      (type or No commission for affiliates)." The Owner check is 535's (current_user_role() is
--      'owner' after require_active_staff(); anyone else, the secret key and a call with no login
--      included, is refused).
--   2. A save that leaves both as they are (the keys left out, or sent as they are) works for a
--      Manager and an Inventory Manager exactly as before.
--   3. On a product being added, whoever may add it still chooses its type (a product needs one);
--      only an Owner may add it with the switch on.
--   4. 551's rule stays: a switched product made a No-commission one has the switch cleared (an
--      Owner's save now), and true on a No-commission product is refused as before.
--   5. The audit entry (product_created / product_updated, old and new rows) as before; a refused
--      save writes nothing.
--
-- WHAT THIS LEAVES ALONE: who may add and edit products (can_edit_products), every other field and
--   check of save_product, its answer, its grants; direct writes to products stay closed to the API
--   roles (row level security, no write policy); every other function and every row.
--
-- GO-LIVE: after 552 (it refuses before it). The Products page ships with it or after it (it
--   disables the type and the switch for others); the page before it shows the server's refusal.
--
-- UNDO: scripts/products/undo-553.sql (it refuses unless save_product is exactly 553's): puts
--   save_product back exactly. Run it BEFORE any older UNDO.
--
-- NO SELF-TEST INSIDE; the suite is scripts/products/tests/commission-settings-owner-only-553.sql.
--
-- BEFORE -> AFTER
--   function fingerprint (plan-backup/affiliate_rules_489/e2e493/fingerprint.sql)
--     24d8db00a528b9e363869f348366f946/1489 -> 80ed54181bf73ddaf2b1d3c11cb2a0cf/1489
-- md5 of pg_get_functiondef, BEFORE (production after 552) -> AFTER:
--   save_product(uuid,jsonb,uuid[],uuid[])                         c825a8c75679ad3234de21914b04c29f -> aea7a7664a18830f93f3fad99ec1c949
-- RELIED ON, NOT CHANGED (production after 552; also inside the fingerprint):
--   current_user_role()                                                        e01406ca59df2dec8cb934b3de482c13
--   require_active_staff(text[])                                               93662edd89c9fe60216a7756e1f1e8e9
--   can_edit_products()                                                        9d157e1434cb0c22a833303bbbade8bb
--   is_owner_or_manager()                                                      98600ad0a0afb459eae90645dac27b08
--   write_audit(text,uuid,text,jsonb,jsonb)                                    b021548f31035c338e0545bb8fd008b1
--   set_product_prices(uuid,uuid,numeric,numeric,text)                         cda58f1502d007f759ce9dda71c97ddf
--   set_commission_rates(numeric,numeric,numeric,numeric)                      de7af0c63fc4b3e3e6372e885e18e8ee
--   trg_product_becomes_service()                                              1723255f1db309695be64e3f5f231ec9
--   trg_service_holds_no_stock()                                               ebc6332c7d5231376559f734350f5868
--
-- One transaction with its history row, by the usual wrapper; nothing else is written.

do $mig$
declare
  c_fp_before constant text := '24d8db00a528b9e363869f348366f946/1489';
  c_fp_after constant text := '80ed54181bf73ddaf2b1d3c11cb2a0cf/1489';
  c_relied constant text[] := array[
    'current_user_role()',
    'require_active_staff(text[])',
    'can_edit_products()',
    'is_owner_or_manager()',
    'write_audit(text,uuid,text,jsonb,jsonb)',
    'set_product_prices(uuid,uuid,numeric,numeric,text)',
    'set_commission_rates(numeric,numeric,numeric,numeric)',
    'trg_product_becomes_service()',
    'trg_service_holds_no_stock()'];
  c_relied_md5 constant text[] := array[
    'e01406ca59df2dec8cb934b3de482c13',
    '93662edd89c9fe60216a7756e1f1e8e9',
    '9d157e1434cb0c22a833303bbbade8bb',
    '98600ad0a0afb459eae90645dac27b08',
    'b021548f31035c338e0545bb8fd008b1',
    'cda58f1502d007f759ce9dda71c97ddf',
    'de7af0c63fc4b3e3e6372e885e18e8ee',
    '1723255f1db309695be64e3f5f231ec9',
    'ebc6332c7d5231376559f734350f5868'];
  -- The function replaced, in the order they are made: BEFORE and AFTER md5s, grants (kept).
  c_sigs constant text[] := array[
    'save_product(uuid,jsonb,uuid[],uuid[])'];
  c_before constant text[] := array[
    'c825a8c75679ad3234de21914b04c29f'];
  c_after constant text[] := array[
    'aea7a7664a18830f93f3fad99ec1c949'];
  c_acl constant text[] := array[
    'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres'];
  c_defs constant text[] := array[
$d1$CREATE OR REPLACE FUNCTION public.save_product(p_id uuid, p_fields jsonb, p_category_ids uuid[] DEFAULT NULL::uuid[], p_supplier_ids uuid[] DEFAULT NULL::uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
-- 420: the Products page's Add and Edit (STOCK-12a). The product and its
-- category and supplier links are saved together or not at all, and every
-- refusal is said. Who: can_edit_products(). p_id null adds a product.
-- p_fields: name, sku, product_type, category, brand, brand_id, uom, barcode,
-- description, supplier_name, default_cost_price, is_active; a key left out
-- keeps what is saved (on Add, the column's default). p_category_ids and
-- p_supplier_ids replace the links; null leaves them as they are. Switching a
-- product off is checked by the retire trigger.
-- 499 (the user, 7 Nov 2026): default_cost_price, shown as Price, is the selling price. When an
-- Owner or Manager saves, it is set on the Price List of every active store where it differs.
-- Left alone: a blank price; a machine on the Special page that only rents. The answer's
-- prices_set says how many stores changed.
-- 501 (the user, 7 Nov 2026): its sale price on the Special page follows too, with an Audit Log
-- entry saying what it was; special_price_set says whether it changed.
-- 551 (the Owner, 3 Dec 2026): no_affiliate_commission (true or false), "No commission for
-- affiliates" on an own or third-party product: it earns no Tier 1 or Tier 2 commission on new
-- sales and keeps its type for everything else. Refused as true on a No-commission product (it
-- earns none already); cleared when a product is made a No-commission one. In the audit entry with
-- the other fields.
-- 553 (the Owner, 3 Dec 2026): only an Owner changes a product's commission settings: its type and
-- No commission for affiliates (535's Owner check: an active Owner; anyone else, the secret key
-- included, 42501). On a product being added anyone who may add it chooses its type; only an Owner
-- sets the switch on. Every other field as before.
declare
  c_uuid constant text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
  v_role public.user_role; v_old public.products%rowtype; v_new public.products%rowtype;
  v_dup public.products%rowtype; v_id uuid; v text; v_store uuid; v_prices int := 0; v_sp record; v_special int := 0;
begin
  v_role := public.require_active_staff();  -- 420: active staff only (406)
  if v_role is not null and not public.can_edit_products() then
    raise exception 'Only an Owner, Manager or Inventory Manager can add or change products.' using errcode = '42501'; end if;
  if p_fields is null or jsonb_typeof(p_fields) <> 'object' then raise exception 'Nothing to save'; end if;
  if p_id is not null then
    select * into v_old from public.products where id = p_id for update;
    if not found then raise exception 'Product not found'; end if;
    if v_old.deleted_at is not null then raise exception 'This product is deleted. Restore it first.'; end if;
    v_new := v_old;
  else
    v_new.product_type := 'own'; v_new.uom := 'pcs'; v_new.default_cost_price := 0; v_new.is_active := true;
    v_new.no_affiliate_commission := false;  -- 551
  end if;

  if p_fields ? 'name' then v_new.name := nullif(btrim(coalesce(p_fields->>'name', '')), ''); end if;
  if p_fields ? 'sku' then v_new.sku := nullif(btrim(coalesce(p_fields->>'sku', '')), ''); end if;
  if v_new.name is null then raise exception 'Product name is required.'; end if;
  if v_new.sku is null then raise exception 'SKU / product code is required.'; end if;
  if p_fields ? 'product_type' then
    if coalesce(p_fields->>'product_type', '') not in ('own', 'third_party', 'no_commission') then
      raise exception 'Choose the product type.'; end if;
    v_new.product_type := (p_fields->>'product_type')::public.product_type;
  end if;
  -- 551: No commission for affiliates.
  if p_fields ? 'no_affiliate_commission' then
    if jsonb_typeof(p_fields->'no_affiliate_commission') is distinct from 'boolean' then
      raise exception 'No commission for affiliates must be ticked or not.'; end if;
    v_new.no_affiliate_commission := (p_fields->>'no_affiliate_commission')::boolean;
  end if;
  if v_new.product_type = 'no_commission' and v_new.no_affiliate_commission then
    if p_fields->'no_affiliate_commission' = 'true'::jsonb then
      raise exception 'A No-commission product earns no affiliate commission already. Untick No commission for affiliates.'; end if;
    v_new.no_affiliate_commission := false;
  end if;
  -- 553: the commission settings are the Owner's (a key sent as it is changes nothing and is not refused).
  if public.current_user_role() is distinct from 'owner'
     and (case when p_id is null then coalesce(v_new.no_affiliate_commission, false)
               else v_new.product_type is distinct from v_old.product_type
                    or v_new.no_affiliate_commission is distinct from v_old.no_affiliate_commission end) then
    raise exception 'Only an Owner can change a product''s commission settings (type or No commission for affiliates).' using errcode = '42501'; end if;
  if p_fields ? 'uom' then v_new.uom := coalesce(nullif(btrim(coalesce(p_fields->>'uom', '')), ''), 'pcs'); end if;
  if p_fields ? 'default_cost_price' then
    v := btrim(coalesce(p_fields->>'default_cost_price', '0'));
    if v !~ '^[0-9]{1,10}(\.[0-9]{1,2})?$' then
      raise exception 'Price must be 0 or more, with at most 2 decimal places.'; end if;
    v_new.default_cost_price := v::numeric;
  end if;
  if p_fields ? 'is_active' then
    if jsonb_typeof(p_fields->'is_active') <> 'boolean' then raise exception 'Active must be ticked or not.'; end if;
    v_new.is_active := (p_fields->>'is_active')::boolean;
  end if;
  if p_fields ? 'brand_id' then
    v := nullif(btrim(coalesce(p_fields->>'brand_id', '')), '');
    -- A deleted brand the product already has may stay; a new one may not.
    if v is not null and (v !~* c_uuid or not exists (select 1 from public.brands b where b.id = v::uuid
                                                       and (b.deleted_at is null or b.id = v_old.brand_id))) then
      raise exception 'Choose a brand from the list.'; end if;
    v_new.brand_id := v::uuid;
  end if;
  if p_fields ? 'category' then v_new.category := nullif(btrim(coalesce(p_fields->>'category', '')), ''); end if;
  if p_fields ? 'brand' then v_new.brand := nullif(btrim(coalesce(p_fields->>'brand', '')), ''); end if;
  if p_fields ? 'barcode' then v_new.barcode := nullif(btrim(coalesce(p_fields->>'barcode', '')), ''); end if;
  if p_fields ? 'description' then v_new.description := nullif(btrim(coalesce(p_fields->>'description', '')), ''); end if;
  if p_fields ? 'supplier_name' then v_new.supplier_name := nullif(btrim(coalesce(p_fields->>'supplier_name', '')), ''); end if;

  -- A SKU is unique over every product, deleted ones included.
  select * into v_dup from public.products p where p.sku = v_new.sku and p.id is distinct from p_id limit 1;
  if found then
    if v_dup.deleted_at is not null then
      raise exception 'That SKU belongs to a deleted product (%). Tick "Show deleted" and restore it instead.', v_dup.name; end if;
    raise exception 'That SKU already exists (%). Use a unique product code.', v_dup.name;
  end if;
  -- A link the product already has stays even when its category or supplier
  -- was deleted since (the page keeps it); a new link must be to a live one.
  if exists (select 1 from unnest(coalesce(p_category_ids, '{}'::uuid[])) x
              where x is null or not exists (select 1 from public.categories c where c.id = x
                and (c.deleted_at is null or exists (select 1 from public.product_categories pc
                                                      where pc.product_id = p_id and pc.category_id = x)))) then
    raise exception 'A chosen category no longer exists. Refresh the page and try again.'; end if;
  if exists (select 1 from unnest(coalesce(p_supplier_ids, '{}'::uuid[])) x
              where x is null or not exists (select 1 from public.suppliers s where s.id = x
                and (s.deleted_at is null or exists (select 1 from public.product_suppliers ps
                                                      where ps.product_id = p_id and ps.supplier_id = x)))) then
    raise exception 'A chosen supplier no longer exists. Refresh the page and try again.'; end if;

  begin
    if p_id is null then
      insert into public.products (name, sku, product_type, category, brand, brand_id, uom, barcode, description,
                                   supplier_name, default_cost_price, is_active, no_affiliate_commission)
      values (v_new.name, v_new.sku, v_new.product_type, v_new.category, v_new.brand, v_new.brand_id, v_new.uom,
              v_new.barcode, v_new.description, v_new.supplier_name, v_new.default_cost_price, v_new.is_active,
              v_new.no_affiliate_commission)
      returning id into v_id;
    else
      update public.products
         set name = v_new.name, sku = v_new.sku, product_type = v_new.product_type, category = v_new.category,
             brand = v_new.brand, brand_id = v_new.brand_id, uom = v_new.uom, barcode = v_new.barcode,
             description = v_new.description, supplier_name = v_new.supplier_name,
             default_cost_price = v_new.default_cost_price, is_active = v_new.is_active,
             no_affiliate_commission = v_new.no_affiliate_commission, updated_at = now()
       where id = p_id;
      v_id := p_id;
    end if;
  exception when unique_violation then
    raise exception 'That SKU already exists. Use a unique product code.';
  end;

  if p_category_ids is not null then
    delete from public.product_categories pc where pc.product_id = v_id and not (pc.category_id = any (p_category_ids));
    insert into public.product_categories (product_id, category_id)
    select distinct v_id, x from unnest(p_category_ids) x on conflict do nothing;
  end if;
  if p_supplier_ids is not null then
    delete from public.product_suppliers ps where ps.product_id = v_id and not (ps.supplier_id = any (p_supplier_ids));
    insert into public.product_suppliers (product_id, supplier_id)
    select distinct v_id, x from unnest(p_supplier_ids) x on conflict do nothing;
  end if;

  perform public.write_audit('products', v_id, case when p_id is null then 'product_created' else 'product_updated' end,
    case when p_id is null then null else to_jsonb(v_old) end,
    (select to_jsonb(p) from public.products p where p.id = v_id)
      || jsonb_build_object('category_ids', p_category_ids, 'supplier_ids', p_supplier_ids));
  -- 499: the Price List page's own function, as the caller, with its Audit Log entry.
  if v_new.default_cost_price > 0 and public.is_owner_or_manager()
     and not exists (select 1 from public.special_products sp
                      where sp.product_id = v_id and sp.deleted_at is null and sp.sale_price = 0) then
    for v_store in
      select st.id from public.stores st
       where st.deleted_at is null and st.is_active
         and not exists (select 1 from public.store_product_prices s
                          where s.store_id = st.id and s.product_id = v_id and s.deleted_at is null
                            and s.selling_price = v_new.default_cost_price)
       order by st.id
    loop
      perform public.set_product_prices(v_store, v_id, v_new.default_cost_price, v_new.default_cost_price, 'available');
      v_prices := v_prices + 1;
    end loop;
    -- 501: the check above has left out a machine that only rents.
    for v_sp in select sp.id, sp.name, sp.sku, sp.sale_price from public.special_products sp
                 where sp.product_id = v_id and sp.deleted_at is null and sp.sale_price <> v_new.default_cost_price
    loop
      update public.special_products set sale_price = v_new.default_cost_price where id = v_sp.id;
      perform public.write_audit_ex('special_products', v_sp.id, 'special_product_sale_price',
        jsonb_build_object('sale_price', v_sp.sale_price),
        jsonb_build_object('sale_price', v_new.default_cost_price, 'product', v_sp.name, 'sku', v_sp.sku), 'catalogue', null, null);
      v_special := v_special + 1;
    end loop;
  end if;
  return jsonb_build_object('success', true, 'product_id', v_id, 'created', p_id is null, 'prices_set', v_prices, 'special_price_set', v_special);
end $function$
$d1$];
  v_path text := current_setting('search_path');
  v_lock text := current_setting('lock_timeout');
  v_fp text; v_done int := 0; v_bad text := ''; i int;
begin
  perform set_config('search_path', 'public', true);
  perform set_config('lock_timeout', '5s', true);

  -- 1. Checks: nothing is changed before all of them pass.
  select md5(string_agg(md5(pg_get_functiondef(p.oid)), '' order by p.oid::regprocedure::text)) || '/' || count(*) into v_fp
    from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f';
  for i in 1 .. cardinality(c_sigs) loop
    if to_regprocedure('public.' || c_sigs[i]) is null then
      raise exception '553: public.% is missing. Nothing was changed.', c_sigs[i]; end if;
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_sigs[i]))) = c_after[i] then v_done := v_done + 1; end if;
  end loop;
  if v_fp = c_fp_after and v_done = cardinality(c_sigs) then
    raise exception '553 is already in on this database; nothing was changed.'; end if;
  if v_done > 0 then
    raise exception '553: part of it is there (% of % functions changed), but 553 is not in as made. Re-read them before applying; nothing was changed.',
      v_done, cardinality(c_sigs); end if;
  if v_fp is distinct from c_fp_before then
    raise exception '553: the functions are not production''s after 552 (fingerprint %, expected %). Nothing was changed.', v_fp, c_fp_before; end if;
  for i in 1 .. cardinality(c_sigs) loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_sigs[i]))) <> c_before[i] then
      raise exception '553: public.% is not the version this was tested against. Nothing was changed.', c_sigs[i]; end if;
    if (select coalesce(string_agg(x::text, ',' order by x::text), '') from pg_proc p, unnest(p.proacl) x
         where p.oid = to_regprocedure('public.' || c_sigs[i])) is distinct from c_acl[i] then
      raise exception '553: the grants of public.% are not the tested ones. Nothing was changed.', c_sigs[i]; end if;
  end loop;
  for i in 1 .. cardinality(c_relied) loop
    if to_regprocedure('public.' || c_relied[i]) is null
       or md5(pg_get_functiondef(to_regprocedure('public.' || c_relied[i]))) <> c_relied_md5[i] then
      raise exception '553: public.% is missing or not the version this was tested against. Nothing was changed.', c_relied[i]; end if;
  end loop;
  for i in 1 .. cardinality(c_defs) loop
    if md5(c_defs[i]) <> c_after[i] then v_bad := v_bad || format(' %s=%s', c_sigs[i], md5(c_defs[i])); end if;
  end loop;
  if v_bad <> '' then
    raise exception '553: the text is not the tested one:%. Nothing was changed.', v_bad; end if;

  -- 2. Install.
  for i in 1 .. cardinality(c_defs) loop
    execute c_defs[i];
  end loop;

  -- 3. Checks after installing.
  for i in 1 .. cardinality(c_sigs) loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_sigs[i]))) <> c_after[i]
       or (select coalesce(string_agg(x::text, ',' order by x::text), '') from pg_proc p, unnest(p.proacl) x
            where p.oid = to_regprocedure('public.' || c_sigs[i])) is distinct from c_acl[i]
       or (select pg_get_userbyid(p.proowner) from pg_proc p where p.oid = to_regprocedure('public.' || c_sigs[i])) <> 'postgres' then
      raise exception '553: public.% was made other than tested (its text, grants or owner)', c_sigs[i]; end if;
  end loop;
  for i in 1 .. cardinality(c_relied) loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_relied[i]))) <> c_relied_md5[i] then
      raise exception '553: public.% changed', c_relied[i]; end if;
  end loop;
  select md5(string_agg(md5(pg_get_functiondef(p.oid)), '' order by p.oid::regprocedure::text)) || '/' || count(*) into v_fp
    from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f';
  if v_fp is distinct from c_fp_after then
    raise exception '553: the function fingerprint after installing is % , not the tested %', v_fp, c_fp_after; end if;

  perform set_config('lock_timeout', v_lock, true);
  perform set_config('search_path', v_path, true);
  perform pg_notify('pgrst', 'reload schema');
end $mig$;
