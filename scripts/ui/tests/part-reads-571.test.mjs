// lib/partReads (571): several reads in one request, and the separate reads
// where the database does not have the function.
//
//   node --test scripts/ui/tests/part-reads-571.test.mjs
import { test, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { bundle } from '../page-harness.mjs';

const { readParts, allParts, anyUnread, once, settle, forgetAbsent } = await bundle(`export * from './src/lib/partReads';`);

/** A database that answers rpc calls with `answer(name, args, n)`; every call is noted. */
const database = answer => {
  const calls = [];
  globalThis.__supabase = { calls, rpc: async (name, args) => { calls.push({ name, args }); return answer(name, args, calls.length); } };
  return calls;
};
/** Parts with own reads that note themselves. */
const own = (asked, over = {}) => ({
  one: async () => { asked.push('one'); return { data: [1], error: null }; },
  two: async () => { asked.push('two'); return { data: 'two', error: null }; }, ...over,
});
const missing = { data: null, error: { code: 'PGRST202', message: 'Could not find the function' }, status: 404 };
beforeEach(() => forgetAbsent());

test('one request for all parts; each part as the function gives it, and no read of its own', async () => {
  const calls = database(() => ({ data: { one: { data: [7], error: null }, two: { data: null, error: { code: 'P0001', message: 'Not yours' } } }, error: null }));
  const asked = [];
  const got = await allParts(readParts('some_view', { p_id: 'x' }, own(asked)));
  assert.deepEqual(got, { one: { data: [7], error: null }, two: { data: null, error: { code: 'P0001', message: 'Not yours' } } });
  assert.deepEqual(calls, [{ name: 'some_view', args: { p_id: 'x', p_parts: ['one', 'two'] } }]);
  assert.deepEqual(asked, []);
  assert.equal(anyUnread(got), true, 'one part could not be read');
});

test('a function without the list of parts is called with its own arguments only', async () => {
  const calls = database(() => ({ data: { one: { data: 1, error: null }, two: { data: 2, error: null } }, error: null }));
  await allParts(readParts('all_of_it', { p_limit: 5 }, own([]), { named: false }));
  assert.deepEqual(calls[0].args, { p_limit: 5 });
});

for (const [why, answer] of [['PGRST202', missing], ['42883', { data: null, error: { code: '42883', message: 'function does not exist' } }]]) {
  test(`the database does not have it (${why}): the parts' own reads, and the function is not asked for again`, async () => {
    const calls = database(() => answer);
    const asked = [];
    assert.deepEqual(await allParts(readParts('some_view', {}, own(asked))), { one: { data: [1], error: null }, two: { data: 'two', error: null } });
    assert.deepEqual(asked, ['one', 'two']);
    await allParts(readParts('some_view', {}, own(asked)));
    assert.equal(calls.length, 1, 'remembered');
    assert.deepEqual(asked, ['one', 'two', 'one', 'two']);
    await allParts(readParts('another_view', {}, own([])));
    assert.equal(calls.length, 2, 'for that function only');
  });
}

test('a timeout, a refusal and a server error are not "not there": every part says it, nothing else is asked, and next time it is asked again', async () => {
  for (const error of [{ code: '57014', message: 'canceling statement due to statement timeout' }, { code: '42501', message: 'permission denied' }, { code: '', message: 'bad gateway' }]) {
    const calls = database(() => ({ data: null, error, status: 500 }));
    const asked = [];
    const got = await allParts(readParts('some_view', {}, own(asked)));
    assert.equal(got.one.error, error); assert.equal(got.two.error, error); assert.equal(got.one.data, null);
    assert.equal(anyUnread(got), true);
    assert.deepEqual(asked, []);
    await allParts(readParts('some_view', {}, own(asked)));
    assert.equal(calls.length, 2);
  }
});

test('what this database does not have is not "could not be read"; anything else that fails is', async () => {
  database(() => missing);
  const says = error => async () => ({ data: null, error });
  const unread = async over => anyUnread(await allParts(readParts('some_view', {}, own([], over))));
  assert.equal(await unread({}), false);
  for (const code of ['PGRST202', '42883', 'PGRST205', '42P01']) assert.equal(await unread({ one: says({ code, message: 'not there' }) }), false, code);
  for (const error of [{ code: '42501', message: 'permission denied' }, { code: '57014', message: 'timeout' }, { message: 'Failed to fetch' }]) assert.equal(await unread({ two: says(error) }), true, error.message);
});

test('a part this version does not know, or whose function is gone, is read by itself; so is every part of an empty answer', async () => {
  database(() => ({ data: { one: { data: null, error: { code: '22023', message: 'Unknown part: one' } }, two: { data: null, error: { code: '42883', message: 'function gone' } } }, error: null }));
  let asked = [];
  assert.deepEqual(await allParts(readParts('some_view', {}, own(asked))), { one: { data: [1], error: null }, two: { data: 'two', error: null } });
  assert.deepEqual(asked, ['one', 'two']);
  database(() => ({ data: { one: { data: null, error: { code: '22023', message: 'invalid input' } }, two: { data: 2, error: null } }, error: null }));
  asked = [];
  assert.equal((await allParts(readParts('some_view', {}, own(asked)))).one.error.message, 'invalid input', 'another 22023 is the part\'s own answer');
  assert.deepEqual(asked, []);
  database(() => ({ data: null, error: null }));
  assert.equal((await allParts(readParts('some_view', {}, own(asked)))).two.data, 'two');
});

test('a part never throws and never stops another: a read that throws, a client that throws', async () => {
  database(() => missing);
  const got = await allParts(readParts('some_view', {}, own([], { one: () => { throw new Error('no network'); } })));
  assert.equal(got.one.error.message, 'no network'); assert.equal(got.one.data, null);
  assert.equal(got.two.data, 'two');
  globalThis.__supabase = { rpc: async () => { throw new Error('client closed'); } };
  assert.equal((await allParts(readParts('third_view', {}, own([])))).two.error.message, 'client closed');
});

test('each own read shows as soon as it is in; none waits for the slowest', async () => {
  database(() => missing);
  let open; const late = new Promise(r => { open = r; });
  const reads = readParts('some_view', {}, own([], { two: async () => { await late; return { data: 'late', error: null }; } }));
  assert.deepEqual(await reads.one, { data: [1], error: null });
  let there = false; void reads.two.then(() => { there = true; });
  await new Promise(r => setTimeout(r, 5));
  assert.equal(there, false);
  open(); assert.equal((await reads.two).data, 'late');
});

test('a lost connection is asked again after 1, 2 and 4 seconds, as supabase-js does for a table read; not where the page asked not to', async t => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  const settled = async () => { for (let i = 0; i < 20; i++) await Promise.resolve(); };
  let calls = database((_n, _a, n) => (n < 3 ? { data: null, error: { code: '', message: 'TypeError: Failed to fetch' }, status: 0 } : { data: { one: { data: 1, error: null }, two: { data: 2, error: null } }, error: null }));
  const reads = readParts('some_view', {}, own([]));
  await settled(); assert.equal(calls.length, 1);
  t.mock.timers.tick(999); await settled(); assert.equal(calls.length, 1);
  t.mock.timers.tick(1); await settled(); assert.equal(calls.length, 2);
  t.mock.timers.tick(2000); await settled(); assert.equal(calls.length, 3);
  assert.equal((await reads.one).data, 1);

  calls = database(() => ({ data: null, error: { code: '', message: 'TypeError: Failed to fetch' }, status: 0 }));
  const lost = readParts('some_view', {}, own([]));
  for (const ms of [1000, 2000, 4000]) { await settled(); t.mock.timers.tick(ms); }
  assert.match((await lost.one).error.message, /Failed to fetch/);
  assert.equal(calls.length, 4, 'once and three times again');

  calls = database(() => ({ data: null, error: { code: '', message: 'TypeError: Failed to fetch' }, status: 0 }));
  await readParts('some_view', {}, own([]), { again: false }).one;
  assert.equal(calls.length, 1);
});

test('once: one read for all who build on it, sent when the first asks', async () => {
  let n = 0;
  const items = once(async () => { n++; return { data: [n], error: null }; });
  assert.equal(n, 0);
  assert.deepEqual(await Promise.all([items(), items()]), [{ data: [1], error: null }, { data: [1], error: null }]);
  assert.equal(n, 1);
  // A supabase query is sent each time it is awaited: settle() awaits it once.
  let sent = 0;
  const query = { then: (ok) => { sent++; return Promise.resolve({ data: 'row', error: null }).then(ok); } };
  const answer = settle(() => query);
  await answer; await answer;
  assert.equal(sent, 1);
});
