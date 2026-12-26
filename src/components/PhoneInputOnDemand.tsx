import React from 'react';
import { onDemand } from '../lib/onDemand';
import { partOnDemand } from './partOnDemand';

/**
 * The phone field of a form that opens on a press (571). The phone rules of every
 * country come with the field, so its file is not part of the page's. A page that
 * shows a phone field from the start uses PhoneInput itself.
 */
export const phoneField = onDemand(() => import('./PhoneInput'));

export default partOnDemand(phoneField,
  'The phone field could not be loaded. Check the connection and try again. If it still fails, copy what you have typed and reload the page.',
  ({ id, value }, missing) => missing ?? (
    <div className="phone-input">
      <select className="input" aria-label="Country calling code" disabled />
      <input id={id} className="input" type="tel" placeholder="Phone number" value={value} disabled readOnly />
    </div>
  ));
