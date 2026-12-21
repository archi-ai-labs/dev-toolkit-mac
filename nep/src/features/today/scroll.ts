import type { Id } from '../../domain/types';

// DOM lookups and positioned scrolling for the timeline. Rows carry data-habit-id / data-entry-id /
// data-now so the screen can find them without keeping a ref per row.

function findByData(root: ParentNode, attr: 'habitId' | 'entryId', id: Id): HTMLElement | null {
  const selector = attr === 'habitId' ? '[data-habit-id]' : '[data-entry-id]';
  for (const el of root.querySelectorAll<HTMLElement>(selector)) {
    // Compare in JS instead of building an attribute selector: ids are not guaranteed to be selector-safe.
    if (el.dataset[attr] === id) return el;
  }
  return null;
}

export const findHabitEl = (root: ParentNode, id: Id) => findByData(root, 'habitId', id);
export const findEntryEl = (root: ParentNode, id: Id) => findByData(root, 'entryId', id);
export const findNowEl = (root: ParentNode) => root.querySelector<HTMLElement>('[data-now]');

/** Scrolls so that the top of `el` sits at `fraction` of the viewport height. A temporary
 *  scroll-margin lets scrollIntoView do the maths for whichever ancestor actually scrolls. */
export function scrollToFraction(el: HTMLElement, fraction: number, smooth: boolean): void {
  if (typeof el.scrollIntoView !== 'function') return; // jsdom
  const previous = el.style.scrollMarginTop;
  el.style.scrollMarginTop = `${Math.round(fraction * 100)}dvh`;
  el.scrollIntoView({ block: 'start', behavior: smooth ? 'smooth' : 'auto' });
  // The target position is resolved when scrollIntoView is called, so restoring is safe even mid-scroll.
  el.style.scrollMarginTop = previous;
}

/** The check button inside a habit row (CheckControl renders it; the row wraps it in [data-check]). */
export function checkButtonOf(row: HTMLElement): HTMLElement | null {
  return row.querySelector<HTMLElement>('[data-check] button');
}

/** The AvoidControl button inside an entry row in plan mode (the row wraps it in [data-avoid-slot]). */
export function avoidButtonOf(row: HTMLElement): HTMLElement | null {
  return row.querySelector<HTMLElement>('[data-avoid-slot] button');
}
