-- Functions are not endpoints by default (339).
--
-- Three things must hold on any database the application runs against, and all
-- three are read from the catalogue rather than from the migration's own
-- bookkeeping. PostgreSQL still grants EXECUTE on every new function to PUBLIC
-- and that built-in default cannot be withdrawn (see 339), so this test is
-- what enforces the convention: add a function without revoking it from anon
-- and the first check below names it.
--
-- Disposable local database only; this test writes nothing.
\set ON_ERROR_STOP on
do $$
declare
  v_public text[] := array['survey_link_info','submit_health_survey','active_customer_source_options',
                           'public_affiliate_referral_info','affiliate_referral_signup',
                           -- 484: the app's /r/ page signs up through it, naming the notice it showed
                           'affiliate_referral_signup_with_notice',
                           -- 490: the public Rules and regulations page (the affiliate terms) reads the
                           -- rates, the product names by type and the machines
                           'affiliate_rules_info']
                          -- 549: the /r/ page asks whether somebody already registered has an
                          -- upcoming booking (where 549 is in)
                          || case when to_regprocedure('public.referral_booking_lookup(text,text,text)') is not null
                                  then array['referral_booking_lookup'] else '{}'::text[] end;
  -- Reached only from inside another SECURITY DEFINER function, which runs as
  -- the owner. A staff member calling any of these directly could earn a
  -- commission twice, approve their own transfer, or burn an invoice number.
  v_internal text[] := array['approve_transfer','approve_transfer_multi','earn_invoice_commission',
                             'earn_staff_commission','earn_credit_package_commission','earn_premium_bundle_commission',
                             'reverse_invoice_commission','reverse_staff_commission','refund_credit_purchase',
                             'refund_credit_funded_item','refund_invoice_line','sell_credit_package_with_vouchers',
                             'sell_premium_bundle','consume_customer_credit','deduct_invoice_stock',
                             'restore_invoice_stock','revoke_unclaimed_entitlement_vouchers',
                             'revoke_affiliate_reward_vouchers','tiktok_adjust_product_stock',
                             'tiktok_adjust_voucher_stock','merge_customer_records','next_invoice_no',
                             'issue_credit_lines_for_invoice','lock_settled_invoice','correct_invoice_created_by',
                             -- 357/358: part-payment commission and staff-sales credit
                             'sync_instalment_commissions','trg_sync_instalment_commissions',
                             'invoice_instalment_commission_targets','invoice_instalment_commission_active',
                             'invoice_affiliate_commission_preview','invoice_package_commission_preview',
                             'invoice_sales_credit_split','invoice_staff_sales_ledger','commission_unpaid_amount',
                             -- 356: released credit follows its lot
                             'credit_lot_chain','credit_lot_current','trim_released_paid_credit',
                             'reclaim_released_credit_of_removed_lines','refuse_settled_credit_line_raise',
                             -- 359: package coverage and the refund rule's "used"
                             'therapy_services_coverage','therapy_unit_consumed',
                             -- 360: what stops a voucher unit switching back
                             'therapy_switch_back_blocker',
                             -- 361: the products a promotion line holds
                             'invoice_line_stock_products',
                             -- 362: a correction settles the therapy of the lines it changes
                             'create_purchased_therapy_for_invoice','therapy_units_before_correction',
                             'settle_corrected_therapy_units','issue_therapy_of_corrected_lines',
                             -- 367: when a TikTok settlement row reconciles
                             'tiktok_settlement_row_reconciled',
                             -- 368: which TikTok settlement lines were left out at confirmation
                             'tiktok_settlement_left_out_rows',
                             -- 370: the event rules behind tickets, guests and event sales
                             'event_is_staff','event_can_run','event_ticket_price','event_ticket_line_check',
                             'event_sync_ticket_line','event_sync_ticket_names','trg_event_ticket_line_removed',
                             'trg_event_guests_follow_invoice','event_invoice_membership',
                             'event_candidate_invoices','event_day_load','event_summary',
                             'event_ticket_people_given','event_ticket_line_refunded','event_ticket_line_money',
                             'event_ticket_guests_follow_line','trg_event_guests_follow_refund','event_ticket_price_date',
                             -- 372: website orders are handed in by the edge function only
                             'web_order_uuid','web_order_phone_customers','web_order_customer','web_order_people',
                             'web_order_make_invoice','web_order_rename_people','web_order_paid','web_order_names',
                             -- 378: who counts as staff for affiliate account claims
                             'affiliate_claim_staff',
                             -- 484: whether a portal login's link to its record is proven
                             -- (called inside affiliate_portal_network only)
                             'affiliate_login_link_proof',
                             -- 380: staff-link orders, the website's sync and staff list, and their rules
                             'web_order_door','web_order_sync','web_order_staff','web_order_door_method_name',
                             'web_order_seller','web_order_door_review','web_order_invoice_methods',
                             'web_order_invoice_people','web_order_sync_people','web_order_link_target',
                             'web_order_link_summary','web_order_person_email','web_order_number_people',
                             'web_order_hand_invoices','web_order_can_link',
                             -- 381: the nudge the database's cron job sends
                             'web_order_sync_ping',
                             -- 384: the rules of an invoice line's one Discount
                             'invoice_line_discount_kind','invoice_line_discount_for','invoice_birthday_check',
                             'invoice_birthday_lines_check','invoice_line_discount_take','invoice_line_discount_write',
                             'invoice_line_discount_rebase','invoice_line_discount_only','trg_voucher_discount_category',
                             'trg_invoice_item_line_discount_reason',
                             -- 392: the referrer's name as a booking prints it
                             'affiliate_calendar_label',
                             -- 393: waiting special items follow their invoice
                             'special_doc_invoice_problem','cancel_waiting_special_docs',
                             'settle_waiting_special_docs_on_refund','trg_special_docs_follow_line_removed',
                             -- 394: the affiliate login WhatsApps, their outbox and the cron job's dispatcher
                             'affiliate_whatsapp_message','affiliate_whatsapp_enqueue',
                             'trg_affiliate_whatsapp_welcome','trg_affiliate_whatsapp_reactivated',
                             'affiliate_whatsapp_take','affiliate_whatsapp_payload','affiliate_whatsapp_mark_sending',
                             'affiliate_whatsapp_settle','affiliate_whatsapp_reconcile','affiliate_whatsapp_dispatch',
                             'ads_wa_country_code',
                             -- 396: a rental's late fee and its stock; 397: the old Return, which
                             -- wrote the retired special_product_stock (callable until 397)
                             'invoice_is_late_fee','rental_put_back_stock','trg_invoice_item_late_fee_guard',
                             'return_rental','return_rental_to_warehouse',
                             -- 398: who visited the centre, the referral date, and a referral
                             -- promotion's counting and tiers
                             'customer_centre_visits','tg_customers_referral_date',
                             'referral_campaign_friends','referral_campaign_standing',
                             -- 404: the visit rule, every survey that is a visit with its dates
                             'customer_centre_visit_days',
                             -- 410: an affiliate's months netted, a therapy unit's status by its
                             -- dates, and the nightly therapy status refresh the cron job runs
                             'affiliate_referrer_balances','purchased_therapy_status_on','run_therapy_status_refresh',
                             -- 411: the Xero sales export's rule (the page reads it through
                             -- xero_sales_events, which checks who is asking)
                             'xero_sales_event_rows',
                             -- 399: goods handed over before full payment: what is out, the
                             -- correction's check, and the hand-over behind the payment and the button
                             'invoice_goods_out','invoice_before_full_payment','invoice_goods_kept_check',
                             'invoice_handover_internal',
                             -- 401: who may see or act on a location's loans, and one loan as the pages read it
                             'stock_loan_access','stock_loan_json',
                             -- 408: an exchange's inherited affiliate, its payments, a whole bundle's
                             -- quote, and what holds an exchanged invoice (with its four triggers)
                             'exchange_inherited_affiliate','exchange_assert_payments','exchange_bundle_quote',
                             'exchange_invoice_hold','trg_invoice_exchange_hold','trg_invoice_refund_exchange_hold',
                             'trg_stock_return_exchange_hold','trg_invoice_item_exchange_hold',
                             -- 424: what a returned item counts for (the creators and the quote
                             -- call it; the page reads exchange_credit_preview, which checks who asks),
                             -- and what a bundle holds besides products, for its split
                             'exchange_credit_value','promotion_non_product_value',
                             -- 574: the therapy services a promotion line gives (the session grant reads it)
                             'promotion_line_therapy_services',
                             -- 575: a product whose sale goes to the company: its months (the trigger), and what
                             -- Sales by Service Staff reads through invoice_staff_sales_ledger
                             'trg_product_sale_to_company_month','product_sale_to_company_in','promotion_company_value',
                             'company_sale_lines',
                             -- 455: one exchange of several items, plain lines and items of
                             -- bundles in any mix (the page reaches it through
                             -- create_exchange_with_details('items', ...), which checks who asks)
                             'create_items_exchange',
                             -- 568: the check of an exchange's manual discount (its two creators call it)
                             'exchange_manual_discount',
                             -- 458: rentals follow their invoice's correction and refund (correct_invoice
                             -- and settle_waiting_special_docs_on_refund call them, as the definer)
                             'invoice_rental_correction_check','invoice_rentals_follow_lines',
                             'rental_end_on_refund','rentals_follow_refund',
                             -- 402: the TikTok ads engine, which Pabbly calls with the service key
                             -- and nobody signs in to use: the sheet write and its pieces, the
                             -- calendar import, the morning email and the earlier sheet writes
                             'ads_cell_literal','ads_flag_wa_phone_conflicts','ads_items_key',
                             'ads_link_all_lead_customers','ads_may_contact','ads_money_text',
                             'ads_resolve_all_attendance','ads_row_j_value','ads_row_p_value',
                             'ads_row_r_value','ads_rpc_alert_email','ads_rpc_calendar_bulk',
                             'ads_rpc_mark_all_written','ads_rpc_row_state_column','ads_rpc_sheet_blocks',
                             'ads_rpc_sheet_columns','ads_rpc_sheet_write','ads_rpc_sheet_written',
                             -- 406: the staff checks themselves (called inside the functions
                             -- they guard, which run as the owner); write_audit, which wrote any
                             -- audit entry a browser sent (X-7: pages call record_document_printed);
                             -- the sign-in email helpers the auth Edge Functions call with the
                             -- service key (X-8, which 339 had re-opened); and four with no caller
                             -- but other server functions (X-3)
                             'require_active_staff','require_store_access','write_audit',
                             'auth_email_user_state','auth_email_reserve','auth_email_record_outcome',
                             'commission_outside_rebase_scope','commission_totals_reconciliation',
                             'preview_commission_rebase_effect','validate_bundle_voucher_selection',
                             -- 429: the login an invitation may use again (a cancelled
                             -- invitee's, a removed member of staff's, or one an
                             -- unfinished invitation made), which admin-invite-user asks
                             -- with the service key. (Kept away from the end of the
                             -- list, so it merges cleanly with what later files add.)
                             'invite_user_reusable_login',
                             -- 436: an event's own website (the edge function event-website
                             -- calls event_web_call with the service key), its messages and
                             -- rules, VIP invoices, and the triggers that follow a VIP's records.
                             -- (Kept away from the end of the list, so it merges cleanly.)
                             'event_web_call','event_web_open_state','event_web_person_vip_state',
                             'event_web_person_view','event_web_phone_holders','event_web_match_customer',
                             'event_web_fill_customer','event_web_affiliate_contact','event_web_check_self_referral',
                             'event_web_referral_note',
                             'event_web_apply_referral','event_web_new_customer',
                             'event_web_add_free_guest','event_web_new_token','event_vip_paid_order_open',
                             'event_web_readiness','event_web_info','event_web_referral_info','event_web_register',
                             'event_web_person','event_web_order_answer','event_vip_person_problems',
                             'event_web_vip_checkout','event_vip_time_reason','event_vip_dry_run','event_web_vip_paid',
                             'event_web_vip_transfer','event_web_vip_refund','event_web_guest_key','event_web_sync',
                             'event_web_sync_ping','event_vip_make_invoices','event_vip_retry_after_match',
                             'trg_event_vip_guest_follow','trg_event_vip_parked_guest','trg_event_web_delete_guard',
                             'event_vip_invoice_items','event_vip_used_later','event_vip_take_back',
                             'event_vip_refund_plan','trg_event_vip_refund_vouchers','trg_event_web_referral_check_decided',
                             'trg_event_vip_used_later_reason',
                             -- 436 round 7: the planning answers' helpers and the website's message
                             'event_web_talk_titles','event_planning_anchor','event_planning_days',
                             'event_planning_record','event_planning_check','event_planning_write',
                             'event_web_planning_closed','event_web_planning_state','event_web_planning_answers',
                             -- 436 round 8: the VIP payments each customer holds for an event
                             'event_vip_holders',
                             -- 439: the record that stands for a customer after a merge
                             'event_web_kept_customer',
                             -- 526: the website key's check, which the event-website function asks with
                             -- the service key before it reads a message (security audit of 17 Nov 2026, L11)
                             'event_web_key_check',
                             -- 554: an event website's "Already registered? Get VIP" request, which the
                             -- event-website function asks with the service key (it answers with the stored
                             -- email and the tokens the function emails; never a client role's)
                             'event_web_vip_link_request',
                             -- 530: who sent a request (the salted key of cf-connecting-ip), which
                             -- the public QR health form counts as its owner (security audit of
                             -- 17 Nov 2026, M4)
                             'request_sender',
                             -- 409: the retired staff request, which moved the invoice itself
                             -- to refund_requested (staff raise guided requests now), and what a
                             -- cancelled invoice's customer already had (refund_invoice_recorded's)
                             'request_invoice_action','cancelled_invoice_used_value',
                             -- 448: what a benefit row granted that is not used though it is
                             -- no longer on the row (cancelled_invoice_used_value and
                             -- invoice_action_plan call it)
                             'invoice_benefit_unused_elsewhere',
                             -- 460: an invoice's own vouchers, and whom what a reopening
                             -- gives back belongs to now (the reopening's triggers, the
                             -- customer change and its list call them)
                             'invoice_own_voucher_ids','invoice_benefits_holder',
                             -- 462: a lot and the lots it replaced (the Move's trace reads
                             -- it), whom credit given back goes to (never a deleted record),
                             -- and what makes credit a refunded sale gives back follow the
                             -- invoice's benefits (the ledger's trigger runs it at commit)
                             'credit_lot_ancestry','invoice_credit_live_holder',
                             'credit_given_back_follows','trg_credit_given_back_follows',
                             -- 463: whether a benefit row is what an Owner moved to someone
                             -- else (the customer change, its list and summary, and the
                             -- reopening's settlement read it), and whether credit an Owner
                             -- moved came from a row partly spent before the Move (the
                             -- customer change and its list read it)
                             'invoice_benefit_moved_to_other','invoice_benefit_moved_from_spent',
                             -- 476: whom what a package line paid in part gives later
                             -- goes to, and which sale a line was sold in (the release,
                             -- the settlement's issuers, the part-payment commission and
                             -- the Pay dialog's read call them)
                             'credit_line_benefits_holder','credit_line_sale_group',
                             -- 480: cal.com bookings: the webhook's and the calendar fill's
                             -- (the Edge Function calcom-webhook, and the fill with its monthly
                             -- catch-up, with the service key), whose booking it is, the one booking and
                             -- state a customer's row shows (customer_downline_visits and
                             -- affiliate_portal_network call it), and the ingest's helpers
                             'calcom_booking_ingest','calcom_booking_backfill','calcom_booking_owner',
                             'calcom_customer_bookings','calcom_booking_apply','calcom_parse_time',
                             -- 481: the stock units a refund by line paid back since the sale or
                             -- the last reopening (invoice_stock_to_deduct,
                             -- invoice_product_net_deducted, invoice_goods_status and the
                             -- warehouse fulfilment trigger read it; signed-in staff reach it
                             -- only through the Goods panel's invoice_goods_status)
                             'invoice_refunded_stock',
                             -- 412: a staff login follows its profile (signed out and banned when
                             -- the profile is closed, unbanned when it opens again), and the
                             -- profiles trigger that calls it
                             'staff_login_sync','trg_staff_login_follows_profile',
                             -- 414: a deduction marked as settled and its void, for a named Owner
                             -- or Manager (the page's record_ and void_affiliate_deduction_settlement
                             -- reach them as the signed-in caller), the trigger that keeps a
                             -- settlement from being deleted or rewritten, and an affiliate's
                             -- months (internal since 339; 414 rebuilt it)
                             'affiliate_deduction_settlement_record','affiliate_deduction_settlement_void',
                             'trg_affiliate_deduction_settlement_guard','affiliate_month_balances',
                             -- 415: which passes the website may sell (the edge function asks it)
                             'web_order_tickets',
                             -- 432: how affiliate sign-up compares names and emails
                             'customer_name_words','customer_names_match','customer_email_match_key',
                             -- 437: whom a sign-up's fresh record may be and how, whether a
                             -- session came from an emailed link, and the verification
                             -- check auth-resend-verification asks with the service key
                             'affiliate_signup_candidates','affiliate_signup_match_kinds',
                             'affiliate_session_from_email_link','affiliate_email_verification_needed',
                             -- 437: what a sign-up's fresh record has done as an affiliate
                             'affiliate_signup_fresh_history',
                             -- 440: what an affiliate login signed up with (the server's own
                             -- copy, which the no-self-referral checks read) and the trigger
                             -- that keeps the copy from being changed
                             'affiliate_login_signup_details','trg_affiliate_signup_identity_kept',
                             -- 466: whether a sign-up's email or phone is an existing
                             -- affiliate's (auth-signup-request asks it with the service key)
                             'affiliate_signup_existing',
                             -- 443: where a credit lot came from, what a wallet method pays
                             -- from, and the allocator that draws a wallet payment's lots
                             -- (record_invoice_payment and correct_invoice_payment call it)
                             'credit_lot_source_group','wallet_method_source_filter','allocate_invoice_wallet_credit',
                             -- 418: the date-of-birth rule, called inside update_customer and
                             -- the survey's Edit details (which run as the owner)
                             'assert_customer_dob_change',
                             -- 420: what stops a product, store or warehouse being deleted or
                             -- switched off while it holds stock, and the trigger on the three
                             -- tables that calls it (every path, the pages included)
                             'stock_retire_blockers','trg_stock_place_retire',
                             -- 495: what a service is, and the triggers that keep stock off one
                             'product_is_service','trg_service_holds_no_stock','trg_product_becomes_service',
                             -- 496: the units released for an invoice's special sales, what a refund or
                             -- a cancellation settles for each, and finding the movement of a sale
                             -- released before 496
                             'special_release_rows','return_released_special_stock',
                             'restore_released_special_stock','link_released_special_movements',
                             -- 497: a correction's special sales following its lines
                             'invoice_special_sales_follow_lines',
                             -- 547: the special, consignment and rental items with the customer, per
                             -- line; the checks a correction, a cancellation, a deletion and a refund
                             -- make; and recording them (invoice_goods_status, the hand-over, Record
                             -- items returned, the waiting list's marks and those checks call them, as
                             -- the definer)
                             'invoice_special_goods_out','invoice_special_lines','special_doc_collected',
                             'invoice_special_kept_check','invoice_special_goods_block',
                             'invoice_special_refund_check','invoice_special_collect_internal',
                             -- 548: the Class page's live seats of a voucher line (refunds taken off) and the
                             -- trigger that keeps a date to its capacity (the page functions
                             -- class_page_data, class_choose_date, class_set_attendance and the three
                             -- Owner / Manager edits call them, as the definer)
                             'class_line_units','class_live_seats','trg_class_seat_date_capacity',
                             -- 548 v3: the trigger function of the two invoice_items triggers (a changed or removed class line)
                             'trg_class_line_changed',
                             -- 550: the leaderboards' short name, months, Tier 1 friend facts and rows (the portal's
                             -- affiliate_portal_leaderboard and the Owner / Manager affiliate_leaderboard_staff call
                             -- them, as the definer); they read every affiliate's figures and names
                             'affiliate_leaderboard_short_name','affiliate_leaderboard_months',
                             'affiliate_leaderboard_friend_facts','affiliate_leaderboard_rows',
                             -- 551: the kind a product earns affiliate commission as (no_commission for a
                             -- No-commission product or one switched to No commission for affiliates); the
                             -- commission line kinds and the Rules page call it, as the definer
                             'product_affiliate_commission_kind',
                             -- 431: the module an audit entry is filed under, the trigger that
                             -- files an entry saved with none, and write_audit_ex, which saves
                             -- any audit entry it is given (service role only, like write_audit)
                             'audit_module','trg_audit_logs_fill_module','write_audit_ex',
                             -- 427: a settled TikTok line reviewed as needing no stock taken off,
                             -- for a named Owner or Manager (the page function
                             -- review_tiktok_settlement_without_order reaches it as the caller,
                             -- the one-off repair as a named Owner)
                             'tiktok_settlement_review_record',
                             -- 417: closes the therapy units of one invoice line (363, rebuilt);
                             -- called inside resolve_invoice_action_v2 and refund_invoice_recorded
                             'close_invoice_therapy_units',
                             -- 417: the voucher units a reopening must record before it takes
                             -- stock; called inside reopen_invoice and its preview
                             'invoice_voucher_stock_unrecorded',
                             -- 423: the trigger function that writes every change to a voucher
                             -- and to its store prices into the audit log
                             'trg_audit_voucher_change',
                             -- 532: the trigger function that records a change made straight
                             -- on a store, a payment method, a promotion, a staff profile and
                             -- nine other tables, and the one that locks a payment method's
                             -- wallet settings (security audit of 17 Nov 2026, M7 and M8)
                             'trg_audit_direct_change','trg_payment_method_wallet_locked',
                             -- 536: the trigger function that refuses changing, deleting and
                             -- emptying the audit log (security audit of 17 Nov 2026, M14)
                             'audit_logs_keep_every_entry',
                             -- 419: a customer's signed QR form into their consultant record,
                             -- called inside submit_health_survey and attach_held_health_survey
                             'health_survey_sign_into_record',
                             -- 426: the old Special page's sales, rentals and wallet
                             -- payments; no screen reaches them (sales and rentals are
                             -- raised on invoices), and four of them write the retired
                             -- special_product_stock table
                             'create_special_sale','create_rental','pay_rental','activate_rental',
                             'cancel_rental','cancel_special_sale','pay_special_with_credit'];
  bad text; n int;
begin
  -- 1. Nothing outside the seven signed-out endpoints (eight with 549) is callable with the anon
  --    key, which ships in the browser bundle.
  select string_agg(p.proname, ', ' order by p.proname) into bad
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.prokind = 'f'
     and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
     and has_function_privilege('anon', p.oid, 'execute')
     and not (p.proname = any(v_public));
  if bad is not null then
    raise exception 'FAIL: callable by anon outside the public allowlist: %', bad; end if;

  -- 2. The seven (eight) are still reachable, or the public survey, the referral
  --    landing page and the Rules page stop working for signed-out visitors.
  select string_agg(x, ', ') into bad from unnest(v_public) x
   where not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                      where n.nspname = 'public' and p.proname = x
                        and has_function_privilege('anon', p.oid, 'execute'));
  if bad is not null then raise exception 'FAIL: signed-out endpoint no longer reachable: %', bad; end if;

  -- 3. Privileged internals are endpoints for nobody.
  select string_agg(p.proname, ', ' order by p.proname) into bad
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = any(v_internal)
     and (has_function_privilege('anon', p.oid, 'execute')
          or has_function_privilege('authenticated', p.oid, 'execute'));
  if bad is not null then
    raise exception 'FAIL: internal helper is callable by a client role: %', bad; end if;

  -- 4. Anything the database evaluates as the person asking — a row-level
  --    security policy, a check constraint, a column default, an index
  --    expression — must stay reachable by staff. user_has_store_access is in
  --    the SELECT policy of nearly every table: revoking it does not lock down
  --    an endpoint, it empties the application for everyone.
  select coalesce(string_agg(t, ' '), '') into bad from (
    select coalesce(pol.qual,'')||' '||coalesce(pol.with_check,'') t from pg_policies pol where pol.schemaname='public'
    union all select pg_get_constraintdef(c.oid) from pg_constraint c join pg_namespace n2 on n2.oid=c.connamespace where n2.nspname='public'
    union all select pg_get_expr(d.adbin, d.adrelid) from pg_attrdef d join pg_class c on c.oid=d.adrelid
      join pg_namespace n2 on n2.oid=c.relnamespace where n2.nspname='public'
  ) x;
  select string_agg(p.proname, ', ' order by p.proname) into bad
    from pg_proc p join pg_namespace n2 on n2.oid = p.pronamespace
   where n2.nspname = 'public' and p.prokind = 'f'
     and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
     and bad ~ ('\m' || p.proname || '\M')
     and not has_function_privilege('authenticated', p.oid, 'execute');
  if bad is not null then
    raise exception 'FAIL: a function the database evaluates as the caller is not reachable by staff, so policies and constraints will fail: %', bad; end if;

  -- 5. No two functions of one name take the same parameter names. The API
  --    server picks an overload by parameter names alone, whoever may execute
  --    it, so such a pair fails every call to that name (364: every transfer an
  --    Owner or Manager created failed this way). Revoking one does not help.
  select string_agg(proname || '(' || args || ')', '; ') into bad from (
    select p.proname,
           coalesce((select string_agg(nm, ',' order by nm)
                       from unnest(p.proargnames) with ordinality a(nm, i)
                      where coalesce(p.proargmodes[i]::text, 'i') in ('i','b','v')), '') args
      from pg_proc p join pg_namespace n2 on n2.oid = p.pronamespace
     where n2.nspname = 'public' and p.prokind = 'f'
       and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
  ) f group by proname, args having count(*) > 1;
  if bad is not null then
    raise exception 'FAIL: the API cannot choose between functions with the same parameter names: %', bad; end if;

  -- 6. The seven-argument create_invoice stays gone (386). Granted to staff,
  --    it wrote a discount with no reason and none of 385's line rules; only
  --    the default of the current create_invoice's eighth argument kept calls
  --    from reaching it. Revoking it is not enough: while it exists, a patch
  --    that picks "the" create_invoice by name can patch it instead (302).
  if to_regprocedure('public.create_invoice(uuid,uuid,uuid,jsonb,numeric,text,uuid)') is not null then
    raise exception 'FAIL: the legacy create_invoice(uuid,uuid,uuid,jsonb,numeric,text,uuid) is back; 386 dropped it'; end if;

  -- 7. The seven-argument record_document_send stays gone (388), for the same
  --    reason. Granted to staff, it was an older copy of the send log's
  --    writer; only the defaults of the current one's later arguments kept
  --    calls from reaching it.
  if to_regprocedure('public.record_document_send(text,text,text,uuid,uuid,text,text)') is not null then
    raise exception 'FAIL: the legacy record_document_send(text,text,text,uuid,uuid,text,text) is back; 388 dropped it'; end if;

  -- 8. The three-argument promotion_selections_topup stays gone (390), for
  --    the same reason. It priced bundle top-ups by the old rules; only the
  --    default of the current one's p_is_member kept calls from reaching it.
  --    Re-running 21, 21b or UPGRADE_to_current.sql would bring it back.
  if to_regprocedure('public.promotion_selections_topup(uuid,uuid,jsonb)') is not null then
    raise exception 'FAIL: the legacy promotion_selections_topup(uuid,uuid,jsonb) is back; 390 dropped it'; end if;

  -- 9. The four-argument search_customers stays gone (398). Its result has no
  --    first visit and it checks no role; 398 dropped it for the seven-argument
  --    one, whose new arguments have defaults. Re-running 83 would bring it
  --    back beside the new one.
  if to_regprocedure('public.search_customers(text,text,integer,integer)') is not null then
    raise exception 'FAIL: the four-argument search_customers(text,text,integer,integer) is back; 398 dropped it'; end if;

  -- 10. Nothing of the TikTok ads engine is a client role's (402). Pabbly
  --     reaches it with the service key; no page, member of staff or
  --     affiliate does. Its tables keep their rows out by row-level security
  --     with no policy, but a grant on one is still a door left open, and its
  --     views read past that security (check 11). Supabase grants anon and
  --     authenticated everything on a new table or view, so an ads_* table or
  --     view added without revoking them is named here.
  select string_agg(c.relname, ', ' order by c.relname) into bad
    from pg_class c join pg_namespace n2 on n2.oid = c.relnamespace
   where n2.nspname = 'public' and c.relname like 'ads\_%' and c.relkind in ('r','p','v','m','f')
     and (has_table_privilege('anon', c.oid, 'select,insert,update,delete,truncate,references,trigger')
          or has_table_privilege('authenticated', c.oid, 'select,insert,update,delete,truncate,references,trigger'));
  if bad is not null then
    raise exception 'FAIL: an ads_* table or view is open to a client role: %', bad; end if;

  -- 11. A view reads its tables with its owner's rights unless it is marked
  --     security_invoker, and a materialized view holds its rows outright, so
  --     row-level security stops neither. A client role must not read one.
  --     Before 402 a signed-out visitor read every TikTok lead's purchase
  --     total through ads_lead_purchase_totals, and any signed-in session
  --     (anyone can create an affiliate login) every lead's WhatsApp number
  --     through ads_desired_sheet.
  select string_agg(c.relname, ', ' order by c.relname) into bad
    from pg_class c join pg_namespace n2 on n2.oid = c.relnamespace
   where n2.nspname = 'public' and c.relkind in ('v','m')
     and not exists (select 1 from pg_depend d where d.objid = c.oid and d.deptype = 'e')
     and not (c.relkind = 'v' and coalesce(array_to_string(c.reloptions, ','), '') ~* 'security_invoker=(true|on|yes|1)')
     and (has_table_privilege('anon', c.oid, 'select') or has_table_privilege('authenticated', c.oid, 'select'));
  if bad is not null then
    raise exception 'FAIL: a view that reads past row-level security is readable by a client role: %', bad; end if;

  -- 12. The legacy affiliate objects stay gone (425): the empty tables
  --     affiliates and affiliate_commissions, which nothing read, and
  --     create_commission_payout, which only refused. Re-running an old
  --     migration would bring them back. Its shared-phone checks
  --     (referral_signup_checks) are reached through its functions only, so
  --     no client role holds the table.
  if to_regclass('public.affiliates') is not null or to_regclass('public.affiliate_commissions') is not null
     or exists (select 1 from pg_proc p join pg_namespace n2 on n2.oid = p.pronamespace
                 where n2.nspname = 'public' and p.proname = 'create_commission_payout') then
    raise exception 'FAIL: a legacy affiliate object is back (affiliates, affiliate_commissions or create_commission_payout); 425 dropped them'; end if;
  if to_regclass('public.referral_signup_checks') is not null
     and (has_table_privilege('anon', 'public.referral_signup_checks', 'select,insert,update,delete,truncate,references,trigger')
          or has_table_privilege('authenticated', 'public.referral_signup_checks', 'select,insert,update,delete,truncate,references,trigger')) then
    raise exception 'FAIL: referral_signup_checks is open to a client role'; end if;

  -- 13. The list of affiliates on fresh records that may be a customer
  --     already there (437) is reached through its functions only: no client
  --     role holds the table, and its rows say whom a person may be.
  if to_regclass('public.affiliate_signup_matches') is not null
     and (has_table_privilege('anon', 'public.affiliate_signup_matches', 'select,insert,update,delete,truncate,references,trigger')
          or has_table_privilege('authenticated', 'public.affiliate_signup_matches', 'select,insert,update,delete,truncate,references,trigger')) then
    raise exception 'FAIL: affiliate_signup_matches is open to a client role'; end if;

  -- 14. What each affiliate login signed up with (440) is the server's own
  --     copy: no client role holds the table (a signed-in affiliate could
  --     otherwise rewrite what the no-self-referral checks compare), the
  --     service role may only read it, and its UPDATE trigger is on.
  if to_regclass('public.affiliate_signup_identities') is not null then
    if has_table_privilege('anon', 'public.affiliate_signup_identities', 'select,insert,update,delete,truncate,references,trigger')
       or has_table_privilege('authenticated', 'public.affiliate_signup_identities', 'select,insert,update,delete,truncate,references,trigger')
       or has_table_privilege('service_role', 'public.affiliate_signup_identities', 'insert,update,delete,truncate,references,trigger')
       or not exists (select 1 from pg_trigger t where t.tgrelid = to_regclass('public.affiliate_signup_identities')
                        and t.tgname = 'affiliate_signup_identities_kept' and t.tgenabled = 'O') then
      raise exception 'FAIL: affiliate_signup_identities is open to a client role, writable by the service role, or its UPDATE trigger is off'; end if;
  end if;

  -- 15. Once 443 is in, the three-argument allocate_invoice_wallet_credit
  --     stays gone (443 replaced it with the four-argument one, whose new
  --     argument has a default). Re-running 82 or 175 would bring it back
  --     beside the new one, and a three-argument call would then pick the old
  --     one, which pays from any source.
  if to_regprocedure('public.allocate_invoice_wallet_credit(uuid,numeric,text,text)') is not null
     and to_regprocedure('public.allocate_invoice_wallet_credit(uuid,numeric,text)') is not null then
    raise exception 'FAIL: the three-argument allocate_invoice_wallet_credit(uuid,numeric,text) is back beside 443''s four-argument one'; end if;

  -- 16. Once 480 is in, the cal.com bookings (a phone and an email inbox per
  --     booking, from the webhook and the calendar fill) are reached through
  --     their functions only: no client role holds the table, and the service
  --     role may only read it (the functions write it, keeping its order and
  --     re-send rules).
  if to_regclass('public.calcom_bookings') is not null
     and (has_table_privilege('anon', 'public.calcom_bookings', 'select,insert,update,delete,truncate,references,trigger')
          or has_table_privilege('authenticated', 'public.calcom_bookings', 'select,insert,update,delete,truncate,references,trigger')
          or has_table_privilege('service_role', 'public.calcom_bookings', 'insert,update,delete,truncate,references,trigger')
          or not (select c.relrowsecurity from pg_class c where c.oid = to_regclass('public.calcom_bookings'))) then
    raise exception 'FAIL: calcom_bookings is open to a client role, writable by the service role, or without row-level security'; end if;

  -- 17. Once 484 is in, the marks of referrals told at sign-up that their
  --     referrer sees their phone number (referral_phone_notices) are reached
  --     through their functions only: no client role holds the table or any
  --     column of it, the service role may only read it, and row-level
  --     security is on with no policy. A mark is what lets a number reach an
  --     affiliate's My Network.
  if to_regclass('public.referral_phone_notices') is not null
     and (has_any_column_privilege('anon', 'public.referral_phone_notices', 'select,insert,update,references')
          or has_table_privilege('anon', 'public.referral_phone_notices', 'delete,truncate,trigger')
          or has_any_column_privilege('authenticated', 'public.referral_phone_notices', 'select,insert,update,references')
          or has_table_privilege('authenticated', 'public.referral_phone_notices', 'delete,truncate,trigger')
          or has_any_column_privilege('service_role', 'public.referral_phone_notices', 'insert,update,references')
          or has_table_privilege('service_role', 'public.referral_phone_notices', 'delete,truncate,trigger')
          or not (select c.relrowsecurity from pg_class c where c.oid = to_regclass('public.referral_phone_notices'))
          or exists (select 1 from pg_policy p where p.polrelid = to_regclass('public.referral_phone_notices'))) then
    raise exception 'FAIL: referral_phone_notices is open to a client role, writable by the service role, without row-level security or with a policy'; end if;

  -- 18. Once 536 is in (its trigger function is there), the audit log is
  --     append-only: its grants are exactly 536's (SELECT for authenticated
  --     and the service role, nothing for anon or PUBLIC, no column grant), so a
  --     later blanket grant is named here; write_audit and write_audit_ex are
  --     their owner's alone; and both of 536's triggers are there and enabled
  --     ALWAYS (session_replication_role = replica does not skip them).
  if to_regprocedure('public.audit_logs_keep_every_entry()') is not null
     and ((select c.relacl::text from pg_class c where c.oid = 'public.audit_logs'::regclass)
            is distinct from '{postgres=arwdDxtm/postgres,authenticated=r/postgres,service_role=r/postgres}'
          or exists (select 1 from pg_attribute a where a.attrelid = 'public.audit_logs'::regclass and a.attnum > 0 and a.attacl is not null)
          or has_function_privilege('service_role', 'public.write_audit(text,uuid,text,jsonb,jsonb)', 'execute')
          or has_function_privilege('service_role', 'public.write_audit_ex(text,uuid,text,jsonb,jsonb,text,text,uuid,text,text)', 'execute')
          or (select string_agg(t.tgname || '=' || t.tgenabled::text, ',' order by t.tgname) from pg_trigger t
               where t.tgrelid = 'public.audit_logs'::regclass and t.tgname in ('audit_logs_keep_every_entry', 'audit_logs_never_emptied'))
             is distinct from 'audit_logs_keep_every_entry=A,audit_logs_never_emptied=A') then
    raise exception 'FAIL: the audit log is not append-only as 536 made it (its grants, the two helpers'' grants, or its two triggers enabled ALWAYS)'; end if;

  select count(*) into n from pg_proc p join pg_namespace n2 on n2.oid = p.pronamespace
   where n2.nspname = 'public' and p.prokind = 'f'
     and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
     and has_function_privilege('authenticated', p.oid, 'execute');
  raise notice 'PASS: only the % signed-out endpoints are callable by anon; % application functions remain callable by staff; the named privileged internals are callable by neither; no two functions share a name and parameter names; the legacy seven-argument create_invoice and record_document_send, three-argument promotion_selections_topup and four-argument search_customers are gone; nothing of the TikTok ads engine is open to a client role, no client role reads a view past row-level security, the legacy affiliate objects are gone, no client role holds the sign-up list, and none holds the sign-up details copy, the cal.com bookings or the told-at-sign-up marks', cardinality(v_public), n;
end $$;
