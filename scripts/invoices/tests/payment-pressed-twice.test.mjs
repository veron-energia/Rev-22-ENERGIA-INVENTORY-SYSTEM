// A payment typed is one payment, whenever and however often Record Payment is
// pressed (26 Dec 2026). The button came back, with a new request id, before
// the typed amount had gone: pressed in the second or two in which the invoice
// is read back, a part payment was recorded again. And an amount typed on one
// invoice stood on the next one until that was read.
// Since then a payment can be recorded only while the invoice's figures are
// read, and one that went out keeps its id until it is known to be recorded.
// The page's own code; everyone and everything here is invented.
//
//   node --test scripts/invoices/tests/payment-pressed-twice.test.mjs
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { setupDom, bundle, driver } from '../../ui/page-harness.mjs';
import { slowRoad } from '../../ui/slow-road.mjs';

const dom = setupDom();
const mod = await bundle(`
  import React from 'react';
  export { default as InvoicesPage } from './src/pages/InvoicesPage';
  export { MemoryRouter } from 'react-router-dom';
  export { createRoot } from 'react-dom/client';
  export { act } from 'react';
  export { React };
`, { stubAuth: true });
const d = driver(mod, dom);
const tick = () => d.tick(3);
after(async () => { await d.unmount(); dom.window.close(); });

const there = { is_active: true, deleted_at: null };
const invoice = (id, no) => ({ id, invoice_no: no, store_id: 'shop', customer_id: 'mia', status: 'partially_paid', subtotal: 34, total_amount: 34, paid_amount: 4, discount_total: 0, manual_discount: 0,
  foc_total: 0, is_exchange: false, is_topup: false, edit_count: 0, created_by: 'olive', created_at: '2026-12-20T02:00:00Z', business_date: '2026-12-20', deleted_at: null });
const line = invoice_id => ({ id: `line-${invoice_id}`, invoice_id, line_kind: 'product', product_id: 'soap', quantity: 1, unit_price: 34, line_total: 34, line_discount: 0, foc_quantity: 0, foc_amount: 0, item_name_snapshot: 'Made-up Soap' });
const olive = { id: 'olive', full_name: 'Olive Owner', role: 'owner', ...there };

/** The page open on a made-up shop at the end of a long road. */
async function shop() {
  const kept = new Map();
  const payment = (invoice_id, amount, received_by = 'olive') => ({ id: `p-${++payments}`, invoice_id, payment_method_id: 'cash', amount, received_by, entry_kind: 'receipt', created_at: '2026-12-26T02:00:00Z' });
  let payments = 0;
  const tables = {
    invoices: [invoice('one', 'INV-1'), invoice('two', 'INV-2')], invoice_items: [line('one'), line('two')], profiles: [olive], stores: [{ id: 'shop', name: 'Made-up Shop', code: 'MS', ...there }],
    customers: [{ id: 'mia', full_name: 'Mia Made-Up', phone: '+61491570156', ...there }], payment_methods: [{ id: 'cash', name: 'Cash', is_wallet_credit: false, ...there }],
    products: [{ id: 'soap', name: 'Made-up Soap', sku: 'SOAP', ...there }], invoice_payments: [payment('one', 4), payment('two', 4)],
  };
  const of = id => tables.invoices.find(i => i.id === id);
  const rpc = {
    invoice_list_page: () => ({ rows: tables.invoices.map(i => ({ ...i, customer_name: 'Mia Made-Up' })), total: 2, pages: 1, limit: 25, summary: { matching: 2, total_amount: 68, outstanding: 0, paid: 0 } }),
    invoice_financial_position: a => { const i = of(a.p_invoice_id); return { status: i.status, total: 34, net_received: i.paid_amount, outstanding: 34 - i.paid_amount, refund_due: 0, refunded: 0 }; },
    invoice_goods_status: a => ({ invoice_id: a.p_invoice_id, open: false, products: [], history: [], specials: [] }),
    // As the server: a request it knows already writes nothing more, and no payment goes above what is left.
    record_invoice_settlement: ({ p_invoice_id, p_payload, p_request_id }) => {
      const inv = of(p_invoice_id), amount = p_payload.receipts[0].amount;
      if (!kept.has(p_request_id)) { if (amount > 34 - inv.paid_amount) throw new Error('Payment exceeds remaining balance'); kept.set(p_request_id, `${amount} on ${p_invoice_id}`); inv.paid_amount += amount; tables.invoice_payments.push(payment(p_invoice_id, amount)); }
      return { ok: true };
    },
  };
  globalThis.__auth = { profile: olive, assignments: [], session: { user: { id: 'olive' } }, user: { id: 'olive' } };
  const road = slowRoad({ tables, rpc }, tick);
  await d.mount(mod.React.createElement(mod.MemoryRouter, { initialEntries: ['/invoices'] }, mod.React.createElement(mod.InvoicesPage)));
  await road.all();
  /** Someone else records a payment on it, at another till. */
  const elsewhere = (id, amount) => { of(id).paid_amount += amount; tables.invoice_payments.push(payment(id, amount, 'sam')); };
  return { ...road, elsewhere, payments: () => [...kept.values()], impatient: () => road.impatient(press, PAY) };
}

const PAY = 'record_invoice_settlement';
const top = () => [...document.querySelectorAll('[role="dialog"]')].at(-1);
const says = () => (top()?.textContent ?? 'no window').replace(/\s+/g, ' ');
const open = no => d.click(d.button('View', [...document.querySelectorAll('.table-wrap table tbody tr')].find(r => r.textContent.startsWith(no))));
const type = async amount => {
  await d.click(d.button('Payment method', top())); await d.click(d.button('Cash', top()));
  await d.setValue(top().querySelector('.invoice-payment-row input[type="number"]'), String(amount));
};
const close = async () => {
  await d.click(top().querySelector('[aria-label="Close"]')); await tick();
  const sure = d.button('Discard changes') ?? d.button('Discard'); if (sure) await d.click(sure);
};
const press = async () => { const b = top() && d.button('Record Payment', top()); if (b && !b.disabled) await d.click(b); };

test('pressed again and again while the invoice is read back: one payment; the same typed once more is a second', async () => {
  const db = await shop();
  await open('INV-1'); await db.all();
  await type(10); await db.impatient();
  assert.deepEqual(db.payments(), ['10 on one']);
  assert.ok(says().includes('S$20.00'), 'what is left');
  await type(10); await db.impatient();
  assert.deepEqual(db.payments(), ['10 on one', '10 on one']);
  assert.ok(says().includes('S$10.00'));
});

/** Another tab says that the open invoice has changed, and it is read again. */
const readAgain = async () => {
  const tab = new BroadcastChannel('energia:invoices');
  tab.postMessage({ type: 'invoices-changed', ids: ['one'], from: 'another tab' });
  await new Promise(r => setTimeout(r, 20)); tab.close(); await tick();
  await d.click(d.button('Reload invoice', top()));
};

test('the answer is lost and the invoice read again: pressed whenever it can be, it is still the one payment; the next one like it counts', async () => {
  const db = await shop();
  await open('INV-1'); await db.all();
  await type(10); await press();
  await db.lose(PAY);
  assert.ok(says().includes('Failed to fetch') && !d.button('Record Payment', top()).disabled);
  await readAgain();
  await db.impatient();
  assert.deepEqual(db.payments(), ['10 on one']);
  assert.ok(says().includes('S$20.00') && !says().includes('Failed to fetch'));
  await type(10); await db.impatient();
  assert.deepEqual(db.payments(), ['10 on one', '10 on one']);
});

test('while the invoice is read nothing is recorded, not even what is typed fast: neither as it opens nor right after a payment', async () => {
  const db = await shop();
  await open('INV-1'); await db.next();
  await type(10); await press();
  assert.deepEqual([db.calls(PAY).length, says().includes('Reading the invoice…')], [0, true]);
  await db.all();
  await type(10); await press();
  await db.next();                                                      // recorded, and not on screen yet
  await type(10); await press();
  await db.impatient();
  assert.deepEqual(db.payments(), ['10 on one']);
  assert.ok(says().includes('S$20.00'));
});

for (const [when, meanwhile] of [['the invoice is read again', readAgain], ['it is closed and opened again', async () => { await close(); await tick(); await open('INV-1'); }]]) {
  test(`a payment is still out while ${when}, and its answer is lost: typed once more it is the same payment`, async () => {
    const db = await shop();
    await open('INV-1'); await db.all();
    await type(10); await press();
    await meanwhile(); await db.all(PAY);                               // read before the server had recorded it
    await db.lose(PAY);
    assert.ok(says().includes('Failed to fetch') && says().includes('S$30.00'));
    await type(10); await db.impatient();
    assert.deepEqual(db.payments(), ['10 on one']);
    assert.ok(says().includes('S$20.00'));
  });
}

test('someone else pays the same invoice while a payment is out: theirs is not taken for this one', async () => {
  const db = await shop();
  await open('INV-1'); await db.all();
  await type(10); await press();
  db.elsewhere('one', 5); await readAgain(); await db.all(PAY);
  await db.lose(PAY);
  assert.ok(says().includes('Failed to fetch') && says().includes('S$25.00'));
  await type(10); await db.impatient();
  assert.deepEqual(db.payments(), ['10 on one']);
  assert.ok(says().includes('S$15.00'));
});

test('the invoice was read again while a payment was out, and that reading ends after it is recorded: nothing goes out on the old figures', async () => {
  const db = await shop();
  await open('INV-1'); await db.all();
  await type(10); await press();
  await readAgain(); await db.all(PAY, 'invoice_revisions');            // all but the end of it, and the payment
  await db.next(PAY); await db.next('invoice_revisions');
  await type(10); await db.impatient();
  assert.deepEqual(db.payments(), ['10 on one']);
  assert.ok(says().includes('S$20.00'));
});

test('recorded, and the invoice cannot be read back: nothing more is recorded on it until it has been opened again', async () => {
  const db = await shop();
  await open('INV-1'); await db.all();
  await type(10); await press();
  await db.next(PAY); await db.lose('invoices'); await db.all();
  assert.ok(says().includes('The payment was recorded.'));
  await type(10); await db.impatient();
  assert.deepEqual(db.payments(), ['10 on one']);
  assert.ok(says().includes('Reopen the invoice before recording another payment.'));
  await close(); await tick(); await open('INV-1'); await db.all();
  assert.ok(says().includes('S$20.00'));
  await type(10); await db.impatient();
  assert.deepEqual(db.payments(), ['10 on one', '10 on one']);
});

test('typed on one invoice and closed: it is not there to press on the next one, not even while that loads', async () => {
  const db = await shop();
  await open('INV-1'); await db.all();
  await type(10);
  await close(); await db.all(); assert.equal(says(), 'no window');
  await open('INV-2'); await db.impatient();
  assert.ok(says().includes('INV-2'));
  assert.deepEqual(db.payments(), []);
});
