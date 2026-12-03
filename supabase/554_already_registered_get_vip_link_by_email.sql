-- 554_already_registered_get_vip_link_by_email.sql
--
-- "ALREADY REGISTERED? GET VIP": A REGISTERED GUEST ASKS FOR THEIR OWN VIP LINK ON THE EVENT'S WEBSITE,
-- AND IT IS EMAILED TO THE EMAIL THEY REGISTERED WITH
--
--   The owner approved the design on 3 Dec 2026 (plan-backup/vip-link-request-2026-12-03/DESIGN.md)
--   and decided its open points (3 Dec 2026, final):
--     1. At most 30 VIP link emails a day per event, drawn from the existing shared email budget.
--     2. Only people whose VIP state is 'none' get a link.
--     3. A TEST key sends a real email, to the test registration's own address.
--     4. The Vercel firewall stays as it is (the website's part).
--     5. The sender is the auth emails' Gmail account, sender name and reply-to (the edge function).
--   The function fingerprint pinned below is production's after 553 (head 20261203100055, read with
--   plan-backup/affiliate_rules_489/e2e493/fingerprint.sql). If production differs when this is
--   applied, it refuses and changes nothing. First built on 552, re-pinned on 553 (live 3 Dec 2026,
--   save_product only; this file does not touch it). If another migration lands first, re-pin it
--   (build554/pins.json, then rebuild.sh) and rebuild the wrapper.
--   (The number 554 is this file's name and its errors' prefix; if it changes at commit, change it
--   here, in the 554 comments inside the function (and so its md5, also in
--   scripts/event-website/undo-554.sql and in the suite), and in the suite's name.)
--
-- WHAT THIS ADDS (nothing existing is changed; 1489 public functions -> 1490)
--
--   * public.event_web_vip_link_request(p_key_hash text, p_request_id uuid, p_body jsonb): the
--     service role's alone (the event-website edge function). p_body is the website's WRITE message
--     { type: 'vip_link_request', event, request: { phone, email, submitted_at } } (contract.ts).
--     In this order, and everything before the match is the same whatever was typed:
--       - the key as event_web_call checks it (unknown, revoked, no website settings, a deleted
--         event: bad_key; another event's code: wrong_event); last_used_at at most once a minute;
--         no request id, or a body outside the shape: invalid_request with the field's path;
--       - the salt (none: it raises, the edge function answers 503);
--       - one at a time per event (an advisory lock), so the counts cannot be raced;
--       - a request id this key sent before: the same answer, never a second email;
--       - the key's own budget: 60 tries in 10 minutes -> too_many_requests (nothing recorded);
--       - the phone read by the customer phone policy (normalize_customer_phone, as registration
--         keeps phone_norm), the email as sign-up compares it (customer_email_match_key);
--       - limits, counting EVERY earlier try of the event with the same salted key, whatever came
--         of it: 3 an hour and 5 a day per phone, then per email;
--       - the match: people of this event, live people for a live key and test people for a test
--         key, with this phone_norm and an email of the same match key; of those, the ones not
--         closed by staff and not waiting under To match, whose VIP state is 'none' and whose own
--         page offers VIP now (event_web_person_view's can_upgrade: not paid or waiting, not taken
--         off the list or held after signing up again, the event not ended or deleted, the website
--         not Off, VIP on sale); at most 10;
--       - the site: the Website tab's Sync URL's https origin (none: nothing to link to);
--       - 30 emails a day per event (tries that matched nothing never count here);
--       - one row in event_vip_link_requests for every try that got this far; for an email sent by
--         a LIVE key one Audit Log row per person (event_web_vip_link_emailed, as the settings'
--         acting profile, as 526's Copy VIP link writes event_web_vip_link_copied); a test key
--         writes none; rows older than 30 days go, 300 at a time.
--     It answers { ok: true, test, status: 'received' } every time, and ONLY when an email is to go
--     out also 'deliver': { id (the row's id, the email's request id), to (the email STORED on the
--     first matched person's registration, never the typed one), site_url, event_title, tokens }.
--     The edge function never passes 'deliver' on: it answers the website with a literal.
--   * public.event_vip_link_requests: every try that reached the match step: event, key, test or
--     live, phone_key and email_key (hex sha256 of the salt and the normalised value), outcome
--     (queued, no_match, not_available, phone_limit, email_limit, day_limit, no_site), the people
--     whose links were queued (ids only), time. No phone, email, name or token. Unique per key and
--     request id. Row level security on, no policy, every API role's rights revoked.
--   * public.event_vip_link_salt: one row, a random salt made here (as 529's referral_sender_salt).
--     Row level security on, no policy, every API role's rights revoked.
--
-- WHAT THIS LEAVES ALONE: every existing function (event_web_call, event_web_key_check and the nine
--   suites that run through them stay as they are), table, grant and row. auth_email_deliveries
--   takes the new action 'vip_link' as it is (its action column has no check).
--
-- GO-LIVE: after 553 (it refuses before it). Then deploy event-website (--no-verify-jwt); the live
--   website never sends the new type until its own release.
--
-- UNDO: scripts/event-website/undo-554.sql (it refuses unless the function and both tables are
--   exactly 554's): drops the function and the two tables (the salt and every recorded try are gone
--   for good; the Audit Log rows stay). Run it BEFORE any older UNDO.
--
-- NO SELF-TEST INSIDE; the suite is scripts/event-website/tests/vip-link-request-554.sql.
--
-- BEFORE -> AFTER
--   function fingerprint (plan-backup/affiliate_rules_489/e2e493/fingerprint.sql)
--     80ed54181bf73ddaf2b1d3c11cb2a0cf/1489 -> ca25c4d6f2dcf902f527dfc582768b70/1490
--   event_web_vip_link_request(text,uuid,jsonb)                             (new) -> 673e56356ebc96c2b2377b24076627c9
-- RELIED ON, NOT CHANGED (production after 553; also inside the fingerprint):
--   event_web_person_view(uuid)                                             0f70539847a69d222d1b3b39b20e0be8
--   event_web_person_vip_state(uuid)                                        a8722b6bfd1bd7caba56057388254a0c
--   event_web_open_state(uuid)                                              1eedb951b6b5f4e4420090a670b8b7be
--   normalize_customer_phone(text)                                          b2bfac910e0c9eff402ba44e19750bee
--   inspect_customer_phone(text,text)                                       6672c4d1963996f3b601896f4a55916e
--   customer_email_match_key(text)                                          be468815c9626fff1728e2cfcd484b66
--   write_audit_ex(text,uuid,text,jsonb,jsonb,text,text,uuid,text,text)     6f3e0aa6b4b117c160d8c4e488bb29ed
--
-- One transaction with its history row, by the usual wrapper; nothing else is written.

do $mig$
declare
  -- The function fingerprint (every public function's pg_get_functiondef, as fingerprint.sql reads
  -- it): production's after 553, and after this.
  c_fp_before constant text := '80ed54181bf73ddaf2b1d3c11cb2a0cf/1489';
  c_fp_after constant text := 'ca25c4d6f2dcf902f527dfc582768b70/1490';
  -- Relied on (inside the fingerprint too; checked by name so a refusal says which).
  c_relied constant text[] := array[
    'event_web_person_view(uuid)',
    'event_web_person_vip_state(uuid)',
    'event_web_open_state(uuid)',
    'normalize_customer_phone(text)',
    'inspect_customer_phone(text,text)',
    'customer_email_match_key(text)',
    'write_audit_ex(text,uuid,text,jsonb,jsonb,text,text,uuid,text,text)'];
  c_relied_md5 constant text[] := array[
    '0f70539847a69d222d1b3b39b20e0be8',
    'a8722b6bfd1bd7caba56057388254a0c',
    '1eedb951b6b5f4e4420090a670b8b7be',
    'b2bfac910e0c9eff402ba44e19750bee',
    '6672c4d1963996f3b601896f4a55916e',
    'be468815c9626fff1728e2cfcd484b66',
    '6f3e0aa6b4b117c160d8c4e488bb29ed'];
  -- The columns each table read must have, as 'name type', separated by |.
  c_need constant text[][] := array[
    ['event_web_keys', 'id uuid|event_id uuid|kind text|key_hash text|last_used_at timestamp with time zone|revoked_at timestamp with time zone'],
    ['event_web_settings', 'event_id uuid|code text|store_id uuid|acting_profile_id uuid|sync_url text'],
    ['events', 'id uuid|name text|deleted_at timestamp with time zone'],
    ['event_registration_people', 'id uuid|event_id uuid|is_test boolean|phone_norm text|email text|match text|upgrade_token text|free_guest_id uuid|vip_guest_id uuid|position integer|created_at timestamp with time zone']];
  c_md5 constant text := '673e56356ebc96c2b2377b24076627c9';
  c_acl constant text := 'postgres=X/postgres,service_role=X/postgres';
  c_def constant text := $d1$CREATE OR REPLACE FUNCTION public.event_web_vip_link_request(p_key_hash text, p_request_id uuid, p_body jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  k public.event_web_keys%rowtype; s public.event_web_settings%rowtype;
  v_test boolean; v_answer jsonb; v_salt text; v_phone_in text; v_email_in text; v_phone text; v_email text;
  v_phone_key text; v_email_key text; v_outcome text; v_n integer; v_oldest timestamptz; v_site text;
  v_found boolean := false; v_ids uuid[] := '{}'; v_tokens text[] := '{}'; v_to text; v_sub text;
  v_row uuid := gen_random_uuid(); r record;
begin
  -- 554 ("Already registered? Get VIP", the owner, 3 Dec 2026): someone typed the phone and the
  -- email they registered with on the event's website. When both are those of people registered
  -- for this event (a live key: live people; a test key: test people) whose VIP state is 'none'
  -- and whose own VIP page would offer VIP now, the answer hands the event-website function what
  -- it needs to email their own VIP links to the email STORED on their registration (never the
  -- typed one). The edge function passes on nothing of this answer: the website always gets
  -- { ok, test, status: 'received' }. Every try is recorded with the phone and the email only as
  -- salted hashes. The limits (3 an hour and 5 a day per phone and per email, counting every try;
  -- 30 emails a day per event) say nothing to the caller; only the key's budget (60 tries in 10
  -- minutes) does, and it does not depend on what was typed.
  if jsonb_typeof(p_body) is distinct from 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_request', 'field', 'body'); end if;
  -- The key, as event_web_call checks it: by its SHA-256, one answer for unknown and revoked, a
  -- key of an event without website settings, a key of a deleted event.
  select * into k from public.event_web_keys where key_hash = p_key_hash and revoked_at is null;
  if not found then return jsonb_build_object('ok', false, 'error', 'bad_key'); end if;
  select * into s from public.event_web_settings where event_id = k.event_id;
  if not found then return jsonb_build_object('ok', false, 'error', 'bad_key'); end if;
  if exists (select 1 from public.events e where e.id = k.event_id and e.deleted_at is not null) then
    return jsonb_build_object('ok', false, 'error', 'bad_key'); end if;
  if (p_body->>'event') is distinct from s.code then
    return jsonb_build_object('ok', false, 'error', 'wrong_event'); end if;
  if k.last_used_at is null or k.last_used_at < now() - interval '1 minute' then
    update public.event_web_keys set last_used_at = now() where id = k.id;
  end if;
  if p_request_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_request', 'field', 'x-energia-request-id'); end if;
  -- The shape (the edge function checked it already): the field's path, never its value.
  if (p_body->>'type') is distinct from 'vip_link_request' then
    return jsonb_build_object('ok', false, 'error', 'invalid_request', 'field', 'type'); end if;
  if jsonb_typeof(p_body->'request') is distinct from 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_request', 'field', 'request'); end if;
  v_phone_in := case when jsonb_typeof(p_body #> '{request,phone}') = 'string' then btrim(p_body #>> '{request,phone}') end;
  if v_phone_in is null or char_length(v_phone_in) not between 1 and 20 or v_phone_in !~ '^[+0-9 ()-]+$'
     or v_phone_in !~ '[0-9]' then
    return jsonb_build_object('ok', false, 'error', 'invalid_request', 'field', 'request.phone'); end if;
  v_email_in := case when jsonb_typeof(p_body #> '{request,email}') = 'string' then btrim(p_body #>> '{request,email}') end;
  if v_email_in is null or char_length(v_email_in) not between 3 and 254
     or v_email_in !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_request', 'field', 'request.email'); end if;

  v_test := k.kind = 'test';
  v_answer := jsonb_build_object('ok', true, 'test', v_test, 'status', 'received');
  -- No salt: refuse whole (the edge function answers 503); never a key made without it.
  select x.salt into v_salt from public.event_vip_link_salt x where x.id;
  if v_salt is null then
    raise exception '554: the salt (public.event_vip_link_salt) is missing, so no try can be counted';
  end if;
  -- One at a time per event, so counting and recording cannot be raced.
  perform pg_advisory_xact_lock(hashtextextended('event-vip-link:' || k.event_id::text, 0));
  -- The same request again (a retry of one press): the same answer, and never a second email.
  if exists (select 1 from public.event_vip_link_requests q where q.key_id = k.id and q.request_id = p_request_id) then
    return v_answer; end if;
  -- The key's own budget, on this table alone: 60 tries in 10 minutes. Nothing is recorded.
  select count(*), min(q.created_at) into v_n, v_oldest from public.event_vip_link_requests q
   where q.key_id = k.id and q.created_at > now() - interval '10 minutes';
  if v_n >= 60 then
    return jsonb_build_object('ok', false, 'error', 'too_many_requests',
      'retry_after_seconds', greatest(1, ceil(600 - extract(epoch from now() - v_oldest)))::integer);
  end if;

  -- As registration keeps them: the phone by the customer phone policy (phone_norm), the email as
  -- sign-up compares it. An unreadable phone matches no one; its key is made of the digits typed.
  v_phone := public.normalize_customer_phone(v_phone_in);
  v_email := public.customer_email_match_key(v_email_in);
  v_phone_key := encode(sha256(convert_to(v_salt || '|phone|'
                   || coalesce(v_phone, 'typed:' || regexp_replace(v_phone_in, '[^0-9]', '', 'g')), 'UTF8')), 'hex');
  v_email_key := encode(sha256(convert_to(v_salt || '|email|' || coalesce(v_email, 'typed:' || lower(v_email_in)), 'UTF8')), 'hex');

  -- The limits count every earlier try of this event with the same key, whatever came of it.
  if (select count(*) from public.event_vip_link_requests q
       where q.event_id = k.event_id and q.phone_key = v_phone_key and q.created_at > now() - interval '1 hour') >= 3
     or (select count(*) from public.event_vip_link_requests q
          where q.event_id = k.event_id and q.phone_key = v_phone_key and q.created_at > now() - interval '24 hours') >= 5 then
    v_outcome := 'phone_limit';
  elsif (select count(*) from public.event_vip_link_requests q
          where q.event_id = k.event_id and q.email_key = v_email_key and q.created_at > now() - interval '1 hour') >= 3
     or (select count(*) from public.event_vip_link_requests q
          where q.event_id = k.event_id and q.email_key = v_email_key and q.created_at > now() - interval '24 hours') >= 5 then
    v_outcome := 'email_limit';
  end if;

  if v_outcome is null then
    -- Both must be theirs. A link goes only where the person's own page would offer VIP now
    -- (event_web_person_view's can_upgrade) and their VIP state is 'none'; never to someone closed
    -- by staff or waiting under To match; at most 10 (one form's people).
    for r in
      select p.id, p.email, p.upgrade_token, p.match, public.event_web_person_view(p.id) as view
        from public.event_registration_people p
       where p.event_id = k.event_id and p.is_test = v_test
         and v_phone is not null and p.phone_norm = v_phone
         and v_email is not null and p.email is not null and public.customer_email_match_key(p.email) = v_email
       order by p.created_at, p.position, p.id
    loop
      v_found := true;
      if r.match not in ('closed', 'held') and r.view->>'vip' = 'none'
         and coalesce((r.view->>'can_upgrade')::boolean, false) and cardinality(v_ids) < 10 then
        v_ids := v_ids || r.id;
        v_tokens := v_tokens || r.upgrade_token;
        v_to := coalesce(v_to, btrim(r.email));
      end if;
    end loop;
    v_outcome := case when not v_found then 'no_match' when cardinality(v_ids) = 0 then 'not_available' end;
  end if;
  if v_outcome is null then
    -- Where the links point: the site of the Website tab's Sync URL, as the Guests tab shows it.
    v_site := substring(s.sync_url from '^(https://[^/]+)');
    if v_site is null then v_outcome := 'no_site'; end if;
  end if;
  if v_outcome is null then
    -- 30 emails a day per event; only emails count here.
    if (select count(*) from public.event_vip_link_requests q
         where q.event_id = k.event_id and q.outcome = 'queued' and q.created_at > now() - interval '24 hours') >= 30 then
      v_outcome := 'day_limit';
    else
      v_outcome := 'queued';
    end if;
  end if;

  -- One row for every try that got this far, matched or not.
  insert into public.event_vip_link_requests (id, event_id, key_id, request_id, is_test, phone_key, email_key, outcome, person_ids)
  values (v_row, k.event_id, k.id, p_request_id, v_test, v_phone_key, v_email_key, v_outcome,
          case when v_outcome = 'queued' then v_ids else '{}'::uuid[] end);
  -- A live key's email: one Audit Log row per person (as 526's Copy VIP link), as the settings'
  -- acting profile. Never the token, the phone or the email. A test key writes none.
  if v_outcome = 'queued' and not v_test then
    v_sub := current_setting('request.jwt.claim.sub', true);
    perform set_config('request.jwt.claim.sub', s.acting_profile_id::text, true);
    perform public.write_audit_ex('event_registration_people', p.id, 'event_web_vip_link_emailed', null,
              jsonb_build_object('event_id', k.event_id, 'person_id', p.id, 'free_guest_id', p.free_guest_id,
                                 'vip_guest_id', p.vip_guest_id, 'position', p.position, 'request', v_row),
              'events', null, s.store_id)
       from public.event_registration_people p where p.id = any (v_ids);
    perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
  end if;
  -- A few hundred old rows at a time: tries are kept 30 days.
  delete from public.event_vip_link_requests
   where ctid in (select ctid from public.event_vip_link_requests where created_at < now() - interval '30 days' limit 300);

  if v_outcome = 'queued' then
    return v_answer || jsonb_build_object('deliver', jsonb_build_object(
      'id', v_row, 'to', v_to, 'site_url', v_site,
      'event_title', (select e.name from public.events e where e.id = k.event_id),
      'tokens', to_jsonb(v_tokens)));
  end if;
  return v_answer;
end $function$
$d1$;
  v_path text := current_setting('search_path');
  v_lock text := current_setting('lock_timeout');
  v_fp text; v_cols text; i int;
begin
  -- Definitions are read and compared with public alone on the search path.
  perform set_config('search_path', 'public', true);
  -- A busy object waits 5 seconds at most, then this refuses whole.
  perform set_config('lock_timeout', '5s', true);

  -- 1. Checks: nothing is changed before all of them pass.
  select md5(string_agg(md5(pg_get_functiondef(p.oid)), '' order by p.oid::regprocedure::text)) || '/' || count(*) into v_fp
    from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f';
  if v_fp = c_fp_after and to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)') is not null
         and md5(pg_get_functiondef(to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)'))) = c_md5
         and (select coalesce(string_agg(x::text, ',' order by x::text), '') from pg_proc p, unnest(p.proacl) x
               where p.oid = to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)')) is not distinct from c_acl
         and (select p.proconfig from pg_proc p where p.oid = to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)')) is not distinct from array['search_path=public, pg_temp']
         and (select p.prosecdef from pg_proc p where p.oid = to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)'))
         and (select pg_get_userbyid(p.proowner) from pg_proc p where p.oid = to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)')) = 'postgres' then
    raise exception '554 is already in on this database; nothing was changed.'; end if;
  if exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'event_web_vip_link_request')
     or to_regclass('public.event_vip_link_requests') is not null or to_regclass('public.event_vip_link_salt') is not null then
    raise exception '554: event_web_vip_link_request, event_vip_link_requests or event_vip_link_salt is already there, but 554 is not in as made. Re-read them before applying; nothing was changed.'; end if;
  if v_fp is distinct from c_fp_before then
    raise exception '554: the functions are not production''s after 553 (fingerprint %, expected %). Nothing was changed.', v_fp, c_fp_before; end if;
  for i in 1 .. cardinality(c_relied) loop
    if to_regprocedure('public.' || c_relied[i]) is null
       or md5(pg_get_functiondef(to_regprocedure('public.' || c_relied[i]))) <> c_relied_md5[i] then
      raise exception '554: public.% is missing or not the version this was tested against. Nothing was changed.', c_relied[i]; end if;
  end loop;
  for i in 1 .. array_length(c_need, 1) loop
    select string_agg(a.attname || ' ' || format_type(a.atttypid, a.atttypmod), '|' order by x.ord) into v_cols
      from unnest(string_to_array(c_need[i][2], '|')) with ordinality x(col, ord)
      join pg_attribute a on a.attrelid = to_regclass('public.' || c_need[i][1]) and a.attnum > 0 and not a.attisdropped
                         and a.attname || ' ' || format_type(a.atttypid, a.atttypmod) = x.col;
    if v_cols is distinct from c_need[i][2] then
      raise exception '554: public.% does not have the columns this reads (%). Nothing was changed.', c_need[i][1], c_need[i][2]; end if;
  end loop;
  if to_regclass('public.event_web_keys') is null
     or not exists (select 1 from pg_constraint c where c.conrelid = 'public.event_web_keys'::regclass and c.contype = 'p'
                     and pg_get_constraintdef(c.oid) = 'PRIMARY KEY (id)') then
    raise exception '554: public.event_web_keys has no primary key on id. Nothing was changed.'; end if;
  if md5(c_def) <> c_md5 then
    raise exception '554: the text of public.event_web_vip_link_request(text,uuid,jsonb) is not the tested one (md5 %). Nothing was changed.', md5(c_def); end if;

  -- 2. Install: the two tables (the salt made here, at random), then the function.
  create table public.event_vip_link_salt (
    id boolean primary key default true constraint event_vip_link_salt_one_row check (id),
    salt text not null constraint event_vip_link_salt_is_hex check (salt ~ '^[0-9a-f]{64}$'),
    created_at timestamp with time zone not null default now());
  alter table public.event_vip_link_salt enable row level security;
  revoke all on table public.event_vip_link_salt from public, anon, authenticated, service_role;
  comment on table public.event_vip_link_salt is
    '554: the secret salt of event_vip_link_requests.phone_key and email_key (sha256 of it and the phone or the email), made at random when 554 ran. Never in a file; no API role reads it (row level security on, no policy, no grant). event_web_vip_link_request reads it; without it, it refuses.';
  -- Three random UUIDs (gen_random_uuid: the server's strong random source), hashed.
  insert into public.event_vip_link_salt(salt)
  values (encode(sha256(convert_to(gen_random_uuid()::text || gen_random_uuid()::text || gen_random_uuid()::text, 'UTF8')), 'hex'));

  create table public.event_vip_link_requests (
    id uuid primary key default gen_random_uuid(),
    event_id uuid not null references public.events(id),
    key_id uuid not null references public.event_web_keys(id) on delete cascade,
    request_id uuid not null,
    is_test boolean not null,
    phone_key text not null constraint event_vip_link_requests_phone_key_is_a_hash check (phone_key ~ '^[0-9a-f]{64}$'),
    email_key text not null constraint event_vip_link_requests_email_key_is_a_hash check (email_key ~ '^[0-9a-f]{64}$'),
    outcome text not null constraint event_vip_link_requests_outcome_check check (outcome in
      ('queued', 'no_match', 'not_available', 'phone_limit', 'email_limit', 'day_limit', 'no_site')),
    person_ids uuid[] not null default '{}' constraint event_vip_link_requests_people_check
      check (cardinality(person_ids) <= 10 and array_position(person_ids, null) is null
             and (outcome = 'queued') = (cardinality(person_ids) >= 1)),
    created_at timestamp with time zone not null default now(),
    constraint event_vip_link_requests_key_request_key unique (key_id, request_id));
  create index event_vip_link_requests_phone_idx on public.event_vip_link_requests (event_id, phone_key, created_at desc);
  create index event_vip_link_requests_email_idx on public.event_vip_link_requests (event_id, email_key, created_at desc);
  create index event_vip_link_requests_key_time_idx on public.event_vip_link_requests (key_id, created_at desc);
  create index event_vip_link_requests_time_idx on public.event_vip_link_requests (created_at);
  alter table public.event_vip_link_requests enable row level security;
  revoke all on table public.event_vip_link_requests from public, anon, authenticated, service_role;
  comment on table public.event_vip_link_requests is
    '554: every try of an event website''s "Already registered? Get VIP" box that reached the database (event_web_vip_link_request): the event, the key, test or live, the phone and the email only as salted hashes, the outcome, and the people whose links were emailed (ids only). Never a phone, an email, a name or a token. Kept 30 days. No API role reads it.';

  execute c_def;
  revoke all on function public.event_web_vip_link_request(text,uuid,jsonb) from public, anon, authenticated, service_role;
  grant execute on function public.event_web_vip_link_request(text,uuid,jsonb) to service_role;
  comment on function public.event_web_vip_link_request(text,uuid,jsonb) is
    '554: an event website''s "Already registered? Get VIP" request (service role only, from the event-website function). Answers {ok, test, status: received}, and deliver (recipient = the stored email, tokens) only for an email to send; the edge function passes nothing of it on.';

  -- 3. Checks after installing.
  if not (to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)') is not null
         and md5(pg_get_functiondef(to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)'))) = c_md5
         and (select coalesce(string_agg(x::text, ',' order by x::text), '') from pg_proc p, unnest(p.proacl) x
               where p.oid = to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)')) is not distinct from c_acl
         and (select p.proconfig from pg_proc p where p.oid = to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)')) is not distinct from array['search_path=public, pg_temp']
         and (select p.prosecdef from pg_proc p where p.oid = to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)'))
         and (select pg_get_userbyid(p.proowner) from pg_proc p where p.oid = to_regprocedure('public.event_web_vip_link_request(text,uuid,jsonb)')) = 'postgres') then
    raise exception '554: public.event_web_vip_link_request(text,uuid,jsonb) was made other than tested (its text, grants, search path, rights or owner)'; end if;
  if (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'event_web_vip_link_request') <> 1 then
    raise exception '554: more functions of its name than made'; end if;
  if not ((select string_agg(column_name || ' ' || data_type || ' ' || is_nullable || ' ' || coalesce(column_default, '-'), ',' order by ordinal_position)
            from information_schema.columns where table_schema = 'public' and table_name = 'event_vip_link_salt') is not distinct from 'id boolean NO true,salt text NO -,created_at timestamp with time zone NO now()'
         and (select string_agg(conname || ' ' || pg_get_constraintdef(oid), ',' order by conname)
                from pg_constraint where conrelid = to_regclass('public.event_vip_link_salt')) is not distinct from 'event_vip_link_salt_is_hex CHECK ((salt ~ ''^[0-9a-f]{64}$''::text)),event_vip_link_salt_one_row CHECK (id),event_vip_link_salt_pkey PRIMARY KEY (id)'
         and (select string_agg(pg_get_indexdef(indexrelid), ',' order by pg_get_indexdef(indexrelid))
                from pg_index where indrelid = to_regclass('public.event_vip_link_salt')) is not distinct from 'CREATE UNIQUE INDEX event_vip_link_salt_pkey ON public.event_vip_link_salt USING btree (id)'
         and (select c.relacl::text from pg_class c where c.oid = to_regclass('public.event_vip_link_salt')) is not distinct from '{postgres=arwdDxtm/postgres}'
         and coalesce((select c.relrowsecurity from pg_class c where c.oid = to_regclass('public.event_vip_link_salt')), false)
         and not exists (select 1 from pg_policy p where p.polrelid = to_regclass('public.event_vip_link_salt'))
         and (select pg_get_userbyid(c.relowner) from pg_class c where c.oid = to_regclass('public.event_vip_link_salt')) is not distinct from 'postgres') then
    raise exception '554: public.event_vip_link_salt was made other than tested'; end if;
  if not ((select string_agg(column_name || ' ' || data_type || ' ' || is_nullable || ' ' || coalesce(column_default, '-'), ',' order by ordinal_position)
            from information_schema.columns where table_schema = 'public' and table_name = 'event_vip_link_requests') is not distinct from 'id uuid NO gen_random_uuid(),event_id uuid NO -,key_id uuid NO -,request_id uuid NO -,is_test boolean NO -,phone_key text NO -,email_key text NO -,outcome text NO -,person_ids ARRAY NO ''{}''::uuid[],created_at timestamp with time zone NO now()'
         and (select string_agg(conname || ' ' || pg_get_constraintdef(oid), ',' order by conname)
                from pg_constraint where conrelid = to_regclass('public.event_vip_link_requests')) is not distinct from 'event_vip_link_requests_email_key_is_a_hash CHECK ((email_key ~ ''^[0-9a-f]{64}$''::text)),event_vip_link_requests_event_id_fkey FOREIGN KEY (event_id) REFERENCES events(id),event_vip_link_requests_key_id_fkey FOREIGN KEY (key_id) REFERENCES event_web_keys(id) ON DELETE CASCADE,event_vip_link_requests_key_request_key UNIQUE (key_id, request_id),event_vip_link_requests_outcome_check CHECK ((outcome = ANY (ARRAY[''queued''::text, ''no_match''::text, ''not_available''::text, ''phone_limit''::text, ''email_limit''::text, ''day_limit''::text, ''no_site''::text]))),event_vip_link_requests_people_check CHECK (((cardinality(person_ids) <= 10) AND (array_position(person_ids, NULL::uuid) IS NULL) AND ((outcome = ''queued''::text) = (cardinality(person_ids) >= 1)))),event_vip_link_requests_phone_key_is_a_hash CHECK ((phone_key ~ ''^[0-9a-f]{64}$''::text)),event_vip_link_requests_pkey PRIMARY KEY (id)'
         and (select string_agg(pg_get_indexdef(indexrelid), ',' order by pg_get_indexdef(indexrelid))
                from pg_index where indrelid = to_regclass('public.event_vip_link_requests')) is not distinct from 'CREATE INDEX event_vip_link_requests_email_idx ON public.event_vip_link_requests USING btree (event_id, email_key, created_at DESC),CREATE INDEX event_vip_link_requests_key_time_idx ON public.event_vip_link_requests USING btree (key_id, created_at DESC),CREATE INDEX event_vip_link_requests_phone_idx ON public.event_vip_link_requests USING btree (event_id, phone_key, created_at DESC),CREATE INDEX event_vip_link_requests_time_idx ON public.event_vip_link_requests USING btree (created_at),CREATE UNIQUE INDEX event_vip_link_requests_key_request_key ON public.event_vip_link_requests USING btree (key_id, request_id),CREATE UNIQUE INDEX event_vip_link_requests_pkey ON public.event_vip_link_requests USING btree (id)'
         and (select c.relacl::text from pg_class c where c.oid = to_regclass('public.event_vip_link_requests')) is not distinct from '{postgres=arwdDxtm/postgres}'
         and coalesce((select c.relrowsecurity from pg_class c where c.oid = to_regclass('public.event_vip_link_requests')), false)
         and not exists (select 1 from pg_policy p where p.polrelid = to_regclass('public.event_vip_link_requests'))
         and (select pg_get_userbyid(c.relowner) from pg_class c where c.oid = to_regclass('public.event_vip_link_requests')) is not distinct from 'postgres') then
    raise exception '554: public.event_vip_link_requests was made other than tested'; end if;
  if exists (select 1 from unnest(array['event_vip_link_salt', 'event_vip_link_requests']) t, unnest(array['anon', 'authenticated', 'service_role']) g
              where not (not has_table_privilege(g, ('public.' || t)::regclass, 'select,insert,update,delete,truncate,references,trigger'))) then
    raise exception '554: an API role holds one of the two tables'; end if;
  if (select count(*) from public.event_vip_link_salt) <> 1
     or (select count(*) from public.event_vip_link_salt x where x.id and x.salt ~ '^[0-9a-f]{64}$') <> 1 then
    raise exception '554: public.event_vip_link_salt does not hold its one salt'; end if;
  for i in 1 .. cardinality(c_relied) loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || c_relied[i]))) <> c_relied_md5[i] then
      raise exception '554: public.% changed', c_relied[i]; end if;
  end loop;
  select md5(string_agg(md5(pg_get_functiondef(p.oid)), '' order by p.oid::regprocedure::text)) || '/' || count(*) into v_fp
    from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f';
  if v_fp is distinct from c_fp_after then
    raise exception '554: the function fingerprint after installing is % , not the tested %', v_fp, c_fp_after; end if;

  perform set_config('lock_timeout', v_lock, true);
  perform set_config('search_path', v_path, true);
  perform pg_notify('pgrst', 'reload schema');
end $mig$;
