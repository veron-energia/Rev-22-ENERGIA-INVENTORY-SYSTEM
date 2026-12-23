import React, { useCallback, useEffect, useRef, useState } from 'react';
import { Crown, Pencil } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { Modal } from '../ui';
import {
  EventRow, VipPlaces, fmtDayList, loadTone, normalizeVipPlaces, vipLimitProblem, vipPlacesHeldText, vipPlacesText, vipPlacesUnpaidHow, vipPlacesUnpaidText,
} from './model';

/*
 * 560: an event's VIP places. Everyone who runs the event sees how many are
 * taken and how many are left, and an Owner or Manager sets the limit. The
 * database keeps the limit at every sale, correction, reopened invoice and
 * website order; this page only shows it, and changes it through
 * event_vip_limit_save. A person is one place whatever days they come on, and
 * free guests take none, nor does a Standard ticket (561). A database without 560 has neither function: nothing
 * is shown, and the page is as before.
 *
 * 566: the places taken and left are those the sale here is compared with, the guest list and the website payments that
 * have arrived. Who holds a place on the website without having paid yet is told apart: a sale goes ahead of them.
 */

const isMissing = (code: string | undefined) => code === 'PGRST202' || code === '42883';

export interface VipPlacesRead {
  /** Null until read, and for good in a database without 560. */
  places: VipPlaces | null;
  /** Why the last read failed. What was read before stays shown. */
  err: string | null;
  load: () => Promise<VipPlaces | null>;
  /** The places as a save answered them, newer than any read on its way. */
  saved: (p: VipPlaces) => void;
}

/** The event's VIP places, read when `load` is called. */
export function useVipPlaces(eventId: string): VipPlacesRead {
  const [places, setPlaces] = useState<VipPlaces | null>(null);
  const [err, setErr] = useState<string | null>(null);
  // Each read is numbered, so an older answer never replaces a newer one.
  const seq = useRef(0);
  const none = useRef(false);
  const load = useCallback(async (): Promise<VipPlaces | null> => {
    if (none.current) return null;
    const mine = ++seq.current;
    const { data, error } = await supabase.rpc('event_vip_places', { p_event_id: eventId });
    if (mine !== seq.current) return null;
    if (error) {
      if (isMissing(error.code)) { none.current = true; setPlaces(null); setErr(null); } else setErr(error.message);
      return null;
    }
    const p = normalizeVipPlaces(data);
    setPlaces(p); setErr(null);
    return p;
  }, [eventId]);
  const saved = useCallback((p: VipPlaces) => { seq.current += 1; setPlaces(p); setErr(null); }, []);
  return { places, err, load, saved };
}

/** The line in the event's heading: the places taken and left, and Change VIP limit for an Owner or Manager. */
export const VipPlacesLine: React.FC<{
  event: EventRow;
  vip: VipPlacesRead;
  /** The signed-in person is an Owner or Manager. The server has the last word (can_edit, and the save itself). */
  mayEdit: boolean;
  ended: boolean;
  /** 561: entry is a Standard ticket on an invoice: staff add no free guest. */
  paidEntry?: boolean;
  onSaved: (text: string) => void;
}> = ({ event, vip, mayEdit, ended, paidEntry = false, onSaved }) => {
  const [editing, setEditing] = useState(false);
  const p = vip.places;
  const retry = <button type="button" className="btn btn-secondary btn-sm" onClick={() => void vip.load()}>Retry</button>;
  if (!p) {
    return vip.err ? (
      <div className="events-line" data-vip-places="error">
        <Crown size={14} />
        <div className="events-vip-places" role="alert">
          <div className="events-chips"><span>Could not load the VIP places. {vip.err}</span>{retry}</div>
        </div>
      </div>
    ) : null;
  }
  const canEdit = mayEdit && p.can_edit;
  // Without a limit there is nothing to tell staff. An Owner or Manager can set one while the event sells tickets.
  if (p.limit === null && !editing && (!canEdit || ended || event.options.length === 0)) return null;
  const tone = loadTone({ capacity: p.limit, registered: p.taken });
  const held = vipPlacesHeldText(p);
  const unpaid = vipPlacesUnpaidText(p);
  return (
    <>
      <div className="events-line" data-vip-places={p.limit === null ? 'none' : tone}>
        <Crown size={14} />
        <div className="events-vip-places">
          <div className="events-chips">
            <span className={`events-chip${tone === 'over' ? ' events-chip-over' : tone === 'full' ? ' events-chip-full' : ''}`}>{vipPlacesText(p)}</span>
            {canEdit && (
              <button type="button" className="btn btn-secondary btn-sm" onClick={() => setEditing(true)}>
                <Pencil size={13} /> {p.limit === null ? 'Set VIP limit' : 'Change VIP limit'}
              </button>
            )}
          </div>
          {p.limit !== null && (
            <div className="events-sub">
              {held && <>{held}. </>}
              {tone === 'open' && event.days.length > 1 && <>One person is one place, whichever of the {event.days.length} days they come.</>}
              {tone === 'full' && (
                <>
                  No more VIP tickets can be sold until a VIP is cancelled or {canEdit ? 'you raise the limit' : 'an Owner or Manager raises the limit'}.{' '}
                  {paidEntry ? 'Standard tickets can still be sold.' : 'Free guests can still be added.'}
                </>
              )}
              {tone === 'over' && (
                <>
                  More website payments came than there are places. {canEdit
                    ? 'On Website orders, refund one and close its order, or make room: cancel a VIP or raise the limit.'
                    : 'An Owner or Manager refunds one or makes room.'}
                </>
              )}
              {unpaid && (
                <div data-vip-unpaid>
                  On the website {unpaid}. {tone !== 'open' ? 'VIP is full for them too: if they pay now, their order waits on Website orders for a refund or more room.'
                    : `${p.people - p.taken === 1 ? 'Their place is' : 'Their places are'} held on the website only: a VIP sold here goes ahead of them.`}
                </div>
              )}
            </div>
          )}
          {vip.err && (
            <div className="events-sub events-text-danger" role="alert">
              Could not read the VIP places again, so these may be out of date. {vip.err} {retry}
            </div>
          )}
        </div>
      </div>
      {editing && canEdit && (
        <VipLimitModal event={event} vip={vip} places={p} paidEntry={paidEntry} onClose={() => setEditing(false)}
          onSaved={text => { setEditing(false); onSaved(text); }} />
      )}
    </>
  );
};

type Choice = 'limit' | 'none';
const VipLimitModal: React.FC<{
  event: EventRow;
  vip: VipPlacesRead;
  places: VipPlaces;
  paidEntry: boolean;
  onClose: () => void;
  onSaved: (text: string) => void;
}> = ({ event, vip, places: p, paidEntry, onClose, onSaved }) => {
  const was = p.limit === null ? '' : String(p.limit);
  const [choice, setChoice] = useState<Choice>('limit');
  const [typed, setTyped] = useState(was);
  const [touched, setTouched] = useState(false);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const box = useRef<HTMLInputElement>(null);
  const { load } = vip;

  // The numbers here decide what may be typed, so they are read again on opening.
  useEffect(() => { void load(); }, [load]);
  // Someone else changed the limit meanwhile: an untouched box follows it, so Save never puts the old one back.
  useEffect(() => { if (!touched) setTyped(was); }, [was, touched]);
  useEffect(() => { box.current?.focus(); box.current?.select(); }, []);

  const problem = choice === 'none'
    ? (p.limit === null ? 'The event has no VIP limit already.' : null)
    : vipLimitProblem(typed, p);
  const wanted = choice === 'none' ? null : Number(typed);
  const changed = choice === 'none' ? p.limit !== null : touched && typed.trim() !== was;
  const held = vipPlacesHeldText(p);
  const unpaid = vipPlacesUnpaidText(p);

  const save = async () => {
    if (busy) return;
    if (problem) { setErr(problem); box.current?.focus(); return; }
    setBusy(true); setErr(null);
    const { data, error } = await supabase.rpc('event_vip_limit_save', { p_event_id: event.id, p_limit: wanted });
    let now = error ? null : normalizeVipPlaces(data);
    if (now) vip.saved(now);
    else {
      // Read what the limit is now. Without an answer to the save (no code: the network), it may have been saved all the same.
      const read = isMissing(error?.code) ? null : await load();
      if (read && !error?.code && read.limit === wanted) now = read;
    }
    setBusy(false);
    if (now) {
      onSaved(now.limit === null ? 'The VIP limit is off: VIP tickets sell without a limit.'
        : `The VIP limit is now ${now.limit}. ${vipPlacesText(now)}.`);
      return;
    }
    setErr(isMissing(error?.code) ? 'VIP limits are not switched on in the database yet. Nothing was changed.'
      : error?.code ? `Not saved. ${error.message}`
      : 'Not saved: there was no answer from the server. Check the connection and save again.');
  };

  const radio = (value: Choice, label: string) => (
    <label className={`events-inline events-choice${choice === value ? ' checked' : ''}`}>
      <input type="radio" name="vip-limit" value={value} checked={choice === value} disabled={busy}
        onChange={() => { setChoice(value); setErr(null); }} />
      <span>{label}</span>
    </label>
  );
  return (
    <Modal title={`VIP limit: ${event.name}`} maxWidth={480} onClose={onClose} confirmClose={changed}
      footer={<>
        <button type="button" className="btn btn-secondary" onClick={onClose} disabled={busy}>Cancel</button>
        <button type="button" className="btn btn-primary" onClick={() => void save()} disabled={busy}>{busy ? 'Saving…' : 'Save limit'}</button>
      </>}>
      <div className="events-rows" data-vip-limit-form>
        <div className="events-preview" data-vip-now>
          <strong>{vipPlacesText(p)}</strong>
          {held && <span>{held}</span>}
          {unpaid && <span>On the website {unpaid}</span>}
        </div>
        {radio('limit', 'Limit the VIP places')}
        {choice === 'limit' && (
          <div className="events-vip-limit-box">
            <label htmlFor="vip-limit-number">Most VIP people</label>
            <input ref={box} id="vip-limit-number" type="text" inputMode="numeric" pattern="[0-9]*" autoComplete="off"
              value={typed} disabled={busy} aria-invalid={!!err} aria-describedby="vip-limit-rule"
              onChange={e => { setTyped(e.target.value); setTouched(true); setErr(null); }}
              onKeyDown={e => { if (e.key === 'Enter') { e.preventDefault(); void save(); } }} />
            {changed && !problem && wanted !== null && (
              <span className="events-sub" data-vip-after>
                {wanted > p.taken ? `${wanted - p.taken} left once saved` : wanted === p.taken ? 'Full once saved' : `Still ${p.taken - wanted} over once saved`}
              </span>
            )}
          </div>
        )}
        {radio('none', 'No limit')}
        {choice === 'none' && p.limit !== null && (
          <div className="events-sub">VIP tickets will sell without a limit once saved.</div>
        )}
        <div className="events-sub" id="vip-limit-rule">
          {event.days.length > 1
            ? <>One person is one place, whichever days they come ({fmtDayList(event.days.map(d => d.day))}). </>
            : <>One person is one place. </>}
          Everyone with a {paidEntry && 'VIP '}ticket counts, paid or not, and so do website payments {p.transfer_hours === null
            ? 'waiting for their invoices and website checkouts open now' : 'that have arrived and wait for their invoices'}.{' '}
          {paidEntry ? 'Standard and free guests do not.' : 'Free guests do not.'}
          {p.transfer_hours !== null && (
            <> On the website, a checkout holds its place for 70 minutes, and a transfer nobody confirms for {p.transfer_hours} hours; a VIP sold here
              goes ahead of them.</>
          )}
        </div>
        {err && <div className="alert alert-danger" role="alert" style={{ marginBottom: 0 }}><span>⚠</span><div>{err}</div></div>}
      </div>
    </Modal>
  );
};

/**
 * On the invoice form, under an event ticket: the VIP places the event has
 * left, and a warning before the invoice is refused for want of one. It never
 * stops the form (someone who is a VIP already takes no further place): the
 * database decides when the invoice is saved. Without a limit, or with
 * nothing read, nothing is shown.
 */
export const TicketVipPlaces: React.FC<{
  eventId: string;
  /** The people the invoice adds to the event. */
  adding: number;
  /** The form's last refusal: the places are read again when it changes. */
  readAgain?: string | null;
}> = ({ eventId, adding, readAgain }) => {
  const { places: p, load } = useVipPlaces(eventId);
  useEffect(() => { void load(); }, [load, readAgain]);
  if (!p || p.limit === null || p.left === null) return null;
  if (adding <= p.left) {
    const unpaid = p.people - p.taken;
    return (
      <div data-ticket-vip-places style={{ fontSize: 12, color: 'var(--text-muted)', marginBottom: 6 }}>
        VIP places: {p.left} of {p.limit} left.
        {adding > 0 && unpaid > 0 && ` On the website ${unpaid === 1 ? '1 person has' : `${unpaid} people have`} no confirmed VIP payment yet (${vipPlacesUnpaidHow(p)}): this sale goes ahead of them.`}
      </div>
    );
  }
  return (
    <div className="alert alert-warning" data-ticket-vip-places style={{ fontSize: 12, padding: '6px 9px', marginBottom: 6 }}>
      {p.left === 0 ? `VIP is full: all ${p.limit} places are taken.`
        : `Only ${p.left} of ${p.limit} VIP places left, and this adds ${adding} people.`}
      {' '}The invoice will be refused until a VIP is cancelled, or an Owner or Manager raises the limit on the event&apos;s
      page. Someone who is a VIP at this event already takes no extra place.
    </div>
  );
};
