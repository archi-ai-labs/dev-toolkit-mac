import { vi } from '../../copy/vi';
import { logAvoided } from '../../domain/breakCommands';
import { isDomainError } from '../../domain/errors';
import type { AppData, Id, PlanRow, Settings } from '../../domain/types';
import { tap } from '../../platform/device';
import { playCue } from '../../platform/sound';
import { apply, revertUndo } from '../../store/appStore';
import { showToast } from '../../store/uiStore';
import { atDailyCap, avoidToast, isDailyCapError } from './planLines';

const t = vi.breakPlan.row;

/** One more avoidance of a break plan, with its toast: the timeline's plan row and Hôm nay do the same. */
export function logAvoid(row: PlanRow, data: AppData, settings: Settings): void {
  if (atDailyCap(row)) {
    showToast({ text: t.cap, tone: 'info' });
    return;
  }
  // logAvoided appends exactly one event, so the new total is known before it runs.
  const text = avoidToast(row.total + 1, activeStatement(data, row.planId));
  try {
    apply(logAvoided, { planId: row.planId }, { undoLabel: text });
  } catch (e) {
    if (isDailyCapError(e)) showToast({ text: t.cap, tone: 'info' });
    else if (!isDomainError(e)) throw e;
    // Any other refusal (the plan ended in another tab) leaves the row as it is.
    return;
  }
  tap(settings.haptics);
  playCue('check', settings.sound);
  // The toast is the announcement: no extra live region (SPEC §13.5).
  showToast({ text, actions: [{ label: vi.common.undo, onClick: () => revertUndo(), undo: true }] });
}

/** The plan's identity statement when it names an active identity, for the "đúng với người …" toast. */
function activeStatement(data: AppData, planId: Id): string | undefined {
  const plan = data.breakPlans[planId];
  const identity = plan?.identityId ? data.identities[plan.identityId] : undefined;
  return identity && !identity.archivedAt ? identity.statement : undefined;
}
