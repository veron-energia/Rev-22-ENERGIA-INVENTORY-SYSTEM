// The Dashboard opens with one round of requests (571): the Sales card, the
// tiles with the small cards, and one each for the figures that take the
// database longer. On a database without the combined reads it makes the reads
// it made before, and shows the same. The page's own code, on made-up figures.
//
//   node --test scripts/dashboard/tests/dashboard-571.test.mjs
process.env.TZ = 'America/Los_Angeles';   // far from Singapore, so a local date shows
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { setupDom, bundle, driver } from '../../ui/page-harness.mjs';
import { road } from '../../ui/road.mjs';

const dom = setupDom('https://energia.invalid/');
const mod = await bundle(`
  import React from 'react';
  export { default as DashboardPage } from './src/pages/DashboardPage';
  export { forgetAbsent } from './src/lib/partReads';
  export { MemoryRouter } from 'react-router-dom';
  export { createRoot } from 'react-dom/client';
  export { act } from 'react';
  export { React };`, { stubAuth: true });
const { React } = mod;
const d = driver(mod, dom);
const tick = () => d.tick(3);
after(async () => { await d.unmount(); dom.window.close(); });

const SALES = 'dashboard_sales_view', CARDS = 'dashboard_cards';
const TIMEOUT = { code: '57014', message: 'canceling statement due to statement timeout' };
const today = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Singapore' }).format(new Date());
const dayBefore = n => new Date(Date.parse(`${today}T00:00:00Z`) - n * 86400000).toISOString().slice(0, 10);

/** Made-up figures, the same behind the combined reads and behind the reads from before. */
function made() {
  const tables = {
    products: [{ id: 'p-1', name: 'Made-up Soap', sku: 'MS-1', deleted_at: null }, { id: 'p-2', name: 'Made-up Gloves', sku: 'MG-1', deleted_at: '2026-01-01' }],
    warehouses: [{ id: 'w-1', name: 'Made-up Warehouse', deleted_at: null }],
    stores: [{ id: 's-1', name: 'Made-up North', deleted_at: null }, { id: 's-2', name: 'Made-up South', deleted_at: null }, { id: 's-3', name: 'Made-up Closed', deleted_at: '2026-01-01' }],
    transfer_requests: [{ id: 't-1', status: 'pending' }, { id: 't-2', status: 'received' }],
    approval_requests: [{ id: 'a-1', request_type: 'adjustment', status: 'pending' }, { id: 'a-2', request_type: 'invoice_refund', status: 'pending' }, { id: 'a-3', request_type: 'other', status: 'pending' }, { id: 'a-4', request_type: 'adjustment', status: 'approved' }],
    rentals: [{ id: 'r-1', status: 'active', expected_return_date: dayBefore(1) }, { id: 'r-2', status: 'paid', expected_return_date: today }, { id: 'r-3', status: 'returned', expected_return_date: dayBefore(9) }],
    warehouse_inventory: [{ id: 'wi-1', warehouse_id: 'w-1', product_id: 'p-1', current_qty: 5, low_stock_threshold: 5 }, { id: 'wi-2', warehouse_id: 'w-1', product_id: 'p-2', current_qty: 9, low_stock_threshold: 5 }],
    store_inventory: [{ id: 'si-1', store_id: 's-1', product_id: 'p-2', current_qty: 0, low_stock_threshold: 2 }, { id: 'si-2', store_id: 's-gone', product_id: 'p-1', current_qty: 1, low_stock_threshold: 2 },
      { id: 'si-3', store_id: 's-1', product_id: 'p-1', current_qty: 0, low_stock_threshold: 0 }, { id: 'si-4', store_id: 's-1', product_id: 'p-gone', current_qty: 0, low_stock_threshold: 3 }],
  };
  const LABEL = { day: 'Today', week: 'This week', month: 'This month', custom: 'Custom' }, SUM = { day: 410, week: 2210, month: 9100, custom: 55 };
  const refuse = a => { if (a.p_to && a.p_from > a.p_to) throw { code: 'P0001', message: 'The end date cannot be before the start date' }; };
  const rpc = {
    dashboard_sales: a => { refuse(a); return { label: LABEL[a.p_period], sales: a.p_store_id ? SUM[a.p_period] / 2 : SUM[a.p_period], invoice_count: 3, items_sold: 4, discount_total: 10, average_invoice: 100, previous_sales: 100, change_percent: 3.1 }; },
    dashboard_sales_by_store: a => { refuse(a); return [{ store_id: 's-1', store_name: 'Made-up North', sales: SUM[a.p_period], invoice_count: 2 }, { store_id: 's-2', store_name: 'Made-up South', sales: 1, invoice_count: 1 }]; },
    dashboard_credit_spend: a => { refuse(a); return { credit_spent: 50, invoices: 2 }; },
    dashboard_credit_by_store: a => { refuse(a); return [{ store_id: 's-1', store_name: 'Made-up North', credit_spent: 30, invoices: 1 }, { store_id: 's-2', store_name: 'Made-up South', credit_spent: 20, invoices: 1 }]; },
    dashboard_summary: () => ({ blocked_commission: 12, therapy_awaiting: 7, therapy_deadline_warn: 0, discount_today: 0, unpaid_commission: 73.5, commission_deductions: 5.25, voucher_uses_month: 38 }),
    transfer_receipt_alerts: () => ({ awaiting_receipt: 2, overdue: 1, open_discrepancies: 0 }),
    report_customer_sources: () => [{ source_label: 'Made-up Walk-in', customers_count: 3, surveys_count: 1 }, { source_label: 'Made-up Friend', customers_count: 8, surveys_count: 0 }, { source_label: 'Made-up Nobody', customers_count: 0, surveys_count: 0 }],
    tiktok_negative_stock_alerts: () => [{ store_name: 'Made-up South', kind: 'product', item_name: 'Made-up Soap', current_qty: -1 }],
    dashboard_alerts_summary: () => ({ tiktok: { imported_orders: 9, unmatched_skus: 2 }, surveys: { customers_without_source: 4, customers_without_source_since: '2026-08-01' }, sales: { holding_benefits: 1, invoice_nos: ['INV-MADE-UP-1'] } }),
    report_foc_lines: a => { assert.deepEqual(a, { p_from: dayBefore(29), p_to: today, p_store_id: null }); return [{ store_id: 's-1', foc_value: 20, foc_reason: 'Made-up Gift — note' }, { store_id: 's-3', foc_value: 5.5, foc_reason: null }]; },
  };
  const count = (table, which) => () => tables[table].filter(which).length;
  const live = r => r.deleted_at === null;
  const low = (kind, shelves, places, at) => tables[shelves].filter(i => i.low_stock_threshold > 0 && i.current_qty <= i.low_stock_threshold)
    .flatMap(i => tables.products.filter(p => p.id === i.product_id).map(p => ({ kind, name: p.name, sku: p.sku, place: tables[places].find(x => x.id === i[at])?.name ?? null, current_qty: i.current_qty, low_stock_threshold: i.low_stock_threshold })));
  const views = {
    [SALES]: a => { const days = { p_period: a.p_period, p_from: a.p_from, p_to: a.p_to }; return { sales: () => rpc.dashboard_sales(a), by_store: () => rpc.dashboard_sales_by_store(days), credit: () => rpc.dashboard_credit_spend(a), credit_by_store: () => rpc.dashboard_credit_by_store(days) }; },
    [CARDS]: a => ({
      products_count: count('products', live), warehouses_count: count('warehouses', live), stores_count: count('stores', live),
      transfers_pending: count('transfer_requests', r => r.status === 'pending'),
      approvals_pending: count('approval_requests', r => ['invoice_refund', 'invoice_cancel', 'adjustment'].includes(r.request_type) && r.status === 'pending'),
      rentals: () => tables.rentals.filter(r => ['paid', 'active'].includes(r.status)),
      transfer_alerts: rpc.transfer_receipt_alerts, negative_stock: rpc.tiktok_negative_stock_alerts, summary: rpc.dashboard_summary, alerts: rpc.dashboard_alerts_summary,
      customer_sources: () => rpc.report_customer_sources({ p_from: null, p_to: null }), store_names: () => tables.stores.map(({ id, name }) => ({ id, name })),
      foc_lines: () => rpc.report_foc_lines({ p_from: a.p_foc_from, p_to: a.p_foc_to, p_store_id: null }),
      low_stock: () => [...low('warehouse', 'warehouse_inventory', 'warehouses', 'warehouse_id'), ...low('store', 'store_inventory', 'stores', 'store_id')],
    }),
  };
  return { tables, rpc, views, fail: {} };
}

let db;
async function open({ role = 'owner', with571 = true, change } = {}) {
  mod.forgetAbsent();
  const data = made();
  if (!with571) data.views = {};
  change?.(data);
  db = road(data);
  globalThis.__supabase = db.client;
  globalThis.__auth = { profile: { id: 'u-1', full_name: 'Aria Made-Up', role } };
  await d.mount(React.createElement(mod.MemoryRouter, null, React.createElement(mod.DashboardPage)));
  return db;
}
const seen = () => document.body.textContent;
const tile = label => [...document.querySelectorAll('.card div')].find(e => e.children.length === 0 && e.textContent.startsWith(label))?.previousElementSibling?.textContent;
const notice = () => document.querySelector('[data-testid="alerts-error"]')?.textContent ?? '';
const card = () => document.querySelector('[data-testid="sales-card"]').textContent;
const count = names => names.reduce((n, name) => ({ ...n, [name]: (n[name] ?? 0) + 1 }), {});
const parts = () => db.sent.filter(s => s.name === CARDS).map(s => s.args.p_parts);
const BEFORE = { dashboard_sales: 1, dashboard_sales_by_store: 1, dashboard_credit_spend: 1, dashboard_credit_by_store: 1, products: 2, warehouses: 2, stores: 3, transfer_requests: 1, approval_requests: 1,
  transfer_receipt_alerts: 1, tiktok_negative_stock_alerts: 1, warehouse_inventory: 1, store_inventory: 1, dashboard_alerts_summary: 1, report_foc_lines: 1, report_customer_sources: 1 };
const FOR_MANAGERS = { rentals: 1, dashboard_summary: 1 };

test('the page opens with four requests that go out together, and nothing after them', async () => {
  await open(); await db.settle(tick);
  assert.deepEqual(db.rounds, [[SALES, CARDS, CARDS, CARDS]]);
  assert.deepEqual(db.sent[0].args, { p_period: 'day', p_from: null, p_to: null, p_store_id: null });
  assert.deepEqual(parts(), [['products_count', 'warehouses_count', 'stores_count', 'transfers_pending', 'approvals_pending', 'transfer_alerts', 'negative_stock', 'low_stock', 'rentals'],
    ['summary'], ['alerts', 'foc_lines', 'store_names', 'customer_sources']]);
  for (const [label, value] of [["Today's sales (3 paid)", 'S$410'], ['Active products', '1'], ['Warehouses', '1'], ['Stores', '2'], ['Rentals out', '2'], ['Overdue rentals', '1'], ['Unpaid commission', 'S$73.50'], ['Voucher uses', '38']]) assert.equal(tile(label), value, label);
  for (const words of ['S$410.00', 'Settled from creditS$50.00', 'Awaiting receipt: 2', 'Overdue > 7 days: 1', 'Made-up Friend8 customers · 0 surveysMade-up Walk-in3 customers · 1 surveys', '3 requests waiting for review',
    'Low Stock Alerts3Made-up Soap 🏭 Made-up Warehouse5 / 5Made-up Gloves 🏪 Made-up North0 / 2Made-up Soap 🏪 1 / 2', 'FOC value (30 days)S$25.50Made-up North: S$20.00Made-up Closed: S$5.50Made-up Gift: 1×No reason: 1×',
    'Made-up Soap (product, Made-up South)-1', 'INV-MADE-UP-1']) assert.ok(seen().includes(words), `${words} in ${seen()}`);
  assert.equal(notice(), '');
});

test('a database without the combined reads: the reads from before, today\'s sales read once, the same page', async () => {
  await open(); await db.settle(tick);
  const same = seen();
  await open({ with571: false }); await db.settle(tick);
  assert.equal(seen(), same);
  const { [SALES]: sales, [CARDS]: cards, ...before } = count(db.sent.map(s => s.name));
  assert.deepEqual([sales, cards], [1, 3], 'all went out before the first answer said they are not there');
  assert.deepEqual(before, { ...BEFORE, ...FOR_MANAGERS });
  assert.equal(db.rounds.length, 2, 'asked for, and then everything side by side');
  db.forget();
  await d.click(d.button('This week')); await db.settle(tick);
  assert.deepEqual(db.rounds.map(r => [...r].sort()), [['dashboard_credit_by_store', 'dashboard_credit_spend', 'dashboard_sales', 'dashboard_sales_by_store']], 'what is not there is not asked for again');
});

for (const role of ['admin', 'manager', 'staff', 'inventory_manager']) {
  test(`${role}: the same page both ways, and no request for what only others see`, async () => {
    const looks = [], manages = ['admin', 'manager'].includes(role);
    for (const with571 of [true, false]) {
      await open({ role, with571 }); await db.settle(tick);
      looks.push(seen());
      if (with571) {
        assert.equal(db.sent.length, manages ? 4 : 3);
        assert.equal(parts().flat().some(p => p === 'summary' || p === 'rentals'), manages);
      } else assert.deepEqual(count(db.sent.map(s => s.name).filter(n => n !== SALES && n !== CARDS)), manages ? { ...BEFORE, ...FOR_MANAGERS } : BEFORE);
    }
    assert.equal(looks[0], looks[1]);
    assert.equal(looks[0].includes('Unpaid commission'), manages);
    assert.ok(looks[0].includes('Operations Alerts'));
  });
}

test('the answers in any order give the same page', async () => {
  await open(); await db.settle(tick);
  const same = seen();
  for (const with571 of [true, false]) {
    await open({ with571 }); await db.settle(tick, { backwards: true });
    assert.equal(seen(), same);
  }
});

test('nothing waits for the slow figures: each shows when it is in, and a figure still on its way is never 0', async () => {
  await open();
  for (const label of ["Today's sales", 'Active products', 'Warehouses', 'Stores', 'Rentals out', 'Overdue rentals', 'Unpaid commission', 'Voucher uses']) assert.equal(tile(label), '—', label);
  db.answer(CARDS); await tick();   // the tiles went out first of the three
  assert.deepEqual(['Active products', 'Stores', 'Rentals out'].map(tile), ['1', '2', '2']);
  assert.ok(seen().includes('Low Stock Alerts') && seen().includes('Pending Approvals') && !seen().includes('Operations Alerts'));
  assert.deepEqual(["Today's sales", 'Unpaid commission'].map(tile), ['—', '—'], 'still on their way');
  db.answer(SALES); await tick();
  assert.equal(tile("Today's sales (3 paid)"), 'S$410');
  db.answer(CARDS); await tick();
  assert.equal(tile('Unpaid commission'), 'S$73.50');
  assert.ok(!seen().includes('Operations Alerts'));
  db.answer(CARDS); await tick();
  assert.ok(seen().includes('Operations Alerts'));
  assert.deepEqual(db.out(), []);
});

// part: [the read it stands for, its label in the notice, words that are then missing]
const PARTS = {
  products_count: ['Active products'], warehouses_count: ['Warehouses'], stores_count: ['Stores'],
  transfers_pending: ['Pending approvals', 'waiting for review'], approvals_pending: ['Pending approvals', 'waiting for review'],
  rentals: ['Rentals'], transfer_alerts: ['Transfers', 'Awaiting receipt'], negative_stock: ['Negative TikTok stock', 'Negative TikTok Stock'], low_stock: ['Low stock', 'Low Stock Alerts'],
  summary: ['Summary cards', 'Blocked commission'], alerts: ['Operations alerts', 'Operations Alerts'], foc_lines: ['FOC', 'Made-up Gift'], store_names: ['FOC', 'Made-up Gift'], customer_sources: ['Customer sources', 'Made-up Friend'],
};
test('each part fails by itself: it is named with its reason, and everything else is there', async () => {
  await open(); await db.settle(tick);
  const whole = seen();
  for (const [part, [label, missing]] of Object.entries(PARTS)) {
    await open({ change: data => { const cards = data.views[CARDS]; data.views[CARDS] = a => ({ ...cards(a), [part]: () => { throw TIMEOUT; } }); } });
    await db.settle(tick);
    assert.equal(notice(), `Some of the Dashboard could not be loaded, so it may show less than there is. ${label}: ${TIMEOUT.message}. Refresh the page to try again.`, part);
    if (missing) assert.ok(whole.includes(missing) && !seen().includes(missing), `${part}: ${missing}`);
    if (part.endsWith('_count')) assert.equal(tile(label), '—', part);
    for (const other of ['Awaiting receipt', 'Low Stock Alerts', 'Operations Alerts', 'Made-up Friend', 'S$410.00']) if (other !== missing) assert.ok(seen().includes(other), `${part}: ${other}`);
  }
});

const OWN = { products_count: null, transfers_pending: 'transfer_requests', approvals_pending: 'approval_requests', rentals: 'rentals', transfer_alerts: 'transfer_receipt_alerts', negative_stock: 'tiktok_negative_stock_alerts',
  low_stock: 'warehouse_inventory', summary: 'dashboard_summary', alerts: 'dashboard_alerts_summary', foc_lines: 'report_foc_lines', customer_sources: 'report_customer_sources' };
test('a read that fails looks the same both ways', async () => {
  for (const [part, own] of Object.entries(OWN).filter(([, own]) => own)) {
    const looks = [];
    for (const with571 of [true, false]) {
      await open({ with571, change: data => {
        if (!with571) { data.fail[own] = TIMEOUT; return; }
        const cards = data.views[CARDS]; data.views[CARDS] = a => ({ ...cards(a), [part]: () => { throw TIMEOUT; } });
      } });
      await db.settle(tick);
      looks.push(seen());
    }
    assert.equal(looks[0], looks[1], part);
  }
});

test('a whole request that fails: what was in it is named, the rest is there, and nothing is asked for instead', async () => {
  await open({ change: data => { data.fail[CARDS] = { status: 500, error: TIMEOUT }; } });
  await db.settle(tick);
  assert.equal(db.sent.length, 4);
  for (const label of ['Active products', 'Warehouses', 'Stores', 'Pending approvals', 'Transfers', 'Negative TikTok stock', 'Low stock', 'Rentals', 'Summary cards', 'Operations alerts', 'FOC', 'Customer sources']) {
    assert.ok(notice().includes(`${label}: ${TIMEOUT.message}`), `${label} in ${notice()}`);
  }
  assert.deepEqual(["Today's sales", 'Active products', 'Stores', 'Unpaid commission'].map(tile), ['S$410', '—', '—', '—']);
});

test('the sales cannot be read: the card says why at once, and the tile\'s read is named too', async () => {
  for (const [how, why] of [['refused', TIMEOUT.message], ['lost', 'TypeError: Failed to fetch']]) {
    await open({ change: data => { if (how === 'refused') data.fail[SALES] = { status: 500, error: TIMEOUT }; } });
    if (how === 'lost') db.lose(SALES);
    await db.settle(tick);
    assert.ok(card().includes(`The sales figures could not be loaded: ${why}`), card());
    assert.ok(notice().includes(`Today's sales: ${why}`), notice());
    assert.equal(db.sent.filter(s => s.name === SALES).length, 1, 'asked once, not again by itself');
    assert.ok(seen().includes('Operations Alerts'));
  }
});

test('another part of the Sales card fails: the figures are there and the card names what is not, both ways', async () => {
  for (const [part, own, label] of [['by_store', 'dashboard_sales_by_store', 'Sales by store'], ['credit', 'dashboard_credit_spend', 'Settled from credit'], ['credit_by_store', 'dashboard_credit_by_store', 'Credit by store']]) {
    const looks = [];
    for (const with571 of [true, false]) {
      await open({ with571, change: data => {
        if (!with571) { data.fail[own] = TIMEOUT; return; }
        const view = data.views[SALES]; data.views[SALES] = a => ({ ...view(a), [part]: () => { throw TIMEOUT; } });
      } });
      await db.settle(tick);
      assert.ok(card().includes(`Not all of this period could be loaded: ${label}: ${TIMEOUT.message}`), card());
      assert.ok(card().includes('S$410.00'));
      looks.push(seen());
    }
    assert.equal(looks[0], looks[1], part);
  }
});

test('another period or store: one request; an answer that comes late never replaces a newer one', async () => {
  await open(); await db.settle(tick); db.forget();
  await d.click(d.button('This week'));
  await d.click(d.button('This month'));
  assert.deepEqual(db.out(), [SALES, SALES]);
  db.answer(SALES, { last: true }); await tick();
  assert.ok(card().includes('S$9,100.00'));
  db.answer(SALES); await tick();
  assert.ok(card().includes('This monthS$9,100.00') && !card().includes('S$2,210.00'), card());
  db.forget();
  await d.setValue(document.querySelector('[data-testid="sales-card"] select'), 's-1');
  await db.settle(tick);
  assert.deepEqual(db.sent.map(s => s.args), [{ p_period: 'month', p_from: null, p_to: null, p_store_id: 's-1' }]);
  assert.ok(card().includes('S$4,550.00'));
  assert.equal(tile("Today's sales (3 paid)"), 'S$410', 'the tile stays today, of all stores');
});

test('a period picked before today\'s figures are in: the tile still gets them, the card shows the period', async () => {
  await open();
  await d.click(d.button('This week'));
  assert.deepEqual(db.out(), [SALES, CARDS, CARDS, CARDS, SALES]);
  db.answer(SALES, { last: true }); await tick();
  assert.ok(card().includes('S$2,210.00'));
  assert.equal(tile("Today's sales"), '—');
  await db.settle(tick);
  assert.equal(tile("Today's sales (3 paid)"), 'S$410');
  assert.ok(card().includes('S$2,210.00') && !card().includes('S$410.00'));
});

test('a custom range: nothing is asked without a start, and a range that ends before it starts says so', async () => {
  for (const with571 of [true, false]) {
    await open({ with571 }); await db.settle(tick); db.forget();
    await d.click(d.button('Custom')); await db.settle(tick);
    assert.equal(db.sent.length, 0);
    const [from, to] = document.querySelectorAll('[data-testid="sales-card"] input[type="date"]');
    await d.setValue(from, '2026-12-10'); await db.settle(tick);
    assert.ok(card().includes('S$55.00'));
    await d.setValue(to, '2026-12-01'); await db.settle(tick);
    assert.ok(card().includes('The sales figures could not be loaded: The end date cannot be before the start date'), card());
  }
});

test('left before the answers are in (signed out): they change nothing and nothing more is asked', async () => {
  await open();
  await d.unmount();
  const sent = db.sent.length;
  await db.settle(tick);
  assert.equal(db.sent.length, sent);
  assert.equal(seen(), '');
  // Whoever opens it next asks for their own figures.
  await open({ role: 'staff' }); await db.settle(tick);
  assert.deepEqual(db.rounds, [[SALES, CARDS, CARDS]]);
});
