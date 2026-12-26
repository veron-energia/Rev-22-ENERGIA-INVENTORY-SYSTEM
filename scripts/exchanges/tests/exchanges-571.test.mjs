// Exchanges opens with its list and the lists of New Exchange in two requests
// that go out together (571). On a database without the combined reads it makes
// the reads it made before, and shows the same. The page's own code, on a
// made-up database; everyone and everything here is invented.
//
//   node --test scripts/exchanges/tests/exchanges-571.test.mjs
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { setupDom, bundle, driver } from '../../ui/page-harness.mjs';
import { road } from '../../ui/road.mjs';

const PAGE = 'exchanges_page', LISTS = 'app_lists';
const TIMEOUT = { status: 500, error: { code: '57014', message: 'canceling statement due to statement timeout' } };
const live = { is_active: true, deleted_at: null };
const exchange = (n, over) => ({ id: `x-${n}`, exchange_no: `EX-FX-000${n}`, customer_id: 'c-1', processing_store_id: 'st-a', original_invoice_id: 'inv-1', exchange_invoice_id: null, exchange_date: null, status: 'completed',
  returned_credit_total: 100, replacement_total: 120, topup_amount: 20, nonrefundable_amount: 0, manual_discount: 0, reason: 'Size', notes: null, raised_by: null, created_by: 'olive', created_at: `2026-12-1${n}T02:00:00Z`, ...over });
const invoice = (id, over) => ({ id, invoice_no: id.toUpperCase(), customer_id: 'c-3', store_id: 'st-a', status: 'paid', paid_at: '2026-12-20T03:00:00Z', is_exchange: false, exchange_id: null, instalment_method_id: null, instalment_months: null, ...over });

const madeUpTables = () => ({
  stores: [{ id: 'st-b', name: 'Fixture Van', policy_text: 'Van policy', ...live }, { id: 'st-a', name: 'Fixture Main Store', policy_text: 'Main policy', ...live }, { id: 'st-c', name: 'Closed Store', is_active: false, deleted_at: null }],
  // The buyer of the second exchange was deleted since; the third one's record is not there at all.
  customers: [{ id: 'c-1', full_name: 'Aria Made-Up', phone: '+61491570156', email: null, referred_by: null, deleted_at: null }, { id: 'c-2', full_name: 'Bram Made-Up', phone: null, email: null, referred_by: null, deleted_at: '2026-12-02' },
    { id: 'c-3', full_name: 'Cleo Made-Up', phone: '+61491570158', email: null, referred_by: null, deleted_at: null }, { id: 'c-4', full_name: 'Dana Referrer', phone: '+61491570159', email: null, referred_by: null, deleted_at: null }],
  product_exchanges: [exchange(1, { exchange_invoice_id: 'inv-x1' }), exchange(2, { customer_id: 'c-2', processing_store_id: 'st-b', notes: 'Box kept', topup_amount: 0, replacement_total: 100 }), exchange(3, { customer_id: 'c-9', processing_store_id: 'st-c' })],
  invoices: [invoice('inv-1', { customer_id: 'c-1' }), invoice('inv-2'), invoice('inv-late'), invoice('inv-x1', { customer_id: 'c-1', is_exchange: true, exchange_id: 'x-1', instalment_method_id: 'card', instalment_months: 6 })],
  products: [['p-b', 'Fixture Towel', 'own'], ['p-a', 'Fixture Soap', 'own'], ['p-c', 'Fixture Cup', 'third_party'], ['p-s', 'Fixture Visit', 'no_commission']].map(([id, name, product_type]) => ({ id, name, sku: `SKU-${id}`, product_type, ...live }))
    .concat({ id: 'p-d', name: 'Fixture Old Soap', sku: 'SKU-p-d', product_type: 'own', is_active: true, deleted_at: '2026-12-02' }),
  // A price that was deleted but is still active counts, as it always did on this page.
  store_product_prices: [['st-a', 'p-a', 100, true, null], ['st-a', 'p-b', 120, true, '2026-12-02'], ['st-a', 'p-c', 80, false, null], ['st-b', 'p-a', 90, true, null], ['st-a', 'p-s', 50, true, null]]
    .map(([store_id, product_id, selling_price, is_active, deleted_at], n) => ({ id: `price-${n}`, store_id, product_id, selling_price, is_active, deleted_at })),
  store_inventory: [['st-a', 'p-a', 5], ['st-a', 'p-b', 7], ['st-b', 'p-a', 2]].map(([store_id, product_id, current_qty]) => ({ id: `${store_id}/${product_id}`, store_id, product_id, current_qty })),
  payment_methods: [{ id: 'cash', name: 'Cash', is_wallet_credit: false, ...live }, { id: 'card', name: 'Card', is_wallet_credit: false, ...live }, { id: 'wallet', name: 'Paid Credit', is_wallet_credit: true, ...live }, { id: 'old', name: 'Old Card', is_wallet_credit: false, is_active: false, deleted_at: null }],
  promotions: [{ id: 'pr-2', name: 'Fixture Pair', code: 'FX2', fixed_price: 200, ...live }, { id: 'pr-1', name: 'Fixture Bundle', code: 'FX1', fixed_price: 150, ...live }, { id: 'pr-0', name: 'Fixture Ended', code: 'FX0', fixed_price: 90, ...live, end_date: '2026-10-01' }, { id: 'pr-9', name: 'Fixture Off', code: 'FX9', fixed_price: 90, is_active: false, deleted_at: null }],
  profiles: [{ id: 'olive', full_name: 'Olive Owner', role: 'owner', ...live }, { id: 'sam', full_name: 'Sam Staff', role: 'staff', ...live }],
  customer_affiliates: [{ id: 'ca-1', customer_id: 'c-4', status: 'approved', manually_suspended: false, deleted_at: null }],
  invoice_items: [{ id: 'li-1', invoice_id: 'inv-2', line_kind: 'product', product_id: 'p-a', quantity: 1, exchanged_at: null, component_exchanged: null }, { id: 'li-2', invoice_id: 'inv-2', line_kind: 'promotion', promotion_id: 'pr-1', quantity: 1, exchanged_at: null, component_exchanged: null }],
  product_exchange_items: [{ id: 'xi-1', exchange_id: 'x-1', direction: 'returned', product_id: 'p-a', quantity: 1, unit_price: 100, line_total: 100 }, { id: 'xi-2', exchange_id: 'x-1', direction: 'replacement', product_id: 'p-b', quantity: 1, unit_price: 120, line_total: 120 }],
  product_exchange_payments: [{ id: 'xp-1', exchange_id: 'x-1', payment_method_id: 'card', amount: 20, reference: 'R-1' }],
  invoice_payments: [{ id: 'ip-1', invoice_id: 'inv-x1', payment_method_id: 'card', amount: 20, payment_reference: 'R-1', entry_kind: 'receipt', corrects_payment_id: null }],
});

const fig = n => ({ todays: n, paid: n, credit: n });
const functionsFor = (role, t) => ({
  my_assigned_store_id: () => (role === 'owner' ? null : 'st-a'),
  my_assigned_stores: () => (role === 'staff of two' ? ['st-a', 'st-b'] : role === 'staff' ? ['st-a'] : []).map((id, n) => ({ store_id: id, store_name: t.stores.find(s => s.id === id).name, is_default: n === 0 })),
  store_commission_staff: () => [{ staff_id: 'sam', staff_name: 'Sam Staff' }],
  exchange_ineligibility_reason: ({ p_invoice_id }) => (p_invoice_id === 'inv-late' ? 'This invoice is too old to exchange.' : ''),
  exchange_original_context: ({ p_invoice_id }) => ({ invoice_id: p_invoice_id, invoice_no: 'INV-2', invoice_date: '2026-12-20', customer: 'Cleo Made-Up', served_by: [{ name: 'Sam Staff' }], affiliate_id: null, affiliate: null }),
  bundle_line_components: () => [{ product_id: 'p-a', quantity: 1 }, { product_id: 'p-b', quantity: 1 }],
  exchange_credit_preview: () => ({ lines: [{ invoice_item_id: 'li-1', line_kind: 'product', quantity: 1, ...fig(100) },
    { invoice_item_id: 'li-2', line_kind: 'promotion', quantity: 1, ...fig(220), components: ['p-a', 'p-b'].map(p => ({ product_id: p, quantity: 1, options: [{ quantity: 1, ...fig(110) }] })) }] }),
  exchange_payment_position: () => ({ received: 20, outstanding: 0, arrangements: [] }),
  record_document_printed: () => null,
});

/** The two combined reads, as the database puts them together. */
const by = (key, up = true) => (a, b) => (a[key] < b[key] ? -1 : a[key] > b[key] ? 1 : 0) * (up ? 1 : -1);
const active = rows => rows.filter(r => r.is_active && !r.deleted_at).sort(by('name'));
const only = (columns, rows) => rows.map(r => Object.fromEntries(columns.split(',').map(c => [c, r[c] ?? null])));
const viewsOf = (t, f) => ({
  [PAGE]: () => ({
    exchanges: () => [...t.product_exchanges].sort(by('created_at', false)),
    invoices: () => only('id,invoice_no,exchange_id,instalment_method_id,instalment_months', t.invoices.filter(i => i.is_exchange)),
    stores: () => active(t.stores),
    customers: () => only('id,full_name,phone,email,referred_by', t.customers.filter(c => t.product_exchanges.some(x => x.customer_id === c.id))),
  }),
  [LISTS]: () => ({
    products: () => active(t.products), payment_methods: () => active(t.payment_methods), promotions: () => active(t.promotions),
    store_prices_active: () => only('store_id,product_id,selling_price,is_active', t.store_product_prices.filter(p => p.is_active)),
    store_inventory: () => only('store_id,product_id,current_qty', t.store_inventory),
    my_assigned_store_id: () => f.my_assigned_store_id(), my_assigned_stores: () => f.my_assigned_stores(),
  }),
});

const dom = setupDom('https://energia.invalid/exchanges');
const prints = [], sheets = [];
globalThis.__print = o => { prints.push(o); return true; };
globalThis.__sheet = p => { sheets[0] = p; return null; };
const mod = await bundle(`
  import React from 'react';
  export { default as ExchangesPage } from './src/pages/ExchangesPage';
  export { forgetAbsent } from './src/lib/partReads';
  export { createRoot } from 'react-dom/client';
  export { act } from 'react';
  export { React };`, { stubAuth: true, plugins: [{ name: 'paper and sheets, and customers by id', setup(b) {
  b.onResolve({ filter: /(^|\/)supabase$/ }, () => ({ path: 'supabase', namespace: 'exchanges' }));
  // The page's own way to its customers by id, asked of the made-up database.
  b.onLoad({ filter: /^supabase$/, namespace: 'exchanges' }, () => ({ loader: 'js', contents: `export const supabase = new Proxy({}, { get: (_, k) => globalThis.__supabase[k] });
    export const fetchCustomersByIds = async ids => { const wanted = [...new Set(ids.filter(Boolean))]; if (!wanted.length) return [];
      return (await supabase.from('customers').select('id, full_name, phone, email, referred_by').in('id', wanted)).data ?? []; };
    export const mergeCustomers = (existing, extra) => [...existing, ...extra.filter(c => !existing.some(e => e.id === c.id))];` }));
  b.onResolve({ filter: /\/lib\/printDoc$/ }, () => ({ path: 'print', namespace: 'exchanges' }));
  b.onLoad({ filter: /^print$/, namespace: 'exchanges' }, () => ({ loader: 'js', contents: `export const esc = s => String(s ?? ''); export const printA5Document = o => globalThis.__print(o);` }));
  b.onResolve({ filter: /\/components\/ExcelExport$/ }, () => ({ path: 'excel', namespace: 'exchanges' }));
  b.onLoad({ filter: /^excel$/, namespace: 'exchanges' }, () => ({ loader: 'js', contents: 'export const ExcelExportButton = p => globalThis.__sheet(p);' }));
} }] });
const d = driver(mod, dom);
const tick = () => d.tick(3);
after(async () => { await d.unmount(); dom.window.close(); });

/** The page on such a database, before anything is answered. */
async function open({ role = 'owner', with571 = true, change } = {}) {
  mod.forgetAbsent();
  const tables = madeUpTables(), rpc = functionsFor(role, tables);
  const made = { tables, rpc, views: with571 ? viewsOf(tables, rpc) : {}, fail: {} };
  change?.(made);
  const db = road(made);
  globalThis.__supabase = db.client;
  globalThis.__auth = { profile: role === 'owner' ? { id: 'olive', full_name: 'Olive Owner', role } : { id: 'sam', full_name: 'Sam Staff', role: 'staff' } };
  prints.length = 0;
  await d.mount(mod.React.createElement(mod.ExchangesPage));
  return db;
}
const seen = () => document.body.textContent;
const rows = () => [...document.querySelectorAll('tbody tr')].map(r => r.textContent);
const sheet = () => { const { columns, rows: all } = sheets[0]; return [columns.map(c => c.header), ...all.map(r => columns.map(c => c.value(r)))]; };
const dialog = () => [...document.querySelectorAll('[role="dialog"]')].at(-1);
const options = select => [...select.options].map(o => o.textContent);
const press = label => d.click(d.button(label));
const opener = words => [...dialog().querySelectorAll('button')].find(b => b.textContent.trim().startsWith(words));
async function find(db, number, store = 'st-a') {
  const choice = dialog().querySelector('select');
  if (choice) { await d.setValue(choice, store); await db.settle(tick); }
  await d.setValue(dialog().querySelector('input[placeholder="Enter invoice number"]'), number);
  db.forget();
  await press('Find'); await db.settle(tick);
}

/** The list, its Excel sheet, every window and print, and New Exchange with an invoice found: all it offers. */
async function everything(db) {
  const all = { list: seen(), sheet: sheet() };
  for (let n = 0; n < rows().length; n++) {
    await d.click(document.querySelectorAll('tbody tr')[n].querySelector('button')); await db.settle(tick);
    all[`window ${n}`] = dialog().textContent;
    await press('Print'); await db.settle(tick); await press('Close');
  }
  all.prints = structuredClone(prints);
  await press('New Exchange');
  all.store = dialog().querySelector('select') ? options(dialog().querySelector('select')) : dialog().querySelector('input').value;
  await find(db, 'INV-2');
  all.form = dialog().textContent;
  await d.click(opener('Search product name or SKU')); all.replacements = dialog().textContent; await d.click(opener('Search product name or SKU'));
  await d.click(opener('Search affiliate')); all.affiliates = dialog().textContent; await d.click(opener('Search affiliate'));
  await press('Whole bundle');
  await d.setValue([...dialog().querySelectorAll('select')].find(s => options(s).includes('— Select bundle —')), 'li-2');
  await d.click(opener('Search bundle name')); all.bundles = dialog().textContent;
  await press('Cancel');
  return all;
}

test('the page opens with two requests side by side; the rows wait for nothing else', async () => {
  const db = await open(); await tick();
  assert.deepEqual(db.out().sort(), [LISTS, 'customer_affiliates', PAGE, 'profiles'], 'the last two are for Served by and the affiliate, in the form');
  assert.deepEqual(db.sent.find(s => s.name === LISTS).args.p_parts, ['products', 'payment_methods', 'store_prices_active', 'store_inventory', 'my_assigned_store_id', 'my_assigned_stores', 'promotions']);
  db.answer(PAGE); await tick();
  assert.deepEqual(rows(), [], 'New Exchange never has a part of its lists: both are awaited, as before');
  db.answer(LISTS); await tick();
  assert.equal(rows().length, 3);
  assert.ok(rows()[0].startsWith('EX-FX-000313 Dec 2026——S$100.00'), `the newest first, with nobody and no open store to name: ${rows()[0]}`);
  assert.ok(rows()[1].includes('Bram Made-Up') && rows()[1].includes('Fixture Van'), 'a customer deleted since keeps the name');
  assert.ok(rows()[2].includes('Invoice INV-X1') && rows()[2].includes('Aria Made-Up'));
  await db.settle(tick);
  assert.deepEqual(db.rounds.map(r => r.length), [4, 1], 'and the names of the affiliates');
});

for (const role of ['owner', 'staff', 'staff of two']) {
  test(`${role}: without 571 the page makes its own reads, once each, and shows the same list, windows, prints, sheet and form`, async () => {
    let db = await open({ role }); await db.settle(tick);
    const same = await everything(db);
    assert.ok(same['window 2'].includes('Paid by instalment6 months · Card') && same['window 2'].includes('Original invoice INV-1'), same['window 2']);
    assert.deepEqual(same.prints.map(p => p.docNo), ['EX-FX-0003', 'EX-FX-0002', 'EX-FX-0001']);
    assert.deepEqual(same.store, { owner: ['— Select —', 'Fixture Main Store', 'Fixture Van'], staff: 'Fixture Main Store', 'staff of two': ['— Select —', 'Fixture Main Store', 'Fixture Van'] }[role]);
    for (const words of ['Fixture Soap — S$100.00 (stock 5)', 'Fixture Towel — S$120.00 (stock 7)']) assert.ok(same.replacements.includes(words), `${words} in ${same.replacements}`);
    assert.ok(!/Fixture (Cup|Visit|Old Soap) —/.test(same.replacements), 'no price here, a service, deleted');
    assert.ok(same.affiliates.includes('Dana Referrer') && same.form.includes('Cleo Made-Up') && same.form.includes('Sam Staff'));
    assert.ok(same.bundles.includes('Fixture Pair — S$200.00') && !/Fixture (Ended|Off) —/.test(same.bundles));

    db = await open({ role, with571: false }); await db.settle(tick);
    const count = db.sent.reduce((n, s) => ({ ...n, [s.name]: (n[s.name] ?? 0) + 1 }), {});
    delete count.store_commission_staff;
    assert.deepEqual(count, { [PAGE]: 1, [LISTS]: 1, product_exchanges: 1, invoices: 1, stores: 1, customers: 2, products: 1, payment_methods: 1, store_product_prices: 1, store_inventory: 1,
      my_assigned_store_id: 1, my_assigned_stores: 1, promotions: 1, profiles: 1, customer_affiliates: 1 });
    assert.deepEqual(await everything(db), same);
    db.forget();
    await press('Refresh'); await db.settle(tick);
    assert.ok(!db.sent.some(s => [PAGE, LISTS].includes(s.name)), 'it is remembered that they are not there');
    assert.equal(db.rounds.length, 2, 'the exchanges, then the customers they name');
  });
}

test('the answers in any order give the same page', async () => {
  let db = await open(); await db.settle(tick);
  const same = await everything(db);
  for (const with571 of [true, false]) {
    db = await open({ with571 }); await db.settle(tick, { backwards: true });
    assert.deepEqual(await everything(db), same);
  }
});

test('Refresh pressed twice: the older answers, coming last, change nothing', async () => {
  const db = await open(); await db.settle(tick);
  await press('Refresh'); await press('Refresh'); await tick();
  assert.deepEqual(db.out(), [PAGE, LISTS, PAGE, LISTS]);
  // The newer load finds an exchange just completed, and the stock it moved; the older one still answers with the old rows.
  const kept = structuredClone([db.tables.product_exchanges, db.tables.store_inventory]);
  db.tables.product_exchanges.push(exchange(4));
  db.tables.store_inventory.find(s => s.id === 'st-a/p-b').current_qty = 6;
  db.answer(PAGE, { last: true }); db.answer(LISTS, { last: true }); await tick();
  assert.equal(rows().length, 4);
  [db.tables.product_exchanges, db.tables.store_inventory] = kept;
  await db.settle(tick);
  assert.equal(rows().length, 4, 'the new exchange stays');
  await press('New Exchange'); await find(db, 'INV-2');
  await d.click(opener('Search product name or SKU'));
  assert.ok(dialog().textContent.includes('Fixture Towel — S$120.00 (stock 6)'), 'and so does its stock');
});

// The part, and the table or function it stands for.
const reads = { exchanges: 'product_exchanges', invoices: 'invoices', stores: 'stores', customers: 'customers', products: 'products', payment_methods: 'payment_methods', store_prices_active: 'store_product_prices', store_inventory: 'store_inventory', promotions: 'promotions', my_assigned_store_id: 'my_assigned_store_id', my_assigned_stores: 'my_assigned_stores' };
const broken = () => { throw { code: 'P0001', message: 'Made-up trouble' }; };
// A staff member's own stores come with the lists, an Owner's are all that are open.
for (const [part, name, role = 'staff of two'] of [...Object.entries(reads), ['stores', 'stores', 'owner']]) {
  test(`${part} cannot be read, ${role}: the page is as when that read failed before`, async () => {
    const pages = [];
    for (const with571 of [true, false]) {
      const db = await open({ role, with571, change: made => {
        if (!with571) { made.fail[name] = 'Made-up trouble'; return; }
        for (const view of [PAGE, LISTS]) { const parts = made.views[view]; made.views[view] = () => { const all = parts(); return all[part] ? { ...all, [part]: broken } : all; }; }
      } });
      await db.settle(tick);
      const page = [seen(), sheet()];
      delete db.fail[name];   // the form's own reads of an invoice and its customer
      await press('New Exchange');
      const choice = dialog().querySelector('select');
      page.push(choice ? options(choice) : dialog().querySelector('input').value);
      if (choice) {
        await find(db, 'INV-2');
        await d.click(opener('Search product name or SKU')); page.push(dialog().textContent);
      }
      pages.push(page);
    }
    assert.deepEqual(pages[0], pages[1]);
  });
}

test('the list times out: as when its reads fail, not asked again and not taken for a database without 571; Refresh brings it', async () => {
  const pages = [];
  for (const with571 of [true, false]) {
    const db = await open({ with571, change: made => { for (const name of with571 ? [PAGE] : ['product_exchanges', 'invoices', 'stores', 'customers']) made.fail[name] = TIMEOUT; } });
    await db.settle(tick);
    pages.push(seen());
    if (with571) assert.equal(db.sent.filter(s => s.name !== 'customers').length, 4);
    for (const name of Object.keys(db.fail)) delete db.fail[name];
    await press('Refresh'); await db.settle(tick);
    assert.equal(rows().length, 3);
  }
  assert.ok(pages[0].includes('No exchanges yet'));
  assert.equal(pages[0], pages[1]);
});

test('Find asks whether the invoice may be exchanged and for its lines at once; a refused one shows why, and nothing to return', async () => {
  const db = await open(); await db.settle(tick);
  await press('New Exchange');
  await find(db, 'INV-2');
  assert.deepEqual(db.rounds.map(r => [...r].sort()), [['invoices'], ['exchange_ineligibility_reason', 'invoice_items'], ['bundle_line_components'], ['customers', 'exchange_credit_preview', 'exchange_original_context']]);
  for (const words of ['Cleo Made-Up · +61491570158', 'Fixture Soap × 1', 'Fixture Bundle × 1', 'Fixture Towel (×1 in bundle)']) assert.ok(dialog().textContent.includes(words), `${words} in ${dialog().textContent}`);
  await find(db, 'INV-LATE');
  assert.ok(dialog().textContent.includes('This invoice is too old to exchange.'));
  assert.ok(!/Items to return|Cleo Made-Up/.test(dialog().textContent), dialog().textContent);
  assert.ok(!db.sent.some(s => s.name === 'exchange_credit_preview'));
  await find(db, 'INV-NOT-THERE');
  assert.ok(dialog().textContent.includes('No invoice found with that number.') && !dialog().textContent.includes('too old'));
});
