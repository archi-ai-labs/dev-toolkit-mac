import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import './styles/tokens.css';
import './styles/base.css';
import './styles/fonts';
import { App } from './app/App';
import { LANG } from './copy/lang';
import { applyTheme } from './platform/env';
import { hostKV, inDevBuddy, installHostHooks } from './platform/host';
import { readThemeHint } from './platform/kv';
import { initPersistence } from './store/persistence';

document.documentElement.lang = LANG;
// index.html already set <html data-theme> from the hint; this also brings the browser / status-bar
// colour in line before the first paint, instead of after hydrate.
applyTheme(readThemeHint());

createRoot(document.getElementById('root') as HTMLElement).render(
  <StrictMode>
    <App />
  </StrictMode>,
);

// Inside Dev Buddy the app keeps the data (platform/host.ts); in a browser, openKV() picks IndexedDB.
if (inDevBuddy()) installHostHooks();
void initPersistence(inDevBuddy() ? hostKV() : undefined);
