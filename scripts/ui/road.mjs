// A made-up database at the end of a long road (571), for tests about how many
// requests a page sends, which of them wait for each other, and what it shows
// when their answers come late, in another order, or not at all.
//
// Every request waits until the test lets its answer through: `settle()` answers
// all that are out, round after round, until the page asks nothing more;
// `answer(name)` lets one through, `lose(name)` loses one on the way.
// `rounds` then holds the names that went out together.
import assert from 'node:assert/strict';

const NOT_THERE = name => ({ status: 404, error: { code: 'PGRST202', message: `Could not find the function public.${name} in the schema cache` } });

/** What the functions of 571 take. Asked with any other word, PostgREST answers
 *  as for a function that is not there, and a page would quietly make its own
 *  reads for ever. */
const TAKES = {
  app_lists: ['p_parts'], exchanges_page: [], report_core: [], special_page: ['p_parts'],
  customer_picker: ['p_query', 'p_limit'],
  dashboard_cards: ['p_parts', 'p_foc_from', 'p_foc_to'],
  dashboard_sales_view: ['p_period', 'p_from', 'p_to', 'p_store_id'],
  event_view: ['p_event_id', 'p_parts'],
  invoice_open: ['p_invoice_id', 'p_parts'],
  invoice_list_view: ['p_search', 'p_status', 'p_date_mode', 'p_date_from', 'p_date_to', 'p_store_id', 'p_sort_field', 'p_sort_dir', 'p_limit', 'p_offset'],
};

/**
 * `tables[name]` holds rows; `rpc[name](args)` answers a function (throw an
 * `{ code, message }` to refuse); `views[name](args)` gives the parts of a
 * combined function as `{ part: () => data }`. A function in neither is answered
 * as PostgREST answers for one that is not there. `fail[name]` refuses every
 * request to that table or function.
 */
export function road({ tables = {}, rpc = {}, views = {}, fail = {} } = {}) {
  const waiting = [], rounds = [], sent = [];
  let round = null;
  const go = (name, args, find) => new Promise(resolve => {
    if (!round) { round = []; rounds.push(round); }
    round.push(name); sent.push({ name, args });
    waiting.push({ name, args, resolve, find });
  });
  const failure = f => (f?.status !== undefined || f?.error ? f : { status: 400, error: typeof f === 'string' ? { code: 'P0001', message: f } : f });
  const answerOf = ({ name, find }) => {
    if (fail[name]) return { data: null, status: 400, ...failure(typeof fail[name] === 'function' ? fail[name]() : fail[name]) };
    try { return { error: null, status: 200, ...structuredClone(find()) }; }
    catch (e) { return { data: null, ...(e.status ? e : failure({ code: e.code ?? 'P0001', message: e.message })) }; }
  };

  /** The filters, the order and the window of a query, put on `q`; `rows()` applies them, a thousand rows at most as PostgREST does. */
  const refinable = q => {
    const tests = [], sorts = [];
    let window = null;
    const only = test => { tests.push(test); return q; };
    const of = (r, c) => r[c] ?? null;
    Object.assign(q, {
      eq: (c, v) => only(r => of(r, c) === v), neq: (c, v) => only(r => of(r, c) !== v), is: (c, v) => only(r => of(r, c) === v),
      in: (c, v) => only(r => v.includes(r[c])), not: (c, op, v) => only(r => op !== 'is' || of(r, c) !== v),
      gte: (c, v) => only(r => of(r, c) !== null && r[c] >= v), lte: (c, v) => only(r => of(r, c) !== null && r[c] <= v),
      gt: (c, v) => only(r => of(r, c) !== null && r[c] > v), lt: (c, v) => only(r => of(r, c) !== null && r[c] < v),
      or: () => q, ilike: () => q,
      order(c, o = {}) { sorts.push([c, o.ascending !== false]); return q; },
      range(a, b) { window = [a, b]; return q; }, limit(n) { window = [0, n - 1]; return q; },
    });
    return all => {
      let rows = all.filter(r => tests.every(t => t(r)));
      for (const [k, up] of [...sorts].reverse()) rows = [...rows].sort((a, b) => (a[k] < b[k] ? -1 : a[k] > b[k] ? 1 : 0) * (up ? 1 : -1));
      const [first, last] = window ?? [0, Infinity];
      return { rows: rows.slice(first, Math.min(last + 1, first + 1000)), count: rows.length };
    };
  };

  function from(table) {
    let one = false, exact = false, columns = '*', write = null;
    const find = () => {
      if (write) return { data: null };
      const { rows, count } = refined(typeof tables[table] === 'function' ? tables[table]() : tables[table] ?? []);
      if (one && exact && rows.length !== 1) throw { status: 406, error: { code: 'PGRST116', message: 'JSON object requested, multiple (or no) rows returned' } };
      const wanted = columns === '*' || columns.includes('(') || columns.includes('*') ? null : columns.split(',').map(c => c.trim());
      const shape = r => (wanted ? Object.fromEntries(wanted.map(c => [c, r[c] ?? null])) : r);
      return { data: one ? (rows[0] ? shape(rows[0]) : null) : rows.map(shape), count };
    };
    const q = {
      select(c = '*') { if (!write) columns = c; return q; },
      insert(v) { write = ['insert', v]; return q; }, update(v) { write = ['update', v]; return q; },
      upsert(v) { write = ['upsert', v]; return q; }, delete() { write = ['delete']; return q; },
      single() { one = true; exact = true; return q; }, maybeSingle() { one = true; return q; },
      then(ok, no) { return go(write ? `${write[0]} ${table}` : table, write?.[1], find).then(ok, no); },
    };
    const refined = refinable(q);
    return q;
  }

  /** A function: sent when its answer is waited for, as supabase-js does; the rows it gives can be asked for in order and in pages. */
  function call(name, args = {}) {
    const answer = () => {
      if (Object.keys(args ?? {}).some(word => TAKES[name] && !TAKES[name].includes(word))) throw NOT_THERE(name);
      if (rpc[name]) return rpc[name](args) ?? null;
      if (!views[name]) throw NOT_THERE(name);
      const parts = views[name](args);
      const part = p => {
        if (!parts[p]) return { data: null, error: { code: '22023', message: `Unknown part: ${p}` } };
        try { return { data: parts[p]() ?? null, error: null }; }
        catch (e) { return { data: null, error: { code: e.code ?? 'P0001', message: e.message } }; }
      };
      return Object.fromEntries((args.p_parts ?? Object.keys(parts)).map(p => [p, part(p)]));
    };
    const find = () => { const data = answer(); return { data: Array.isArray(data) ? refined(data).rows : data }; };
    const q = { select: () => q, then: (ok, no) => go(name, args, find).then(ok, no) };
    const refined = refinable(q);
    return q;
  }

  const pass = n => { const [w] = waiting.splice(n, 1); w.resolve(answerOf(w)); return w; };
  const find = (name, last) => {
    const at = waiting.map(w => w.name)[last ? 'lastIndexOf' : 'indexOf'](name);
    assert.ok(at >= 0, `${name} is on its way (out now: ${waiting.map(w => w.name).join(', ') || 'nothing'})`);
    return at;
  };
  return {
    tables, rpc, views, fail, sent, rounds,
    /** The names now on their way. */
    out: () => waiting.map(w => w.name),
    /** What the client of supabase-js offers the pages. */
    client: {
      from, rpc: call,
      channel: () => { const c = { on: () => c, subscribe: () => c, unsubscribe() {} }; return c; },
      removeChannel: async () => {},
      functions: { invoke: (name, o) => go(`fn ${name}`, o?.body, () => ({ data: {} })) },
    },
    /** Forget what was sent so far. */
    forget() { sent.length = 0; rounds.length = 0; round = null; },
    /** Let one answer through: the oldest request to `name`, or the newest. */
    answer(name, { last = false } = {}) { return pass(find(name, last)); },
    /** Lose one on the way: what supabase-js answers when the connection goes. */
    lose(name, { last = false } = {}) {
      const [w] = waiting.splice(find(name, last), 1);
      w.resolve({ data: null, status: 0, error: { code: '', message: 'TypeError: Failed to fetch' } });
    },
    /** Answer everything, a round at a time, until nothing more is asked. */
    async settle(tick, { backwards = false } = {}) {
      for (let n = 0; n < 40; n++) {
        await tick();
        if (!waiting.length) return;
        round = null;
        for (const w of backwards ? waiting.splice(0).reverse() : waiting.splice(0)) w.resolve(answerOf(w));
      }
      assert.fail(`the page does not stop asking: ${waiting.map(w => w.name).join(', ')}`);
    },
    /** What is asked from here on is a new round. */
    newRound() { round = null; },
  };
}
