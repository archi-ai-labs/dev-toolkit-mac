import { vi } from '../../copy/vi';
import { clearDay, logDay, setSize } from '../../domain/commands';
import { isDomainError } from '../../domain/errors';
import type { DateKey, DoneSize, Id, SkipReason } from '../../domain/types';
import { apply, revertUndo } from '../../store/appStore';
import { showToast, type ToastAction } from '../../store/uiStore';

const t = vi.habit.today;

/** Runs a store action. A DomainError (the logical day rolled over mid-tap, the habit was retired in
 *  another tab) leaves the document as it was and returns undefined; anything else is a bug. */
export function attempt<T>(fn: () => T): T | undefined {
  try {
    return fn();
  } catch (e) {
    if (isDomainError(e)) return undefined;
    throw e;
  }
}

/** "Hoàn tác" on a toast. The toast closes itself after any of its actions, and `undo` ties this one
 *  to the undo snapshot: an unlabelled change that drops the snapshot takes the button with it. */
export const undoAction = (): ToastAction => ({ label: vi.common.undo, onClick: () => void revertUndo(), undo: true });

/** Check-off from the sheet: same toast as the timeline row, with "Hoàn tác". With `askFeel` (a feel
 *  ask was due) the check-in records that it was asked, so the ask counts for today and an undo takes
 *  it away again. The toast stays the plain one without choices: the sheet opens its own feel group
 *  instead (SPEC §14.2). */
export function markDone(habitId: Id, date: DateKey, action: string, opts: { askFeel?: boolean } = {}): boolean {
  const text = t.logged(action);
  const ask = opts.askFeel ? { askFeel: true as const } : {};
  const ok = attempt(() => apply(logDay, { habitId, date, status: 'done', size: 'twoMinute', ...ask }, { undoLabel: text }));
  if (!ok) return false;
  showToast({ text, actions: [undoAction()] });
  return true;
}

export function markRest(habitId: Id, date: DateKey, reason: SkipReason): boolean {
  const text = t.restLogged;
  const ok = attempt(() => apply(logDay, { habitId, date, status: 'skipped', reason }, { undoLabel: text }));
  if (!ok) return false;
  showToast({ text, actions: [undoAction()] });
  return true;
}

/** "Bỏ đánh dấu" / "Bỏ ghi nghỉ". */
export function unmark(habitId: Id, date: DateKey): boolean {
  const text = t.unmarked;
  const ok = attempt(() => apply(clearDay, { habitId, date }, { undoLabel: text }));
  if (!ok) return false;
  showToast({ text, actions: [undoAction()] });
  return true;
}

/** "Hôm nay làm nhiều hơn" is extra and never raises the bar (SPEC Flow C step 5). */
export function setDoneSize(habitId: Id, date: DateKey, size: DoneSize): void {
  if (!attempt(() => apply(setSize, { habitId, date, size }))) return;
  if (size === 'more') showToast({ text: t.doMoreDone });
}
