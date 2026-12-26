// Special & Rentals opens with four requests that go out together, the
// Consignment page with two (571). On a database without the combined reads
// they make the reads they made before, and show the same. The pages' own code,
// on a made-up database (scripts/special/made-up-special.mjs).
//
//   node --test scripts/special/tests/special-571.test.mjs
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { specialPages } from '../made-up-special.mjs';

const { d, dom, open, prints, sheet } = await specialPages();
const tick = () => d.tick(3);
after(async () => { await d.unmount(); dom.window.close(); });

const PAGE = 'special_page', LISTS = 'app_lists';
const TIMEOUT = { status: 500, error: { code: '57014', message: 'canceling statement due to statement timeout' } };
const seen = () => document.body.textContent;
const windowOf = title => [...document.querySelectorAll('[role="dialog"]')].find(w => w.querySelector('h3')?.textContent === title);
const listed = () => [...document.querySelectorAll('tbody tr strong')].map(s => s.textContent);
const waitingButton = () => [...document.querySelectorAll('button')].find(b => /arehouse\d*$|Press Refresh\.$/.test(b.textContent));
const queue = () => windowOf('Waiting for a warehouse');
/** What each waiting item is offered first: "Choose from 1 location…". */
const offers = () => [...queue().querySelectorAll('select')].map(s => s.options[0].textContent);
const count = names => names.reduce((n, name) => ({ ...n, [name]: (n[name] ?? 0) + 1 }), {});
const partsOf = (db, name) => db.sent.filter(s => s.name === name).map(s => s.args.p_parts);
const press = label => d.click(d.button(label));

/** Every tab, window, receipt and Excel sheet of a page that has all its answers; the windows of the first `rows` rows of each tab. */
async function everything(db, view = 'special', rows = Infinity) {
  const all = {};
  const field = f => `${f.type}:${f.value}:${f.disabled}${f.type === 'select-one' ? `:${[...f.options].map(o => o.textContent).join('|')}` : ''}`;
  const note = name => { all[name] = [seen(), [...document.querySelectorAll('input, select, textarea')].map(field), sheet()]; };
  const openWindow = async (name, button) => {
    await d.click(button); await db.settle(tick); note(name);
    while (document.querySelector('[role="dialog"]')) await d.click([...document.querySelectorAll('[role="dialog"] button')].find(b => ['Close', 'Cancel'].includes(b.textContent.trim())));
  };
  // Not Delete, and nothing that sends.
  const buttonsOf = row => [...document.querySelectorAll('tbody tr')[row].querySelectorAll('button')].filter(b => !b.classList.contains('btn-danger') && !/^(Send|Email) /.test(b.getAttribute('aria-label') ?? ''));
  for (const tab of view === 'consignment' ? [null] : ['Catalog', 'Sales', 'Rentals']) {
    if (tab) await press(tab);
    note(tab);
    for (let row = 0; row < Math.min(rows, document.querySelectorAll('tbody tr').length); row++) {
      for (let n = 0; n < buttonsOf(row).length; n++) await openWindow(`${tab} ${row} ${n}`, buttonsOf(row)[n]);
    }
  }
  all.prints = structuredClone(prints);
  if (view === 'special') { await openWindow('waiting', waitingButton()); await press('Catalog'); }
  await openWindow('add', d.button(view === 'consignment' ? 'Add Consignment Product' : 'Add Special Product'));
  return all;
}

const TABLES = ['products', 'products_all', 'sales', 'rentals', 'customers', 'invoices', 'waiting', 'waiting_marks'];
const PLACES = ['waiting_availability', 'products_available'];

test('Special & Rentals opens with four requests that go out together, and nothing after them', async () => {
  const db = await open(); await db.settle(tick);
  assert.deepEqual(db.rounds, [[PAGE, LISTS, 'profiles', PAGE]]);
  assert.deepEqual(partsOf(db, PAGE), [TABLES, PLACES]);
  assert.deepEqual(partsOf(db, LISTS), [['warehouses', 'payment_methods', 'stores', 'stores_all', 'suppliers', 'product_suppliers', 'product_costs', 'warehouse_inventory', 'store_inventory']]);
  assert.deepEqual(listed(), ['Fixture Chair', 'Fixture Machine'], 'the two that are not consignment');
  assert.equal(waitingButton().textContent, 'Waiting for a warehouse3');
  await press('Sales');
  for (const words of ['SPS-2026-0001', 'Aria Made-Up', 'Bram Made-Up', 'Supplier A', 'Invoice refunded']) assert.ok(seen().includes(words), `${words} in ${seen()}`);
  await press('Rentals');
  for (const words of ['RNT-2026-0005', 'Fixture Old Machine', 'Dana Made-Up', 'INV-2026-late']) assert.ok(seen().includes(words), `${words} in ${seen()}`);
  await d.click(waitingButton());
  assert.deepEqual(offers(), ['Choose from 1 location…', 'Choose a location or supplier…', 'Choose from 1 location…']);
  assert.ok(queue().textContent.includes('Customer has it') && queue().textContent.includes('Supplier delivered'));
  assert.equal(db.sent.length, 4, 'looking around asks for nothing more');
});

test('Consignment opens with two requests, for the catalogue alone', async () => {
  const db = await open({ view: 'consignment' }); await db.settle(tick);
  assert.deepEqual(db.rounds, [[PAGE, LISTS]]);
  assert.deepEqual(partsOf(db, PAGE), [['products', 'products_available']]);
  assert.deepEqual(partsOf(db, LISTS), [['warehouses', 'stores', 'suppliers', 'product_suppliers', 'warehouse_inventory', 'store_inventory']]);
  assert.deepEqual(listed(), ['Fixture Bed', 'Fixture Lamp']);
  assert.ok(seen().includes('Supplier A, Supplier B') || (seen().includes('Supplier A') && seen().includes('Supplier B')), seen());
  await press('Add Consignment Product');
  assert.equal(db.sent.length, 2);
});

for (const view of ['special', 'consignment']) {
  test(`${view}: without 571 the page makes its own reads, once each, and shows the same on every tab, in every window and on paper`, async () => {
    let db = await open({ view }); await db.settle(tick);
    const same = await everything(db, view);
    assert.ok(Object.keys(same).length > (view === 'special' ? 30 : 10), 'there is something to compare');
    db = await open({ view, with571: false }); await db.settle(tick);
    assert.deepEqual(await everything(db, view), same);
    const { [PAGE]: page, [LISTS]: lists, document_links, ...own } = count(db.sent.map(s => s.name));   // document_links: the Links window
    assert.deepEqual([page, lists], view === 'special' ? [2, 1] : [1, 1], 'all went out before the first answer said they are not there');
    assert.deepEqual(own, view === 'special'
      ? { special_products: 2, special_sales: 1, rentals: 1, customers: 1, invoices: 1, special_docs_awaiting_fulfilment: 1, special_waiting_collected: 1, special_product_availability: 2, products_available_as_special: 1,
        warehouses: 1, payment_methods: 1, stores: 2, suppliers: 1, product_suppliers: 1, products: 1, warehouse_inventory: 1, store_inventory: 1, profiles: 1 }
      : { special_products: 1, products_available_as_special: 1, warehouses: 1, stores: 1, suppliers: 1, product_suppliers: 1, warehouse_inventory: 1, store_inventory: 1 });
    db.forget();
    await press('Refresh'); await db.settle(tick);
    assert.ok(!db.sent.some(s => [PAGE, LISTS].includes(s.name)), 'it is remembered that they are not there');
  });
}

test('without 571: the rows wait for their customers, and are never drawn without their names', async () => {
  const db = await open({ with571: false });
  await tick(); for (const name of [...db.out()]) db.answer(name);
  await tick(); assert.deepEqual([db.out().includes('special_sales'), db.out().includes('customers')], [true, false]);
  for (const name of [...db.out()]) db.answer(name);
  await tick(); assert.ok(db.out().includes('customers'), db.out().join());
  for (const name of db.out().filter(n => n !== 'customers')) db.answer(name);
  await tick(); assert.equal(document.querySelectorAll('tbody tr').length, 0);
  await db.settle(tick);
  await press('Sales'); assert.ok(seen().includes('Aria Made-Up'));
});

test('the answers in any order give the same page', async () => {
  let db = await open(); await db.settle(tick);
  const same = await everything(db, 'special', 1);
  for (const with571 of [true, false]) {
    db = await open({ with571 }); await db.settle(tick, { backwards: true });
    assert.deepEqual(await everything(db, 'special', 1), same);
  }
});

test('each receipt has the letterhead of its own store and the signature of who recorded it; a product\'s stores are named', async () => {
  const receipts = { 'SPS-2026-0005': ['Fixture Main Store', 'Olive Owner'], 'SPS-2026-0004': ['Fixture Main Store', 'Olive Owner'],   // sold by someone deleted since
    'SPS-2026-0003': ['Fixture Main Store', 'Olive Owner'], 'SPS-2026-0002': ['Fixture Van', 'Olive Owner'], 'SPS-2026-0001': ['Fixture Main Store', 'Olive Owner'],
    'RNT-2026-0005': ['Fixture Main Store', 'Sam Former'], 'RNT-2026-0004': ['Fixture Main Store', 'Sam Former'], 'RNT-2026-0003': ['Deleted Store', 'Sam Former'],
    'RNT-2026-0002': ['Closed Store', 'Sam Former'], 'RNT-2026-0001': ['Fixture Main Store', 'Sam Former'] };
  const printed = async () => {
    prints.length = 0;
    for (const tab of ['Sales', 'Rentals']) {
      await press(tab);
      for (const button of document.querySelectorAll('button[title^="Print this"]')) await d.click(button);
    }
    return Object.fromEntries(prints.map(p => [p.docNo, [p.branding.name, p.signedByName]]));
  };
  for (const with571 of [true, false]) {
    const db = await open({ with571 }); await db.settle(tick);
    await d.click(document.querySelector('button[title="Show each store"]'));
    assert.deepEqual([...windowOf('Fixture Chair — stores').querySelectorAll('tbody tr')].map(r => r.textContent), ['🏪 Fixture Van3', '🏪 Unknown store1']);
    await press('Close');
    assert.deepEqual(await printed(), receipts);
  }
  // The closed and deleted ones cannot be read: those that are open keep theirs.
  const db = await open({ change: made => {
    const lists = made.views[LISTS];
    made.views[LISTS] = a => ({ ...lists(a), stores_all: () => { throw { code: 'P0001', message: 'Made-up trouble' }; } });
  } });
  await db.settle(tick);
  assert.deepEqual(await printed(), { ...receipts, 'RNT-2026-0003': receipts['RNT-2026-0001'], 'RNT-2026-0002': receipts['RNT-2026-0001'] });
});

test('the tables do not wait for where the waiting items can come from; nothing can be released from half an answer', async () => {
  const db = await open(); await tick();
  db.answer(PAGE); await tick();
  const stillLoading = () => !!document.querySelector('.empty-state .spin') && !seen().includes('No special products');
  assert.ok(stillLoading(), 'the tables wait for their lists');
  db.answer(LISTS); await tick();
  assert.ok(stillLoading(), 'and for the staff names');
  db.answer('profiles'); await tick();
  assert.deepEqual(listed(), ['Fixture Chair', 'Fixture Machine']);
  assert.equal(waitingButton().textContent, 'Waiting for a warehouse3', 'the count comes with the table, never after it');
  await d.click(waitingButton());
  const release = () => [...queue().querySelectorAll('button')].filter(b => b.textContent === 'Release').map(b => b.disabled);
  assert.deepEqual(release(), [true, true, true]);
  assert.deepEqual([...queue().querySelectorAll('select')].map(s => [...s.querySelectorAll('option')].filter(o => /^(warehouse|store):/.test(o.value)).length), [0, 0, 0]);
  await db.settle(tick);
  assert.deepEqual(offers(), ['Choose from 1 location…', 'Choose a location or supplier…', 'Choose from 1 location…']);
  assert.deepEqual(release(), [true, true, true], 'still nothing chosen');
});

test('where the items can come from, first: nothing is drawn from it before the tables are in', async () => {
  const db = await open(); await tick();
  db.answer(PAGE, { last: true }); await tick();
  assert.equal(waitingButton().textContent, 'Nothing waiting for a warehouse');
  assert.equal(document.querySelectorAll('tbody tr').length, 0, 'the page is still loading');
  await db.settle(tick);
  await d.click(waitingButton());
  assert.deepEqual(offers(), ['Choose from 1 location…', 'Choose a location or supplier…', 'Choose from 1 location…']);
});

test('Refresh pressed twice: the older answers, coming last, change nothing', async () => {
  const db = await open(); await db.settle(tick);
  const names = [PAGE, LISTS, 'profiles', PAGE];
  await press('Refresh'); await tick();
  const older = db.out();
  assert.deepEqual(older, names);
  await press('Refresh'); await tick();
  // The newer load finds one more item waiting and a new name; the older one still answers with the old rows.
  const kept = structuredClone([db.tables.special_products, db.tables.special_sales]);
  db.tables.special_products.find(p => p.id === 'sp-2').name = 'Renamed Chair';
  db.tables.special_sales.find(s => s.id === 's-4').status = 'pending'; db.tables.special_sales.find(s => s.id === 's-4').warehouse_id = null;
  for (const name of names) db.answer(name, { last: true });
  await tick();
  assert.deepEqual(listed(), ['Fixture Machine', 'Renamed Chair']);
  assert.equal(waitingButton().textContent, 'Waiting for a warehouse4');
  [db.tables.special_products, db.tables.special_sales] = kept;
  db.rpc.special_product_availability = () => [];
  await db.settle(tick);
  assert.deepEqual(listed(), ['Fixture Machine', 'Renamed Chair'], 'the older table changes nothing');
  assert.equal(waitingButton().textContent, 'Waiting for a warehouse4', 'nor the older waiting list');
  await d.click(waitingButton());
  assert.equal(offers()[0], 'Choose from 1 location…', 'nor the older places');
});

test('one product whose places cannot be read: said above the list, the others keep theirs', async () => {
  for (const with571 of [true, false]) {
    const db = await open({ with571, change: made => {
      const places = made.rpc.special_product_availability;
      made.rpc.special_product_availability = a => { if (a.p_special_product_id === 'sp-3') throw { code: 'P0001', message: 'Made-up trouble' }; return places(a); };
    } });
    await db.settle(tick);
    await d.click(waitingButton());
    assert.ok(queue().textContent.includes('Could not load where each item can come from. Press Refresh before releasing.'));
    assert.deepEqual(offers(), ['Choose from 1 location…', 'Choose a location or supplier…', 'Choose from 1 location…']);
    const [, bed] = queue().querySelectorAll('select');
    assert.equal([...bed.options].filter(o => /^(warehouse|store):/.test(o.value)).length, 0);
  }
});

test('the places cannot be read at all: said at once, not asked again, and Refresh reads them', async () => {
  const db = await open(); await tick();
  db.lose(PAGE, { last: true });
  await db.settle(tick);
  assert.equal(db.sent.length, 4);
  await d.click(waitingButton());
  assert.ok(queue().textContent.includes('Could not load where each item can come from. Press Refresh before releasing.'));
  assert.deepEqual(offers(), ['Nowhere holds this', 'Choose a location or supplier…', 'Nowhere holds this'], 'as when it failed before');
  await press('Refresh'); await db.settle(tick);
  assert.ok(!queue().textContent.includes('Could not load'));
  assert.deepEqual(offers(), ['Choose from 1 location…', 'Choose a location or supplier…', 'Choose from 1 location…']);
});

test('an item that began to wait between the two answers is not said to be held nowhere: the places are said to be incomplete', async () => {
  const db = await open({ change: made => { made.tables.special_sales.find(s => s.id === 's-3').status = 'completed'; } });
  await tick();
  db.answer(PAGE, { last: true });
  db.tables.special_sales.find(s => s.id === 's-3').status = 'pending';
  await db.settle(tick);
  await d.click(waitingButton());
  assert.equal(offers().length, 3);
  assert.ok(queue().textContent.includes('Could not load where each item can come from. Press Refresh before releasing.'));
});

test('the waiting list cannot be read: never "Nothing waiting", and nothing is said about places', async () => {
  for (const with571 of [true, false]) {
    const db = await open({ with571, change: made => { made.rpc.special_docs_awaiting_fulfilment = () => { throw { code: 'P0001', message: 'Made-up trouble' }; }; } });
    await db.settle(tick);
    assert.equal(waitingButton().textContent, 'Could not load the waiting list. Press Refresh.');
    assert.deepEqual(listed(), ['Fixture Chair', 'Fixture Machine'], 'the rest of the page is there');
    assert.ok(!seen().includes('where each item can come from'));
    await press('Sales'); assert.ok(seen().includes('SPS-2026-0001'));
  }
});

const gone = { suppliers: 'suppliers', product_suppliers: 'product_suppliers', product_costs: 'products', warehouses: 'warehouses', stores: 'stores', warehouse_inventory: 'warehouse_inventory', store_inventory: 'store_inventory' };
for (const [part, table] of Object.entries(gone)) {
  test(`${part} cannot be read: shown as empty, the same both ways`, async () => {
    const pages = [];
    for (const with571 of [true, false]) {
      const db = await open({ with571, change: made => {
        if (!with571) { made.fail[table] = 'Made-up trouble'; return; }
        const lists = made.views[LISTS], broken = () => { throw { code: 'P0001', message: 'Made-up trouble' }; };
        made.views[LISTS] = a => ({ ...lists(a), [part]: broken, ...(part === 'stores' ? { stores_all: broken } : {}) });
      } });
      await db.settle(tick);
      pages.push(await everything(db, 'special', 1));
    }
    assert.deepEqual(pages[1], pages[0]);
  });
}

test('the tables time out: as when every read of theirs fails; Refresh brings them', async () => {
  const pages = [];
  for (const with571 of [true, false]) {
    const db = await open({ with571, change: made => {
      if (with571) made.fail[PAGE] = TIMEOUT;
      else for (const name of ['special_products', 'special_sales', 'rentals', 'special_docs_awaiting_fulfilment', 'products_available_as_special']) made.fail[name] = TIMEOUT;
    } });
    await db.settle(tick);
    assert.equal(waitingButton().textContent, 'Could not load the waiting list. Press Refresh.');
    pages.push(seen());
    for (const tab of ['Sales', 'Rentals', 'Catalog']) { await press(tab); pages.push(seen()); }
    if (with571) assert.equal(db.sent.length, 4, 'a timeout is not asked again, and is not taken for a database without 571');
    for (const name of Object.keys(db.fail)) delete db.fail[name];
    await press('Refresh'); await db.settle(tick);
    assert.deepEqual(listed(), ['Fixture Chair', 'Fixture Machine']);
  }
  assert.deepEqual(pages.slice(4), pages.slice(0, 4));
});

test('a connection lost for a moment: the tables are asked for again by themselves, as table reads always were', async () => {
  const db = await open(); await tick();
  db.lose(PAGE); await tick();
  for (const name of [...db.out()]) db.answer(name);
  await tick(); assert.equal(document.querySelectorAll('tbody tr').length, 0, 'still loading');
  await new Promise(done => setTimeout(done, 1100));
  await db.settle(tick);
  assert.equal(db.sent.length, 5);
  assert.deepEqual(listed(), ['Fixture Chair', 'Fixture Machine']);
});

test('releasing: the page is read again; the window closes once nothing is left, and stays when the list cannot be read', async () => {
  for (const with571 of [true, false]) {
    const db = await open({ with571, change: made => {
      made.tables.rentals.find(r => r.id === 'r-4').status = 'cancelled';
      made.tables.special_sales.find(s => s.id === 's-3').status = 'cancelled';
    } });
    await db.settle(tick);
    assert.equal(waitingButton().textContent, 'Waiting for a warehouse1');
    await d.click(waitingButton());
    await d.setValue(queue().querySelector('select'), 'warehouse:wh-1');
    db.forget();
    await d.click([...queue().querySelectorAll('button')].find(b => b.textContent === 'Release'));
    db.answer('fulfil_special_doc'); await tick();
    assert.equal(!!queue(), true, 'the window stays while the list is read');
    const list = db.rpc.special_docs_awaiting_fulfilment;
    db.rpc.special_docs_awaiting_fulfilment = () => { throw { code: 'P0001', message: 'Made-up trouble' }; };
    await db.settle(tick);
    assert.ok(queue()?.textContent.includes('Could not load the waiting list. Press Refresh.'), 'not taken for an empty list');
    db.rpc.special_docs_awaiting_fulfilment = list;
    if (with571) assert.deepEqual(db.sent.map(s => s.name), ['fulfil_special_doc', PAGE, LISTS, 'profiles', PAGE]);
    // Another one, and this time the list can be read.
    const chair = db.tables.special_sales.find(s => s.id === 's-5');
    Object.assign(chair, { status: 'pending', warehouse_id: null });
    await press('Refresh'); await db.settle(tick);
    await d.setValue(queue().querySelector('select'), 'warehouse:wh-1');
    await d.click([...queue().querySelectorAll('button')].find(b => b.textContent === 'Release'));
    await db.settle(tick);
    assert.equal(!!queue(), false, 'nothing left: the window closes');
    assert.equal(waitingButton().textContent, 'Nothing waiting for a warehouse');
  }
});

/** The Add form of a page: its title, a button of it, and a product it offers. */
const addForm = view => {
  const add = view === 'consignment' ? 'Add Consignment Product' : 'Add Special Product', all = what => [...windowOf(add).querySelectorAll(what)];
  return { add, button: label => all('button').find(b => b.textContent.startsWith(label)), option: name => all('div').filter(e => e.textContent.startsWith(name)).at(-1) };
};

test('a product that was added is offered no more: the list of the Add form is read again with the page', async () => {
  for (const view of ['special', 'consignment']) {
    const db = await open({ view }); await db.settle(tick);
    const { add, button, option } = addForm(view);
    await press(add); await d.click(button('Search a warehouse product'));
    assert.deepEqual([!!option('Fixture Kettle'), !!option('Fixture Tray')], [true, true], view);
    await d.click(option('Fixture Kettle'));
    await d.setValue(windowOf(add).querySelector('input[type="number"]'), '80');   // its sale price
    db.forget();
    await d.click(button('Save')); await db.settle(tick);
    assert.equal(!!windowOf(add), false, `${view}: saved`);
    assert.equal(db.sent.filter(s => [PAGE, LISTS].includes(s.name)).length, view === 'special' ? 3 : 2, 'and the page read again');
    await press(add); await d.click(button('Search a warehouse product'));
    assert.deepEqual([!!option('Fixture Kettle'), !!option('Fixture Tray')], [false, true], view);
  }
});

test('what the Add form offers cannot be read again: it stays, without the product just added', async () => {
  for (const view of ['special', 'consignment']) for (const with571 of [true, false]) {
    const db = await open({ view, with571 }); await db.settle(tick);
    const { add, button, option } = addForm(view), read = db.rpc.products_available_as_special;
    const openList = async () => { await press(add); await d.click(button('Search a warehouse product')); };
    const offered = async () => { await openList(); const names = ['Fixture Kettle', 'Fixture Tray', 'Fixture Vase'].filter(name => option(name)); await d.click(button('Cancel')); return names; };
    const again = async () => { await press('Refresh'); await db.settle(tick); return offered(); };
    db.rpc.products_available_as_special = () => { throw { code: 'P0001', message: 'Made-up trouble' }; };
    assert.deepEqual(await again(), ['Fixture Kettle', 'Fixture Tray'], view);
    await openList(); await d.click(option('Fixture Kettle'));
    await d.setValue(windowOf(add).querySelector('input[type="number"]'), '80');
    await d.click(button('Save')); await db.settle(tick);
    assert.deepEqual(await offered(), ['Fixture Tray'], view);
    db.fail[PAGE] = TIMEOUT;   // nothing of the page can be read
    assert.deepEqual(await again(), ['Fixture Tray'], view);
    delete db.fail[PAGE]; db.rpc.products_available_as_special = () => [...read(), { product_id: 'p-9', name: 'Fixture Vase', sku: null, total_stock: 1 }];
    assert.deepEqual(await again(), ['Fixture Tray', 'Fixture Vase'], `${view}: once it can be read, the new list`);
  }
});

test('who may not open the pages sends nothing', async () => {
  for (const view of ['special', 'consignment']) for (const role of ['admin', 'staff', 'inventory_manager']) {
    const db = await open({ view, role }); await tick();
    assert.equal(db.sent.length, 0, `${view} ${role}`);
    assert.equal(document.querySelectorAll('table').length, 0);
    assert.ok(seen().includes('Only Owners and Managers'), seen());
  }
  const db = await open({ role: 'manager' }); await db.settle(tick);
  assert.equal(db.sent.length, 4, 'a Manager reads what an Owner reads');
});

test('the page left (or signed out) while its answers are on their way: they change nothing', async () => {
  const db = await open(); await tick();
  assert.equal(db.out().length, 4);
  await d.unmount();
  await db.settle(tick);
  assert.equal(document.body.textContent.trim(), '');
  assert.equal(db.sent.length, 4);
});
