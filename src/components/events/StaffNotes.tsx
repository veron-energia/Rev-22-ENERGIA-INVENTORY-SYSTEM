import React, { useEffect, useLayoutEffect, useRef, useSyncExternalStore } from 'react';
import { supabase } from '../../lib/supabase';
import { Guest, fmtWeekday } from './model';

/*
 * 559: the staff's own note on each row of the Check-in list. One shared note
 * per guest and event day, apart from the Code and the registration Note, and
 * never shown to guests. It saves as staff type (a short pause, or leaving the
 * box) through event_staff_note_save, which writes the note and nothing else.
 *
 * What is typed is kept here, per guest and day, outside the rows: changing
 * the day or the filter, a check-in, an Undo, a refresh of the list or a slow
 * answer cannot lose it or put it on another guest or day. One save at a time
 * per note. Each save names the version it was typed on: if someone else has
 * changed the note since, nothing is written over and the row asks which to
 * keep. A database without 559 has no such functions: the box is hidden.
 */

/** A save goes out this long after the last key, or at once on leaving the box. */
export const STAFF_NOTE_SAVE_MS = 700;
/** With no answer by then the row says so and offers Retry; sending the same text again is safe. */
const ANSWER_MS = 20_000;
const MAX_LENGTH = 2000;

type Status = 'idle' | 'saving' | 'saved' | 'failed' | 'changed';
interface StaffNote {
  guestId: string;
  day: string;
  /** What the box shows. */
  text: string;
  status: Status;
  error: string | null;
  /** The note as someone else left it, while the row asks which to keep. */
  theirs: { note: string; version: number; by: string | null } | null;
}
interface Entry {
  view: StaffNote;
  /** The note as the server has it, at this version (0: none yet). */
  stored: string;
  version: number;
  timer: number | null;
  sending: boolean;
  /** Texts sent whose answer never came: the server may have any of them. */
  lost: string[];
}

const clean = (text: string) => (/\S/.test(text) ? text : '');
const isUnsaved = (e: Entry) => e.sending || clean(e.view.text) !== e.stored || e.lost.length > 0;

class StaffNotes {
  state: 'loading' | 'ready' | 'none' | 'error' = 'loading';
  private revision = 0;
  private entries = new Map<string, Entry>();
  private listeners = new Set<() => void>();
  constructor(private eventId: string) {}

  subscribe = (f: () => void) => { this.listeners.add(f); return () => { this.listeners.delete(f); }; };
  getState = () => this.state;
  getRevision = () => this.revision;
  private changed() { this.revision += 1; this.listeners.forEach(f => f()); }

  private entry(guestId: string, day: string): Entry {
    const k = `${guestId}|${day}`;
    let e = this.entries.get(k);
    if (!e) {
      e = { view: { guestId, day, text: '', status: 'idle', error: null, theirs: null }, stored: '', version: 0, timer: null, sending: false, lost: [] };
      this.entries.set(k, e);
    }
    return e;
  }
  private show(e: Entry, change: Partial<StaffNote>) { e.view = { ...e.view, ...change }; this.changed(); }

  get(guestId: string, day: string): StaffNote { return this.entry(guestId, day).view; }
  hasUnsaved(): boolean { return [...this.entries.values()].some(isUnsaved); }
  /** The notes that need someone: a failed save, or one changed by someone else. */
  problems(): StaffNote[] { return [...this.entries.values()].map(e => e.view).filter(v => v.status === 'failed' || v.status === 'changed'); }

  /** Read the event's notes. Text not saved yet, and anything older than what is here, is left alone. */
  async load(): Promise<void> {
    const { data, error } = await supabase.rpc('event_staff_notes_list', { p_event_id: this.eventId });
    if (error) {
      // Once read, they stay shown: a read that fails later changes nothing here.
      if (this.state !== 'ready') this.state = error.code === 'PGRST202' || error.code === '42883' ? 'none' : 'error';
      this.changed();
      return;
    }
    for (const r of (Array.isArray(data) ? data : []) as Record<string, unknown>[]) {
      const e = this.entry(String(r.guest_id), String(r.day));
      const version = Number(r.version) || 0;
      if (version <= e.version || isUnsaved(e)) continue;
      e.stored = String(r.note ?? ''); e.version = version;
      e.view = { ...e.view, text: e.stored, status: 'idle', error: null, theirs: null };
    }
    this.state = 'ready';
    this.changed();
    // The server answers again: send what failed before.
    this.entries.forEach(e => { if (e.view.status === 'failed') void this.save(e); });
  }

  type(guestId: string, day: string, text: string) {
    const e = this.entry(guestId, day);
    if (e.timer !== null) { window.clearTimeout(e.timer); e.timer = null; }
    // Someone else's change waits for an answer: keep typing, nothing is sent until then.
    if (e.view.status === 'changed') { this.show(e, { text }); return; }
    e.timer = window.setTimeout(() => { e.timer = null; void this.save(e); }, STAFF_NOTE_SAVE_MS);
    this.show(e, { text, status: 'saving', error: null });
  }
  /** Leaving the box, or Retry. */
  flush(guestId: string, day: string) { void this.save(this.entry(guestId, day)); }
  flushAll() { this.entries.forEach(e => { if (isUnsaved(e)) void this.save(e); }); }

  keepMine(guestId: string, day: string) {
    const e = this.entry(guestId, day);
    if (!e.view.theirs) return;
    e.stored = e.view.theirs.note; e.version = e.view.theirs.version;
    this.show(e, { status: 'saving', theirs: null });
    void this.save(e);
  }
  useTheirs(guestId: string, day: string) {
    const e = this.entry(guestId, day);
    if (!e.view.theirs) return;
    e.stored = e.view.theirs.note; e.version = e.view.theirs.version;
    this.show(e, { text: e.stored, status: 'saved', theirs: null });
  }

  private async save(e: Entry): Promise<void> {
    if (e.timer !== null) { window.clearTimeout(e.timer); e.timer = null; }
    // One at a time: the answer on its way sends what was typed meanwhile.
    if (e.sending || e.view.status === 'changed') return;
    if (!isUnsaved(e)) {
      if (e.view.status === 'saving' || e.view.status === 'failed') this.show(e, { status: e.version > 0 ? 'saved' : 'idle', error: null });
      return;
    }
    const note = clean(e.view.text);
    e.sending = true;
    this.show(e, { status: 'saving', error: null });
    let late = 0;
    const { data, error } = await Promise.race([
      Promise.resolve(supabase.rpc('event_staff_note_save', {
        p_guest_id: e.view.guestId, p_day: e.view.day, p_note: note, p_version: e.version,
      })).catch((x: unknown) => ({ data: null, error: { message: String((x as Error)?.message ?? x), code: '' } })),
      new Promise<{ data: null; error: { message: string; code: string } }>(done => {
        late = window.setTimeout(() => done({ data: null, error: { message: 'No answer from the server.', code: '' } }), ANSWER_MS);
      }),
    ]);
    window.clearTimeout(late);
    e.sending = false;
    if (error) {
      // A refusal has a code; with none the answer was lost, and the note may have been saved.
      if (!error.code && !e.lost.includes(note)) e.lost.push(note);
      this.show(e, { status: 'failed', error: error.code ? error.message : 'No connection to the server.' });
      return;
    }
    const r = (data ?? {}) as { saved?: boolean; note?: string; version?: number; updated_by_name?: string | null };
    const now = { note: String(r.note ?? ''), version: Number(r.version) || 0, by: r.updated_by_name ?? null };
    if (r.saved) {
      e.stored = note; e.version = now.version; e.lost = [];
    } else if (e.lost.includes(now.note)) {
      // Our own earlier save, whose answer was lost: go on from it.
      e.stored = now.note; e.version = now.version; e.lost = [];
    } else {
      e.lost = [];
      this.show(e, { status: 'changed', error: null, theirs: now });
      return;
    }
    const more = isUnsaved(e);
    this.show(e, { status: more ? 'saving' : 'saved' });
    if (more && e.timer === null) void this.save(e);
  }
}

// Kept for as long as the app is open, so a note is not lost by leaving the
// Check-in tab or the event before it is saved. One per login and event.
const perEvent = new Map<string, StaffNotes>();
if (typeof window !== 'undefined') {
  const flushAll = () => perEvent.forEach(s => s.flushAll());
  window.addEventListener('online', flushAll);
  window.addEventListener('pagehide', flushAll);
  document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'hidden') flushAll(); });
  window.addEventListener('beforeunload', ev => {
    if (![...perEvent.values()].some(s => s.hasUnsaved())) return;
    flushAll();
    ev.preventDefault();
    ev.returnValue = '';
  });
}

/** The event's staff notes, read again whenever the guest list is. `shown` is false without 559. */
export function useStaffNotes(eventId: string, userId: string | null, guests: Guest[]): { notes: StaffNotes; shown: boolean } {
  const key = `${userId ?? ''}|${eventId}`;
  let notes = perEvent.get(key);
  if (!notes) {
    // Another login on this device does not get what the last one had typed.
    [...perEvent.keys()].forEach(k => { if (!k.startsWith(`${userId ?? ''}|`)) perEvent.delete(k); });
    notes = new StaffNotes(eventId);
    perEvent.set(key, notes);
  }
  const s = notes;
  useEffect(() => { void s.load(); }, [s, guests]);
  useEffect(() => () => s.flushAll(), [s]);
  const state = useSyncExternalStore(s.subscribe, s.getState);
  return { notes: s, shown: state !== 'none' };
}

export const StaffNoteField: React.FC<{ notes: StaffNotes; guestId: string; day: string; name: string }> = ({ notes, guestId, day, name }) => {
  const n = useSyncExternalStore(notes.subscribe, () => notes.get(guestId, day));
  const state = useSyncExternalStore(notes.subscribe, notes.getState);
  const box = useRef<HTMLTextAreaElement>(null);
  // The box grows with the note (up to its max-height, then it scrolls).
  useLayoutEffect(() => {
    const el = box.current;
    if (!el) return;
    el.style.height = 'auto';
    if (el.scrollHeight) el.style.height = `${el.scrollHeight + el.offsetHeight - el.clientHeight}px`;
  }, [n.text]);
  const id = `staff-note-${guestId}-${day}`;
  return (
    <div className="events-staff-note" data-staff-note={n.status}>
      <div className="events-staff-note-head">
        <label htmlFor={id}>Staff notes</label>
        <span className={`events-staff-note-state ${n.status}`} aria-live="polite">
          {n.status === 'saving' ? 'Saving…' : n.status === 'saved' ? '✓ Saved' : n.status === 'failed' || n.status === 'changed' ? 'Not saved' : ''}
        </span>
      </div>
      {/* A text area outside any form: Enter is a new line, and never a check-in. */}
      <textarea ref={box} id={id} rows={1} maxLength={MAX_LENGTH} aria-label={`Staff notes for ${name}`} value={n.text}
        disabled={state !== 'ready'} placeholder={state === 'ready' ? 'Optional' : state === 'error' ? 'Not loaded' : 'Loading…'}
        onChange={e => notes.type(guestId, day, e.target.value)} onBlur={() => notes.flush(guestId, day)} />
      {n.status === 'failed' && (
        <div className="events-staff-note-problem" role="alert">
          <span>{n.error} Your text is kept here.</span>
          <button type="button" className="btn btn-secondary btn-sm" onClick={() => notes.flush(guestId, day)}>Retry</button>
        </div>
      )}
      {n.status === 'changed' && n.theirs && (
        <div className="events-staff-note-problem" role="alert">
          <span>{n.theirs.by ?? 'Someone else'} {n.theirs.note ? <>changed this note to: “{n.theirs.note}”</> : 'cleared this note'} while you were typing.</span>
          <button type="button" className="btn btn-primary btn-sm" onClick={() => notes.keepMine(guestId, day)}>Keep mine</button>
          <button type="button" className="btn btn-secondary btn-sm" onClick={() => notes.useTheirs(guestId, day)}>Use theirs</button>
        </div>
      )}
    </div>
  );
};

/** Above the list: notes that could not be loaded, and ones not saved on rows that are out of sight. */
export const StaffNotesAlert: React.FC<{ notes: StaffNotes; guests: Guest[]; day: string; shownIds: string[] }> = ({ notes, guests, day, shownIds }) => {
  useSyncExternalStore(notes.subscribe, notes.getRevision);
  const hidden = notes.problems().filter(p => p.day !== day || !shownIds.includes(p.guestId));
  if (notes.state === 'error') {
    return (
      <div className="alert alert-warning events-checkin-today" role="alert" data-staff-notes-alert>
        <span>⚠</span><div style={{ flex: 1 }}>Could not load the staff notes. Check-in works as usual.</div>
        <button type="button" className="btn btn-secondary btn-sm" onClick={() => void notes.load()}>Retry</button>
      </div>
    );
  }
  if (hidden.length === 0) return null;
  return (
    <div className="alert alert-warning events-checkin-today" role="alert" data-staff-notes-alert>
      <span>⚠</span>
      <div style={{ flex: 1 }}>
        Staff notes not saved yet: {hidden.map(p => `${guests.find(g => g.guest_id === p.guestId)?.name ?? 'a guest'} (${fmtWeekday(p.day)})`).join(', ')}. The text is kept; show the guest to see it.
      </div>
      {hidden.some(p => p.status === 'failed') && (
        <button type="button" className="btn btn-secondary btn-sm" onClick={() => hidden.forEach(p => notes.flush(p.guestId, p.day))}>Retry</button>
      )}
    </div>
  );
};
