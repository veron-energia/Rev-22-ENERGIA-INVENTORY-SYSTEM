import { onDemand } from '../../lib/onDemand';
import { windowOnDemand } from '../partOnDemand';
import './quick-customer.css';   // with the page, so that only the window's code can be missing

/** The Add a customer window, with its phone field, fetched apart from the page (571). It opens over a half-written invoice. */
export const quickCustomer = onDemand(() => import('./QuickCustomerModal'));
export const QuickCustomerModal = windowOnDemand(quickCustomer, 'Add a customer',
  'This window could not be loaded. Your invoice stays as it is. Try again, or add the customer on the Customers page in another tab and then pick them here.');
