import { useEffect, useState, type RefObject } from 'react';
import type { AppData, DateKey, Id } from '../../domain/types';
import { findNowEl } from './scroll';

// The top of Ngày (SPEC §4 T1 "Waiting tray", "Jump pill"): what waits in the tray, and which parts of
// the floating pill show. Pure apart from useWhere, so the pill's rules are testable without
// IntersectionObserver.

export type Where = 'in' | 'above' | 'below';

/** How an element is watched: `find` picks it inside the ref's element (default: the element itself),
 *  `margin` is the band it must reach to count as in view, and `initial` holds until the first report,
 *  and for good without IntersectionObserver (jsdom). Module-level constants, so the watch is stable. */
export interface Watch {
  find?: (root: HTMLElement) => HTMLElement | null;
  margin: string;
  initial: Where;
}

/** Clear of the pill at the top and the tab bar below. */
const IN_VIEW_MARGIN = '-72px 0px -96px 0px';

export const WATCH_TRAY: Watch = { margin: IN_VIEW_MARGIN, initial: 'in' };
/** The header's "Bây giờ" sits in the top 72px: with the pill's band it would always count as gone,
 *  and the pill would show its own "Bây giờ" at the top of the page. */
export const WATCH_CHIP: Watch = { margin: '0px 0px -96px 0px', initial: 'in' };
/** Off screen until told otherwise, so a tap on Ngày's tab in jsdom goes to the now line. */
export const WATCH_NOW: Watch = { find: findNowEl, margin: IN_VIEW_MARGIN, initial: 'below' };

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

/** Which parts of the pill show. `up` ("↑ 5", back to the tray): the tray is scrolled past and
 *  something waits; a tray still below the fold (a tall header, at the top of the page) is not up
 *  there. `now` ("Bây giờ 13:11", with the way its arrow points): there is a now line, neither it nor
 *  the header's chip is in view, so the two never show at once, and no jump is on its way: a smooth
 *  jump leaves the chip's band long before it reaches the now line's, and the part would show for
 *  most of the trip only to drop on arrival. */
export function quickNav(s: {
  trayAbove: boolean;
  nowWhere: Where;
  chipIn: boolean;
  waiting: number;
  hasNow: boolean;
  jumping: boolean;
}): { up: boolean; now: 'up' | 'down' | undefined } {
  const now =
    s.hasNow && !s.jumping && !s.chipIn && s.nowWhere !== 'in' ? (s.nowWhere === 'above' ? 'up' : 'down') : undefined;
  return { up: s.trayAbove && s.waiting > 0, now };
}

/** The number on "↑": the storage warning, each unlogged day and the draft count one each. The demo
 *  card only says where the user is, so it counts nothing. */
export function waitingCount(s: {
  storage: boolean;
  away: boolean;
  backfillRows: number;
  reminder?: boolean;
  draft: boolean;
}): number {
  return (s.storage ? 1 : 0) + (s.away ? 1 : 0) + s.backfillRows + (s.reminder ? 1 : 0) + (s.draft ? 1 : 0);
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
