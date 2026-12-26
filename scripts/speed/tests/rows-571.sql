-- Rows for the two tests of 571, made from the invoices, special sales and rentals the database has, so that the seldom parts of a page
-- are compared with something in them: unpaid invoices whose goods were taken early (the "Goods out" badge); special items and rentals
-- that wait for a warehouse, some of them with the customer already (the waiting list and its marks); rentals of a cancelled invoice still
-- to come back; invoices of late fees; the copies of invoices that were sent; stock below nothing, and just under, at and over its
-- warning mark; a voucher on a line; paid invoices cancelled since.
--
-- faster-reads-571.sql reads it inside its own transaction and rolls it back. combined-reads-571.mjs asks through PostgREST, so for that
-- one it is KEPT: on a throwaway copy only,
--   psql -X -1 -v throwaway=1 -f scripts/speed/tests/rows-571.sql
\if :{?rolled_back_after}
\elif :{?throwaway}
\else
do $$ begin raise exception 'not run: this file changes rows for good. Use a throwaway copy, with -1 -v throwaway=1'; end $$;
\endif
select current_database() = 'postgres' as on_hosted \gset
\if :on_hosted
do $$ begin raise exception 'not run: a database named postgres may be a hosted project''s'; end $$;
\endif

-- goods taken early, as the page records them ("Hand over items"), by an Owner
do $$
declare x record; n int := 0; v_owner uuid := (select id from public.profiles where role = 'owner' and is_active and deleted_at is null order by created_at, id limit 1);
begin
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', v_owner::text, true);
  for x in select i.id, min(l.product_id::text)::uuid as product_id from public.invoices i join public.invoice_items l on l.invoice_id = i.id
            where i.deleted_at is null and i.status in ('unpaid', 'partially_paid') and l.line_kind = 'product' and l.product_id is not null group by i.id order by md5(i.id::text) loop
    exit when n = 5;
    begin
      update public.store_inventory s set current_qty = greatest(s.current_qty, 5) from public.invoices i where i.id = x.id and s.store_id = i.store_id and s.product_id = x.product_id;
      perform public.record_invoice_handover(x.id, jsonb_build_object('items', jsonb_build_array(jsonb_build_object('product_id', x.product_id, 'qty', 1))), gen_random_uuid());
      n := n + 1;
    exception when others then null;   -- one that cannot be handed over (nothing left to give) is passed over
    end;
  end loop;
  perform set_config('request.jwt.claims', '', true), set_config('request.jwt.claim.sub', '', true);
  raise notice 'goods taken early on % unpaid invoices', n;
end $$;

set local session_replication_role = replica;
update store_inventory set current_qty = -2 where (store_id, product_id) in (select store_id, product_id from store_inventory order by md5(store_id::text || product_id) limit 6);
update store_inventory set current_qty = low_stock_threshold where id in (select id from store_inventory where low_stock_threshold > 0 and current_qty >= 0 order by md5(id::text || 'ls') limit 3);
update warehouse_inventory w set low_stock_threshold = 5, current_qty = 3 + k.n from (select id, row_number() over (order by md5(id::text)) as n from warehouse_inventory) k where k.id = w.id and k.n <= 4;
update special_sales set warehouse_id = null, source_store_id = null, supplier_id = null, status = 'paid' where id in (select id from special_sales order by md5(id::text) limit 9);
update rentals set warehouse_id = null, source_store_id = null, status = 'active' where id in (select id from rentals order by md5(id::text) limit 7);
update rentals set status = 'cancelled', activated_at = now(), cancelled_at = now(), stock_returned = false where id in (select id from rentals order by md5(id::text) desc limit 4);
update rentals r set late_fee_invoice_id = i.id from (select id, row_number() over (order by md5(id::text || 'lt')) as n from rentals) k
  join (select id, row_number() over (order by md5(id::text || 'lt')) as n from invoices i where deleted_at is null and not exists (select 1 from special_sales s where s.invoice_id = i.id) and not exists (select 1 from rentals o where o.invoice_id = i.id)) i on i.n = k.n where r.id = k.id and k.n <= 2;
insert into invoice_special_handover_lines(handover_id, invoice_id, invoice_item_id, line_kind, special_product_id, how, quantity, special_sale_id, rental_id)
  select gen_random_uuid(), invoice_id, coalesce(invoice_item_id, gen_random_uuid()), 'special_product', special_product_id, case when n % 2 = 0 then 'collected' else 'delivered' end, 1, id, null from (select *, row_number() over (order by md5(id::text)) as n from special_sales where invoice_id is not null) s where n <= 5
  union all select gen_random_uuid(), invoice_id, coalesce(invoice_item_id, gen_random_uuid()), 'rental', special_product_id, 'collected', quantity, null, id from (select *, row_number() over (order by md5(id::text)) as n from rentals where invoice_id is not null) r where n <= 3;
insert into storage.objects(bucket_id, name) select 'invoice-pdfs', i.store_id || '/invoice/' || i.invoice_no || case when k = 1 then '' else '-' || gen_random_uuid() end || '.pdf'
  from (select id, store_id, invoice_no, row_number() over (partition by status order by md5(id::text)) as n from invoices) i, unnest(array[1, 2]) k where i.n <= 3;
insert into document_sends(doc_kind, doc_id, doc_no, channel, sent_to, pdf_path) select 'invoice', i.id, i.invoice_no, 'whatsapp', '+65 8109 0000', o.name
  from (select name, row_number() over (order by md5(name)) as n from storage.objects where bucket_id = 'invoice-pdfs') o join invoices i on o.name ~ ('/invoice/' || i.invoice_no || '[-.]') where o.n % 2 = 0;
update invoice_items set line_voucher_id = (select id from vouchers order by id limit 1) where id in (select l.id from invoice_items l join invoices i on i.id = l.invoice_id where l.line_kind = 'product' and i.deleted_at is null and coalesce(l.line_discount_type, '') not in ('manual', 'percentage') order by md5(l.id::text || 'lv') limit 4);
update invoices set status = 'cancelled' where id in (select i.id from invoices i where i.status = 'paid' and i.deleted_at is null and i.paid_amount > 0 and exists (select 1 from invoice_payments p where p.invoice_id = i.id) order by md5(i.id::text || 'cc') limit 4);
set local session_replication_role = origin;
