// The files only some presses need are fetched then, or when the browser is
// idle, not with the page (571): the spreadsheet library, what draws a PDF, the
// phone numbers of the world. The person sees the same as before; a file that is
// on its way or cannot be fetched is said where it was needed, what is typed
// stays, and every later try reaches the server, also in a browser that remembers
// a failure (the stand-in in scripts/ui/parts.mjs does).
//
//   node --test scripts/ui/tests/files-on-demand-571.test.mjs
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { basename, dirname, join, resolve } from 'node:path';
import { build, transform } from 'esbuild';
import { rollup } from 'rollup';
import { setupDom, bundle, driver, REPO } from '../page-harness.mjs';
import { partsThroughTheTest } from '../parts.mjs';

const dom = setupDom();
const parts = partsThroughTheTest();
/** The spreadsheet library, saying what it would save. */
const saved = globalThis.__saved = [];
const xlsx = { name: 'xlsx', setup(b) {
  b.onResolve({ filter: /^xlsx$/ }, () => ({ path: 'xlsx', namespace: 'made up' }));
  b.onLoad({ filter: /^xlsx$/, namespace: 'made up' }, () => ({ loader: 'js', contents: `
    export const utils = { json_to_sheet: body => ({ body }), book_new: () => ({}), book_append_sheet: (wb, ws) => { wb.body = ws.body; } };
    export const writeFile = (wb, name) => { globalThis.__saved.push([name.replace(/-\\d{4}-\\d\\d-\\d\\d\\.xlsx$/, ''), wb.body.map(r => r.Name)]); };` }));
} };
let times = 0;
/** The app's files as a page just opened has them: no part is here yet. */
const pageOpened = () => { parts.newPage(); return bundle(`
  export const opened = ${times += 1};
  import React from 'react';
  export * from './src/lib/onDemand';
  export * as stale from './src/lib/staleChunks';
  export { partOnDemand, windowOnDemand } from './src/components/partOnDemand';
  export { ExcelExportButton } from './src/components/ExcelExport';
  export { createRoot } from 'react-dom/client';
  export { act } from 'react';
  export { React };
`, { plugins: [parts.plugin, xlsx] }); };
const mod = await pageOpened();
const { React, onDemand, PART_NOT_LOADED, fetchWhenIdle, fetchingOnDemand, stale, partOnDemand, windowOnDemand, ExcelExportButton } = mod;
const d = driver(mod, dom);
after(async () => { await d.unmount(); dom.window.close(); });
const seen = () => document.body.textContent.replace(/\s+/g, ' ').trim();
const later = () => { let give, fail; const promise = new Promise((y, n) => { give = y; fail = n; }); return { promise, give, fail }; };
const NOT_FETCHED = file => new TypeError(`Failed to fetch dynamically imported module: https://energia.invalid/assets/${file}`);
/** As Safari says it: without the file's name. */
const SAFARI = () => new TypeError('Importing a module script failed.');
/** A part like the app's own, whose file is on the made-up server. */
const partOf = (name, what) => onDemand(() => globalThis.__part(name, async () => what));
const turns = async (n = 5) => { for (let i = 0; i < n; i++) await new Promise(r => setTimeout(r, 0)); };

// ── one fetch, a second try, a sentence ────────────────────────────────────
test('a part is fetched once, however many ask, and is there at once from then on', async () => {
  const file = later(); let asked = 0;
  const part = onDemand(() => { asked++; return file.promise; });
  assert.equal(asked, 0, 'not before it is asked for');
  const two = [part.load(), part.load()];
  assert.equal(part.ready, undefined); assert.equal(fetchingOnDemand(), true);
  file.give('the part');
  assert.deepEqual(await Promise.all(two), ['the part', 'the part']);
  assert.equal(part.ready, 'the part'); assert.equal(fetchingOnDemand(), false);
  assert.equal(await part.load(), 'the part');
  assert.equal(asked, 1);
});

test('a fetch that fails is tried once more, under another address; one that fails twice is said, and every later press reaches the server', async () => {
  const part = partOf('part', 'the part'), mend = parts.break('part');
  parts.asked.length = 0;
  const said = e => e.message === PART_NOT_LOADED;
  await assert.rejects(part.load(), said);
  assert.deepEqual(parts.asked, ['part', 'part again']);
  await assert.rejects(part.load(), said);
  assert.deepEqual(parts.asked, ['part', 'part again', 'part again'], 'the first address is answered from memory; the other is a new one each time');
  assert.equal(part.ready, undefined); assert.equal(fetchingOnDemand(), false);
  mend();
  assert.equal(await part.load(), 'the part', 'the connection is back');
  assert.equal(part.ready, 'the part');
  assert.equal(await part.load(), 'the part');
  assert.equal(parts.asked.length, 4, 'and it is not fetched again');

  // A blip: the second try of the same press has it.
  const blip = onDemand(() => globalThis.__part('blip', async () => 'here')); const over = parts.break('blip');
  const press = blip.load(); over();
  assert.equal(await press, 'here');
});

test('a browser that names no file asks again by itself: the same import, once more', async () => {
  let asked = 0;
  const part = onDemand(async () => { asked++; if (asked < 2) throw SAFARI(); return asked; });
  assert.equal(await part.load(), 2);
  asked = -9;
  const never = onDemand(async () => { asked++; throw SAFARI(); });
  await assert.rejects(never.load(), e => e.message === PART_NOT_LOADED);
  assert.equal(asked, -7, 'twice');
});

test('what is likely to be pressed next is fetched when the browser is idle, silently, and not once it is no longer wanted', async () => {
  const unsaid = []; const note = e => unsaid.push(e); process.on('unhandledRejection', note);
  const idle = []; let asked = 0;
  const part = () => onDemand(async () => { asked++; throw SAFARI(); });
  try {
    dom.window.requestIdleCallback = (fn, { timeout }) => { assert.equal(timeout, 5000); return idle.push(fn); };
    dom.window.cancelIdleCallback = id => { idle[id - 1] = () => undefined; };
    fetchWhenIdle(part()); fetchWhenIdle(part())();
    assert.equal(asked, 0);
    idle.forEach(fn => fn()); await turns();
    assert.equal(asked, 2, 'the one still wanted, tried twice');
    delete dom.window.requestIdleCallback;   // Safari
    const after = globalThis.setTimeout; const timers = [];
    globalThis.setTimeout = (fn, ms) => (ms === 1500 ? timers.push(fn) : after(fn, ms));
    try { fetchWhenIdle(part()); } finally { globalThis.setTimeout = after; }
    assert.equal(timers.length, 1);
    timers[0](); await turns();
    assert.equal(asked, 4);
    assert.deepEqual(unsaid, []);
  } finally { delete dom.window.requestIdleCallback; delete dom.window.cancelIdleCallback; process.off('unhandledRejection', note); }
});

// ── a page's file and a part's file ─────────────────────────────────────────
/** The window as reloadOnStaleChunks uses it. */
function tab() {
  const listeners = {}, store = new Map(); let reloads = 0;
  return { get reloads() { return reloads; }, fire: (type, e) => listeners[type](e),
    location: { reload: () => { reloads++; } },
    sessionStorage: { getItem: k => store.get(k) ?? null, setItem: (k, v) => store.set(k, v) },
    addEventListener: (type, fn) => { listeners[type] = fn; } };
}

test('a part that cannot be fetched does not reload the page around it', async () => {
  const w = tab(); stale.reloadOnStaleChunks(w);
  const file = later(); const part = onDemand(() => file.promise);
  const press = part.load(); press.catch(() => undefined);
  let kept = 0; const event = { payload: NOT_FETCHED('part.js'), preventDefault: () => { kept++; } };
  w.fire('vite:preloadError', event);
  assert.deepEqual([kept, w.reloads], [0, 0], 'the import fails, and the part says so');
  file.give(1); await press;
  w.fire('vite:preloadError', { ...event, payload: new Error('Importing a module script failed.') });
  assert.deepEqual([kept, w.reloads], [1, 1], 'a page\'s own file still does');
});

// ── a component in a file of its own ────────────────────────────────────────
const Field = ({ value }) => React.createElement('b', null, `the field: ${value}`);
test('a component in its own file: waiting, then itself; at once the next time', async () => {
  const file = later();
  const Part = partOnDemand(onDemand(() => file.promise), 'the words', ({ value }, missing) => missing ?? `waiting for ${value}`);
  await d.mount(React.createElement(Part, { value: 'five' }));
  assert.equal(seen(), 'waiting for five');
  file.give({ default: Field }); await d.tick();
  assert.equal(seen(), 'the field: five');
  let drawn = [];
  const Watched = () => { React.useLayoutEffect(() => { drawn.push(seen()); }); return React.createElement(Part, { value: 'six' }); };
  await d.mount(React.createElement(Watched));
  assert.deepEqual(drawn, ['the field: six'], 'its file is here: nothing else is drawn first');

  // It arrives between the drawing and the page's own asking.
  const early = { ready: undefined, load: async () => early.ready };
  const Early = partOnDemand(early, 'the words', () => 'waiting');
  const Beside = () => { React.useLayoutEffect(() => { early.ready = { default: Field }; }, []); return React.createElement(Early, { value: 'seven' }); };
  await d.mount(React.createElement(Beside));
  assert.equal(seen(), 'the field: seven');
});

test('one that cannot be had says its own words, and Try again asks the server and goes on where it stood', async () => {
  const Part = partOnDemand(partOf('field', { default: Field }), 'The field is not here.', ({ value }, missing) => missing ?? `waiting for ${value}`);
  const mend = parts.break('field');
  let typed; const Form = () => { const [text, setText] = React.useState(''); typed = setText; return React.createElement('div', null, `typed: ${text} `, React.createElement(Part, { value: text })); };
  await d.mount(React.createElement(Form));
  await mod.act(async () => typed('two words'));
  assert.equal(seen(), 'typed: two words The field is not here.Try again');
  assert.equal(document.querySelector('[role="alert"]').textContent, 'The field is not here.Try again');
  parts.asked.length = 0;
  await d.click(d.button('Try again'));
  assert.deepEqual([parts.asked, seen()], [['field again'], 'typed: two words The field is not here.Try again']);
  mend(); const come = parts.hold('field');
  await d.click(d.button('Try again'));
  assert.equal(seen(), 'typed: two words waiting for two words');
  come(); await d.tick();
  assert.equal(seen(), 'typed: two words the field: two words');
});

test('a window is there at the press: Loading…, then what it holds, or why not; and it closes', async () => {
  const mend = parts.break('window'); let closed = 0;
  const Window = windowOnDemand(partOf('window', { default: ({ onClose, name }) => React.createElement('button', { onClick: onClose }, `the window for ${name}`) }), 'Made-up window');
  const page = props => React.createElement('div', null, 'the form stays ', React.createElement(Window, { onClose: () => { closed++; }, name: 'Bo', ...props }));
  const shown = () => document.querySelector('[role="dialog"]').textContent;
  await d.mount(page());
  assert.equal(shown(), `Made-up window✕${PART_NOT_LOADED}Try again`);
  assert.ok(seen().startsWith('the form stays '));
  await d.click(d.button('Close'));
  assert.equal(closed, 1);
  mend(); const come = parts.hold('window');
  await d.mount(page());
  assert.equal(shown(), 'Made-up window✕Loading…');
  assert.equal(document.querySelector('[role="status"]').textContent, 'Loading…');
  assert.equal(document.activeElement === document.querySelector('[role="dialog"]'), true, 'the cursor is in it, not in the form behind');
  document.dispatchEvent(new dom.window.KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); await d.tick();
  assert.equal(closed, 2, 'Escape closes it, as it closes the window itself');
  come(); await d.tick();
  assert.equal(seen(), 'the form stays the window for Bo');
});

test('a window closed again before its file came does not open', async () => {
  const file = later();
  const Window = windowOnDemand(onDemand(() => file.promise), 'Made-up window');
  let close; const Page = () => { const [open, setOpen] = React.useState(true); close = () => setOpen(false); return open ? React.createElement(Window, { onClose: close }) : 'the page'; };
  await d.mount(React.createElement(Page));
  await mod.act(async () => close());
  file.give({ default: () => 'the window' }); await d.tick();
  assert.equal(seen(), 'the page');
});

// ── an export ──────────────────────────────────────────────────────────────
const rows = [{ name: 'Made-up Soap', day: '2026-12-01' }, { name: 'Made-up Oil', day: '2026-12-09' }];
const exportFrom = ({ React, ExcelExportButton }) => over => React.createElement(ExcelExportButton, { rows, columns: [{ header: 'Name', value: r => r.name }], filename: 'made-up', ...over });
const exportOf = exportFrom({ React, ExcelExportButton });

test('an export whose library cannot be fetched says so and writes nothing; what was chosen stays, and the next press may work', async () => {
  const mend = parts.break('xlsx');
  parts.asked.length = 0;
  await d.mount(exportOf());
  await d.click(d.button('Export Excel'));
  assert.equal(document.querySelector('[role="alert"]').textContent, `Export failed: ${PART_NOT_LOADED}`);
  assert.equal(d.button('Export Excel').disabled, false);
  await d.mount(exportOf({ dateOf: r => r.day }));
  await d.click(d.button('Export Excel'));
  const window = () => document.querySelector('[role="dialog"]');
  assert.equal(window().querySelector('[role="alert"]'), null, 'nothing is said before Export is pressed');
  const [from] = window().querySelectorAll('input[type="date"]');
  await d.setValue(from, '2026-12-05');
  await d.click(d.button('Export 1 row(s)', window()));
  assert.equal(window().querySelector('[role="alert"]').textContent, `Export failed: ${PART_NOT_LOADED}`);
  assert.equal(from.value, '2026-12-05');
  assert.deepEqual(parts.asked, ['xlsx', 'xlsx again', 'xlsx again', 'xlsx again'], 'three presses that needed it, and each reached the server');
  assert.deepEqual(saved, []);
  mend();
});

test('rows that are read for the export are asked for once the file can be written, not before (they go into the Audit Log)', async () => {
  const mend = parts.break('xlsx'), read = [];
  const all = exportOf({ rows: [], fetchAll: async range => { read.push(range); return rows; } });
  await d.mount(all);
  await d.click(d.button('Export Excel'));
  assert.equal(document.querySelector('[role="alert"]').textContent, `Export failed: ${PART_NOT_LOADED}`);
  const dated = exportOf({ rows: [], dateOf: r => r.day, fetchAll: async range => { read.push(range); return rows; } });
  await d.mount(dated);
  await d.click(d.button('Export Excel'));
  const window = () => document.querySelector('[role="dialog"]');
  await d.setValue(window().querySelector('input[type="date"]'), '2026-12-05');
  await d.click(d.button('Export', window()));
  assert.equal(window().querySelector('[role="alert"]').textContent, `Export failed: ${PART_NOT_LOADED}`);
  assert.deepEqual([read, saved], [[], []], 'no file, nothing read');
  mend(); const come = parts.hold('xlsx');
  await d.click(d.button('Export', window()));
  assert.deepEqual(read, [], 'nor while it is on its way');
  come(); await d.tick();
  assert.deepEqual(read, [{ from: '2026-12-05', to: '' }]);
  assert.deepEqual(saved.splice(0), [['made-up', ['Made-up Oil']]]);
  await d.mount(all);
  await d.click(d.button('Export Excel'));
  assert.deepEqual([read.length, saved.splice(0)], [2, [['made-up', ['Made-up Soap', 'Made-up Oil']]]]);
});

test('Export while the library is on its way: "Preparing…", one file, of what was chosen at the press', async () => {
  await d.unmount();
  const page = await pageOpened(), d2 = driver(page, dom), exportOf = exportFrom(page);
  const come = parts.hold('xlsx');
  await d2.mount(exportOf({ dateOf: r => r.day }));
  await d2.click(d2.button('Export Excel'));
  const window = () => document.querySelector('[role="dialog"]');
  const [from] = window().querySelectorAll('input[type="date"]');
  await d2.setValue(from, '2026-12-05');
  await d2.click(d2.button('Export 1 row(s)', window()));
  assert.equal(d2.button('Preparing…', window()).disabled, true);
  assert.deepEqual(saved, []);
  come(); await d2.tick();
  assert.deepEqual(saved, [['made-up', ['Made-up Oil']]]);
  assert.equal(window(), null, 'and the window closes, as always');
  await d2.mount(exportOf());   // no dates to choose: at the press
  await d2.click(d2.button('Export Excel'));
  assert.deepEqual(saved.at(-1), ['made-up', ['Made-up Soap', 'Made-up Oil']]);
  await d2.unmount();
});

// ── how the app is cut into files ───────────────────────────────────────────
/** What the app fetches on demand, by where it is in src. */
const fetched = readdirSync(`${REPO}src`, { recursive: true }).filter(f => /\.tsx?$/.test(f)).flatMap(f => {
  const text = readFileSync(join(REPO, 'src', f), 'utf8');
  return /onDemand\(/.test(text) ? [...text.matchAll(/import\('(\.[^']+)'\)/g)].map(([, to]) => join(REPO, 'src', dirname(f), to)) : [];
});
/** vite.config.ts as the build of this commit reads it. */
async function filesOf(commit) {
  const { code } = await transform(readFileSync(REPO + 'vite.config.ts', 'utf8'), { loader: 'ts', format: 'cjs' });
  const file = { exports: {} };
  new Function('module', 'exports', 'require', 'process', code)(file, file.exports, () => ({ __esModule: true, defineConfig: c => c, default: () => null }), { env: { VERCEL_GIT_COMMIT_SHA: commit } });
  return file.exports.default.build.rollupOptions.output;
}

test('a part is code only: its styles come with the page (a stylesheet missing once is not asked for again, and the window would open without it)', async () => {
  assert.deepEqual(fetched.map(f => f.split('/').at(-1)).toSorted(), ['DeletedCustomersModal', 'PhoneInput', 'QuickCustomerModal', 'SurveyDetailModal', 'copyFiles', 'readSpreadsheet.mjs', 'surveyPdf']);
  const { metafile } = await build({ entryPoints: fetched, bundle: true, write: false, metafile: true, outdir: 'nowhere', packages: 'external', loader: { '.css': 'empty' }, logLevel: 'silent' });
  assert.deepEqual(Object.keys(metafile.inputs).filter(f => f.endsWith('.css')), []);
  assert.match(readFileSync(`${REPO}src/components/customers/QuickCustomerOnDemand.tsx`, 'utf8'), /^import '\.\/quick-customer\.css';/m);
});

test('whatever the app asks for later is a page or a part on demand: no other file that is gone loads the page afresh, with what is typed on it', () => {
  const others = readdirSync(`${REPO}src`, { recursive: true }).filter(f => /\.(tsx?|mjs)$/.test(f))
    .flatMap(f => readFileSync(join(REPO, 'src', f), 'utf8').split('\n').filter(line => /\bimport\((?![)/])/.test(line) && !/(lazyPage|onDemand)\(\(\) => import\(/.test(line)).map(line => `${f}: ${line.trim().split(';')[0]}`));
  assert.deepEqual(others, ["lib/spreadsheets.ts: const { utils, writeFile } = await import('xlsx')"], 'which is the inside of one');
});

test('what changes with every release is in a file of its own, and nothing imports from it', async () => {
  const { manualChunks } = await filesOf();
  const app = '/app/src', lib = '/app/node_modules';
  // Who imports whom; pages are imported by App.tsx when they are opened.
  const imports = {
    '/app/index.html': [`${app}/main.tsx`], '\0vite/modulepreload-polyfill.js': [],
    [`${app}/main.tsx`]: [`${app}/App.tsx`, `${lib}/react-dom/client.js`, `${app}/styles/globals.css`],
    [`${app}/App.tsx`]: [`${app}/lib/auth.ts`, '\0vite/preload-helper.js', `${lib}/lucide-react/dist/esm/icons/box.js`, `${lib}/react/index.js`],
    [`${app}/lib/auth.ts`]: [`${app}/lib/supabase.ts`, `${lib}/react/index.js`], [`${app}/lib/supabase.ts`]: [`${lib}/@supabase/supabase-js/index.js`, `${app}/lib/auth.ts`],
    [`${lib}/@supabase/supabase-js/index.js`]: [], [`${lib}/react-dom/client.js`]: [`${lib}/react/index.js`, '\0commonjsHelpers.js'], '\0commonjsHelpers.js': [],
    [`${lib}/react/index.js`]: [], [`${lib}/lucide-react/dist/esm/icons/box.js`]: [`${lib}/react/index.js`], '\0vite/preload-helper.js': [], [`${app}/styles/globals.css`]: [],
    [`${app}/pages/InvoicesPage.tsx`]: [`${app}/lib/supabase.ts`, `${app}/lib/invoices.ts`, `${lib}/lucide-react/dist/esm/icons/pen.js`], [`${app}/lib/invoices.ts`]: [],
    [`${lib}/lucide-react/dist/esm/icons/pen.js`]: [], [`${lib}/xlsx/xlsx.mjs`]: [],
  };
  const graph = { getModuleIds: () => Object.keys(imports), getModuleInfo: id => (id in imports ? { importedIds: imports[id] } : null) };
  const into = {};
  for (const id of Object.keys(imports)) (into[manualChunks(id, graph) ?? 'as Vite does'] ??= []).push(id.replace(`${lib}/`, '').replace(`${app}/`, ''));
  assert.deepEqual(into, {
    'as Vite does': ['/app/index.html', '\0vite/modulepreload-polyfill.js', 'main.tsx', 'App.tsx', 'styles/globals.css', 'pages/InvoicesPage.tsx', 'lib/invoices.ts', 'xlsx/xlsx.mjs'],
    shell: ['lib/auth.ts', 'lib/supabase.ts'],
    vendor: ['@supabase/supabase-js/index.js', 'react-dom/client.js', '\0commonjsHelpers.js', 'react/index.js', '\0vite/preload-helper.js'],
    icons: ['lucide-react/dist/esm/icons/box.js', 'lucide-react/dist/esm/icons/pen.js'],
  });
});

test('a release gives every page a new name, also one that did not change, and nothing else that did not', async () => {
  // The app's own code, without its libraries and styles, put into files twice: for one commit, then for the next.
  const own = { name: 'the app',
    resolveId(to, from) {
      if (!/^[./]/.test(to)) return { id: to, external: true };
      const at = resolve(dirname(from ?? REPO), to);
      return ['.tsx', '.ts', '.mjs', '/index.ts', ''].map(end => at + end).find(existsSync) ?? at;
    },
    async load(id) {
      const [, kind] = /\.(tsx?|mjs)$/.exec(id) ?? [];
      if (!kind) return 'export default null';
      return (await transform(readFileSync(id, 'utf8'), { loader: kind.replace('mjs', 'js'), jsx: 'automatic' })).code;
    } };
  const app = await rollup({ input: `${REPO}src/main.tsx`, plugins: [own], onLog: () => undefined });
  const release = async commit => (await app.generate({ format: 'es', entryFileNames: 'assets/[name]-[hash].js', ...await filesOf(commit) })).output;
  const [before, now] = [await release('1111111aaaaaaaa'), await release('2222222bbbbbbbb')];
  const routes = readFileSync(`${REPO}src/App.tsx`, 'utf8');
  const pages = [...routes.matchAll(/= lazyPage\(\(\) => import\('\.\/(pages\/\w+)'\)\);/g)].map(([, page]) => `${REPO}src/${page}.tsx`);
  assert.equal(pages.length, routes.split('= lazyPage(').length - 1, 'every page: the staff\'s, the affiliates\' and the public ones');
  const holding = module => now.find(file => file.moduleIds.some(id => id === module || dirname(id) === dirname(module) && basename(id).split('.')[0] === basename(module)));
  for (const page of pages) assert.match(holding(page).fileName, /-2222222\.js$/, page);
  // A part takes nothing from a page's file, nor does a file it takes something from.
  for (const part of fetched) {
    const needs = new Set([holding(part).fileName]);
    for (const name of needs) now.find(file => file.fileName === name)?.imports.forEach(other => needs.add(other));
    assert.deepEqual([...needs].filter(name => name.includes('2222222')), [], part);
  }
  const old = before.map(file => file.fileName), start = now.find(file => file.isEntry);
  assert.deepEqual(now.filter(file => !old.includes(file.fileName)).map(file => file.name).toSorted(), [...pages.map(page => basename(page, '.tsx')), start.name].toSorted());
  assert.ok(now.length > 60 && now.length === old.length, 'the others keep theirs');
  assert.deepEqual(now.filter(file => file.imports.includes(start.fileName)), [], 'nothing imports from the file that names the pages');

  // Built where the commit is not known: the time of the build.
  const { chunkFileNames } = await filesOf(), since = Date.now() - 60_000;
  const [, time] = /^assets\/\[name\]-\[hash\]-(\w+)\.js$/.exec(chunkFileNames({ moduleIds: [pages[0]] }));
  assert.ok(parseInt(time, 36) > since && parseInt(time, 36) <= Date.now());
});
