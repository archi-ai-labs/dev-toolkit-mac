import { useEffect, useRef, type RefObject } from 'react';

/** When `open` goes from true to false (an inline editor closed), focus returns to the first button
 *  inside `target` (the "Sửa" / "Thêm" that opened it), else to `target` itself (tabIndex -1). */
export function useReturnFocus(open: boolean, target: RefObject<HTMLElement | null>) {
  const wasOpen = useRef(open);
  useEffect(() => {
    if (wasOpen.current && !open) {
      const el = target.current;
      (el?.querySelector<HTMLElement>('button') ?? el)?.focus({ preventScroll: true });
    }
    wasOpen.current = open;
  }, [open, target]);
}
