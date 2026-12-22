import React, { useCallback, useEffect, useRef, useState } from 'react';
import { Copy, Pencil, Ticket, UserX } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { Modal } from '../ui';
import { ExcelColumn, ExcelExportButton } from '../ExcelExport';
import { copyPersonLink } from './copyPersonLink';
import {
  EntrySetting, EntryUnpaid, EventEntry, EventRow, fmtDateTime, fmtDayList, money, normalizeEntrySetting, normalizeEventEntry,
  entryPriceCents, entrySavedText, entrySettingPriceProblem, entryUpgradeText, slug,
} from './model';

/*
 * 561: an event with paid entry (the January 2027 seminar). A Standard ticket
 * is sold once per person on an invoice, for any or all of the days; VIP is the
 * full ticket, or an upgrade of a paid Standard ticket. Staff let someone in
 * free by making their Standard ticket FOC (the Owner, 22 Dec 2026), never by
 * adding a guest; the event's website still signs people up free, and those are
 * shown for staff to look at. The database keeps every rule; the pages only
 * show them. An event without paid entry, or a database without 561, is as before.
 *
 * 564: free or paid entry is a setting an Owner, Admin or Manager changes (event_entry_save), with whether the event's
 * website takes the fee when people sign up. Those who signed up there and have not paid are listed on the Guests tab.
 * A database with 561 only answers without the new keys: `setting` is then null, and nothing of 564 is shown.
 */
const isMissing = (code: string | undefined) => code === 'PGRST202' || code === '42883';

/** What one read or save of the event's entry answered. */
export interface EntryAnswer {
  entry: EventEntry | null;
  /** 564: null for a database without 564 (the answer lacks its keys). */
  setting: EntrySetting | null;
}
export interface EventEntryRead {
  /** Null until read, for an event without paid entry (free entry), and in a database without 561. */
  entry: EventEntry | null;
  /** 564: free or paid as a setting, and who is still to pay. Null until read, and in a database without 564. */
  setting: EntrySetting | null;
  /** Why the last read failed. What was read before stays shown. */
  err: string | null;
  /** Resolves to what it read; null when nothing was read (a failure, an older read, or no function). */
  load: () => Promise<EntryAnswer | null>;
  /** The answer a save gave, newer than any read on its way. */
  saved: (data: unknown) => EntryAnswer;
}

/** The event's paid entry, read when `load` is called. */
export function useEventEntry(eventId: string): EventEntryRead {
  const [entry, setEntry] = useState<EventEntry | null>(null);
  const [setting, setSetting] = useState<EntrySetting | null>(null);
  const [err, setErr] = useState<string | null>(null);
  // Each read is numbered, so an older answer never replaces a newer one.
  const seq = useRef(0);
  const none = useRef(false);
  const load = useCallback(async (): Promise<EntryAnswer | null> => {
    if (none.current) return null;
    const mine = ++seq.current;
    const { data, error } = await supabase.rpc('event_entry', { p_event_id: eventId });
    if (mine !== seq.current) return null;
    if (!error) {
      const a = { entry: normalizeEventEntry(data), setting: normalizeEntrySetting(data) };
      setEntry(a.entry); setSetting(a.setting); setErr(null);
      return a;
    }
    if (isMissing(error.code)) { none.current = true; setEntry(null); setSetting(null); setErr(null); return null; }
    setErr(error.message);
    return null;
  }, [eventId]);
  const saved = useCallback((data: unknown): EntryAnswer => {
    seq.current += 1;
    const a = { entry: normalizeEventEntry(data), setting: normalizeEntrySetting(data) };
    setEntry(a.entry); setSetting(a.setting); setErr(null);
    return a;
  }, []);
  return { entry, setting, err, load, saved };
}

/** The line in the event's heading: what entry costs, and Change entry for an Owner, Admin or Manager (564). */
export const PaidEntryLine: React.FC<{
  event: EventRow;
  entry: EventEntry | null;
  /** 564: the setting (null in a database without 564: the line is as before). */
  setting?: EntrySetting | null;
  read?: EventEntryRead;
  /** The event has website settings (event_web_guest_extras). */
  hasWebsite?: boolean;
  ended?: boolean;
  /** After a save: the notice to show. The event's ticket options changed, so the page reads it again. */
  onSaved?: (text: string) => void;
}> = ({ event, entry, setting = null, read, hasWebsite = false, ended = false, onSaved }) => {
  const [editing, setEditing] = useState(false);
  const canSet = !!setting && setting.can_set && !ended && !!read;
  const button = canSet && (
    <button type="button" className="btn btn-secondary btn-sm" data-change-entry onClick={() => setEditing(true)}>
      <Pencil size={13} /> Change entry
    </button>
  );
  const modal = editing && setting && read && (
    <EntryModal event={event} read={read} setting={setting} onClose={() => setEditing(false)}
      onSaved={text => { setEditing(false); onSaved?.(text); }} />
  );
  if (!entry) {
    // 564: free entry is shown only for an event with a website, where the fee can be taken.
    if (!setting || !hasWebsite) return null;
    return (
      <>
        <div className="events-line" data-paid-entry="free">
          <Ticket size={14} />
          <div className="events-chips"><span>Entry without VIP: free.</span>{button}</div>
        </div>
        {modal}
      </>
    );
  }
  return (
    <>
      <div className="events-line" data-paid-entry>
        <Ticket size={14} />
        <div className="events-vip-places">
          {button ? (
            <div className="events-chips"><span>{priceText(event, entry)}</span>{button}</div>
          ) : (
            <span>{priceText(event, entry)}</span>
          )}
          <span className="events-sub">
            {entry.standard_on_sale
              ? 'Sold on an invoice: New Invoice, then Event ticket. To let someone in free, choose FOC on their Standard ticket there.'
              : 'The Standard ticket is off sale now.'}
          </span>
          {setting && hasWebsite && (
            <span className="events-sub" data-entry-website={setting.website ? 'on' : 'off'}>
              {setting.website ? 'The website takes this payment when people sign up.' : 'The website still signs people up free.'}
            </span>
          )}
        </div>
      </div>
      {modal}
    </>
  );
};

const priceText = (event: EventRow, entry: EventEntry) => (
  <>
    Standard {money(entry.standard_price)}, once per person for any or all of the {event.days.length} days.
    {entry.vip_price !== null && <> VIP {money(entry.vip_price)}, or {money(entry.upgrade_price)} more with a paid Standard ticket.</>}
  </>
);

type Choice = 'free' | 'paid';
const EntryModal: React.FC<{
  event: EventRow;
  read: EventEntryRead;
  setting: EntrySetting;
  onClose: () => void;
  onSaved: (text: string) => void;
}> = ({ event, read, setting: p, onClose, onSaved }) => {
  const was: Choice = p.paid ? 'paid' : 'free';
  const wasPrice = p.paid && p.standard_price !== null ? p.standard_price.toFixed(2) : '';
  const [choice, setChoice] = useState<Choice>(was);
  const [typed, setTyped] = useState(wasPrice);
  const [web, setWeb] = useState(p.paid && p.website);
  const [touched, setTouched] = useState(false);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const box = useRef<HTMLInputElement>(null);
  const { load } = read;

  // The numbers here decide what may be saved, so they are read again on opening.
  useEffect(() => { void load(); }, [load]);
  // Someone else changed the entry meanwhile: an untouched form follows it, so Save never puts the old one back.
  useEffect(() => { if (!touched) { setChoice(was); setTyped(wasPrice); setWeb(p.paid && p.website); } }, [was, wasPrice, p.paid, p.website, touched]);
  useEffect(() => { if (choice === 'paid') box.current?.focus(); }, [choice]);

  const cents = choice === 'paid' ? entryPriceCents(typed) : null;
  const priceProblem = choice === 'paid' ? entrySettingPriceProblem(typed, p.vip_price) : null;
  // Making it paid: the server says why it cannot be yet (no VIP ticket or price, no website settings, a ticket of the same name).
  const blocked = choice === 'paid' && !p.paid ? p.set_problem : null;
  const changed = choice !== was
    || (choice === 'paid' && (cents !== (p.standard_price === null ? null : Math.round(p.standard_price * 100)) || web !== p.website));

  const save = async () => {
    if (busy || blocked) return;
    if (priceProblem) { setErr(priceProblem); box.current?.focus(); return; }
    if (!changed) { setErr('Nothing changed.'); return; }
    const paid = choice === 'paid';
    const price = paid && cents !== null ? cents / 100 : null;
    const wantsWeb = paid && web;
    setBusy(true); setErr(null);
    const { data, error } = await supabase.rpc('event_entry_save', { p_event_id: event.id, p_paid: paid, p_price: price, p_website: wantsWeb });
    let now = error ? null : read.saved(data);
    if (now && !now.setting) now = null;
    if (!now) {
      // Read what the entry is now. Without an answer to the save (no code: the network), it may have been saved all the same.
      const again = isMissing(error?.code) ? null : await load();
      const s = again?.setting;
      const same = !!s && s.paid === paid && (!paid || (s.standard_price !== null && Math.round(s.standard_price * 100) === cents && s.website === wantsWeb));
      if (same && !error?.code) now = again;
    }
    setBusy(false);
    if (now?.setting) { onSaved(entrySavedText(now.setting)); return; }
    setErr(isMissing(error?.code) ? 'Free or paid entry is not switched on in the database yet. Nothing was changed.'
      : error?.code ? error.message
      : 'Not saved: there was no answer from the server. Check the connection and save again.');
  };

  const radio = (value: Choice, label: string, hint: string) => (
    <label className={`events-inline events-choice${choice === value ? ' checked' : ''}`}>
      <input type="radio" name="entry-choice" value={value} checked={choice === value} disabled={busy}
        onChange={() => { setChoice(value); setTouched(true); setErr(null); }} />
      <span><strong>{label}</strong>{hint && <span className="events-sub" style={{ display: 'block' }}>{hint}</span>}</span>
    </label>
  );
  return (
    <Modal title={`Entry without VIP: ${event.name}`} maxWidth={500} onClose={onClose} confirmClose={changed}
      footer={<>
        <button type="button" className="btn btn-secondary" onClick={onClose} disabled={busy}>Cancel</button>
        <button type="button" className="btn btn-primary" onClick={() => void save()} disabled={busy || !!blocked}>{busy ? 'Saving…' : 'Save'}</button>
      </>}>
      <div className="events-rows" data-entry-form>
        {radio('free', 'Free', 'People sign up on the website without paying.')}
        {radio('paid', 'Paid', '')}
        {choice === 'paid' && (
          <div className="events-vip-limit-box" data-entry-paid>
            <label htmlFor="entry-price">Entry price (S$)</label>
            <input ref={box} id="entry-price" type="text" inputMode="decimal" autoComplete="off" value={typed} disabled={busy}
              aria-invalid={!!priceProblem && typed.trim() !== ''} aria-describedby="entry-price-rule"
              onChange={e => { setTyped(e.target.value); setTouched(true); setErr(null); }}
              onKeyDown={e => { if (e.key === 'Enter') { e.preventDefault(); void save(); } }} />
            <span className="events-sub" id="entry-price-rule" data-entry-rule style={{ flexBasis: '100%' }}>
              {priceProblem && typed.trim() !== '' ? priceProblem : entryUpgradeText(typed, event.days.length, p.vip_price)}
            </span>
            <label className="events-inline" style={{ flexBasis: '100%', alignItems: 'flex-start' }}>
              <input type="checkbox" checked={web} disabled={busy} data-entry-website
                onChange={e => { setWeb(e.target.checked); setTouched(true); setErr(null); }} />
              <span>The website takes this payment when people sign up</span>
            </label>
            <span className="events-sub" style={{ flexBasis: '100%' }}>
              Tick this only when the website already shows the price. After that, new people are on the guest list once they have
              paid. People who signed up free stay as they are; nobody is charged by itself.
            </span>
          </div>
        )}
        {choice === 'free' && p.paid && (
          <div className="events-sub" data-entry-to-free>The Standard and VIP upgrade tickets go off sale, and the website signs people up free.</div>
        )}
        {blocked && <div className="alert alert-warning" role="note" data-entry-problem style={{ marginBottom: 0 }}><span>⚠</span><div>{blocked}</div></div>}
        {err && <div className="alert alert-danger" role="alert" style={{ marginBottom: 0 }}><span>⚠</span><div>{err}</div></div>}
      </div>
    </Modal>
  );
};

const WAITING_TEXT: Record<'hitpay' | 'paynow' | 'bank', string> = {
  hitpay: 'HitPay payment to check on Website orders',
  paynow: 'PayNow transfer to confirm on Website orders',
  bank: 'Bank transfer to confirm on Website orders',
};
/** What of theirs waits: a payment or transfer on Website orders, or an online payment page open now. */
export const unpaidWaitingText = (u: Pick<EntryUnpaid, 'waiting' | 'entry'>): string | null =>
  u.waiting ? WAITING_TEXT[u.waiting] : u.entry === 'pending' ? 'Paying online now' : null;

export const UNPAID_COLUMNS: ExcelColumn<EntryUnpaid>[] = [
  { header: 'Name', value: u => u.name },
  { header: 'Phone', value: u => u.phone ?? '' },
  { header: 'Email', value: u => u.email ?? '' },
  { header: 'Days', value: u => fmtDayList(u.days) },
  { header: 'Signed up', value: u => fmtDateTime(u.signed_up_at) },
  { header: 'Wants VIP', value: u => (u.vip_wanted ? 'Y' : 'N') },
  { header: 'Waiting', value: u => unpaidWaitingText(u) ?? '' },
];
/** More people than this and the card starts closed. */
export const UNPAID_OPEN_LIMIT = 5;

/** Guests tab, above the guest table: who signed up on the website and has not paid, so is not on the list (564). */
export const UnpaidSignUps: React.FC<{ event: EventRow; setting: EntrySetting; siteUrl: string | null }> = ({ event, setting, siteUrl }) => {
  const list = setting.unpaid;
  const [open, setOpen] = useState(list.length <= UNPAID_OPEN_LIMIT);
  const [busyId, setBusyId] = useState<string | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [copied, setCopied] = useState<string | null>(null);
  const copy = async (u: EntryUnpaid) => {
    if (!siteUrl || busyId) return;
    setErr(null); setCopied(null); setBusyId(u.person_id);
    const result = copyPersonLink({ eventId: event.id, personId: u.person_id, siteUrl, name: u.name, kind: 'payment' });
    const r = await result;
    setBusyId(null);
    if (r?.error) setErr(r.error);
    else if (r?.copied) setCopied(r.copied);
  };
  const lead = setting.website
    ? 'They are not on the guest list, and nobody is charged by itself. Send them their own payment link, or sell them the Standard ticket on an invoice.'
    : setting.paid
      ? 'They are not on the guest list, and the website does not take the payment now. Sell them the Standard ticket on an invoice, or ask them to sign up again.'
      : 'They are not on the guest list, and the website does not take the payment now. Ask them to sign up again, or add them as a guest.';
  return (
    <div className="card events-holds" data-unpaid-signups>
      <div className="events-holds-head">
        <UserX size={16} />
        <strong>Signed up online, not paid yet ({list.length})</strong>
        <span className="events-sub">{lead}</span>
      </div>
      <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
        {!open && <button type="button" className="btn btn-secondary btn-sm" data-unpaid-show onClick={() => setOpen(true)}>Show them</button>}
        {open && list.length > UNPAID_OPEN_LIMIT && (
          <button type="button" className="btn btn-secondary btn-sm" onClick={() => setOpen(false)}>Hide them</button>
        )}
        <ExcelExportButton rows={list} columns={UNPAID_COLUMNS} filename={`unpaid-sign-ups-${slug(event.name)}`} sheetName="Not paid yet" />
      </div>
      {setting.website && !siteUrl && (
        <div className="events-sub" data-no-site-address>The event has no website address yet, so there is no link to copy.</div>
      )}
      {err && <div className="alert alert-danger" role="alert"><span>⚠</span><div>{err}</div></div>}
      {copied && (
        <div className="alert alert-info" role="status"><span>✓</span><div style={{ flex: 1, overflowWrap: 'anywhere' }}>{copied}</div>
          <button type="button" className="btn btn-secondary btn-sm" onClick={() => setCopied(null)}>Dismiss</button></div>
      )}
      {open && list.map(u => {
        const waiting = unpaidWaitingText(u);
        return (
          <div key={u.person_id} className="events-hold" data-unpaid={u.person_id}>
            <div className="events-hold-top">
              <div>
                <strong>{u.name}</strong>
                {u.vip_wanted && <> <span className="badge badge-accent" data-wants-vip>Wants VIP</span></>}
                <div className="events-sub">
                  {[u.phone, u.email].filter(Boolean).join(' · ')}{u.days.length ? `${u.phone || u.email ? ' · ' : ''}${fmtDayList(u.days)}` : ''}
                  {' · '}Signed up {fmtDateTime(u.signed_up_at)}
                </div>
                {waiting && <div className="events-sub events-text-danger" data-unpaid-waiting={u.waiting ?? 'online'}>{waiting}</div>}
              </div>
              {setting.website && !u.waiting && (
                <button type="button" className="btn btn-secondary btn-sm" data-copy-payment-link={u.person_id}
                  disabled={!siteUrl || busyId !== null} title={siteUrl ? undefined : 'The event has no website address yet, so there is no link to copy.'}
                  onClick={() => void copy(u)}>
                  <Copy size={12} /> Copy payment link
                </button>
              )}
            </div>
          </div>
        );
      })}
    </div>
  );
};
