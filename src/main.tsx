import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import './styles/tokens.css';
import './styles/base.css';
import './styles/fonts';
import { App } from './app/App';
import { applyTheme } from './platform/env';
import { readThemeHint } from './platform/kv';
import { initPersistence } from './store/persistence';

// index.html already set <html data-theme> from the hint; this also brings the browser / status-bar
// colour in line before the first paint, instead of after hydrate.
applyTheme(readThemeHint());

createRoot(document.getElementById('root') as HTMLElement).render(
  <StrictMode>
    <App />
  </StrictMode>,
);

void initPersistence();
