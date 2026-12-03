-- 555_a_repeated_registration_gets_no_vip_link.sql
--
-- A REPEATED REGISTRATION ON THE EVENT WEBSITE GETS BACK NO VIP LINK, AND NOTHING ELSE OF THE PERSON
--
--   From the security audit of 17 Nov 2026 (Low finding L24) and the owner's decision of 4 Dec 2026
--   (final). The function fingerprint pinned below is production's after 554 (head 20261203162111,
--   read with plan-backup/affiliate_rules_489/e2e493/fingerprint.sql). If production differs when this
--   is applied, it refuses and changes nothing. Re-pin it with
--   plan-backup/l24-repeat-registration-555/build/pins.json, then rebuild.sh.
--   (The number 555 is this file's name and its errors' prefix; if it changes at commit, change it
--   here, in the 555 comments inside event_web_register (and so its AFTER md5, also in
--   scripts/event-website/undo-555.sql and in the suite), and in the suite's name.)
--
-- WHAT WAS WRONG
--
--   event_web_register (436, changed by 449, 469 and 546), for a person already registered for the
--   event (the same phone, the same name words, not closed by staff) whose typed email has the same
--   customer_email_match_key as the stored one, answered with that person's person_id, upgrade_token
--   (their VIP link), days and VIP state. Anyone who knows a guest's phone, name and email could read
--   back the guest's VIP link by registering them again.
--
-- THE RULE (the owner, 4 Dec 2026)
--
--   1. That repeat is answered exactly as a repeat with another email is: { position,
--      person_id: null, upgrade_token: null, days: null, already_registered: true, vip: null }, for a
--      live key and a test key alike. The registration's stored answer (event_registrations.answer)
--      and event_web_call's kept response (event_web_requests.response) are that answer.
--   2. Unchanged: "already registered" is still answered for a phone and a name; with the email they
--      registered with, the days asked for are still added (and to the free guest's days), and 449's
--      hold still opens or is updated for someone staff took off the list (the audit row as before);
--      someone closed by staff while the sign-up waited still signs up as someone new; a NEW person
--      still gets their own person_id, token, days and VIP state 'none'.
--   3. A registered guest gets their own link by email from the website's "Already registered? Get
--      your VIP link" (554), so nothing is lost.
--
-- WHAT THIS LEAVES ALONE: answers already stored before this (event_registrations.answer, and
--   event_web_requests.response, which event_web_call keeps 7 days) are not rewritten; a resend of
--   an OLD form (the same registration id and people) still answers what it answered then. Every
--   other function, grant, table and row.
--
-- GO-LIVE: after 554 (it refuses before it). No Edge Function change is needed (event-website
--   passes the answer as it is; its contract.ts comments change only). The website release that
--   says "already registered: get your VIP link emailed" for every repeat may go before or after.
--
-- UNDO: scripts/event-website/undo-555.sql (it refuses unless event_web_register is exactly 555's):
--   puts event_web_register back exactly as it was after 554. Run it BEFORE any older UNDO.
--
-- NO SELF-TEST INSIDE; the suite is scripts/event-website/tests/repeat-registration-no-link-555.sql.
--
-- BEFORE -> AFTER
--   function fingerprint (plan-backup/affiliate_rules_489/e2e493/fingerprint.sql)
--     ca25c4d6f2dcf902f527dfc582768b70/1490 -> 2ddcdcb1777cf8e3e34d07eaa0164f79/1490
-- md5 of pg_get_functiondef, BEFORE (production after 554) -> AFTER:
--   event_web_register(uuid,jsonb)                                 b6a5f51e29f10d60d24a9c35c9f893b8 -> e67e2986784f43e12b0c8fa75c4d3d3c
-- RELIED ON, NOT CHANGED (production after 554; also inside the fingerprint):
--   event_web_call(text,uuid,text,jsonb)                                       58b23a44bb9414e4a08d7b351c7d63a4
--   event_web_vip_link_request(text,uuid,jsonb)                                673e56356ebc96c2b2377b24076627c9
--   event_web_open_state(uuid)                                                 1eedb951b6b5f4e4420090a670b8b7be
--   event_web_person_view(uuid)                                                0f70539847a69d222d1b3b39b20e0be8
--   event_web_person_vip_state(uuid)                                           a8722b6bfd1bd7caba56057388254a0c
--   normalize_customer_phone(text)                                             b2bfac910e0c9eff402ba44e19750bee
--   normalize_customer_match_name(text)                                        0572764712e179dc606c66f9f3dbaa03
--   customer_names_match(text,text)                                            ef1af52e4888cefb6037a2291f4e011d
--   customer_email_match_key(text)                                             be468815c9626fff1728e2cfcd484b66
--   write_audit_ex(text,uuid,text,jsonb,jsonb,text,text,uuid,text,text)        6f3e0aa6b4b117c160d8c4e488bb29ed
--   event_web_new_token()                                                      199b18b78e87ca5a1d5de0d01cb51136
--   event_web_match_customer(text,text,text)                                   152f66cc65f18b4b8ef4faf947949622
--   event_web_check_self_referral(uuid,uuid)                                   c38f4d35f7bd3d02adeeb4e884089c47
--   event_web_fill_customer(uuid,uuid)                                         1323b2378d4e20c61723f03e8a5be9e7
--   event_web_apply_referral(uuid,uuid)                                        297a29d0a8b6c430c061aa751a4a0e88
--   event_web_new_customer(uuid)                                               9cc4e6004282825490a9d1d442778d5c
--   event_web_add_free_guest(uuid)                                             7ad9990881812b7163e24b50c7cf9c6f
--
-- One transaction with its history row, by the usual wrapper; nothing else is written.

do $mig$
declare
  c_fp_before constant text := 'ca25c4d6f2dcf902f527dfc582768b70/1490';
  c_fp_after constant text := '2ddcdcb1777cf8e3e34d07eaa0164f79/1490';
  c_relied constant text[] := array[
    'event_web_call(text,uuid,text,jsonb)',
    'event_web_vip_link_request(text,uuid,jsonb)',
    'event_web_open_state(uuid)',
    'event_web_person_view(uuid)',
    'event_web_person_vip_state(uuid)',
    'normalize_customer_phone(text)',
    'normalize_customer_match_name(text)',
    'customer_names_match(text,text)',
    'customer_email_match_key(text)',
    'write_audit_ex(text,uuid,text,jsonb,jsonb,text,text,uuid,text,text)',
    'event_web_new_token()',
    'event_web_match_customer(text,text,text)',
    'event_web_check_self_referral(uuid,uuid)',
    'event_web_fill_customer(uuid,uuid)',
    'event_web_apply_referral(uuid,uuid)',
    'event_web_new_customer(uuid)',
    'event_web_add_free_guest(uuid)'];
  c_relied_md5 constant text[] := array[
    '58b23a44bb9414e4a08d7b351c7d63a4',
    '673e56356ebc96c2b2377b24076627c9',
    '1eedb951b6b5f4e4420090a670b8b7be',
    '0f70539847a69d222d1b3b39b20e0be8',
    'a8722b6bfd1bd7caba56057388254a0c',
    'b2bfac910e0c9eff402ba44e19750bee',
    '0572764712e179dc606c66f9f3dbaa03',
    'ef1af52e4888cefb6037a2291f4e011d',
    'be468815c9626fff1728e2cfcd484b66',
    '6f3e0aa6b4b117c160d8c4e488bb29ed',
    '199b18b78e87ca5a1d5de0d01cb51136',
    '152f66cc65f18b4b8ef4faf947949622',
    'c38f4d35f7bd3d02adeeb4e884089c47',
    '1323b2378d4e20c61723f03e8a5be9e7',
    '297a29d0a8b6c430c061aa751a4a0e88',
    '9cc4e6004282825490a9d1d442778d5c',
    '7ad9990881812b7163e24b50c7cf9c6f'];
  -- The function replaced, in the order they are made: BEFORE and AFTER md5s, grants (kept).
  c_sigs constant text[] := array[
    'event_web_register(uuid,jsonb)'];
  c_before constant text[] := array[
    'b6a5f51e29f10d60d24a9c35c9f893b8'];
  c_after constant text[] := array[
    'e67e2986784f43e12b0c8fa75c4d3d3c'];
  c_acl constant text[] := array[
    'postgres=X/postgres,service_role=X/postgres'];
  c_defs constant text[] := array[
$d1$CREATE OR REPLACE FUNCTION public.event_web_register(p_key_id uuid, p_body jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  k public.event_web_keys%rowtype; s public.event_web_settings%rowtype; e public.events%rowtype;
  r public.event_registrations%rowtype; p public.event_registration_people%rowtype; v_prev public.event_registration_people%rowtype;
  v_test boolean; v_reg jsonb := p_body->'registration'; v_people jsonb; v_regid text; v_pmd5 text; v_state jsonb;
  v_open date[]; v_problems jsonb := '[]'; x jsonb; i integer; j integer; v_n integer;
  v_norms text[] := '{}'; v_names text[] := '{}'; v_days date[]; v_phone text; v_code text; v_ca public.customer_affiliates%rowtype;
  v_ref_state text := 'none'; v_ref uuid; v_m jsonb; v_new jsonb; v_rows jsonb := '[]'; v_union date[]; v_answer jsonb;
  v_guest public.event_guests%rowtype; v_outcome text; v_mail_ok boolean; v_self boolean;
  v_held boolean := false; v_hold_open boolean; v_now_closed boolean := false;
begin
  select * into k from public.event_web_keys where id = p_key_id;
  select * into s from public.event_web_settings where event_id = k.event_id;
  select * into e from public.events where id = k.event_id;
  v_test := k.kind = 'test';
  v_people := v_reg->'people';
  v_regid := v_reg->>'registration_id';
  v_pmd5 := md5(v_people::text);
  if v_regid !~ '^REG-[0-9]{8}-[0-9A-F]{8}$' or jsonb_typeof(v_people) <> 'array'
     or jsonb_array_length(v_people) not between 1 and 10 then
    raise exception using errcode = '22023', message = 'event_web_register: malformed registration'; end if;
  v_state := public.event_web_open_state(e.id);
  if v_state->>'closed_reason' is not null then
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'closed', 'reason', v_state->>'closed_reason'); end if;

  v_n := jsonb_array_length(v_people);
  v_open := array(select (d->>'date')::date from jsonb_array_elements(v_state->'days') d where (d->>'open')::boolean);
  for x, i in select t.v, t.n::integer from jsonb_array_elements(v_people) with ordinality t(v, n) loop
    if (x->>'position')::integer is distinct from i then
      raise exception using errcode = '22023', message = 'event_web_register: positions are not 1..n in order'; end if;
    v_phone := public.normalize_customer_phone(x->>'phone');
    v_norms := v_norms || coalesce(v_phone, '');
    v_names := v_names || btrim(btrim(coalesce(x->>'first_name', '')) || ' ' || btrim(coalesce(x->>'last_name', '')));
    if v_phone is null then
      v_problems := v_problems || jsonb_build_object('position', i, 'field', 'phone', 'code', 'phone_not_accepted',
        'message', 'This phone number could not be read. Enter it with its country code, e.g. +65 9123 4567.');
    end if;
    v_days := array(select distinct (d #>> '{}')::date from jsonb_array_elements(x->'days') d order by 1);
    if cardinality(v_days) = 0 or not (v_days <@ v_open) then
      v_problems := v_problems || jsonb_build_object('position', i, 'field', 'days', 'code', 'day_closed',
        'message', 'A chosen day can no longer be chosen. Choose another day.');
    end if;
  end loop;
  for i in 1 .. v_n loop
    for j in i + 1 .. v_n loop
      if v_norms[i] <> '' and v_norms[i] = v_norms[j]
         and (public.normalize_customer_match_name(v_names[i]) = public.normalize_customer_match_name(v_names[j])
              or public.customer_names_match(v_names[i], v_names[j])) then
        v_problems := v_problems || jsonb_build_object('position', j, 'field', 'people', 'code', 'same_person_twice',
          'message', format('Person %s is the same as person %s (same phone and name).', j, i));
      end if;
    end loop;
  end loop;
  if jsonb_array_length(v_problems) > 0 then
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'invalid', 'problems', v_problems); end if;

  -- 162's lock on each phone (sorted, so two forms cannot deadlock), then the event's.
  for v_phone in select distinct u from unnest(v_norms) u order by 1 loop
    perform pg_advisory_xact_lock(hashtextextended('customer-identity:' || v_phone, 0));
  end loop;
  perform pg_advisory_xact_lock(hashtextextended('event-registration:' || e.id::text, 0));

  -- The same form again answers as it did; other people under its id are refused.
  select * into r from public.event_registrations where event_id = e.id and registration_id = v_regid;
  if found then
    if r.people_md5 = v_pmd5 and r.is_test = v_test and r.answer is not null then return r.answer; end if;
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'invalid', 'problems', jsonb_build_array(
      jsonb_build_object('position', null, 'field', 'registration_id', 'code', 'id_reused',
        'message', 'This form was already sent with other people. Open the form again to register them.')));
  end if;
  if exists (select 1 from public.event_registrations where registration_id = v_regid) then
    return jsonb_build_object('ok', true, 'test', v_test, 'status', 'invalid', 'problems', jsonb_build_array(
      jsonb_build_object('position', null, 'field', 'registration_id', 'code', 'id_reused',
        'message', 'This form was already sent. Open the form again to register.')));
  end if;

  -- The referral link, read once for the form (392's rules).
  v_code := nullif(upper(btrim(coalesce(v_reg->>'referral_code', ''))), '');
  if v_code is not null then
    select ca.* into v_ca from public.customer_affiliates ca
      join public.customers c on c.id = ca.customer_id and c.deleted_at is null
     where ca.referral_code = v_code and ca.deleted_at is null;
    if v_ca.id is null then v_ref_state := 'unknown_code';
    elsif v_ca.manually_suspended or v_ca.status <> 'active' then v_ref_state := 'link_off'; v_ref := v_ca.customer_id;
    else v_ref_state := 'valid'; v_ref := v_ca.customer_id; end if;
  end if;
  insert into public.event_registrations (event_id, registration_id, is_test, key_id, submitted_at, referral_code,
                                          referrer_customer_id, referral_state, people_count, people_md5)
  values (e.id, v_regid, v_test, k.id, nullif(v_reg->>'submitted_at', '')::timestamptz, v_code, v_ref, v_ref_state,
          v_n, v_pmd5)
  returning * into r;

  for x, i in select t.v, t.n::integer from jsonb_array_elements(v_people) with ordinality t(v, n) loop
    v_days := array(select distinct (d #>> '{}')::date from jsonb_array_elements(x->'days') d order by 1);
    -- Already registered for this event (this phone, the same words).
    select p2.* into v_prev from public.event_registration_people p2
     where p2.event_id = e.id and p2.is_test = v_test and p2.match <> 'closed' and p2.phone_norm = v_norms[i]
       and (public.normalize_customer_match_name(p2.full_name) = public.normalize_customer_match_name(v_names[i])
            or public.customer_names_match(p2.full_name, v_names[i]))
     order by p2.created_at limit 1;
    if v_prev.id is not null then
      -- 436: only the email they registered with (its inbox, as 433 compares
      -- them) reaches their record. Anyone else who knows a phone and a name
      -- is told "already registered" and gets nothing: no VIP link, no days,
      -- no names (the person's confirmation email has their link).
      -- 555 (L24; the owner, 4 Dec 2026): with that email too the answer is
      -- only "already registered" (below), the same row as under another email.
      v_mail_ok := v_prev.email is not null
        and public.customer_email_match_key(v_prev.email)
            = public.customer_email_match_key(nullif(lower(btrim(coalesce(x->>'email', ''))), ''));
      if not coalesce(v_mail_ok, false) then
        v_rows := v_rows || jsonb_build_object('position', i, 'person_id', null, 'upgrade_token', null, 'days', null,
          'already_registered', true, 'vip', null);
        v_prev := null;
        continue;
      end if;
      -- Their days are added, nothing else; while their VIP record stands it
      -- covers every day. A guest staff took off the list stays off (staff
      -- put them back): the attempt is noted for staff.
      v_union := array(select distinct d from unnest(v_prev.days || v_days) d order by 1);
      if v_test or exists (select 1 from public.event_guests g where g.id = v_prev.vip_guest_id and g.status = 'registered') then
        update public.event_registration_people set days = v_union, updated_at = now() where id = v_prev.id;
      else
        select * into v_guest from public.event_guests where id = v_prev.free_guest_id for update;
        if v_guest.id is not null and v_guest.status = 'registered' then
          update public.event_registration_people set days = v_union, updated_at = now() where id = v_prev.id;
          insert into public.event_guest_days (guest_id, day) select v_guest.id, d from unnest(v_days) d
          on conflict (guest_id, day) do nothing;
        elsif v_guest.id is not null and coalesce(v_guest.cancelled_reason, '') not like 'Upgraded to VIP%' then
          -- 449 (the owner, 22 Oct 2026: "Hold for staff to decide"): still off
          -- the list, and held for staff under To match ("Signed up again after
          -- being taken off the list"): they put them back (with the days asked
          -- now) or an Owner or Manager closes it. Signing up again while held
          -- updates the same hold (the days asked are added); one audit row per
          -- sign-up. The website is told no days (days: []): their place is to
          -- be confirmed, nothing is confirmed by email, no VIP is offered.
          -- Their record is read again and locked (as a Close locks it): if
          -- staff closed their registration while this sign-up waited, they
          -- sign up as someone new (below), as after a Close. The hold starts
          -- no earlier than the removal it answers (a removal that committed
          -- while this sign-up waited is later than its now()), so it is
          -- always seen as open.
          select * into v_prev from public.event_registration_people where id = v_prev.id for update;
          if v_prev.match = 'closed' then
            v_now_closed := true;
          else
            v_hold_open := v_prev.signed_up_again_at is not null and v_prev.signed_up_again_resolved_at is null
                           and v_prev.signed_up_again_at >= coalesce(v_guest.cancelled_at, '-infinity'::timestamptz);
            update public.event_registration_people
               set signed_up_again_at = case when v_hold_open then signed_up_again_at else greatest(now(), v_guest.cancelled_at) end,
                   signed_up_again_days = case when v_hold_open
                                               then array(select distinct d from unnest(signed_up_again_days || v_days) d order by 1)
                                               else v_days end,
                   signed_up_again_resolved_at = null, updated_at = now()
             where id = v_prev.id;
            perform public.write_audit_ex('event_guests', v_guest.id, 'event_guest_register_again_refused',
              jsonb_build_object('status', v_guest.status, 'cancelled_reason', v_guest.cancelled_reason),
              jsonb_build_object('event_id', e.id, 'source', 'website', 'registration_id', v_regid, 'days', to_jsonb(v_days),
                                 'person_id', v_prev.id, 'hold', case when v_hold_open then 'updated' else 'opened' end), 'events',
              'Signed up again on the website after staff took them off the list: held for staff (To match: put them back on the list, or close it)', null);
            v_held := true;
          end if;
        end if;
        v_guest := null;
      end if;
      -- 449: closed while this sign-up waited (above): not them any more; a new sign-up, below.
      if not v_now_closed then
        -- 555 (L24; the owner, 4 Dec 2026): a repeated registration gets back
        -- nothing of the person, whatever key: no VIP link (upgrade_token), no
        -- person_id, no days, no VIP state; exactly the row for another email.
        -- Their days are added and 449's hold opens as above. Their own link
        -- is emailed to the email they registered with, from the website's
        -- "Already registered? Get your VIP link" (554).
        v_rows := v_rows || jsonb_build_object('position', i, 'person_id', null, 'upgrade_token', null, 'days', null,
          'already_registered', true, 'vip', null);
        v_prev := null; v_held := false;
        continue;
      end if;
      v_prev := null; v_now_closed := false;
    end if;

    insert into public.event_registration_people (registration_ref, event_id, position, is_test, first_name, last_name,
        full_name, phone, phone_norm, email, days, vip_requested, match, upgrade_token)
    values (r.id, e.id, i, v_test, btrim(x->>'first_name'), nullif(btrim(coalesce(x->>'last_name', '')), ''), v_names[i],
            btrim(x->>'phone'), v_norms[i], nullif(lower(btrim(coalesce(x->>'email', ''))), ''), v_days,
            coalesce((x->>'vip')::boolean, false), case when v_test then 'test' else 'held' end, public.event_web_new_token())
    returning * into p;
    v_m := public.event_web_match_customer(p.phone_norm, p.full_name, p.email);
    -- 469 (the Owner, 24 Oct 2026): found by the phone and the email (the
    -- name picked no one, or several), but that customer is already on this
    -- event's list in any way: a guest of theirs on this event, whatever its
    -- source or state (a website sign-up's, one staff added, a ticket guest
    -- from an invoice, one staff took off the list), or a sign-up of theirs
    -- for it (whatever its state; an earlier person in this form too): held
    -- for staff, never linked into a second guest row. Under another name:
    -- 'phone_and_email_in_use', that customer the candidate; under a name
    -- several customers on the phone have: 'several_name_matches', those the
    -- candidates (that sign-up's hold before 469). A sign-up does not put
    -- back someone staff took off (449), and two people in one form are two
    -- people. A sign-up whose name picks one customer keeps 449's rules. A
    -- test key sees this event's guests as a live key does (its own earlier
    -- test sign-ups have no customer: not those).
    if v_m->>'kind' = 'phone_and_email' and (
         exists (select 1 from public.event_guests g
                  where g.event_id = e.id and g.customer_id = (v_m->>'customer_id')::uuid)
         or exists (select 1 from public.event_registration_people p3
                     where p3.event_id = e.id and p3.is_test = v_test and p3.id <> p.id
                       and p3.customer_id = (v_m->>'customer_id')::uuid)) then
      v_m := case when v_m ? 'name_matches'
                  then jsonb_build_object('kind', 'held', 'hold_reason', 'several_name_matches', 'candidates', v_m->'name_matches')
                  else jsonb_build_object('kind', 'held', 'hold_reason', 'phone_and_email_in_use',
                                          'candidates', jsonb_build_array(v_m->'customer_id')) end;
    end if;
    -- 436 (the owner, 21 Oct 2026): the affiliate's name (the same words) on
    -- a phone and email no customer has is held for staff, her record the
    -- one to link: linked, she is herself (not referred; her own referrer
    -- earns on her VIP as usual); made a new customer, someone else with her
    -- name, not referred through this link. Her link switched off too (the
    -- review of 21 Oct 2026): nobody is referred through it either way.
    if v_m->>'kind' = 'new' and r.referral_state in ('valid', 'link_off')
       and public.event_web_check_self_referral(p.id, null) then
      v_m := jsonb_build_object('kind', 'held', 'hold_reason', 'affiliate_name',
                                'candidates', jsonb_build_array(r.referrer_customer_id));
    end if;
    if v_test then
      -- 436: a test key changes nothing: what a live key would have done is kept
      -- (her own record matched through her switched-off link: self, as
      -- event_web_apply_referral says).
      v_self := (r.referral_state = 'valid'
                 or (r.referral_state = 'link_off' and v_m->>'kind' in ('exact', 'same_words', 'phone_and_email')
                     and (v_m->>'customer_id')::uuid = r.referrer_customer_id))
                and public.event_web_check_self_referral(p.id, case when v_m->>'kind' in ('exact', 'same_words', 'phone_and_email')
                                                                    then (v_m->>'customer_id')::uuid end);
      update public.event_registration_people
         set test_outcome = jsonb_build_object(
               'match', case when v_m->>'kind' = 'new' then 'new_customer' else v_m->>'kind' end,
               'hold_reason', v_m->'hold_reason',
               'referral', case when r.referral_state = 'none' then null
                                when v_self then 'self'
                                when r.referral_state <> 'valid' then r.referral_state
                                when v_m->>'kind' = 'held' then 'held'
                                when v_m->>'kind' = 'new' then 'created'
                                else 'already_customer' end)
       where id = p.id;
    else
      -- 469: found by the phone and the email ('phone_and_email'): linked as
      -- a name match is (the referral rules alike).
      if v_m->>'kind' in ('exact', 'same_words', 'phone_and_email') then
        perform public.event_web_fill_customer((v_m->>'customer_id')::uuid, p.id);
        v_outcome := public.event_web_apply_referral(p.id, (v_m->>'customer_id')::uuid);
        update public.event_registration_people
           set customer_id = (v_m->>'customer_id')::uuid, match = v_m->>'kind', referral_outcome = v_outcome
         where id = p.id;
      elsif v_m->>'kind' = 'held' then
        -- Her name is not referred, whether staff attach her to her record or
        -- make a customer of them (someone else with her name; attached to
        -- another existing customer, they are that customer: already_customer);
        -- anyone else's referral waits for them (made a customer on her own
        -- phone or email inbox, or on another customer's phone: until an
        -- Owner or Manager checks them).
        v_self := r.referral_state = 'valid' and public.event_web_check_self_referral(p.id, null);
        update public.event_registration_people
           set match = 'held', hold_reason = v_m->>'hold_reason',
               candidate_customer_ids = array(select (c #>> '{}')::uuid from jsonb_array_elements(v_m->'candidates') c),
               referral_outcome = case when v_self then 'self'
                                       when r.referral_state = 'valid' then 'held'
                                       when r.referral_state <> 'none' then r.referral_state end
         where id = p.id;
      else
        v_new := public.event_web_new_customer(p.id);
        update public.event_registration_people
           set customer_id = (v_new->>'customer_id')::uuid, match = 'new_customer',
               referral_outcome = v_new->>'referral_outcome'
         where id = p.id;
      end if;
      perform public.event_web_add_free_guest(p.id);
    end if;
    v_rows := v_rows || jsonb_build_object('position', i, 'person_id', p.id, 'upgrade_token', p.upgrade_token,
      'days', to_jsonb(v_days), 'already_registered', false, 'vip', 'none');
  end loop;

  -- The answer never says who was matched, made, held or referred.
  v_answer := jsonb_build_object('ok', true, 'test', v_test, 'status', 'registered', 'registration_id', v_regid,
                                 'people', v_rows);
  update public.event_registrations set answer = v_answer where id = r.id;
  return v_answer;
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
      raise exception '555: public.% is missing. Nothing was changed.', c_sigs[i]; end if;
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_sigs[i]))) = c_after[i] then v_done := v_done + 1; end if;
  end loop;
  if v_fp = c_fp_after and v_done = cardinality(c_sigs) then
    raise exception '555 is already in on this database; nothing was changed.'; end if;
  if v_done > 0 then
    raise exception '555: part of it is there (% of % functions changed), but 555 is not in as made. Re-read them before applying; nothing was changed.',
      v_done, cardinality(c_sigs); end if;
  if v_fp is distinct from c_fp_before then
    raise exception '555: the functions are not production''s after 554 (fingerprint %, expected %). Nothing was changed.', v_fp, c_fp_before; end if;
  for i in 1 .. cardinality(c_sigs) loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_sigs[i]))) <> c_before[i] then
      raise exception '555: public.% is not the version this was tested against. Nothing was changed.', c_sigs[i]; end if;
    if (select coalesce(string_agg(x::text, ',' order by x::text), '') from pg_proc p, unnest(p.proacl) x
         where p.oid = to_regprocedure('public.' || c_sigs[i])) is distinct from c_acl[i] then
      raise exception '555: the grants of public.% are not the tested ones. Nothing was changed.', c_sigs[i]; end if;
  end loop;
  for i in 1 .. cardinality(c_relied) loop
    if to_regprocedure('public.' || c_relied[i]) is null
       or md5(pg_get_functiondef(to_regprocedure('public.' || c_relied[i]))) <> c_relied_md5[i] then
      raise exception '555: public.% is missing or not the version this was tested against. Nothing was changed.', c_relied[i]; end if;
  end loop;
  for i in 1 .. cardinality(c_defs) loop
    if md5(c_defs[i]) <> c_after[i] then v_bad := v_bad || format(' %s=%s', c_sigs[i], md5(c_defs[i])); end if;
  end loop;
  if v_bad <> '' then
    raise exception '555: the text is not the tested one:%. Nothing was changed.', v_bad; end if;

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
      raise exception '555: public.% was made other than tested (its text, grants or owner)', c_sigs[i]; end if;
  end loop;
  for i in 1 .. cardinality(c_relied) loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_relied[i]))) <> c_relied_md5[i] then
      raise exception '555: public.% changed', c_relied[i]; end if;
  end loop;
  select md5(string_agg(md5(pg_get_functiondef(p.oid)), '' order by p.oid::regprocedure::text)) || '/' || count(*) into v_fp
    from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f';
  if v_fp is distinct from c_fp_after then
    raise exception '555: the function fingerprint after installing is % , not the tested %', v_fp, c_fp_after; end if;

  perform set_config('lock_timeout', v_lock, true);
  perform set_config('search_path', v_path, true);
  perform pg_notify('pgrst', 'reload schema');
end $mig$;
