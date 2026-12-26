// The phone field brings the numbering rules of every country, so the pages that
// show it only in a form fetch it apart, when they are open and the browser is
// idle (571). A form opened before it is here has a field that cannot be typed in
// yet; one whose field cannot be had says so in its place, with Try again. The rest
// of the form works and keeps what is typed. The same for two windows that hold
// such a field: Restore deleted customer, and the health survey.
//
//   node --test scripts/customers/tests/phone-field-on-demand-571.test.mjs
import { test, after, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { setupDom, bundle, driver, fakeSupabase, REPO } from '../../ui/page-harness.mjs';
import { partsThroughTheTest } from '../../ui/parts.mjs';

const dom = setupDom('https://energia.invalid/customers');
const parts = partsThroughTheTest();
const pages = `
  import React from 'react';
  export { default as CustomersPage } from './src/pages/CustomersPage';
  export { default as SurveysPage } from './src/pages/SurveysPage';
  export { default as YourDetailsCard } from './src/components/YourDetailsCard';
  export { MemoryRouter } from 'react-router-dom';
  export { createRoot } from 'react-dom/client';
  export { act } from 'react';
  export { React };`;
let mod, d, time = 0;
/** The pages as a browser has them that has just been opened: nothing fetched yet, nothing remembered. */
const afresh = async () => { if (d) await d.unmount(); parts.newPage(); mod = await bundle(`${pages}\n  export const time = ${++time};`, { stubAuth: true, plugins: [parts.plugin] }); d = driver(mod, dom); };
after(async () => { await d.unmount(); dom.window.close(); });

const PART_NOT_LOADED = 'A part of the app could not be loaded. Check the connection, reload the page and try again.';
const NO_FIELD = 'The phone field could not be loaded. Check the connection and try again. If it still fails, copy what you have typed and reload the page.';
let idle = [], early = false;   // early: before the customer was on screen
dom.window.requestIdleCallback = fn => { early ||= !document.body.textContent.includes('Ada Made-Up'); return idle.push(fn); };
dom.window.cancelIdleCallback = id => { idle[id - 1] = null; };
const nowIdle = async () => { const due = idle; idle = []; due.forEach(fn => fn?.()); await d.tick(3); };
beforeEach(async () => { idle = []; early = false; parts.asked.length = 0; await afresh(); });

const ada = { id: 'c-1', full_name: 'Ada Made-Up', first_name: 'Ada', last_name: 'Made-Up', phone: '+6591418501', email: null, is_active: true, created_at: '2026-07-01T00:00:00Z',
  updated_at: '2026-10-01T01:02:03Z', date_of_birth: null, gender: null, occupation: null, notes: null, referred_by: null, source_label: null, deleted_at: null, total_count: 1 };
async function open(page, role = 'owner') {
  const db = globalThis.__supabase = fakeSupabase({ tables: { customers: [ada], stores: [], survey_links: [] }, rpc: {
    search_customers: () => [ada], active_customer_source_options: () => [], customer_match_candidates: () => ({ candidates: [], used: 0, remaining: 3 }),
    update_customer: a => ({ customer_id: a.p_customer_id, changed: Object.keys(a.p_changes) }), deleted_customers: () => ({ rows: [] }), change_customer_phone: () => null,
    customer_survey_overview: () => [{ customer_id: 'c-1', full_name: 'Ada Made-Up', phone: ada.phone, email: null, survey_id: null, total_count: 1, remark_count: 0 }],
    health_survey_holds_list: () => [], my_assigned_stores: () => [{ store_id: 's-1', store_name: 'Made-up Store' }],
    affiliate_portal_details: () => ({ first_name: 'Ada', last_name: 'Made-Up', phone: ada.phone, email: null, login_email: null, route: 'free', request: null }),
  } });
  globalThis.__auth = { profile: { id: 'u-1', full_name: 'Olive Owner', role, is_active: true }, session: { user: { id: 'u-1' } } };
  await d.mount(mod.React.createElement(mod.MemoryRouter, null, mod.React.createElement(mod[page])));
  await mod.act(async () => { await new Promise(r => setTimeout(r, 320)); }); await d.tick();   // the search waits for a pause in the typing
  return db;
}
const windowOf = title => [...document.querySelectorAll('[role="dialog"]')].find(w => w.querySelector('h3')?.textContent === title);
const field = (label, scope = document) => [...scope.querySelectorAll('label')].find(l => l.textContent.startsWith(label)).parentElement.querySelector('input, select, textarea');
const phone = (scope = document) => scope.querySelector('.phone-input input[type="tel"]');
const looks = scope => { const box = scope.querySelector('.phone-input'); return [...box.children].map(el => [el.tagName, el.className, el.type, el.placeholder ?? null, el.getAttribute('aria-label')]); };

test('Customers: the field comes when the browser is idle; until then the form is there and what is typed stays', async () => {
  await open('CustomersPage');
  assert.deepEqual([parts.asked, idle.filter(Boolean).length, early], [[], 1, false], 'the page does not wait for it; it waits for the page');
  const come = parts.hold('PhoneInput');
  await d.click(d.button('Add Customer'));
  assert.deepEqual(parts.asked, ['PhoneInput'], 'asked for by the form that shows it');
  const form = windowOf('Add Customer');
  assert.equal(phone(form).disabled, true);
  await d.setValue(field('First Name', form), 'Bo');
  const before = looks(form);
  field('Last Name', form).focus();
  come(); await d.tick();
  assert.equal(phone(form).disabled, false);
  assert.deepEqual(looks(form), before, 'the same field to look at');
  assert.equal(document.activeElement === field('Last Name', form), true, 'and the one being typed in keeps the cursor');
  assert.equal(field('First Name', form).value, 'Bo');
  await d.setValue(phone(form), '91418502');
  assert.equal(phone(form).value, '9141 8502');
  await d.click(d.button('Cancel', form));
  await d.click(d.button('Edit customer'));
  const edit = windowOf('Edit Customer');
  assert.deepEqual([phone(edit).disabled, phone(edit).value], [false, '9141 8501'], 'there at once from now on');
  await d.click(d.button('Cancel', edit));
  await d.click(d.button('Change phone'));
  assert.equal(document.activeElement === windowOf('Change Phone — Ada Made-Up'), true, 'a window takes the cursor to itself once its fields are drawn, as before');
  assert.deepEqual(parts.asked, ['PhoneInput']);
});

test('Customers: the field is fetched before a form is open, so what goes from the server later takes nothing away', async () => {
  await open('CustomersPage');
  await nowIdle();
  assert.deepEqual(parts.asked, ['PhoneInput']);
  parts.break('PhoneInput');   // a new version of the app, or no connection
  await d.click(d.button('Add Customer'));
  assert.equal(phone(windowOf('Add Customer')).disabled, false);
  assert.equal(parts.asked.length, 1);
});

test('Customers: a field that cannot be had is said in its place, and Try again gets it; a name can be changed without it, and the phone is not touched', async () => {
  const db = await open('CustomersPage');
  const mend = parts.break('PhoneInput');
  await nowIdle();
  assert.deepEqual(parts.asked, ['PhoneInput', 'PhoneInput again']);
  assert.ok(!document.body.textContent.includes(NO_FIELD));
  await d.click(d.button('Edit customer'));
  const edit = windowOf('Edit Customer');
  assert.equal(!!phone(edit), false, 'no field to type in');
  assert.equal(edit.querySelector('[role="alert"]').textContent, `${NO_FIELD}Try again`);
  await d.setValue(field('First Name', edit), 'Adah');
  await d.click(d.button('Try again', edit));
  assert.equal(edit.querySelector('[role="alert"]').textContent, `${NO_FIELD}Try again`);
  assert.deepEqual(parts.asked.slice(2), ['PhoneInput again', 'PhoneInput again'], 'the form that shows it, and the press');
  await d.click(d.button('Save', edit));
  assert.deepEqual(db.calls.filter(c => c.rpc === 'update_customer').map(c => c.args.p_changes), [{ first_name: 'Adah' }]);

  await d.click(d.button('Add Customer'));
  const add = windowOf('Add Customer');
  await d.setValue(field('First Name', add), 'Bo');
  mend();
  await d.click(d.button('Try again', add));
  assert.deepEqual([phone(add).disabled, field('First Name', add).value, !!add.querySelector('[role="alert"]')], [false, 'Bo', false]);
  await d.click(d.button('Cancel', add));
  await d.click(d.button('Change phone'));
  assert.equal(phone(windowOf('Change Phone — Ada Made-Up')).disabled, false);
});

test('a field that comes after its window takes the cursor (autoFocus)', async () => {
  await open('CustomersPage');
  const come = parts.hold('PhoneInput');
  await d.click(d.button('Change phone'));
  const change = windowOf('Change Phone — Ada Made-Up');
  assert.equal(phone(change).disabled, true);
  come(); await d.tick();
  assert.equal(document.activeElement === phone(change), true);
});

test('Restore deleted customer and the health survey: the window is there at the press, and says so when its file cannot be had', async () => {
  await open('CustomersPage');
  const come = parts.hold('DeletedCustomersModal');
  const restore = [...document.querySelectorAll('button')].find(b => /deleted/i.test(b.textContent));
  await d.click(restore);
  assert.equal(windowOf('Restore deleted customer').textContent, 'Restore deleted customer✕Loading…');
  come(); await d.tick();
  assert.ok(windowOf('Restore deleted customer').textContent.includes('No deleted customers found.'));

  await afresh(); await open('SurveysPage');
  const mend = parts.break('SurveyDetailModal');
  await d.click(document.querySelector('[data-open-survey="c-1"]'));
  assert.equal(windowOf('Survey').querySelector('[role="alert"]').textContent, `${PART_NOT_LOADED}Try again`);
  await d.click(d.button('Close'));
  assert.equal(windowOf('Survey'), undefined);
  mend(); await nowIdle();
  assert.deepEqual(parts.asked.filter(a => a.startsWith('Survey')).length, 3, 'a later try reaches the server');
  await d.click(document.querySelector('[data-open-survey="c-1"]'));
  assert.ok(windowOf('New survey — Ada Made-Up'));
});

test('an Inventory Manager, who adds no customer and opens no survey, fetches neither', async () => {
  for (const page of ['CustomersPage', 'SurveysPage']) {
    await open(page, 'inventory_manager');
    await nowIdle();
    assert.deepEqual(parts.asked, []);
  }
  await open('SurveysPage', 'staff');
  await nowIdle();
  assert.deepEqual(parts.asked, ['SurveyDetailModal']);
});

test('the portal\'s Your details: the same field, and the name can be changed without it', async () => {
  await open('YourDetailsCard', 'affiliate');
  await nowIdle();
  assert.deepEqual(parts.asked, [], 'few change their details, most of them on a phone: fetched at the press');
  const mend = parts.break('PhoneInput');
  await d.click(d.button('Change my details'));
  assert.equal(document.querySelector('[role="alert"]').textContent, `${NO_FIELD}Try again`);
  assert.equal(document.querySelector('#details-first').value, 'Ada');
  await d.setValue(document.querySelector('#details-first'), 'Adah');
  mend();
  await d.click(d.button('Try again'));
  assert.deepEqual([phone().disabled, phone().value, document.querySelector('#details-first').value], [false, '9141 8501', 'Adah']);
});

test('the pages whose form is there from the start keep the field in their own file', () => {
  for (const page of ['PublicSurveyPage', 'ReferralSignupPage', 'AffiliateJoinPage', 'AffiliateVerifyPage']) {
    assert.match(readFileSync(`${REPO}src/pages/${page}.tsx`, 'utf8'), /import PhoneInput(, \{[^}]*\})? from '\.\.\/components\/PhoneInput';/, page);
  }
});
