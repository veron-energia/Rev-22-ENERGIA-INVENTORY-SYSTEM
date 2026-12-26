// The start of the app (571): what is asked for, how often, and in what order,
// with the real AuthProvider and guards under a fake backend.
//
//   A  The account (the profile, and the stores a login works at) is asked for
//      ONCE as the app opens, both parts at the same time. Before, it was read
//      twice, the stores after the profile: four requests that waited for each
//      other. An affiliate in the portal: the profile and the affiliate's own
//      row together, not one after the other, and never by way of "Finishing
//      setup" (three reads of the same login overtook each other there: twelve
//      requests and 350 KB more, on a phone).
//   B  What must not change: later signals (the tab comes back) still read it
//      again; a page is drawn only once everything about the account is in; a
//      changed role arrives; an answer that says the same draws nothing.
//   C  Answers in the wrong order, a sign-out in the middle, a part that fails.
//   D  The file of the page the address opens is fetched while the account is
//      read; the addresses are the same as the routes'.
// Every name and address is made up.
//
//   node --test scripts/ui/tests/start-of-the-app-571.test.mjs
import { test, after, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { setupDom, bundle, fakeSupabase, driver } from '../page-harness.mjs';

const dom = setupDom();
dom.window.matchMedia = () => ({ matches: false, addEventListener() {}, removeEventListener() {} });
// App.tsx's own pages are replaced by a note of which file was asked for.
globalThis.__asked = [];
const pagesAsNotes = { name: 'pages', setup(b) {
  b.onResolve({ filter: /^\.\/pages\// }, a => ({ path: a.path.replace('./pages/', ''), namespace: 'page' }));
  b.onLoad({ filter: /.*/, namespace: 'page' }, a => ({ loader: 'js', contents: `
    globalThis.__asked.push(${JSON.stringify(a.path)});
    export default () => null;` }));
} };
const mod = await bundle(`
  import React from 'react';
  import { useAuth } from './src/context/AuthContext';
  export { AuthProvider, useAuth } from './src/context/AuthContext';
  export { Protected, AffiliateProtected } from './src/components/RouteGuards';
  export { preloadPage } from './src/App';
  export { holdsSignIn } from './src/lib/startUp';
  export { lazyPage } from './src/lib/staleChunks';
  export { default as AffiliateLoginPage } from './src/pages/AffiliateLoginPage';
  export { MemoryRouter, Routes, Route, Navigate } from 'react-router-dom';
  export { createRoot } from 'react-dom/client';
  export { act } from 'react';
  export { React };
`, { plugins: [pagesAsNotes] });
const { React, act, AuthProvider, useAuth, Protected, AffiliateProtected, AffiliateLoginPage, MemoryRouter, Routes, Route, Navigate } = mod;
const d = driver(mod, dom);
const h = React.createElement;
after(async () => { await d.unmount(); dom.window.close(); });

const person = (id, email) => ({ access_token: `token-${id}`, user: { id, email } });
const SARA = person('u-sara', 'sara@sig.invalid'), ALI = person('u-ali', 'ali@sig.invalid');
const profileOf = (id, name, role = 'staff', over = {}) => ({ id, full_name: name, role, is_active: true, ...over });
const worksAt = (user_id, ...stores) => stores.map(store_id => ({ id: `${user_id}-${store_id}`, user_id, store_id }));
const slow = () => { let open; const promise = new Promise(r => { open = r; }); return { promise, open }; };

/** A backend with Sara (staff at two stores) and Ali (an owner). */
const backend = (over = {}) => fakeSupabase({
  tables: {
    profiles: [profileOf('u-sara', 'Sara Test'), profileOf('u-ali', 'Ali Test', 'owner')],
    user_store_assignments: [...worksAt('u-sara', 's-1', 's-2'), ...worksAt('u-ali', 's-9')],
    affiliate_accounts: [], ...over.tables,
  }, fail: over.fail ?? {}, gate: over.gate ?? {},
});
const asked = sb => sb.calls.filter(c => c.table && c.op === 'select').map(c => c.table);
const count = (sb, table) => asked(sb).filter(t => t === table).length;

let draws = [];   // what a page saw at each draw
function Page() {
  const { profile, assignments, actorType, affiliateAccount } = useAuth();
  draws.push(`${actorType}:${profile?.full_name ?? affiliateAccount?.id ?? '-'}:${profile?.role ?? '-'}:${assignments.map(a => a.store_id).join('+')}`);
  return h('div', { id: 'page' }, draws.at(-1));
}
let auth;
function Hold() { auth = useAuth(); return null; }
// "Finishing setup": the real page runs complete_affiliate_onboarding.
let verifyVisits = 0;
function Verify() { verifyVisits++; return h('div', { id: 'verify' }, 'finishing setup'); }
/** As App.tsx routes /login: a signed-in login goes on to the dashboard. */
function Login() { return useAuth().session ? h(Navigate, { to: '/', replace: true }) : h('div', { id: 'login' }, 'sign in'); }
const app = (sb, { start = '/', guard = Protected } = {}) => {
  globalThis.__supabase = sb;
  return h(AuthProvider, null, h(Hold), h(MemoryRouter, { initialEntries: [start] }, h(Routes, null,
    h(Route, { path: '/login', element: h(Login) }),
    h(Route, { path: '/affiliate/login', element: h(AffiliateLoginPage) }),
    h(Route, { path: '/affiliate/verify', element: h(Verify) }),
    h(Route, { path: '/affiliate/dashboard', element: h(AffiliateProtected, null, h(Page)) }),
    h(Route, { path: '/', element: h(guard, null, h(Page)) }))));
};
const page = () => document.getElementById('page')?.textContent ?? null;
const emit = (sb, event, session) => act(async () => { sb.emit(event, session); });
const at = path => dom.reconfigure({ url: `https://energia.invalid${path}` });
beforeEach(() => { draws = []; verifyVisits = 0; at('/'); });
const MEI = person('u-mei', 'mei@sig.invalid');
const meiRow = (over = {}) => ({ id: 'acc-1', auth_user_id: 'u-mei', customer_id: 'c-1', affiliate_id: 'af-1', status: 'claimed', ...over });
/** The answers to this table's reads, one after the other, wait for these. */
const answersWait = (sb, table, waits) => {
  const from = sb.from;
  sb.from = t => {
    const query = from(t);
    if (t !== table) return query;
    const mine = waits.shift(), exec = query.exec.bind(query);
    query.exec = async () => { const answer = await exec(); await mine; return answer; };
    return query;
  };
};

// ── A: once, and side by side ─────────────────────────────────────────────
test('A: the account is read once as the app opens, the stores asked for before the profile has answered', async () => {
  const gate = { profiles: slow(), user_store_assignments: slow() };
  const sb = backend({ gate: { profiles: gate.profiles.promise, user_store_assignments: gate.user_store_assignments.promise } });
  sb.auth.session = SARA;
  await d.mount(app(sb));
  await emit(sb, 'INITIAL_SESSION', SARA);   // supabase-js says it again right after getSession
  await d.tick();
  assert.deepEqual(asked(sb), ['profiles', 'user_store_assignments'], 'one round, two requests');
  assert.equal(page(), null, 'nothing is drawn yet');
  assert.ok(d.text().includes('Loading…'));
  gate.profiles.open(); await d.tick();
  assert.equal(page(), null, 'the page waits for the stores too, as before');
  gate.user_store_assignments.open(); await d.tick();
  assert.equal(page(), 'staff:Sara Test:staff:s-1+s-2');
  assert.deepEqual(asked(sb), ['profiles', 'user_store_assignments'], 'and nothing is read again');
  assert.equal(draws.length, 1, 'the page is drawn once');
});

test('A: a stored token that had run out: four signals about the same login, one read', async () => {
  const gate = slow();
  const sb = backend({ gate: { profiles: gate.promise } });
  // supabase-js: the refresh is announced first, getSession and INITIAL_SESSION follow it.
  let ready; const refreshed = new Promise(r => { ready = r; });
  sb.auth.getSession = async () => { await refreshed; return { data: { session: SARA } }; };
  await d.mount(app(sb));
  assert.deepEqual(asked(sb), []);
  await emit(sb, 'TOKEN_REFRESHED', SARA);
  await emit(sb, 'SIGNED_IN', SARA);
  ready();
  await emit(sb, 'INITIAL_SESSION', SARA);
  await d.tick();
  assert.deepEqual(asked(sb), ['profiles', 'user_store_assignments']);
  gate.open(); await d.tick();
  assert.equal(page(), 'staff:Sara Test:staff:s-1+s-2');
  assert.equal(count(sb, 'profiles'), 1);
});

test('A: INITIAL_SESSION after the account is in says nothing new', async () => {
  const sb = backend();
  sb.auth.session = SARA;
  await d.mount(app(sb));
  assert.equal(page(), 'staff:Sara Test:staff:s-1+s-2');
  await emit(sb, 'INITIAL_SESSION', SARA); await d.tick();
  assert.equal(count(sb, 'profiles'), 1);
  assert.equal(count(sb, 'user_store_assignments'), 1);
});

test('A: signing in reads the account once, both parts together', async () => {
  const gate = slow();
  const sb = backend({ gate: { profiles: gate.promise } });
  await d.mount(app(sb));
  assert.ok(document.getElementById('login'));
  await emit(sb, 'SIGNED_IN', SARA); await d.tick();
  assert.deepEqual(asked(sb), ['profiles', 'user_store_assignments']);
  gate.open(); await d.tick();
  assert.equal(count(sb, 'profiles'), 1);
});

test('A: an affiliate in the portal: the profile and the affiliate\'s own row together, no store read', async () => {
  at('/affiliate/dashboard');
  const gate = slow();
  const sb = backend({
    tables: { affiliate_accounts: [meiRow()] },
    gate: { profiles: gate.promise },
  });
  sb.auth.session = MEI;
  await d.mount(app(sb, { start: '/affiliate/dashboard' }));
  assert.deepEqual(asked(sb), ['profiles', 'affiliate_accounts'], 'one round, two requests (before: one after the other)');
  gate.open(); await d.tick();
  assert.equal(page(), 'affiliate:acc-1:-:');
  assert.equal(count(sb, 'user_store_assignments'), 0);
});

test('A: a wrong guess costs one small read, never a wrong page: staff at a portal address, an affiliate at a staff address', async () => {
  at('/affiliate/dashboard');
  const staff = backend(); staff.auth.session = SARA;
  await d.mount(app(staff, { start: '/' }));
  assert.equal(page(), 'staff:Sara Test:staff:s-1+s-2');
  assert.deepEqual(asked(staff), ['profiles', 'affiliate_accounts', 'user_store_assignments']);

  at('/');
  const aff = backend({ tables: { affiliate_accounts: [meiRow()] } });
  aff.auth.session = MEI;
  await d.mount(app(aff, { start: '/' }));
  assert.equal(page(), 'affiliate:acc-1:-:', 'sent on to the portal');
  assert.deepEqual(asked(aff), ['profiles', 'user_store_assignments', 'affiliate_accounts']);
});

test('A: an affiliate whose login is announced three times, the last answer slowest: straight to the page, never "Finishing setup"', async () => {
  at('/affiliate/dashboard');
  const profiles = slow(), last = slow();
  const sb = backend({ tables: { affiliate_accounts: [meiRow()] }, gate: { profiles: profiles.promise } });
  sb.auth.session = MEI;
  // Before: three reads. The second's answer was dropped as older than the third's, but took the loader with it.
  answersWait(sb, 'affiliate_accounts', [undefined, undefined, last.promise]);
  await d.mount(app(sb, { start: '/affiliate/dashboard' }));
  await emit(sb, 'SIGNED_IN', MEI);
  await emit(sb, 'INITIAL_SESSION', MEI);
  profiles.open(); await d.tick();
  assert.equal(verifyVisits, 0, 'an affiliate with an account is not sent to finish a sign-up');
  last.open(); await d.tick();
  assert.equal(page(), 'affiliate:acc-1:-:');
  assert.equal(verifyVisits, 0);
});

/** Sign in on the affiliate login page, as supabase-js does it: the listeners hear it first. */
const signInAtPortal = async (sb, session) => {
  at('/affiliate/login');
  sb.auth.signInWithPassword = async () => { sb.emit('SIGNED_IN', session); return { data: { user: session.user, session }, error: null }; };
  await d.mount(app(sb, { start: '/affiliate/login' }));
  await d.setValue(document.querySelector('input[type="email"]'), session.user.email);
  await d.setValue(document.querySelector('input[type="password"]'), 'made-up-1');
  await d.click(d.button('Sign In'));
};

test('A: signing in on the affiliate login page: one read of each table, and everyone goes where they went', async () => {
  const mei = backend({ tables: { affiliate_accounts: [meiRow()] } });
  await signInAtPortal(mei, MEI);
  assert.equal(page(), 'affiliate:acc-1:-:');
  assert.deepEqual(asked(mei).sort(), ['affiliate_accounts', 'profiles'], 'before: the page read affiliate_accounts once more');
  assert.equal(verifyVisits, 0);

  const sara = backend();
  await signInAtPortal(sara, SARA);
  assert.equal(page(), 'staff:Sara Test:staff:s-1+s-2', 'staff go on to the staff app');
  assert.equal(count(sara, 'profiles'), 1);

  const nobody = backend();
  await signInAtPortal(nobody, person('u-new', 'new@sig.invalid'));
  assert.ok(document.getElementById('verify'), 'no account yet: the sign-up is finished (437)');
});

test('A: the affiliate\'s row cannot be read after signing in: the connection is named, never "Finishing setup"', async () => {
  const sb = backend({ tables: { affiliate_accounts: [meiRow()] }, fail: { affiliate_accounts: 'Failed to fetch' } });
  await signInAtPortal(sb, MEI);
  assert.equal(verifyVisits, 0, 'a read that failed is not "no account" (before, the login page took it for one)');
  assert.ok(d.text().includes('Could not load your account'), d.text());
  sb.fail.affiliate_accounts = undefined;
  await d.click(d.button('Try again'));
  assert.equal(page(), 'affiliate:acc-1:-:');
});

// ── B: what must not change ───────────────────────────────────────────────
test('B: the portal\'s refusals: the profile read fails though the affiliate\'s row is there; a switched-off member of staff; a disabled affiliate', async () => {
  at('/affiliate/dashboard');
  const blip = backend({ tables: { affiliate_accounts: [meiRow()] }, fail: { profiles: 'Failed to fetch' } });
  blip.auth.session = MEI;
  await d.mount(app(blip, { start: '/affiliate/dashboard' }));
  assert.equal(page(), null, 'staff or affiliate is not known: nothing is opened on half an answer');
  assert.ok(d.text().includes('Could not load your account') && d.text().includes('The server could not be reached to load your account.'), d.text());
  assert.equal(verifyVisits, 0);

  const off = backend(); off.tables.profiles[0].is_active = false;
  off.auth.session = SARA;
  await d.mount(app(off, { start: '/affiliate/dashboard' }));
  assert.equal(page(), null);
  assert.ok(d.text().includes('Your account has been deactivated. Contact an Owner or Manager.'), d.text());

  const disabled = backend({ tables: { affiliate_accounts: [meiRow({ status: 'disabled' })] } });
  disabled.auth.session = MEI;
  await d.mount(app(disabled, { start: '/affiliate/dashboard' }));
  assert.equal(auth.affiliateAccount.status, 'disabled', 'handed on as it is: the portal\'s own answer (509) closes the pages');
});

test('B: a profile wins over an affiliate row, whichever arrives first', async () => {
  at('/affiliate/dashboard');
  const late = slow();
  const sb = backend({ tables: { affiliate_accounts: [meiRow({ auth_user_id: 'u-sara' })] }, gate: { profiles: late.promise } });
  sb.auth.session = SARA;
  await d.mount(app(sb, { start: '/affiliate/dashboard' }));
  assert.equal(page(), null);
  late.open(); await d.tick();
  assert.equal(page(), 'staff:Sara Test:staff:s-1+s-2');
  assert.equal(auth.affiliateAccount, null);
});

test('B: the tab comes back: the account is read again, and an answer that says the same draws nothing', async () => {
  const sb = backend();
  sb.auth.session = SARA;
  await d.mount(app(sb));
  const drawn = draws.length;
  await emit(sb, 'SIGNED_IN', SARA); await d.tick();
  assert.equal(count(sb, 'profiles'), 2, 'read again in the background');
  assert.equal(count(sb, 'user_store_assignments'), 2);
  assert.equal(draws.length, drawn, 'nothing changed: the page is not drawn again (before: three times)');
});

test('B: a role or a store changed meanwhile arrives with that read', async () => {
  const sb = backend();
  sb.auth.session = SARA;
  await d.mount(app(sb));
  sb.tables.profiles[0].role = 'manager';
  sb.tables.user_store_assignments.push(...worksAt('u-sara', 's-3'));
  await emit(sb, 'SIGNED_IN', SARA); await d.tick();
  assert.equal(page(), 'staff:Sara Test:manager:s-1+s-2+s-3');
});

test('B: a login switched off since: the page goes, with the words it had', async () => {
  const sb = backend();
  sb.auth.session = SARA;
  await d.mount(app(sb));
  sb.tables.profiles[0].is_active = false;
  await emit(sb, 'SIGNED_IN', SARA); await d.tick();
  assert.equal(page(), null);
  assert.ok(d.text().includes('Your account has been deactivated. Contact an Owner or Manager.'), d.text());
});

test('B: the token itself changing (the hourly refresh) still reaches the pages', async () => {
  const sb = backend();
  sb.auth.session = SARA;
  await d.mount(app(sb));
  const newer = { ...SARA, access_token: 'token-newer' };
  await emit(sb, 'TOKEN_REFRESHED', newer); await d.tick();
  assert.equal(auth.session.access_token, 'token-newer');
  assert.equal(count(sb, 'profiles'), 1, 'and reads nothing');
});

test('B: an email verified meanwhile (USER_UPDATED, the same token) reaches the pages', async () => {
  const sb = backend();
  sb.auth.session = SARA;
  await d.mount(app(sb));
  const updated = { ...SARA, user: { ...SARA.user, email: 'sara.new@sig.invalid' } };
  await emit(sb, 'USER_UPDATED', updated); await d.tick();
  assert.equal(auth.session.user.email, 'sara.new@sig.invalid');
  assert.equal(auth.profile.email, 'sara.new@sig.invalid');
});

// ── C: order, a sign-out in the middle, a part that fails ─────────────────
test('C: a sign-out while the account is on its way: the answer that lands later changes nothing', async () => {
  const gate = slow();
  const sb = backend({ gate: { profiles: gate.promise } });
  sb.auth.session = SARA;
  await d.mount(app(sb));
  await emit(sb, 'SIGNED_OUT', null);
  gate.open(); await d.tick();
  assert.ok(document.getElementById('login'), d.text());
  assert.equal(auth.profile, null, 'nobody\'s profile is held after signing out (before: Sara\'s was)');
  assert.equal(auth.actorType, null);
  assert.deepEqual(auth.assignments, []);
});

test('C: signed out and in again as someone else before the first answer: only the second person is ever shown', async () => {
  const first = slow();
  const sb = backend({ gate: { profiles: first.promise } });
  await d.mount(app(sb));
  await emit(sb, 'SIGNED_IN', SARA);
  await emit(sb, 'SIGNED_OUT', null);
  const second = slow(); sb.gate.profiles = second.promise;
  await emit(sb, 'SIGNED_IN', ALI); await d.tick();
  first.open(); await d.tick();   // Sara's answer lands while Ali's is on its way
  assert.equal(page(), null);
  assert.ok(!d.text().includes('Account setup needed'), 'the loader stays (before: the setup card flashed)');
  assert.ok(d.text().includes('Loading…'));
  second.open(); await d.tick();
  assert.equal(page(), 'staff:Ali Test:owner:s-9');
  assert.ok(draws.every(x => x.includes('Ali')), draws.join(' | '));
});

test('C: the same person signs out and in again before the first answer: read again, not taken from before', async () => {
  const first = slow();
  const sb = backend({ gate: { profiles: first.promise } });
  sb.auth.session = SARA;
  await d.mount(app(sb));
  await emit(sb, 'SIGNED_OUT', null);
  sb.gate.profiles = undefined;
  sb.tables.profiles[0].role = 'manager';
  await emit(sb, 'SIGNED_IN', SARA); await d.tick();
  first.open(); await d.tick();
  assert.equal(page(), 'staff:Sara Test:manager:s-1+s-2');
});

test('C: 437 kept: a sign-up\'s own re-read is never answered by the read already on its way, and the older answer never wins', async () => {
  at('/affiliate/verify');
  const first = slow();
  const sb = backend({ gate: { profiles: first.promise } });
  const NEW = person('u-new', 'new@sig.invalid');
  sb.auth.session = NEW;
  await d.mount(app(sb, { start: '/affiliate/dashboard' }));   // the read that finds no account is on its way
  sb.gate.profiles = undefined;
  sb.tables.affiliate_accounts.push({ id: 'acc-new', auth_user_id: 'u-new', customer_id: 'c-2', affiliate_id: null, status: 'claimed' });
  await act(async () => { await auth.refreshProfile(); });
  assert.equal(count(sb, 'profiles'), 2, 'a read of its own');
  assert.equal(auth.affiliateAccount?.id, 'acc-new');
  first.open(); await d.tick();
  assert.equal(auth.affiliateAccount?.id, 'acc-new', 'the older answer (no account yet) is dropped');
  assert.equal(page(), 'affiliate:acc-new:-:');
});

test('C: the stores cannot be read: the page opens with none, as before; later it keeps the ones it had', async () => {
  const sb = backend({ fail: { user_store_assignments: 'Failed to fetch' } });
  sb.auth.session = SARA;
  await d.mount(app(sb));
  assert.equal(page(), 'staff:Sara Test:staff:', 'the profile alone opens the page');
  sb.fail.user_store_assignments = undefined;
  await emit(sb, 'SIGNED_IN', SARA); await d.tick();
  assert.equal(page(), 'staff:Sara Test:staff:s-1+s-2');
  sb.fail.user_store_assignments = 'Failed to fetch';
  await emit(sb, 'SIGNED_IN', SARA); await d.tick();
  assert.equal(page(), 'staff:Sara Test:staff:s-1+s-2', 'a later failure keeps them');
});

/** The first read of this table is refused, the ones after it are answered: what a data service does whose clock lags after a pause. */
const refusedOnce = (sb, table) => {
  const from = sb.from;
  let first = true;
  sb.from = t => {
    const query = from(t);
    if (t !== table || !first) return query;
    first = false;
    query.exec = async () => { sb.calls.push({ table: t, op: 'select' }); return { data: null, error: { code: 'PGRST303', message: 'JWT issued at future' } }; };
    return query;
  };
};

test('C: one refused request as the app opens is asked once more: the page is never drawn without the stores, nor the connection named', async () => {
  for (const table of ['user_store_assignments', 'profiles']) {
    draws = [];
    const sb = backend();
    refusedOnce(sb, table);
    sb.auth.session = SARA;
    await d.mount(app(sb));
    await emit(sb, 'INITIAL_SESSION', SARA); await d.tick();
    assert.equal(page(), 'staff:Sara Test:staff:s-1+s-2', `${table}: ${d.text()}`);
    assert.equal(draws.length, 1, `${table}: drawn once, complete (before: the stores were missing until the tab came back)`);
    assert.deepEqual(asked(sb).sort(), ['profiles', 'user_store_assignments', table].sort(), 'only the refused part is asked again');
  }
  at('/affiliate/dashboard');
  const mei = backend({ tables: { affiliate_accounts: [meiRow()] } });
  refusedOnce(mei, 'affiliate_accounts');
  mei.auth.session = MEI;
  await d.mount(app(mei, { start: '/affiliate/dashboard' })); await d.tick();
  assert.equal(page(), 'affiliate:acc-1:-:', d.text());
  assert.equal(verifyVisits, 0);
});

test('C: refused twice, it has failed: the words it had, and no third try by itself', async () => {
  const sb = backend({ fail: { profiles: 'Failed to fetch' } });
  sb.auth.session = SARA;
  await d.mount(app(sb)); await d.tick();
  assert.ok(d.text().includes('The server could not be reached to load your account.'), d.text());
  assert.equal(count(sb, 'profiles'), 2);
  assert.equal(count(sb, 'user_store_assignments'), 1);
});

test('C: the profile cannot be read: the connection is named and Try again reads both parts', async () => {
  const sb = backend({ fail: { profiles: 'Failed to fetch' } });
  sb.auth.session = SARA;
  await d.mount(app(sb));
  assert.ok(d.text().includes('The server could not be reached to load your account.'), d.text());
  sb.fail.profiles = undefined;
  await d.click(d.button('Try again'));
  assert.equal(page(), 'staff:Sara Test:staff:s-1+s-2');
});

test('C: the first read fails before INITIAL_SESSION arrives: that signal reads again, as before', async () => {
  const sb = backend({ fail: { profiles: 'Failed to fetch' } });
  sb.auth.session = SARA;
  await d.mount(app(sb));
  assert.equal(page(), null);
  sb.fail.profiles = undefined;
  await emit(sb, 'INITIAL_SESSION', SARA); await d.tick();
  assert.equal(page(), 'staff:Sara Test:staff:s-1+s-2');
});

// ── D: the page's own file ────────────────────────────────────────────────
const opened = async (path, signedIn) => {
  const before = globalThis.__asked.length;
  mod.preloadPage(path, signedIn);
  await new Promise(r => setTimeout(r, 0));
  return globalThis.__asked.slice(before);
};

test('D: the file of the page is asked for by its address; signed out, the login page\'s; nothing twice', async () => {
  assert.deepEqual(await opened('/invoices', true), ['InvoicesPage']);
  assert.deepEqual(await opened('/invoices/', true), [], 'fetched once');
  assert.deepEqual(await opened('/reports', false), ['LoginPage'], 'signed out: the page they are sent to');
  assert.deepEqual(await opened('/affiliate/earnings', false), ['AffiliateLoginPage']);
  assert.deepEqual(await opened('/login', true), ['DashboardPage'], 'signed in: where /login goes on to');
  assert.deepEqual(await opened('/survey/abc', false), ['PublicSurveyPage']);
  assert.deepEqual(await opened('/r/ABC123', false), ['ReferralSignupPage']);
  assert.deepEqual(await opened('/affiliate/join', false), ['AffiliateJoinPage'], 'a public page needs no login');
  assert.deepEqual(await opened('/no-such-page', false), ['NotFoundPage']);
});

test('D: every address of the routes has its page in the head start, and the public ones are the unguarded ones', () => {
  const src = readFileSync('src/App.tsx', 'utf8');
  const routes = [...src.matchAll(/<Route path="([^"]+)" element=\{(.+?)\} \/>/g)].map(([, path, element]) => ({
    path, guarded: /<(Affiliate)?Protected>/.test(element), page: [...element.matchAll(/<(\w+Page) \/>/g)].at(-1)?.[1],
  }));
  assert.ok(routes.length >= 45, String(routes.length));
  const table = Object.fromEntries([...src.match(/const PAGE_AT[^{]*\{ preload[^{]*\{([\s\S]*?)\n\};/)[1].matchAll(/'([^']+)': (\w+)/g)].map(m => [m[1], m[2]]));
  const isPublic = [...src.match(/const PUBLIC = \[([\s\S]*?)\];/)[1].matchAll(/'([^']+)'/g)].map(m => m[1]);
  for (const r of routes) {
    if (r.path === '*' || r.path.includes(':')) continue;   // answered by preloadPage itself, tested above
    assert.equal(table[r.path], r.page, r.path);
    assert.equal(isPublic.includes(r.path), !r.guarded, `${r.path} public`);
  }
  assert.equal(Object.keys(table).length, routes.filter(r => r.path !== '*' && !r.path.includes(':')).length, 'no address too many');
});

test('D: a page asked for early that cannot be fetched says nothing; drawing it asks again', async () => {
  let n = 0;
  const Late = mod.lazyPage(async () => {
    n++;
    if (n === 1) throw new TypeError('Failed to fetch dynamically imported module: late.js');
    return { default: () => h('div', { id: 'late' }, 'here') };
  });
  const loose = []; const note = e => loose.push(String(e)); process.on('unhandledRejection', note);
  Late.preload();
  await new Promise(r => setTimeout(r, 5));
  process.off('unhandledRejection', note);
  assert.deepEqual(loose, []);
  await d.mount(h(React.Suspense, { fallback: h('div', null, 'loading') }, h(Late)));
  assert.equal(document.getElementById('late')?.textContent, 'here');
});

test('D: the hint reads supabase-js\'s own key, and a browser with its storage switched off is signed out', () => {
  const win = keys => ({ localStorage: Object.fromEntries(keys.map(k => [k, 'x'])) });
  assert.equal(mod.holdsSignIn(win(['sb-abcdef-auth-token'])), true);
  assert.equal(mod.holdsSignIn(win(['sb-abcdef-auth-token-code-verifier', 'energia.other'])), false);
  assert.equal(mod.holdsSignIn({ get localStorage() { throw new Error('blocked'); } }), false);
});

test('D: main.tsx asks for the page before it draws the app; index.html asks for the fonts itself', () => {
  const main = readFileSync('src/main.tsx', 'utf8');
  assert.ok(main.indexOf('preloadPage(window.location.pathname, holdsSignIn());') > main.indexOf('reloadOnStaleChunks();'));
  assert.ok(main.indexOf('preloadPage(') < main.indexOf('createRoot('));
  const css = readFileSync('src/styles/globals.css', 'utf8'), html = readFileSync('index.html', 'utf8');
  assert.doesNotMatch(css, /@import/, 'an @import is found only once the stylesheet has arrived');
  assert.match(html, /<link rel="stylesheet" href="https:\/\/fonts\.googleapis\.com\/css2\?family=Inter:wght@400;500;600;700&amp;family=Space\+Grotesk:wght@500;600;700&amp;display=swap" \/>/);
});
