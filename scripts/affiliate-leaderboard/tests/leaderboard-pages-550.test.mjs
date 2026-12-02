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

const lbText = () => document.querySelector('.lb').textContent;
const rowsOf = () => [...document.querySelectorAll('tbody tr')];
const podiumCards = () => [...document.querySelectorAll('[data-podium] > div')];
const AMT = /S\$\s?\d/;
const row = (rank, name, value = null, me = false) => ({ rank, name, value, me });
const NINE = ['Testing A.', 'Testing B.', 'Testing C.', 'Testing D.', 'Testing E.', 'Testing F.', 'Testing G.', 'Testing H.'];

test('the page reads the current month first, shows the header, the controls and the commission board', async () => {
  await mount(page(), '/affiliate/leaderboard', b => { b.answers.affiliate_portal_leaderboard = portal(); });
  assert.deepEqual(backend.calls.find(c => c.name === 'affiliate_portal_leaderboard').args, { p_month: null });
  assert.equal(document.querySelector('h1').textContent, 'Leaderboard');
  assert.ok(text().includes('Affiliate rankings'));
  assert.ok(text().includes('See how you rank among Energia affiliates on commission and on friends invited.'));
  for (const g of ['Board', 'Period']) {
    const group = document.querySelector(`[role="group"][aria-label="${g}"]`);
    assert.ok(group, g + ' control');
    assert.ok([...group.querySelectorAll('button')].every(b => b.hasAttribute('aria-pressed')));
  }
  assert.equal(button('Commission').getAttribute('aria-pressed'), 'true');
  assert.equal(button('Monthly').getAttribute('aria-pressed'), 'true');
  assert.ok(text().includes('Your position · December 2026'));
  assert.ok(text().includes('2nd of 3 ranked'));
  assert.ok(text().includes('Monthly minimum: S$300 commission'));
  assert.ok(text().includes('3 affiliates on this board'));
  assert.ok(text().includes('How the leaderboard works'));
  assert.ok(text().includes('Join a month\'s board with S$300 or more commission, or 3 or more friends'));
  assert.ok(text().includes('Private earnings'));
  await click(button('Lifetime'));
  assert.equal(document.querySelector('select#lb-month'), null, 'the month select is on Monthly only');
  assert.ok(document.querySelector('[data-status]').textContent.includes('No commission yet'), 'lifetime none');
});

test('ranked viewer: badge, figure with thousands separators, chip, tie and lifetime lines', async () => {
  await mount(page(), '/affiliate/leaderboard', b => {
    b.answers.affiliate_portal_leaderboard = portal({}, {
      commission_month: { ranked: 8, me: { rank: 3, value: 1612.5, status: 'ranked', needed: null }, top: [row(1, 'Testing B.'), row(2, 'Testing C.'), row(3, 'Testing Ada P.', 1612.5, true), row(4, 'Testing D.')] },
      friends_month: { ranked: 10, me: { rank: 4, value: 5, status: 'ranked', needed: null }, top: [row(1, 'Testing D.', 9), row(2, 'Testing B.', 7), row(3, 'Testing E.', 6), row(4, 'Testing Ada P.', 5, true), row(4, 'Testing C.', 5), row(6, 'Testing F.', 4)] },
      friends_lifetime: { ranked: 30, me: { rank: 3, value: 1, status: 'ranked', needed: null }, top: [row(1, 'Testing B.', 41), row(2, 'Testing D.', 38), row(3, 'Testing Ada P.', 1, true)] },
    });
  });
  assert.equal(document.querySelector('.lb-badge').textContent, '#3');
  assert.ok(text().includes('3rd of 8 ranked'));
  assert.ok(text().includes('S$1,612.50') && text().includes('Your commission this month'));
  assert.ok(text().includes('On the board') && text().includes('8 affiliates on this board'));
  assert.ok(text().includes('Counts start again on the 1st'));
  await click(button('Friends invited'));
  assert.ok(text().includes('4th of 10 ranked'));
  assert.ok(text().includes('Tied with 1 other affiliate') && !text().includes('Tied with 1 other affiliates'));
  assert.ok(text().includes('5 friends') && text().includes('Friends counted this month'));
  assert.ok(text().includes('Monthly minimum: 3 friends'));
  await click(button('Lifetime'));
  const own = document.querySelector('[data-status]').textContent;
  assert.ok(/(^|\D)1 friend(?!s)/.test(own) && !/(^|\D)1 friends/.test(own), 'singular for one friend');
  assert.ok(text().includes('All your months added up') && text().includes('No minimum on the lifetime board'));
  assert.ok(text().includes('Your position · All time'));
});

test('commission boards show no other affiliate\'s money, in the podium or the rows, even if a value arrives', async () => {
  await mount(page(), '/affiliate/leaderboard', b => {
    const top = NINE.map((n, i) => row(i + 1, n, 900 - i * 50, false));
    top[1] = row(2, 'Testing Ada P.', 612.5, true);
    b.answers.affiliate_portal_leaderboard = portal({}, { commission_month: { ranked: 8, me: { rank: 2, value: 612.5, status: 'ranked', needed: null }, top } });
  });
  const amounts = [...lbText().matchAll(/S\$\s?[\d,]+\.\d\d/g)].map(m => m[0]);
  assert.deepEqual(amounts.filter(a => a !== 'S$300.00').sort(), ['S$612.50', 'S$612.50'].sort(), 'only the viewer\'s own figure (position card and podium), nothing else');
  assert.ok(!/S\$\s?(900|850|800|750|700|650|600)/.test(lbText()), 'no other affiliate\'s value');
  for (const r of rowsOf().filter(r => r.dataset.me !== 'true')) assert.ok(!AMT.test(r.textContent), 'no amount on ' + r.textContent);
  assert.equal(podiumCards().filter(c => /Amount private/.test(c.textContent)).length, 2, 'the two others show a lock and "Amount private"');
  assert.ok(podiumCards().find(c => c.dataset.me === 'true').textContent.includes('S$612.50'));
  assert.ok(text().includes("Other affiliates' commission is private. You only see your own amount."));
  await click(button('Friends invited'));
  assert.ok(!text().includes("Other affiliates' commission is private"), 'the footnote is for commission boards');
});

test('friends boards show counts for everyone', async () => {
  await mount(page(), '/affiliate/leaderboard', b => { b.answers.affiliate_portal_leaderboard = portal(); });
  await click(button('Friends invited'));
  assert.deepEqual(podiumCards().map(c => c.querySelector('.lb-pod-val').textContent), ['8 friends', '9 friends', '7 friends']);
  assert.ok(!text().includes('Amount private'));
});

test('the podium is 2nd | 1st | 3rd with medals, ring colours, initials and a You pill; ties at 1 are both 1st', async () => {
  await mount(page(), '/affiliate/leaderboard', b => { b.answers.affiliate_portal_leaderboard = portal({}, {
    friends_month: { ranked: 4, me: { rank: 2, value: 7, status: 'ranked', needed: null }, top: [row(1, 'Testing Amber T.', 9), row(2, 'Testing Ada P.', 7, true), row(3, 'Testing Cleo M.', 6), row(4, 'Testing D.', 5)] },
    friends_lifetime: { ranked: 3, me: { rank: null, value: 0, status: 'none', needed: null }, top: [row(1, 'Testing B.', 5), row(1, 'Testing C.', 5), row(3, 'Testing D.', 4)] },
  }); });
  await click(button('Friends invited'));
  const cards = podiumCards();
  assert.deepEqual(cards.map(c => c.querySelector('.lb-pill').textContent), ['2nd', '1st', '3rd']);
  assert.deepEqual(cards.map(c => c.querySelector('.lb-av').textContent), ['TA', 'TA', 'TC']);
  assert.equal(cards[1].dataset.first, 'true');
  assert.deepEqual(cards.map(c => c.querySelector('.lb-pill').style.color), ['rgb(51, 65, 85)', 'rgb(146, 64, 14)', 'rgb(154, 52, 18)']);
  assert.ok(/f3d27a|243, 210, 122/i.test(cards[1].querySelector('.lb-av').style.boxShadow));
  assert.ok(cards[0].textContent.includes('You') && !cards[1].textContent.includes('You'));
  assert.equal(rowsOf().length, 1, 'the 4th row is under the podium');
  await click(button('Lifetime'));
  assert.deepEqual(podiumCards().map(c => c.querySelector('.lb-pill').textContent), ['1st', '1st', '3rd']);
});

test('fewer than three rows: the podium shows what there is', async () => {
  await mount(page(), '/affiliate/leaderboard', b => { b.answers.affiliate_portal_leaderboard = portal({}, {
    friends_month: { ranked: 2, me: { rank: null, value: 0, status: 'none', needed: null }, top: [row(1, 'Testing B.', 5), row(2, 'Testing C.', 4)] } }); });
  await click(button('Friends invited'));
  assert.deepEqual(podiumCards().map(c => c.querySelector('.lb-pill').textContent), ['2nd', '1st']);
  assert.equal(rowsOf().length, 0);
  assert.equal(document.querySelector('table'), null, 'no empty rankings table');
});

test('the rankings: top[3..] with rank, avatar, name; the viewer\'s row is tinted; the footnote is on commission', async () => {
  await mount(page(), '/affiliate/leaderboard', b => {
    const top = NINE.map((n, i) => row(i + 1, n));
    top[4] = row(5, 'Testing Ada P.', 305.2, true);
    b.answers.affiliate_portal_leaderboard = portal({}, { commission_month: { ranked: 8, me: { rank: 5, value: 305.2, status: 'ranked', needed: null }, top } });
  });
  const rows = rowsOf();
  assert.equal(rows.length, 5);
  assert.ok(rows[0].textContent.includes('#4') && rows[0].textContent.includes('Testing D.') && rows[0].querySelector('.lb-av').textContent === 'TD');
  assert.equal(rows[1].dataset.me, 'true');
  assert.ok(rows[1].textContent.includes('You') && /S\$305\.20/.test(rows[1].textContent));
  assert.equal(rows.filter(r => r.dataset.me === 'true').length, 1);
  assert.deepEqual([...document.querySelectorAll('thead th')].map(t => t.textContent), ['Rank', 'Affiliate', 'Your commission']);
  assert.equal(rows[0].lastElementChild.textContent, '', 'the others\' cell is empty, no dash');
});

test('a viewer outside the top rows gets a separator and their own row under their short name', async () => {
  await mount(page(), '/affiliate/leaderboard', b => {
    b.answers.affiliate_portal_leaderboard = portal({}, { commission_month: board(true, { rank: 23, value: 3305.2, status: 'ranked', needed: null }) });
  });
  const rows = rowsOf();
  assert.equal(rows.length, 2, 'a separator and the viewer (the three top rows are the podium)');
  assert.equal(rows[0].getAttribute('aria-hidden'), 'true');
  assert.ok(rows[1].textContent.includes('#23') && rows[1].textContent.includes('Testing Ada P.') && rows[1].textContent.includes('S$3,305.20') && rows[1].dataset.me === 'true');
});

test('outside the top without a short name the row says You', async () => {
  await mount(page(), '/affiliate/leaderboard', b => {
    b.answers.affiliate_portal_leaderboard = portal({ viewer: { can_view: true, verified: true, short_name: null } }, { friends_month: board(false, { rank: 12, value: 4, status: 'ranked', needed: null }) });
  });
  await click(button('Friends invited'));
  const last = rowsOf().pop();
  assert.ok(last.textContent.includes('#12') && last.textContent.includes('You') && last.textContent.includes('4'));
});

test('below the minimum: progress card with aria values and the "more ... to join" text; friends too', async () => {
  await mount(page(), '/affiliate/leaderboard', b => {
    b.answers.affiliate_portal_leaderboard = portal({}, {
      commission_month: board(true, { rank: null, value: 120, status: 'below_minimum', needed: 180 }),
      friends_month: board(false, { rank: null, value: 2, status: 'below_minimum', needed: 1 }) });
  });
  let bar = document.querySelector('[role="progressbar"]');
  assert.deepEqual(['aria-valuemin', 'aria-valuemax', 'aria-valuenow'].map(a => bar.getAttribute(a)), ['0', '300', '120']);
  assert.equal(bar.firstElementChild.style.width, '40%');
  const card = document.querySelector('[data-status]');
  assert.ok(card.textContent.includes('Your commission this month') && card.textContent.includes('S$120.00') && card.textContent.includes('of S$300.00'));
  assert.ok(card.textContent.includes('S$180.00 more this month to join the board.'));
  await click(button('Friends invited'));
  bar = document.querySelector('[role="progressbar"]');
  assert.deepEqual(['aria-valuemin', 'aria-valuemax', 'aria-valuenow'].map(a => bar.getAttribute(a)), ['0', '3', '2']);
  const f = document.querySelector('[data-status]').textContent;
  assert.ok(f.includes('Friends counted this month') && f.includes('2 friends') && f.includes('of 3 friends') && f.includes('1 more friend this month to join the board.'));
});

test('a value beyond the minimum is clamped in the bar; no needed falls back to minimum minus value', async () => {
  await mount(page(), '/affiliate/leaderboard', b => {
    b.answers.affiliate_portal_leaderboard = portal({}, { commission_month: board(true, { rank: null, value: 50, status: 'none', needed: null }),
      friends_month: board(false, { rank: null, value: 9, status: 'below_minimum', needed: null }) });
  });
  assert.ok(document.querySelector('[data-status]').textContent.includes('S$250.00 more this month to join the board.'));
  await click(button('Friends invited'));
  assert.equal(document.querySelector('[role="progressbar"]').getAttribute('aria-valuenow'), '3', 'clamped to the maximum');
  assert.equal(document.querySelector('[role="progressbar"]').firstElementChild.style.width, '100%');
});

test('lifetime: none says "No commission yet" / "No friends counted yet"; hidden and inactive have their texts', async () => {
  await mount(page(), '/affiliate/leaderboard', b => {
    b.answers.affiliate_portal_leaderboard = portal({}, {
      commission_lifetime: board(true, { rank: null, value: 0, status: 'none', needed: null }),
      friends_lifetime: board(false, { rank: null, value: 0, status: 'none', needed: null }),
      commission_month: board(true, { rank: null, value: 400, status: 'hidden', needed: null }),
      friends_month: board(false, { rank: null, value: 5, status: 'inactive', needed: null }) });
  });
  const status = () => document.querySelector('[data-status]').textContent;
  assert.ok(status().includes("Your account isn't shown on the leaderboard."));
  assert.equal(document.querySelector('[role="progressbar"]'), null);
  await click(button('Friends invited'));
  assert.ok(status().includes("Your affiliate account isn't active, so it isn't ranked."));
  await click(button('Lifetime'));
  assert.ok(status().includes('No friends counted yet'));
  await click(button('Commission'));
  assert.ok(status().includes('No commission yet') && !status().includes('this month'));
});

test('an empty monthly board: the early-month card, and "See the lifetime board" switches to Lifetime', async () => {
  await mount(page(), '/affiliate/leaderboard', b => {
    const empty = me => ({ ranked: 0, top: [], me });
    b.answers.affiliate_portal_leaderboard = portal({}, {
      commission_month: empty({ rank: null, value: 120, status: 'below_minimum', needed: 180 }),
      friends_month: empty({ rank: null, value: 0, status: 'none', needed: null }) });
  });
  assert.ok(text().includes("December's board is just getting started"));
  assert.ok(text().includes('Nobody has reached S$300 commission this month yet. The first affiliate to get there takes the top spot.'));
  assert.ok(text().includes('S$180.00 more this month to join the board.'));
  assert.equal(document.querySelector('table'), null);
  assert.equal(podiumCards().length, 0);
  await click(button('Friends invited'));
  assert.ok(text().includes('Nobody has 3 friends counted this month yet. The first affiliate to get there takes the top spot.'));
  assert.ok(document.querySelector('[data-status]').textContent.includes('0 friends') || document.querySelector('[data-status]').textContent.includes('of 3 friends'));
  await click(button('Commission'));
  await click(button('See the lifetime board'));
  assert.equal(button('Lifetime').getAttribute('aria-pressed'), 'true');
  assert.equal(button('Monthly').getAttribute('aria-pressed'), 'false');
  assert.ok(!text().includes('just getting started'));
});

test('an empty lifetime board says no one is on it', async () => {
  await mount(page(), '/affiliate/leaderboard', b => {
    b.answers.affiliate_portal_leaderboard = portal({}, { commission_lifetime: { ranked: 0, top: [], me: { rank: null, value: 0, status: 'none', needed: null } } });
  });
  await click(button('Lifetime'));
  assert.ok(text().includes('No one is on this board yet.'));
  assert.ok(text().includes('No commission yet'));
  assert.ok(!text().includes('See the lifetime board'));
});

test('changing the month asks again with p_month', async () => {
  await mount(page(), '/affiliate/leaderboard', b => { b.answers.affiliate_portal_leaderboard = portal(); });
  const select = document.querySelector('select#lb-month');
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
  assert.equal(document.querySelectorAll('[role="group"]').length, 0, 'no controls');
  assert.equal(document.querySelector('select'), null);
  assert.ok([...document.querySelectorAll('a')].some(a => a.getAttribute('href') === '/affiliate/account'));
});

test('a failed read says so, and Try again reads again', async () => {
  await mount(page(), '/affiliate/leaderboard', b => { b.answers.affiliate_portal_leaderboard = portal(); b.failures.set('affiliate_portal_leaderboard', 'Failed to fetch'); });
  assert.ok(document.querySelector('[data-portal-error]').textContent.includes('Failed to fetch'));
  await click(button('Try again'));
  assert.ok(text().includes('2nd of 3 ranked'));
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
