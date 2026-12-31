// Invoices that can be told apart at a glance, and Redeem Products instead of Wallet (576, the owner, 31 Dec 2026):
// the rules (src/lib/invoices/statusLabels.mjs) and each place that uses them, on a made-up database. The people,
// invoices and amounts are invented.
//
//   node --test scripts/invoices/tests/status-labels-576.test.mjs
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { invoicesPage, madeUpTables } from '../made-up-invoices.mjs';
import { invoiceStatusLabels, invoiceStatusText, invoiceStatusCopyText, creditAndMoneyOf, STATUS_FILTERS, STATUS_WORDS }
  from '../../../src/lib/invoices/statusLabels.mjs';
import { INVOICE_STATUS_LABELS } from '../../../src/types/index.ts';
import { PACKAGE_LINE_LABELS } from '../../../src/lib/invoices/walletCreditLines.mjs';

const keys = o => invoiceStatusLabels(o).map(l => `${l.text}|${l.cls}`);

test('the table of the rules: words and colours', () => {
  assert.deepEqual(keys({ status: 'unpaid', credit_paid: 0, money_paid: 0 }), ['Unpaid|badge-danger']);
  assert.deepEqual(keys({ status: 'partially_paid', credit_paid: 0, money_paid: 40 }), ['Partially Paid|badge-accent']);
  assert.deepEqual(keys({ status: 'partially_paid', credit_paid: 30, money_paid: 40 }), ['Partially Paid|badge-accent', 'Redeem Products|badge-blue']);
  assert.deepEqual(keys({ status: 'partially_paid', credit_paid: 30, money_paid: 0 }), ['Partially Paid|badge-accent', 'Redeem Products|badge-blue']);
  assert.deepEqual(keys({ status: 'paid', credit_paid: 100, money_paid: 0 }), ['Redeem Products|badge-blue'], 'credit only: Redeem Products alone');
  assert.deepEqual(keys({ status: 'paid', credit_paid: 60, money_paid: 40 }), ['Paid|badge-success', 'Redeem Products|badge-blue']);
  assert.deepEqual(keys({ status: 'paid', credit_paid: 0, money_paid: 100 }), ['Paid|badge-success']);
  assert.deepEqual(keys({ status: 'paid', credit_paid: 0, money_paid: 0 }), ['Paid|badge-success'], 'an exchange of S$0 is Paid');
  assert.deepEqual(keys({ status: 'completed_foc', credit_paid: 0, money_paid: 0 }), ['FOC|badge-purple']);
  assert.deepEqual(keys({ status: 'cancelled', credit_paid: 50, money_paid: 0 }), ['Cancelled|badge-muted']);
  assert.deepEqual(keys({ status: 'refunded', credit_paid: 50, money_paid: 0 }), ['Refunded|badge-muted']);
  assert.deepEqual(keys({ status: 'draft' }), ['Draft|badge-muted']);
  assert.deepEqual(keys({ status: 'cancellation_requested' }), ['Cancellation Requested|badge-danger'], 'the requested ones as today');
  assert.deepEqual(keys({ status: 'refund_requested' }), ['Refund Requested|badge-danger']);
});

test('the numbers are missing: only the status label, as before', () => {
  for (const o of [{ status: 'paid' }, { status: 'paid', credit_paid: null, money_paid: null }, { status: 'paid', credit_paid: 50 },
    { status: 'partially_paid', credit_paid: undefined, money_paid: 10 }]) {
    assert.deepEqual(invoiceStatusLabels(o).length, 1, JSON.stringify(o));
  }
  assert.equal(invoiceStatusText({ status: 'paid' }), 'Paid');
  assert.equal(invoiceStatusText({ status: 'partially_paid' }), 'Partially Paid');
  assert.equal(invoiceStatusText(null), '');
});

test('one line of words, in capitals on the copies; numbers may come as text; cents are compared whole', () => {
  assert.equal(invoiceStatusText({ status: 'paid', credit_paid: '60.00', money_paid: '40.00' }), 'Paid + Redeem Products');
  assert.equal(invoiceStatusText({ status: 'partially_paid', credit_paid: 5, money_paid: 5 }), 'Partially Paid + Redeem Products');
  assert.equal(invoiceStatusCopyText({ status: 'paid', credit_paid: 100, money_paid: 0 }), 'REDEEM PRODUCTS');
  assert.equal(invoiceStatusCopyText({ status: 'paid', credit_paid: 60, money_paid: 40 }), 'PAID + REDEEM PRODUCTS');
  assert.equal(invoiceStatusCopyText({ status: 'completed_foc' }), 'FOC');
  assert.equal(invoiceStatusCopyText({ status: 'partially_paid' }), 'PARTIALLY PAID');
  assert.equal(invoiceStatusText({ status: 'paid', credit_paid: 0.004, money_paid: 100 }), 'Paid', 'under a cent is nothing');
});

test('the opened invoice reads credit and money from its own payments, net of reversals', () => {
  const isCredit = p => p.credit;
  assert.deepEqual(creditAndMoneyOf([{ amount: 60, credit: true }, { amount: 40 }], isCredit), { credit_paid: 60, money_paid: 40 });
  assert.deepEqual(creditAndMoneyOf([{ amount: 100, credit: true }, { amount: 100, credit: true, entry_kind: 'correction_reversal' }, { amount: 100 }], isCredit),
    { credit_paid: 0, money_paid: 100 }, 'a credit payment corrected into cash is money');
  assert.equal(creditAndMoneyOf(null, isCredit), null, 'not read yet: no numbers, only the status');
});

test('the filter buttons: order, words, and what is asked of the database', () => {
  assert.deepEqual(STATUS_FILTERS.map(f => f[1]), ['All', 'Unpaid', 'Partially Paid', 'Paid', 'Redeem Products', 'FOC', 'Cancelled', 'Refunded']);
  assert.deepEqual(STATUS_FILTERS.map(f => f[0]), ['all', 'unpaid', 'partially_paid', 'paid_money', 'redeem_products', 'completed_foc', 'cancelled', 'refunded']);
});

test('FOC is the word of a completed FOC invoice everywhere', () => {
  assert.equal(INVOICE_STATUS_LABELS.completed_foc, 'FOC');
  assert.equal(STATUS_WORDS.completed_foc[0], 'FOC');
  assert.match(readFileSync('src/lib/invoices/correctionReview.ts', 'utf8'), /completed_foc: 'FOC'/);
});

test("the credit line on the copies: 'Redeem Products — <name>'", () => {
  assert.deepEqual({ ...PACKAGE_LINE_LABELS }, { credit_package: 'Redeem Products — Credit Package', premium_bundle: 'Redeem Products — Premium Bundle' });
});

test('every place uses the shared rules: list, opened invoice, filter, export, copies, customer timeline', () => {
  const page = readFileSync('src/pages/InvoicesPage.tsx', 'utf8');
  assert.match(page, /<td><InvoiceStatusBadges invoice=\{inv\} \/><\/td>/, 'the Status column');
  assert.match(page, /<InvoiceStatusBadges invoice=\{detailStatusLike\(\)\} \/>/, 'the opened invoice');
  assert.match(page, /creditAndMoneyOf\(detailPayments as any\[\], isWalletPayment\)/, "from the invoice's own payments");
  assert.match(page, /STATUS_FILTERS\.map\(\(\[value\]\) => value\)/, 'the filter buttons');
  assert.match(page, /header: 'Status', value: \(i: any\) => invoiceStatusText\(i\)/, 'the Excel export');
  assert.match(page, /status: invoiceStatusCopyText\(detailStatusLike\(\)\)/, 'the PDF and the image');
  assert.match(page, /<b class="statusword">\$\{esc\(invoiceStatusCopyText\(detailStatusLike\(\)\)\)\}<\/b>/, 'the printed halves');
  assert.match(page, /walletLineLabel\(paymentLabel\(p, 'Redeem Products'\)/, 'the credit line');
  const customers = readFileSync('src/pages/CustomersPage.tsx', 'utf8');
  assert.match(customers, /<InvoiceStatusBadges invoice=\{inv\}/, 'the Purchase timeline');
  assert.match(customers, /<div style=\{\{ fontWeight: 700 \}\}>Credit wallet<\/div>/, "the customer page's box keeps its name");
  const css = readFileSync('src/styles/globals.css', 'utf8');
  assert.match(css, /\.badge-blue \{/); assert.match(css, /\.badge-purple \{/);
});

test('no screen or copy names the way of paying Wallet', () => {
  for (const [file, gone] of [
    ['src/pages/InvoicesPage.tsx', ['Wallet Credit cannot', 'wallet credit; corrected', 'Each wallet method']],
    ['src/components/invoices/InvoiceFinancePanel.tsx', ['Wallet portions']],
    ['src/pages/PaymentMethodsPage.tsx', ["'Wallet credit'", 'one of the Wallet credit types', 'One of the Wallet credit types']],
    ['src/pages/TherapyPage.tsx', ['paid with wallet credit', 'own wallet method']],
    ['src/pages/ReportsPage.tsx', ['paid entirely with wallet credit', 'paid with wallet credit —', 'cash and wallet refunds']],
    ['src/lib/special/rentalReturn.ts', ["'Wallet credit cannot"]],
    ['src/lib/exchanges/rules.mjs', ['Wallet credit cannot']],
    ['src/lib/permissions/approvals.ts', ['out of wallet credit']],
    ['src/lib/paymentSummary.mjs', ['Wallet credit used', '(wallet credit)']],
  ]) {
    const text = readFileSync(file, 'utf8');
    for (const old of gone) assert.equal(text.includes(old), false, `${file} still says: ${old}`);
  }
});

// ---- the real page, on a made-up database ----
const page = await invoicesPage();
const { d } = page;
const tick = () => d.tick(3);
after(async () => { await d.unmount(); page.dom.window.close(); });
const text = el => el.textContent.replace(/\s+/g, ' ').trim();
const row = no => [...document.querySelectorAll('.table-wrap table tbody tr')].find(r => r.textContent.startsWith(no));
const statusOf = no => [...row(no).querySelectorAll('[data-label]')].map(b => b.getAttribute('data-label') + ':' + text(b));

/** INV-1..6 as the made-up database has them, with the two numbers of 576 on them. */
const withNumbers = () => {
  const t = madeUpTables();
  const set = (id, over) => Object.assign(t.invoices.find(i => i.id === id), over);
  set('one', { credit_paid: 0, money_paid: 100 });                       // INV-1 paid in money
  set('two', { credit_paid: 0, money_paid: 0 });                         // INV-2 unpaid
  set('part', { credit_paid: 30, money_paid: 70 });                      // INV-3 partly paid, with credit
  set('gone', { credit_paid: 0, money_paid: 60 });                       // INV-4 cancelled
  set('swap', { credit_paid: 0, money_paid: 0 });                        // INV-5 an exchange of S$0
  set('promo', { credit_paid: 500, money_paid: 0 });                     // INV-6 paid with credit only
  t.invoices.push({ ...t.invoices[0], id: 'mixed', invoice_no: 'INV-7', total_amount: 100, paid_amount: 100, credit_paid: 60, money_paid: 40 },
    { ...t.invoices[0], id: 'free', invoice_no: 'INV-8', status: 'completed_foc', total_amount: 0, paid_amount: 0, credit_paid: 0, money_paid: 0 });
  return t;
};

test('the list: one row of every kind, and the buttons above it', async () => {
  const db = await page.open({ tables: withNumbers() });
  await db.settle(tick);
  assert.deepEqual(statusOf('INV-1'), ['paid:Paid']);
  assert.deepEqual(statusOf('INV-2'), ['unpaid:Unpaid']);
  assert.deepEqual(statusOf('INV-3'), ['partially_paid:Partially Paid', 'redeem_products:Redeem Products']);
  assert.deepEqual(statusOf('INV-4'), ['cancelled:Cancelled']);
  assert.deepEqual(statusOf('INV-5'), ['paid:Paid']);
  assert.deepEqual(statusOf('INV-6'), ['redeem_products:Redeem Products']);
  assert.deepEqual(statusOf('INV-7'), ['paid:Paid', 'redeem_products:Redeem Products']);
  assert.deepEqual(statusOf('INV-8'), ['completed_foc:FOC']);
  const buttons = [...document.querySelectorAll('button')].map(b => text(b));
  const from = buttons.indexOf('All');
  assert.deepEqual(buttons.slice(from, from + 8), ['All', 'Unpaid', 'Partially Paid', 'Paid', 'Redeem Products', 'FOC', 'Cancelled', 'Refunded']);
  db.forget();
  await d.click([...document.querySelectorAll('button')].find(b => text(b) === 'Redeem Products'));
  await db.settle(tick);
  assert.equal(db.sent.at(-1).args.p_status ?? db.sent.filter(s => s.args?.p_status).at(-1)?.args.p_status, 'redeem_products');
  db.forget();
  await d.click([...document.querySelectorAll('button')].find(b => text(b) === 'Paid'));
  await db.settle(tick);
  assert.equal(db.sent.filter(s => s.args?.p_status).at(-1)?.args.p_status, 'paid_money');
});

test('a database without the two numbers: the list shows the status words as before', async () => {
  const db = await page.open();
  await db.settle(tick);
  assert.deepEqual(statusOf('INV-1'), ['paid:Paid']);
  assert.deepEqual(statusOf('INV-3'), ['partially_paid:Partially Paid']);
});

test('the opened invoice paid with credit only says Redeem Products, from its own payments', async () => {
  const t = withNumbers();
  t.invoice_payments = t.invoice_payments.filter(p => p.invoice_id !== 'promo');
  t.invoice_payments.push({ id: 'pay-promo-w', invoice_id: 'promo', payment_method_id: 'wallet', amount: 500, entry_kind: 'receipt', corrects_payment_id: null,
    created_at: '2026-12-20T03:00:00Z', effective_at: '2026-12-20T03:00:00Z', payment_methods: { name: 'Paid Credit' } });
  const db = await page.open({ tables: t });
  await db.settle(tick);
  await d.click(d.button('View', row('INV-6')));
  await db.settle(tick); await tick();
  const dialog = [...document.querySelectorAll('[role="dialog"]')].at(-1);
  assert.deepEqual([...dialog.querySelectorAll('[data-label]')].map(b => text(b)), ['Redeem Products']);
});
