import { useCallback, useRef } from 'react';
import { depthNow, navState, paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { recordScorecardRun } from '../../domain/commands';
import { isDomainError } from '../../domain/errors';
import { latestRun } from '../../domain/scorecardRuns';
import type { Id } from '../../domain/types';
import { apply } from '../../store/appStore';
import { showToast } from '../../store/uiStore';

// The re-run's history contract (SPEC §14.2): S1 and S2 sit above `rerunBase`, the depth of the screen
// the flow was opened from (Bản thân, or wherever R1 was opened). S2's finish pops back to that depth
// and pushes S3 there, so S3's Xong lands on the opener and never on R1, S1 or S2.

/** "Kể lại ngày bình thường" from Bản thân: pushes S1 with state { rerunBase: depthNow() }, the depth
 *  S3's Xong returns to (SPEC §14.2 History contract). R1 pushes S1 itself, carrying its reviewBase
 *  as the rerunBase. */
export function useStartRerun(): () => void {
  const { go } = useNav();
  return useCallback(() => go(paths.rerun, { state: { rerunBase: depthNow() } }), [go]);
}

/** The rerunBase carried in this history entry. undefined when S1 or S2 was opened by a deep link (a
 *  typed or bookmarked URL), which has no opener to return to. */
export function rerunBaseNow(): number | undefined {
  const base = navState().rerunBase;
  return typeof base === 'number' && Number.isInteger(base) && base >= 0 ? base : undefined;
}

/** S2's finish and "Giữ phần còn lại": records the run, then hands off to S3 at rerunBase. On a
 *  DomainError (nothing left to snapshot, a read-only tab) the failed toast shows and S2 stays.
 *  A second tap while the pop is in flight does nothing. */
export function useFinishRerun(): () => void {
  const { go, unwind } = useNav();
  const leaving = useRef(false);
  return useCallback(() => {
    if (leaving.current) return;
    let id: Id | undefined;
    try {
      // A same-day re-run replaces the latest run in place and keeps its id, so the id is read back.
      id = latestRun(apply(recordScorecardRun, {}))?.id;
    } catch (e) {
      if (!isDomainError(e)) throw e;
    }
    if (id === undefined) {
      showToast({ text: vi.scorecardRun.failed, tone: 'error' });
      return;
    }
    leaving.current = true;
    const runId = id;
    const base = rerunBaseNow();
    const show = (replace: boolean) =>
      go(paths.scorecardRun(runId), { replace, state: { fromRerun: true, rerunBase: base ?? 0 } });
    // Without a known opener, S3 takes the place of the first flow screen: its Xong then finds no
    // history and replaces itself with Bản thân, instead of landing back on S1.
    if (base === undefined) unwind(0, () => show(true));
    else unwind(base, () => show(false));
  }, [go, unwind]);
}
