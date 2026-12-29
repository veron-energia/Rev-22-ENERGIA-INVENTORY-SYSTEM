// 574: a promotion line holds one therapy row per service. The refund panel
// shows each under its own name (keyed by its own row, so two rows of one line
// are two entries); a therapy line on its own shows as before.
//
// Fixtures only: every name and amount is made up.
// Run: node --test scripts/invoices/tests/promotion-sessions-panel-574.test.mjs
import { JSDOM } from 'jsdom';
import { build, stop } from 'esbuild';
import { test } from 'node:test';
import assert from 'node:assert/strict';

const dom = new JSDOM('<!doctype html><html><body><div id="root"></div></body></html>',
  { url: 'https://tests.invalid', pretendToBeVisual: true });
for (const k of ['window', 'document', 'navigator', 'HTMLElement', 'Element', 'Node', 'Event',
                 'KeyboardEvent', 'MouseEvent', 'getComputedStyle', 'requestAnimationFrame',
                 'cancelAnimationFrame']) {
  try { globalThis[k] = dom.window[k]; }
  catch { Object.defineProperty(globalThis, k, { value: dom.window[k], configurable: true, writable: true }); }
}
globalThis.IS_REACT_ACT_ENVIRONMENT = true;
const errors = [];
const consoleError = console.error;
console.error = (...a) => { const m = String(a[0]); if (m.includes('same key')) errors.push(m); if (!m.includes('not wrapped in act')) consoleError(...a); };

const session = (id, line, service, name, used, unused) => ({ invoice_item_id: line, session_id: id, service_id: service, name,
  used, unused, paid_value: 100, max_refund: 50 });
const options = {
  financial: { status: 'paid', total: 900, net_received: 900, outstanding: 0, refund_due: 0, refunded: 0 },
  sources: [], benefits: [], stock: [], review_required: false,
  lines: [{ invoice_item_id: 'line-p', name: 'XP Quiet Year', remaining: 800, line_kind: 'promotion' },
          { invoice_item_id: 'line-t', name: 'XP Rub', remaining: 100, line_kind: 'therapy' }],
  therapy_sessions: [session('s-1', 'line-p', 'sv-1', 'XP Wrap', 1, 2), session('s-2', 'line-p', 'sv-2', 'XP Steam', 0, 7),
                     session('s-3', 'line-t', 'sv-3', 'XP Rub', 0, 2)],
};
globalThis.__supabase = {
  from: () => {
    const q = { select: () => q, eq: () => q, is: () => q, in: () => q,
      order: () => Promise.resolve({ data: [], error: null }),
      then: (res, rej) => Promise.resolve({ data: [], error: null }).then(res, rej) };
    return q;
  },
  rpc: name => Promise.resolve({ data: name === 'invoice_refund_options' ? options : null, error: null }),
};

const built = await build({
  stdin: {
    contents: `
      export { InvoiceFinancePanel } from './src/components/invoices/InvoiceFinancePanel';
      export { createRoot } from 'react-dom/client';
      export { act } from 'react-dom/test-utils';
      export { default as React } from 'react';`,
    resolveDir: process.cwd(), loader: 'ts',
  },
  bundle: true, write: false, format: 'esm', jsx: 'automatic',
  loader: { '.css': 'empty' },
  define: { 'process.env.NODE_ENV': '"development"' },
  plugins: [{ name: 'stub', setup(b) {
    b.onResolve({ filter: /(^|\/)supabase$/ }, () => ({ path: 'stub', namespace: 'st' }));
    b.onLoad({ filter: /.*/, namespace: 'st' }, () => ({
      contents: 'export const supabase = globalThis.__supabase;', loader: 'js' }));
  } }],
});
await stop();
const { InvoiceFinancePanel, createRoot, act, React } =
  await import('data:text/javascript;base64,' + Buffer.from(built.outputFiles[0].text).toString('base64'));

test('two services of one promotion line: each under its own name; a therapy line as before', async () => {
  const root = createRoot(document.getElementById('root'));
  await act(async () => {
    root.render(React.createElement(InvoiceFinancePanel, {
      invoiceId: 'INV-1', canManage: true, payments: [], methods: [],
      requestedMode: 'refund', onRequestHandled: () => {}, onChanged: async () => {} }));
  });
  for (let i = 0; i < 4; i++) await act(async () => { await new Promise(r => setTimeout(r, 0)); });
  const rows = Array.from(document.querySelectorAll('p')).map(p => p.textContent).filter(t => t.includes('unused session'));
  assert.deepEqual(rows, [
    'XP Wrap · 1 used · 2 unused session(s).',
    'XP Steam · 0 used · 7 unused session(s).',
    '0 used · 2 unused session(s). Refund whole unused sessions only, up to S$50.00.',
  ]);
  assert.deepEqual(errors, [], 'React saw two rows with one key');
  await act(async () => root.unmount());
  dom.window.close();
  for (const h of process._getActiveHandles?.() ?? []) if (h?.constructor?.name === 'MessagePort') h.unref?.();
});
