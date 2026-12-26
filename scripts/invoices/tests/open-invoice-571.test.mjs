// Opening an invoice (571): two requests side by side instead of about thirty
// in up to five rounds, and the same window as before for every role, whatever
// the order the answers come in, whichever of them fails, and on a database
// without invoice_open. The page's own code, on a made-up database.
//
//   node --test scripts/invoices/tests/open-invoice-571.test.mjs
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { invoicesPage } from '../made-up-invoices.mjs';

const page = await invoicesPage();
const { d } = page;
const tick = () => d.tick(3);
after(async () => { await d.unmount(); page.dom.window.close(); });

const OPEN = 'invoice_open', LISTS = 'app_lists', LIST = 'invoice_list_view';
const NUMBERS = ['INV-1', 'INV-2', 'INV-3', 'INV-4', 'INV-5', 'INV-6'];
const TIMEOUT = { code: '57014', message: 'canceling statement due to statement timeout' };
const row = no => [...document.querySelectorAll('.table-wrap table tbody tr')].find(r => r.textContent.startsWith(no));
const view = no => d.click(d.button('View', row(no)));
const text = el => el.textContent.replace(/\s+/g, ' ').trim();
/** The window on top: its text, its buttons with what they say when off, and what stands in its fields. Text only. */
const top = () => [...document.querySelectorAll('[role="dialog"]')].at(-1) ?? null;
const seen = () => (top() ? text(top()) : 'no window');
const whole = () => (top() ? JSON.stringify([seen(), [...top().querySelectorAll('button')].map(b => `${text(b)}|${b.disabled}|${b.title}`),
  [...top().querySelectorAll('input,select,textarea')].map(f => `${f.value}|${f.disabled}|${[...(f.options ?? [])].map(o => o.textContent)}`)]) : 'no window');
const close = async () => {
  await d.click(top().querySelector('[aria-label="Close"]')); await tick();
  const sure = d.button('Discard changes') ?? d.button('Discard'); if (sure) { await d.click(sure); await tick(); }
  assert.equal(seen(), 'no window');
};
/** Whether a copy can be made and the invoice corrected (an unpaid one: edited). */
const ready = () => {
  const off = [...['Print', 'PDF', 'Image'].map(name => d.button(name, top())), d.button('Correct Invoice', top()) ?? d.button('Edit Invoice', top())].map(b => b?.disabled);
  assert.ok(off.every(x => x === off[0]), `one rule for all of them: ${off}`);
  return off[0] === false;
};
/** Make one part of an answer fail. */
const failing = (db, view, part, why = TIMEOUT) => { const was = db.views[view]; db.views[view] = a => ({ ...was(a), [part]: () => { throw why; } }); return () => { db.views[view] = was; }; };
const opened = async options => { const db = await page.open(options); await db.settle(tick); db.forget(); return db; };
/** As another tab of this browser says that these invoices changed. */
const changedElsewhere = async ids => {
  const tab = new BroadcastChannel('energia:invoices');
  tab.postMessage({ type: 'invoices-changed', ids, from: 'another tab' });
  await new Promise(r => setTimeout(r, 20)); tab.close(); await tick();
};

for (const role of ['owner', 'manager', 'staff', 'inventory_manager']) {
  test(`${role}: two requests that go out together, and nothing after them; every invoice looks the same both ways`, async () => {
    const looks = [];
    for (const with571 of [true, false]) {
      const db = await opened({ role, with571 });
      for (const [n, no] of NUMBERS.entries()) {
        db.forget();
        await view(no); await db.settle(tick);
        looks.push(whole());
        if (!with571) continue;
        assert.deepEqual(db.rounds, [[OPEN, OPEN]], no);
        const asked = db.sent.flatMap(s => s.args.p_parts), manages = role === 'owner' || role === 'manager';
        assert.equal(new Set(asked).size, asked.length, 'nothing twice');
        assert.deepEqual(['rentals_awaiting_return', 'benefit_review', 'document_links', 'staff_may_correct', 'warehouses'].filter(p => asked.includes(p)),
          [...(manages ? ['rentals_awaiting_return', 'benefit_review', 'document_links'] : []), ...(role === 'staff' ? ['staff_may_correct'] : []), ...(n === 0 ? ['warehouses'] : [])],
          'what a role may not read is not asked for, and the warehouses once');
        await close();
        continue;
      }
      if (!with571) assert.ok(db.sent.length > 20 && !db.sent.some(s => s.name === OPEN), 'known not to be there since the first invoice');
    }
    for (const [n, no] of NUMBERS.entries()) assert.equal(looks[n + 6], looks[n], no);
    assert.ok(looks[0].includes('Invoice INV-1') && looks[0].includes('Thank you, One'));
  });
}

test('without invoice_open: only the reads that need the row or the lines wait for them', async () => {
  const db = await opened({ with571: false });
  await view('INV-2'); await db.settle(tick);
  assert.deepEqual(db.rounds[0], [OPEN, OPEN]);
  assert.equal(db.rounds.length, 3);
  assert.deepEqual([...db.rounds[2]].sort(), ['customer_credit_balances', 'customers', 'invoice_credit_receivers', 'invoice_promotion_selections', 'invoice_wallet_availability']);
  assert.equal(new Set(db.rounds[1]).size, db.rounds[1].length, 'nothing twice');
});

test('the answers in any order give the same window', async () => {
  for (const with571 of [true, false]) {
    const looks = [];
    for (const backwards of [false, true]) {
      const db = await opened({ with571 });
      for (const no of NUMBERS) { await view(no); await db.settle(tick, { backwards }); looks.push(whole()); await close(); }
    }
    assert.deepEqual(looks.slice(6), looks.slice(0, 6));
  }
});

test('copies and Correct Invoice wait for what they are made of, and for nothing else', async () => {
  const db = await opened();
  await view('INV-1');
  assert.equal(seen(), 'no window', 'not from the short row of the list');
  db.answer(OPEN, { last: true }); await tick();
  assert.equal(seen(), 'no window');
  db.answer(OPEN); await tick();
  assert.ok(ready());
  await close();
  await view('INV-1'); db.answer(OPEN); await tick();
  assert.ok(ready(), 'what stands beside it is still on its way');
  assert.ok(!seen().includes('Links open')); assert.deepEqual(db.out(), [OPEN]);
  await db.settle(tick);
  assert.ok(ready() && seen().includes('Figures of one'));
});

// Each part's own read. Invoice: one on which the part shows something.
const VIEW = { names: 'invoice_display_names', goods: 'invoice_goods_status', bill_to: 'invoice_bill_to_source', payment_sources: 'invoice_payment_credit_sources', items: 'invoice_items', payments: 'invoice_payments',
  service_staff: 'invoice_service_staff', financial: 'invoice_financial_position', event_guests: 'invoice_event_guests', refunds: 'invoice_refunds', promotion_items: 'promotion_items',
  promotion_selections: 'invoice_promotion_selections', vouchers: 'vouchers', exchange: 'exchange_invoice_details', revisions: 'invoice_revisions', customer: 'customers' };
const REST = { effective_affiliate: 'invoice_effective_affiliate', revision_history: 'invoice_revision_history', request: 'invoice_request_status', credit_balances: 'customer_credit_balances',
  wallet_availability: 'invoice_wallet_availability', credit_receivers: 'invoice_credit_receivers', cancel_plan: 'invoice_action_plan', refund_options: 'invoice_refund_options', waiting_sales: 'special_sales',
  waiting_rentals: 'rentals', rentals_awaiting_return: 'invoice_rentals_awaiting_return', benefit_review: 'invoice_benefit_review_options', document_links: 'document_links', warehouses: 'warehouses' };
const { items: _lines, payments: _paid, ...BESIDE } = { ...VIEW, ...REST };
test('one part that cannot be read: the window without it, the same both ways, and it never stops a copy', async () => {
  const looks = { true: {}, false: {} };
  for (const with571 of [true, false]) {
    for (const [part, own] of Object.entries(BESIDE)) {
      const db = await opened({ with571 });
      if (with571) failing(db, OPEN, part); else db.fail[own] = TIMEOUT;
      for (const no of NUMBERS) {
        await view(no); await db.settle(tick);
        assert.ok(ready(), `${part} on ${no}`);
        looks[with571][`${part} ${no}`] = whole();
        await close();
      }
    }
  }
  assert.deepEqual(looks[true], looks[false]);
  const says = (part, no) => looks[true][`${part} ${no}`];
  assert.ok(says('goods', 'INV-3').includes(`The goods on this invoice could not be read (${TIMEOUT.message}). Reload the invoice before recording a part payment.`));
  assert.ok(!says('refunds', 'INV-3').includes('returned to wallet'));
  assert.ok(says('credit_balances', 'INV-3').includes('Record Payment'));
});

test('the invoice’s own row, its lines or its payments cannot be read: it says so and nothing is made from the rest; Reload reads it', async () => {
  const looks = [];
  const part = name => db => failing(db, OPEN, name), table = name => db => { db.fail[name] = TIMEOUT; return () => delete db.fail[name]; };
  for (const [with571, break_] of [[true, part('invoice')], [true, part('items')], [true, part('payments')], [true, db => { db.fail[OPEN] = { status: 500, error: TIMEOUT }; return () => delete db.fail[OPEN]; }],
    [false, table('invoices')], [false, table('invoice_items')], [false, table('invoice_payments')]]) {
    const db = await opened({ with571 });
    const mend = break_(db);
    await view('INV-3'); await db.settle(tick);
    assert.ok(seen().startsWith('Invoice INV-3') && seen().includes(`This invoice could not be reloaded (${TIMEOUT.message}). Try again, or close and reopen it.`));
    assert.ok(!ready());
    await d.click(d.button('Reload', top())); await db.settle(tick);
    assert.ok(!ready() && seen().includes('could not be reloaded'), 'still not');
    mend();
    await d.click(d.button('Reload', top())); await db.settle(tick);
    assert.ok(ready() && !seen().includes('could not be reloaded'));
    looks.push(whole());
  }
  for (const look of looks) assert.equal(look, looks[0]);
});

test('opened by a link while its lines or its payments cannot be read: it opens and says so, as from the list', async () => {
  for (const part of ['items', 'payments']) {
    let mend; const db = await page.open({ at: '/invoices?review=part', change: db => { mend = failing(db, OPEN, part); } });
    await db.settle(tick);
    assert.ok(seen().startsWith('Invoice INV-3') && seen().includes(`This invoice could not be reloaded (${TIMEOUT.message}). Try again, or close and reopen it.`), seen().slice(0, 200));
    assert.ok(!ready());
    mend(); await d.click(d.button('Reload', top())); await db.settle(tick);
    assert.ok(ready() && !seen().includes('could not be reloaded'));
  }
});

test('a second invoice opened while the first still loads: the first never shows, whenever its answers come', async () => {
  for (const with571 of [true, false]) {
    const alone = await opened({ with571 }); await view('INV-2'); await alone.settle(tick); const same = whole();
    for (const backwards of [false, true]) {
      const db = await opened({ with571 });
      await view('INV-1'); if (!with571) { db.answer(OPEN); db.answer(OPEN); await tick(); }
      await view('INV-2');
      await db.settle(tick, { backwards });
      assert.equal(whole(), same);
    }
  }
  // Without 571 its row can be in and its window open before its lines are.
  const alone = await opened({ with571: false }); await view('INV-2'); await alone.settle(tick); const same = whole();
  const slow = await opened({ with571: false });
  await view('INV-1'); slow.answer(OPEN); slow.answer(OPEN); await tick(); slow.answer('invoices'); await tick();
  assert.ok(seen().startsWith('Invoice INV-1') && !ready());
  const firsts = slow.out().length;
  await view('INV-2');
  while (slow.out().length > firsts) { slow.answer(slow.out().at(-1), { last: true }); await tick(); }
  assert.equal(whole(), same, 'the second one is all there');
  await slow.settle(tick);
  assert.equal(whole(), same, 'and the first one’s lines are not written into it');
  // The first one's window is there already, what stands beside it is not.
  const db = await opened();
  await view('INV-3'); db.answer(OPEN); await tick();
  assert.ok(seen().startsWith('Invoice INV-3'));
  await view('INV-2');
  db.answer(OPEN); await tick();   // the rest of INV-3, its window still on screen
  assert.ok(seen().startsWith('Invoice INV-3') && !seen().includes('refund request is waiting') && !ready());
  await db.settle(tick);
  assert.ok(seen().startsWith('Invoice INV-2') && seen().includes('Figures of two') && !seen().includes('Figures of part'));
  assert.ok(!seen().includes('refund request is waiting'), 'INV-3’s request');
});

test('an invoice closed while the rest of it loads stays closed', async () => {
  const db = await opened();
  await view('INV-1'); db.answer(OPEN); await tick();
  await close();
  await db.settle(tick);
  assert.equal(seen(), 'no window');
});

test('an invoice closed while it is loaded again stays closed', async () => {
  const db = await opened();
  await view('INV-2'); await db.settle(tick);
  await changedElsewhere(['two']);
  assert.ok(db.out().includes(OPEN), 'the reload is on its way');
  await close();
  await db.settle(tick);
  assert.equal(seen(), 'no window');
});

test('a change made elsewhere reloads the open invoice: its copies wait, its old figures stay until the new ones are in', async () => {
  const db = await opened();
  await view('INV-2'); await db.settle(tick); db.forget();
  const inv = db.tables.invoices.find(i => i.id === 'two');
  inv.print_note = 'Changed at the other till';
  await changedElsewhere(['two']);
  assert.deepEqual(db.sent.filter(s => s.name === OPEN).map(s => s.args.p_parts[0]), ['invoice', 'effective_affiliate']);
  assert.ok(!db.sent.some(s => s.args?.p_parts?.includes('document_links')), 'its links were read when it opened');
  assert.ok(!d.button('Print', top()) || d.button('Print', top()).disabled, 'no copy of the invoice as it was');
  assert.ok(seen().includes('S$80.00') && !seen().includes('Changed at the other till'));
  await db.settle(tick);
  assert.ok(seen().includes('Changed at the other till') && seen().includes('Updated just now — this invoice was changed by another user or tab.'));
  assert.ok(!d.button('Print', top()).disabled);
});

test('of two reloads the newer one stands, whichever answers first; one that fails leaves the invoice as it was', async () => {
  for (const newerFirst of [true, false]) {
    const db = await opened();
    await view('INV-2'); await db.settle(tick);
    const inv = db.tables.invoices.find(i => i.id === 'two');
    const say = (note, was = db.views[OPEN]) => { db.views[OPEN] = a => ({ ...was(a), invoice: () => ({ ...inv, print_note: note(a) }) }); };
    let n = 0; say(() => (newerFirst ? ['the newer', 'the older'] : ['the older', 'the newer'])[n++ > 0 ? 1 : 0]);
    const change = 'set_invoice_fulfilment_warehouse';
    db.rpc[change] = () => null;
    for (let i = 0; i < 2; i++) {
      await d.setValue([...top().querySelectorAll('select')].find(s => s.textContent.includes('Main Warehouse')), 'main');
      db.answer(change); await tick();
    }
    assert.equal(db.out().filter(name => name === OPEN).length, 4, 'two reloads, two requests each');
    if (newerFirst) { db.answer(OPEN, { last: true }); db.answer(OPEN, { last: true }); await tick(); assert.ok(seen().includes('the newer')); }
    await db.settle(tick);
    assert.ok(seen().includes('the newer') && !seen().includes('the older'), seen().slice(0, 200));
    assert.ok(!d.button('Print', top()).disabled);
  }
  const db = await opened();
  await view('INV-2'); await db.settle(tick);
  const before = seen();
  db.fail[OPEN] = { status: 500, error: TIMEOUT };
  await changedElsewhere(['two']); await db.settle(tick);
  assert.ok(seen().includes(before.slice(20, 200)), 'the same invoice, as it was');
  assert.ok(d.button('Reload invoice', top()), 'and a way to read it again');
});

// All figures of a load are read when it is sent. A change announced after that
// is not in them, so its answer must not take the notice away, whenever it comes.
const NOTICE = 'This invoice was changed by another user or tab since it was opened.';
const noticed = () => seen().includes(NOTICE) && !!d.button('Reload invoice', top());
const typeAPayment = async () => { await d.click(d.button('Payment method', top())); await d.click(d.button('Cash', top())); };
/** The invoice says this from now on. */
const says = (db, id, note) => { db.tables.invoices.find(i => i.id === id).print_note = note; };
const reload = async db => { await d.click(d.button('Reload invoice', top())); await db.settle(tick); };

test('a change made elsewhere while a payment is typed: only the notice; "Reload invoice" reads it and takes the notice off', async () => {
  for (const with571 of [true, false]) {
    const db = await opened({ with571 });
    await view('INV-3'); await db.settle(tick);
    await typeAPayment(); db.forget();
    says(db, 'part', 'Changed at the other till');
    await changedElsewhere(['part']); await db.settle(tick);
    assert.ok(noticed() && !seen().includes('Changed at the other till'));
    assert.ok(!db.sent.some(s => s.name === OPEN || s.name === 'invoice_display_names'), 'nothing typed is written over');
    await reload(db);
    assert.ok(!noticed() && seen().includes('Changed at the other till'));
  }
});

test('a second change while "Reload invoice" is on its way: its older answer leaves the notice on', async () => {
  for (const with571 of [true, false]) {
    const db = await opened({ with571 });
    await view('INV-3'); await db.settle(tick);
    await typeAPayment();
    await changedElsewhere(['part']);
    await d.click(d.button('Reload invoice', top()));
    assert.ok(!noticed(), 'it is being read');
    await changedElsewhere(['part']);
    assert.ok(noticed());
    await db.settle(tick);
    assert.ok(noticed(), 'the answer is from before the second change');
    says(db, 'part', 'Changed twice');
    await reload(db);
    assert.ok(!noticed() && seen().includes('Changed twice'));
  }
});

test('a payment typed on an invoice closed since: a change to the next one while it loads is read, whichever answer comes last', async () => {
  for (const with571 of [true, false]) for (const olderLast of [true, false]) {
    const db = await opened({ with571 });
    await view('INV-3'); await db.settle(tick);
    await typeAPayment(); await close();
    await view('INV-2'); if (!with571) await tick();
    const first = db.out().length;
    await changedElsewhere(['two']);
    const rowOf = with571 ? OPEN : 'invoices';
    assert.equal(db.out().filter(n => n === rowOf).length, with571 ? 4 : 2, 'nothing is typed on this one: it is read again at once');
    if (olderLast) {
      says(db, 'two', 'Changed at the other till');
      while (db.out().length > first) { db.answer(db.out().at(-1), { last: true }); await tick(); }
      assert.ok(seen().includes('Changed at the other till') && !noticed());
      says(db, 'two', 'As it was before');
    } else {
      for (let n = 0; n < (with571 ? 2 : 1); n++) db.answer(rowOf);
      await tick();
      assert.ok(noticed(), 'the older answer says so until the newer one is in');
      says(db, 'two', 'Changed at the other till');
    }
    await db.settle(tick);
    assert.ok(seen().includes('Changed at the other till') && !noticed(), seen().slice(0, 300));
    assert.ok(seen().includes('Updated just now — this invoice was changed by another user or tab.'));
  }
});

test('an invoice opened by its id, changed while its answer is on the way: it opens with the notice', async () => {
  for (const with571 of [true, false]) {
    // A link to it.
    let db = await page.open({ with571, at: '/invoices?review=two' });
    await tick(); await changedElsewhere(['two']);
    await db.settle(tick);
    assert.ok(seen().startsWith('Invoice INV-2') && noticed(), seen().slice(0, 200));
    says(db, 'two', 'Changed at the other till');
    await reload(db);
    assert.ok(seen().includes('Changed at the other till') && !noticed());
    // "Discard my entries and reopen".
    db = await opened({ with571 });
    await view('INV-2'); await db.settle(tick);
    await d.click(d.button('Edit Invoice', top())); await db.settle(tick);
    await changedElsewhere(['two']); await db.settle(tick);
    await d.click(d.button('Discard my entries and reopen', top()));
    assert.equal(seen(), 'no window');
    await changedElsewhere(['two']);
    await db.settle(tick);
    assert.ok(seen().startsWith('Invoice INV-2') && noticed(), seen().slice(0, 200));
    await reload(db);
    assert.ok(!noticed());
  }
});

test('this tab’s own save, heard again from the database while the invoice is read back, is no change made elsewhere', async () => {
  const heard = {}, change = 'set_invoice_fulfilment_warehouse';
  const db = await page.open({ change: db => {
    db.rpc[change] = () => null;
    db.client.channel = () => { const c = { on: (_kind, { table }, tell) => { heard[table] = tell; return c; }, subscribe: () => c, unsubscribe() {} }; return c; };
  } });
  await db.settle(tick);
  const hear = async id => { heard.invoices({ new: { id }, old: { id } }); await new Promise(r => setTimeout(r, 450)); await tick(); };
  await view('INV-2'); await db.settle(tick);
  await d.setValue([...top().querySelectorAll('select')].find(s => s.textContent.includes('Main Warehouse')), 'main');
  db.answer(change); await tick();
  await hear('two');
  assert.equal(db.out().filter(name => name === OPEN).length, 2, 'the one reload after the save');
  await db.settle(tick);
  assert.ok(!noticed() && !seen().includes('changed by another user or tab'));
  // Later, the same way: someone else's.
  const now = Date.now;
  Date.now = () => now() + 5000;
  try { await hear('two'); await db.settle(tick); } finally { Date.now = now; }
  assert.ok(seen().includes('Updated just now — this invoice was changed by another user or tab.'));
});

test('a payment is recorded and the invoice cannot be read back, all of it or its lines: it says not to pay again, and the figures stay', async () => {
  for (const break_ of [db => { db.fail[OPEN] = { status: 500, error: TIMEOUT }; }, db => failing(db, OPEN, 'items')]) {
    const db = await opened({ change: db => { db.rpc.record_invoice_settlement = () => ({ ok: true }); } });
    await view('INV-3'); await db.settle(tick);
    const line = db.tables.invoice_items.find(i => i.invoice_id === db.tables.invoices.find(v => v.invoice_no === 'INV-3').id);
    await d.click(d.button('Payment method', top())); await d.click(d.button('Cash', top()));
    break_(db); db.forget();
    await d.click(d.button('Record Payment', top())); await db.settle(tick);
    assert.equal(db.sent.filter(s => s.name === 'record_invoice_settlement').length, 1);
    assert.ok(seen().includes('The payment was recorded. This invoice could not be reloaded just now — reopen it from the list to see its updated status. Do not record the payment again.'), seen().slice(-500));
    assert.ok(seen().includes(`S$${Number(line.line_total).toFixed(2)}`), 'its lines still stand');
  }
});

// A payment typed is one payment, whenever and however often its button is pressed (26 Dec 2026).
/** A server that keeps its word: a request it knows writes nothing more. The payments it holds, by request. */
const till = db => {
  const kept = new Map();
  db.rpc.record_invoice_settlement = ({ p_invoice_id, p_payload, p_request_id }) => {
    if (!kept.has(p_request_id)) {
      kept.set(p_request_id, p_payload.receipts.map(r => r.amount));
      db.tables.invoices.find(i => i.id === p_invoice_id).paid_amount += p_payload.receipts.reduce((s, r) => s + r.amount, 0);
    }
    return { ok: true };
  };
  return kept;
};
const typePart = async amount => { await typeAPayment(); await d.setValue(top().querySelector('.invoice-payment-row input[type="number"]'), String(amount)); };
/** Record Payment is pressed whenever the page lets it, while the answers come in one after the other. */
const impatient = async db => {
  const press = async () => { const b = d.button('Record Payment', top()); if (b && !b.disabled) { await d.click(b); await tick(); } };
  await press();
  for (let n = 0; db.out().length && n < 300; n++) { db.answer(db.out()[0]); await tick(); await press(); }
  assert.deepEqual(db.out(), []);
};

test('Record Payment pressed again and again while its invoice is read back: one payment; the same typed once more is a second', async () => {
  for (const with571 of [true, false]) {
    let kept; const db = await opened({ with571, change: db => { kept = till(db); } });
    await view('INV-3'); await db.settle(tick);
    await typePart(10); await impatient(db);
    assert.deepEqual([...kept.values()], [[10]]);
    assert.ok(seen().includes('S$140.00'), 'what is left');
    await typePart(10); await impatient(db);
    assert.deepEqual([...kept.values()], [[10], [10]]);
    assert.ok(seen().includes('S$130.00'));
  }
});

test('the answer to a payment is lost and its invoice read again: pressed whenever it can be, it is still the one payment', async () => {
  for (const with571 of [true, false]) {
    let kept; const db = await opened({ with571, change: db => { kept = till(db); } });
    await view('INV-3'); await db.settle(tick);
    await typePart(10); db.forget();
    await d.click(d.button('Record Payment', top())); await tick();
    // The server has it; only its answer is gone.
    db.rpc.record_invoice_settlement(db.sent[0].args); db.lose('record_invoice_settlement'); await tick();
    assert.ok(seen().includes('Failed to fetch') && !d.button('Record Payment', top()).disabled);
    await changedElsewhere(['part']);
    await d.click(d.button('Reload invoice', top()));
    await impatient(db);
    assert.deepEqual([...kept.values()], [[10]]);
    assert.ok(seen().includes('S$140.00') && !seen().includes('Failed to fetch'));
  }
});

test('a payment whose invoice was closed meanwhile does not open it again', async () => {
  const db = await opened({ change: db => { db.rpc.record_invoice_settlement = () => ({ ok: true }); } });
  await view('INV-3'); await db.settle(tick);
  await d.click(d.button('Payment method', top())); await d.click(d.button('Cash', top()));
  await d.click(d.button('Record Payment', top()));
  await close();
  await db.settle(tick);
  assert.equal(seen(), 'no window');
});

test('the list of affiliates is read when its field opens, not with every invoice; the invoice’s own is named before that', async () => {
  const PICKER = 'active_affiliates_for_picker';
  const db = await opened();
  await view('INV-2'); await db.settle(tick);
  assert.ok(!db.sent.some(s => s.name === PICKER));
  const field = () => [...top().querySelectorAll('button')].find(b => text(b).startsWith('Aria Made-Up'));
  assert.ok(field(), 'its own affiliate is named');
  await d.click(field()); await tick();
  assert.ok(seen().includes('Loading…'));
  await db.settle(tick);
  assert.ok(seen().includes('Dana Made-Up') && !seen().includes('Loading…'));
  assert.equal(db.sent.filter(s => s.name === PICKER).length, 1);
  // Not read: the invoice's own is still there, and the next opening asks again.
  await close(); db.fail[PICKER] = TIMEOUT;
  const again = await opened({ change: db => { db.fail[PICKER] = TIMEOUT; } });
  await view('INV-2'); await again.settle(tick);
  await d.click(field()); await again.settle(tick);
  assert.ok(seen().includes('Aria Made-Up') && !seen().includes('Dana Made-Up') && !seen().includes('Loading…'));
  delete again.fail[PICKER];
  await d.click(field()); await d.click(field()); await again.settle(tick);
  assert.ok(seen().includes('Dana Made-Up'));
});
