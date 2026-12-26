import React, { useEffect, useState } from 'react';
import { PART_NOT_LOADED, type OnDemand } from '../lib/onDemand';
import { Modal } from './ui';

/**
 * A component in a file of its own (571, lib/onDemand), used like any other: drawn
 * at once when its file is here. Until then `draw` stands in its place: `missing` is
 * null while the file is on its way, and `words` with Try again when it cannot be
 * had. Nothing around it is lost.
 */
export function partOnDemand<P extends object>(part: OnDemand<{ default: React.ComponentType<P> }>, words: string,
  draw: (props: P, missing: React.ReactNode) => React.ReactNode): React.FC<P> {
  return function PartOnDemand(props) {
    const [file, setFile] = useState<'here' | 'coming' | 'missing'>(part.ready ? 'here' : 'coming');
    useEffect(() => {
      if (file !== 'coming') return undefined;
      let wanted = true;
      const now = (how: 'here' | 'missing') => () => { if (wanted) setFile(how); };
      part.load().then(now('here'), now('missing'));
      return () => { wanted = false; };
    }, [file]);
    if (part.ready) return <part.ready.default {...props} />;
    return <>{draw(props, file !== 'missing' ? null : (
      <div className="alert alert-danger" role="alert" style={{ marginBottom: 0, display: 'flex', gap: 12, alignItems: 'center', flexWrap: 'wrap' }}>
        <div>{words}</div>
        <button type="button" className="btn btn-secondary btn-sm" onClick={() => setFile('coming')}>Try again</button>
      </div>
    ))}</>;
  };
}

/** The same for a window: it is there at the press, and shows what it holds once its file is here. */
export const windowOnDemand = <P extends { onClose: () => void }>(part: OnDemand<{ default: React.ComponentType<P> }>, title: string,
  words = PART_NOT_LOADED) => partOnDemand<P>(part, words, ({ onClose }, missing) => (
  <Modal title={title} onClose={onClose}>
    {missing ?? <p role="status" style={{ margin: 0, color: 'var(--text-muted)' }}>Loading…</p>}
  </Modal>
));
