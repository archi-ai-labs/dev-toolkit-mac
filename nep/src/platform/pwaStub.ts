// Stands in for vite-plugin-pwa's virtual module in the Dev Buddy build (vite.devbuddy.config.ts), which has no
// service worker: device.ts never calls it there (isNative), but the import must still resolve.
export function registerSW(_options?: unknown): (reload?: boolean) => Promise<void> {
  return async () => {};
}
