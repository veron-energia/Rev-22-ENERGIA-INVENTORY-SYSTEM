// What is saved is saved once, whenever and however often its button is pressed
// (26 Dec 2026; payments: scripts/invoices/tests/payment-pressed-twice.test.mjs).
// In these places the button could be pressed again before the page had read
// back what it saved, or after a later step had failed, and the server took it
// as something new. The pages' own code; everyone and everything here is invented.
//
//   node --test scripts/ui/tests/pressed-twice.test.mjs
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { setupDom, bundle, driver } from '../page-harness.mjs';
import { slowRoad } from '../slow-road.mjs';

const dom = setupDom();
const raw = { name: 'raw', setup(b) {
  b.onResolve({ filter: /\?raw$/ }, () => ({ path: 'raw', namespace: 'raw' }));
  b.onLoad({ filter: /.*/, namespace: 'raw' }, () => ({ loader: 'text', contents: 'The contract' }));
} };
const mod = await bundle(`
  import React from 'react';
  export { VoucherClaimPanel } from './src/components/therapy/VoucherClaimPanel';
  export { PurchasedClaimPanel } from './src/components/therapy/PurchasedClaimPanel';
  export { default as TherapyPage } from './src/pages/TherapyPage';
  export { default as PromotionsPage } from './src/pages/PromotionsPage';
  export { VoucherEditModal } from './src/components/VoucherEditModal';
  export { default as SurveyDetailModal } from './src/components/SurveyDetailModal';
  export { WebsiteTab } from './src/components/events/WebsiteTab';
  export { MemoryRouter } from 'react-router-dom';
  export { createRoot } from 'react-dom/client';
  export { act } from 'react';
  export { React };
`, { stubAuth: true, plugins: [raw] });
const h = mod.React.createElement;
const d = driver(mod, dom);
const tick = () => d.tick(3);
after(async () => { await d.unmount(); dom.window.close(); });

const there = { is_active: true, deleted_at: null };
const olive = { id: 'olive', full_name: 'Olive Owner', role: 'owner', ...there };
const none = () => {};
/** The window or page, opened and read to the end. */
async function open(server, element) {
  globalThis.__auth = { profile: olive, assignments: [], session: { user: { id: 'olive' } }, user: { id: 'olive' } };
  const road = slowRoad(server, tick);
  await d.mount(h(mod.MemoryRouter, {}, element)); await road.all();
  return road;
}
const seen = () => document.body.textContent.replace(/\s+/g, ' ');
const $ = sel => document.querySelector(sel);
/** Presses the button of this name if it is there and lets itself be pressed. */
const press = name => async () => {
  const b = [...document.querySelectorAll('button')].find(x => (typeof name === 'string' ? x.textContent.trim() === name : name.test(x.textContent.trim())));
  if (b && !b.disabled) await d.click(b);
};
const click = async (name, road) => { const b = d.button(name); assert.ok(b, name); await d.click(b); await road.all(); };
/** As the server since 514: the same request id gives the first answer again. */
const once = work => { const kept = new Map(); return a => { if (!kept.has(a.p_request_id)) kept.set(a.p_request_id, work(a)); return kept.get(a.p_request_id); }; };

test('reward vouchers: Collect hands over what was chosen once; chosen again, it is a second hand-over', async () => {
  const handed = [], left = () => 7 - handed.reduce((n, q) => n + q, 0);
  const road = await open({ rpc: {
    entitlement_voucher_state: () => ({ entitlement_id: 'r1', entitlement_no: 'LEG-1', package_name: 'Made-up Bundle', entitled: 10, claimed: 10 - left(), revoked: 0, remaining: left(), claim_deadline: '2099-03-31',
      deadline_passed: false, status: 'pending_activation', cancelled: false, snapshot_present: true, blocked_reason: null, owner_or_manager_only: false,
      eligible: [{ voucher_id: 'v1', name: 'Made-up Voucher', available: 20, still_offered: true }] }),
    claim_entitlement_vouchers: once(a => { const n = a.p_selections[0].quantity; if (n > left()) throw new Error(`Only ${left()} left to claim`); handed.push(n); return { claimed_now: n, invoice_no: 'VC-1' }; }),
  } }, h(mod.VoucherClaimPanel, { entitlementId: 'r1', canClaim: true, onClose: none }));
  for (const times of [1, 2]) {
    await d.setValue($('#vc-wanted'), '2'); await d.click(d.button('Choose vouchers'));
    await d.setValue($('.voucher-claim-table tbody input'), '2');
    await road.impatient(press(/^Collect \d/), 'claim_entitlement_vouchers');
    assert.deepEqual(handed, Array(times).fill(2));
    assert.ok(seen().includes(`${left()}Left`) && seen().includes('Handed over 2'));
  }
});

test('a purchase’s vouchers: an answer that was lost, then pressed again and again: handed over once', async () => {
  const handed = [], known = new Set(), left = () => 10 - handed.reduce((n, q) => n + q, 0);
  const road = await open({
    tables: { vouchers: [{ id: 'v1', name: 'Made-up Voucher', qty_type: 'unlimited', reward_eligible: true, ...there }] },
    rpc: {
      purchased_therapy_unit_state: () => ({ purchased_id: 'p1', entitlement_no: 'UTP-1', unit_label: 'Made-up Therapy', store_id: 'shop', offered_choices: ['voucher'], offers_choice: false, benefit_choice: 'voucher', choice_pending: false,
        choice_deadline: '2099-03-31', status: 'chosen', voucher_qty: 10, vouchers: { entitled: 10, claimed: 10 - left(), remaining: left() }, eligible_vouchers: [{ voucher_id: 'v1', name: 'Made-up Voucher' }], eligible_services: [], can_switch: false }),
      claim_purchased_therapy: a => {
        if (known.has(a.p_request_id)) throw new Error('That claim has already been submitted');
        known.add(a.p_request_id); handed.push(a.p_voucher_selections[0].quantity); return { claim: { claimed_now: 3, issued: [], invoice_no: 'VC-1' } };
      },
    },
  }, h(mod.PurchasedClaimPanel, { purchasedId: 'p1', customerName: 'Mia Made-Up', canCollectVouchers: true, canSwitch: false, onDone: none, onSwitch: none, onClose: none }));
  await d.setValue($('[role="dialog"] input[type="number"]'), '3');
  await press('Collect 3 vouchers')(); await road.lose('claim_purchased_therapy');
  await road.impatient(press(/^Collect \d/), 'claim_purchased_therapy');
  assert.deepEqual(handed, [3]);
  assert.ok(seen().includes('That claim has already been submitted') && seen().includes('3 collected, 7 left'));
});

for (const [what, tab, add, holder, name] of [['package', 'Credit Packages', 'New Package', '$1,000 Credit Package', 'upsert_credit_package'], ['bundle', 'Premium Bundles', 'New Bundle', 'Bundle A', 'upsert_premium_bundle']]) {
  test(`a new ${what}: Save makes one, and after a SKU that was refused it changes that one`, async () => {
    const made = [], skus = [];
    const save = a => { if (a.p_id) { Object.assign(made.find(m => m.id === a.p_id), { name: a.p_name }); return a.p_id; } made.push({ id: `new-${made.length + 1}`, name: a.p_name, from: a.p_effective_from }); return made.at(-1).id; };
    const road = await open({ rpc: {
      [name]: save, set_catalogue_reward: () => null, credit_package_effective_rules: () => ({ paid: [], bonus: [] }), therapy_list_page: () => ({ rows: [], total: 0, pages: 1 }),
      set_catalogue_sku: a => { if (a.p_sku === 'TAKEN') throw new Error('SKU "TAKEN" is already used by another item.'); skus.push([a.p_id, a.p_sku]); return null; },
    } }, h(mod.TherapyPage));
    await click(tab, road); await click(add, road);
    const field = ph => $(`[role="dialog"] input[placeholder="${ph}"]`);
    await d.setValue(field(holder), `Made-up ${what}`); await d.setValue($('[role="dialog"] input[placeholder^="e.g. "]'), 'TAKEN');
    for (let n = 0; n < 3; n++) { await press('Save')(); await road.next(); }
    await road.impatient(press('Save'), name);
    assert.deepEqual(made.map(m => m.name), [`Made-up ${what}`]);
    assert.ok(seen().includes('SKU "TAKEN" is already used'));
    await d.setValue($('[role="dialog"] input[placeholder^="e.g. "]'), 'FREE'); await road.impatient(press('Save'), name + '-');
    assert.deepEqual([made.length, skus.at(-1)], [1, ['new-1', 'FREE']]);
    assert.ok(!$('[role="dialog"]'), 'saved, it closes');
  });
}

test('a promotion’s choice group and its option: pressed again and again, each is there once', async () => {
  const road = await open({ tables: {
    promotions: [{ id: 'promo', name: 'Made-up Promotion', code: 'MP', promotion_type: 'bundle', fixed_price: 10, ...there }],
    products: [{ id: 'soap', name: 'Made-up Soap', sku: 'SOAP', selling_price: 5, ...there }], stores: [{ id: 'shop', name: 'Made-up Shop', code: 'MS', ...there }],
  } }, h(mod.PromotionsPage));
  await click('Items', road);
  await d.setValue($('input[placeholder^="Group label"]'), 'Choose your soap');
  await road.impatient(press('Group'), 'promotion_choice_groups');
  assert.deepEqual(road.tables.promotion_choice_groups.map(g => g.label), ['Choose your soap']);
  const pick = [...document.querySelectorAll('select')].find(s => s.textContent.includes('Add product option'));
  await d.setValue(pick, 'soap');
  await road.impatient(press('Option'), 'promotion_choice_options');
  assert.deepEqual(road.tables.promotion_choice_options.map(o => o.product_id), ['soap']);
  await d.setValue($('input[placeholder^="Group label"]'), 'And one more'); await road.impatient(press('Group'), 'none');
  assert.equal(road.tables.promotion_choice_groups.length, 2, 'the next one can be added');
});

test('a new voucher whose store prices failed: Save again changes it instead of adding a second', async () => {
  let fail = true, closed = 0;
  const road = await open({ rpc: { set_voucher_price_all_stores: () => { if (fail) throw new Error('made-up failure'); return null; } } },
    h(mod.VoucherEditModal, { voucher: null, onClose: () => { closed++; }, onChanged: none }));
  const [name, code] = document.querySelectorAll('[role="dialog"] input');
  await d.setValue(name, 'Made-up Voucher'); await d.setValue(code, 'MADE1'); await d.setValue($('[role="dialog"] input[type="number"]'), '20');
  await road.impatient(press(/^Save/), 'vouchers');
  assert.ok(seen().includes('the store prices could not be set'));
  assert.deepEqual(road.tables.vouchers.map(v => v.code), ['MADE1']);
  fail = false; await d.setValue(name, 'Made-up Voucher, renamed'); await press(/^Save/)(); await road.all();
  assert.deepEqual([road.tables.vouchers.map(v => v.name), closed], [['Made-up Voucher, renamed'], 1]);
});

for (const [button, name] of [['Submit as Note', 'a consultant’s note'], ['Save Review', 'a saved review and its note']]) {
  test(`${name}: pressed again and again while the survey is read back, it is there once`, async () => {
    const notes = []; let goals = 'Sleep';
    const road = await open({ rpc: {
      health_survey_detail: () => ({ found: true, symptoms: [], attachments: [], has_pdf: false, reviewer: 'Olive Owner',
        survey: { id: 's1', survey_no: 'HS-1', customer_id: 'mia', store_id: 'shop', full_name: 'Mia Made-Up', first_name: 'Mia', last_name: 'Made-Up', phone: '+61491570156', acidity_result: 'green', health_goals: goals, reviewed_at: '2026-12-01T02:00:00Z' } }),
      consultant_notes_for: () => notes, review_health_survey: a => { goals = a.p_health_goals; return null; },
      add_consultant_note: a => { notes.push({ id: `n${notes.length}`, health_goals: a.p_health_goals, created_at: '2026-12-26T02:00:00Z' }); return null; },
    } }, h(mod.SurveyDetailModal, { surveyId: 's1', onClose: none, onSaved: none }));
    const box = [...document.querySelectorAll('textarea')].find(t => t.value === 'Sleep');
    await d.setValue(box, 'Sleep better');
    const other = press(button === 'Save Review' ? 'Submit as Note' : 'Save Review');
    await road.impatient(async () => { await press(button)(); await other(); }, 'add_consultant_note');
    assert.deepEqual(notes.map(n => n.health_goals), ['Sleep better']);
  });
}

test('a key for an event’s website: Create key pressed again and again makes one', async () => {
  const keys = [];
  const road = await open({ rpc: {
    event_web_settings_get: () => ({ can_manage: true, settings: { code: 'MADE-UP', mode: 'test' }, keys, choices: {} }),
    event_web_key_create: a => { keys.push({ id: `k${keys.length + 1}`, kind: a.p_kind, label: a.p_label, key_hint: 'evk_…' }); return { key: 'evk_made_up', kind: a.p_kind, key_hint: 'evk_…' }; },
  } }, h(mod.WebsiteTab, { event: { id: 'ev', name: 'Made-up Event', event_date: '2099-01-02', days: [], ...there } }));
  await click('Create test key', road);
  await d.setValue($('input[aria-label="Key label"]'), 'Made-up preview');
  await road.impatient(press(/^(Create key|Creating…)$/), 'event_web_key_create');
  assert.deepEqual(keys.map(k => k.label), ['Made-up preview']);
});
