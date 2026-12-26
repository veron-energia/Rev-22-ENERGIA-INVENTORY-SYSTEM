/**
 * The invoice detail opens from the full row, never from the list row.
 *
 * 324 made the list a page of narrow rows — number, dates, totals, names —
 * and openDetail used to keep that row as `detail`. openEdit then restored
 * the manual discount, the notes, the discount voucher and the instalment
 * label from fields the row never had, so a correction would have saved them
 * blank. Nothing in production was lost before this was caught, but the path
 * existed. openDetail must fetch the whole invoice before it sets `detail`.
 * Since 571 the whole row is the first part of what an invoice is opened with
 * (src/lib/invoices/openInvoice.ts); what the page does when it comes late, or
 * not at all, is tried in open-invoice-571.test.mjs.
 */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const page = readFileSync(new URL('../../../src/pages/InvoicesPage.tsx', import.meta.url), 'utf8');
const start = page.indexOf('const openDetail = async (inv: Invoice) => {');
assert.ok(start > 0, 'openDetail not found');
const body = page.slice(start, page.indexOf('\n  };', start));
const reads = readFileSync(new URL('../../../src/lib/invoices/openInvoice.ts', import.meta.url), 'utf8');

test('openDetail fetches the full invoice before anything reads detail', () => {
  assert.match(reads, /const row = once\(\(\) => supabase\.from\('invoices'\)\.select\('\*'\)\.eq\('id', id\)\.maybeSingle\(\)\);/, 'the full row is read');
  assert.match(reads, /const view: OwnReads<ViewPart> = \{\s*invoice: row,/, 'as the first part of what an invoice is opened with');
  const fetchAt = body.indexOf('await reads.view.invoice');
  const showAt = body.indexOf('await showDetail(inv, reads, seq)');
  assert.ok(fetchAt > 0, 'openDetail does not wait for the full row');
  assert.ok(showAt > fetchAt, 'the full row must be in before the invoice is shown');
  assert.match(body.slice(fetchAt, showAt), /if \(fullRow\) inv = fullRow as Invoice;/, 'the fetched row must replace the list row');
  assert.equal((page.match(/setDetail\((?!null\))/g) ?? []).length, 1, 'one place puts an invoice on screen');
  const show = page.slice(page.indexOf('const showDetail = async ('));
  assert.ok(show.indexOf('setDetail(inv)') > 0 && show.indexOf('setDetail(inv)') < show.indexOf('\n  };'), 'and it is showDetail');
});

test('a superseded open never overwrites a newer one', () => {
  const fetchAt = body.indexOf('await reads.view.invoice');
  assert.match(body.slice(fetchAt, fetchAt + 400), /if \(seq !== detailTicket\.current\) return;/,
    'the guard must run after the await, not only before it');
});

test('without the full row nothing is made from the short one', () => {
  assert.match(page, /if \(!own\.data \|\| own\.error\) \{ notReloaded\(own\.error\); return; \}[\s\S]{0,700}setDetailLoadedFor\(inv\.id\);/,
    'the copies and Correct Invoice wait for detailLoadedFor');
});

test('the form restores the fields the list row lacks', () => {
  for (const f of ['manual_discount', 'manual_discount_reason', 'notes', 'discount_voucher_id', 'instalment_category']) {
    assert.match(page, new RegExp(`\\(detail as any\\)\\.${f}`), `openEdit no longer restores ${f}`);
  }
});
