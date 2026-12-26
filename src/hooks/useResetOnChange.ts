import { useState } from 'react';

/**
 * Runs `reset` in the very render in which one of `asked` changed, before any
 * effect. A list goes back to page 1 this way when its search or a filter
 * changes: with an effect the old page of the new list was asked for first,
 * and thrown away.
 */
export function useResetOnChange(asked: readonly unknown[], reset: () => void) {
  const [last, setLast] = useState(asked);
  if (asked.some((v, i) => !Object.is(v, last[i]))) { setLast(asked); reset(); }
}
