import React from 'react';
import type { LoadState } from '../hooks/useSharedLoad';

/** Stands where a form offers and prices things until the lists behind it are in: never half of them. */
export const WaitingForLists: React.FC<{ state: LoadState; what: string; retry: () => void }> = ({ state, what, retry }) => (
  state === 'unread'
    ? <div className="alert alert-warning" role="alert" data-testid="lists-unread" style={{ marginBottom: 0, display: 'flex', gap: 12, alignItems: 'center', flexWrap: 'wrap' }}>
        <div>The {what} could not be read.</div>
        <button type="button" className="btn btn-secondary btn-sm" onClick={retry}>Try again</button>
      </div>
    : <p role="status" data-testid="lists-loading" style={{ margin: 0, fontSize: 13, color: 'var(--text-muted)' }}>Loading {what}…</p>
);
