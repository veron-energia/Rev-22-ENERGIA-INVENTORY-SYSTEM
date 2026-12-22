import React, { useCallback, useRef, useState } from 'react';
import { Ticket } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { EventEntry, EventRow, money, normalizeEventEntry } from './model';

/*
 * 561: an event with paid entry (the January 2027 seminar). A Standard ticket
 * is sold once per person on an invoice, for any or all of the days; VIP is the
 * full ticket, or an upgrade of a paid Standard ticket. Staff let someone in
 * free by making their Standard ticket FOC (the Owner, 22 Dec 2026), never by
 * adding a guest; the event's website still signs people up free, and those are
 * shown for staff to look at. The database keeps every rule; the pages only
 * show them. An event without paid entry, or a database without 561, is as before.
 */

export interface EventEntryRead {
  /** Null until read, for an event without paid entry, and in a database without 561. */
  entry: EventEntry | null;
  /** Why the last read failed. What was read before stays shown. */
  err: string | null;
  load: () => Promise<void>;
}

/** The event's paid entry, read when `load` is called. */
export function useEventEntry(eventId: string): EventEntryRead {
  const [entry, setEntry] = useState<EventEntry | null>(null);
  const [err, setErr] = useState<string | null>(null);
  // Each read is numbered, so an older answer never replaces a newer one.
  const seq = useRef(0);
  const none = useRef(false);
  const load = useCallback(async (): Promise<void> => {
    if (none.current) return;
    const mine = ++seq.current;
    const { data, error } = await supabase.rpc('event_entry', { p_event_id: eventId });
    if (mine !== seq.current) return;
    if (!error) { setEntry(normalizeEventEntry(data)); setErr(null); return; }
    if (error.code === 'PGRST202' || error.code === '42883') { none.current = true; setEntry(null); setErr(null); return; }
    setErr(error.message);
  }, [eventId]);
  return { entry, err, load };
}

/** The line in the event's heading: what entry costs. */
export const PaidEntryLine: React.FC<{ event: EventRow; entry: EventEntry | null }> = ({ event, entry }) => {
  if (!entry) return null;
  return (
    <div className="events-line" data-paid-entry>
      <Ticket size={14} />
      <div className="events-vip-places">
        <span>
          Standard {money(entry.standard_price)}, once per person for any or all of the {event.days.length} days.
          {entry.vip_price !== null && <> VIP {money(entry.vip_price)}, or {money(entry.upgrade_price)} more with a paid Standard ticket.</>}
        </span>
        <span className="events-sub">
          {entry.standard_on_sale
            ? 'Sold on an invoice: New Invoice, then Event ticket. To let someone in free, choose FOC on their Standard ticket there.'
            : 'The Standard ticket is off sale now.'}
        </span>
      </div>
    </div>
  );
};
