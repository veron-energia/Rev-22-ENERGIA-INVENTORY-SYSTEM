// Promotions asks for the eight lists it opens with together (571; the eighth, therapy_services, since 574). The therapy
// and the credit packages were asked for one after the other, once the first
// five lists were in. The page's own code, on a made-up database; everything
// here is invented.
//
//   node --test scripts/promotions/tests/promotions-571.test.mjs
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { setupDom, bundle, driver } from '../../ui/page-harness.mjs';
import { road } from '../../ui/road.mjs';

const LISTS = ['promotions', 'products', 'vouchers', 'stores', 'promotion_items', 'unlimited_therapy_packages', 'credit_packages', 'therapy_services'];
const live = { is_active: true, deleted_at: null };
const promotion = (id, name, over) => ({ id, name, code: id.toUpperCase(), promo_type: 'bundle', fixed_price: 100, start_date: null, end_date: null,
  description: null, terms: null, created_at: '2026-09-01T00:00:00Z', ...live, ...over });
const madeUpTables = () => ({
  promotions: [promotion('pr-old', 'Fixture Old'), promotion('pr-new', 'Fixture New', { created_at: '2026-10-01T00:00:00Z' }), promotion('pr-gone', 'Fixture Gone', { deleted_at: '2026-10-02' })],
  products: [{ id: 'p-a', name: 'Fixture Soap', sku: 'FXA', ...live }],
  vouchers: [{ id: 'v-a', name: 'Fixture Voucher', code: 'FXV', ...live }],
  stores: [{ id: 'st-a', name: 'Fixture Main Store', ...live }],
  promotion_items: [
    { id: 'pi-1', promotion_id: 'pr-old', item_type: 'therapy', therapy_package_id: 'tp-b', quantity: 1, created_at: '2026-09-01T00:00:00Z' },
    { id: 'pi-2', promotion_id: 'pr-old', item_type: 'credit_package', credit_package_id: 'cp-a', quantity: 2, created_at: '2026-09-02T00:00:00Z' },
  ],
  unlimited_therapy_packages: [
    { id: 'tp-b', name: 'Fixture Therapy B', sku: 'FXTB', ...live }, { id: 'tp-a', name: 'Fixture Therapy A', sku: 'FXTA', ...live },
    { id: 'tp-c', name: 'Fixture Therapy Off', sku: 'FXTC', is_active: false, deleted_at: null }, { id: 'tp-d', name: 'Fixture Therapy Gone', sku: 'FXTD', is_active: true, deleted_at: '2026-10-02' },
  ],
  credit_packages: [{ id: 'cp-a', name: 'Fixture Credit A', sku: 'FXCA', ...live }],
});

const dom = setupDom('https://energia.invalid/promotions');
const mod = await bundle(`
  import React from 'react';
  export { default as PromotionsPage } from './src/pages/PromotionsPage';
  export { createRoot } from 'react-dom/client';
  export { act } from 'react';
  export { React };`, { stubAuth: true, plugins: [{ name: 'no sheets', setup(b) {
  b.onResolve({ filter: /\/components\/ExcelExport$/ }, () => ({ path: 'excel', namespace: 'promotions' }));
  b.onLoad({ filter: /^excel$/, namespace: 'promotions' }, () => ({ loader: 'js', contents: 'export const ExcelExportButton = () => null;' }));
} }] });
const d = driver(mod, dom);
const tick = () => d.tick(3);
after(async () => { await d.unmount(); dom.window.close(); });

/** The page on such a database, before anything is answered. */
async function open(fail = {}) {
  const db = road({ tables: madeUpTables(), rpc: { promotion_original_total: () => 160 }, fail });
  globalThis.__supabase = db.client;
  globalThis.__auth = { profile: { id: 'olive', full_name: 'Olive Owner', role: 'owner', is_active: true } };
  await d.mount(mod.React.createElement(mod.PromotionsPage));
  return db;
}
const names = () => [...document.querySelectorAll('tbody tr strong')].map(s => s.textContent);
const dialog = () => [...document.querySelectorAll('[role="dialog"]')].at(-1);
const itemsButton = name => [...[...document.querySelectorAll('tbody tr')].find(r => r.textContent.includes(name)).querySelectorAll('button')].find(b => b.textContent.trim() === 'Items');
/** What the builder calls the parts of the older promotion. */
async function parts(db) {
  await d.click(itemsButton('Fixture Old')); await db.settle(tick);
  return ['Fixture Therapy B', 'Fixture Credit A', '✨ Therapy', '💳 Credit package'].filter(words => dialog().textContent.includes(words));
}

test('the eight lists go out together, and nothing is shown before all of them are in', async () => {
  const db = await open();
  assert.deepEqual(db.out().sort(), [...LISTS].sort());
  for (const name of LISTS.slice(0, -1)) db.answer(name);
  await tick();
  assert.deepEqual([names(), db.out()], [[], [LISTS.at(-1)]]);
  await db.settle(tick);
  assert.deepEqual([names(), db.rounds.length], [['Fixture New', 'Fixture Old'], 1]);
});

test('Refresh asks for the same eight in one round', async () => {
  const db = await open(); await db.settle(tick);
  db.forget();
  await d.click(d.button('Refresh')); await db.settle(tick);
  assert.deepEqual(db.rounds.map(r => [...r].sort()), [[...LISTS].sort()]);
  assert.deepEqual(names(), ['Fixture New', 'Fixture Old']);
});

for (const backwards of [false, true]) {
  test(`the packages are offered and named as before${backwards ? ', the last answer first' : ''}`, async () => {
    const db = await open(); await db.settle(tick, { backwards });
    await d.click(d.button('Add Promotion'));
    const kind = [...dialog().querySelectorAll('select')].find(s => [...s.options].some(o => o.value === 'treatment') && [...s.options].some(o => o.value === 'therapy'));
    await d.setValue(kind, 'therapy');
    const placeholder = 'Search therapy package or SKU…';
    await d.click([...dialog().querySelectorAll('button')].find(b => b.textContent.trim() === placeholder));
    const box = dialog().querySelector(`input[placeholder="${placeholder}"]`).parentElement.parentElement.parentElement;
    assert.deepEqual([...box.children].slice(1).map(x => x.textContent), ['Fixture Therapy AFXTA', 'Fixture Therapy BFXTB']);
    await d.click([...dialog().querySelectorAll('button')].find(b => b.textContent.trim() === 'Cancel'));
    assert.deepEqual(await parts(db), ['Fixture Therapy B', 'Fixture Credit A']);
  });
}

for (const [list, left] of [['unlimited_therapy_packages', ['Fixture Credit A', '✨ Therapy']], ['credit_packages', ['Fixture Therapy B', '💳 Credit package']]]) {
  test(`${list} not read: that list is empty as before, the rest of the page stands`, async () => {
    const db = await open({ [list]: { status: 500, error: { code: '57014', message: 'canceling statement due to statement timeout' } } });
    await db.settle(tick);
    assert.deepEqual(names(), ['Fixture New', 'Fixture Old']);
    assert.deepEqual(await parts(db), left);
  });
}
