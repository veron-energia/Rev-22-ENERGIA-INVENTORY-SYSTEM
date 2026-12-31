// The Exchanges page against 408, rendered for real against a fake backend.
//
// The actual src/pages/ExchangesPage.tsx is bundled with esbuild and mounted in
// jsdom. Only the Supabase client and the auth context are stubbed: the client
// by a small in-memory backend that records every call. Every name, number and
// id below is invented.
//
// It checks that the page offers no Wallet method for an exchange's payment
// (SALES-EXTRAS-M1); that a whole-bundle exchange shows the server's preview
// (credit, replacement, what is due) before Confirm, takes exactly that amount
// by a normal method and no instalment, refuses a short payment and a swap the
// server refuses, and greys out a line of two bundles or one with an item
// already exchanged (SALES-EXTRAS-2, -4); and that the affiliate picker says
// the exchange keeps the original sale's affiliate when left empty (EXC-3);
// and that money entered on a payment row left without a method is refused
// rather than counted as received and then dropped.
//
// 568 (the Owner, 24 Dec 2026): a returned item counts for its price today,
// also when it was discounted or free (the server's exchange_credit_preview),
// so a swap at the same price asks for nothing; the page shows today's prices
// only. What is left to pay can be given a manual discount, up to all of it,
// with an internal reason: shown on the exchange for staff, its amount printed,
// the reason never. Without the preview nothing is valued or sent
// (SALES-EXTRAS-5). The replacement bundle picker offers only promotions on
// sale today (SALES-EXTRAS-9). Each new exchange starts empty, the list shows
// the exchange date, no "balance stays owed", and an instalment's method and
// months go with the exchange (SALES-EXTRAS-14). The exchange date runs from
// the 1st of this month (Singapore), never before the original sale, and the
// screen says the sale counts on it (the Owner, 9 Oct 2026, SALES-EXTRAS-M3).
//
// 455 (the Owner, 22 Oct 2026): Items returns plain lines and items of
// bundles together ("Both kinds, any mix"): the credit is pooled, the payload
// goes as p_kind 'items', more than a bundle holds, an item exchanged before
// and own beside third-party are refused before Confirm, and the confirmation
// lists every item. The Notes box prints and is sent; the exchange document
// prints a customer copy and an office copy (printA5Document) with the
// original and replacement invoice numbers, the returned and replacement
// rows, the note (escaped, line breaks kept) and who raised it, and the
// detail opens the replacement invoice. Print waits for the exchange's rows
// (and stays off when a read fails), the detail's buttons wrap, and the
// server's "Bundle component" reads as Items, the mode's name now.
//
// Run: node --test scripts/exchanges/tests/exchanges-page.test.mjs
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { fileURLToPath } from 'node:url';
import { build } from 'esbuild';
import { JSDOM } from 'jsdom';
import { displayDay } from '../../../src/lib/exchanges/rules.mjs';

const REPO = fileURLToPath(new URL('../../../', import.meta.url));

// ── the page, bundled ──────────────────────────────────────────────────────
const dom = new JSDOM('<!doctype html><html><body><div id="root"></div></body></html>', { url: 'https://exchanges.invalid', pretendToBeVisual: true });
for (const k of ['window', 'document', 'navigator', 'HTMLElement', 'HTMLInputElement', 'HTMLSelectElement', 'HTMLTextAreaElement', 'Element',
  'Node', 'Event', 'KeyboardEvent', 'MouseEvent', 'getComputedStyle', 'requestAnimationFrame', 'cancelAnimationFrame', 'MutationObserver']) {
  Object.defineProperty(globalThis, k, { value: dom.window[k], configurable: true, writable: true });
}
dom.window.confirm = () => true;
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
      export { default as ExchangesPage } from './src/pages/ExchangesPage';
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
    b.onResolve({ filter: /(^|\/)supabase$/ }, () => ({ path: 'supabase', namespace: 'stub' }));
    b.onResolve({ filter: /(^|\/)context\/AuthContext$/ }, () => ({ path: 'auth', namespace: 'stub' }));
    b.onLoad({ filter: /^supabase$/, namespace: 'stub' }, () => ({ loader: 'js', contents: `
      export const supabase = { from: (...a) => globalThis.__backend.client.from(...a), rpc: (...a) => globalThis.__backend.client.rpc(...a) };
      export async function fetchCustomersByIds(ids) {
        const want = new Set(ids.filter(Boolean));
        return globalThis.__backend.fx.customers.filter(c => want.has(c.id));
      }
      export function mergeCustomers(existing, extra) {
        const seen = new Set(existing.map(c => c.id));
        return [...existing, ...extra.filter(c => !seen.has(c.id))];
      }` }));
    b.onLoad({ filter: /^auth$/, namespace: 'stub' }, () => ({ loader: 'js',
      contents: 'export const useAuth = () => globalThis.__auth; export const AuthProvider = ({ children }) => children;' }));
  } }],
});
const { ExchangesPage, createRoot, act, React, ErrorBoundary } =
  await import('data:text/javascript;base64,' + Buffer.from(built.outputFiles[0].text).toString('base64'));

// ── fixture ────────────────────────────────────────────────────────────────
const BENEFIT = 'Bundle "XM Bundle Treat" includes vouchers, therapy or other benefits. A whole-bundle exchange swaps bundles of products only, because those cannot be taken back or issued here yet.';
function makeFixture() {
  return {
    stores: [{ id: 'st-1', name: 'XM Store', is_active: true, deleted_at: null }],
    customers: [{ id: 'c-buyer', full_name: 'Sam Buyer', phone: '+6591400201' }],
    products: [
      { id: 'p-a', name: 'XM A', sku: 'XMA', product_type: 'own', is_active: true, deleted_at: null },
      { id: 'p-b', name: 'XM B', sku: 'XMB', product_type: 'own', is_active: true, deleted_at: null },
      { id: 'p-c', name: 'XM C', sku: 'XMC', product_type: 'own', is_active: true, deleted_at: null },
      { id: 'p-t', name: 'XM Third', sku: 'XMT', product_type: 'third_party', is_active: true, deleted_at: null },
      // a service (495): on an invoice, but nothing to bring back or to give in its place
      { id: 'p-svc', name: 'XM Visit', sku: 'XMV', product_type: 'no_commission', is_active: true, deleted_at: null },
    ],
    prices: [
      { store_id: 'st-1', product_id: 'p-a', selling_price: 100, is_active: true },
      { store_id: 'st-1', product_id: 'p-b', selling_price: 100, is_active: true },
      { store_id: 'st-1', product_id: 'p-c', selling_price: 120, is_active: true },
      { store_id: 'st-1', product_id: 'p-t', selling_price: 80, is_active: true },
      { store_id: 'st-1', product_id: 'p-svc', selling_price: 50, is_active: true },
    ],
    inventory: [
      { store_id: 'st-1', product_id: 'p-a', current_qty: 50 },
      { store_id: 'st-1', product_id: 'p-b', current_qty: 50 },
      { store_id: 'st-1', product_id: 'p-c', current_qty: 50 },
      { store_id: 'st-1', product_id: 'p-t', current_qty: 50 },
    ],
    methods: [
      { id: 'm-cash', name: 'Cash', is_active: true, deleted_at: null, is_wallet_credit: false },
      { id: 'm-card', name: 'Card', is_active: true, deleted_at: null, is_wallet_credit: false },
      { id: 'm-w1', name: 'Redeem Products — Exchange Credit', is_active: true, deleted_at: null, is_wallet_credit: true },
      { id: 'm-w2', name: 'Wallet — Paid Credit', is_active: true, deleted_at: null, is_wallet_credit: true },
    ],
    promotions: [
      { id: 'pr-ab', name: 'XM Bundle AB', code: 'XMAB', fixed_price: 150, is_active: true, deleted_at: null },
      { id: 'pr-ccc', name: 'XM Bundle CCC', code: 'XMC3', fixed_price: 300, is_active: true, deleted_at: null },
      { id: 'pr-tr', name: 'XM Bundle Treat', code: 'XMTR', fixed_price: 90, is_active: true, deleted_at: null },
      { id: 'pr-old', name: 'XM Bundle Old', code: 'XMOLD', fixed_price: 90, is_active: true, deleted_at: null, end_date: '2026-10-01' },
      { id: 'pr-soon', name: 'XM Bundle Soon', code: 'XMSOON', fixed_price: 90, is_active: true, deleted_at: null, start_date: '2999-01-01' },
    ],
    invoices: [{ id: 'inv-1', invoice_no: 'INV-T-0001', customer_id: 'c-buyer', store_id: 'st-1', status: 'paid',
                 paid_at: '2026-10-08T03:00:00Z', is_exchange: false, exchange_id: null },
               // a walk-in sale: no customer
               { id: 'inv-2', invoice_no: 'INV-T-0002', customer_id: null, store_id: 'st-1', status: 'paid',
                 paid_at: '2026-10-08T03:00:00Z', is_exchange: false, exchange_id: null },
               // ex-1's replacement invoice
               { id: 'inv-x1', invoice_no: 'SG-XM-EX-INV-2026-00001', customer_id: 'c-buyer', store_id: 'st-1', status: 'paid',
                 paid_at: '2026-10-05T03:00:00Z', is_exchange: true, exchange_id: 'ex-1' }],
    items: [
      { id: 'li-a', invoice_id: 'inv-1', line_kind: 'product', product_id: 'p-a', quantity: 1, exchanged_at: null, component_exchanged: null },
      // bought at S$60 (a discount); S$100 today, which is what it counts for
      { id: 'li-b', invoice_id: 'inv-1', line_kind: 'product', product_id: 'p-b', quantity: 1, exchanged_at: null, component_exchanged: null },
      { id: 'li-w', invoice_id: 'inv-2', line_kind: 'product', product_id: 'p-a', quantity: 1, exchanged_at: null, component_exchanged: null },
      { id: 'li-ab', invoice_id: 'inv-1', line_kind: 'promotion', promotion_id: 'pr-ab', quantity: 1, exchanged_at: null, component_exchanged: null },
      { id: 'li-ab2', invoice_id: 'inv-1', line_kind: 'promotion', promotion_id: 'pr-ab', quantity: 2, exchanged_at: null, component_exchanged: null },
      { id: 'li-ab3', invoice_id: 'inv-1', line_kind: 'promotion', promotion_id: 'pr-ab', quantity: 1, exchanged_at: null,
        component_exchanged: [{ product_id: 'p-a', qty: 1, exchange_id: 'ex-old' }] },
      // a third-party product
      { id: 'li-t', invoice_id: 'inv-1', line_kind: 'product', product_id: 'p-t', quantity: 1, exchanged_at: null, component_exchanged: null },
      { id: 'li-svc', invoice_id: 'inv-1', line_kind: 'product', product_id: 'p-svc', quantity: 1, exchanged_at: null, component_exchanged: null },
    ],
    profiles: [
      { id: 'u-own', full_name: 'Owner One', role: 'owner', is_active: true },
      { id: 'u-c', full_name: 'Staff C', role: 'staff', is_active: true },
    ],
    exchanges: [
      // dated back by staff, and one from before exchange dates (saved 01:30 on 9 Oct in Singapore)
      { id: 'ex-1', exchange_no: 'EX-T-0001', customer_id: 'c-buyer', processing_store_id: 'st-1', exchange_date: '2026-10-05',
        created_at: '2026-10-08T03:00:00Z', returned_credit_total: 100, replacement_total: 120, topup_amount: 20, nonrefundable_amount: 0,
        original_invoice_id: 'inv-1', reason: 'Wrong size', notes: 'Box kept\n"fragile" <b>handle</b> & care',
        raised_by: 'u-c', created_by: 'u-own', exchange_invoice_id: 'inv-x1' },
      { id: 'ex-2', exchange_no: 'EX-T-0002', customer_id: 'c-buyer', processing_store_id: 'st-1', exchange_date: null,
        created_at: '2026-10-08T17:30:00Z', returned_credit_total: 100, replacement_total: 100, topup_amount: 0, nonrefundable_amount: 0 },
      // 568: a S$5 discount on S$20, and all S$20 of it
      { id: 'ex-3', exchange_no: 'EX-T-0003', customer_id: 'c-buyer', processing_store_id: 'st-1', exchange_date: '2026-10-06',
        created_at: '2026-10-06T03:00:00Z', returned_credit_total: 100, replacement_total: 120, topup_amount: 15, nonrefundable_amount: 0,
        manual_discount: 5, manual_discount_reason: 'Regular <b>customer</b>', original_invoice_id: 'inv-1', created_by: 'u-own', exchange_invoice_id: 'inv-x1' },
      { id: 'ex-4', exchange_no: 'EX-T-0004', customer_id: 'c-buyer', processing_store_id: 'st-1', exchange_date: '2026-10-07',
        created_at: '2026-10-07T03:00:00Z', returned_credit_total: 100, replacement_total: 120, topup_amount: 0, nonrefundable_amount: 0,
        manual_discount: 20, manual_discount_reason: 'Our mistake', original_invoice_id: 'inv-1', created_by: 'u-own', exchange_invoice_id: 'inv-x1' },
    ],
    exchangeItems: [
      { id: 'xi-1', exchange_id: 'ex-1', direction: 'returned', original_invoice_item_id: 'li-ab', product_id: 'p-a', quantity: 1, unit_price: 75, line_total: 75 },
      { id: 'xi-2', exchange_id: 'ex-1', direction: 'returned', original_invoice_item_id: 'li-a', product_id: 'p-b', quantity: 1, unit_price: 25, line_total: 25 },
      { id: 'xi-3', exchange_id: 'ex-1', direction: 'replacement', original_invoice_item_id: null, product_id: 'p-c', quantity: 1, unit_price: 120, line_total: 120 },
    ],
    exchangePayments: [{ id: 'xp-1', exchange_id: 'ex-1', payment_method_id: 'm-card', amount: 20, reference: 'R-77' }],
    // the same payment on the replacement invoice, where it can be corrected
    invoicePayments: [{ id: 'ip-1', invoice_id: 'inv-x1', payment_method_id: 'm-card', amount: 20, payment_reference: 'R-77', entry_kind: 'receipt', corrects_payment_id: null }],
  };
}
const fig = (todays, paid) => ({ todays, paid, credit: todays });
// exchange_credit_preview as 568 answers it, for the fixture's invoices
function creditPreview(invoiceId) {
  if (invoiceId === 'inv-2') return { lines: [{ invoice_item_id: 'li-w', line_kind: 'product', quantity: 1, ...fig(100, 100) }] };
  const bundle = (id, n) => ({ invoice_item_id: id, line_kind: 'promotion', quantity: n, ...fig(200 * n, 150 * n),
    components: ['p-a', 'p-b'].map(p => ({ product_id: p, quantity: n,
      options: Array.from({ length: n }, (_, i) => ({ quantity: i + 1, ...fig(100 * (i + 1), 75 * (i + 1)) })) })) });
  return { lines: [
    { invoice_item_id: 'li-a', line_kind: 'product', quantity: 1, ...fig(100, 100) },
    { invoice_item_id: 'li-b', line_kind: 'product', quantity: 1, ...fig(100, 60) },
    { invoice_item_id: 'li-t', line_kind: 'product', quantity: 1, ...fig(80, 80) },
    bundle('li-ab', 1), bundle('li-ab2', 2), bundle('li-ab3', 1),
  ] };
}
function createBackend(fx) {
  // quoteProblem / createFails: a refusal the server sends; gate holds the
  // exchange rows' read back; failTables answer a read with an error (455). 'table value' stands for the read that
  // asks for that value alone (570): it fails, or waits for hold['table value'].
  const b = { calls: [], fx, preview: {}, previewFails: false, quoteProblem: null, createFails: null, gate: null, failTables: new Set(), hold: {} };
  const rpcs = {
    my_assigned_store_id: () => null,
    my_assigned_stores: () => [],
    exchange_ineligibility_reason: () => '',
    exchange_original_context: () => ({ invoice_id: 'inv-1', invoice_no: 'INV-T-0001', invoice_date: '2026-10-08',
      customer: 'Sam Buyer', served_by: [], affiliate_id: 'ca-1', affiliate: 'Pat Referrer',
      affiliate_still_eligible: true, affiliate_inherited_id: 'ca-1' }),
    bundle_line_components: a => ['p-a', 'p-b'].map(p => ({ product_id: p, quantity: a.p_invoice_item_id === 'li-ab2' ? 2 : 1 })),
    store_commission_staff: () => [{ staff_id: 'u-c', staff_name: 'Staff C' }],
    exchange_credit_preview: a => {
      if (b.previewFails) throw new Error('function public.exchange_credit_preview does not exist');
      return creditPreview(a.p_original_invoice_id);
    },
    exchange_bundle_preview: a => b.quoteProblem ? { problem: b.quoteProblem } : a.p_new_promotion_id === 'pr-tr'
      ? { problem: BENEFIT }
      : { problem: null, credit: 250, todays_value: 250, paid: 200, replacement: 360, topup: 110, nonrefundable: 0,
          returned: [{ product_id: 'p-a', name: 'XM A', quantity: 1 }, { product_id: 'p-b', name: 'XM B', quantity: 1 }],
          replacement_items: [{ product_id: 'p-c', name: 'XM C', quantity: 3 }] },
    create_exchange_with_details: () => {
      if (b.createFails) throw new Error(b.createFails);
      return { success: true, id: 'ex-new', exchange_no: 'EXB-20261009-abc123' };
    },
  };
  const tables = {
    product_exchanges: fx.exchanges, products: fx.products, stores: fx.stores, payment_methods: fx.methods,
    store_product_prices: fx.prices, store_inventory: fx.inventory, promotions: fx.promotions,
    invoices: fx.invoices, invoice_items: fx.items, profiles: fx.profiles, customer_affiliates: [],
    product_exchange_items: fx.exchangeItems, product_exchange_payments: fx.exchangePayments, invoice_payments: fx.invoicePayments, customers: fx.customers,
  };
  class Query {
    constructor(kind, name, args) { Object.assign(this, { kind, name, args, filters: [], single: false, one: '' }); }
    select() { return this; }
    eq(c, v) { this.filters.push(r => r[c] === v); this.one = `${this.name} ${v}`; return this; }
    is(c, v) { this.filters.push(r => (r[c] ?? null) === v); return this; }
    in(c, vs) { this.filters.push(r => vs.includes(r[c])); return this; }
    order() { return this; }
    limit() { return this; }
    maybeSingle() { this.single = true; return this; }
    async exec() {
      b.calls.push({ kind: this.kind, name: this.name, args: this.args });
      await Promise.resolve();
      if (this.kind === 'rpc') {
        const fn = rpcs[this.name];
        if (!fn) return { data: null, error: { code: 'PGRST202', message: `unknown rpc ${this.name}` } };
        try { return { data: structuredClone(fn(this.args)), error: null }; }
        catch (e) { return { data: null, error: { message: String(e.message) } }; }
      }
      if (b.gate && this.name === 'product_exchange_items') await b.gate;
      if (b.hold[this.one]) await b.hold[this.one];
      if (b.failTables.has(this.name) || b.failTables.has(this.one)) return { data: null, error: { message: `could not read ${this.name}` } };
      const rows = (tables[this.name] ?? []).filter(r => this.filters.every(f => f(r)));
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
async function mount(change = null) {
  if (root) await act(async () => root.unmount());
  document.body.innerHTML = '<div id="root"></div>';
  const fixture = makeFixture(), failing = [];
  change?.(fixture, { add: table => failing.push(table) });
  backend = createBackend(fixture);
  for (const table of failing) backend.failTables.add(table);
  globalThis.__backend = backend; globalThis.__renderErrors = [];
  globalThis.__auth = { profile: { id: 'u-own', full_name: 'Owner One', role: 'owner', is_active: true } };
  root = createRoot(document.getElementById('root'));
  await act(async () => root.render(React.createElement(ErrorBoundary, null, React.createElement(ExchangesPage))));
  await tick();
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
const selectWithOption = text => [...modal().querySelectorAll('select')].find(s => [...s.options].some(o => o.textContent.includes(text)));
async function pickSearch(placeholder, label) {
  await click([...modal().querySelectorAll('button')].find(b => b.textContent.trim().startsWith(placeholder)));
  const opt = [...modal().querySelectorAll('div')].find(d => d.firstElementChild?.textContent === label && d.children.length <= 2);
  await click(opt);
}
const callsOf = name => backend.calls.filter(c => c.name === name);
after(async () => { if (root) await act(async () => root.unmount()); dom.window.close(); });

async function openOnInvoice() {
  await mount();
  await click(button('New Exchange'));
  await setValue(selectWithOption('XM Store'), 'st-1');
  await setValue(modal().querySelector('input[placeholder="Enter invoice number"]'), 'INV-T-0001');
  await click(button('Find', modal()));
}
const paymentSelects = () => [...modal().querySelectorAll('select')].filter(s => [...s.options].some(o => o.textContent === '— Method —'));
async function readyToConfirm() {
  await setValue(modal().querySelector('input[placeholder="Required"]'), 'Customer prefers the bigger bundle');
  const staff = [...modal().querySelectorAll('label')].find(l => l.textContent.trim() === 'Staff C');
  await click(staff.querySelector('input'));
}

// ── tests ──────────────────────────────────────────────────────────────────
test('495: a service on the invoice is not offered to return, nor as a replacement', async () => {
  await openOnInvoice();
  const box = [...modal().querySelectorAll('label')].filter(l => l.querySelector('input[type="checkbox"]')).map(l => l.textContent);
  assert.ok(box.some(l => l.includes('XM A')), `a product is offered: ${box}`);
  assert.ok(!box.some(l => l.includes('XM Visit')), `a service is not: ${box}`);
  // The replacement list, with its type open (nothing ticked yet) and then with
  // an own product and a third-party one ticked: a price is not enough.
  const replacements = async () => {
    await click([...modal().querySelectorAll('button')].find(b => b.textContent.trim().startsWith('Search product name or SKU')));
    const offered = [...modal().querySelectorAll('div')].filter(d => d.firstElementChild?.tagName === 'DIV' && d.firstElementChild.textContent.startsWith('XM '))
      .map(d => d.firstElementChild.textContent);
    await click([...modal().querySelectorAll('button')].find(b => b.textContent.trim().startsWith('Search product name or SKU')));
    return offered;
  };
  for (const tick of [null, 'XM A ×', 'XM Third ×']) {
    if (tick) await click([...modal().querySelectorAll('label')].find(l => l.textContent.includes(tick)).querySelector('input'));
    const offered = await replacements();
    assert.ok(offered.some(l => l.includes('XM C')), `the list reads (${tick}): ${offered}`);
    assert.ok(!offered.some(l => l.includes('XM Visit')), `no service as a replacement (${tick}): ${offered}`);
  }
});

test('a product exchange with a top-up offers no Wallet method, and keeps the instalment', async () => {
  await openOnInvoice();
  assert.deepEqual(globalThis.__renderErrors, []);
  const ret = [...modal().querySelectorAll('label')].find(l => l.textContent.includes('XM A × 1'));
  await click(ret.querySelector('input'));
  await pickSearch('Search product name or SKU', 'XM C — S$120.00 (stock 50)');
  assert.ok(text().includes('Additional payment (S$20.00 due)'), 'the top-up is due');
  await click(button('Add payment', modal()));
  const sel = paymentSelects()[0];
  const names = [...sel.options].map(o => o.textContent);
  assert.ok(names.includes('Cash') && names.includes('Card'), names.join('|'));
  assert.ok(!names.some(n => /^(Redeem Products|Wallet)/.test(n)), `a credit method is offered: ${names.join('|')}`);
  assert.ok(names.includes('Instalment'), 'product exchanges keep their instalment');
  assert.equal(sel.value, 'm-cash', 'the first payment defaults to a normal method');
});

test('money entered on a row with no method is refused, not counted and dropped', async () => {
  await openOnInvoice();
  const ret = [...modal().querySelectorAll('label')].find(l => l.textContent.includes('XM A × 1'));
  await click(ret.querySelector('input'));
  await pickSearch('Search product name or SKU', 'XM C — S$120.00 (stock 50)');
  await click(button('Add payment', modal()));
  await click(button('Add payment', modal()));
  const sels = paymentSelects();
  const amounts = [...modal().querySelectorAll('input[placeholder="Amount"]')];
  await setValue(amounts[0], '10');
  await setValue(sels[1], '');            // left on "— Method —"
  await setValue(amounts[1], '10');
  await readyToConfirm();
  await click(button('Complete Exchange'));
  assert.ok(text().includes('Choose a payment method for the S$10.00 entered, or remove that payment.'), text().slice(0, 600));
  assert.equal(document.querySelectorAll('.modal').length, 1, 'no confirmation opens');
  assert.equal(callsOf('create_exchange_with_details').length, 0);
  // with a method chosen it goes through, and both payments are sent
  await setValue(paymentSelects()[1], 'm-card');
  await click(button('Complete Exchange'));
  await setValue(modal().querySelector('input[placeholder="Owner One"]'), 'Owner One');
  await click(button('Confirm & Complete'));
  const sent = callsOf('create_exchange_with_details');
  assert.equal(sent.length, 1);
  assert.deepEqual(sent[0].args.p_payload.payments.map(p => [p.payment_method_id, p.amount]), [['m-cash', 10], ['m-card', 10]]);
});

test('a whole bundle shows the server\'s figures, and is paid exactly, now, by a normal method', async () => {
  await openOnInvoice();
  await click(button('Whole bundle', modal()));
  const lines = selectWithOption('XM Bundle AB × 1');
  const opt = id => [...lines.options].find(o => o.value === id);
  assert.ok(opt('li-ab2').disabled && opt('li-ab2').textContent.includes('2 bundles on this line: return its items under Items'));
  assert.ok(opt('li-ab3').disabled && opt('li-ab3').textContent.includes('an item was already exchanged on its own'));
  assert.ok(!opt('li-ab').disabled);
  await setValue(lines, 'li-ab');
  await pickSearch('Search bundle name, code or price', 'XM Bundle CCC — S$300.00');
  const asked = callsOf('exchange_bundle_preview').at(-1);
  assert.deepEqual(asked.args, { p_original_invoice_id: 'inv-1', p_processing_store_id: 'st-1',
    p_original_invoice_item_id: 'li-ab', p_new_promotion_id: 'pr-ccc' });
  for (const s of ["Returned bundle, today's priceS$250.00",
                   'The returned bundle counts for its own price today, also when it was discounted or free.',
                   "Replacement bundle, today's priceS$360.00",
                   'Additional charge (paid in full now)S$110.00', 'Back to stock: XM A ×1, XM B ×1', 'Out of stock: XM C ×3']) {
    assert.ok(text().includes(s), `missing: ${s}`);
  }
  assert.ok(!text().includes('what was paid') && !text().includes('the lower of the two'), 'only today\'s prices are shown');
  assert.ok(text().includes('Additional payment (S$110.00 due) — exactly this amount, now'));
  await click(button('Add payment', modal()));
  const sel = paymentSelects()[0];
  const names = [...sel.options].map(o => o.textContent);
  assert.ok(!names.some(n => /^(Redeem Products|Wallet)/.test(n)), `a credit method is offered: ${names.join('|')}`);
  assert.ok(!names.includes('Instalment'), 'a whole bundle is not paid by instalment');
  const amount = modal().querySelector('input[placeholder="Amount"]');
  assert.equal(amount.value, '110');
  await readyToConfirm();

  // short: refused on the page, nothing sent
  await setValue(amount, '100');
  await click(button('Complete Exchange'));
  assert.ok(text().includes('This exchange needs exactly S$110.00 paid now (S$100.00 entered).'), text().slice(0, 400));
  assert.equal(callsOf('create_exchange_with_details').length, 0);

  // exact: confirmed with the figures, and sent as entered
  await setValue(amount, '110');
  await click(button('Complete Exchange'));
  assert.ok(modal().textContent.includes('Credit S$250.00 · Replacement S$360.00 · S$110.00 paid now'), modal().textContent);
  await setValue(modal().querySelector('input[placeholder="Owner One"]'), 'Owner One');
  await click(button('Confirm & Complete'));
  const sent = callsOf('create_exchange_with_details');
  assert.equal(sent.length, 1);
  assert.equal(sent[0].args.p_kind, 'bundle');
  assert.deepEqual(sent[0].args.p_payload.payments, [{ payment_method_id: 'm-cash', amount: 110, reference: '' }]);
  assert.equal(sent[0].args.p_payload.manual_discount, 0);
  assert.equal(sent[0].args.p_payload.manual_discount_reason, null);
  assert.equal(sent[0].args.p_payload.new_promotion_id, 'pr-ccc');
  assert.deepEqual(sent[0].args.p_payload.affiliate, { mode: 'inherit' });
  assert.ok(alerts.at(-1).includes('EXB-20261009-abc123'));
});

test('a swap the server refuses is shown with its reason and never sent', async () => {
  await openOnInvoice();
  await click(button('Whole bundle', modal()));
  await setValue(selectWithOption('XM Bundle AB × 1'), 'li-ab');
  await pickSearch('Search bundle name, code or price', 'XM Bundle Treat — S$90.00');
  assert.ok(modal().querySelector('.alert-danger')?.textContent.includes(BENEFIT));
  assert.ok(!text().includes('Additional payment ('), 'no payment is asked for a refused swap');
  await readyToConfirm();
  await click(button('Complete Exchange'));
  assert.ok([...document.querySelectorAll('.alert-danger')].some(a => a.textContent.includes(BENEFIT)));
  assert.equal(document.querySelectorAll('.modal').length, 1, 'no confirmation opens');
  assert.equal(callsOf('create_exchange_with_details').length, 0);
});

test('the affiliate picker says the exchange keeps the original sale\'s affiliate when left empty', async () => {
  await openOnInvoice();
  assert.ok(text().includes("Left empty, this exchange keeps the original sale's affiliate (Pat Referrer)."), text().slice(-1500));
  assert.ok([...modal().querySelectorAll('button')].some(b => b.textContent.includes('Same as the original sale (Pat Referrer)')));
});

// ── 424 ────────────────────────────────────────────────────────────────────
const SG_TODAY = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Singapore', year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date());
const returnLine = async label => {
  const l = [...modal().querySelectorAll('label')].find(x => x.textContent.includes(label));
  assert.ok(l, `no line to return: ${label}`);
  await click(l.querySelector('input'));
};
// 455: an item of a bundle line, under Items
const bundleBlock = lineId => modal().querySelector(`.exchange-bundle-items[data-line="${lineId}"]`);
const itemRow = (lineId, name) => [...(bundleBlock(lineId)?.querySelectorAll('label') ?? [])].find(l => l.textContent.startsWith(`${name} (`));
const tickItem = async (lineId, name) => {
  const l = itemRow(lineId, name);
  assert.ok(l, `no item ${name} under ${lineId}`);
  await click(l.querySelector('input'));
};

test('568: a discounted item counts for its price today, and only the difference is paid', async () => {
  await openOnInvoice();
  const line = [...modal().querySelectorAll('label')].find(x => x.textContent.includes('XM B × 1'));
  assert.ok(line.textContent.includes('today S$100.00') && !line.textContent.includes('paid'), line.textContent);
  await returnLine('XM B × 1');
  await pickSearch('Search product name or SKU', 'XM C — S$120.00 (stock 50)');
  for (const t of ["Returned, today's priceS$100.00", "Replacement, today's priceS$120.00", 'Additional chargeS$20.00',
                   'Each returned item counts for its price today, also when it was discounted or free.',
                   'Additional payment (S$20.00 due)']) {
    assert.ok(text().includes(t), `missing: ${t}`);
  }
  assert.ok(!text().includes('S$60.00') && !text().includes('the lower of the two'), 'what was paid is not shown');
  await click(button('Add payment', modal()));
  assert.equal(modal().querySelector('input[placeholder="Amount"]').value, '20');
  await readyToConfirm();
  await click(button('Complete Exchange'));
  assert.ok(modal().textContent.includes('Credit S$100.00 · Replacement S$120.00 · S$20.00 paid now'), modal().textContent);
  await setValue(modal().querySelector('input[placeholder="Owner One"]'), 'Owner One');
  await click(button('Confirm & Complete'));
  const sent = callsOf('create_exchange_with_details');
  assert.equal(sent.length, 1);
  assert.deepEqual(sent[0].args.p_payload.returned, [{ invoice_item_id: 'li-b', quantity: 1 }]);
  assert.deepEqual(sent[0].args.p_payload.payments, [{ payment_method_id: 'm-cash', amount: 20, reference: '' }]);
  assert.equal(sent[0].args.p_payload.instalment, null);
  assert.equal(sent[0].args.p_payload.manual_discount, 0);
  assert.equal(sent[0].args.p_payload.manual_discount_reason, null);
  const asked = callsOf('exchange_credit_preview').at(-1);
  assert.deepEqual(asked.args, { p_original_invoice_id: 'inv-1', p_processing_store_id: 'st-1' });
});

test('568: one item of a bundle swapped for another at the same price: nothing to pay, no payment, no discount', async () => {
  await openOnInvoice();
  assert.ok(itemRow('li-ab', 'XM A').textContent.includes('today S$100.00'), itemRow('li-ab', 'XM A').textContent);
  await tickItem('li-ab', 'XM A');         // its share of what the bundle was paid is S$75
  await pickSearch('Search product name or SKU', 'XM B — S$100.00 (stock 50)');
  for (const t of ["Returned, today's priceS$100.00", "Replacement, today's priceS$100.00", 'Even exchangeS$0.00']) {
    assert.ok(text().includes(t), `missing: ${t}`);
  }
  assert.ok(!text().includes('Additional payment ('), 'no payment is asked');
  assert.ok(!text().includes('its share') && !text().includes('S$75.00'), 'the share of the bundle is not shown');
  assert.equal(modal().querySelector('#exchange-discount') === null, true, 'no discount where nothing is due');
  await readyToConfirm();
  await click(button('Complete Exchange'));
  assert.ok(modal().textContent.includes('Credit S$100.00 · Replacement S$100.00 · even exchange'), modal().textContent);
  await setValue(modal().querySelector('input[placeholder="Owner One"]'), 'Owner One');
  await click(button('Confirm & Complete'));
  const sent = callsOf('create_exchange_with_details');
  assert.equal(sent.length, 1, dangerText());
  assert.deepEqual(sent[0].args.p_payload.returned, [{ invoice_item_id: 'li-ab', product_id: 'p-a', quantity: 1 }]);
  assert.deepEqual(sent[0].args.p_payload.replacement, [{ product_id: 'p-b', quantity: 1 }]);
  assert.deepEqual(sent[0].args.p_payload.payments, []);
  assert.equal(sent[0].args.p_payload.manual_discount, 0);
});

// ── 568: the manual discount ───────────────────────────────────────────────
const discountInput = () => modal().querySelector('#exchange-discount');
const discountReasonInput = () => modal().querySelector('#exchange-discount-reason');
const labelOf = el => modal().querySelector(`label[for="${el.id}"]`)?.textContent;
const openWithCharge = async () => {       // XM A (S$100) for XM C (S$120): S$20 to pay
  await openOnInvoice();
  await returnLine('XM A × 1');
  await pickSearch('Search product name or SKU', 'XM C — S$120.00 (stock 50)');
};

test('568: part of the charge taken off: the rest is paid, and the discount goes with its reason', async () => {
  await openWithCharge();
  assert.equal(labelOf(discountInput()), 'Manual Discount (S$)');
  assert.equal(discountReasonInput() === null, true, 'no reason is asked before there is a discount');
  await setValue(discountInput(), '5');
  assert.equal(labelOf(discountReasonInput()), 'Manual discount reason *');
  assert.ok(text().includes('Kept on the record for staff. Never printed or sent to the customer.'));
  for (const t of ['Additional chargeS$20.00', 'Manual discount−S$5.00', 'To pay nowS$15.00', 'Additional payment (S$15.00 due)']) {
    assert.ok(text().includes(t), `missing: ${t}`);
  }
  await click(button('Add payment', modal()));
  assert.equal(modal().querySelector('input[placeholder="Amount"]').value, '15');
  assert.ok(text().includes('To pay after the discount: S$15.00'), text().slice(-900));
  await readyToConfirm();
  // no reason: refused here, nothing sent
  await click(button('Complete Exchange'));
  assert.ok(dangerText().includes('Give the internal reason for this manual discount.'), dangerText());
  assert.equal(document.querySelectorAll('.modal').length, 1, 'no confirmation opens');
  await setValue(discountReasonInput(), '  Regular customer ');
  await click(button('Complete Exchange'));
  assert.ok(modal().textContent.includes('Credit S$100.00 · Replacement S$120.00 · Manual discount −S$5.00 · S$15.00 paid now'), modal().textContent);
  await confirmAs();
  const sent = callsOf('create_exchange_with_details');
  assert.equal(sent.length, 1, dangerText());
  assert.equal(sent[0].args.p_payload.manual_discount, 5);
  assert.equal(sent[0].args.p_payload.manual_discount_reason, 'Regular customer');
  assert.deepEqual(sent[0].args.p_payload.payments, [{ payment_method_id: 'm-cash', amount: 15, reference: '' }]);
});

test('568: all of the charge taken off: nothing to pay, and a payment entered before is not sent', async () => {
  await openWithCharge();
  await click(button('Add payment', modal()));
  await setValue(discountInput(), '20');
  await setValue(discountReasonInput(), 'Our mistake');
  assert.ok(text().includes('To pay nowS$0.00'), 'nothing is left to pay');
  assert.ok(!text().includes('Additional payment ('), 'no payment is asked');
  await readyToConfirm();
  await click(button('Complete Exchange'));
  assert.ok(modal().textContent.includes('Manual discount −S$20.00 · nothing to pay'), modal().textContent);
  await confirmAs();
  const sent = callsOf('create_exchange_with_details');
  assert.equal(sent.length, 1, dangerText());
  assert.equal(sent[0].args.p_payload.manual_discount, 20);
  assert.equal(sent[0].args.p_payload.manual_discount_reason, 'Our mistake');
  assert.deepEqual(sent[0].args.p_payload.payments, []);
  assert.equal(sent[0].args.p_payload.instalment, null);
});

test('568: more than the charge, below zero or under a cent is refused; the payment must be what is left', async () => {
  await openWithCharge();
  await click(button('Add payment', modal()));               // S$20
  await readyToConfirm();
  const refused = async (amount, words) => {
    await setValue(discountInput(), amount);
    if (discountReasonInput()) await setValue(discountReasonInput(), 'Goodwill');
    await click(button('Complete Exchange'));
    assert.ok(dangerText().includes(words), `${amount}: ${dangerText()}`);
    assert.equal(document.querySelectorAll('.modal').length, 1, `${amount}: no confirmation opens`);
  };
  await refused('20.01', 'The manual discount (S$20.01) is more than the additional charge (S$20.00).');
  await refused('-1', 'The manual discount cannot be negative.');
  await refused('1.005', 'Enter the manual discount in dollars and cents.');
  // S$20 was entered before the discount
  await refused('5', 'Payments (S$20.00) are more than the S$15.00 due.');
  assert.equal(callsOf('create_exchange_with_details').length, 0);
});

test('568: a discount on a whole bundle; the exact payment is what is left', async () => {
  await openOnInvoice();
  await click(button('Whole bundle', modal()));
  await setValue(selectWithOption('XM Bundle AB × 1'), 'li-ab');
  await pickSearch('Search bundle name, code or price', 'XM Bundle CCC — S$300.00');
  await setValue(discountInput(), '10');
  await setValue(discountReasonInput(), 'Goodwill');
  for (const t of ['Additional charge (paid in full now)S$110.00', 'Manual discount−S$10.00', 'To pay nowS$100.00',
                   'Additional payment (S$100.00 due) — exactly this amount, now']) {
    assert.ok(text().includes(t), `missing: ${t}`);
  }
  await click(button('Add payment', modal()));
  await readyToConfirm();
  await click(button('Complete Exchange'));
  assert.ok(modal().textContent.includes('Credit S$250.00 · Replacement S$360.00 · Manual discount −S$10.00 · S$100.00 paid now'), modal().textContent);
  await confirmAs();
  const sent = callsOf('create_exchange_with_details');
  assert.equal(sent.length, 1, dangerText());
  assert.equal(sent[0].args.p_kind, 'bundle');
  assert.equal(sent[0].args.p_payload.manual_discount, 10);
  assert.equal(sent[0].args.p_payload.manual_discount_reason, 'Goodwill');
  assert.deepEqual(sent[0].args.p_payload.payments, [{ payment_method_id: 'm-cash', amount: 100, reference: '' }]);
});

test('568: the discount goes with its exchange: not to the other mode, nor to a swap with nothing due', async () => {
  await openWithCharge();
  await setValue(discountInput(), '5');
  await setValue(discountReasonInput(), 'Goodwill');
  await click(button('Whole bundle', modal()));
  await click(button('Items', modal()));
  await returnLine('XM A × 1');
  assert.equal(discountInput().value, '', 'a changed mode starts without a discount');
  await setValue(discountInput(), '5');
  await setValue(discountReasonInput(), 'Goodwill');
  // back to a same-price swap: the box goes, and nothing of it is sent
  await returnLine('XM B × 1');            // two items back (S$200) for one at S$120
  assert.equal(discountInput() === null, true, 'nothing is due, so there is no discount');
  await readyToConfirm();
  await click(button('Complete Exchange'));
  assert.ok(modal().textContent.includes('Credit S$200.00 · Replacement S$120.00 · S$80.00 unused (non-refundable)'), modal().textContent);
  await confirmAs();
  const sent = callsOf('create_exchange_with_details');
  assert.equal(sent.length, 1, dangerText());
  assert.equal(sent[0].args.p_payload.manual_discount, 0);
  assert.equal(sent[0].args.p_payload.manual_discount_reason, null);
});

test('568: the list, the detail and the print show the discount; its reason stays inside', async () => {
  await mount();
  const written = [];
  dom.window.open = () => ({ closed: false, document: { write: h => written.push(h), close() {} } });
  const row = no => [...document.querySelectorAll('tbody tr')].find(tr => tr.textContent.includes(no));
  assert.ok(row('EX-T-0003').textContent.includes('S$15.00after S$5.00 discount'), row('EX-T-0003').textContent);
  assert.ok(row('EX-T-0004').textContent.includes('—after S$20.00 discount'), row('EX-T-0004').textContent);
  assert.ok(!row('EX-T-0001').textContent.includes('discount'), 'an exchange without one says nothing of it');
  for (const [no, discount, left, reason] of [['EX-T-0003', '5.00', '15.00', 'Regular'], ['EX-T-0004', '20.00', '0.00', 'Our mistake']]) {
    await click(row(no).querySelector('button'));
    const t = modal().textContent;
    assert.ok(t.includes(`Manual discount−S$${discount}Internal reason: ${reason}`), t);
    assert.ok(t.includes(`Additional chargeS$${left}`), t);
    await click(button('Print', modal()));
    const doc = new JSDOM(written.at(-1)).window.document;
    for (const c of doc.querySelectorAll('.copy')) {
      assert.ok(c.textContent.includes(`Discount−S$${discount}`), c.textContent);
      assert.ok(c.textContent.includes(`Additional chargeS$${left}`), c.textContent);
      assert.ok(!c.textContent.includes('Even exchange'), 'a discounted charge is not an even exchange');
    }
    assert.ok(!written.at(-1).includes(reason) && !/internal reason/i.test(written.at(-1)), 'the reason is never printed');
    await click(button('Close', modal()));
  }
});

test('without the server\'s figures nothing is valued or sent', async () => {
  await mount();
  backend.previewFails = true;
  await click(button('New Exchange'));
  await setValue(selectWithOption('XM Store'), 'st-1');
  await setValue(modal().querySelector('input[placeholder="Enter invoice number"]'), 'INV-T-0001');
  await click(button('Find', modal()));
  await returnLine('XM A × 1');
  await pickSearch('Search product name or SKU', 'XM C — S$120.00 (stock 50)');
  await readyToConfirm();
  await click(button('Complete Exchange'));
  assert.ok([...document.querySelectorAll('.alert-danger')].some(a =>
    a.textContent.includes('What the returned items count for could not be worked out. Refresh the page and try again.')));
  assert.equal(document.querySelectorAll('.modal').length, 1, 'no confirmation opens');
  assert.equal(callsOf('create_exchange_with_details').length, 0);
});

test('an instalment sends its method and months for the replacement invoice; nothing is left owed', async () => {
  await openOnInvoice();
  await returnLine('XM A × 1');
  await pickSearch('Search product name or SKU', 'XM C — S$120.00 (stock 50)');
  await click(button('Add payment', modal()));
  await setValue(paymentSelects()[0], 'instalment');
  await click(modal().querySelector('button[aria-label="Actual payment method"]'));
  await click([...modal().querySelectorAll('[role="option"]')].find(o => o.textContent === 'Card'));
  await click([...modal().querySelectorAll('.instalment-months button')].find(b => b.textContent === '6'));
  assert.ok(!text().includes('Outstanding'), 'the wizard still shows an Outstanding line');
  assert.ok(!text().includes('stays owed'), 'the wizard still says a balance stays owed');
  await readyToConfirm();
  await click(button('Complete Exchange'));
  await setValue(modal().querySelector('input[placeholder="Owner One"]'), 'Owner One');
  await click(button('Confirm & Complete'));
  const sent = callsOf('create_exchange_with_details');
  assert.equal(sent.length, 1, text().slice(0, 600));
  assert.deepEqual(sent[0].args.p_payload.payments, [{ payment_method_id: 'm-card', amount: 20, reference: '' }]);
  assert.deepEqual(sent[0].args.p_payload.instalment, { method_id: 'm-card', months: 6 });
});

test('the next exchange starts empty: staff, affiliate, issuer and date', async () => {
  await openOnInvoice();
  await pickSearch('Who is issuing this exchange', 'Owner One');
  await setValue(modal().querySelector('input[type="date"]'), '2026-10-01');
  const staff = [...modal().querySelectorAll('label')].find(l => l.textContent.trim() === 'Staff C');
  await click(staff.querySelector('input'));
  await click(button('Cancel', modal()));
  assert.equal(document.querySelectorAll('.modal').length, 0);
  // a walk-in sale (no customer) used to keep the last exchange's date
  await click(button('New Exchange'));
  await setValue(selectWithOption('XM Store'), 'st-1');
  await setValue(modal().querySelector('input[placeholder="Enter invoice number"]'), 'INV-T-0002');
  await click(button('Find', modal()));
  assert.equal(modal().querySelector('input[type="date"]').value, SG_TODAY);
  assert.ok([...modal().querySelectorAll('button')].some(b => b.textContent.trim().startsWith('Who is issuing this exchange')),
    'Raised by kept the last exchange\'s choice');
  assert.ok(![...modal().querySelectorAll('.exchange-staff input')].some(i => i.checked), 'a staff member is still ticked');
});

test('the list and the export show the exchange date, else the Singapore day it was saved', async () => {
  await mount();
  const rows = [...document.querySelectorAll('tbody tr')].map(tr => tr.textContent);
  assert.ok(rows.some(t => t.includes('EX-T-0001') && t.includes('5 Oct 2026')), rows.join(' | '));
  assert.ok(rows.some(t => t.includes('EX-T-0002') && t.includes('9 Oct 2026')), rows.join(' | '));
});

test('only promotions on sale today are offered as the replacement bundle', async () => {
  await openOnInvoice();
  await click(button('Whole bundle', modal()));
  await setValue(selectWithOption('XM Bundle AB × 1'), 'li-ab');
  await click([...modal().querySelectorAll('button')].find(b => b.textContent.trim().startsWith('Search bundle name, code or price')));
  const offered = modal().textContent;
  assert.ok(offered.includes('XM Bundle CCC — S$300.00'));
  assert.ok(!offered.includes('XM Bundle Old'), 'an ended promotion is offered');
  assert.ok(!offered.includes('XM Bundle Soon'), 'a promotion that has not started is offered');
});

// ── 424: the day the sale counts on (the Owner, 9 Oct 2026) ───────────────
const FIRST = `${SG_TODAY.slice(0, 7)}-01`;
const PREV_MONTH_END = (() => { const d = new Date(`${FIRST}T00:00:00Z`); d.setUTCDate(0); return d.toISOString().slice(0, 10); })();
const dateInput = () => modal().querySelector('input[type="date"]');
const dangerText = () => [...document.querySelectorAll('.alert-danger')].map(a => a.textContent).join(' | ');

test('the exchange date runs from the 1st of this month, and the sale counts on it', async () => {
  await openOnInvoice();
  assert.equal(dateInput().min, FIRST);
  assert.equal(dateInput().max, SG_TODAY);
  for (const t of ['The replacement sale counts on this date in the sales reports, commission and Xero.',
                   'The earliest is the 1st of this month, so a month already sent to Xero never changes.',
                   'It cannot be before the original sale.']) {
    assert.ok(text().includes(t), `missing: ${t}`);
  }
  assert.ok(!text().includes('dated the day you save it'), 'the old wording is still shown');
  await returnLine('XM A × 1');
  await pickSearch('Search product name or SKU', 'XM C — S$120.00 (stock 50)');
  await click(button('Add payment', modal()));
  await readyToConfirm();
  // The month before: refused here, and never sent.
  await setValue(dateInput(), PREV_MONTH_END);
  await click(button('Complete Exchange'));
  assert.ok(dangerText().includes(`An exchange can be dated from the 1st of this month (${displayDay(FIRST)}) at the earliest. An earlier month may already be in Xero.`),
    dangerText());
  assert.equal(document.querySelectorAll('.modal').length, 1, 'no confirmation opens');
  // The 1st: taken, and the screen says the day it counts on.
  await setValue(dateInput(), FIRST);
  const backdated = FIRST < SG_TODAY;
  const counts = `This exchange counts on ${displayDay(FIRST)} in the sales reports, commission and Xero, not on the day you save it.`;
  if (backdated) assert.ok(text().includes(counts), `missing: ${counts}`);
  await click(button('Complete Exchange'));
  if (backdated) assert.ok(modal().textContent.includes(counts), 'the confirmation does not say the day it counts on');
  await setValue(modal().querySelector('input[placeholder="Owner One"]'), 'Owner One');
  await click(button('Confirm & Complete'));
  const sent = callsOf('create_exchange_with_details');
  assert.equal(sent.length, 1, dangerText());
  assert.equal(sent[0].args.p_payload.exchange_date, FIRST);
});

test('an exchange cannot be dated before the original sale', async () => {
  await mount();
  backend.fx.invoices[0].business_date = SG_TODAY;   // the sale was today
  await click(button('New Exchange'));
  await setValue(selectWithOption('XM Store'), 'st-1');
  await setValue(modal().querySelector('input[placeholder="Enter invoice number"]'), 'INV-T-0001');
  await click(button('Find', modal()));
  assert.equal(dateInput().min, SG_TODAY);
  if (FIRST < SG_TODAY) {
    await returnLine('XM A × 1');
    await pickSearch('Search product name or SKU', 'XM C — S$120.00 (stock 50)');
    await click(button('Add payment', modal()));
    await readyToConfirm();
    await setValue(dateInput(), FIRST);
    await click(button('Complete Exchange'));
    assert.ok(dangerText().includes(`An exchange cannot be dated before the original sale (${displayDay(SG_TODAY)}).`), dangerText());
    assert.equal(callsOf('create_exchange_with_details').length, 0);
  }
});

// ── 455 (the Owner, 22 Oct 2026): several items, any mix; the print; the note ─
const confirmAs = async () => {
  await setValue(modal().querySelector('input[placeholder="Owner One"]'), 'Owner One');
  await click(button('Confirm & Complete'));
};

test('a plain line and two items of a bundle go in one exchange, their credit pooled, with the note', async () => {
  await openOnInvoice();
  assert.ok(button('Items', modal()) && button('Whole bundle', modal()), 'Items and Whole bundle are the two modes');
  assert.ok(!button('Bundle component', modal()) && !button('Product', modal()), 'the old modes are gone');
  await returnLine('XM B × 1');            // paid S$60, S$100 today: counts S$100
  await tickItem('li-ab', 'XM A');         // S$100 today each
  await tickItem('li-ab', 'XM B');
  await pickSearch('Search product name or SKU', 'XM C — S$120.00 (stock 50)');
  for (const t of ["Returned, today's priceS$300.00", "Replacement, today's priceS$120.00",
                   'Unused value (non-refundable)S$180.00']) {
    assert.ok(text().includes(t), `missing: ${t}`);
  }
  assert.ok(!text().includes('Additional payment ('), 'nothing is due');
  const note = '  Box kept\nfor the customer  ';
  await setValue(modal().querySelector('textarea'), note);
  assert.ok(text().includes('Prints on both copies of the exchange'), 'the Notes box says that it prints');
  await readyToConfirm();
  await click(button('Complete Exchange'));
  const conf = modal().textContent;
  assert.ok(conf.includes('XM B × 1') && conf.includes('XM A × 1') && conf.includes('(item of XM Bundle AB)'), conf);
  assert.equal([...modal().querySelectorAll('div')].filter(d => d.firstElementChild?.tagName === 'STRONG' && d.textContent.includes('SKU:')).length, 3,
    'the confirmation lists the three items');
  assert.ok(conf.includes('Credit S$300.00 · Replacement S$120.00 · S$180.00 unused (non-refundable)'), conf);
  await confirmAs();
  const sent = callsOf('create_exchange_with_details');
  assert.equal(sent.length, 1, dangerText());
  assert.equal(sent[0].args.p_kind, 'items');
  assert.deepEqual(sent[0].args.p_payload.returned, [
    { invoice_item_id: 'li-b', quantity: 1 },
    { invoice_item_id: 'li-ab', product_id: 'p-a', quantity: 1 },
    { invoice_item_id: 'li-ab', product_id: 'p-b', quantity: 1 },
  ]);
  assert.deepEqual(sent[0].args.p_payload.replacement, [{ product_id: 'p-c', quantity: 1 }]);
  assert.deepEqual(sent[0].args.p_payload.payments, []);
  assert.equal(sent[0].args.p_payload.notes, 'Box kept\nfor the customer');
});

test('more of an item than its bundle holds is refused before Confirm; fewer counts for as many', async () => {
  await openOnInvoice();
  await tickItem('li-ab2', 'XM A');        // the line holds 2 (two bundles)
  const qty = bundleBlock('li-ab2').querySelector('input[type="number"]');
  assert.ok(qty, 'a line of two bundles asks how many');
  assert.equal(qty.value, '2', 'it starts at what the line holds');
  await pickSearch('Search product name or SKU', 'XM C — S$120.00 (stock 50)');
  await setValue(qty, '3');
  await readyToConfirm();
  await click(button('Complete Exchange'));
  assert.ok(dangerText().includes('The bundle holds 2 of XM A.'), dangerText());
  assert.equal(document.querySelectorAll('.modal').length, 1, 'no confirmation opens');
  await setValue(qty, '1');
  assert.ok(text().includes("Returned, today's priceS$100.00"), 'one of two counts for one');
  await click(button('Add payment', modal()));
  await click(button('Complete Exchange'));
  await confirmAs();
  const sent = callsOf('create_exchange_with_details');
  assert.equal(sent.length, 1, dangerText());
  assert.deepEqual(sent[0].args.p_payload.returned, [{ invoice_item_id: 'li-ab2', product_id: 'p-a', quantity: 1 }]);
  assert.deepEqual(sent[0].args.p_payload.payments, [{ payment_method_id: 'm-cash', amount: 20, reference: '' }]);
});

test('an item exchanged before stays off; own beside third-party is refused before Confirm', async () => {
  await openOnInvoice();
  const done = itemRow('li-ab3', 'XM A');
  assert.ok(done.querySelector('input').disabled && done.textContent.includes('(already exchanged)'), done.textContent);
  assert.ok(!itemRow('li-ab3', 'XM B').querySelector('input').disabled, 'the other item of that bundle can still be returned');
  await returnLine('XM Third × 1');
  await tickItem('li-ab', 'XM A');
  assert.ok(text().includes('Returned items must all be the same product type (own or third-party).'));
  await pickSearch('Search product name or SKU', 'XM C — S$120.00 (stock 50)');
  await readyToConfirm();
  await click(button('Complete Exchange'));
  assert.ok(dangerText().includes('All returned items must be the same product type (own or third-party).'), dangerText());
  assert.equal(callsOf('create_exchange_with_details').length, 0);
});

test('the exchange prints a customer copy and an office copy, and opens its replacement invoice', async () => {
  await mount();
  const written = [];
  const opened = [];
  dom.window.open = (...a) => { opened.push(a); return { closed: false, document: { write: h => written.push(h), close() {} } }; };
  const row = [...document.querySelectorAll('tbody tr')].find(tr => tr.textContent.includes('EX-T-0001'));
  await click(row.querySelector('button'));
  const m = modal();
  assert.ok(m.textContent.includes('Original invoice INV-T-0001'), m.textContent);
  assert.ok(m.textContent.includes('Notes') && m.textContent.includes('Box kept'), 'the note shows in the detail');
  const open = [...m.querySelectorAll('a')].find(a => a.textContent.includes('Open invoice'));
  assert.ok(open, 'an Open invoice button');
  assert.equal(open.getAttribute('href'), '/invoices?review=inv-x1');
  await click(button('Print', m));
  assert.equal(opened.length, 1);
  assert.equal(written.length, 1);
  const html = written[0];
  const doc = new JSDOM(html).window.document;
  const copies = [...doc.querySelectorAll('.copy')];
  assert.equal(copies.length, 2, 'two copies on the sheet');
  assert.deepEqual(copies.map(c => c.querySelector('.copytag').textContent), ['CUSTOMER COPY', 'OFFICE COPY']);
  assert.ok(doc.querySelector('.cut').textContent.includes('CUT HERE'));
  assert.ok(html.includes('size: A4 landscape'), 'the invoices\' A4 sheet');
  for (const c of copies) {
    const t = c.textContent;
    for (const s of ['EX-T-0001', 'Exchange', 'Replacement invoice: SG-XM-EX-INV-2026-00001', 'Original invoice: INV-T-0001',
                     'Exchange date: 5 Oct 2026', 'Processed at: XM Store', 'Sam Buyer', '+6591400201',
                     'Returned Items', 'Replacement Item', 'Returned value (credit)S$100.00', 'Replacement totalS$120.00',
                     'Additional chargeS$20.00', 'Card · R-77', 'Wrong size', 'NO FURTHER EXCHANGE IS ALLOWED ON THE RETURNED ITEMS']) {
      assert.ok(t.includes(s), `a copy is missing: ${s}`);
    }
    const returned = [...c.querySelectorAll('table')].find(tb => tb.textContent.includes('Returned Item'));
    assert.deepEqual([...returned.querySelectorAll('tbody tr')].map(tr => [...tr.cells].map(td => td.textContent)),
      [['XM A', '1', 'S$75.00'], ['XM B', '1', 'S$25.00']]);
    const repl = [...c.querySelectorAll('table')].find(tb => tb.querySelector('th')?.textContent === 'Replacement Item');
    assert.deepEqual([...repl.querySelectorAll('tbody tr')].map(tr => [...tr.cells].map(td => td.textContent.trim())),
      [['XM C', '1', 'S$120.00', 'S$120.00']]);
    assert.equal(c.querySelector('.signline.signed').textContent, 'Staff C', 'signed by who raised it');
    const notes = [...c.querySelectorAll('h2')].find(h => h.textContent === 'Notes').nextElementSibling;
    assert.equal(notes.innerHTML, 'Box kept<br>"fragile" &lt;b&gt;handle&lt;/b&gt; &amp; care', 'the note is escaped and keeps its line break');
  }
  assert.ok(!html.includes('<b>handle</b>'), 'the note\'s markup is never written as markup');
  await tick();
  assert.deepEqual(callsOf('record_document_printed').at(-1)?.args, { p_kind: 'exchange', p_record_id: 'ex-1' });
});

test('570: the copies list the payments as they stand on the replacement invoice', async () => {
  const printed = async change => {
    const written = [];
    dom.window.open = () => ({ closed: false, document: { write: h => written.push(h), close() {} } });
    await mount(change);
    await click([...document.querySelectorAll('tbody tr')].find(tr => tr.textContent.includes('EX-T-0001')).querySelector('button'));
    const print = button('Print', modal());
    if (!print || print.disabled) return 'Print is off';
    await click(print);
    const copies = [...new JSDOM(written[0]).window.document.querySelectorAll('.copy')].map(c => {
      const at = c.textContent.indexOf('Additional chargeS$20.00'), end = c.textContent.indexOf('Wrong size');
      return c.textContent.slice(at, end).replace(/\s+/g, ' ');
    });
    assert.equal(copies.length, 2); assert.equal(copies[0], copies[1], 'the same on both copies');
    return copies[0];
  };
  const [cash, card] = ['Cash', 'Card'];
  const reversal = { id: 'ip-r', invoice_id: 'inv-x1', payment_method_id: 'm-card', amount: 20, entry_kind: 'correction_reversal', corrects_payment_id: 'ip-1' };
  const part = (id, method, amount) => ({ id, invoice_id: 'inv-x1', payment_method_id: method, amount, entry_kind: 'correction_replacement', corrects_payment_id: 'ip-1' });
  const as_taken = await printed();
  assert.ok(as_taken.includes(`${card} · R-77S$20.00`), as_taken);
  // corrected on the invoice: S$12 in cash and S$8 by card, and no reference
  const split = await printed(fx => fx.invoicePayments.push(reversal, part('ip-2', 'm-cash', 12), part('ip-3', 'm-card', 8)));
  assert.ok(split.includes(`${cash}S$12.00`) && split.includes(`${card}S$8.00`), split);
  assert.ok(!split.includes('S$20.00S$20.00') && !split.includes('R-77'), `not the first payment as well: ${split}`);
  // it never was
  const removed = await printed(fx => fx.invoicePayments.push(reversal));
  assert.ok(!removed.includes(card) && !removed.includes(cash), removed);
  // a Manager of another store sees the exchange, not its invoice: what was taken at the exchange
  const elsewhere = await printed(fx => { fx.invoices = fx.invoices.filter(i => i.id !== 'inv-x1'); fx.invoicePayments = []; });
  assert.ok(elsewhere.includes(`${card} · R-77S$20.00`), elsewhere);
  // an exchange from before replacement invoices
  const early = await printed(fx => { fx.exchanges[0].exchange_invoice_id = null; });
  assert.ok(early.includes(`${card} · R-77S$20.00`), early);
  // a balance paid two days later, and a reading order that is not the order received
  const balance = await printed(fx => {
    fx.invoicePayments[0].created_at = '2026-10-08T07:00:00Z';
    fx.invoicePayments.unshift({ id: 'ip-9', invoice_id: 'inv-x1', payment_method_id: 'm-cash', amount: 7, effective_at: '2026-10-10T04:00:00Z', created_at: '2026-10-10T09:00:00Z', entry_kind: 'receipt' });
  });
  assert.ok(balance.indexOf(`${card} · R-77S$20.00`) > 0 && balance.indexOf(`${cash}S$7.00`) > balance.indexOf(`${card} · R-77S$20.00`), balance);
  for (const read of ['invoice_payments', 'product_exchange_payments', 'invoices inv-x1']) {
    assert.equal(await printed((fx, failing) => failing.add(read)), 'Print is off', `${read} could not be read`);
  }
});

test('570: two exchanges opened one after the other: the slow answers of the first do not reach the second', async () => {
  const written = [];
  dom.window.open = () => ({ closed: false, document: { write: h => written.push(h), close() {} } });
  await mount(fx => {
    fx.exchanges.find(e => e.id === 'ex-2').exchange_invoice_id = 'inv-x2';
    fx.invoices.push({ ...fx.invoices.find(i => i.id === 'inv-x1'), id: 'inv-x2' });
    fx.invoicePayments.push({ id: 'ip-8', invoice_id: 'inv-x2', payment_method_id: 'm-cash', amount: 33, entry_kind: 'receipt' });
  });
  let release; backend.hold['invoice_payments inv-x1'] = new Promise(r => { release = r; });
  const open = no => click([...document.querySelectorAll('tbody tr')].find(tr => tr.textContent.includes(no)).querySelector('button'));
  await open('EX-T-0001');
  assert.equal(button('Loading…', modal())?.disabled, true, 'the first waits for its payments');
  await open('EX-T-0002');
  await act(async () => { release(); }); await tick();
  assert.ok(modal().textContent.includes('EX-T-0002'), modal().textContent.slice(0, 80));
  await click(button('Print', modal()));
  assert.ok(written[0].includes('S$33.00') && !written[0].includes('R-77'), 'the copies carry the second one\'s payment only');
});

test('455: the server\'s "use Bundle component" is shown as Items, on the preview and at Confirm', async () => {
  await openOnInvoice();
  await click(button('Whole bundle', modal()));
  // a bundle with items chosen at the till: the page cannot grey it out first
  backend.quoteProblem = 'Items of this bundle were chosen at the till. A whole-bundle exchange cannot take back or hand over chosen items yet; use Bundle component.';
  const shown = 'Items of this bundle were chosen at the till. A whole-bundle exchange cannot take back or hand over chosen items yet; exchange item by item under Items instead.';
  await setValue(selectWithOption('XM Bundle AB × 1'), 'li-ab');
  await pickSearch('Search bundle name, code or price', 'XM Bundle CCC — S$300.00');
  assert.equal(modal().querySelector('.alert-danger')?.textContent.replace('⚠', ''), shown);
  await readyToConfirm();
  await click(button('Complete Exchange'));
  assert.ok([...document.querySelectorAll('.alert-danger')].filter(a => a.textContent.includes(shown)).length >= 2, 'refused at Confirm in the same words');
  assert.ok(!text().includes('Bundle component'));
  assert.equal(callsOf('create_exchange_with_details').length, 0);
});

test('455: another exchange landing before Confirm is refused in the page\'s words', async () => {
  await openOnInvoice();
  await click(button('Whole bundle', modal()));
  await setValue(selectWithOption('XM Bundle AB × 1'), 'li-ab');
  await pickSearch('Search bundle name, code or price', 'XM Bundle CCC — S$300.00');
  await click(button('Add payment', modal()));
  await readyToConfirm();
  await click(button('Complete Exchange'));
  backend.createFails = 'An item of this bundle was already exchanged on its own (EXC-T-0009), so the whole bundle can no longer be exchanged. Exchange its other items with Bundle component instead.';
  await setValue(modal().querySelector('input[placeholder="Owner One"]'), 'Owner One');
  await click(button('Confirm & Complete'));
  assert.equal(callsOf('create_exchange_with_details').length, 1);
  assert.ok(text().includes('(EXC-T-0009), so the whole bundle can no longer be exchanged. Exchange its other items under Items instead.'), text().slice(0, 600));
  assert.ok(!text().includes('Bundle component'));
});

test('455: Print waits for the exchange to be read; a failed read keeps it off; the footer wraps', async () => {
  await mount();
  const opened = [];
  dom.window.open = (...a) => { opened.push(a); return { closed: false, document: { write() {}, close() {} } }; };
  let release;
  backend.gate = new Promise(r => { release = r; });
  const row = no => [...document.querySelectorAll('tbody tr')].find(tr => tr.textContent.includes(no));
  await click(row('EX-T-0001').querySelector('button'));
  const waiting = [...modal().querySelectorAll('button')].find(b => b.textContent.includes('Loading…'));
  assert.ok(waiting?.disabled, 'Print is off while the rows are read');
  await click(waiting);
  assert.equal(opened.length, 0, 'nothing prints before the rows arrive');
  assert.equal(callsOf('record_document_printed').length, 0, 'and no print is logged');
  const actions = modal().querySelector('.modal-footer > div');
  assert.equal(actions.style.flexWrap, 'wrap', 'Open invoice, Print and Close wrap on a phone');
  assert.deepEqual([...actions.children].map(el => el.textContent.trim()), ['Open invoice', 'Loading…', 'Close']);
  release(); await tick();
  const ready = button('Print', modal());
  assert.ok(ready && !ready.disabled, 'Print once the rows, payments and names are in');
  await click(ready);
  assert.equal(opened.length, 1);
  await click(button('Close', modal()));

  backend.gate = null;
  backend.failTables.add('product_exchange_payments');
  await click(row('EX-T-0001').querySelector('button'));
  assert.ok(button('Print', modal())?.disabled, 'a payments read that failed keeps Print off');
  assert.ok(modal().textContent.includes('could not be read in full, so it cannot be printed'));
  await click(button('Print', modal()));
  assert.equal(opened.length, 1, 'still only the one print');
});
