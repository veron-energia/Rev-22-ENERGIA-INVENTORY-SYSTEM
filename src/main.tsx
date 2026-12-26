import React from 'react';
import ReactDOM from 'react-dom/client';
import App, { preloadPage } from './App';
import { reloadOnStaleChunks } from './lib/staleChunks';
import { holdsSignIn } from './lib/startUp';
import './styles/globals.css';

// After a deploy, a page file of the old build is gone: reload once to pick
// up the new build instead of showing an error (ADMIN-AUTH-8).
reloadOnStaleChunks();

// The page's own file and the account are asked for at the same time (571).
preloadPage(window.location.pathname, holdsSignIn());

ReactDOM.createRoot(document.getElementById('root')!).render(
  <React.StrictMode>
    <App />
  </React.StrictMode>
);
