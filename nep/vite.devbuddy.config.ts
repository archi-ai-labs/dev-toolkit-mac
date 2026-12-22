import react from '@vitejs/plugin-react';
import { fileURLToPath } from 'node:url';
import { defineConfig } from 'vite';
import { cspPlugin } from './build/csp.ts';

// Nếp's screens for Dev Buddy's Habits tab: the same app without the PWA (no service worker, no manifest),
// written next to the Swift that serves it (devtools/macos/Habits/ui), and committed so building Dev Buddy needs no npm.
// The page keeps its data through the app (src/platform/host.ts). Run with `npm run build:devbuddy`.
export default defineConfig({
  base: './',
  publicDir: false,
  plugins: [react(), cspPlugin()],
  resolve: {
    alias: { 'virtual:pwa-register': fileURLToPath(new URL('./src/platform/pwaStub.ts', import.meta.url)) },
  },
  build: {
    outDir: '../devtools/macos/Habits/ui',
    emptyOutDir: true,
    target: 'safari18',
    sourcemap: false,
    // One page, loaded from the app's own files: splitting it would save nothing.
    chunkSizeWarningLimit: 1200,
  },
});
