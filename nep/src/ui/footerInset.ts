// Height of the pinned footer on screen (0 when there is none). PinnedFooter reports it and the
// shell's toast reads it, so a toast never covers the footer's input or primary button.

const heights = new Map<symbol, number>();
const listeners = new Set<() => void>();
let current = 0;

/** `px` null: that footer is gone. */
export function reportFooterHeight(key: symbol, px: number | null): void {
  if (px === null) heights.delete(key);
  else heights.set(key, Math.max(0, Math.round(px)));
  const next = Math.max(0, ...heights.values());
  if (next === current) return;
  current = next;
  listeners.forEach((l) => l());
}

export function subscribeFooterHeight(listener: () => void): () => void {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

export const footerHeight = (): number => current;
