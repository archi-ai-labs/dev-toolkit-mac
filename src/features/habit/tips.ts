import type { FourLaws } from '../../domain/types';

/** The four levers and the motive: the five tips of Mẹo cho dễ làm. */
export const TIP_COUNT = 5;

/** Tips with a value, as the progress bar on Mẹo cho dễ làm and its item on the main page count them. */
export function tipsInUse(laws: FourLaws): number {
  return [laws.obvious, laws.attractive, laws.easy, laws.satisfying, laws.motive].filter((v) => v !== undefined).length;
}
