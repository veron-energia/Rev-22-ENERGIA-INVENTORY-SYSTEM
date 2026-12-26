// The Transfers page with 421, rendered for real against a fake backend.
//
// The actual src/pages/TransfersPage.tsx is bundled with esbuild and mounted in
// jsdom. Only the Supabase client and the auth context are stubbed: the client
// by a small in-memory backend that records every call. Every name, number and
// id below is invented (TFX fixtures).
//
// It checks that:
//   * staff at two stores must choose the store a request is for, and staff
//     at one store are not asked (STOCK-1); the page no longer reads
//     my_assigned_store_id;
//   * a rejected transfer reads "Rejected by ... : reason", not "Approved by"
//     (STOCK-9);
//   * Owners and Managers see Cancel on someone else's pending request, with a
//     confirmation naming the requester; staff see it only on their own
//     (STOCK-14 item 3);
//   * Receive has a reason box on each line that differs, sends it, and its
//     helper button ("Fill approved", short enough for a phone) only fills in
//     the approved quantities, the figure the mismatch check uses (STOCK-14
//     item 1);
//   * an edit sends the note as typed, so an empty note clears it (item 2);
//   * Receive and Resolve show where each line was sent from; Resolve names
//     that place on "Correct source" and "Return excess", leaves both out for
//     a line sent from several places, and never offers the linked adjustment
//     on extra units (STOCK-M2); Resolve & Complete waits for the sources, and
//     a choice the line no longer offers is neither sent nor swapped for
//     another: the person is asked to choose again.
//   * Review fills each line from the transfer's own "from" place first, even
//     when another place has more; only what that place cannot cover comes
//     from elsewhere (the place with the most first), and the window says so
//     whenever a line is set to come from anywhere but the "from" place (the
//     owner, 4 Dec 2026: a Singlet sent from Adelphi came off a warehouse);
//   * a product with no price at the destination store is listed (452, the
//     owner, 22 Oct 2026) in New Transfer (Owner and Staff), Edit and
//     Review's Add Product, tagged "No price at this store — set one in Price
//     List before selling", and is sent; a requested line Review shows is
//     tagged too; a warehouse destination tags nothing; every page of the
//     store prices is read (one read stops at a thousand rows); a failed read
//     is said in New Transfer, Edit and Review (every product still listed),
//     and a failed reload keeps the tags last read.
//
// Run: node --test scripts/transfers/tests/transfers-page.test.mjs
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { build } from 'esbuild';
import { JSDOM } from 'jsdom';

const REPO = fileURLToPath(new URL('../../../', import.meta.url));

// ── the page, bundled ──────────────────────────────────────────────────────
const dom = new JSDOM('<!doctype html><html><body><div id="root"></div></body></html>', { url: 'https://transfers.invalid', pretendToBeVisual: true });
for (const k of ['window', 'document', 'navigator', 'HTMLElement', 'HTMLInputElement', 'HTMLSelectElement', 'HTMLTextAreaElement', 'Element',
  'Node', 'Event', 'KeyboardEvent', 'MouseEvent', 'getComputedStyle', 'requestAnimationFrame', 'cancelAnimationFrame', 'MutationObserver']) {
  Object.defineProperty(globalThis, k, { value: dom.window[k], configurable: true, writable: true });
}
const confirms = [];
let confirmAnswer = true;
dom.window.confirm = m => { confirms.push(String(m)); return confirmAnswer; };
globalThis.confirm = dom.window.confirm;
const alerts = [];
dom.window.alert = m => alerts.push(String(m));
globalThis.alert = dom.window.alert;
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
      export { default as TransfersPage } from './src/pages/TransfersPage';
      export { createRoot } from 'react-dom/client';
      export { act } from 'react';
      export { React };
      export class ErrorBoundary extends React.Component {
        constructor(p) { super(p); this.state = { error: null }; }
        static getDerivedStateFromError(error) { return { error }; }
        componentDidCatch(error) { globalThis.__renderErrors.push(String(error && error.stack || error)); }
        render() { return this.state.error ? React.createElement('div', { id: 'crashed' }, String(this.state.error.message)) : this.props.children; }
      }`,
    loader: 'tsx', resolveDir: REPO,
  },
  bundle: true, write: false, format: 'esm', jsx: 'automatic', platform: 'browser',
  loader: { '.css': 'empty' }, logLevel: 'silent',
  define: { 'process.env.NODE_ENV': '"development"', 'import.meta.env': '{}' },
  plugins: [{ name: 'stubs', setup(b) {
    b.onResolve({ filter: /(^|\/)lib\/supabase$/ }, () => ({ path: 'supabase', namespace: 'stub' }));
    b.onResolve({ filter: /^\.\/supabase$/ }, () => ({ path: 'supabase', namespace: 'stub' }));
    b.onResolve({ filter: /(^|\/)context\/AuthContext$/ }, () => ({ path: 'auth', namespace: 'stub' }));
    b.onLoad({ filter: /^supabase$/, namespace: 'stub' }, () => ({ loader: 'js', contents: `
      export const supabase = { from: (...a) => globalThis.__backend.client.from(...a), rpc: (...a) => globalThis.__backend.client.rpc(...a) };` }));
    b.onLoad({ filter: /^auth$/, namespace: 'stub' }, () => ({ loader: 'js',
      contents: 'export const useAuth = () => globalThis.__auth; export const AuthProvider = ({ children }) => children;' }));
  } }],
});
const { TransfersPage, createRoot, act, React, ErrorBoundary } =
  await import('data:text/javascript;base64,' + Buffer.from(built.outputFiles[0].text).toString('base64'));

// ── fixture ────────────────────────────────────────────────────────────────
const PEOPLE = {
  owner: { id: 'u-own', full_name: 'TFX Owner', role: 'owner', is_active: true },
  staff2: { id: 'u-s2', full_name: 'TFX Staff Two', role: 'staff', is_active: true },
  staff1: { id: 'u-s1', full_name: 'TFX Staff One', role: 'staff', is_active: true },
};
const at = '2026-10-08T03:00:00Z';
const req = (id, o) => ({ id, transfer_type: 'warehouse_to_store', source_type: 'warehouse', source_id: 'w1', dest_type: 'store', dest_id: 'sa',
  status: 'pending', note: null, rejection_reason: null, requested_by: 'u-own', approved_by: null, created_at: at, approved_at: null,
  completed_at: null, version: 1, edit_count: 0, dispatched_at: null, received_at: null, ...o });
const line = (id, request, product, o) => ({ id, transfer_request_id: request, line_kind: 'product', product_id: product, quantity: 5,
  approved_quantity: null, in_transit_quantity: null, received_quantity: null, discrepancy_quantity: null, discrepancy_resolved_at: null,
  discrepancy_resolution: null, created_at: at, ...o });
function makeFixture() {
  return {
    warehouses: [{ id: 'w1', name: 'TFX WH 1', is_active: true, deleted_at: null }, { id: 'w2', name: 'TFX WH 2', is_active: true, deleted_at: null }],
    stores: [{ id: 'sa', name: 'TFX Store A', is_active: true, deleted_at: null }, { id: 'sb', name: 'TFX Store B', is_active: true, deleted_at: null }],
    products: [{ id: 'p1', name: 'TFX Pillow', sku: 'TFX-P', is_active: true, deleted_at: null },
               { id: 'p2', name: 'TFX Mat', sku: 'TFX-M', is_active: true, deleted_at: null },
               // no price at any store (452)
               { id: 'p3', name: 'TFX Lamp', sku: 'TFX-L', is_active: true, deleted_at: null }],
    prices: ['sa', 'sb'].flatMap(s => ['p1', 'p2'].map(p => ({ store_id: s, product_id: p, is_active: true, deleted_at: null }))),
    profiles: Object.values(PEOPLE).map(({ id, full_name }) => ({ id, full_name })),
    requests: [
      req('r-staff', { source_type: null, source_id: null, requested_by: 'u-s2', note: 'TFX shelf is low' }),
      req('r-mine', { note: 'TFX for the weekend' }),
      req('r-rej', { status: 'rejected', approved_by: 'u-own', approved_at: at, rejection_reason: 'TFX nothing to spare' }),
      req('r-transit', { status: 'in_transit', approved_by: 'u-own', approved_at: at, dispatched_at: at }),
      req('r-disc', { status: 'received_with_discrepancy', approved_by: 'u-own', approved_at: at, dispatched_at: at, received_at: at }),
    ],
    lines: [
      line('l-staff', 'r-staff', 'p1'),
      line('l-mine', 'r-mine', 'p1', { quantity: 2 }),
      line('l-rej', 'r-rej', 'p1'),
      line('l-t1', 'r-transit', 'p1', { approved_quantity: 5, in_transit_quantity: 5 }),
      line('l-t2', 'r-transit', 'p2', { approved_quantity: 2, in_transit_quantity: 2 }),
      // two short, sent from WH 2 though the header says WH 1
      line('l-short', 'r-disc', 'p1', { approved_quantity: 5, in_transit_quantity: 5, received_quantity: 3, discrepancy_quantity: -2 }),
      // two extra, sent from both warehouses
      line('l-extra', 'r-disc', 'p2', { approved_quantity: 2, in_transit_quantity: 2, received_quantity: 4, discrepancy_quantity: 2 }),
    ],
    sources: {
      'l-t1': [{ name: 'TFX WH 2', quantity: 5 }], 'l-t2': [{ name: 'TFX WH 1', quantity: 2 }],
      'l-short': [{ name: 'TFX WH 2', quantity: 5 }],
      'l-extra': [{ name: 'TFX WH 1', quantity: 1 }, { name: 'TFX WH 2', quantity: 1 }],
    },
    assignments: { 'u-s2': ['sa', 'sb'], 'u-s1': ['sa'] },
  };
}
function createBackend(fx, me) {
  const b = { calls: [], fx, detailsDelay: 0, failTables: new Set(fx.failTables ?? []) };
  const storeName = id => fx.stores.find(s => s.id === id)?.name;
  const rpcs = {
    my_assigned_stores: () => (me.role === 'staff' ? fx.assignments[me.id] ?? [] : fx.stores.map(s => s.id))
      .map((id, i) => ({ store_id: id, store_name: storeName(id), is_default: i === 0 })),
    stock_transfer_details: a => ({ id: a.p_request_id, status: fx.requests.find(r => r.id === a.p_request_id)?.status,
      destination: 'TFX Store A', notes: [],
      lines: fx.lines.filter(l => l.transfer_request_id === a.p_request_id).map(l => ({ id: l.id, product: 'x', sources: fx.sources[l.id] ?? [] })) }),
    create_staff_transfer_request: () => ({ success: true, id: 'r-new' }),
    create_transfer_request: () => ({ success: true, id: 'r-new' }),
    transfer_request_sourcing: a => fx.sourcing?.[a.p_request_id] ?? [],
    transfer_product_sourcing: () => [],
    review_and_dispatch_transfer: () => ({ success: true }),
    edit_transfer_request: a => ({ id: a.p_transfer_id, new_version: 2, edit_count: 1 }),
    receive_transfer: () => ({ success: true }),
    resolve_transfer_discrepancy: () => ({ success: true, completed: true, remaining: 0 }),
    cancel_transfer_request: () => ({ success: true }),
    transfer_revisions: () => [],
  };
  const tables = {
    transfer_requests: fx.requests, transfer_request_lines: fx.lines, warehouses: fx.warehouses, stores: fx.stores,
    products: fx.products, profiles: fx.profiles, store_product_prices: fx.prices, store_inventory: [],
  };
  class Query {
    constructor(kind, name, args) { Object.assign(this, { kind, name, args, filters: [], single: false, span: null }); }
    select() { return this; }
    eq(c, v) { this.filters.push(r => r[c] === v); return this; }
    is(c, v) { this.filters.push(r => (r[c] ?? null) === v); return this; }
    in(c, vs) { this.filters.push(r => vs.includes(r[c])); return this; }
    gt(c, v) { this.filters.push(r => r[c] > v); return this; }
    order() { return this; }
    limit() { return this; }
    range(from, to) { this.span = [from, to]; return this; }
    maybeSingle() { this.single = true; return this; }
    async exec() {
      b.calls.push({ kind: this.kind, name: this.name, args: this.args, span: this.span });
      await Promise.resolve();
      if (this.kind === 'rpc') {
        if (this.name === 'stock_transfer_details' && b.detailsDelay) await new Promise(r => setTimeout(r, b.detailsDelay));
        const fn = rpcs[this.name];
        if (!fn) return { data: null, error: { code: 'PGRST202', message: `unknown rpc ${this.name}` } };
        return { data: structuredClone(fn(this.args)), error: null };
      }
      if (b.failTables.has(this.name)) return { data: null, error: { message: `TFX ${this.name} could not be read` } };
      let rows = (tables[this.name] ?? []).filter(r => this.filters.every(f => f(r)));
      if (this.span) rows = rows.slice(this.span[0], this.span[1] + 1);
      return { data: structuredClone(this.single ? rows[0] ?? null : rows), error: null };
    }
    then(res, rej) { return this.exec().then(res, rej); }
  }
  b.client = { from: name => new Query('table', name, null), rpc: (name, args) => new Query('rpc', name, args) };
  return b;
}

// ── driving the page ───────────────────────────────────────────────────────
let root = null;
let backend = null;
const tick = async (n = 10) => { for (let i = 0; i < n; i++) await act(async () => { await new Promise(r => setTimeout(r, 0)); }); };
async function mount(who = 'owner', tweak = () => {}) {
  if (root) await act(async () => root.unmount());
  document.body.innerHTML = '<div id="root"></div>';
  const me = PEOPLE[who];
  const fx = makeFixture(); tweak(fx);
  backend = createBackend(fx, me);
  globalThis.__backend = backend; globalThis.__renderErrors = [];
  globalThis.__auth = { profile: me };
  confirms.length = 0; alerts.length = 0; confirmAnswer = true;
  root = createRoot(document.getElementById('root'));
  await act(async () => root.render(React.createElement(ErrorBoundary, null, React.createElement(TransfersPage))));
  await tick();
  assert.deepEqual(globalThis.__renderErrors, []);
}
const text = () => document.body.textContent;
const modal = () => [...document.querySelectorAll('.modal')].at(-1);
const click = async el => {
  assert.ok(el, 'the element to click exists');
  await act(async () => { el.dispatchEvent(new dom.window.MouseEvent('click', { bubbles: true })); });
  await tick();
};
const button = (label, scope = document) => [...scope.querySelectorAll('button')].find(b => b.textContent.trim() === label);
async function setValue(el, value) {
  assert.ok(el, 'the field exists');
  const proto = el.tagName === 'SELECT' ? dom.window.HTMLSelectElement.prototype
    : el.tagName === 'TEXTAREA' ? dom.window.HTMLTextAreaElement.prototype : dom.window.HTMLInputElement.prototype;
  await act(async () => {
    Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, value);
    el.dispatchEvent(new dom.window.Event(el.tagName === 'SELECT' ? 'change' : 'input', { bubbles: true }));
  });
  await tick(3);
}
// The table row of a request (the fake backend keeps the fixture's order; a
// request's own row has 8 cells, its opened details 2).
const rowOf = id => {
  const rows = [...document.querySelectorAll('tbody > tr')].filter(tr => tr.children.length === 8);
  return rows[backend.fx.requests.findIndex(x => x.id === id)] ?? assert.fail(`no row for ${id}`);
};
const expand = async id => click(rowOf(id).querySelector('td button'));
const callsOf = name => backend.calls.filter(c => c.name === name);
async function pickProduct(label) {
  await click([...modal().querySelectorAll('button')].find(b => b.textContent.trim().startsWith('Search product name or SKU')));
  await click([...modal().querySelectorAll('div')].find(d => d.firstElementChild?.textContent === label && d.children.length <= 2));
}
after(async () => { if (root) await act(async () => root.unmount()); dom.window.close(); });

// ── 495 (the user, 6 Nov 2026): a service holds no stock ─────────────────
test('New Transfer offers no service; the store-to-warehouse list leaves one out too', async () => {
  await mount('staff2', fx => { fx.products.push({ id: 'p-svc', name: 'TFX Visit', sku: 'TFX-V', product_type: 'no_commission', is_active: true, deleted_at: null }); });
  await click(button('New Transfer'));
  await click([...modal().querySelectorAll('button')].find(b => b.textContent.trim().startsWith('Search product name or SKU')));
  const offered = [...modal().querySelectorAll('div')].filter(d => d.firstElementChild?.tagName === 'DIV' && /\(TFX-[A-Z]\)/.test(d.firstElementChild.textContent))
    .map(d => d.firstElementChild.textContent);
  assert.ok(offered.some(l => l.startsWith('TFX Pillow')), `a product is offered: ${offered}`);
  assert.ok(!offered.some(l => l.includes('TFX Visit')), `a service is not: ${offered}`);
  const src = readFileSync(new URL('../../../src/pages/TransfersPage.tsx', import.meta.url), 'utf8');
  assert.match(src, /productOptionsHeld = [^\n]*\n\s*\.filter\(p => !isService\(p\)\)/, 'what a store holds leaves it out too');
});

// ── STOCK-1 ────────────────────────────────────────────────────────────────
test('staff at two stores must choose the store; the choice is sent', async () => {
  await mount('staff2');
  assert.equal(callsOf('my_assigned_store_id').length, 0, 'the oldest-store guess is no longer read');
  await click(button('New Transfer'));
  const choose = modal().querySelector('select[aria-label="Store this request is for"]');
  assert.ok(choose, 'a store choice is shown');
  assert.equal(choose.value, '', 'no store is chosen for them');
  assert.deepEqual([...choose.options].map(o => o.textContent), ['— choose a store —', 'TFX Store A', 'TFX Store B']);
  await pickProduct('TFX Pillow (TFX-P)');
  await setValue(modal().querySelector('input[placeholder="Qty"]'), '3');
  await click(button('Submit Request', modal()));
  assert.ok(modal().textContent.includes('Choose which store this request is for.'), modal().textContent);
  assert.equal(callsOf('create_staff_transfer_request').length, 0, 'nothing is sent without a store');
  await setValue(choose, 'sb');
  await click(button('Submit Request', modal()));
  const sent = callsOf('create_staff_transfer_request');
  assert.equal(sent.length, 1);
  assert.equal(sent[0].args.p_store_id, 'sb', 'the store chosen is sent');
  assert.equal(modal(), undefined, 'the window closes');
});

test('staff at one store are not asked: their store is sent', async () => {
  await mount('staff1');
  await click(button('New Transfer'));
  assert.equal(modal().querySelector('select[aria-label="Store this request is for"]'), null);
  assert.ok(modal().textContent.includes('Requesting into TFX Store A.'), modal().textContent);
  await pickProduct('TFX Pillow (TFX-P)');
  await setValue(modal().querySelector('input[placeholder="Qty"]'), '1');
  await click(button('Submit Request', modal()));
  assert.equal(callsOf('create_staff_transfer_request')[0]?.args.p_store_id, 'sa');
});

test('staff with no store are told to ask for one', async () => {
  await mount('staff1', fx => { fx.assignments['u-s1'] = []; });
  await click(button('New Transfer'));
  assert.ok(modal().textContent.includes('No store assigned'));
  await pickProduct('TFX Pillow (TFX-P)');
  await setValue(modal().querySelector('input[placeholder="Qty"]'), '1');
  await click(button('Submit Request', modal()));
  assert.ok(modal().textContent.includes('You are not assigned to a store yet.'), modal().textContent);
  assert.equal(callsOf('create_staff_transfer_request').length, 0);
});

// ── STOCK-9 ────────────────────────────────────────────────────────────────
test('a rejected transfer reads Rejected by, with the reason', async () => {
  await mount('owner');
  await expand('r-rej');
  assert.match(text(), /Rejected by TFX Owner on .+: TFX nothing to spare/);
  assert.doesNotMatch(text(), /Approved by TFX Owner/);
  await expand('r-transit');
  assert.match(text(), /Dispatched by TFX Owner on /, 'a dispatched transfer still says so');
  await expand('r-mine');
  assert.doesNotMatch(text(), /(Approved|Dispatched|Rejected) by/, 'a pending transfer has no decision line');
});

// ── STOCK-14 item 3 ────────────────────────────────────────────────────────
test('an Owner can cancel someone else\'s pending request, after a confirmation naming them', async () => {
  await mount('owner');
  const cancelBtn = rowOf('r-staff').querySelector('button[aria-label="Cancel request"]');
  assert.ok(cancelBtn, 'Cancel is offered on a staff member\'s pending request');
  confirmAnswer = false;
  await click(cancelBtn);
  assert.equal(confirms.at(-1), "Cancel TFX Staff Two's pending transfer request? It cannot be reopened.");
  assert.equal(callsOf('cancel_transfer_request').length, 0, 'saying no cancels nothing');
  confirmAnswer = true;
  await click(rowOf('r-staff').querySelector('button[aria-label="Cancel request"]'));
  assert.deepEqual(callsOf('cancel_transfer_request').map(c => c.args.p_request_id), ['r-staff']);
  await click(rowOf('r-mine').querySelector('button[aria-label="Cancel request"]'));
  assert.equal(confirms.at(-1), 'Cancel this pending transfer request?', 'one\'s own request keeps the short question');
  assert.equal(rowOf('r-rej').querySelector('button[aria-label="Cancel request"]'), null, 'only pending requests');
});

test('staff see Cancel only on their own pending request', async () => {
  await mount('staff2');
  assert.ok(rowOf('r-staff').querySelector('button[aria-label="Cancel request"]'));
  assert.equal(rowOf('r-mine').querySelector('button[aria-label="Cancel request"]'), null);
});

// ── STOCK-14 item 2 ────────────────────────────────────────────────────────
test('an edit sends the note as typed, so an empty note clears it', async () => {
  await mount('owner');
  await click(button('Edit', rowOf('r-mine')));
  const noteField = modal().querySelector('input[placeholder="Optional note"]');
  assert.equal(noteField.value, 'TFX for the weekend');
  await setValue(noteField, '');
  await setValue(modal().querySelector('textarea[placeholder="Why is this transfer being edited?"]'), 'TFX not needed');
  await click(button('Save Changes', modal()));
  const sent = callsOf('edit_transfer_request');
  assert.equal(sent.length, 1);
  assert.equal(sent[0].args.p_note, '', 'the empty note is sent, not left out');
});

test('an edit that leaves the note alone sends it unchanged', async () => {
  await mount('owner');
  await click(button('Edit', rowOf('r-mine')));
  await setValue(modal().querySelector('textarea[placeholder="Why is this transfer being edited?"]'), 'TFX quantity');
  await click(button('Save Changes', modal()));
  assert.equal(callsOf('edit_transfer_request')[0].args.p_note, 'TFX for the weekend');
});

// ── STOCK-14 item 1, and where each line came from ─────────────────────────
test('Receive shows each line\'s source, asks a reason on a line that differs, and sends it', async () => {
  await mount('owner');
  await click(button('Receive', rowOf('r-transit')));
  assert.ok(modal().textContent.includes('From TFX WH 2 (5)'), 'the line sent from WH 2 says so');
  assert.ok(modal().textContent.includes('From TFX WH 1 (2)'));
  assert.equal(modal().querySelector('input[aria-label="TFX Pillow: reason"]'), null, 'no reason box while the counts match');
  await setValue(modal().querySelector('input[aria-label="TFX Pillow: received"]'), '4');
  const reason = modal().querySelector('input[aria-label="TFX Pillow: reason"]');
  assert.ok(reason, 'a reason box appears on the line that differs');
  await setValue(reason, 'TFX one box crushed');
  // the helper only fills in the counts; it saves nothing
  const fill = button('Fill approved', modal());
  assert.ok(fill, 'the helper says what it does');
  assert.match(fill.title, /approved quantity\. Nothing is saved until Confirm Receipt/);
  assert.equal(button('Confirm All Received', modal()), undefined);
  await click(fill);
  assert.equal(callsOf('receive_transfer').length, 0, 'filling in saves nothing');
  assert.equal(modal().querySelector('input[aria-label="TFX Pillow: received"]').value, '5');
  await setValue(modal().querySelector('input[aria-label="TFX Pillow: received"]'), '4');
  await setValue(modal().querySelector('textarea[placeholder="Explain the difference"]'), 'TFX one damaged');
  await click(button('Confirm Receipt', modal()));
  const sent = callsOf('receive_transfer');
  assert.equal(sent.length, 1);
  assert.deepEqual(sent[0].args.p_lines, [
    { line_id: 'l-t1', received_quantity: 4, reason: 'TFX one box crushed' },
    { line_id: 'l-t2', received_quantity: 2, reason: null },
  ]);
  assert.equal(sent[0].args.p_note, 'TFX one damaged');
});

// ── 510 (the Owner, 17 Nov 2026): extra typed at receipt waits ──────────────
test('510: Receive says extra above what was sent waits; Resolve says it is added first', async () => {
  await mount('owner', fx => { Object.assign(fx.lines.find(l => l.id === 'l-extra'), { extra_waiting_quantity: 2 }); });
  await click(button('Receive', rowOf('r-transit')));
  assert.ok(modal().textContent.includes('Any extra you type above what was sent is recorded, but waits until an Owner or Manager reviews'),
    modal().textContent);
  await setValue(modal().querySelector('input[aria-label="TFX Pillow: received"]'), '8');
  assert.ok(modal().textContent.includes('3 above what was sent: recorded now, added to stock only when an Owner or Manager accepts it.'),
    modal().textContent);
  await setValue(modal().querySelector('input[aria-label="TFX Pillow: received"]'), '4');
  assert.ok(!modal().textContent.includes('above what was sent:'), 'a shortfall says nothing about waiting');
});

test('510: Resolve says how many extra are not yet in stock', async () => {
  await mount('owner', fx => { Object.assign(fx.lines.find(l => l.id === 'l-extra'), { extra_waiting_quantity: 2 }); });
  await click(button('Resolve', rowOf('r-disc')));
  assert.ok(/2 extra not yet in stock: resolving adds them to .+ first \(Return excess and Correct destination then take them off again\)\./
    .test(modal().textContent), modal().textContent);
});

// ── STOCK-M2 ───────────────────────────────────────────────────────────────
const optionsOf = sel => [...sel.options].map(o => o.textContent);
const resolveSelects = () => [...modal().querySelectorAll('select')];

test('Resolve acts where each line came from', async () => {
  await mount('owner');
  await click(button('Resolve', rowOf('r-disc')));
  const [short, extra] = resolveSelects();
  assert.ok(modal().textContent.includes('From TFX WH 2 (5)'), modal().textContent);
  assert.ok(modal().textContent.includes('From TFX WH 1 (1), TFX WH 2 (1)'));
  assert.deepEqual(optionsOf(short), ['Accept missing as loss', 'Correct source stock at TFX WH 2', 'Correct destination stock',
    'Create linked inventory adjustment', 'Other / acknowledge (reason required)'], 'the source named is the line\'s, not the header\'s WH 1');
  assert.deepEqual(optionsOf(extra), ['Accept extra as surplus', 'Correct destination stock', 'Other / acknowledge (reason required)'],
    'a line from several places offers neither source option, and extra units no adjustment');
  assert.ok(modal().textContent.includes('Sent from several places: accept it, or record a stock adjustment at the right place.'));
  await setValue(short, 'correct_source');
  await click(button('Resolve & Complete', modal()));
  const sent = callsOf('resolve_transfer_discrepancy');
  assert.equal(sent.length, 1);
  assert.deepEqual(sent[0].args.p_resolutions, [
    { line_id: 'l-short', resolution: 'correct_source', reason: null },
    { line_id: 'l-extra', resolution: 'accept_surplus', reason: null },
  ]);
});

test('a line with no recorded source and no header source offers neither source option', async () => {
  await mount('owner', fx => {
    Object.assign(fx.requests.find(r => r.id === 'r-disc'), { source_type: null, source_id: null });
    fx.sources['l-short'] = [];
  });
  await click(button('Resolve', rowOf('r-disc')));
  assert.deepEqual(optionsOf(resolveSelects()[0]), ['Accept missing as loss', 'Correct destination stock',
    'Create linked inventory adjustment', 'Other / acknowledge (reason required)']);
  assert.ok(modal().textContent.includes('No source is recorded for this line'));
});

test('a line from before allocations uses the transfer\'s source, as the server does', async () => {
  await mount('owner', fx => { fx.sources['l-short'] = []; });
  await click(button('Resolve', rowOf('r-disc')));
  assert.ok(optionsOf(resolveSelects()[0]).includes('Correct source stock at TFX WH 1'));
});

test('a choice picked before the sources arrive, and no longer offered, must be chosen again', async () => {
  await mount('owner');
  backend.detailsDelay = 30;
  await act(async () => { rowOf('r-disc').querySelector('.btn-danger').dispatchEvent(new dom.window.MouseEvent('click', { bubbles: true })); });
  assert.equal(button('Resolve & Complete', modal()).disabled, true, 'Resolve & Complete waits for the sources');
  const extra = resolveSelects()[1];
  assert.ok(optionsOf(extra).includes('Return excess to source'), 'while loading, every option is offered');
  await act(async () => {
    Object.getOwnPropertyDescriptor(dom.window.HTMLSelectElement.prototype, 'value').set.call(extra, 'return_excess');
    extra.dispatchEvent(new dom.window.Event('change', { bubbles: true }));
  });
  await new Promise(r => setTimeout(r, 60)); await tick();
  assert.equal(button('Resolve & Complete', modal()).disabled, false, 'and is ready once they arrive');
  assert.ok(!optionsOf(resolveSelects()[1]).some(o => o.startsWith('Return excess')), 'the option is gone once the sources show two places');
  assert.equal(resolveSelects()[1].value, '', 'no other option is put in its place');
  assert.equal(optionsOf(resolveSelects()[1])[0], '— choose again —');
  assert.ok(modal().textContent.includes('That option is not available for this line. Choose again.'));
  // typing a reason does not bring a choice back
  await setValue(modal().querySelectorAll('input[placeholder="Reason (optional)"]')[1], 'TFX counted twice');
  assert.equal(resolveSelects()[1].value, '');
  await click(button('Resolve & Complete', modal()));
  assert.equal(callsOf('resolve_transfer_discrepancy').length, 0, 'nothing is sent');
  assert.ok(modal().textContent.includes('Choose again for TFX Mat: that option is not available for this line.'), modal().textContent);
  // choosing again sends that choice, with the reason typed
  await setValue(resolveSelects()[1], 'accept_surplus');
  await click(button('Resolve & Complete', modal()));
  assert.deepEqual(callsOf('resolve_transfer_discrepancy')[0]?.args.p_resolutions[1],
    { line_id: 'l-extra', resolution: 'accept_surplus', reason: 'TFX counted twice' });
});

test('Fill approved fills the approved quantity, the one the mismatch check uses', async () => {
  // (in transit and approved are the same on every shipped line today; this
  // pins which one the page reads)
  await mount('owner', fx => { fx.lines.find(l => l.id === 'l-t1').in_transit_quantity = 6; });
  await click(button('Receive', rowOf('r-transit')));
  const qty = () => modal().querySelector('input[aria-label="TFX Pillow: received"]');
  assert.equal(qty().value, '5', 'the window opens at the approved quantity');
  assert.equal(modal().querySelector('input[aria-label="TFX Pillow: reason"]'), null, 'and shows no mismatch');
  await setValue(qty(), '2');
  await click(button('Fill approved', modal()));
  assert.equal(qty().value, '5');
  assert.equal(modal().querySelector('input[aria-label="TFX Pillow: reason"]'), null, 'no mismatch after filling in');
  assert.equal(modal().querySelector('textarea[placeholder="Explain the difference"]'), null);
});

// ── 452: no price at the destination store ─────────────────────────────────
const TAG = 'No price at this store — set one in Price List before selling';
const openSearch = async placeholder =>
  click([...modal().querySelectorAll('button')].find(b => b.textContent.trim().startsWith(placeholder)));
const chooseOption = async label =>
  click([...modal().querySelectorAll('div')].find(d => d.firstElementChild?.textContent === label && d.children.length <= 2));

test('452: New Transfer into a store lists a product with no price there, tagged, and sends it', async () => {
  await mount('owner');
  await click(button('New Transfer'));
  const [, from, to] = modal().querySelectorAll('select');
  await setValue(from, 'w1');
  await setValue(to, 'sa');
  assert.ok(modal().textContent.includes('A product with no price at the destination store can still be transferred, but it cannot be sold there until a price is set in Price List.'),
    modal().textContent);
  await openSearch('Search product name or SKU');
  assert.ok(modal().textContent.includes(`TFX Lamp (TFX-L) — ${TAG}`), 'the product with no price is listed, tagged');
  assert.ok(modal().textContent.includes('TFX Pillow (TFX-P)') && !modal().textContent.includes(`TFX Pillow (TFX-P) — ${TAG}`),
    'a priced product is listed without the tag');
  await chooseOption(`TFX Lamp (TFX-L) — ${TAG}`);
  assert.ok([...modal().querySelectorAll('button')].some(b => b.textContent.includes(`TFX Lamp (TFX-L) — ${TAG}`)), 'the tag stays once chosen');
  await setValue(modal().querySelector('input[placeholder="Qty"]'), '2');
  await click(button('Submit Request', modal()));
  const sent = callsOf('create_transfer_request');
  assert.equal(sent.length, 1);
  assert.equal(sent[0].args.p_dest_id, 'sa');
  assert.deepEqual(sent[0].args.p_lines.map(l => [l.product_id, l.quantity]), [['p3', 2]]);
  assert.equal(modal(), undefined, 'the window closes');
});

test('452: a Staff request lists the product with no price at their store, tagged, and sends it', async () => {
  await mount('staff1');
  await click(button('New Transfer'));
  await openSearch('Search product name or SKU');
  assert.ok(modal().textContent.includes(`TFX Lamp (TFX-L) — ${TAG}`));
  await chooseOption(`TFX Lamp (TFX-L) — ${TAG}`);
  await setValue(modal().querySelector('input[placeholder="Qty"]'), '1');
  await click(button('Submit Request', modal()));
  const sent = callsOf('create_staff_transfer_request');
  assert.equal(sent.length, 1);
  assert.equal(sent[0].args.p_store_id, 'sa');
  assert.deepEqual(sent[0].args.p_lines.map(l => l.product_id), ['p3']);
});

test('452: a warehouse destination tags nothing', async () => {
  await mount('owner');
  await click(button('New Transfer'));
  await setValue(modal().querySelector('select'), 'warehouse_to_warehouse');
  const [, from, to] = modal().querySelectorAll('select');
  await setValue(from, 'w1');
  await setValue(to, 'w2');
  await openSearch('Search product name or SKU');
  assert.ok(modal().textContent.includes('TFX Lamp (TFX-L)'));
  assert.ok(!modal().textContent.includes(TAG), modal().textContent);
});

test('452: Edit lists the product with no price at the destination, tagged, and sends it', async () => {
  await mount('owner');
  await click(button('Edit', rowOf('r-mine')));
  assert.ok(!modal().textContent.includes(TAG), 'the priced line is not tagged');
  await click(button('Add Product', modal()));
  await openSearch('Search product name or SKU');
  assert.ok(modal().textContent.includes(`TFX Lamp (TFX-L) — ${TAG}`), modal().textContent);
  await chooseOption(`TFX Lamp (TFX-L) — ${TAG}`);
  const qty = [...modal().querySelectorAll('input[placeholder="Qty"]')].at(-1);
  await setValue(qty, '1');
  await setValue(modal().querySelector('textarea[placeholder="Why is this transfer being edited?"]'), 'TFX add a lamp');
  await click(button('Save Changes', modal()));
  const sent = callsOf('edit_transfer_request');
  assert.equal(sent.length, 1);
  assert.deepEqual(sent[0].args.p_lines.map(l => l.product_id), ['p1', 'p3']);
});

test('452: Review tags a requested line with no price at the destination, and Add Product lists such a product tagged', async () => {
  await mount('owner', fx => {
    fx.requests.push(req('r-np', { note: 'TFX a lamp for A' }));
    fx.lines.push(line('l-np', 'r-np', 'p3', { quantity: 1 }));
  });
  await click(button('Review', rowOf('r-np')));
  assert.ok(modal().textContent.includes(TAG), 'the requested line with no price at the store is tagged');
  await mount('owner');
  await click(button('Review', rowOf('r-mine')));
  assert.ok(!modal().textContent.includes(TAG), 'a priced requested line is not tagged');
  await click(button('Add Product', modal()));
  await openSearch('Search product to add');
  assert.ok(modal().textContent.includes(`TFX Lamp (TFX-L) — ${TAG}`), modal().textContent);
  assert.ok(!modal().textContent.includes(`TFX Mat (TFX-M) — ${TAG}`));
  await chooseOption(`TFX Lamp (TFX-L) — ${TAG}`);
  assert.deepEqual(callsOf('transfer_product_sourcing').map(c => c.args.p_product_id), ['p3'], 'its sources are looked up');
});

test('452: every page of the store prices is read', async () => {
  await mount('owner', fx => {
    const filler = Array.from({ length: 1200 }, (_, i) => ({ store_id: 'sx', product_id: `px${i}`, is_active: true, deleted_at: null }));
    fx.prices = [...filler, ...fx.prices];
  });
  assert.deepEqual(callsOf('store_product_prices').map(c => c.span), [[0, 999], [1000, 1999]]);
  await click(button('New Transfer'));
  const [, from, to] = modal().querySelectorAll('select');
  await setValue(from, 'w1');
  await setValue(to, 'sa');
  await openSearch('Search product name or SKU');
  assert.ok(!modal().textContent.includes(`TFX Pillow (TFX-P) — ${TAG}`), 'a price past the first thousand rows still counts');
  assert.ok(modal().textContent.includes(`TFX Lamp (TFX-L) — ${TAG}`));
});

const UNREAD = 'Store prices could not be read, so a product with no price at this store may not be marked. Refresh to try again.';
test('452: a failed price read is said in New Transfer, Edit and Review, and every product is still listed', async () => {
  await mount('owner', fx => { fx.failTables = ['store_product_prices']; });
  await click(button('New Transfer'));
  const [, from, to] = modal().querySelectorAll('select');
  await setValue(from, 'w1');
  await setValue(to, 'sa');
  assert.ok(modal().textContent.includes(UNREAD), modal().textContent);
  await openSearch('Search product name or SKU');
  assert.ok(modal().textContent.includes('TFX Lamp (TFX-L)') && modal().textContent.includes('TFX Pillow (TFX-P)'));
  assert.ok(!modal().textContent.includes(TAG));
  await click(button('Cancel', modal()));
  await click(button('New Transfer'));
  await setValue(modal().querySelector('select'), 'warehouse_to_warehouse');
  assert.ok(!modal().textContent.includes(UNREAD), 'a warehouse destination needs no store price');
  await click(button('Cancel', modal()));
  await click(button('Edit', rowOf('r-mine')));
  assert.ok(modal().textContent.includes(UNREAD), modal().textContent);
  await click(button('Cancel', modal()));
  await click(button('Review', rowOf('r-mine')));
  assert.ok(modal().textContent.includes(UNREAD), modal().textContent);
});

test('452: a failed reload keeps the tags last read, and says so until a read works', async () => {
  await mount('owner');
  backend.failTables.add('store_product_prices');
  await click(button('Refresh'));
  await click(button('New Transfer'));
  const [, from, to] = modal().querySelectorAll('select');
  await setValue(from, 'w1');
  await setValue(to, 'sa');
  assert.ok(modal().textContent.includes(UNREAD), modal().textContent);
  await openSearch('Search product name or SKU');
  assert.ok(modal().textContent.includes(`TFX Lamp (TFX-L) — ${TAG}`), 'the tag read before stays');
  assert.ok(!modal().textContent.includes(`TFX Pillow (TFX-P) — ${TAG}`));
  await click(button('Cancel', modal()));
  backend.failTables.delete('store_product_prices');
  await click(button('Refresh'));
  await click(button('New Transfer'));
  const [, from2, to2] = modal().querySelectorAll('select');
  await setValue(from2, 'w1');
  await setValue(to2, 'sa');
  assert.ok(!modal().textContent.includes(UNREAD), 'a read that works clears the notice');
});

// ── the owner, 4 Dec 2026: a line comes from the transfer's own "from" place first ──
// A store-to-store transfer from TFX Store A; the warehouses hold more of the product.
const ssReq = (o = {}) => req('r-ss', { transfer_type: 'store_to_store', source_type: 'store', source_id: 'sa', dest_type: 'store', dest_id: 'sb',
  requested_by: 'u-s1', ...o });
const srcRow = (lineId, type, id, name, available) => ({ line_id: lineId, product_id: 'p1', product_name: 'TFX Pillow', product_sku: 'TFX-P',
  requested: 1, approved: 1, source_type: type, source_id: id, source_name: name, on_hand: available, reserved: 0, available, allocated: 0 });
// The quantity box of one place in the review window's "Source allocation".
const allocBox = name => [...modal().querySelectorAll('input[type="number"]')]
  .find(i => i.parentElement?.firstElementChild?.firstElementChild?.textContent?.includes(name)) ?? assert.fail(`no allocation box for ${name}`);
const approvedBox = () => [...modal().querySelectorAll('label')].find(l => l.textContent === 'Approved')?.nextElementSibling ?? assert.fail('no Approved box');
const elsewhere = () => modal().querySelector('[data-testid="source-elsewhere"]');
const sentSources = () => callsOf('review_and_dispatch_transfer').map(c => c.args.p_lines.map(l => l.sources));

test('4 Dec 2026: Review fills a line from the transfer\'s own "from" place, though a warehouse has more, and sends it from there', async () => {
  await mount('owner', fx => {
    fx.requests.push(ssReq());
    fx.lines.push(line('l-ss', 'r-ss', 'p1', { quantity: 1 }));
    fx.sourcing = { 'r-ss': [srcRow('l-ss', 'warehouse', 'w1', 'TFX WH 1', 43), srcRow('l-ss', 'store', 'sa', 'TFX Store A', 5)] };
  });
  await click(button('Review', rowOf('r-ss')));
  assert.equal(allocBox('TFX Store A').value, '1', 'the "from" store is filled');
  assert.equal(allocBox('TFX WH 1').value, '', 'the warehouse with more is not');
  assert.ok(modal().textContent.includes('1 of 1 allocated'));
  assert.equal(elsewhere(), null, 'nothing comes from elsewhere, so no warning');
  assert.equal(modal().querySelectorAll('[data-from-place="yes"]').length, 1, 'one place is marked as the "from" place');
  assert.ok(modal().querySelector('[data-from-place="yes"]').textContent.includes('TFX Store A'));
  assert.ok(modal().textContent.includes('Automatic allocation uses the transfer’s “from” place first, then the locations with the largest Available quantity.'));
  await click(button('Approve & Dispatch', modal()));
  assert.deepEqual(sentSources(), [[[{ source_type: 'store', source_id: 'sa', quantity: 1 }]]]);
});

test('4 Dec 2026: when the "from" place has too few, the rest comes from the place with the most, and the window says so', async () => {
  await mount('owner', fx => {
    fx.requests.push(ssReq());
    fx.lines.push(line('l-ss', 'r-ss', 'p1', { quantity: 3 }));
    fx.sourcing = { 'r-ss': [srcRow('l-ss', 'warehouse', 'w2', 'TFX WH 2', 4), srcRow('l-ss', 'store', 'sa', 'TFX Store A', 1),
      srcRow('l-ss', 'warehouse', 'w1', 'TFX WH 1', 9)] };
  });
  await click(button('Review', rowOf('r-ss')));
  assert.equal(allocBox('TFX Store A').value, '1');
  assert.equal(allocBox('TFX WH 1').value, '2');
  assert.equal(allocBox('TFX WH 2').value, '');
  assert.ok(elsewhere()?.textContent.includes('2 come from TFX WH 1, not from TFX Store A, this transfer’s “from” place. TFX Store A has only 1 available.'),
    elsewhere()?.textContent);
  // Lowering the approved quantity fills it again, from the "from" place first: nothing from elsewhere now.
  await setValue(approvedBox(), '1');
  assert.equal(allocBox('TFX Store A').value, '1');
  assert.equal(allocBox('TFX WH 1').value, '');
  assert.equal(elsewhere(), null);
  await setValue(approvedBox(), '3');
  assert.ok(elsewhere()?.textContent.includes('2 come from TFX WH 1'));
  await click(button('Approve & Dispatch', modal()));
  assert.deepEqual(sentSources(), [[[{ source_type: 'store', source_id: 'sa', quantity: 1 }, { source_type: 'warehouse', source_id: 'w1', quantity: 2 }]]]);
});

test('4 Dec 2026: a line moved by hand to another place is sent from there, and the window says so', async () => {
  await mount('owner', fx => {
    fx.requests.push(ssReq());
    fx.lines.push(line('l-ss', 'r-ss', 'p1', { quantity: 1 }));
    fx.sourcing = { 'r-ss': [srcRow('l-ss', 'warehouse', 'w1', 'TFX WH 1', 43), srcRow('l-ss', 'store', 'sa', 'TFX Store A', 5)] };
  });
  await click(button('Review', rowOf('r-ss')));
  await setValue(allocBox('TFX Store A'), '0');
  await setValue(allocBox('TFX WH 1'), '1');
  const said = elsewhere()?.textContent ?? '';
  assert.ok(said.includes('1 comes from TFX WH 1, not from TFX Store A, this transfer’s “from” place.'), said);
  assert.ok(!said.includes('available'), 'the "from" place has enough, so no shortage is said');
  await click(button('Approve & Dispatch', modal()));
  assert.deepEqual(sentSources(), [[[{ source_type: 'warehouse', source_id: 'w1', quantity: 1 }]]]);
});

test('4 Dec 2026: a request with no "from" place still starts from the place with the most, with no warning', async () => {
  await mount('owner', fx => {
    fx.sourcing = { 'r-staff': [srcRow('l-staff', 'warehouse', 'w2', 'TFX WH 2', 3), srcRow('l-staff', 'warehouse', 'w1', 'TFX WH 1', 10)] };
  });
  await click(button('Review', rowOf('r-staff')));
  assert.equal(allocBox('TFX WH 1').value, '5');
  assert.equal(allocBox('TFX WH 2').value, '');
  assert.equal(elsewhere(), null);
  assert.equal(modal().querySelectorAll('[data-from-place="yes"]').length, 0);
});
