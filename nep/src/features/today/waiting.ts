import { useEffect, useState, type RefObject } from 'react';
import type { AppData, DateKey, Id } from '../../domain/types';
import { findNowEl } from './scroll';

// Ngày's side (SPEC §4 T1 "Waiting tray"): what waits in the tray, and where the now line is.

export type Where = 'in' | 'above' | 'below';

/** How an element is watched: `find` picks it inside the ref's element (default: the element itself),
 *  `margin` is the band it must reach to count as in view, and `initial` holds until the first report,
 *  and for good without IntersectionObserver (jsdom). Module-level constants, so the watch is stable. */
export interface Watch {
  find?: (root: HTMLElement) => HTMLElement | null;
  margin: string;
  initial: Where;
}

/** Clear of the page's header. Off screen until told otherwise, so a tap on Ngày's tab in jsdom goes to the
 *  now line. */
export const WATCH_NOW: Watch = { find: findNowEl, margin: '-60px 0px -24px 0px', initial: 'below' };

/** Where the watched element is against the viewport. `version` is whatever re-renders or remounts
 *  it, so it is watched again when that changes. */
export function useWhere(ref: RefObject<HTMLElement | null>, version: unknown, watch: Watch): Where {
  const [where, setWhere] = useState<Where>(watch.initial);
  const { find, margin } = watch;
  useEffect(() => {
    const root = ref.current;
    const el = root && find ? find(root) : root;
    if (!el || typeof IntersectionObserver === 'undefined') return;
    const observer = new IntersectionObserver(
      (entries) => {
        // Several crossings can queue up before the callback runs (a fling on a busy thread); the
        // last is where the element is now.
        const e = entries.at(-1);
        if (!e) return;
        if (e.isIntersecting) setWhere('in');
        else setWhere(e.boundingClientRect.top < (e.rootBounds?.top ?? 0) ? 'above' : 'below');
      },
      { rootMargin: margin },
    );
    observer.observe(el);
    return () => observer.disconnect();
  }, [ref, version, find, margin]);
  return where;
}

/** The backfill rows that can be shown: those whose habit is still in the data. */
export function backfillRows<T extends { habitId: Id; date: DateKey }>(
  pending: readonly T[],
  habits: AppData['habits'],
): T[] {
  return pending.filter((p) => habits[p.habitId] !== undefined);
}

/** After an answer on a card of the tray, taps are ignored this long: the next card or day takes the
 *  same place, and a double tap would answer it too. */
const ANSWER_GUARD_MS = 400;

/** A tap counts unless it comes within ANSWER_GUARD_MS of the last one that did (kept in `last`, one
 *  per tray, so an answer on the away card also guards the card that moves up into its place). */
export function countsAsTap(last: RefObject<number>): boolean {
  const now = Date.now();
  if (now - last.current < ANSWER_GUARD_MS) return false;
  last.current = now;
  return true;
}
