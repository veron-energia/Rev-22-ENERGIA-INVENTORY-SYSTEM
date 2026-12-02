// The affiliate leaderboard pages (550): the portal page, its nav item and route, and the staff panel,
// rendered for real against a fake backend. Names are invented.
// Run: node --test scripts/affiliate-leaderboard/tests/leaderboard-pages-550.test.mjs
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { fileURLToPath } from 'node:url';
import { build } from 'esbuild';
import { JSDOM } from 'jsdom';
import { readFileSync } from 'node:fs';

const REPO = fileURLToPath(new URL('../../../', import.meta.url));
const dom = new JSDOM('<!doctype html><html><body><div id="root"></div></body></html>', { url: 'https://portal.invalid/', pretendToBeVisual: true });
for (const k of ['window', 'document', 'navigator', 'HTMLElement', 'HTMLInputElement', 'HTMLSelectElement', 'HTMLTextAreaElement', 'Element',
  'Node', 'Event', 'KeyboardEvent', 'MouseEvent', 'getComputedStyle', 'requestAnimationFrame', 'cancelAnimationFrame', 'MutationObserver',
  'sessionStorage', 'localStorage', 'location', 'history']) {
  Object.defineProperty(globalThis, k, { value: dom.window[k], configurable: true, writable: true });
}
dom.window.confirm = () => true;
dom.window.matchMedia = dom.window.matchMedia ?? (() => ({ matches: false, addEventListener() {}, removeEventListener() {}, addListener() {}, removeListener() {} }));
globalThis.matchMedia = dom.window.matchMedia;
globalThis.IS_REACT_ACT_ENVIRONMENT = true;
globalThis.MessageChannel = class {
  constructor() {
    const port = () => ({ onmessage: null, close() {} });
    this.port1 = port(); this.port2 = port();
    this.port1.postMessage = data => setImmediate(() => this.port2.onmessage?.({ data }));
    this.port2.postMessage = data => setImmediate(() => this.port1.onmessage?.({ data }));
  }
};
const consoleError = console.error;
console.error = (...a) => { if (!String(a[0]).includes('not wrapped in act')) consoleError(...a); };

const built = await build({
  stdin: {
    contents: `
      import React from 'react';
      export { default as AffiliateLeaderboardPage } from './src/pages/AffiliateLeaderboardPage';
      export { default as AffiliateLeaderboardPanel } from './src/components/AffiliateLeaderboardPanel';
      export { MemoryRouter, Routes, Route } from 'react-router-dom';
      export { createRoot } from 'react-dom/client';
      export { act } from 'react';
      export { React };`,
    loader: 'tsx', resolveDir: REPO,
  },
  bundle: true, write: false, format: 'esm', jsx: 'automatic', platform: 'browser',
  loader: { '.css': 'empty' }, logLevel: 'silent',
  define: { 'process.env.NODE_ENV': '"development"', 'import.meta.env': '{}' },
  plugins: [{ name: 'stubs', setup(b) {
    b.onResolve({ filter: /(^|\/)lib\/supabase$/ }, () => ({ path: 'supabase', namespace: 'stub' }));
    b.onResolve({ filter: /^\.\/supabase$/ }, () => ({ path: 'supabase', namespace: 'stub' }));
    b.onResolve({ filter: /(^|\/)context\/AuthContext$/ }, () => ({ path: 'auth', namespace: 'stub' }));
    b.onResolve({ filter: /^qrcode$/ }, () => ({ path: 'qrcode', namespace: 'stub' }));
    b.onLoad({ filter: /^supabase$/, namespace: 'stub' }, () => ({ loader: 'js',
      contents: `export const supabase = {
        rpc: (...a) => globalThis.__backend.rpc(...a),
        from: (...a) => globalThis.__backend.from(...a),
        auth: { getSession: async () => ({ data: { session: null } }), onAuthStateChange: () => ({ data: { subscription: { unsubscribe() {} } } }), signOut: async () => ({}) },
        functions: { invoke: async () => ({ data: null, error: null }) } };` }));
    b.onLoad({ filter: /^auth$/, namespace: 'stub' }, () => ({ loader: 'js',
      contents: 'export const useAuth = () => globalThis.__auth; export const AuthProvider = ({ children }) => children;' }));
    b.onLoad({ filter: /^qrcode$/, namespace: 'stub' }, () => ({ loader: 'js', contents: 'export default { toCanvas: async () => {}, toDataURL: async () => "" };' }));
  } }],
});
const M = await import('data:text/javascript;base64,' + Buffer.from(built.outputFiles[0].text).toString('base64'));
const { MemoryRouter, Routes, Route, createRoot, act, React } = M;

function createBackend() {
  const b = { calls: [], failures: new Map(), answers: {} };
  b.rpc = async (name, args) => {
    b.calls.push({ name, args });
    await Promise.resolve();
    if (b.failures.has(name)) { const f = b.failures.get(name); b.failures.delete(name); return { data: null, error: { message: f } }; }
    return { data: structuredClone(b.answers[name] ?? null), error: null };
  };
  b.from = () => { const q = { select: () => q, eq: () => q, order: () => q, limit: () => q, in: () => q, is: () => q,
    maybeSingle: async () => ({ data: null, error: null }), single: async () => ({ data: null, error: null }),
    then: (res) => Promise.resolve({ data: [], error: null }).then(res) }; return q; };
  return b;
}

let root = null;
let backend = null;
const tick = async (n = 10) => { for (let i = 0; i < n; i++) await act(async () => { await new Promise(r => setTimeout(r, 0)); }); };
async function mount(element, path = '/', setup) {
  if (root) await act(async () => root.unmount());
  document.body.innerHTML = '<div id="root"></div>';
  backend = createBackend();
  globalThis.__backend = backend;
  globalThis.__auth = { profile: null, user: { id: 'u-aff', email: 'ria@example.com' }, signOut: async () => {}, affiliate: { customer_id: 'c-ria' } };
  setup?.(backend);
  root = createRoot(document.getElementById('root'));
  await act(async () => root.render(React.createElement(MemoryRouter, { initialEntries: [path] }, element)));
  await tick();
}
const text = () => document.body.textContent;
const click = async el => {
  assert.ok(el, 'the element to click exists');
  await act(async () => { el.dispatchEvent(new dom.window.MouseEvent('click', { bubbles: true })); });
  await tick();
};
const button = label => [...document.querySelectorAll('button')].find(b => b.textContent.trim() === label);
after(async () => { if (root) await act(async () => root.unmount()); dom.window.close(); });


const read = p => readFileSync(new URL('../../../' + p, import.meta.url), 'utf8');
const NAMES = ['Testing Amber T.', 'Testing Bo K.', 'Testing Cleo M.'];
const board = (money, me) => ({ ranked: 3, me,
  top: NAMES.map((name, i) => ({ rank: i + 1, name, value: money ? null : 9 - i, me: false })) });
const portal = (over = {}, boards = {}) => ({ month: '2026-12', months: ['2026-12', '2026-11'], minimum: { commission: 300, friends: 3 },
  viewer: { can_view: true, verified: true, short_name: 'Testing Ada P.' },
  boards: { commission_month: board(true, { rank: 2, value: 612.5, status: 'ranked', needed: null }),
    commission_lifetime: board(true, { rank: null, value: 0, status: 'none', needed: null }),
    friends_month: board(false, { rank: null, value: 1, status: 'below_minimum', needed: 2 }),
    friends_lifetime: board(false, { rank: null, value: 0, status: 'none', needed: null }), ...boards }, ...over });
const page = () => React.createElement(M.AffiliateLeaderboardPage);

test('nav: Leaderboard (Trophy) comes right after Earnings, and the route is a protected portal route', () => {
  const nav = read('src/components/AffiliateLayout.tsx');
  assert.match(nav, /label: 'Earnings'[^\n]*\n\s*\{ to: '\/affiliate\/leaderboard', label: 'Leaderboard', icon: Trophy \}/);
  assert.match(nav, /closed \? NAV\.filter\(n => n\.to === '\/affiliate\/rules'\)/, 'the closed filter stays');
  assert.match(read('src/App.tsx'), /path="\/affiliate\/leaderboard" element=\{<AffiliateProtected><AffiliateLeaderboardPage \/><\/AffiliateProtected>\}/);
});

test('the rpc names and parameters', () => {
  const lib = read('src/lib/affiliateLeaderboard.ts');
  assert.match(lib, /'affiliate_portal_leaderboard', \{ p_month: month \}/);
  assert.match(lib, /'affiliate_leaderboard_staff', \{ p_month: month \}/);
  assert.match(lib, /'set_affiliate_leaderboard_hidden',\s*\{ p_customer_id: customerId, p_hidden: hidden, p_reason: reason \}/);
});

test('the page reads the current month first, shows the commission board and the rule lines', async () => {
  await mount(page(), '/affiliate/leaderboard', b => { b.answers.affiliate_portal_leaderboard = portal(); });
  assert.deepEqual(backend.calls.find(c => c.name === 'affiliate_portal_leaderboard').args, { p_month: null });
  assert.ok(text().includes('Monthly board: S$300 or more commission that month to appear.'));
  assert.ok(text().includes('Only affiliates with a verified email are ranked.'));
  assert.ok(text().includes("You're #2 this month"));
  assert.ok(text().includes('December 2026'));
});

test('commission boards show no amount for other rows; friends boards show counts for everyone', async () => {
  const mine = { rank: 2, value: 612.5, status: 'ranked', needed: null };
  await mount(page(), '/affiliate/leaderboard', b => {
    b.answers.affiliate_portal_leaderboard = portal({}, { commission_month: { ranked: 3, me: mine, top: [
      { rank: 1, name: 'Testing Amber T.', value: null, me: false }, { rank: 2, name: 'Testing Ada P.', value: 612.5, me: true }, { rank: 3, name: 'Testing Cleo M.', value: null, me: false }] } });
  });
  const rows = [...document.querySelectorAll('tbody tr')];
  assert.equal(rows.length, 3);
  assert.equal(rows.filter(r => /S\$/.test(r.textContent)).length, 1, 'one amount on the board');
  assert.ok(/S\$612\.50/.test(rows[1].textContent) && rows[1].dataset.me === 'true', 'on the viewer\'s own, highlighted row');
  assert.ok(!/[—–-]\s*$/.test(rows[0].lastElementChild.textContent.trim()) && rows[0].lastElementChild.textContent === '', 'the others\' cell is empty, no dash');
  await click(button('Friends invited'));
  const f = [...document.querySelectorAll('tbody tr')].map(r => r.lastElementChild.textContent);
  assert.deepEqual(f, ['9', '8', '7']);
});

test('a viewer outside the top rows gets a separator and their own row', async () => {
  await mount(page(), '/affiliate/leaderboard', b => {
    b.answers.affiliate_portal_leaderboard = portal({}, { commission_month: board(true, { rank: 23, value: 305.2, status: 'ranked', needed: null }) });
  });
  const rows = [...document.querySelectorAll('tbody tr')];
  assert.equal(rows.length, 5, '3 top rows, a separator, the viewer');
  assert.ok(rows[3].getAttribute('aria-hidden') === 'true');
  assert.ok(rows[4].textContent.includes('#23') && rows[4].textContent.includes('S$305.20') && rows[4].dataset.me === 'true');
});

test('the status messages, each board', async () => {
  await mount(page(), '/affiliate/leaderboard', b => {
    b.answers.affiliate_portal_leaderboard = portal({}, {
      commission_month: board(true, { rank: null, value: 120, status: 'below_minimum', needed: 180 }),
      commission_lifetime: board(true, { rank: null, value: 0, status: 'none', needed: null }),
      friends_month: board(false, { rank: null, value: 2, status: 'below_minimum', needed: 1 }),
      friends_lifetime: board(false, { rank: null, value: 0, status: 'hidden', needed: null }) });
  });
  const status = () => document.querySelector('[data-status]').textContent;
  assert.ok(status().includes('S$180.00 more commission this month to join the board'));
  await click(button('Lifetime'));
  assert.ok(status().includes('No commission yet') && !status().includes('this month'));
  assert.ok(text().includes('Everyone with commission is ranked.'));
  await click(button('Friends invited'));
  assert.ok(status().includes("Your account isn't shown on the leaderboard."));
  assert.ok(text().includes('Everyone with a friend counted is ranked.'));
  await click(button('Monthly'));
  assert.ok(status().includes('1 more friend this month to join the board'));
  assert.ok(text().includes('Monthly board: 3 or more friends that month to appear. A friend counts in the month of their first visit.'));
});

test('the remaining statuses: none (monthly), inactive, and an empty board', async () => {
  await mount(page(), '/affiliate/leaderboard', b => {
    const empty = me => ({ ranked: 0, top: [], me });
    b.answers.affiliate_portal_leaderboard = portal({}, {
      commission_month: empty({ rank: null, value: 0, status: 'none', needed: null }),
      friends_month: empty({ rank: null, value: 0, status: 'inactive', needed: null }) });
  });
  assert.ok(document.querySelector('[data-status]').textContent.includes('No commission yet this month'));
  assert.ok(text().includes('No one is on this board yet.'));
  await click(button('Friends invited'));
  assert.ok(document.querySelector('[data-status]').textContent.includes("Your affiliate account isn't active, so it isn't ranked."));
});

test('changing the month asks again with p_month', async () => {
  await mount(page(), '/affiliate/leaderboard', b => { b.answers.affiliate_portal_leaderboard = portal(); });
  const select = document.querySelector('select[aria-label="Month"]');
  assert.deepEqual([...select.options].map(o => o.textContent), ['December 2026', 'November 2026']);
  await act(async () => {
    Object.getOwnPropertyDescriptor(dom.window.HTMLSelectElement.prototype, 'value').set.call(select, '2026-11');
    select.dispatchEvent(new dom.window.Event('change', { bubbles: true }));
  });
  await tick();
  assert.deepEqual(backend.calls.filter(c => c.name === 'affiliate_portal_leaderboard').map(c => c.args), [{ p_month: null }, { p_month: '2026-11' }]);
});

test('can_view false: no table, the verify message and a link to Account', async () => {
  await mount(page(), '/affiliate/leaderboard', b => {
    b.answers.affiliate_portal_leaderboard = portal({ viewer: { can_view: false, verified: false, short_name: null }, boards: {} });
  });
  assert.ok(text().includes('Verify your email to see the leaderboard and join it.'));
  assert.equal(document.querySelectorAll('table').length, 0);
  assert.ok([...document.querySelectorAll('a')].some(a => a.getAttribute('href') === '/affiliate/account'));
});

test('a failed read says so, and Try again reads again', async () => {
  await mount(page(), '/affiliate/leaderboard', b => { b.answers.affiliate_portal_leaderboard = portal(); b.failures.set('affiliate_portal_leaderboard', 'Failed to fetch'); });
  assert.ok(document.querySelector('[data-portal-error]').textContent.includes('Failed to fetch'));
  await click(button('Try again'));
  assert.ok(text().includes("You're #2 this month"));
});

test('staff panel: only Owners and Managers get the tab; the panel calls the staff rpc', () => {
  const p = read('src/pages/AffiliatesPage.tsx');
  assert.match(p, /const canManage = isOwnerOrManager\(profile\?\.role\)/);
  assert.match(p, /\{canManage && view === 'leaderboard' && <AffiliateLeaderboardPanel \/>\}/);
  assert.match(p, /\{canManage && \(\s*<div[^>]*role="tablist" aria-label="Affiliates view">[\s\S]*?setView\('leaderboard'\)[\s\S]*?<\/div>\s*\)\}/, 'the Leaderboard tab sits inside the canManage-gated tab row');
});

const STAFF = { month: '2026-12', months: ['2026-12'], minimum: { commission: 300, friends: 3 }, affiliates: [
  { customer_id: 'c1', full_name: 'Testing Amber Tan', short_name: 'Testing Amber T.', has_login: true, verified: true, active: true, hidden: false, hidden_reason: null,
    commission_month: 450, commission_lifetime: 900, friends_month: 4, friends_lifetime: 9, rank: { commission_month: 1, commission_lifetime: 1, friends_month: 1, friends_lifetime: 1 } },
  { customer_id: 'c2', full_name: 'Testing Bo Koh', short_name: 'Testing Bo K.', has_login: true, verified: true, active: true, hidden: true, hidden_reason: 'duplicate account',
    commission_month: 800, commission_lifetime: 800, friends_month: 0, friends_lifetime: 0, rank: { commission_month: null, commission_lifetime: null, friends_month: null, friends_lifetime: null } },
  { customer_id: 'c3', full_name: 'Testing Cleo Mah', short_name: 'Testing Cleo M.', has_login: true, verified: false, active: true, hidden: false, hidden_reason: null,
    commission_month: 500, commission_lifetime: 500, friends_month: 0, friends_lifetime: 0, rank: { commission_month: null, commission_lifetime: null, friends_month: null, friends_lifetime: null } },
  { customer_id: 'c4', full_name: 'Testing Dev Rao', short_name: 'Testing Dev R.', has_login: true, verified: true, active: true, hidden: false, hidden_reason: null,
    commission_month: 120, commission_lifetime: 120, friends_month: 0, friends_lifetime: 0, rank: { commission_month: null, commission_lifetime: 3, friends_month: null, friends_lifetime: null } },
] };

test('staff panel: reasons for no rank, the hidden reason, and Hide / Show call the rpc then refresh', async () => {
  await mount(React.createElement(M.AffiliateLeaderboardPanel), '/', b => {
    b.answers.affiliate_leaderboard_staff = STAFF;
    b.answers.set_affiliate_leaderboard_hidden = { customer_id: 'c1', hidden: true };
  });
  const row = name => [...document.querySelectorAll('tbody tr')].find(tr => tr.textContent.includes(name));
  assert.ok(row('Testing Amber Tan').textContent.includes('#1') && row('Testing Amber Tan').textContent.includes('S$450.00'));
  assert.ok(row('Testing Bo Koh').textContent.includes('Hidden: duplicate account') && row('Testing Bo Koh').textContent.includes('Hidden'));
  assert.ok(row('Testing Cleo Mah').textContent.includes('Email not verified'));
  assert.ok(row('Testing Dev Rao').textContent.includes('Below minimum'));
  assert.equal(row('Testing Bo Koh').querySelector('button').textContent, 'Show');
  await click(row('Testing Amber Tan').querySelector('button'));
  const reason = document.querySelector('textarea, input[placeholder="Why?"]');
  assert.ok(reason, 'the reason window opens');
  await act(async () => {
    const proto = reason.tagName === 'TEXTAREA' ? dom.window.HTMLTextAreaElement.prototype : dom.window.HTMLInputElement.prototype;
    Object.getOwnPropertyDescriptor(proto, 'value').set.call(reason, 'test account');
    reason.dispatchEvent(new dom.window.Event('input', { bubbles: true }));
  });
  await click([...document.querySelectorAll('button')].filter(x => x.textContent.trim() === 'Hide').pop());
  const hide = backend.calls.find(c => c.name === 'set_affiliate_leaderboard_hidden');
  assert.deepEqual(hide.args, { p_customer_id: 'c1', p_hidden: true, p_reason: 'test account' });
  assert.equal(backend.calls.filter(c => c.name === 'affiliate_leaderboard_staff').length, 2, 'refreshed after the change');
});
