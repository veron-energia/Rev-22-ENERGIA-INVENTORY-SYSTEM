// The customer picker (571): one search in the database instead of a read of
// the table with its filters, the same people either way, and the same picker
// on a database without customer_picker. The component's own code; every
// person is made up.
//
//   node --test scripts/ui/tests/customer-picker-571.test.mjs
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { setupDom, bundle, driver } from '../page-harness.mjs';
import { road } from '../road.mjs';

const dom = setupDom();
const mod = await bundle(`
  import React from 'react';
  export { CustomerSearchSelect } from './src/components/SearchSelect';
  export { forgetAbsent } from './src/lib/partReads';
  export { createRoot } from 'react-dom/client';
  export { act } from 'react';
  export { React };`);
const { React } = mod, d = driver(mod, dom);
after(async () => { await d.unmount(); dom.window.close(); });

const PICKER = 'customer_picker', AFTER_TYPING = 260;
const people = [['ann', 'Ann Made-Up', '+61255504561'], ['ben', 'Ben Made-Up', '+61255504562'], ['cat', 'Cat Made-Up', '+61255504563']]
  .map(([id, full_name, phone]) => ({ id, full_name, phone, email: `${id}@energia.invalid`, notes: id === 'ben' ? 'CUST-0042' : null, deleted_at: null }));
const tick = () => d.tick(2);
const typed = async words => { await d.setValue(document.querySelector('input'), words); await new Promise(r => setTimeout(r, AFTER_TYPING)); await tick(); };
const names = () => people.map(p => p.full_name).filter(name => d.text().includes(name));

async function open({ with571 = true, excludeId, fail = {} } = {}) {
  mod.forgetAbsent();
  const find = ({ p_query }) => people.filter(p => p.full_name.toLowerCase().includes(p_query.trim().toLowerCase()));
  const db = road({ tables: { customers: people }, rpc: with571 ? { [PICKER]: find } : {}, fail });
  // What the table is asked, as the page wrote it.
  const from = db.client.from; db.asked = [];
  db.client.from = name => { const q = from(name); for (const k of ['is', 'order', 'limit', 'or', 'eq']) { const was = q[k]; q[k] = (...a) => { db.asked.push([k, ...a]); return was(...a); }; } return q; };
  globalThis.__supabase = db.client;
  const chosen = [];
  const Box = () => { const [value, set] = React.useState(''); return React.createElement(mod.CustomerSearchSelect, { value, excludeId, onChange: id => { chosen.push(id); set(id); } }); };
  await d.mount(React.createElement(Box));
  await d.click(document.querySelector('button')); await new Promise(r => setTimeout(r, AFTER_TYPING)); await tick();
  return Object.assign(db, { chosen });
}

test('one request per search, with the words as typed; what comes back is offered, the excluded person never', async () => {
  const db = await open({ excludeId: 'cat' });
  assert.deepEqual(db.sent, [{ name: PICKER, args: { p_query: '', p_limit: 50 } }]);
  assert.ok(d.text().includes('Searching…'));
  await db.settle(tick);
  assert.deepEqual(names(), ['Ann Made-Up', 'Ben Made-Up']);
  assert.ok(d.text().includes('+61255504562 · ben@energia.invalid · CUST-0042'));
  await typed(' (+65) 9123, ');
  assert.deepEqual(db.sent.at(-1), { name: PICKER, args: { p_query: ' (+65) 9123, ', p_limit: 50 } }, 'the database trims and reads phones itself');
  await db.settle(tick);
  assert.ok(d.text().includes('No matching customer'));
  await typed('ben'); await db.settle(tick);
  await d.click([...document.querySelectorAll('div')].filter(x => x.textContent.startsWith('Ben Made-Up')).at(-1));
  assert.deepEqual(db.chosen, ['ben']);
  assert.ok(document.querySelector('button').textContent.startsWith('Ben Made-Up (+61255504562)'));
  assert.ok(!db.sent.some(s => s.name === 'customers'), 'the table itself is not read');
});

test('typing goes out once it pauses; a slow answer to an older search is dropped', async () => {
  const db = await open(); await db.settle(tick); db.forget();
  await d.setValue(document.querySelector('input'), 'a'); await d.setValue(document.querySelector('input'), 'an');
  await typed('ann');
  assert.deepEqual(db.sent.map(s => s.args.p_query), ['ann']);
  await typed('ben');
  db.answer(PICKER, { last: true }); await tick();
  assert.deepEqual(names(), ['Ben Made-Up']);
  db.answer(PICKER); await tick();
  assert.deepEqual(names(), ['Ben Made-Up'], 'Ann’s search came last and is not shown');
});

test('a database without customer_picker: today’s read, asked for once and remembered', async () => {
  const db = await open({ with571: false });
  assert.deepEqual(db.out(), [PICKER]);
  await db.settle(tick);
  assert.deepEqual(names(), people.map(p => p.full_name));
  assert.deepEqual(db.asked, [['is', 'deleted_at', null], ['order', 'full_name'], ['limit', 50]]);
  db.asked.length = 0; db.forget();
  await typed('+65 9123 4567,(x)'); await typed('+65 9123 4567'); await db.settle(tick);
  assert.deepEqual(db.sent.map(s => s.name), ['customers', 'customers']);
  const like = w => `full_name.ilike.%${w}%,phone.ilike.%${w}%,email.ilike.%${w}%,notes.ilike.%${w}%`;
  assert.deepEqual(db.asked.filter(a => a[0] === 'or').map(a => a[1]),
    [like('+65 9123 4567  x '), `${like('+65 9123 4567')},phone.ilike.%6591234567%,phone.ilike.%91234567%`]);
  await typed('0fbd7a52-1111-4222-8333-444455556666');
  assert.ok(db.asked.at(-1)[1].endsWith(',id.eq.0fbd7a52-1111-4222-8333-444455556666'));
  await db.settle(tick);
});

test('a search that fails finds nobody, as before, and the next one is asked again', async () => {
  const db = await open({ fail: { [PICKER]: { status: 500, error: { code: '57014', message: 'timeout' } } } });
  await db.settle(tick);
  assert.ok(d.text().includes('No matching customer') && !d.text().includes('Searching…'));
  assert.deepEqual(db.sent.map(s => s.name), [PICKER], 'a timeout is not "not there"');
  delete db.fail[PICKER];
  await typed('ann'); await db.settle(tick);
  assert.deepEqual(names(), ['Ann Made-Up']);
});
