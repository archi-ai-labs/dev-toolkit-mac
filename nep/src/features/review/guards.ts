import { paths } from '../../app/routes';
import { vi } from '../../copy/vi';
import { canOpenReview, isMondayKey, reviewWeek } from '../../domain/review';
import type { AppData, DateKey } from '../../domain/types';

// Mount-time guards for the review routes (SPEC §14.2 route table). Pure: each says where to go
// instead. Checked once when the screen mounts (the unknownAtOpen pattern), and every redirect
// replaces the history entry.

/** A route's :week is a Monday DateKey. */
export const isWeekKey = (s: string): s is DateKey => isMondayKey(s);

/** #/review always redirects: to the current review week when it can open, else to Bản thân with
 *  the notYet toast. */
export function reviewIndexRedirect(data: AppData, today: DateKey): { to: string; toast?: string } {
  const week = reviewWeek(today);
  return canOpenReview(data, week, today) ? { to: paths.reviewWeek(week) } : { to: paths.identities, toast: vi.review.notYet };
}

/** #/review/:week: not a Monday DateKey, or !canOpenReview -> Bản thân (no toast). null: R1 may show. */
export function reviewWeekGuard(data: AppData, week: string, today: DateKey): string | null {
  return isWeekKey(week) && canOpenReview(data, week, today) ? null : paths.identities;
}
