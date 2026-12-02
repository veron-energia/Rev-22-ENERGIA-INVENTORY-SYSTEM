// Stand-in for src/lib/supabase, used only by the preview harness. The portal
// shell's email warning (3 Nov 2026) reads the email status and sends the
// verification email through it. ?verified=1: the email is verified (no
// warning); ?send=fail: the delivery service refuses the email;
// ?send=verified: the email was verified meanwhile, in another tab.
// The Rules page (490) reads affiliate_rules_info: invented products at
// production's rates of 3 Nov 2026; ?rules=fail makes the read fail.
const params = new URLSearchParams(window.location.search);
const send = params.get('send');
let verifiedAt: string | null = params.get('verified') === '1' ? '2026-11-01T02:00:00Z' : null;

const RULES = {
  rates: { tier1_own: 15, tier1_third: 4.5, tier2_own: 35, tier2_third: 35 },
  machines_from: '2026-11-03',
  products: {
    own: ['Preview Corset', 'Preview Pillow', 'Preview Bolster', 'Preview Socks', 'Preview Gloves', 'Preview Soap'],
    third_party: ['Preview Water System', 'Preview Air Purifier', 'Preview Probiotic', 'Preview Massage Chair'],
    no_commission: ['Preview Delivery Charge', 'Preview House Call'],
  },
  machines: [{ name: 'Preview Water System (special)', earns: 'third_party' }, { name: 'Preview Own Machine', earns: 'own' }],
};

// The Account page (491): ?route=free|code|staff|verify_first is what the
// login may do; the details flow answers as the server does (any 6 digits
// are right, 000000 is wrong). ?diff=1: the record holds another address than
// the login's (the case of 6 Nov 2026). 493: "I can't open ..." sends the code to
// the new email, and the change waits for staff.
const DETAILS = {
  route: params.get('route') ?? 'code', verified: params.get('route') !== 'free' && params.get('route') !== 'verify_first',
  first_name: 'Ada', last_name: 'Preview', phone: '+61255500101', email: params.get('diff') === '1' ? 'ada.record@example.com' : 'ada.preview@example.com', login_email: 'ada.preview@example.com',
  request: null as null | Record<string, unknown>,
};
// My Network (492): every Tier 1 number as the database now sends it (one referral asked to hide hers: a dash);
// Tier 2 never has one. The promotion card: ?promo=running shows October's while it runs; by default it is final,
// and My Network shows no card.
const row = (name: string, phone: string | null, days: number, extra: Record<string, unknown> = {}) => ({
  customer_name: name, tier: 'tier1', referral_date: null, joined_at: new Date(Date.now() - days * 86400000).toISOString(),
  purchases: 1, total_spent: 468, your_commission: 70.2, booking_at: null, booking_state: 'visited', phone, ...extra });
const NETWORK = {
  tier1: [row('Bea Preview', '+61255500102', 2), row('Cal Preview', '+61255500103', 9, { purchases: 0, total_spent: 0, your_commission: 0, booking_state: 'none' }),
          row('Dee Preview', null, 20), row('Eve Preview', '+61255500105', 41)],
  tier2: [{ ...row('Fay Preview', null, 5), tier: 'tier2', parent_name: 'Bea Preview', phone: undefined, your_commission: 24.57 }],
};
const PROGRESS = {
  campaign: { code: '2026-10', title: 'October referral promotion', starts_on: '2026-10-01', ends_on: '2026-10-31', tiers: [10, 20, 50, 80],
              status: params.get('promo') === 'running' ? 'provisional' : 'final' },
  counted: 0, not_yet_visited: 0, referred_in_window: 0, tier_reached: null, next_tier: 10, to_next: 10, reward_tier: null, reward_given_at: null,
};

// The leaderboard (550), invented names only. ?lb=ranked (default) | below | hidden | unverified | empty | outside (viewer is 23rd) | tie (viewer tied 4th) | earlymonth (monthly boards empty, viewer below minimum) | fail.
// Commission boards carry a figure for the viewer's own row only; friends boards for everyone.
const LB = params.get('lb') ?? 'ranked';
const lbMonths = ['2026-12', '2026-11', '2026-10', '2026-09', '2026-08', '2026-07', '2026-06', '2026-05', '2026-04', '2026-03', '2026-02', '2026-01'];
const lbNames = ['Testing Amber T.', 'Testing Bo K.', 'Testing Cleo M.', 'Testing Dev R.', 'Testing Eli S.', 'Testing Fay L.', 'Testing Gus P.', 'Testing Hana W.', 'Testing Ivo N.', 'Testing Jun Q.'];
function lbBoard(money: boolean, monthly = true): Record<string, unknown> {
  if (LB === 'earlymonth' && monthly) return { ranked: 0, top: [], me: { rank: null, value: money ? 120 : 1, status: 'below_minimum', needed: money ? 180 : 2 } };
  if (LB === 'empty') return { ranked: 0, top: [], me: { rank: null, value: 0, status: 'none', needed: null } };
  const meAt = LB === 'ranked' ? 3 : LB === 'tie' ? 4 : -1;
  const top = lbNames.map((name, i) => {
    const isMe = i + 1 === meAt;
    const tied = LB === 'tie' && i >= 3 && i <= 4;
    return { rank: tied ? 4 : i + 1, name: isMe ? 'Ada P.' : name, value: money ? (isMe ? 612.5 : null) : 14 - i, me: isMe };
  });
  const me = LB === 'ranked' || LB === 'tie' ? { rank: LB === 'tie' ? 4 : 3, value: money ? 612.5 : 12, status: 'ranked', needed: null }
    : LB === 'outside' ? { rank: 23, value: money ? 305.2 : 3, status: 'ranked', needed: null }
    : LB === 'below' || LB === 'earlymonth' ? { rank: null, value: money ? 120 : 1, status: 'below_minimum', needed: money ? 180 : 2 }
    : LB === 'hidden' ? { rank: null, value: money ? 400 : 5, status: 'hidden', needed: null }
    : { rank: null, value: 0, status: 'none', needed: null };
  return { ranked: LB === 'outside' ? 30 : 10, top, me };
}
function leaderboardAnswer(args: Record<string, unknown> | undefined) {
  const month = (args?.p_month as string | null) ?? lbMonths[0];
  if (!lbMonths.includes(month)) return { data: null, error: { message: 'Unknown month', code: '22023' } };
  const canView = LB !== 'unverified';
  return answer({
    month, months: lbMonths, minimum: { commission: 300, friends: 3 },
    viewer: { can_view: canView, verified: canView, short_name: canView ? 'Ada P.' : null },
    boards: canView ? { commission_month: lbBoard(true), commission_lifetime: lbBoard(true, false), friends_month: lbBoard(false), friends_lifetime: lbBoard(false, false) } : {},
  });
}
let pending: { changes: Record<string, string>; step: 'current' | 'new'; lost?: boolean } | null = null;
const answer = (data: unknown) => ({ data, error: null });
function detailsStep(body: Record<string, unknown>) {
  if (body.action === 'start') {
    const changes = (body.changes ?? {}) as Record<string, string>;
    if (body.lost_inbox === true) {
      pending = { changes, step: 'new', lost: true };
      return answer({ request_id: '00000000-0000-4000-8000-0000000000bb', next: 'code', purpose: 'new', code_to: changes.email });
    }
    if (DETAILS.route === 'free') { Object.assign(DETAILS, changes); return answer({ status: 'applied', changes }); }
    pending = { changes, step: 'current' };
    return answer({ request_id: '00000000-0000-4000-8000-0000000000bb', next: 'code', purpose: 'current', code_to: DETAILS.login_email });
  }
  if (body.action === 'verify') {
    if (body.code === '000000') return { data: null, error: { context: new Response(JSON.stringify({ error: 'wrong_code', tries_left: 4 }), { status: 400 }) } };
    if (pending?.step === 'current' && pending.changes.email) { pending.step = 'new'; return answer({ request_id: '00000000-0000-4000-8000-0000000000bb', next: 'code', purpose: 'new', code_to: pending.changes.email }); }
    if (DETAILS.route === 'staff' || pending?.lost) { DETAILS.request = { id: '00000000-0000-4000-8000-0000000000bb', route: 'staff', status: 'pending_staff', new_email: pending?.changes.email ?? null }; return answer({ next: 'pending_staff' }); }
    if (pending?.changes.email) DETAILS.login_email = pending.changes.email;
    Object.assign(DETAILS, pending?.changes ?? {}); pending = null; return answer({ status: 'applied' });
  }
  if (body.action === 'resend') return answer({ request_id: '00000000-0000-4000-8000-0000000000bb', next: 'code', purpose: pending?.step ?? 'current', code_to: DETAILS.login_email });
  pending = null; DETAILS.request = null; return answer({ status: 'cancelled' });
}

export const supabase = {
  auth: {
    refreshSession: async () => ({ data: {} }),
    // Sign in (?page=login) answers as for a wrong password; ?signin=unconfirmed: a sign-up not switched on yet.
    signInWithPassword: async () => {
      await new Promise(r => setTimeout(r, 800));
      return params.get('signin') === 'unconfirmed'
        ? { data: {}, error: { code: 'email_not_confirmed', message: 'Email not confirmed' } }
        : { data: {}, error: { message: 'Invalid login credentials' } };
    },
  },
  rpc: async (fn: string, args?: Record<string, unknown>) => {
    if (fn === 'affiliate_portal_leaderboard') return LB === 'fail' ? { data: null, error: { message: 'Failed to fetch' } } : leaderboardAnswer(args);
    // ?portal=unproven: a login whose link to its record is not confirmed yet (508);
    // ?portal=suspended: a suspended affiliate, the portal closed (509).
    if (fn === 'affiliate_portal_me') return answer(params.get('portal') === 'suspended' ? { status: 'suspended', portal_closed: true }
      : params.get('portal') === 'unproven' ? { name: 'Ada Preview', email: DETAILS.login_email, referral_code: 'PREVIEW1', status: 'active', joined_at: null, link_proven: false }
      : { name: 'Ada Preview', email: DETAILS.login_email, referral_code: 'PREVIEW1', status: 'active', joined_at: '2026-10-01T02:00:00Z' });
    if (fn === 'affiliate_portal_details') return answer({ ...DETAILS });
    if (fn === 'affiliate_portal_network') return answer(NETWORK);
    if (fn === 'affiliate_detail_change_requests') return answer([
      { id: '00000000-0000-4000-8000-0000000000c1', created_at: '2026-11-06T02:00:00Z', customer_id: 'c1', customer_name: 'Ada Preview', current_inbox_lost: true, new_email_proven: true,
        old: { first_name: 'Ada', last_name: 'Preview', phone: '+61255500101', email: 'ada.record@example.com', login_email: 'ada.preview@example.com' },
        new: { email: 'ada.new@example.com' }, signed_up_with: { name: 'Ada Preview', phone: '+61255500101', email: 'ada.preview@example.com' } },
      { id: '00000000-0000-4000-8000-0000000000c2', created_at: '2026-11-05T02:00:00Z', customer_id: 'c2', customer_name: 'Bea Preview', current_inbox_lost: false, new_email_proven: false,
        old: { first_name: 'Bea', last_name: 'Preview', phone: '+61255500102', email: 'bea@example.com', login_email: 'bea@example.com' },
        new: { phone: '+61255500122' }, signed_up_with: null },
    ]);
    if (fn === 'affiliate_portal_campaign_progress') return answer(PROGRESS);
    if (fn !== 'affiliate_rules_info') return { data: null, error: { message: `preview stub: ${fn} is not stubbed` } };
    if (params.get('rules') === 'fail') return { data: null, error: { message: 'Failed to fetch' } };
    return { data: RULES, error: null };
  },
  from: (table: string) => {
    const q = {
      select: () => q,
      eq: () => q,
      maybeSingle: async () => (table === 'affiliate_accounts'
        ? { data: { email_verified_at: verifiedAt }, error: null }
        : { data: null, error: { message: `preview stub: ${table} is not stubbed` } }),
    };
    return q;
  },
  functions: {
    // A moment's wait, so "Sending…" can be seen.
    invoke: async (fn: string, opts?: { body?: Record<string, unknown> }) => {
      await new Promise(r => setTimeout(r, 800));
      if (fn === 'affiliate-details') return detailsStep(opts?.body ?? {});
      if (fn !== 'auth-resend-verification') return { data: null, error: { message: `preview stub: ${fn} is not stubbed` } };
      if (send === 'verified') verifiedAt = '2026-11-03T02:00:00Z';
      return { data: { ok: true, status: send === 'fail' ? 'not_sent' : 'submitted', request_id: 'preview' }, error: null };
    },
  },
};
