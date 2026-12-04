// Where the Approve & Dispatch window first takes each line's units from, and which units are set to
// come from somewhere other than the transfer's own "from" place.
//
// The owner, 4 Dec 2026: a store-to-store transfer from Energia Rev 22 (Adelphi) to the Van on 24 Nov
// took its one Singlet off Warehouse 0906 (Goods), though it came off the Adelphi shelf. The window filled
// each line from the place with the most stock (43 at the warehouse, 5 at Adelphi) and showed "1 of 1
// allocated", so nothing looked wrong. Now the transfer's "from" place is used first; another place only
// covers what it cannot, the one with the most available first; and the window says so whenever a line is
// set to come from anywhere else. The approver can still choose any place: the server is unchanged (each
// line is sent from its own allocation, 159/421).

import type { LocationType } from '../../types';

export interface SourceStock { source_type: LocationType; source_id: string; available: number }
export interface FromPlace { type: LocationType | null | undefined; id: string | null | undefined }

export const sourceKey = (type: LocationType, id: string) => `${type}:${id}`;

export const isFromPlace = (src: Pick<SourceStock, 'source_type' | 'source_id'>, from?: FromPlace | null) =>
  !!from?.type && !!from.id && src.source_type === from.type && src.source_id === from.id;

/**
 * The first fill of one line: as much as the "from" place has available, then the rest from the other
 * places, the one with the most available first. A transfer with no "from" place (a request the approver
 * sources) starts from the place with the most available, as before.
 */
export function seedSourceAllocation(quantity: number, sources: SourceStock[], from?: FromPlace | null): Record<string, number> {
  let left = Math.max(0, Math.floor(quantity));
  const next: Record<string, number> = {};
  const ordered = [...sources].sort((a, b) => Number(isFromPlace(b, from)) - Number(isFromPlace(a, from)) || b.available - a.available);
  for (const src of ordered) {
    if (left <= 0) break;
    const take = Math.min(left, Math.max(0, Math.floor(src.available)));
    if (take > 0) {
      next[sourceKey(src.source_type, src.source_id)] = take;
      left -= take;
    }
  }
  return next;
}

/** The places other than the "from" place a line is set to take units from, with how many (none when there is no "from" place). */
export function unitsFromElsewhere(alloc: Record<string, number> | undefined, from?: FromPlace | null): [string, number][] {
  if (!from?.type || !from.id) return [];
  const own = sourceKey(from.type, from.id);
  return Object.entries(alloc ?? {})
    .filter(([key, q]) => key !== own && Number(q) > 0)
    .map(([key, q]): [string, number] => [key, Number(q)]);
}

/** "1 comes from Warehouse A", "2 come from Warehouse A and 1 from Store B", "… , … and …". */
export function describeElsewhere(parts: { quantity: number; name: string }[]): string {
  const said = parts.map((p, i) => (i === 0 ? `${p.quantity} ${p.quantity === 1 ? 'comes' : 'come'} from ${p.name}` : `${p.quantity} from ${p.name}`));
  return said.length <= 1 ? (said[0] ?? '') : `${said.slice(0, -1).join(', ')} and ${said[said.length - 1]}`;
}
