import React, { useCallback, useEffect, useRef, useState } from 'react';
import { X } from 'lucide-react';
import { supabase } from '../../lib/supabase';

/*
 * 561: the tickets of an event with paid entry, on the invoice form.
 *   Standard    once per person, for any or all of the days: each person has
 *               their own days, and a phone (or a customer record) so that
 *               nobody is sold it twice. FOC on it lets everyone on its line
 *               in free (the Owner, 22 Dec 2026).
 *   VIP upgrade for someone whose Standard ticket is paid: chosen from the
 *               event's Standard guests, never typed. Only for staff with
 *               access to the event: nobody else is offered it or shown them.
 *   VIP         the full ticket, named like any other. Someone let in free
 *               pays this full price.
 * The database decides every sale; what is checked here only saves a refusal.
 */

export type EntryTicketKind = 'standard' | 'upgrade' | 'vip';

// A person on an event ticket. guest_id keeps a saved person (and their
// check-ins) when the invoice is corrected.
export interface TicketPerson {
  guest_id?: string; name: string; phone?: string; customer_id?: string;
  /** The name their customer record came with: another person's name typed over it lets the record go (561). */
  linked_as?: string;
  /** Standard: the days this person comes. */
  days?: string[];
  /** VIP upgrade: the guest record of their Standard ticket, and its invoice. */
  upgrade_of?: string; standard_no?: string;
  /** A saved Standard ticket's person: the invoice of the upgrade they are VIP by now. */
  upgraded_by?: string;
}

const words = (s: string) => s.toLowerCase().split(/[^\p{L}\p{N}]+/u).filter(Boolean);
const sameWord = (a: string, b: string) => a === b || (Math.min(a.length, b.length) >= 3 && (a.startsWith(b) || b.startsWith(a)));
/** Whether the customer record a person came with still fits the name ("Lim Mei Ann" and "Anne Lim" fit Ann Lim, "Ben Lim" does not). */
export function linkStands(p: TicketPerson): boolean {
  if (!p.customer_id) return false;
  if (!p.linked_as) return true;
  const a = words(p.name), b = words(p.linked_as);
  const [few, many] = a.length <= b.length ? [a, b] : [b, a];
  return few.length > 0 && few.every(w => many.some(m => sameWord(w, m)));
}

/**
 * What a person on a paid-entry ticket sends beside their name and phone. A
 * saved person's days go only when they were changed here, so a correction of
 * something else never puts back days changed on the Guests page meanwhile.
 */
export function entryPerson(p: TicketPerson, kind: EntryTicketKind | null | undefined, saved?: TicketPerson): Record<string, unknown> {
  if (!kind) return {};
  const link = { customer_id: linkStands(p) ? p.customer_id : null };
  if (kind === 'upgrade') return p.upgrade_of ? { customer_id: p.customer_id || null, upgrade_of: p.upgrade_of } : link;
  if (kind !== 'standard' || !p.days || p.upgraded_by) return p.upgraded_by ? {} : link;
  const days = [...p.days].sort();
  return saved?.days && [...saved.days].sort().join() === days.join() ? link : { ...link, days };
}

/** What a paid-entry ticket line still needs, or null. Names are asked for every ticket already. */
export function entryLineProblem(kind: EntryTicketKind | null | undefined, people: TicketPerson[]): string | null {
  if (kind === 'upgrade') return people.length === 0 ? 'choose who is upgraded to VIP.' : null;
  if (kind !== 'standard') return null;
  for (const p of people) {
    if (p.upgraded_by) continue;
    const who = p.name.trim();
    if (who && !p.phone?.trim() && !linkStands(p)) return `give a phone number for ${who} (a family can share one).`;
    if (who && !p.days?.length) return `tick the day(s) ${who} is coming.`;
  }
  return null;
}

/** The people on a line whose ticket was changed: an upgrade's are chosen, anyone else's are typed. */
export function peopleForTicket(people: TicketPerson[], from: EntryTicketKind | null | undefined, to: EntryTicketKind | null | undefined,
  first: () => TicketPerson): TicketPerson[] {
  if ((from === 'upgrade') === (to === 'upgrade') || people.some(p => p.guest_id)) return people;
  return to === 'upgrade' ? [] : [first()];
}

const muted: React.CSSProperties = { fontSize: 12, color: 'var(--text-muted)' };

/** What the chosen ticket is, under its name on the form. canUpgrade: whether the event's VIP upgrade is offered here. */
export const EntryTicketNote: React.FC<{ kind: EntryTicketKind | null | undefined; days: string; count: number; canUpgrade: boolean }> = ({ kind, days, count, canUpgrade }) => (
  <div style={{ ...muted, marginBottom: 6 }} data-entry-note={kind ?? ''}>
    {kind === 'standard' ? <>Once per person, for any or all of the {count} days. Tick the days each person comes; they can be changed later on
        the event&apos;s Guests page, at no charge. No discount on this ticket; to let someone in free, choose FOC as the discount, with a reason. FOC is for everyone on the line.</>
      : kind === 'upgrade' ? <>VIP on all {count} days, for someone whose Standard ticket is paid. No discount on this ticket.</>
      : <>Covers {days}.{kind === 'vip' && (canUpgrade ? ' For someone with a paid Standard ticket, choose the VIP upgrade instead. Someone let in free (FOC) pays this full price.'
          : ' Someone with a Standard ticket is made VIP by staff with access to this event.')}</>}
  </div>
);

/** The days one person on a Standard ticket comes. */
export const PersonDays: React.FC<{
  person: TicketPerson; label: string; days: string[]; dayName: (d: string) => string; onChange: (days: string[]) => void;
}> = ({ person, label, days, dayName, onChange }) => (
  person.upgraded_by
    ? <div style={{ ...muted, margin: '0 0 8px 24px' }} data-person-vip>VIP now, by the upgrade on {person.upgraded_by}. Change that invoice first.</div>
    : (
      <div style={{ display: 'flex', gap: '4px 12px', flexWrap: 'wrap', margin: '0 0 8px 24px' }} role="group" aria-label={`${label} days`} data-person-days>
        {days.map(d => {
          const on = (person.days ?? []).includes(d);
          return (
            <label key={d} style={{ display: 'flex', alignItems: 'center', gap: 5, fontSize: 12.5, whiteSpace: 'nowrap', marginBottom: 0 }}>
              <input type="checkbox" style={{ width: 'auto' }} checked={on} aria-label={`${label} ${dayName(d)}`}
                onChange={e => onChange(e.target.checked ? [...(person.days ?? []), d].sort() : (person.days ?? []).filter(x => x !== d))} />
              {dayName(d)}
            </label>
          );
        })}
      </div>
    )
);

interface StandardGuest { guest_id: string; name: string; phone: string | null; customer_id: string | null; invoice_no: string | null; problem: string | null }
const SEARCH_WAIT_MS = 300;
/** The database's code for "not for this person": here, staff without access to the event. */
const NO_ACCESS = '42501';

/**
 * The people on a VIP upgrade: chosen from the event's Standard guests, the
 * invoice customer's own first. Staff without access to the event see who is
 * on an upgrade of their own store's invoice, and who can change it.
 */
export const UpgradeGuests: React.FC<{
  eventId: string;
  customerId: string | null;
  people: TicketPerson[];
  /** Standard guests chosen on the invoice's other lines. */
  elsewhere: string[];
  onChange: (next: TicketPerson[]) => void;
  /** The form's last refusal: the list is read again when it changes. */
  readAgain?: string | null;
}> = ({ eventId, customerId, people, elsewhere, onChange, readAgain }) => {
  const [typed, setTyped] = useState('');
  const [rows, setRows] = useState<StandardGuest[] | null>(null);
  const [more, setMore] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [denied, setDenied] = useState<string | null>(null);
  const seq = useRef(0);
  const load = useCallback(async (search: string) => {
    const mine = ++seq.current;
    const { data, error } = await supabase.rpc('event_standard_guests',
      { p_event_id: eventId, p_customer_id: customerId, p_search: search.trim() || null });
    if (mine !== seq.current) return;
    if (error?.code === NO_ACCESS) { setDenied(error.message); setRows(null); return; }
    if (error) { setErr(error.message); return; }
    const d = data as { guests?: unknown; more?: unknown } | null;
    setErr(null); setDenied(null); setMore(d?.more === true);
    setRows((Array.isArray(d?.guests) ? d.guests as StandardGuest[] : []));
  }, [eventId, customerId]);
  useEffect(() => {
    const t = window.setTimeout(() => void load(typed), typed ? SEARCH_WAIT_MS : 0);
    return () => window.clearTimeout(t);
  }, [typed, load, readAgain]);

  const taken = new Set([...people.map(p => p.upgrade_of), ...elsewhere]);
  const open = (rows ?? []).filter(r => !taken.has(r.guest_id));
  const choose = (r: StandardGuest) => {
    onChange([...people, { name: r.name, phone: r.phone ?? '', customer_id: r.customer_id ?? undefined, upgrade_of: r.guest_id, standard_no: r.invoice_no ?? undefined }]);
    setTyped('');
  };
  return (
    <div data-upgrade-guests>
      <div style={{ fontSize: 12, fontWeight: 700, marginBottom: 4 }}>
        {people.length > 0 ? `${people.length} ${people.length === 1 ? 'person' : 'people'} upgraded to VIP` : !denied && 'Choose who is upgraded'}
      </div>
      {people.map((p, k) => (
        <div key={p.guest_id ?? p.upgrade_of ?? k} style={{ display: 'flex', gap: 6, marginBottom: 4, alignItems: 'center', fontSize: 13 }} data-upgrade-person>
          <span style={{ width: 18, fontSize: 11.5, color: 'var(--text-muted)' }}>{k + 1}.</span>
          <span style={{ flex: 1, minWidth: 0, overflowWrap: 'anywhere' }}>
            <strong>{p.name}</strong>
            <span style={muted}>{p.phone ? ` · ${p.phone}` : ''}{p.standard_no ? ` · Standard ${p.standard_no}` : ''}</span>
          </span>
          {!denied && <button type="button" className="btn btn-secondary btn-sm btn-icon" title="Remove this person" aria-label={`Remove ${p.name}`}
            onClick={() => onChange(people.filter((_, m) => m !== k))}><X size={13} /></button>}
        </div>
      ))}
      {denied ? <div className="alert alert-warning" style={{ fontSize: 12, padding: '6px 9px' }} data-upgrade-denied>{denied}</div> : (<>
      <input type="text" value={typed} onChange={e => setTyped(e.target.value)} aria-label="Find a Standard guest"
        placeholder="Find a Standard guest: name, phone or invoice no." style={{ marginTop: 4 }} />
      <div style={{ maxHeight: 190, overflowY: 'auto', marginTop: 4, border: '1px solid var(--border)', borderRadius: 8 }} role="list" aria-label="Standard guests">
        {err ? <div style={{ padding: '7px 10px', fontSize: 12, color: 'var(--danger)' }} role="alert">Could not load the Standard guests. {err}{' '}
            <button type="button" className="btn btn-secondary btn-sm" onClick={() => void load(typed)}>Retry</button></div>
          : rows === null ? <div style={{ padding: '7px 10px', ...muted }}>Loading…</div>
          : open.length === 0 ? (
            <div style={{ padding: '7px 10px', ...muted }}>
              {typed.trim() ? 'No Standard ticket matches.' : people.length ? 'Nobody else to upgrade.' : 'No Standard ticket found. Without one, sell the full VIP ticket.'}
            </div>
          ) : open.map(r => (
            <div key={r.guest_id} role="listitem">
              <button type="button" disabled={!!r.problem} onClick={() => choose(r)} data-standard-guest={r.guest_id}
                style={{ display: 'block', width: '100%', textAlign: 'left', padding: '7px 10px', border: 0, borderBottom: '1px solid var(--border)',
                  background: 'transparent', font: 'inherit', fontSize: 12.5, color: 'var(--text)', cursor: r.problem ? 'not-allowed' : 'pointer' }}>
                <strong style={{ opacity: r.problem ? 0.6 : 1 }}>{r.name}</strong>
                <span style={muted}>{r.phone ? ` · ${r.phone}` : ''}{r.invoice_no ? ` · ${r.invoice_no}` : ''}</span>
                {r.problem && <div style={{ fontSize: 11.5, color: 'var(--danger)' }}>{r.problem}</div>}
              </button>
            </div>
          ))}
        {!err && more && <div style={{ padding: '7px 10px', ...muted }}>There are more: type a name, phone or invoice no.</div>}
      </div>
      </>)}
    </div>
  );
};
