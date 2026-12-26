// The signed PDF of the public health survey is made by a file of its own (571). It is
// fetched once, when somebody has begun to fill in the form and the browser is idle, so
// that it is here at Submit; who only opens the link fetches nothing for it. A new version
// of the app takes the old files away: then the form goes without its PDF and says so, as
// for any PDF that cannot be made, and the page, with all that was typed and signed on it,
// is not loaded afresh in the middle of sending. Everyone and everything here is made up.
//
//   node --test scripts/survey/tests/survey-pdf-on-demand-571.test.mjs
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { setupDom, bundle, driver, fakeSupabase, REPO } from '../../ui/page-harness.mjs';
import { partsThroughTheTest } from '../../ui/parts.mjs';

const dom = setupDom('https://energia.invalid/survey/tok');
const parts = partsThroughTheTest();
const PART_NOT_LOADED = 'A part of the app could not be loaded. Check the connection, reload the page and try again.';

// As Vite asks for a file: one that cannot be had is said to the window first, where the app
// may answer by loading the page afresh (lib/staleChunks); the import then has no answer.
let whenGone, reloads = 0;
const ask = globalThis.__part;
globalThis.__part = (...file) => ask(...file).catch(payload => {
  let thrown = true;
  whenGone({ payload, preventDefault: () => { thrown = false; } });
  if (thrown) throw payload;
});

/** A pad that needs no canvas, and a PDF that holds what it was made of. */
const madeUp = { name: 'made up', setup(b) {
  b.onResolve({ filter: /\/components\/SignaturePad$/ }, () => ({ path: 'pad', namespace: 'made up' }));
  b.onLoad({ filter: /^pad$/, namespace: 'made up' }, () => ({ loader: 'tsx', resolveDir: REPO,
    contents: `export default ({ onChange }) => <button type="button" onClick={() => onChange('data:image/png;base64,SIGNED')}>sign</button>;` }));
  b.onResolve({ filter: /\/lib\/surveyPdf$/ }, () => ({ path: 'pdf', namespace: 'made up' }));
  b.onLoad({ filter: /^pdf$/, namespace: 'made up' }, () => ({ loader: 'js', contents: 'export const buildSurveyPdf = of => JSON.stringify(of);' }));
} };

const idle = new Map(); let turn = 0;
dom.window.requestIdleCallback = fn => { idle.set(turn += 1, fn); return turn; };
dom.window.cancelIdleCallback = id => { idle.delete(id); };
const nowIdle = async () => { const due = [...idle.values()]; idle.clear(); due.forEach(fn => fn()); await d.tick(3); };

let mod, d, opened = 0;
after(async () => { await d.unmount(); dom.window.close(); });
/** The form as whoever scans the code has it: nothing fetched on demand yet, nothing remembered. */
async function open() {
  if (d) await d.unmount();
  parts.newPage(); parts.asked.length = 0; reloads = 0;
  mod = await bundle(`
    export const opened = ${opened += 1};
    import React from 'react';
    export { default as PublicSurveyPage } from './src/pages/PublicSurveyPage';
    export { reloadOnStaleChunks } from './src/lib/staleChunks';
    export { MemoryRouter, Routes, Route } from 'react-router-dom';
    export { createRoot } from 'react-dom/client';
    export { act } from 'react';
    export { React };`, { plugins: [parts.plugin, madeUp] });
  d = driver(mod, dom);
  mod.reloadOnStaleChunks({ addEventListener: (_, listener) => { whenGone = listener; },
    sessionStorage: { getItem: () => null, setItem: () => undefined }, location: { reload: () => { reloads += 1; } } });
  const db = globalThis.__supabase = fakeSupabase({
    tables: { health_symptom_options: [['o-1', 'Pain', 'Back'], ['o-2', 'Sleep', 'Wakes early']].map(([id, category, label]) => ({ id, category, label, is_active: true })) },
    rpc: {
      survey_link_info: () => ({ valid: true, store_name: 'Made-up Store', event_name: null }),
      active_customer_source_options: () => [{ id: 's-1', label: 'Poster', requires_details: false }, { id: 's-2', label: 'A friend', requires_details: true }],
      submit_health_survey: () => ({ survey_no: 'HS-1' }),
    },
  });
  const { React: { createElement: h }, MemoryRouter, Routes, Route, PublicSurveyPage } = mod;
  await d.mount(h(MemoryRouter, { initialEntries: ['/survey/tok'] }, h(Routes, null, h(Route, { path: '/survey/:token', element: h(PublicSurveyPage) }))));
  return db;
}
const type = (id, value) => d.setValue(document.getElementById(id), value);
const all = selector => [...document.querySelectorAll(selector)];

/** Every kind of answer, once. The phone number is one of those kept for made-up people. */
async function fillIn() {
  await type('sv-first-name', 'Mary Ann'); await type('sv-last-name', 'Made-Up');
  for (const [n, value] of ['5', '6', '1980'].entries()) await d.setValue(all('.survey-dob-row select')[n], value);
  await type('sv-age', '46');
  await d.click(d.button('Female'));
  await d.setValue(all('.phone-input select')[0], 'AU'); await type('sv-phone', '491570006');
  await type('sv-email', 'maryann@example.com');
  await type('sv-source', 's-2'); await type('sv-source-details', 'Bo');
  await type('sv-occupation', 'Baker'); await type('sv-event', 'Made-up Fair');
  for (const [n, yes] of [true, false, false, true].entries()) await d.click(d.button(yes ? 'Yes' : 'No', all('.survey-yesno')[n]));
  await type('sv-treatment', 'Physiotherapy');
  await d.toggle(all('.survey-symptom-row input')[0]); await d.setValue(all('.survey-duration')[0], '2 weeks');
  await type('sv-others', 'Cold hands');
  await d.toggle(all('.survey-consent input')[0]);
  await d.click(d.button('sign'));
}
const submit = () => d.submit(document.querySelector('form'));

/** What the page has always sent for these answers, word for word and in this order. */
function theForm() {
  const p = { first_name: 'Mary Ann', last_name: 'Made-Up', full_name: 'Mary Ann Made-Up', date_of_birth: '1980-06-05', age: '46', sex: 'female', phone: '+61491570006', email: 'maryann@example.com', occupation: 'Baker',
    source_option_id: 's-2', source_details: 'Bo', event_name: 'Made-up Fair', has_medical_condition: true, drinks_alcohol: false, smokes: false, on_treatment: true, treatment_list: 'Physiotherapy', others_text: 'Cold hands',
    consent_newsletter_email: true, consent_marketing_email: false, consent_marketing_sms: false, consent_marketing_phone: false,
    signature_data: 'data:image/png;base64,SIGNED', signed_date: new Date(Date.now() + 8 * 3600 * 1000).toISOString().slice(0, 10) };
  const pdf = { store_name: 'Made-up Store', event_name: p.event_name, full_name: p.full_name, date_of_birth: p.date_of_birth, age: p.age, sex: p.sex, phone: p.phone, email: p.email, occupation: p.occupation, source_label: 'A friend', source_details: 'Bo',
    has_medical_condition: true, drinks_alcohol: false, smokes: false, on_treatment: true, treatment_list: p.treatment_list, others_text: p.others_text,
    consent_newsletter_email: true, consent_marketing_email: false, consent_marketing_sms: false, consent_marketing_phone: false,
    signature_data: p.signature_data, signed_date: p.signed_date, symptoms: [{ category: 'Pain', label: 'Back', duration_text: '2 weeks' }] };
  return { p_token: 'tok', p_payload: { ...p, device_info: dom.window.navigator.userAgent.slice(0, 250) }, p_symptoms: [{ option_id: 'o-1', duration_text: '2 weeks' }], p_pdf_base64: JSON.stringify(pdf) };
}
const sent = db => JSON.stringify(db.calls.filter(c => c.rpc === 'submit_health_survey').map(c => c.args));
/** Sent once and thanked for; the page is the one the person began on, and nothing was read a second time for it. */
function thanked(db, form) {
  assert.equal(sent(db), JSON.stringify([form]));
  assert.ok(document.body.textContent.includes('Thank you!Your New Customer Form has been received. Your reference is HS-1.'), document.body.textContent);
  assert.equal(reloads, 0);
  assert.deepEqual(db.calls.map(c => c.rpc ?? c.table).sort(), ['active_customer_source_options', 'health_symptom_options', 'submit_health_survey', 'survey_link_info']);
}

test('who only opens the form fetches nothing for the PDF, nor who takes the only answer back; who has begun fetches it once, when the browser is idle', async () => {
  await open();
  await nowIdle();
  assert.deepEqual(parts.asked, []);
  await type('sv-first-name', 'Mary'); await type('sv-first-name', '');
  await nowIdle();
  assert.deepEqual(parts.asked, [], 'an empty form again');
  await type('sv-first-name', 'Mary');
  assert.deepEqual(parts.asked, [], 'not while they are typing');
  await nowIdle();
  assert.deepEqual(parts.asked, ['surveyPdf']);
  await fillIn(); await nowIdle();
  assert.deepEqual(parts.asked, ['surveyPdf']);
});

for (const begun of [true, false]) {
  test(`${begun ? 'fetched while the form was filled in' : 'Submit before the browser was idle: fetched then, as before'}: the form goes with its PDF, as it always did`, async () => {
    const db = await open();
    await fillIn();
    if (begun) await nowIdle();
    assert.deepEqual(parts.asked, begun ? ['surveyPdf'] : []);
    await submit();
    thanked(db, theForm());
    assert.deepEqual(parts.asked, ['surveyPdf']);
  });
}

test('Submit while the file is on its way waits for it: one fetch, one form', async () => {
  const db = await open(), come = parts.hold('surveyPdf');
  await fillIn(); await nowIdle();
  await submit(); await submit();
  assert.deepEqual([sent(db), d.button('Submitting…').disabled], ['[]', true]);
  come(); await d.tick();
  thanked(db, theForm());
  assert.deepEqual(parts.asked, ['surveyPdf']);
});

test('a new version of the app once the file is here takes nothing away', async () => {
  const db = await open();
  await fillIn(); await nowIdle();
  const mend = parts.break('surveyPdf');
  await submit(); mend();
  thanked(db, theForm());
});

for (const begun of [true, false]) {
  test(`the file is gone ${begun ? 'before it could be fetched' : 'at Submit'}: the form is sent once, without its PDF and saying so, and the page stays`, async () => {
    const db = await open(), mend = parts.break('surveyPdf');
    await fillIn();
    if (begun) await nowIdle();
    assert.deepEqual([parts.asked.length > 0, reloads], [begun, 0], 'and nobody is told while they fill in the form');
    assert.ok(!document.body.textContent.includes(PART_NOT_LOADED));
    await submit(); mend();
    const form = theForm();
    thanked(db, { ...form, p_payload: { ...form.p_payload, pdf_error: PART_NOT_LOADED }, p_pdf_base64: null });
  });
}
