import { useCallback, useEffect, useLayoutEffect, useRef } from 'react';

/** True when the element that had focus is gone and focus fell back to <body>. */
export function focusLost(): boolean {
  const active = document.activeElement;
  return !active || active === document.body || !active.isConnected;
}

/** For a control that removes itself (a state change swaps the buttons, a block disappears): call
 *  the returned `arm()` with the change, and once the render for the next `key` is on screen, focus
 *  moves to `target()` if the pressed control took focus with it. Focus the user or the toast has
 *  already placed somewhere stays there. */
export function useFocusWhenLost(key: unknown, target: () => HTMLElement | null | undefined): () => void {
  const armed = useRef(false);
  const latest = useRef(target);
  useLayoutEffect(() => {
    latest.current = target;
  });
  useEffect(() => {
    if (!armed.current) return;
    armed.current = false;
    if (focusLost()) latest.current()?.focus({ preventScroll: true });
  }, [key]);
  return useCallback(() => {
    armed.current = true;
  }, []);
}
