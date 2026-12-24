-- 570_an_exchange_invoice_can_be_corrected.sql
--
-- CORRECT INVOICE WORKS ON THE INVOICE OF AN EXCHANGE (the Owner, 24 Dec 2026)
--
-- WHAT WAS WRONG
--   An Owner or Manager may correct everything on an exchange's replacement invoice but its lines (457, the Owner, 22 Oct 2026).
--   From the Invoices page every save was refused ("An exchange invoice is system-generated and cannot be edited"), a note as
--   well: the page sends 0 for "no manual discount", the invoice holds none, and the two were taken for a change. "Served by" was
--   refused whatever was sent. Nor did anything keep such an invoice with its exchange: at its store, with its customer, on its date.
--
-- THE RULE
--   1. Corrected as on any other invoice, with a reason: notes, the printed note, who served, who raised it, the referrer, the
--      customer, the date and the payments. No discount is no discount, sent as 0 or as none.
--   2. The exchange's own, refused in words: its items, quantities, prices, discount and the reason for it, and its store, where the
--      goods moved.
--   3. The date follows the rule for exchanges (424, the Owner, 9 Oct 2026): from the 1st of this month, as an earlier month may
--      already be in Xero, and not before the original sale; nor after a later exchange of its own goods, whose original sale it is.
--      An exchange from an earlier month keeps its date. A payment keeps its own date, as on any other invoice.
--   4. The exchange follows its invoice in what the Exchanges page, its printed copy and its report show: the customer, the date and
--      who raised it. Only what was corrected, with an entry in the audit log (exchange_corrected). It is raised by an active Owner,
--      Admin, Manager or Staff member, as the exchange itself asks (set_exchange_details). Whoever corrects it has access to its store.
--   5. An exchange with nothing to pay stays paid (568), also one given free of charge, which a correction would have turned into
--      Completed FOC; the summary before saving says so.
--   6. A NEW exchange's invoice is signed by the person chosen under "Raised by", as the exchange's own copy is, and no longer by
--      whoever was signed in. Invoices made until now stay as they are; "Raised by" can be corrected on them (1).
--
-- CHANGED, the lines marked 570: correct_invoice (1 to 4), preview_invoice_correction (5), create_exchange_invoice (6).
-- LEFT ALONE: every other invoice (each new line asks for an exchange's); update_invoice_internal, which still takes no exchange
--   invoice; who may correct one (Owners and Managers); commission; exchanges stay final. Applying this changes no invoice,
--   exchange, payment, stock or commission.
-- PAGE: src/pages/InvoicesPage.tsx shows items, discount and store locked on such an invoice; src/pages/ExchangesPage.tsx prints the
--   payments as they stand on it. This goes first; the pages open today work with it.
-- GO-LIVE: in ONE transaction (it refuses otherwise). It refuses, changing nothing, if it is in already, or if one of the three
--   functions or its rights is not production's with 568 in.
-- UNDO: the app first, then scripts/exchanges/undo-570.sql.
-- TESTS: scripts/exchanges/tests/correct-exchange-invoice-570.sql, correct-exchange-invoice-570.test.mjs.
set local lock_timeout = '5s';
do $m570$
declare
  c_fn constant text[] := array[  -- the function, its rights, before (568), after
    'correct_invoice(uuid,jsonb,jsonb,text,uuid)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      'f8f43a857c7b1f4d9a6c4c46e0af0cc1', '28872e80376645ff50f81b21b8897ba7',
    'preview_invoice_correction(uuid,jsonb)', 'authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres',
      '46c28ebbd57bbef821b0c65895524781', '4a36c8e5cf2465cea48d07951320ed3c',
    'create_exchange_invoice(uuid)', 'postgres=X/postgres,service_role=X/postgres',
      'd8fb40a27fc95f7fb082111d2e1f5f9f', '127080bc404a20b734c073a67633efb8'];
  c_part constant text[] := array[  -- in which function (1, 2, 3), the text it has once, what takes its place
'1',
$a$ v457_settled boolean;  -- 457: corrected as a settled invoice (an Owner or Manager, a reason)
$a$,
$n$ v457_settled boolean;  -- 457: corrected as a settled invoice (an Owner or Manager, a reason)
 v570_ex public.product_exchanges%rowtype; v570_first date; v570_day date;  -- 570: the exchange as it was; the days it may be dated
 v570_staff uuid[]; v570_was jsonb; v570_now jsonb;  -- 570: who served it now; the exchange before and after
$n$,
'1',
$a$ if p_header ? 'discount_voucher_id' then n.discount_voucher_id:=nullif(p_header->>'discount_voucher_id','')::uuid; end if;
$a$,
$n$ if p_header ? 'discount_voucher_id' then n.discount_voucher_id:=nullif(p_header->>'discount_voucher_id','')::uuid; end if;
 -- 570 (the Owner, 24 Dec 2026): an exchange's replacement invoice is corrected like any other, but for what its
 -- exchange decided: the items, their prices and discount, and the store, where its goods came back and left.
 if coalesce(i.is_exchange,false) then
   select * into v570_ex from public.product_exchanges where id=i.exchange_id for update;
   if not found then raise exception 'The exchange of this invoice was not found, so the invoice cannot be corrected.'; end if;
   if not public.user_has_store_access(v570_ex.processing_store_id) then
     raise exception 'No access to this exchange''s store' using errcode='42501'; end if;
   -- No discount is none on this invoice and 0 on the page: the same.
   if coalesce(n.manual_discount,0)=coalesce(i.manual_discount,0) then n.manual_discount:=i.manual_discount; end if;
   if not same_lines or (n.manual_discount,n.discount_voucher_id,btrim(n.manual_discount_reason)) is distinct from
        (i.manual_discount,i.discount_voucher_id,btrim(i.manual_discount_reason)) then
     raise exception 'The items, prices and discount of this invoice come from its exchange, so they stay as they are.'; end if;
   if n.store_id is distinct from i.store_id then
     raise exception 'The goods of this exchange came back to % and left from there, so its invoice stays at that store.',
       (select name from public.stores where id=i.store_id); end if;
 end if;
$n$,
'1',
$a$   raise exception 'The invoice date cannot be after today.'; end if;
$a$,
$n$   raise exception 'The invoice date cannot be after today.'; end if;
 -- 570: an exchange counts on its date by 424's rule (the Owner, 9 Oct 2026): never before the 1st of this month, as an
 -- earlier one may already be in Xero, nor before the original sale. One from an earlier month keeps its date.
 if coalesce(i.is_exchange,false) and n.business_date is distinct from i.business_date then
   v570_first:=date_trunc('month',public.sg_today()::timestamp)::date;
   if coalesce(i.business_date,(i.created_at at time zone 'Asia/Singapore')::date)<v570_first then
     raise exception 'This exchange is from an earlier month, which may already be in Xero, so its date stays as it is.'; end if;
   if n.business_date<v570_first then
     raise exception 'An exchange can be dated from the 1st of this month (%) at the earliest. An earlier month may already be in Xero.',
       to_char(v570_first,'FMDD Mon YYYY'); end if;
   -- The sale is held until this is saved: its own date cannot be corrected at the same moment.
   select coalesce(o.business_date,(o.created_at at time zone 'Asia/Singapore')::date) into v570_day
     from public.invoices o where o.id=v570_ex.original_invoice_id for share;
   if n.business_date<v570_day then
     raise exception 'An exchange cannot be dated before the original sale (%).',to_char(v570_day,'FMDD Mon YYYY'); end if;
   -- This invoice is itself the original sale of a later exchange of its goods.
   select min(coalesce(e.exchange_date,(e.created_at at time zone 'Asia/Singapore')::date)) into v570_day
     from public.product_exchanges e where e.original_invoice_id=i.id and e.status is distinct from 'reversed';
   if n.business_date>v570_day then
     raise exception 'Goods of this invoice were exchanged again on %, so it cannot be dated after that day.',to_char(v570_day,'FMDD Mon YYYY'); end if;
 end if;
$n$,
'1',
$a$   n.created_by:=nullif(p_header->>'created_by','')::uuid;
$a$,
$n$   n.created_by:=nullif(p_header->>'created_by','')::uuid;
   -- 570: whoever raised an exchange, as set_exchange_details asks when it is made.
   if coalesce(i.is_exchange,false) and not exists(select 1 from public.profiles where id=n.created_by
        and coalesce(is_active,true) and deleted_at is null and role in ('owner','admin','manager','staff')) then
     raise exception 'An exchange is raised by an active Owner, Admin, Manager or Staff member. Choose one of them under "Raised by".'; end if;
$n$,
'1',
$a$ if not same_lines or (n.manual_discount,n.discount_voucher_id,n.save_earth_applied,n.save_earth_amount) is distinct from
$a$,
$n$ if coalesce(i.is_exchange,false) then
   -- 570: its lines and discount are as they were (above), so only who served it can have changed. By 562's rule, as
   -- update_invoice_internal does it for every other invoice: someone already on it stays, a person being added is checked.
   if p_header ? 'service_staff' then
     v570_staff:=array(select distinct x::uuid from jsonb_array_elements_text(p_header->'service_staff') x where x<>'');
     for c in select s.id, p.role::text as role from unnest(v570_staff) s(id)
         left join public.profiles p on p.id=s.id and p.is_active=true and p.deleted_at is null
        where not v_staff ? s.id::text loop
       if c.role is null then raise exception 'A selected service staff was not found or is inactive'; end if;
       if c.role not in ('owner','manager','staff') then
         raise exception 'Service staff must be Owner, Manager, or Staff (got %)',c.role; end if;
       insert into public.invoice_service_staff(invoice_id,staff_id) values(i.id,c.id);
     end loop;
     delete from public.invoice_service_staff where invoice_id=i.id and not staff_id=any(v570_staff);
   end if;
   -- 570: the exchange follows in what its page, its printed copy and its report show; only what was corrected.
   if (n.customer_id,n.business_date,n.created_by) is distinct from (i.customer_id,i.business_date,i.created_by) then
     v570_was:=jsonb_build_object('customer_id',v570_ex.customer_id,'exchange_date',v570_ex.exchange_date,'raised_by',v570_ex.raised_by);
     update public.product_exchanges e set
        customer_id=case when n.customer_id is distinct from i.customer_id then n.customer_id else e.customer_id end,
        exchange_date=case when n.business_date is distinct from i.business_date then n.business_date else e.exchange_date end,
        raised_by=case when n.created_by is distinct from i.created_by then n.created_by else e.raised_by end
      where e.id=v570_ex.id
      returning jsonb_build_object('customer_id',e.customer_id,'exchange_date',e.exchange_date,'raised_by',e.raised_by) into v570_now;
     if v570_now is distinct from v570_was then
       perform public.write_audit_ex('product_exchanges',v570_ex.id,'exchange_corrected',v570_was,v570_now,'exchanges',p_reason,v570_ex.processing_store_id); end if;
   end if;
 elsif not same_lines or (n.manual_discount,n.discount_voucher_id,n.save_earth_applied,n.save_earth_amount) is distinct from
$n$,
'1',
$a$  when n.total_amount=0 and n.has_foc then 'completed_foc'::public.invoice_status
  when i.is_exchange and i.status='paid' and n.total_amount=0 then i.status  -- 568: an exchange with nothing to pay stays paid
$a$,
$n$  when i.is_exchange and i.status='paid' and n.total_amount=0 then i.status  -- 568: an exchange with nothing to pay stays paid (570: free of charge too)
  when n.total_amount=0 and n.has_foc then 'completed_foc'::public.invoice_status
$n$,
'2',
$a$                        when v416_total = 0 and coalesce((v416_dry->>'has_foc')::boolean, false) then 'completed_foc'
$a$,
$n$                        when i.is_exchange and i.status = 'paid' and v416_total = 0 then 'paid'  -- 570: nothing to pay, so it stays paid (568)
                        when v416_total = 0 and coalesce((v416_dry->>'has_foc')::boolean, false) then 'completed_foc'
$n$,
'3',
$a$     v_ex.exchange_affiliate_id, v_ex.created_by,
$a$,
$n$     v_ex.exchange_affiliate_id, coalesce(v_ex.raised_by, v_ex.created_by),  -- 570: its staff signature is the exchange's "Raised by"
$n$];
  v_def text[]; v_acl text; f oid; k int;
begin
  if current_setting('lock_timeout') <> '5s' then
    raise exception '570: run it in one transaction (begin; this file; commit;). Nothing was changed.'; end if;
  for j in 1 .. 3 loop
    f := to_regprocedure('public.' || c_fn[4*j-3]);
    v_def[j] := pg_get_functiondef(f);
    if md5(v_def[j]) = c_fn[4*j] then raise exception '570: it, or a part of it, is in already. Nothing was changed.'; end if;
    if md5(v_def[j]) is distinct from c_fn[4*j-1] then
      raise exception '570: public.% is not the one this was tested with (md5 %). Nothing was changed.', c_fn[4*j-3], coalesce(md5(v_def[j]), 'missing'); end if;
    select string_agg(x::text, ',' order by x::text collate "C") into v_acl from pg_proc p, unnest(p.proacl) x where p.oid = f;
    if v_acl is distinct from c_fn[4*j-2] then
      raise exception '570: the rights on public.% are not as tested (%). Nothing was changed.', c_fn[4*j-3], v_acl; end if;
  end loop;
  for i in 1 .. cardinality(c_part) by 3 loop
    k := c_part[i]::int;
    if (length(v_def[k]) - length(replace(v_def[k], c_part[i+1], ''))) / length(c_part[i+1]) <> 1 then
      raise exception '570: part % is not in the function exactly once. Nothing was changed.', (i + 2) / 3; end if;
    v_def[k] := replace(v_def[k], c_part[i+1], c_part[i+2]);
  end loop;
  for j in 1 .. 3 loop
    if md5(v_def[j]) <> c_fn[4*j] then
      raise exception '570: the new text of public.% is not the tested one (md5 %). Nothing was changed.', c_fn[4*j-3], md5(v_def[j]); end if;
    execute v_def[j];
    f := to_regprocedure('public.' || c_fn[4*j-3]);
    select string_agg(x::text, ',' order by x::text collate "C") into v_acl from pg_proc p, unnest(p.proacl) x where p.oid = f;
    if md5(pg_get_functiondef(f)) <> c_fn[4*j] or v_acl is distinct from c_fn[4*j-2] then
      raise exception '570: public.% was not installed as tested. Nothing was changed.', c_fn[4*j-3]; end if;
  end loop;
end $m570$;
