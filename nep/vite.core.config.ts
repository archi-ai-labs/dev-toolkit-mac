import { defineConfig } from 'vite';

// Builds Nếp's domain alone, for Dev Buddy: one IIFE file that sets globalThis.NepCore
// (src/core/nepCore.ts). No React, no DOM, no network. Run with `npm run build:core`.
// The output is committed next to the Swift that loads it, so building Dev Buddy needs no npm.
export default defineConfig({
  publicDir: false,
  build: {
    outDir: '../devtools/macos/Habits',
    emptyOutDir: false,
    target: 'es2022',
    minify: false,
    sourcemap: false,
    lib: {
      entry: 'src/core/nepCore.ts',
      name: 'NepCore',
      formats: ['iife'],
      fileName: () => 'habit-core.js',
    },
  },
});
