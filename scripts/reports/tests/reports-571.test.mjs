// Reports opens with one request (571) and reads what a tab shows when the tab
// opens. On a database without report_core the page reads the same records by
// themselves and shows the same. The page's own code, on made-up figures.
//
//   node --test scripts/reports/tests/reports-571.test.mjs
process.env.TZ = 'America/Los_Angeles';   // far from Singapore, so a local date shows
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { setupDom, bundle, driver } from '../../ui/page-harness.mjs';
import { road } from '../../ui/road.mjs';
import { makeFixture } from '../preview/fixture.mjs';
import { createBackend } from '../preview/fake-backend.mjs';

// The time on the device, once a test has set it: at('11:20').
const RealDate = Date;
let clock = null;
globalThis.Date = class extends RealDate {
  constructor(...a) { super(...(a.length ? a : [clock ?? RealDate.now()])); }
  static now() { return clock ?? RealDate.now(); }
};
const at = time => { clock = RealDate.parse(`2026-12-25T${time}:00+08:00`); };

const dom = setupDom('https://energia.invalid/reports');
const mod = await bundle(`
  import React from 'react';
  export { default as ReportsPage } from './src/pages/ReportsPage';
  export { forgetAbsent } from './src/lib/partReads';
  export { MemoryRouter } from 'react-router-dom';
  export { createRoot } from 'react-dom/client';
  export { act } from 'react';
  export { React };`, { stubAuth: true });
const { React } = mod;
const d = driver(mod, dom);
const tick = () => d.tick(3);
after(async () => { await d.unmount(); dom.window.close(); });

const CORE = 'report_core';
const TIMEOUT = { code: '57014', message: 'canceling statement due to statement timeout' };
const REPORTS = ['report_affiliates', 'report_therapy', 'report_customer_sources', 'report_tiktok_settlement_summary', 'report_tiktok_settlement', 'report_sales_by_service_staff', 'report_pricing',
  'report_discounts', 'report_foc_lines', 'report_foc_summary', 'report_sales_reconciliation', 'report_tiktok_settlement_daily', 'report_tiktok_settlement_by_store', 'report_tiktok_qty_sold',
  'report_tiktok_orders_by_status', 'report_exchange_invoices', 'report_events', 'report_transfer_receipts', 'report_transfer_discrepancies', 'report_transfers_overdue', 'tiktok_settlement_totals'];

/** The page's made-up figures behind both kinds of database. */
async function made() {
  const fx = makeFixture();
  // Someone who bought and was deleted since: the customers table does not give them any more.
  fx.invoices.find(i => i.id === 'inv-05').customer_id = 'c-gone';
  const tables = { invoices: fx.invoices, stores: fx.stores, products: fx.products, commissions: fx.commissions, customers: fx.customers, warehouses: fx.warehouses,
    warehouse_inventory: fx.whInv, store_inventory: fx.stInv, invoice_items: fx.items, vouchers: fx.vouchers, promotions: fx.promotions, special_sales: fx.specialSales,
    rentals: fx.rentals, special_products: fx.specialProducts, profiles: fx.profiles, invoice_refunds: fx.refunds };
  const backend = createBackend(fx).client;
  const answers = {};
  // The reports themselves: what the page's preview answers for them.
  const rpc = { invoice_sales_ledger: () => fx.ledger };
  for (const name of REPORTS) rpc[name] = a => answers[`${name} ${JSON.stringify(a)}`] ?? assert.fail(`no figures for ${name}`);
  const learn = async (name, a) => { answers[`${name} ${JSON.stringify(a)}`] = (await backend.rpc(name, a)).data; };
  const byId = rows => [...rows].sort((a, b) => (a.id < b.id ? -1 : 1));
  const only = (columns, rows) => rows.map(r => Object.fromEntries(columns.split(',').map(c => [c, r[c] ?? null])));
  const views = { [CORE]: () => ({
    invoices: () => byId(tables.invoices.filter(i => !i.deleted_at)), stores: () => byId(tables.stores),
    items: () => only('id,product_id,special_product_id,quantity,line_total,line_discount,invoice_id,line_kind,voucher_id,promotion_id,topup_amount,line_voucher_id', byId(tables.invoice_items)),
    refunds: () => only('id,invoice_id,request_id,amount,credit_returned,outcome', byId(tables.invoice_refunds)),
    ledger: () => [...fx.ledger].sort((a, b) => (a.sales_date + a.event_id < b.sales_date + b.event_id ? -1 : 1)),
  }) };
  return { fx, tables, rpc, views, fail: {}, learn };
}

let db, base;
async function open({ role = 'owner', with571 = true, change } = {}) {
  mod.forgetAbsent();
  base = await made();
  if (!with571) base.views = {};
  change?.(base);
  db = road(base);
  // Each report's figures are looked up with the arguments the page sends.
  const { rpc } = db.client;
  db.client.rpc = (name, args) => {
    const q = rpc(name, args), then = q.then;
    if (REPORTS.includes(name)) q.then = (ok, no) => base.learn(name, args ?? {}).then(() => then(ok, no));
    return q;
  };
  globalThis.__supabase = db.client;
  globalThis.__auth = { profile: { id: 'u-1', full_name: 'Aria Made-Up', role } };
  await d.mount(React.createElement(mod.MemoryRouter, null, React.createElement(mod.ReportsPage)));
  return db;
}

// ── driving the page ───────────────────────────────────────────────────────
const text = () => document.body.textContent;
const headline = () => document.querySelector('.page-header p strong')?.textContent;
const alerts = () => [...document.querySelectorAll('[role="alert"]')].map(a => a.textContent);
const waitingFor = () => !!document.querySelector('.table-wrap .spin');
const rows = () => [...document.querySelectorAll('.table-wrap tbody tr')].map(r => [...r.querySelectorAll('td')].map(c => c.textContent)).filter(r => r.length > 1);
const chart = title => text().includes(title);
const exportOff = () => document.querySelector('.page-header button').disabled;
const refresh = () => d.click(d.button('Refresh'));
const setFrom = value => d.setValue(document.querySelectorAll('input[type="date"]')[0], value);
const settle = o => db.settle(tick, o);
/** The names asked for since the last look, one list per round. */
const asked = () => { const r = db.rounds.map(x => [...x].sort()); db.forget(); return r; };
async function choose(label) {
  const picker = document.querySelector('button[type="button"]');
  await d.click(picker);
  const list = [...document.querySelectorAll('div')].find(x => x.style.zIndex === '60');
  const option = [...list.children].find(x => x.firstElementChild?.textContent === label);
  assert.ok(option, `the picker offers "${label}"`);
  for (const type of ['mousedown', 'click']) await mod.act(async () => { option.dispatchEvent(new dom.window.MouseEvent(type, { bubbles: true })); });
  await tick();
}
const show = async label => { await choose(label); await settle(); };

// What each tab reads besides the invoice records, round by round, when it is the first one opened.
const READS = {
  'Sales by Store': [],
  'Top Products': [['products']],
  'Sales by Creator': [['profiles']],
  'Sales by Service Staff': [['report_sales_by_service_staff']],
  'Sales by Referrer': [['commissions'], ['customers']],
  Vouchers: [['vouchers']],
  Promotions: [['promotions']],
  'Specials & Rentals': [['rentals', 'special_products', 'special_sales']],
  Commission: [['commissions', 'report_affiliates'], ['customers']],
  Customers: [['customers']],
  'Stock Balance': [['products', 'store_inventory', 'warehouse_inventory', 'warehouses']],
  Pricing: [['report_pricing']],
  Affiliate: [['report_affiliates']],
  Therapy: [['report_therapy']],
  Discounts: [['report_discounts']],
  FOC: [['report_foc_lines', 'report_foc_summary']],
  Sources: [['report_customer_sources']],
  TikTok: [['report_tiktok_orders_by_status', 'report_tiktok_qty_sold', 'report_tiktok_settlement', 'report_tiktok_settlement_by_store', 'report_tiktok_settlement_daily',
    'report_tiktok_settlement_summary', 'tiktok_settlement_totals']],
  'Exchange Invoices': [['report_exchange_invoices']],
  Transfers: [['report_transfer_discrepancies', 'report_transfer_receipts', 'report_transfers_overdue']],
  'Sales Reconciliation': [['report_sales_reconciliation']],
  Events: [['report_events']],
};
const TABS = Object.keys(READS);
/** The receipts and refunds of the made-up ledger, added up here and not by the page. */
const received = (from = '') => `S$${(makeFixture().ledger.filter(e => e.sales_date >= from).reduce((sum, e) => sum + e.amount * 100, 0) / 100).toFixed(2)}`;
const ALL = received();
const OWN = ['invoice_items', 'invoice_refunds', 'invoice_sales_ledger', 'invoices', 'stores'];

// ── tests ──────────────────────────────────────────────────────────────────
test('the page opens with one request; a tab reads what it shows, once', async () => {
  assert.equal(ALL, 'S$1850.00');
  await open(); await settle();
  assert.deepEqual(asked(), [[CORE]], 'one request, one round');
  assert.equal(headline(), ALL);
  for (const label of TABS) {
    await open(); await settle(); db.forget();
    await show(label);
    assert.deepEqual(asked(), READS[label], label);
    assert.ok(!waitingFor(), `${label} is shown`);
    assert.deepEqual(alerts(), [], label);
    await show('Sales by Store'); await show(label);
    // The month's cards on the TikTok tab read their own figures whenever they come on screen, as before.
    assert.deepEqual(asked(), label === 'TikTok' ? [['tiktok_settlement_totals']] : [], `${label} is kept: going away and coming back asks for nothing`);
  }
});

test('nothing two tabs share is read twice', async () => {
  await open(); await settle(); db.forget();
  for (const label of TABS) await show(label);
  const all = asked().flat();
  // The buyers for Customers, and everybody the commissions name for the referrers' two tabs.
  const twice = all.filter((n, i) => all.indexOf(n) !== i);
  assert.deepEqual(twice, ['customers']);
  assert.equal(all.length, 34);
});

test('without the combined read the page makes its own reads and shows the same on every tab', async () => {
  const screens = {};
  for (const with571 of [true, false]) {
    await open({ with571 }); await settle();
    if (!with571) assert.deepEqual(asked(), [[CORE], OWN], 'asked in vain once, then the five reads side by side');
    for (const label of TABS) { await show(label); (screens[label] ??= []).push(text()); }
    if (!with571) {
      db.forget(); await refresh(); await settle();
      assert.deepEqual(asked().flat().filter(n => n === CORE || OWN.includes(n)).sort(), OWN, 'it is not asked for again');
    }
  }
  for (const label of TABS) assert.equal(screens[label][0], screens[label][1], label);
});

test('the period changes nothing that is read, except the open tab\'s own report', async () => {
  await open(); await settle(); db.forget();
  await setFrom('2026-09-01'); await settle();
  assert.deepEqual(asked(), [], 'the sales reports are counted from the records on the page');
  assert.equal(headline(), received('2026-09-01'));
  await show('Pricing');
  assert.deepEqual(asked(), [['report_pricing']]);
  await setFrom('2026-09-10'); await settle();
  assert.deepEqual(asked(), [['report_pricing']], 'only the report on screen');
  await show('Vouchers'); db.forget();
  await setFrom('2026-08-01'); await settle();
  assert.deepEqual(asked(), [], 'the list of vouchers does not follow the period');
  await show('Pricing');
  assert.deepEqual(asked(), [['report_pricing']], 'for the period now chosen');
});

test('Refresh reads the records and the open tab again; another tab when it opens', async () => {
  await open(); await settle(); await show('Vouchers'); await show('Promotions'); db.forget();
  db.tables.promotions[0].name = 'Promo Renamed'; db.tables.vouchers[0].name = 'Voucher Renamed';
  await refresh(); await settle();
  assert.deepEqual(asked(), [[CORE, 'promotions'].sort()]);
  assert.match(text(), /Promo Renamed/);
  await show('Vouchers');
  assert.deepEqual(asked(), [['vouchers']]);
  assert.match(text(), /Voucher Renamed/);
});

test('while a tab waits for its own list it shows the wheel, no table, no chart, and cannot be exported', async () => {
  for (const [label, last] of [['Top Products', 'products'], ['Sales by Referrer', 'customers'], ['Commission', 'customers'], ['Customers', 'customers'], ['Stock Balance', 'store_inventory'],
    ['FOC', 'report_foc_summary'], ['Specials & Rentals', 'rentals']]) {
    await open(); await settle();
    await choose(label);
    for (let n = 0; n < 3 && db.out().some(x => x !== last); n++) { for (const name of db.out().filter(x => x !== last)) db.answer(name); await tick(); }
    assert.deepEqual(db.out(), [last], `${label}: everything but ${last} is in`);
    assert.ok(waitingFor(), `${label} waits`);
    assert.ok(exportOff(), `${label}: no export of a part`);
    assert.ok(!chart('Top products by invoiced quantity') && !chart('Sales value by referrer'), `${label}: no chart of a part`);
    assert.equal(rows().length, 0, `${label}: no rows of a part`);
    assert.ok(!text().includes('Deleted'), `${label}: nobody and nothing is called deleted while the names are on their way`);
    await settle();
    assert.ok(!waitingFor() && !exportOff(), `${label} is shown`);
  }
});

test('a tab opened before the records are in reads its own list meanwhile, and shows both together', async () => {
  for (const first of [CORE, 'vouchers']) {
    await open(); await choose('Vouchers');
    assert.deepEqual(db.out().sort(), [CORE, 'vouchers'], 'side by side');
    db.answer(first); await tick();
    assert.ok(waitingFor() && rows().length === 0, `only ${first} is in: the tab waits`);
    await settle();
    assert.match(text(), /Voucher Facial/);
    assert.equal(db.sent.length, 2);
  }
  // Names are asked for once the records that name them are in.
  await open(); await choose('Customers');
  assert.deepEqual(db.out(), [CORE]);
  await settle();
  assert.deepEqual(db.sent.map(s => s.name), [CORE, 'customers']);
  assert.ok(rows().some(r => r[0] === 'Customer 02') && rows().some(r => r[0] === 'Deleted customer'), 'a buyer deleted since is still listed');
});

test('a list on its way is not asked for again when its tab is left and opened again', async () => {
  await open(); await settle(); db.forget();
  await choose('Pricing'); await choose('Vouchers'); await choose('Pricing'); await choose('Sales by Store'); await choose('Pricing');
  assert.deepEqual(db.sent.map(s => s.name), ['report_pricing', 'vouchers']);
  db.answer('vouchers'); await tick();
  assert.ok(waitingFor(), 'the answer for another tab does not end the wait');
  await settle();
  assert.ok(rows().length > 0);
  await show('Vouchers');
  assert.match(text(), /Voucher Facial/, 'the answer that came while its tab was closed is kept');
  assert.equal(db.sent.length, 2);
});

test('the answer for an older period, coming last, changes nothing', async () => {
  await open(); await settle(); await choose('FOC');
  await setFrom('2026-09-01'); await tick();
  assert.deepEqual(db.sent.filter(s => s.name === 'report_foc_lines').map(s => s.args.p_from), [null, '2026-09-01']);
  db.answer('report_foc_lines', { last: true }); db.answer('report_foc_summary', { last: true }); await tick();
  const shown = text();
  assert.ok(!waitingFor(), 'the period chosen last is shown');
  db.answer('report_foc_lines'); db.answer('report_foc_summary'); await tick();
  assert.equal(text(), shown);
  // Back to the first period: its answer was thrown away, so it is read again.
  await setFrom(''); await settle();
  assert.equal(db.sent.filter(s => s.name === 'report_foc_lines').length, 3);
});

test('a period chosen and taken back before its answer: the first figures stay, and nothing waits', async () => {
  for (const visit of [false, true]) {
    await open(); await settle(); await show('Pricing');
    const shown = text(); db.forget();
    await setFrom('2026-09-01'); await tick();
    assert.ok(waitingFor());
    if (visit) await choose('Sales by Store');
    await setFrom(''); await tick();
    if (visit) await choose('Pricing');
    assert.equal(text(), shown, 'the figures are here already');
    await settle();
    assert.equal(text(), shown, 'the answer nobody waits for any more changes nothing');
    assert.deepEqual(db.sent.map(s => s.name), ['report_pricing']);
    await setFrom('2026-09-01'); await settle();
    assert.ok(!waitingFor() && text() !== shown, 'chosen again, it is read again');
  }
});

test('Refresh pressed twice: the records of the older one, coming last, change nothing', async () => {
  await open(); await settle(); db.forget();
  await refresh(); await refresh();
  const invoice = db.tables.invoices.find(i => i.id === 'inv-01'), receipt = base.fx.ledger.find(e => e.invoice_id === 'inv-01');
  receipt.amount = 0;   // what the newer answer finds: 200 less
  db.answer(CORE, { last: true }); await tick();
  assert.equal(headline(), 'S$1650.00', 'the newer one');
  receipt.amount = 200; invoice.store_id = 'st-2';   // the older one, still as it was before
  db.answer(CORE); await tick();
  assert.equal(headline(), 'S$1650.00', 'the older one came last');
  assert.deepEqual(db.out(), []);
  assert.ok(!document.querySelector('.page-header .spin'), 'and nothing turns any more');
});

test('during Refresh the names are those of the new records, never of the ones before', async () => {
  await open(); await settle(); await show('Customers');
  base.fx.customers.push({ id: 'c-new', full_name: 'Customer New', phone: '+6500000099', date_of_birth: null, gender: null, gender_other: null, occupation: null });
  db.tables.invoices.find(i => i.id === 'inv-01').customer_id = 'c-new';
  db.forget(); await refresh();
  assert.deepEqual(db.out(), [CORE], 'the names wait for the new records');
  assert.ok(waitingFor());
  await settle();
  assert.deepEqual(asked(), [[CORE], ['customers']]);
  assert.ok(rows().some(r => r[0] === 'Customer New'));
  assert.equal(rows().filter(r => r[0] === 'Deleted customer').length, 1);
});

test('a list that cannot be read concerns its own tab: it says so, exports nothing, and Refresh tries again', async () => {
  const cases = { 'Top Products': 'products', 'Sales by Creator': 'profiles', 'Sales by Referrer': 'commissions', Vouchers: 'vouchers', Promotions: 'promotions', 'Specials & Rentals': 'rentals',
    Commission: 'customers', Customers: 'customers', 'Stock Balance': 'warehouse_inventory', Pricing: 'report_pricing', Discounts: 'report_discounts', FOC: 'report_foc_summary',
    'Sales Reconciliation': 'report_sales_reconciliation' };
  for (const [label, name] of Object.entries(cases)) {
    await open({ change: b => { b.fail[name] = `${name} is closed`; } }); await settle();
    assert.deepEqual(alerts(), [], 'the page itself is fine');
    await show(label);
    assert.deepEqual(alerts(), [`Reports could not be fully loaded: ${name} is closed`], label);
    assert.match(text(), /The complete report is unavailable\. Refresh to try again\./, label);
    assert.ok(exportOff() && !waitingFor() && rows().length === 0, `${label}: no export, no wheel, no rows`);
    assert.ok(!chart('Top products by invoiced quantity') && !chart('Sales value by referrer'), `${label}: no chart`);
    assert.equal(headline(), ALL, 'the invoice records are not concerned');
    await show('Sales by Store');
    assert.deepEqual(alerts(), [], 'nor is another tab'); assert.ok(rows().length > 0);
    await show(label);
    delete db.fail[name];
    await refresh(); await settle();
    assert.deepEqual(alerts(), [], label); assert.ok(rows().length > 0 && !exportOff(), `${label} is back`);
  }
});

test('invoice records that cannot be read are never shown in part, and are not asked for piece by piece', async () => {
  await open({ change: b => { b.fail[CORE] = TIMEOUT; } }); await settle();
  assert.equal(headline(), 'unavailable');
  assert.deepEqual(asked(), [[CORE]], 'a statement that ran out of time is not followed by five more');
  assert.deepEqual(alerts(), [`Reports could not be fully loaded: ${TIMEOUT.message}`]);
  assert.match(text(), /The complete report is unavailable/);
  await show('Customers');
  assert.deepEqual(asked(), [[CORE]], 'the records are asked for again, but no names: nobody is named yet');
  assert.ok(!waitingFor(), 'no wheel for ever');
  await show('Therapy');
  assert.ok(rows().length > 0, 'a report of its own still works');
  delete db.fail[CORE];
  await refresh(); await settle(); await show('Sales by Store');
  assert.equal(headline(), ALL); assert.deepEqual(alerts(), []);
  // One part of the answer refused: all or nothing.
  await open({ change: b => { const all = b.views[CORE]; b.views[CORE] = a => ({ ...all(a), refunds: () => { throw { code: '42501', message: 'permission denied for table invoice_refunds' }; } }); } });
  await settle();
  assert.equal(headline(), 'unavailable');
  assert.deepEqual(alerts(), ['Reports could not be fully loaded: permission denied for table invoice_refunds']);
  // Without 571 as well.
  await open({ with571: false, change: b => { b.fail.invoice_refunds = 'refunds are closed'; } }); await settle();
  assert.equal(headline(), 'unavailable');
  assert.deepEqual(alerts(), ['Reports could not be fully loaded: refunds are closed']);
});

test('a Refresh that fails keeps no old figure on screen, and a later one brings them back', async () => {
  await open(); await settle();
  db.fail[CORE] = TIMEOUT; await refresh(); await settle();
  assert.equal(headline(), 'unavailable'); assert.equal(rows().length, 0); assert.ok(exportOff());
  delete db.fail[CORE]; await refresh(); await settle();
  assert.equal(headline(), ALL); assert.ok(rows().length > 0);
});

test('Sales by Service Staff says its own error, as before', async () => {
  await open({ change: b => { b.fail.report_sales_by_service_staff = 'staff report is closed'; } }); await settle();
  await show('Sales by Service Staff');
  assert.match(text(), /staff report is closed/); assert.ok(!text().includes('Reports could not be fully loaded')); assert.ok(exportOff());
});

test('who may not see the reports sends nothing', async () => {
  for (const role of ['staff', 'inventory_manager', 'affiliate']) {
    await open({ role }); await settle();
    assert.deepEqual(db.sent, [], role);
    assert.match(text(), /Only Owners, Admins, and Managers can view reports\./);
  }
  for (const role of ['owner', 'admin', 'manager']) { await open({ role }); await settle(); assert.equal(headline(), ALL, role); }
});

test('more than a thousand records are read in full both ways', async () => {
  const many = b => {
    for (let i = 0; i < 1500; i++) {
      const id = `inv-x${String(i).padStart(5, '0')}`;
      b.tables.invoices.push({ ...b.tables.invoices[0], id, invoice_no: `INV-X-${i}`, customer_id: 'c-01' });
      b.tables.invoice_items.push({ ...b.tables.invoice_items[0], id: `${id}-l1`, invoice_id: id });
      b.fx.ledger.push({ invoice_id: id, event_id: `ev-x${String(i).padStart(5, '0')}`, sales_date: '2026-10-01', amount: 1, event_kind: 'receipt' });
    }
  };
  for (const with571 of [true, false]) {
    await open({ with571, change: many }); await settle();
    assert.equal(headline(), 'S$3350.00', with571 ? 'with report_core' : 'with the page\'s own reads');
  }
});

// ── one moment for the whole screen ────────────────────────────────────────
const card = name => [...document.querySelectorAll('.card')].find(c => c.firstElementChild?.textContent === name)?.lastElementChild.textContent;
const row = name => rows().find(r => r[0] === name);
/** What a tab's first opening asks for when the invoice records are read again with it. */
const withRecords = label => { const [first, ...names] = READS[label]; return label === 'Customers' ? [[CORE], first] : [[CORE, ...first].sort(), ...names]; };
/** What the shop did meanwhile: a receipt more. */
const sell = (amount, invoice_id = 'inv-08') => { base.fx.ledger.push({ invoice_id, event_id: `ev-new-${base.fx.ledger.length}`, sales_date: '2026-09-22', amount, event_kind: 'receipt' }); };

test('a list is read beside the records on screen while these are at most a minute old', async () => {
  for (const label of TABS) {
    at('11:00'); await open(); await settle(); db.forget();
    sell(50);
    at('11:01'); await show(label);
    assert.deepEqual(asked(), READS[label], label);
    assert.equal(headline(), ALL, 'the invoice records are as they were');
  }
  clock = null;
});

test('after more than a minute a tab that has to read something reads the records with it, all at once', async () => {
  for (const label of TABS.slice(1)) {
    at('11:00'); await open(); await settle(); db.forget();
    sell(50);
    at('11:02'); await show(label);
    assert.deepEqual(asked(), withRecords(label), `${label}: each once, the names after what names them`);
    assert.equal(headline(), 'S$1900.00', label);
    assert.ok(!waitingFor() && !exportOff(), `${label} is shown`);
    assert.deepEqual(alerts(), [], label);
    // What is here is not read again, however late it is looked at.
    sell(50);
    at('11:30'); await show('Sales by Store'); await show(label);
    assert.deepEqual(asked(), label === 'TikTok' ? [[CORE, ...READS.TikTok[0]].sort()] : [], label);
    assert.equal(headline(), label === 'TikTok' ? 'S$1950.00' : 'S$1900.00', label);
  }
  clock = null;
});

test('with the records the lists of the other tabs are of before: each is read again when its tab opens', async () => {
  at('11:00'); await open(); await settle(); await show('Vouchers'); await show('Sales by Referrer'); db.forget();
  at('11:02'); await show('Promotions');
  assert.deepEqual(asked(), withRecords('Promotions'));
  db.tables.vouchers[0].name = 'Voucher Renamed';
  await show('Vouchers'); await show('Sales by Referrer');
  assert.deepEqual(asked(), [['vouchers'], ['commissions'], ['customers']]);
  await show('Vouchers');
  assert.match(text(), /Voucher Renamed/);
  assert.deepEqual(asked(), []);
  clock = null;
});

test('Earned, Paid Out and the names beside them are of one moment, whatever tab was opened before', async () => {
  for (const before of [[], ['Sales by Referrer'], ['Affiliate'], ['Sales by Referrer', 'Affiliate']]) {
    at('11:00'); await open(); await settle();
    for (const label of before) await show(label);
    // Meanwhile Customer 06 earned 30 on a new receipt and was paid them; so was somebody who had never earned before, 25.
    const { fx } = base, report = fx.affiliates.find(a => a.customer_id === 'c-06'), paid = Number(report.paid);
    sell(100); report.paid = paid + 30;
    fx.customers.push({ id: 'c-new', full_name: 'Customer New', phone: '+6500000099' });
    db.tables.commissions.push({ id: 'cm-8', referrer_customer_id: 'c-06', invoice_id: 'inv-08', tier: 'tier1', status: 'paid', commission_amount: 30 },
      { id: 'cm-9', referrer_customer_id: 'c-new', invoice_id: 'inv-08', tier: 'tier2', status: 'paid', commission_amount: 25 });
    fx.affiliates.push({ ...report, customer_id: 'c-new', customer_name: 'Customer New', earned: 25, paid: 25, reversed: 0 });
    db.forget();
    at('11:02'); await show('Commission');
    if (before.length === 2) {
      // All it needs came with the other two at 11:00, and is shown as it was then.
      assert.deepEqual(asked(), []);
      assert.deepEqual([row('Customer 06').slice(1, 3), !!row('Customer New'), headline()], [['S$60.00', `S$${paid.toFixed(2)}`], false, ALL]);
      await refresh(); await settle();
    }
    assert.deepEqual(asked(), withRecords('Commission'), `after ${before}`);
    assert.deepEqual(row('Customer 06').slice(1, 3), ['S$90.00', `S$${(paid + 30).toFixed(2)}`], `after ${before}`);
    assert.deepEqual(row('Customer New'), ['Customer New', 'S$25.00', 'S$25.00', '—', '—', 'S$0.00', '—'], `after ${before}: known by name, nothing to recover`);
    assert.ok(!text().includes('Deleted customer'), `after ${before}`);
    assert.equal(headline(), 'S$1950.00', `after ${before}`);
    // The other two share what came with it.
    db.forget(); await show('Sales by Referrer'); await show('Affiliate'); await show('Commission');
    assert.deepEqual(asked(), [], `after ${before}`);
  }
  clock = null;
});

test('Stock Balance counts by the products of its own moment', async () => {
  at('11:00'); await open(); await settle(); await show('Top Products');
  sell(50);
  db.tables.products.push({ id: 'p-9', name: 'Product New', sku: 'N-1' });
  db.tables.warehouse_inventory.push({ id: 'wi-9', warehouse_id: 'wh-2', product_id: 'p-9', current_qty: 7 });
  at('11:02'); await show('Stock Balance');
  assert.deepEqual(rows().find(r => r[0].endsWith('Overflow Warehouse')).slice(1), ['Warehouse', '2', '12']);
  assert.equal(headline(), 'S$1900.00');
  clock = null;
});

test('Customers: a buyer merged into another one since the page opened is not a deleted customer', async () => {
  at('11:00'); await open(); await settle();
  const { fx } = base;
  for (const i of db.tables.invoices) if (i.customer_id === 'c-02') i.customer_id = 'c-03';
  fx.customers.splice(fx.customers.findIndex(c => c.id === 'c-02'), 1);
  at('11:02'); await show('Customers');
  assert.equal(rows().filter(r => r[0] === 'Deleted customer').length, 1, 'only the one deleted long ago');
  assert.ok(!row('Customer 02'));
  const total = rows().reduce((sum, r) => sum + Number(r.at(-1).replace('S$', '')) * 100, 0) / 100;
  assert.equal(`S$${total.toFixed(2)}`, card('Revenue'), 'and the table adds up to the card');
  clock = null;
});

test('the reconciliation belongs to the Revenue card above it, for a new period as well', async () => {
  at('11:00'); await open(); await settle();
  sell(50);
  at('11:02'); await show('Sales Reconciliation');
  assert.deepEqual([row('normal invoices').at(-1), card('Revenue')], ['S$1900.00', 'S$1900.00']);
  sell(25);
  at('11:04'); db.forget(); await setFrom('2026-09-01'); await settle();
  assert.deepEqual(asked(), withRecords('Sales Reconciliation'));
  const since = `S$${(Number(received('2026-09-01').slice(2)) + 75).toFixed(2)}`;
  assert.deepEqual([row('normal invoices').at(-1), card('Revenue')], [since, since]);
  clock = null;
});

test('Specials & Rentals: a late fee is in the table and in the Revenue card at the same time', async () => {
  for (const opened of [false, true]) {
    at('11:00'); await open(); await settle();
    if (opened) { await show('Specials & Rentals'); await show('Sales by Store'); await refresh(); await settle(); }
    db.forget();
    // The rental comes back late: 35, on an invoice of its own that is paid at once.
    Object.assign(db.tables.rentals.find(r => r.id === 'rn-3'), { status: 'returned', paid_at: '2026-09-13T02:00:00Z', returned_at: '2026-09-22T05:00:00Z', late_fee_total: 35 });
    sell(35);
    at('11:02'); await show('Specials & Rentals');
    assert.deepEqual(asked(), withRecords('Specials & Rentals'));
    assert.deepEqual([row('Special Device').at(-1), card('Revenue')], ['S$50.00', 'S$1885.00'], '15 before');
  }
  clock = null;
});

test('another period after more than a minute: the open tab\'s report and the records together; nothing for a tab counted from the records', async () => {
  at('11:00'); await open(); await settle(); await show('Pricing'); db.forget();
  sell(50);
  at('11:01'); await setFrom('2026-08-01'); await settle();
  assert.deepEqual(asked(), [['report_pricing']]);
  assert.equal(headline(), ALL);
  at('11:03'); await setFrom('2026-08-02'); await settle();
  assert.deepEqual(asked(), [[CORE, 'report_pricing']]);
  assert.equal(headline(), 'S$1900.00');
  sell(50);
  for (const label of ['Sales by Store', 'Vouchers', 'Therapy']) {
    at('11:04'); await show(label); db.forget();
    at('11:20'); await setFrom('2026-08-01'); await setFrom(''); await settle();
    assert.deepEqual(asked(), [], label);
    assert.equal(headline(), 'S$1900.00', label);
  }
  clock = null;
});

test('during Refresh Sales by Referrer waits with its chart as with its table: nobody is called deleted meanwhile', async () => {
  await open(); await settle(); await show('Sales by Referrer');
  assert.ok(chart('Sales value by referrer'));
  await refresh();
  assert.deepEqual(db.out().sort(), ['commissions', CORE]);
  db.answer('commissions'); await tick();
  assert.deepEqual(db.out(), [CORE]);
  assert.ok(waitingFor() && !chart('Sales value by referrer') && !text().includes('Deleted'));
  db.answer(CORE); await tick();
  assert.deepEqual(db.out(), ['customers']);
  assert.ok(waitingFor() && !chart('Sales value by referrer') && !text().includes('Deleted'));
  await settle();
  assert.ok(chart('Sales value by referrer') && !text().includes('Deleted'));
});

test('TikTok: the month\'s cards are of the same moment as the tables, and are read once', async () => {
  const all = [[CORE, ...READS.TikTok[0]].sort()], month = value => d.setValue(document.querySelector('.table-wrap select'), value);
  at('11:00'); await open(); await settle(); db.forget();
  at('11:02'); await show('TikTok');
  assert.deepEqual(asked(), all);
  at('11:03'); await month('11'); await settle();
  assert.deepEqual(asked(), [['report_tiktok_settlement_by_store', 'report_tiktok_settlement_daily', 'tiktok_settlement_totals']], 'within a minute: what belongs to the month');
  at('11:04'); await month('10'); await settle();
  assert.deepEqual(asked(), all, 'after more than a minute: everything');
  // Refresh beside the cards is the page's.
  await d.click(d.button('Refresh', document.querySelector('.table-wrap'))); await settle();
  assert.deepEqual(asked(), all);
  clock = null;
});

test('slow answers start nothing over again', async () => {
  // The records take two minutes; the names follow them.
  at('11:00'); await open(); await choose('Customers');
  at('11:02'); await settle();
  assert.deepEqual(asked(), [[CORE], ['customers']]);
  // A tab opened later reads all of it once, though its names come minutes after that.
  at('11:05'); await choose('Commission');
  at('11:08'); await settle();
  assert.deepEqual(asked(), withRecords('Commission'));
  assert.ok(rows().length > 0);
  // A tab that needed nothing, and then Refresh: the records once.
  at('11:20'); await choose('Sales by Store'); await refresh(); await settle();
  assert.deepEqual(asked(), [[CORE]]);
  await show('Vouchers');
  assert.deepEqual(asked(), [['vouchers']]);
  // A second tab goes with the records that the first one sent for.
  at('11:30'); await choose('Promotions'); await choose('Pricing'); await settle();
  assert.deepEqual(asked(), [['promotions', CORE, 'report_pricing']]);
  clock = null;
});

test('records that cannot be read again with a tab: it says so, keeps no figure of before, and asks once', async () => {
  at('11:00'); await open(); await settle(); db.forget();
  db.fail[CORE] = TIMEOUT;
  at('11:02'); await show('Vouchers');
  assert.deepEqual(asked(), withRecords('Vouchers'));
  assert.equal(headline(), 'unavailable'); assert.equal(rows().length, 0); assert.ok(exportOff() && !waitingFor());
  assert.deepEqual(alerts(), [`Reports could not be fully loaded: ${TIMEOUT.message}`]);
  // The next tab opened after a minute tries again.
  delete db.fail[CORE];
  at('11:04'); await show('Promotions');
  assert.deepEqual(asked(), withRecords('Promotions'));
  assert.equal(headline(), ALL); assert.deepEqual(alerts(), []); assert.ok(rows().length > 0);
  clock = null;
});

test('after records that could not be read, the next report chosen reads them again, at once and without Refresh', async () => {
  at('11:00'); await open(); await settle();
  db.fail[CORE] = TIMEOUT;
  at('11:02'); await show('Vouchers');
  assert.deepEqual([headline(), rows().length], ['unavailable', 0]);
  delete db.fail[CORE]; db.forget();
  await show('Sales by Store');
  assert.deepEqual(asked(), [[CORE]]);
  assert.equal(headline(), ALL); assert.deepEqual(alerts(), []); assert.ok(rows().length > 0 && !exportOff() && !waitingFor());
  await show('Therapy'); await show('Sales by Store');
  assert.deepEqual(asked(), READS.Therapy, 'they are here: not again');
  // While they are on their way another report goes with them; none adds a second reading.
  db.fail[CORE] = TIMEOUT; await refresh(); await settle(); delete db.fail[CORE]; db.forget();
  await choose('Vouchers'); await choose('Sales by Store'); await choose('Pricing'); await settle();
  assert.deepEqual(asked(), [[CORE, 'report_pricing', 'vouchers']]);
  assert.equal(headline(), ALL); assert.deepEqual(alerts(), []); assert.ok(rows().length > 0);
  clock = null;
});
