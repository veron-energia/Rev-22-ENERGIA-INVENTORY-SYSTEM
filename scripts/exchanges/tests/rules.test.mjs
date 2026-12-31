// What the Exchanges page asks before it sends an exchange (408, 424, 568).
//
// Run: node --test scripts/exchanges/tests/rules.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import {
  exchangePaymentMethods, componentsExchanged, bundleLineBlock, exchangePaymentProblem,
  exchangePaymentRowProblem, bundleQuoteFromRpc, affiliateHint, exchangeServerWords,
  creditPreviewFromRpc, productLinesCredit, componentCredit, creditBasisText,
  itemsCredit, itemPicksProblem, itemsProductType,
  dueAfterDiscount, exchangeDiscountProblem, EXCHANGE_DISCOUNT_REASON_MAX,
  exchangeDay, displayDay, instalmentLabelFrom,
  saleDay, exchangeDateFloor, exchangeDateProblem, exchangeDateHint, standingPayments,
} from '../../../src/lib/exchanges/rules.mjs';

test('no Wallet method, inactive or deleted method pays an exchange', () => {
  const methods = [
    { id: 'cash', name: 'Cash', is_active: true, deleted_at: null, is_wallet_credit: false },
    { id: 'w', name: 'Wallet — Exchange Credit', is_active: true, deleted_at: null, is_wallet_credit: true },
    { id: 'old', name: 'Old card', is_active: false, deleted_at: null },
    { id: 'gone', name: 'Gone', is_active: true, deleted_at: '2026-01-01T00:00:00Z' },
    { id: 'card', name: 'Card' },
  ];
  assert.deepEqual(exchangePaymentMethods(methods).map(m => m.id), ['cash', 'card']);
  assert.deepEqual(exchangePaymentMethods(null), []);
});

test('a whole bundle is one bundle whose items were not exchanged on their own', () => {
  const line = { quantity: 1, exchanged_at: null, component_exchanged: null };
  assert.equal(bundleLineBlock(line, 'bundle'), null);
  assert.equal(bundleLineBlock(line, 'items'), null);
  assert.equal(bundleLineBlock({ ...line, exchanged_at: '2026-10-09' }, 'items'), 'already exchanged');
  assert.equal(bundleLineBlock({ ...line, exchanged_at: '2026-10-09' }, 'bundle'), 'already exchanged');
  assert.equal(bundleLineBlock({ ...line, quantity: 2 }, 'bundle'), '2 bundles on this line: return its items under Items');
  assert.equal(bundleLineBlock({ ...line, quantity: 2 }, 'items'), null);
  const swapped = { ...line, component_exchanged: [{ product_id: 'p-a', qty: 1, exchange_id: 'ex' }] };
  assert.equal(bundleLineBlock(swapped, 'bundle'), 'an item was already exchanged on its own: return its other items under Items');
  assert.equal(bundleLineBlock(swapped, 'items'), null);
  assert.deepEqual(componentsExchanged(swapped), ['p-a']);
  assert.deepEqual(componentsExchanged(line), []);
});

test('nothing when nothing is due, never more than is due, a whole bundle exactly', () => {
  assert.match(exchangePaymentProblem({ due: 0, received: 50, exact: true }), /^Nothing is due .*\(S\$50\.00 entered\)/);
  assert.match(exchangePaymentProblem({ due: 0, received: 5, exact: false }), /^Nothing is due/);
  assert.equal(exchangePaymentProblem({ due: 0, received: 0, exact: true }), null);
  assert.equal(exchangePaymentProblem({ due: 160, received: 160, exact: true }), null);
  assert.equal(exchangePaymentProblem({ due: 160, received: 159.999, exact: true }), null);
  assert.equal(exchangePaymentProblem({ due: 160, received: 100, exact: true }),
    'This exchange needs exactly S$160.00 paid now (S$100.00 entered).');
  assert.equal(exchangePaymentProblem({ due: 160, received: 200, exact: true }),
    'Payments (S$200.00) are more than the S$160.00 due.');
  // product and component exchanges: the whole charge is taken now too; an
  // instalment only labels it (no "balance stays owed")
  assert.equal(exchangePaymentProblem({ due: 20, received: 5, exact: false }),
    'S$15.00 of the S$20.00 due is not entered yet. All of it is taken now; an instalment only records how it is paid.');
  assert.equal(exchangePaymentProblem({ due: 20, received: 20, exact: false }), null);
});

// ── 568 (the Owner, 24 Dec 2026): a manual discount on what is left to pay ─
test('a manual discount comes off the additional charge, to the cent, never below nothing', () => {
  assert.equal(dueAfterDiscount(297.8, 97.8), 200);
  assert.equal(dueAfterDiscount(0.3, 0.1), 0.2);
  assert.equal(dueAfterDiscount(20, 20), 0);
  assert.equal(dueAfterDiscount(20, 30), 0, 'more than the charge is refused, never paid back');
  assert.equal(dueAfterDiscount(20, -5), 20);
  for (const none of ['', null, undefined, 0, 'x']) assert.equal(dueAfterDiscount(20, none), 20);
  assert.equal(dueAfterDiscount(0, 5), 0);
});

test('a manual discount is never more than the charge, in whole cents, with an internal reason', () => {
  const problem = (charge, discount, reason = 'Goodwill') => exchangeDiscountProblem({ charge, discount, reason });
  assert.equal(problem(20, 5), null);
  assert.equal(problem(20, 20), null, 'all of the charge');
  assert.equal(problem(1131.35, 1131.35), null);
  assert.equal(problem(20, 0.1 + 0.2), null, 'a cent figure that is not exact in binary');
  // no discount: nothing to say, and no reason asked
  for (const none of ['', null, undefined, 0, '0']) assert.equal(problem(20, none, ''), null);
  // nothing is due: the page shows no discount and sends none
  assert.equal(problem(0, 5, ''), null);
  assert.equal(problem(20, 20.01), 'The manual discount (S$20.01) is more than the additional charge (S$20.00).');
  assert.equal(problem(20, -1), 'The manual discount cannot be negative.');
  assert.equal(problem(20, 1.005), 'Enter the manual discount in dollars and cents.');
  assert.equal(problem(20, 'abc'), 'Enter the manual discount in dollars and cents.');
  assert.equal(problem(20, 5, ''), 'Give the internal reason for this manual discount.');
  assert.equal(problem(20, 5, '   '), 'Give the internal reason for this manual discount.');
  assert.equal(problem(20, 5, null), 'Give the internal reason for this manual discount.');
  assert.equal(EXCHANGE_DISCOUNT_REASON_MAX, 300, 'as on the invoice form');
  assert.equal(problem(20, 5, 'a'.repeat(300)), null);
  assert.equal(problem(20, 5, 'a'.repeat(301)), 'The reason for the manual discount can be at most 300 characters.');
});

test('every payment row with an amount has a method an exchange may use', () => {
  const allowed = ['cash', 'card'];
  assert.equal(exchangePaymentRowProblem([{ payment_method_id: 'cash', amount: 20 }], allowed, 'instalment'), null);
  // left on "— Method —": counted as received, never sent
  assert.equal(exchangePaymentRowProblem([{ payment_method_id: 'cash', amount: 10 }, { payment_method_id: '', amount: 10 }], allowed, 'instalment'),
    'Choose a payment method for the S$10.00 entered, or remove that payment.');
  assert.equal(exchangePaymentRowProblem([{ payment_method_id: null, amount: '7.5' }], allowed, 'instalment'),
    'Choose a payment method for the S$7.50 entered, or remove that payment.');
  // an empty row with nothing in it is harmless (it is not sent)
  assert.equal(exchangePaymentRowProblem([{ payment_method_id: '', amount: 0 }], allowed, 'instalment'), null);
  // wallet credit (not in the allowed list) and a negative amount
  assert.equal(exchangePaymentRowProblem([{ payment_method_id: 'wallet', amount: 20 }], allowed, 'instalment'),
    'Choose a payment method for each payment. Redeem Products cannot pay an exchange.');
  assert.equal(exchangePaymentRowProblem([{ payment_method_id: 'cash', amount: 30 }, { payment_method_id: 'card', amount: -10 }], allowed, 'instalment'),
    'A payment amount cannot be negative.');
  // the Instalment choice names its real method in its own fields (portionProblem)
  assert.equal(exchangePaymentRowProblem([{ payment_method_id: 'instalment', amount: 20 }], allowed, 'instalment'), null);
  assert.equal(exchangePaymentRowProblem(null, allowed, 'instalment'), null);
});

test('the preview is read with every number a number', () => {
  assert.equal(bundleQuoteFromRpc(null), null);
  const q = bundleQuoteFromRpc({ problem: null, credit: '200', replacement: 360, topup: '160.00', nonrefundable: 0,
    returned: [{ product_id: 'p-a', name: 'A', quantity: '1' }], replacement_items: null });
  assert.deepEqual(q, { problem: null, credit: 200, replacement: 360, topup: 160, nonrefundable: 0,
    todays_value: null, paid: null,
    returned: [{ product_id: 'p-a', name: 'A', quantity: 1 }], replacement_items: [] });
  // the bundle's price today (568: what it counts for), and what was paid
  const q2 = bundleQuoteFromRpc({ problem: null, credit: '200', todays_value: '200.00', paid: 150, replacement: 360, topup: 160 });
  assert.equal(q2.todays_value, 200); assert.equal(q2.paid, 150); assert.equal(q2.credit, 200);
  assert.equal(bundleQuoteFromRpc({ problem: 'Bundle "X" has ended' }).problem, 'Bundle "X" has ended');
});

test('455: the server\'s "Bundle component" reads as Items, the mode\'s name on the page', () => {
  // exchange_bundle_quote's four messages that name the old mode (408, as on production at 450)
  const pairs = [
    ['An item of this bundle was already exchanged on its own (EXC-T-0001), so the whole bundle can no longer be exchanged. Exchange its other items with Bundle component instead.',
     'An item of this bundle was already exchanged on its own (EXC-T-0001), so the whole bundle can no longer be exchanged. Exchange its other items under Items instead.'],
    ['This line holds 2 bundles. A whole-bundle exchange swaps exactly one bundle, so it cannot be used on this line. Exchange its items with Bundle component instead.',
     'This line holds 2 bundles. A whole-bundle exchange swaps exactly one bundle, so it cannot be used on this line. Exchange its items under Items instead.'],
    ['Items of this bundle were chosen at the till. A whole-bundle exchange cannot take back or hand over chosen items yet; use Bundle component.',
     'Items of this bundle were chosen at the till. A whole-bundle exchange cannot take back or hand over chosen items yet; exchange item by item under Items instead.'],
    ['Bundle "XM Pick" has items chosen at the till. A whole-bundle exchange cannot take back or hand over chosen items yet; use Bundle component.',
     'Bundle "XM Pick" has items chosen at the till. A whole-bundle exchange cannot take back or hand over chosen items yet; exchange item by item under Items instead.'],
  ];
  for (const [server, page] of pairs) {
    assert.equal(exchangeServerWords(server), page);
    assert.equal(bundleQuoteFromRpc({ problem: server }).problem, page, 'the preview\'s problem too');
  }
  assert.equal(exchangeServerWords('Bundle "X" has ended'), 'Bundle "X" has ended', 'other messages as sent');
  assert.equal(exchangeServerWords(null), null);
});

test('the affiliate line says what an exchange left empty is credited to', () => {
  // 572: the customer's referrer earns on such an exchange as on the sale, unless the sale says "None".
  assert.equal(affiliateHint(null),
    "No affiliate was chosen on the original sale. Left empty, this exchange is credited like the sale: to the customer's referrer, if there is one, or to nobody if the sale says None.");
  assert.equal(affiliateHint({ affiliate: 'Pat Referrer', affiliate_inherited_id: 'ca-1' }),
    "Left empty, this exchange keeps the original sale's affiliate (Pat Referrer).");
  assert.equal(affiliateHint({ affiliate: 'Pat Referrer', affiliate_inherited_id: null }),
    'Original sale: Pat Referrer (no longer eligible), so left empty this exchange has no affiliate.');
});

// ── 424; 568: the credit is the price today ───────────────────────────────
const PREVIEW = {
  lines: [
    { invoice_item_id: 'li-a', line_kind: 'product', quantity: 1, todays: '100.00', paid: '75.00', credit: '100.00' },
    { invoice_item_id: 'li-d', line_kind: 'product', quantity: 2, todays: 100, paid: 120, credit: 100 },
    { invoice_item_id: 'li-x', line_kind: 'product', quantity: 1, todays: null, paid: 50, credit: null },
    { invoice_item_id: 'li-ab', line_kind: 'promotion', quantity: 1, todays: 200, paid: 150, credit: 200,
      components: [{ product_id: 'p-a', quantity: 2, options: [
        { quantity: 1, todays: 100, paid: 75, credit: 100 }, { quantity: 2, todays: 200, paid: 150, credit: 200 }] }] },
  ],
};

test('the credit preview is read with every number a number, a missing price as null', () => {
  assert.equal(creditPreviewFromRpc(null), null);
  assert.equal(creditPreviewFromRpc({ problem: 'x' }), null);
  const p = creditPreviewFromRpc(PREVIEW);
  assert.deepEqual(p.lines[0], { invoice_item_id: 'li-a', line_kind: 'product', quantity: 1, todays: 100, paid: 75, credit: 100, components: [] });
  assert.equal(p.lines[2].credit, null);
  assert.equal(p.lines[3].components[0].options[1].credit, 200);
});

test('the chosen lines count for what the server says each does; a line with no price stops it', () => {
  const p = creditPreviewFromRpc(PREVIEW);
  assert.deepEqual(productLinesCredit(p, ['li-a']), { todays: 100, paid: 75, credit: 100, missing: false });
  assert.deepEqual(productLinesCredit(p, ['li-a', 'li-d']), { todays: 200, paid: 195, credit: 200, missing: false });
  assert.equal(productLinesCredit(p, ['li-a', 'li-x']).credit, null);
  assert.equal(productLinesCredit(p, ['li-a', 'li-x']).missing, true);
  assert.equal(productLinesCredit(null, ['li-a']).missing, true, 'no preview: nothing can be valued');
  assert.deepEqual(productLinesCredit(p, []), { todays: 0, paid: 0, credit: 0, missing: false });
  assert.deepEqual(componentCredit(p, 'li-ab', 'p-a', 2), { todays: 200, paid: 150, credit: 200 });
  assert.equal(componentCredit(p, 'li-ab', 'p-a', 3), null);
  assert.equal(componentCredit(p, 'li-ab', 'p-z', 1), null);
});

test('568: the page says a returned item counts for its price today, whatever was paid', () => {
  const today = 'Each returned item counts for its price today, also when it was discounted or free.';
  assert.equal(creditBasisText({ todays: 100, paid: 75, credit: 100 }), today);
  assert.equal(creditBasisText({ todays: 80, paid: 100, credit: 80 }), today);
  assert.equal(creditBasisText({ todays: 100, paid: 0, credit: 100 }), today, 'a free item too');
  // a whole bundle: its own price, not its items'
  assert.equal(creditBasisText({ todays: 2048, paid: 994, credit: 2048 }, true),
    'The returned bundle counts for its own price today, also when it was discounted or free.');
  assert.equal(creditBasisText({ todays: null, paid: 50, credit: null }), 'No price at this store, so it cannot be valued here.');
  assert.equal(creditBasisText({ todays: null, paid: 50, credit: null }, true), 'No price at this store, so it cannot be valued here.');
  assert.equal(creditBasisText(null), '');
});

test('an exchange is dated by its exchange date, else the Singapore day it was saved', () => {
  assert.equal(exchangeDay({ exchange_date: '2026-10-05', created_at: '2026-10-08T03:00:00Z' }), '2026-10-05');
  // 01:30 on 9 Oct in Singapore is still 8 Oct in UTC
  assert.equal(exchangeDay({ exchange_date: null, created_at: '2026-10-08T17:30:00Z' }), '2026-10-09');
  assert.equal(exchangeDay({}), '');
  assert.equal(displayDay('2026-10-09'), '9 Oct 2026');
  assert.equal(displayDay('2026-13-01'), '');
  assert.equal(displayDay(''), '');
});

test('the instalment label is the last Instalment row with money and a method', () => {
  const rows = [
    { payment_method_id: 'cash', amount: 10 },
    { payment_method_id: 'instalment', amount: 50, instalment: { method_id: 'card', months: 6 } },
    { payment_method_id: 'instalment', amount: 0, instalment: { method_id: 'atome', months: 3 } },
  ];
  assert.deepEqual(instalmentLabelFrom(rows, 'instalment'), { method_id: 'card', months: 6 });
  assert.deepEqual(instalmentLabelFrom([...rows, { payment_method_id: 'instalment', amount: 5, instalment: { method_id: 'grab', months: '12' } }], 'instalment'),
    { method_id: 'grab', months: 12 });
  assert.equal(instalmentLabelFrom([{ payment_method_id: 'cash', amount: 10 }], 'instalment'), null);
  assert.equal(instalmentLabelFrom([{ payment_method_id: 'instalment', amount: 10, instalment: { method_id: '', months: 6 } }], 'instalment'), null);
  assert.equal(instalmentLabelFrom(null, 'instalment'), null);
});

test('570: the payments that stand on an invoice: not a reversal, nor what one reversed', () => {
  const p = (id, entry_kind, corrects_payment_id = null) => ({ id, entry_kind, corrects_payment_id });
  const ids = rows => standingPayments(rows).map(x => x.id);
  assert.deepEqual(ids([p('a', 'receipt'), p('b', null), { id: 'c' }]), ['a', 'b', 'c'], 'nothing corrected');
  // a taken off; b replaced by b2 and b3; b3 replaced in its turn by b4
  assert.deepEqual(ids([p('a', 'receipt'), p('ra', 'correction_reversal', 'a'), p('b', 'receipt'), p('rb', 'correction_reversal', 'b'), p('b2', 'correction_replacement', 'b'),
    p('b3', 'correction_replacement', 'b'), p('rb3', 'correction_reversal', 'b3'), p('b4', 'correction_replacement', 'b3')]), ['b2', 'b4']);
  assert.deepEqual([ids(null), ids(undefined), ids([])], [[], [], []]);
  // by the day received; the one taken with the exchange has no day but the one it was recorded on
  const at = (id, created_at, effective_at = null) => ({ id, created_at, effective_at });
  const deposit = at('deposit', '2026-12-20T07:00:00+00:00');
  assert.deepEqual(ids([at('late', '2026-12-23T02:00:00+00:00', '2026-12-21T04:00:00+00:00'), at('balance', '2026-12-22T09:00:00+00:00', '2026-12-22T04:00:00+00:00'), deposit]), ['deposit', 'late', 'balance']);
  // the same day in Singapore: as recorded, though the later one carries noon; after midnight there it is the next day
  assert.deepEqual(ids([at('evening', '2026-12-20T10:00:00.5+00:00', '2026-12-20T04:00:00+00:00'), deposit]), ['deposit', 'evening']);
  assert.deepEqual(ids([at('b', '2026-12-20T16:30:00+00:00'), at('a', '2026-12-21T09:00:00+00:00', '2026-12-20T04:00:00+00:00')]), ['a', 'b']);
  const given = [at('z', '2026-12-22T01:00:00Z'), deposit]; standingPayments(given);
  assert.deepEqual(given.map(x => x.id), ['z', 'deposit'], 'the rows given stay as they were');
});

test('424: an exchange is dated from the 1st of this month, never before the original sale', () => {
  // the original sale's day: its invoice date, else the Singapore day it was made
  assert.equal(saleDay({ business_date: '2026-10-06', created_at: '2026-10-08T03:00:00Z' }), '2026-10-06');
  assert.equal(saleDay({ business_date: null, created_at: '2026-10-08T17:30:00Z' }), '2026-10-09');
  assert.equal(saleDay(null), '');
  // the earliest day: the 1st of this month, or the sale's day if later
  assert.equal(exchangeDateFloor('2026-10-09', '2026-09-28'), '2026-10-01');
  assert.equal(exchangeDateFloor('2026-10-09', '2026-10-06'), '2026-10-06');
  assert.equal(exchangeDateFloor('2026-10-09', ''), '2026-10-01');
  assert.equal(exchangeDateFloor('2026-11-01', '2026-10-30'), '2026-11-01');
  // what is refused, and why
  assert.equal(exchangeDateProblem('', '2026-10-09', '2026-10-06'), null);
  assert.equal(exchangeDateProblem('2026-10-07', '2026-10-09', '2026-10-06'), null);
  assert.equal(exchangeDateProblem('2026-10-09', '2026-10-09', '2026-10-06'), null);
  assert.equal(exchangeDateProblem('2026-10-10', '2026-10-09', '2026-10-06'), 'An exchange cannot be dated in the future.');
  assert.equal(exchangeDateProblem('2026-09-30', '2026-10-09', '2026-09-28'),
    'An exchange can be dated from the 1st of this month (1 Oct 2026) at the earliest. An earlier month may already be in Xero.');
  assert.equal(exchangeDateProblem('2026-10-05', '2026-10-09', '2026-10-06'),
    'An exchange cannot be dated before the original sale (6 Oct 2026).');
  assert.equal(exchangeDateProblem('2026-10-31', '2026-11-01', '2026-10-30'),
    'An exchange can be dated from the 1st of this month (1 Nov 2026) at the earliest. An earlier month may already be in Xero.');
  assert.equal(exchangeDateProblem('9/10/2026', '2026-10-09', ''), 'Choose a valid exchange date.');
  // the line under the date says which day the sale counts on
  assert.equal(exchangeDateHint('2026-10-07', '2026-10-09'),
    'This exchange counts on 7 Oct 2026 in the sales reports, commission and Xero, not on the day you save it.');
  assert.equal(exchangeDateHint('2026-10-09', '2026-10-09'),
    'The replacement sale counts on this date in the sales reports, commission and Xero.');
  assert.equal(exchangeDateHint('', '2026-10-09'),
    'The replacement sale counts on this date in the sales reports, commission and Xero.');
});

// ── 455 (the Owner, 22 Oct 2026, "Both kinds, any mix") ───────────────────
test('plain lines and items of bundles count together, each for its price today', () => {
  const p = creditPreviewFromRpc(PREVIEW);
  // li-a 100, li-d 100, and A x1 of the bundle 100
  assert.deepEqual(itemsCredit(p, ['li-a', 'li-d'], [{ invoice_item_id: 'li-ab', product_id: 'p-a', quantity: 1 }]),
    { todays: 300, paid: 270, credit: 300, missing: false });
  // items of a bundle alone, as componentCredit gives them
  assert.deepEqual(itemsCredit(p, [], [{ invoice_item_id: 'li-ab', product_id: 'p-a', quantity: 2 }]),
    { todays: 200, paid: 150, credit: 200, missing: false });
  // the same as productLinesCredit with no items of bundles
  assert.deepEqual(itemsCredit(p, ['li-a', 'li-d'], []), productLinesCredit(p, ['li-a', 'li-d']));
  // an item of a bundle with no figures (more than it holds, or not in it), or a line with no price
  assert.equal(itemsCredit(p, ['li-a'], [{ invoice_item_id: 'li-ab', product_id: 'p-a', quantity: 3 }]).credit, null);
  assert.equal(itemsCredit(p, [], [{ invoice_item_id: 'li-ab', product_id: 'p-z', quantity: 1 }]).missing, true);
  assert.equal(itemsCredit(p, ['li-x'], [{ invoice_item_id: 'li-ab', product_id: 'p-a', quantity: 1 }]).missing, true);
  assert.equal(itemsCredit(null, [], [{ invoice_item_id: 'li-ab', product_id: 'p-a', quantity: 1 }]).missing, true);
  assert.deepEqual(itemsCredit(p, null, null), { todays: 0, paid: 0, credit: 0, missing: false });
});

test('each bundle item once, up to what its line holds, not exchanged before', () => {
  const lines = [
    { id: 'li-ab', quantity: 2, exchanged_at: null, component_exchanged: null },
    { id: 'li-old', quantity: 1, exchanged_at: null, component_exchanged: [{ product_id: 'p-a', qty: 1, exchange_id: 'ex' }] },
    { id: 'li-gone', quantity: 1, exchanged_at: '2026-10-20', component_exchanged: null },
  ];
  const held = { 'li-ab': [{ product_id: 'p-a', quantity: 2 }, { product_id: 'p-b', quantity: 2 }],
                 'li-old': [{ product_id: 'p-a', quantity: 1 }, { product_id: 'p-b', quantity: 1 }],
                 'li-gone': [{ product_id: 'p-a', quantity: 1 }] };
  const name = id => ({ 'p-a': 'XM A', 'p-b': 'XM B' })[id];
  const pick = (line, product, quantity) => ({ invoice_item_id: line, product_id: product, quantity });
  assert.equal(itemPicksProblem([], lines, held, name), null);
  assert.equal(itemPicksProblem([pick('li-ab', 'p-a', 2), pick('li-ab', 'p-b', 1), pick('li-old', 'p-b', 1)], lines, held, name), null);
  assert.equal(itemPicksProblem([pick('li-ab', 'p-a', 3)], lines, held, name), 'The bundle holds 2 of XM A.');
  assert.equal(itemPicksProblem([pick('li-ab', 'p-a', 0)], lines, held, name), 'Enter how many XM A come back: a whole number, at least 1.');
  assert.equal(itemPicksProblem([pick('li-ab', 'p-a', 1.5)], lines, held, name), 'Enter how many XM A come back: a whole number, at least 1.');
  assert.equal(itemPicksProblem([pick('li-ab', 'p-a', 1), pick('li-ab', 'p-a', 1)], lines, held, name), 'XM A is ticked twice.');
  assert.equal(itemPicksProblem([pick('li-old', 'p-a', 1)], lines, held, name), 'XM A of that bundle has already been exchanged.');
  assert.equal(itemPicksProblem([pick('li-gone', 'p-a', 1)], lines, held, name), 'XM A: its bundle was already exchanged whole.');
  assert.equal(itemPicksProblem([pick('li-ab', 'p-z', 1)], lines, held, name), 'The bundle holds 0 of That item.');
  assert.equal(itemPicksProblem([pick('li-none', 'p-a', 1)], lines, held, name), 'XM A is not in a bundle on this invoice.');
});

test('everything ticked is one product type, own or third-party', () => {
  const type = id => ({ a: 'own', b: 'own', t: 'third_party' })[id];
  assert.equal(itemsProductType([], type), null);
  assert.equal(itemsProductType(['a', 'b'], type), 'own');
  assert.equal(itemsProductType(['t'], type), 'third_party');
  assert.equal(itemsProductType(['a', 't'], type), 'MIXED');
});
