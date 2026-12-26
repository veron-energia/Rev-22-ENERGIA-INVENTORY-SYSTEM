// The list of invoices no longer waits for the catalogue (571), so the forms
// do: nothing can be picked, priced or saved from half of it. While it is on
// its way they say so; when it could not be read they say that, with Try
// again. Never "no products", never S$0.00 as if it were a price.
//
//   node --test scripts/invoices/tests/forms-wait-571.test.mjs
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { invoicesPage } from '../made-up-invoices.mjs';

const page = await invoicesPage();
const { d } = page;
const tick = () => d.tick(3);
after(async () => { await d.unmount(); page.dom.window.close(); });

const OPEN = 'invoice_open', LISTS = 'app_lists', LIST = 'invoice_list_view';
const TIMEOUT = { code: '57014', message: 'canceling statement due to statement timeout' };
const SHORT = ['stores', 'payment_methods', 'wallet_method_ids', 'my_assigned_store_id', 'my_assigned_stores'];   // and the staff, below
const CATALOGUE = ['products', 'store_product_prices', 'vouchers', 'class_vouchers', 'promotions', 'promotion_choice_groups', 'promotion_items', 'promotion_choice_options', 'store_inventory', 'special_products',
  'suppliers', 'product_suppliers', 'therapy_packages', 'therapy_store_prices', 'therapy_services', 'therapy_service_stores', 'voucher_store_prices', 'promotion_store_prices', 'active_foc_reasons'];
const text = el => el.textContent.replace(/\s+/g, ' ').trim();
const top = () => [...document.querySelectorAll('[role="dialog"]')].at(-1) ?? null;
const seen = () => (top() ? text(top()) : 'no window');
const whole = () => JSON.stringify([seen(), [...top().querySelectorAll('button')].map(b => `${text(b)}|${b.disabled}`),
  [...top().querySelectorAll('input,select,textarea')].map(f => `${f.value}|${f.disabled}|${[...(f.options ?? [])].map(o => o.textContent)}`)]);
const row = no => [...document.querySelectorAll('.table-wrap table tbody tr')].find(r => r.textContent.startsWith(no));
/** Make one part of a combined read fail, until the answer is called. */
const failing = (db, view, part) => { const was = db.views[view]; db.views[view] = a => ({ ...was(a), [part]: () => { throw TIMEOUT; } }); return () => { db.views[view] = was; }; };
const save = () => d.button('Create Invoice', top()) ?? d.button('Review Changes', top());
const LOADING = 'Loading products and prices…', UNREAD = 'The products and prices could not be read.';
/** The form offers, prices and saves nothing, and says why. */
const waits = says => {
  assert.ok(seen().includes(says), seen().slice(0, 1200));
  assert.ok(!/Items|Subtotal|Total:|No products|No matches|Manual Discount/.test(seen()), 'nothing to pick, no figure: ' + seen().slice(0, 1200));
  assert.equal(document.querySelectorAll('[data-testid="invoice-preview-total"], .invoice-editor-line').length, 0);
  assert.equal(save().disabled, true);
  assert.equal(!!d.button('Try again', top()), says === UNREAD);
};
const offers = () => { assert.ok(seen().includes('Items') && !seen().includes(LOADING) && !seen().includes(UNREAD)); assert.equal(save().disabled, false); };
const newInvoice = async role => { await d.click(d.button('New Invoice')); if (role !== 'staff') await d.setValue([...top().querySelectorAll('select')].find(s => s.textContent.includes('Made-up Marina')), 'orchard'); };

for (const role of ['owner', 'manager', 'staff']) {
  test(`${role}: New Invoice opened before the catalogue is in waits for it, then it is the form as always`, async () => {
    const usual = await page.open({ role }); await usual.settle(tick);
    await newInvoice(role); await usual.settle(tick); offers();
    const same = whole();
    for (const with571 of [true, false]) {
      const db = await page.open({ role, with571 });
      if (with571) { db.answer(LIST); db.answer(LISTS); await tick(); assert.deepEqual(db.out(), [LISTS]); }
      else {
        // One by one: everything but the prices.
        for (let n = 0; n < 60; n++) { await tick(); const next = db.out().find(name => name !== 'store_product_prices'); if (!next) break; db.answer(next); }
        assert.deepEqual(db.out(), ['store_product_prices']);
      }
      await newInvoice(role);
      waits(LOADING);
      const sent = db.sent.length;
      await d.click(save());
      assert.equal(db.sent.slice(sent).filter(s => /create|record/.test(s.name)).length, 0);
      await db.settle(tick);
      offers();
      assert.equal(whole(), same);
    }
  });
}

test('one list of the catalogue that cannot be read holds the form, whichever it is; Try again reads them, and what was typed stays', async () => {
  const usual = await page.open(); await usual.settle(tick);
  await newInvoice(); await usual.settle(tick);
  const same = whole();
  for (const part of CATALOGUE) {
    let mend;
    const db = await page.open({ change: db => { mend = failing(db, LISTS, part); } });
    await db.settle(tick);
    await newInvoice(); await db.settle(tick);
    waits(UNREAD);
    await d.setValue(top().querySelector('[data-testid="invoice-internal-notes"]'), 'keep me');
    mend(); db.forget();
    await d.click(d.button('Try again', top())); waits(LOADING);
    await db.settle(tick);
    assert.deepEqual(db.sent.filter(s => s.name === LISTS).map(s => s.args.p_parts[0]), ['products'], part);
    offers();
    assert.equal(top().querySelector('[data-testid="invoice-internal-notes"]').value, 'keep me');
    await d.setValue(top().querySelector('[data-testid="invoice-internal-notes"]'), '');
    assert.equal(whole(), same, part);
  }
});

test('the same on a database without the combined reads', async () => {
  for (const own of ['products', 'store_product_prices', 'promotions', 'active_foc_reasons', 'store_inventory']) {
    const db = await page.open({ with571: false, change: db => { db.fail[own] = TIMEOUT; } });
    await db.settle(tick);
    await newInvoice(); await db.settle(tick);
    waits(UNREAD);
    delete db.fail[own];
    await d.click(d.button('Try again', top())); await db.settle(tick);
    offers();
  }
});

test('stores or payment methods that cannot be read hold it too, and are read again with the catalogue’s Try again', async () => {
  for (const part of SHORT) {
    let mend;
    const db = await page.open({ change: db => { mend = failing(db, LISTS, part); } });
    await db.settle(tick);
    await d.click(d.button('New Invoice')); await db.settle(tick);
    waits(UNREAD);
    mend(); db.forget();
    await d.click(d.button('Try again', top())); await db.settle(tick);
    assert.deepEqual(db.sent.filter(s => s.name === LISTS).map(s => s.args.p_parts[0]), ['stores'], 'only what is missing');
    await d.setValue([...top().querySelectorAll('select')].find(s => s.textContent.includes('Made-up Marina')), 'orchard');
    offers();
  }
});

test('a staff list that cannot be read holds nothing: there is nobody to tick, as before', async () => {
  const db = await page.open({ change: db => { failing(db, LISTS, 'profiles_active'); } });
  await db.settle(tick);
  await newInvoice(); await db.settle(tick);
  offers();
  await d.click(top().querySelector('[aria-label="Close"]')); await tick();
  const sure = d.button('Discard changes') ?? d.button('Discard'); if (sure) { await d.click(sure); await tick(); }
  await d.click(d.button('View', row('INV-1'))); await db.settle(tick);
  assert.deepEqual([d.button('Print', top()).disabled, d.button('Correct Invoice', top()).disabled], [false, false]);
});

test('something this database does not have is not "could not be read"', async () => {
  const db = await page.open({ with571: false, change: db => { db.fail.class_vouchers = { status: 404, error: { code: 'PGRST205', message: 'Could not find the table' } }; } });
  await db.settle(tick);
  await newInvoice(); await db.settle(tick);
  offers();
});

test('Correct Invoice waits for the catalogue; the lines, prices and what is paid stand in it only once it is in', async () => {
  const usual = await page.open(); await usual.settle(tick);
  await d.click(d.button('View', row('INV-1'))); await usual.settle(tick);
  await d.click(d.button('Correct Invoice', top())); await usual.settle(tick); offers();
  const same = whole();
  // Slow: the invoice is there, its copies and Correct Invoice wait.
  const slow = await page.open(); slow.answer(LIST); slow.answer(LISTS); await tick();
  await d.click(d.button('View', row('INV-1'))); slow.answer(OPEN); slow.answer(OPEN); await tick();
  assert.deepEqual(slow.out(), [LISTS]);
  assert.ok(seen().includes('Made-up Soap'), 'the invoice itself is shown');
  assert.equal(d.button('Correct Invoice', top()).disabled, true); assert.equal(d.button('Print', top()).disabled, true);
  await slow.settle(tick);
  await d.click(d.button('Correct Invoice', top())); await slow.settle(tick);
  assert.equal(whole(), same);
  // Failed: the copies as before 571; the correction says it, saves nothing, and Try again brings the usual form.
  for (const with571 of [true, false]) {
    let mend;
    const db = await page.open({ with571, change: db => { if (with571) mend = failing(db, LISTS, 'store_product_prices'); else { db.fail.store_product_prices = TIMEOUT; mend = () => { delete db.fail.store_product_prices; }; } } });
    await db.settle(tick);
    await d.click(d.button('View', row('INV-1'))); await db.settle(tick);
    assert.equal(d.button('Print', top()).disabled, false);
    await d.click(d.button('Correct Invoice', top())); await db.settle(tick);
    waits(UNREAD);
    assert.ok(!/Payments will total|New total|balance/i.test(seen()), 'no figure of the payments against a total that is not known');
    mend();
    await d.click(d.button('Try again', top())); await db.settle(tick);
    assert.equal(whole(), same);
  }
});

test('Make FOC waits for its reasons', async () => {
  let mend;
  const db = await page.open({ change: db => { mend = failing(db, LISTS, 'active_foc_reasons'); } });
  await db.settle(tick);
  await d.click(d.button('View', row('INV-2'))); await db.settle(tick);
  await d.click(d.button('Make FOC', top())); await tick();
  assert.ok(seen().includes('The reasons could not be read.') && !seen().includes('A gift'));
  assert.equal(d.button('Apply FOC', top()).disabled, true);
  mend();
  await d.click(d.button('Try again', top())); assert.ok(seen().includes('Loading reasons…'));
  await db.settle(tick);
  assert.ok(seen().includes('— Select a reason —')); assert.equal(d.button('Apply FOC', top()).disabled, false);
});
