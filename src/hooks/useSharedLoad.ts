import { useCallback, useRef, useState } from 'react';

export type LoadState = 'loading' | 'in' | 'unread';

/**
 * Lists that several parts of a page need: read once, shared by all who ask,
 * and how that stands (571: a page no longer waits for the lists of its forms).
 * `load` answers whether it worked; one that did not is done again for the next
 * who asks. A form offers, prices and saves nothing until its lists are 'in'
 * (WaitingForLists stands in their place).
 */
export function useSharedLoad(load: () => Promise<boolean>): [need: () => Promise<boolean>, state: LoadState] {
  const [state, setState] = useState<LoadState>('loading');
  const loadRef = useRef(load);
  const going = useRef<Promise<boolean> | null>(null);
  const need = useCallback(() => (going.current ??= (async () => {
    setState('loading');
    const ok = await loadRef.current();
    if (!ok) going.current = null;
    setState(ok ? 'in' : 'unread');
    return ok;
  })()), []);
  return [need, state];
}
