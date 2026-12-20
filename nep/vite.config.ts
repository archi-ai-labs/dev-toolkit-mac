/// <reference types="vitest/config" />
import react from '@vitejs/plugin-react';
import { defineConfig } from 'vite';
import { VitePWA } from 'vite-plugin-pwa';
import { cspPlugin } from './build/csp.ts';
import { guardOpenInEditor } from './build/devGuards.ts';

// Product name and colours: src/config.ts APP_NAME and SPEC §9 tokens. They are repeated here
// because the config is type-checked on its own (tsconfig.node.json) and cannot import app code.
const APP_NAME = 'Nếp';
const COLOR_PAPER = '#F6F4FA';
const COLOR_VIOLET = '#5A3CB4';

export default defineConfig({
  base: './',
  plugins: [
    react(),
    VitePWA({
      // 'prompt': a new version waits for "Tải lại", so it never reloads in the middle of the wizard.
      registerType: 'prompt',
      // Registered from src/platform/device.ts, and only when not running natively.
      injectRegister: false,
      // public/ (icon.svg, the PNG icons) is already precached by globPatterns below; listing it
      // again through includeAssets or the manifest icons would precache every file twice.
      includeAssets: [],
      includeManifestIcons: false,
      manifest: {
        id: './',
        name: APP_NAME,
        short_name: APP_NAME,
        lang: 'vi',
        dir: 'ltr',
        start_url: './',
        scope: './',
        display: 'standalone',
        orientation: 'portrait',
        background_color: COLOR_PAPER,
        theme_color: COLOR_VIOLET,
        icons: [
          { src: 'pwa-192x192.png', sizes: '192x192', type: 'image/png' },
          { src: 'pwa-512x512.png', sizes: '512x512', type: 'image/png' },
          { src: 'maskable-icon-512x512.png', sizes: '512x512', type: 'image/png', purpose: 'maskable' },
        ],
      },
      workbox: {
        // Only the latin and vietnamese font subsets are precached; the app makes no network requests.
        // The plugin adds manifest.webmanifest itself.
        globPatterns: ['**/*.{js,css,html,svg,png}', '**/*-{latin,vietnamese}-*.woff2'],
        cleanupOutdatedCaches: true,
        navigateFallback: 'index.html',
      },
      devOptions: { enabled: false },
    }),
    // After VitePWA: the policy must hash the final HTML (build/csp.ts).
    cspPlugin(),
    guardOpenInEditor(),
  ],
  // No server.host: dev and preview listen on localhost only, and preview.host falls back to
  // server.host. The phone on Wi-Fi uses `npm run dev:lan` (README).
  test: {
    projects: [
      {
        extends: true,
        test: {
          name: 'domain',
          environment: 'node',
          include: ['src/domain/**/*.test.ts', 'src/core/**/*.test.ts', 'src/copy/**/*.test.ts', 'build/**/*.test.ts'],
        },
      },
      {
        extends: true,
        test: {
          name: 'ui',
          environment: 'jsdom',
          include: ['src/**/*.test.tsx', 'src/store/**/*.test.ts', 'src/platform/**/*.test.ts'],
          setupFiles: ['src/test/setup.ts'],
          // Whole-app flows typing through userEvent take up to ~5.5s when the full suite runs in
          // parallel; the 5s default made them fail at random.
          testTimeout: 15_000,
        },
      },
    ],
  },
});
