// A made-up server at the end of a long road (26 Dec 2026): every request waits
// until its answer is let through, so a test can press a button in the second in
// which a page is still reading. `tables[name]` holds rows (what is inserted is
// added to them), `rpc[name](args)` answers a call; an Error it throws is the
// server's refusal. A call that is not there is refused as PostgREST does it.
import assert from 'node:assert/strict';

export function slowRoad({ tables = {}, rpc = {} }, tick) {
  const waiting = [], sent = [];
  const thing = (name, what, run) => {
    const only = []; let one = false;
    const answer = () => {
      let rows;
      try { rows = run(what, r => only.every(o => o(r))); } catch (e) { return { data: null, error: e instanceof Refused ? e.answer : { code: 'P0001', message: e.message } }; }
      return { error: null, count: rows?.length ?? null, data: structuredClone((one && Array.isArray(rows) ? rows[0] : rows) ?? null) };
    };
    const q = new Proxy({}, { get: (_, k) => (k === 'then'
      ? (ok, no) => new Promise(go => { sent.push({ name, ...what }); waiting.push({ name, go, answer }); }).then(ok, no)
      : (c, v) => {
        if (k === 'insert' || k === 'update') Object.assign(what, { op: k, values: c });
        if (k === 'eq' || k === 'is') only.push(r => (r[c] ?? null) === v);
        if (k === 'in') only.push(r => v.includes(r[c]));
        if (/single$/i.test(k)) one = true;
        return q;
      }) });
    return q;
  };
  const table = name => ({ op, values }, wanted) => {
    const rows = tables[name] ??= [];
    if (op === 'insert') { const added = [values].flat().map((v, i) => ({ id: `${name}-${rows.length + i + 1}`, is_active: true, deleted_at: null, ...v })); rows.push(...added); return added; }
    const hit = rows.filter(wanted);
    if (op === 'update') for (const r of hit) Object.assign(r, values);
    return hit;
  };
  const absent = name => () => { throw new Refused({ code: 'PGRST202', message: `Could not find the function public.${name} in the schema cache` }); };
  const channel = () => { const c = { on: () => c, subscribe: () => c, unsubscribe() {} }; return c; };
  globalThis.__supabase = {
    from: name => thing(name, { op: 'select' }, table(name)),
    rpc: (name, args) => thing(name, { args }, rpc[name] ? () => rpc[name](args) : absent(name)),
    channel, removeChannel: async () => {},
  };
  const take = name => { const n = waiting.findIndex(w => w.name === name); assert.ok(n >= 0, `${name} was not asked for`); return waiting.splice(n, 1)[0]; };
  const road = {
    sent, waiting, tables,
    calls: name => sent.filter(s => s.name === name && s.op !== 'select'),
    async next(name = waiting[0]?.name) { const w = take(name); w.go(w.answer()); await tick(); },
    /** Every answer comes in, but for the requests that are held. */
    async all(...held) {
      const due = () => waiting.filter(w => !held.includes(w.name));
      for (let n = 0; due().length; n++) { assert.ok(n < 60, 'the page stops asking'); for (const w of due()) { waiting.splice(waiting.indexOf(w), 1); w.go(w.answer()); } await tick(); }
    },
    /** The answer to this request never comes back, though the server did what it was asked. */
    async lose(name) { while (waiting.length && !waiting.some(w => w.name === name)) await road.next(); const w = take(name); w.answer(); w.go({ data: null, error: { code: '', message: 'TypeError: Failed to fetch' } }); await tick(); },
    /** `press` twice at once, then again after every answer that comes in (until the request was sent nine times). */
    async impatient(press, name) { await press(); await tick(); await press(); await tick(); while (waiting.length) { await road.next(); if (road.calls(name).length < 9) { await press(); await tick(); } } },
  };
  return road;
}
class Refused extends Error { constructor(answer) { super(answer.message); this.answer = answer; } }
