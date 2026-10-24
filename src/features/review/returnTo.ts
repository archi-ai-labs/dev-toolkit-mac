import { navState } from '../../app/routes';

// Where R1 was when it pushed another screen (SPEC §14.2 "Pushes from R1"). R1 unmounts under a
// pushed screen, so before the push it writes its scroll offset and the row that opened it into its own
// history entry (a replace); when back mounts it again, it scrolls there and focuses that row.

/** Opens `path` over R1. `returnKey` names the control that opened it (its returnAttr). */
export type OpenFromReview = (path: string, returnKey: string) => void;

const ATTR = 'data-review-return';

/** Marks the element holding the control a push from R1 returns focus to. */
export const returnAttr = (key: string) => ({ [ATTR]: key });

/** The first button or link inside the element marked `key`. Keys hold ids, which are not guaranteed
 *  to be selector-safe, so they are compared in JS. */
export function findReturn(root: ParentNode | null, key: string): HTMLElement | null {
  if (!root) return null;
  for (const el of root.querySelectorAll<HTMLElement>(`[${ATTR}]`)) {
    if (el.getAttribute(ATTR) === key) return el.querySelector<HTMLElement>('button, a[href]') ?? null;
  }
  return null;
}

export interface ReviewReturn {
  scroll: number | null;
  focus: string | null;
}

/** What the current history entry says about a return to R1 (nothing on a first open). */
export function readReturn(): ReviewReturn {
  const s = navState();
  return {
    scroll: typeof s.reviewScroll === 'number' && Number.isFinite(s.reviewScroll) ? s.reviewScroll : null,
    focus: typeof s.reviewFocus === 'string' ? s.reviewFocus : null,
  };
}

/** The page scrolls on the document (AppShell resets it on each new full screen). */
export const scrollOffset = (): number => document.scrollingElement?.scrollTop ?? 0;

export function scrollToOffset(top: number): void {
  const root = document.scrollingElement;
  if (root) root.scrollTop = top;
}
