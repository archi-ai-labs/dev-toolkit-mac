import { useCallback } from 'react';
import { depthNow, paths, useNav } from '../../app/routes';
import type { DateKey } from '../../domain/types';

/** Every opener of R1 (the Ngày offer, the Bản thân top row and history rows): pushes
 *  #/review/:week with state { reviewBase: depthNow() }, the depth R1 hands to the re-run so that
 *  S3's Xong lands where R1 was opened (SPEC §14.2 History contract). */
export function useOpenReview(): (week: DateKey) => void {
  const { go } = useNav();
  return useCallback((week: DateKey) => go(paths.reviewWeek(week), { state: { reviewBase: depthNow() } }), [go]);
}
