// The Invoices page opens with one round of requests (571): the list with what
// stands beside its rows, the short lists, and the catalogue of the forms. On a
// database without the combined reads it makes the reads it made before, and
// shows the same. The page's own code, on a made-up database (made-up-invoices.mjs).
//
//   node --test scripts/invoices/tests/invoice-list-571.test.mjs
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { invoicesPage } from '../made-up-invoices.mjs';

const page = await invoicesPage();
const { d, seen, rows } = page;
const tick = () => d.tick(3);
after(async () => { await d.unmount(); page.dom.window.close(); });

const LIST = 'invoice_list_view', LISTS = 'app_lists';
const ROWS = [
  'INV-620/12/2026Made-up OrchardAria Made-Up+61491570156S$500.00S$0.00Cash, CardPaid View',
  'INV-520/12/2026—Aria Made-Up+61491570156S$0.00S$0.00—Paid View',   // its store is closed: a dash, as before
  'INV-420/12/2026Made-up OrchardAria Made-Up+61491570156S$60.00S$0.00CashCancelled View',
  'INV-320/12/2026Made-up OrchardCleo Made-Up+61491570157S$250.00S$150.00Paid CreditPartially Paid View',
  'INV-2Goods out20/12/2026Made-up OrchardBram Made-UpS$80.00S$80.00—Unpaid View',   // "LEGACY-NO-PHONE…" is never shown
  'INV-1🎉 Made-up Fair20/12/2026Made-up OrchardAria Made-Up+61491570156S$100.00S$0.00CashPaid View',
];
/** What was asked for, how often. */
const count = names => names.reduce((n, name) => ({ ...n, [name]: (n[name] ?? 0) + 1 }), {});
const spinning = () => document.querySelectorAll('.table-wrap .spin').length;

test('the page opens with three requests that go out together, and nothing after them', async () => {
  const db = await page.open();
  await db.settle(tick);
  assert.deepEqual(db.rounds.map(r => [...r].sort()), [[LISTS, LISTS, LIST]]);
  assert.deepEqual(rows(), ROWS);
  assert.equal(document.querySelector('[data-testid="invoice-goods-out"]').title.includes('2'), true, 'how many goods are out');
});

test('a database without the combined reads: the reads from before, the same page', async () => {
  const withIt = await page.open();
  await withIt.settle(tick);
  const same = seen();
  const db = await page.open({ with571: false });
  await db.settle(tick);
  assert.equal(seen(), same);
  const { [LIST]: asked, [LISTS]: lists, ...before } = count(db.sent.map(s => s.name));
  assert.equal(asked, 1); assert.equal(lists, 2, 'both went out before the first answer said it is not there');
  assert.deepEqual(before, { stores: 1, payment_methods: 2, profiles: 1, my_assigned_store_id: 1, my_assigned_stores: 1, products: 1, store_product_prices: 1, vouchers: 1, class_vouchers: 1, promotions: 1,
    promotion_choice_groups: 1, promotion_items: 1, promotion_choice_options: 1, store_inventory: 1, special_products: 1, suppliers: 1, product_suppliers: 1, unlimited_therapy_packages: 1,
    unlimited_therapy_store_prices: 1, therapy_services: 1, therapy_service_stores: 1, voucher_store_prices: 1, promotion_store_prices: 1, active_foc_reasons: 1,
    invoice_list_page: 1, customers: 1, invoice_payments: 1, invoice_events: 1, invoice_list_goods_out: 1 });
  db.forget();
  await d.click(d.button('Refresh')); await db.settle(tick);
  assert.deepEqual(db.rounds.map(r => [...r].sort()), [['invoice_list_page'], ['customers', 'invoice_events', 'invoice_list_goods_out', 'invoice_payments']], 'what is not there is not asked for again');
  assert.equal(seen(), same);
});

for (const role of ['manager', 'staff', 'inventory_manager']) {
  test(`${role}: the same page both ways`, async () => {
    const looks = [];
    for (const with571 of [true, false]) {
      const db = await page.open({ role, with571 });
      await db.settle(tick);
      looks.push(seen());
    }
    assert.equal(looks[0], looks[1]);
    assert.ok(looks[0].includes('INV-1'));
  });
}

test('the answers in any order give the same page', async () => {
  const straight = await page.open(); await straight.settle(tick);
  const same = seen();
  for (const with571 of [true, false]) {
    const db = await page.open({ with571 });
    await db.settle(tick, { backwards: true });
    assert.equal(seen(), same);
  }
});

test('the list does not wait for the catalogue of the forms', async () => {
  const db = await page.open();
  assert.equal(spinning(), 1);
  db.answer(LIST); await tick();
  assert.equal(spinning(), 1, 'the names of the stores are still on their way');
  db.answer(LISTS); await tick();   // the short lists went out first
  assert.deepEqual(rows(), ROWS);
  assert.deepEqual(db.out(), [LISTS], 'the catalogue is still out');
  await d.click(d.button('New Invoice'));
  assert.ok(!seen().includes('Made-up Soap'), 'the form is open and waits for its products');
  await db.settle(tick);
  assert.deepEqual(count(db.sent.map(s => s.name)), { [LISTS]: 2, [LIST]: 1 }, 'opening the form did not ask for them again');
});

const beside = { phones: ['customers', '+61491570156'], payment_methods: ['invoice_payments', 'Cash, Card'], events: ['invoice_events', 'Made-up Fair'], goods_out: ['invoice_list_goods_out', 'Goods out'] };
for (const [part, [own, shown]] of Object.entries(beside)) {
  test(`${part} cannot be read: the rows are there without it, both ways the same`, async () => {
    const looks = [];
    for (const with571 of [true, false]) {
      const db = await page.open({ with571, change: db => {
        if (!with571) { db.fail[own] = { code: '57014', message: 'canceling statement due to statement timeout' }; return; }
        const view = db.views[LIST];
        db.views[LIST] = a => ({ ...view(a), [part]: () => { throw { code: '57014', message: 'canceling statement due to statement timeout' }; } });
      } });
      await db.settle(tick);
      assert.equal(rows().length, 6);
      assert.ok(!seen().includes(shown), `${shown} is not known`);
      assert.equal(document.querySelectorAll('[data-testid="invoice-row-payments-unread"]').length, part === 'payment_methods' ? 6 : 0, 'and is never shown as "none"');
      looks.push(seen());
    }
    assert.equal(looks[0], looks[1]);
  });
}

test('a refresh whose payment methods cannot be read keeps the ones on screen', async () => {
  const db = await page.open(); await db.settle(tick);
  const view = db.views[LIST];
  db.views[LIST] = a => ({ ...view(a), payment_methods: () => { throw { code: '57014', message: 'timeout' }; } });
  await d.click(d.button('Refresh')); await db.settle(tick);
  assert.deepEqual(rows(), ROWS.map(r => r.replace(/—(Paid|Unpaid) View$/, 'Not read$1 View')), 'a row without one says "Not read"');
});

test('the list cannot be read: the reason at once, no other read instead, and Try again', async () => {
  for (const [how, why] of [['refused', 'canceling statement due to statement timeout'], ['lost', 'TypeError: Failed to fetch']]) {
    const db = await page.open({ change: db => { if (how === 'refused') db.fail[LIST] = { status: 500, error: { code: '57014', message: why } }; } });
    if (how === 'lost') db.lose(LIST);
    await db.settle(tick);
    assert.ok(seen().includes(`The invoice list could not be loaded.${why}`), seen().slice(0, 300));
    assert.deepEqual(count(db.sent.map(s => s.name)), { [LISTS]: 2, [LIST]: 1 }, 'the one request only: not the reads from before, and not again by itself');
    delete db.fail[LIST];
    await d.click(d.button('Try again')); await db.settle(tick);
    assert.deepEqual(rows(), ROWS);
  }
});

test('a refresh that fails leaves the rows and says so beside them', async () => {
  const db = await page.open(); await db.settle(tick);
  db.fail[LIST] = { code: '57014', message: 'canceling statement due to statement timeout' };
  await d.click(d.button('Refresh')); await db.settle(tick);
  assert.deepEqual(rows(), ROWS);
  assert.ok(seen().includes('canceling statement due to statement timeout'));
});

test('short lists that could not be read are asked for again with the next refresh, the catalogue with the form', async () => {
  let lists = 0;
  const db = await page.open({ change: db => { db.fail[LISTS] = () => (++lists, { status: 500, error: { code: '57014', message: 'timeout' } }); } });
  await db.settle(tick);
  assert.equal(rows().length, 6, 'the list still shows');
  assert.ok(!seen().includes('Made-up Orchard'));
  assert.equal(lists, 2);
  delete db.fail[LISTS]; db.forget();
  await d.click(d.button('Refresh')); await db.settle(tick);
  assert.deepEqual(rows(), ROWS);
  assert.deepEqual(db.sent.map(s => [s.name, s.args.p_parts?.[0]]), [[LISTS, 'stores'], [LIST, undefined]]);
  db.forget();
  await d.click(d.button('New Invoice')); await db.settle(tick);
  assert.deepEqual(db.sent.filter(s => s.name === LISTS).map(s => s.args.p_parts[0]), ['products']);
});

test('asked for again, a list that fails this time leaves what an earlier answer put on screen', async () => {
  const OWN = { profiles_active: 'profiles' };
  for (const with571 of [true, false]) {
    /** Only these lists cannot be read from now on. */
    let whole; const only = (db, ...lost) => {
      if (!with571) { for (const k of Object.keys(db.fail)) delete db.fail[k]; for (const part of lost) db.fail[OWN[part] ?? part] = 'made up'; return; }
      whole ??= db.views[LISTS];
      db.views[LISTS] = a => ({ ...whole(a), ...Object.fromEntries(lost.map(part => [part, () => { throw { code: '57014', message: 'timeout' }; }])) });
    };
    const again = async db => { await d.click(d.button('Refresh')); await db.settle(tick); };
    let db = await page.open({ with571, change: db => only(db, 'my_assigned_stores') }); await db.settle(tick);
    assert.deepEqual(rows(), ROWS);
    only(db, 'stores'); await again(db);
    assert.deepEqual(rows(), ROWS, 'the stores stand, though this answer has none');
    only(db, 'stores', 'my_assigned_store_id', 'payment_methods', 'wallet_method_ids', 'profiles_active'); await again(db);
    only(db, 'profiles_active'); await again(db); await again(db);
    await d.click(d.button('New Invoice')); await db.settle(tick);
    const form = () => [...document.querySelectorAll('[role="dialog"]')].at(-1);
    await d.setValue([...form().querySelectorAll('select')].find(s => s.textContent.includes('Made-up Orchard')), 'orchard'); await tick();
    assert.ok(d.button('Ann Staff', form()), 'the staff list was read once: Served by still offers them');
    assert.ok(!form().textContent.includes('No eligible staff found.'));
    // The catalogue: a line without a saved name is named by the products, which were in the first answer.
    whole = undefined;
    const NAMELESS = db => { db.tables.invoice_items.find(i => i.id === 'l-two').item_name_snapshot = null; db.rpc.invoice_display_names = () => null; };
    db = await page.open({ with571, change: db => { NAMELESS(db); only(db, 'suppliers'); } }); await db.settle(tick);
    only(db, 'products', 'vouchers'); await d.click(d.button('New Invoice')); await db.settle(tick);
    assert.ok(form().textContent.includes('could not be read'), form().textContent.slice(0, 300));
    await d.click(form().querySelector('[aria-label="Close"]')); await tick();
    await d.click(d.button('View', [...document.querySelectorAll('.table-wrap table tbody tr')].find(r => r.textContent.startsWith('INV-2')))); await db.settle(tick);
    assert.ok(form().textContent.includes('Made-up Soap'), 'and is still named');
  }
});

test('a price list that cannot be read by itself: the list shows, and the form asks for it again', async () => {
  const db = await page.open({ with571: false, change: db => { db.fail.store_product_prices = 'made up'; } });
  await db.settle(tick);
  assert.deepEqual(rows(), ROWS, 'it used to hold up the whole page for good');
  delete db.fail.store_product_prices; db.forget();
  await d.click(d.button('New Invoice')); await db.settle(tick);
  assert.equal(count(db.sent.map(s => s.name)).store_product_prices, 1);
});

test('a filter chosen on page 2 asks once, for page 1 of the new list', async () => {
  const db = await page.open({ change: db => {
    const first = db.tables.invoices[0];
    for (let i = 10; i < 60; i++) db.tables.invoices.push({ ...first, id: `more-${i}`, invoice_no: `INV-X${i}` });
  } });
  await db.settle(tick);
  await d.click(d.button('Next')); await db.settle(tick);
  assert.equal(db.sent.at(-1).args.p_offset, 25);
  db.forget();
  await d.click(d.button('Unpaid')); await db.settle(tick);
  assert.deepEqual(db.sent.map(s => [s.name, s.args.p_status, s.args.p_offset]), [[LIST, 'unpaid', 0]]);
  assert.deepEqual(rows().map(r => r.slice(0, 5)), ['INV-2']);
});

test('a slow answer for the filter before never replaces the newer one', async () => {
  const db = await page.open(); await db.settle(tick);
  await d.click(d.button('Unpaid')); await d.click(d.button('Cancelled'));
  assert.deepEqual(db.out(), [LIST, LIST]);
  db.answer(LIST, { last: true }); await tick();
  assert.deepEqual(rows().map(r => r.slice(0, 5)), ['INV-4']);
  await db.settle(tick);
  assert.deepEqual(rows().map(r => r.slice(0, 5)), ['INV-4']);
});
