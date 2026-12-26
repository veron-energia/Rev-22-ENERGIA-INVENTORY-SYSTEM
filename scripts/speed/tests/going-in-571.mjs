// 571 goes in, and its undo, while people work: payments that settle a sale with goods, sign-ups on the public form, pages read
// without a pause. Nobody's save and nobody's page is refused for it, and neither of the two leaves anything half done: it goes in,
// or it says that people are at work and has changed nothing. (One session alone cannot show this: faster-reads-571.sql.)
//
// Disposable local database only, WITHOUT 571, with an owner and an unpaid sale with goods in it. Every save here is rolled back; 571
// is out again at the end.
//   PGHOST=127.0.0.1 PGPORT=… PGUSER=postgres PGPASSWORD=… PGDATABASE=… node scripts/speed/tests/going-in-571.mjs [moments|crowd|all] [rounds]
// moments: how long 571 takes with nobody at work is measured first; then, in every round, a payment and a sign-up are sent a little
// later, from the moment 571 begins to a quarter of a second after it should be in; and three windows read while the undo goes in.
// crowd: windows that save, and others that read, without any pause for longer than either of the two tries.
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';
const { PGHOST, PGDATABASE } = process.env;
if (!/^(127\.0\.0\.1|localhost)$/.test(PGHOST ?? '') || !PGDATABASE || PGDATABASE === 'postgres') throw new Error('a disposable local database only');
const kind = process.argv[2] ?? 'all', rounds = Number(process.argv[3] ?? 12);
const file = p => fileURLToPath(new URL(p, import.meta.url));
const up = file('../../../supabase/571_faster_reads.sql'), down = file('../undo-571.sql');
const sleep = ms => new Promise(r => setTimeout(r, ms));
function psql(text) {
  return new Promise(done => {
    const t = Date.now(), p = spawn('psql', ['-X', '-q', '-At', '-v', 'ON_ERROR_STOP=1', '-v', 'VERBOSITY=verbose']); let out = '', err = '';
    p.stdout.on('data', s => out += s); p.stderr.on('data', s => err += s);
    p.on('close', code => done({ code, out: out.trim(), err, ms: Date.now() - t })); p.stdin.end(text);
  });
}
let failed = 0, checks = 0;
const check = (ok, msg) => { checks++; if (!ok) failed++; console.log(`${ok ? 'PASS' : 'FAIL'}  ${msg}`); };
const why = r => (r.err.match(/ERROR: .*/)?.[0] ?? r.err).slice(0, 160);

const state = async () => (await psql(`select md5(string_agg(md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, ''), '' order by p.oid::regprocedure::text collate "C")) || '/' || count(*) || ' ' ||
  (select md5(string_agg(indexdef, '' order by indexname)) || '/' || count(*) from pg_indexes where schemaname = 'public') || ' ' || (select coalesce(reloptions::text, 'none') from pg_class where oid = 'public.customers'::regclass)
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind in ('f', 'p');`)).out;
const go = f => psql(`begin;\n\\i ${f}\nselect 'held ' || round(1000 * extract(epoch from clock_timestamp() - current_setting('m571.held_since')::timestamptz)) as held;\ncommit;`);
const said = /people are (reading or )?saving just now\. Nothing was changed\. Run it again/;
const outcome = r => r.code === 0 ? 'in' : said.test(r.err) ? 'said so' : 'refused';
const held = r => Number(r.out.match(/held (\d+)/)?.[1] ?? 0);

const start = await state();
if (start === '' || (await psql(`select to_regprocedure('public.invoice_open(uuid,text[])') is null;`)).out !== 't') throw new Error('this database has 571 already, or cannot be reached');
const owner = (await psql(`select id from public.profiles where role = 'owner' and is_active and deleted_at is null order by created_at, id limit 1;`)).out;
const method = (await psql(`select id from public.payment_methods where deleted_at is null and is_active and not coalesce(is_wallet_credit, false) order by id limit 1;`)).out;
const sales = (await psql(`select i.id || ' ' || (i.total_amount - i.paid_amount) from public.invoices i where i.status = 'unpaid' and not i.is_topup and not i.is_exchange and i.deleted_at is null
  and exists (select 1 from public.invoice_items it where it.invoice_id = i.id and it.line_kind = 'product') order by i.id limit 4;`)).out.split('\n').filter(Boolean).map(l => l.split(' '));
const event = (await psql(`select id from public.events order by created_at desc, id limit 1;`)).out;
if (!owner || !method || !sales.length) throw new Error('needs an owner, a payment method and an unpaid sale with goods');

// as the app and the public form send them: PostgREST's two limits, the login's own statement limit
const as = (role, s) => `select set_config('request.jwt.claims', '${JSON.stringify(role === 'anon' ? { role } : { sub: owner, role })}', true) \\g /dev/null\nset local role ${role}; set local statement_timeout = '${s}s'; set local lock_timeout = '8s';\n`;
const pay = n => { const [id, due] = sales[n % sales.length]; return `begin;\n${as('authenticated', 8)}select public.record_invoice_settlement('${id}', '{"receipts":[{"key":"a","payment_method_id":"${method}","amount":${due}}],"arrangements":[]}', gen_random_uuid()) \\g /dev/null\nselect 'saved';\nrollback;\n`; };
const signUp = n => `begin;\ninsert into public.survey_links(token, store_id) select 'going-in-${n}', id from public.stores where deleted_at is null order by id limit 1;\n${as('anon', 3)}select public.submit_health_survey('going-in-${n}', jsonb_build_object('first_name', 'Zorvina', 'last_name', 'Quell', 'full_name', 'Zorvina Quell', 'phone', '+659123${String(1000 + n % 9000)}',
  'email', 'zorvina.quell${n}@example.com', 'signature_data', 'data:image/png;base64,AAAA', 'source_option_id', (select id from public.customer_source_options where is_active and not requires_details order by id limit 1), 'sex', 'female', 'date_of_birth', '1979-03-04',
  'occupation', 'Tester', 'has_medical_condition', false, 'drinks_alcohol', false, 'smokes', true, 'on_treatment', false), '[]'::jsonb, null) \\g /dev/null\nselect 'saved';\nrollback;\n`;
// Pages, one after the other in one window; the combined ones only while they are there. A part of theirs that met a lock would name it.
const month = `(now() at time zone 'Asia/Singapore')::date`;
const page = c => `select 'read ' || coalesce((select string_agg(m[1], ' ') from regexp_matches(x, '"(40P01|55P03|57014|25P02)"', 'g') m), 'whole') from (select coalesce(string_agg(t::text, ' '), '') as x from ${c} t) y;\n`;
const combined = [`public.dashboard_cards(null, ${month} - 30, ${month})`, `public.invoice_open('${sales[0][0]}')`, 'public.special_page()', `public.event_view('${event}')`];
const plain = ['public.dashboard_alerts_summary()', 'public.invoice_list_page()', "public.search_customers('a')", 'public.customer_survey_overview()', 'public.dashboard_summary()', `public.dashboard_sales('month')`];
const read = `select to_regprocedure('public.invoice_open(uuid,text[])') is not null as has \\gset\n\\if :has\n${combined.map(page).join('')}\\endif\n${plain.map(page).join('')}`;
// a window that goes on until it is told to stop
function window(text, goOn) {
  const r = { n: 0, bad: [], gone: 0, slowest: 0 };
  r.done = (async () => { for (let i = 0; goOn(); i++) { const x = await psql(typeof text === 'function' ? text(i) : text), times = x.out.split('\n').filter(l => /^(saved|read)/.test(l)); r.n += times.length; r.slowest = Math.max(r.slowest, x.ms);
    // "no such function" (42883): the undo took a combined read away in the moment before it was called; the app then reads one by one
    if (/ERROR: +42883:/.test(x.err)) r.gone++; else if (x.code !== 0) r.bad.push(why(x)); r.bad.push(...times.filter(l => /^read (?!whole)/.test(l))); } })();
  return r;
}
const refused = w => { const bad = w.flatMap(v => v.bad), gone = w.reduce((s, v) => s + v.gone, 0); return (bad.length ? `REFUSED ${bad.length}: ${bad.slice(0, 3).join('; ')}` : 'none refused') + (gone ? ` (${gone} asked for a combined read the undo had just taken away)` : ''); };
const readers = `select set_config('request.jwt.claims', '{"sub":"${owner}","role":"authenticated"}', false) \\g /dev/null\nset role authenticated; set statement_timeout = '8s'; set lock_timeout = '8s';\n${read}${read}`;
let isIn = null; const times = { up: [], down: [] };

async function goIn(name, others) {
  const r = await go(up); await others(); const now = await state(), o = outcome(r);
  if (o === 'in') { isIn ??= now; times.up.push(held(r)); }
  check(o === 'in' ? now === isIn : o === 'said so' && now === start, `${name}: 571 ${o === 'in' ? `went in after ${(r.ms / 1000).toFixed(1)} s, saves waited ${held(r)} ms at most` : o === 'said so' ? 'said that people are saving, nothing changed' : 'REFUSED: ' + why(r)}`);
  return o === 'in';
}
async function goOut(name, others) {
  const r = await go(down); await others(); const now = await state(), o = outcome(r);
  if (o === 'in') times.down.push(held(r));
  check(o === 'in' ? now === start : o === 'said so' && now === isIn, `${name}: the undo ${o === 'in' ? `went in after ${(r.ms / 1000).toFixed(1)} s, pages waited ${held(r)} ms at most` : o === 'said so' ? 'said that people are reading, nothing changed' : 'REFUSED: ' + why(r)}`);
  return o === 'in';
}
const out = async () => { for (let i = 0; i < 5; i++) if (await goOut('nobody at work', async () => {})) return; throw new Error('571 is still in'); };

let alone = 0;
if (kind !== 'crowd') { const t = Date.now(); if (!await goIn('nobody at work', async () => { alone = Date.now() - t; })) throw new Error('571 does not go in'); await out(); }
if (kind !== 'crowd') for (let i = 0; i < rounds; i++) {
  const wait = Math.round((alone + 250) * i / Math.max(rounds - 1, 1)), one = [sleep(wait).then(() => psql(pay(i))), sleep(wait + 80).then(() => psql(signUp(i)))]; let x;
  const isUp = await goIn(`round ${i + 1}`, async () => { x = await Promise.all(one); });
  check(x.every(r => r.code === 0 && r.out.includes('saved')), `round ${i + 1}: a payment ${wait} ms after it began took ${x[0].ms} ms, a sign-up ${x[1].ms} ms${x.filter(r => r.code).map(r => '; REFUSED: ' + why(r)).join('')}`);
  if (!isUp) continue;
  let on = true; const w = [1, 2, 3].map(() => window(readers, () => on)); await sleep(700 + 130 * (i % 5));
  const isOut = await goOut(`round ${i + 1}`, async () => { on = false; await Promise.all(w.map(v => v.done)); });
  check(w.every(v => v.n && !v.bad.length), `round ${i + 1}: three windows read ${w.reduce((s, v) => s + v.n, 0)} pages meanwhile, ${refused(w)}`);
  if (!isOut) await out();
}
if (kind !== 'moments') for (let k = 1; k <= rounds; k++) {
  let on = true; const [who, make] = k % 2 ? ['three windows that pay without a pause', n => window(i => pay(3 * i + n), () => on)] : ['three that sign up without a pause', n => window(i => signUp(1000 * k + 100 * n + i), () => on)], name = `crowd ${k}, ${who}`;
  const w = [1, 2, 3].map(make); await sleep(500); const isUp = await goIn(name, async () => { on = false; await Promise.all(w.map(v => v.done)); });
  check(w.every(v => v.n && !v.bad.length), `${name}: ${w.reduce((s, v) => s + v.n, 0)} saves meanwhile, ${refused(w)}, the slowest ${Math.max(...w.map(v => v.slowest))} ms`);
  if (!isUp) continue;
  on = true; const v = [window(readers, () => on), window(readers, () => on), window(i => pay(i), () => on)]; await sleep(500); const isOut = await goOut(`crowd ${k}, two windows that read and one that pays without a pause`, async () => { on = false; await Promise.all(v.map(q => q.done)); });
  check(v.every(q => q.n && !q.bad.length), `crowd ${k}: they read or saved ${v.reduce((s, q) => s + q.n, 0)} times meanwhile, ${refused(v)}`);
  if (!isOut) await out();
}
check(await state() === start, 'at the end everything is as it was at the start');
const top = a => a.length ? `${a.length} times, ${Math.min(...a)} to ${Math.max(...a)} ms` : 'never';
console.log(`from the lock to the end: 571 ${top(times.up)}; the undo ${top(times.down)}`);
console.log(failed ? `FAILED: ${failed} of ${checks}` : `ALL PASSED: ${checks} checks`);
process.exit(failed ? 1 : 0);
