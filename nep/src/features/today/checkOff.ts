import { feelToastLine } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { clearDay, logDay, setFeel, setSize } from '../../domain/commands';
import { isDomainError } from '../../domain/errors';
import { feelAskDue } from '../../domain/feel';
import type { AppData, DateKey, Habit, Id } from '../../domain/types';
import { apply, revertUndo } from '../../store/appStore';
import { showToast, type ToastChoices } from '../../store/uiStore';

// Logging a habit for today and taking it back, with their toasts: the timeline's row and Hôm nay do the same.

/** Runs a store command; a DomainError (e.g. the day rolled over mid-tap) leaves things as they were. */
export function run(fn: () => unknown): boolean {
  try {
    fn();
    return true;
  } catch (e) {
    if (isDomainError(e)) return false;
    throw e;
  }
}

// The toast closes itself after any of its actions.
function undo() {
  revertUndo();
}

/** The check-off toast. When a feel ask is due (feelAskDue: at most once a week per habit and once a
 *  day overall), it also asks how the level felt; the check is saved first either way, so ignoring the
 *  question leaves only `feelAsked` on the check-in (SPEC §14.4 T1). */
export function checkOff(data: AppData, habit: Habit, action: string, today: DateKey): boolean {
  const habitId = habit.id;
  const text = vi.today.logged(action);
  const ask = feelAskDue(data, habit, today);
  const ok = run(() =>
    apply(
      logDay,
      { habitId, date: today, status: 'done', size: 'twoMinute', ...(ask ? { askFeel: true as const } : {}) },
      { undoLabel: text },
    ),
  );
  if (!ok) return false;
  const choices = ask ? feelChoices(habitId, today, text) : undefined;
  showToast({
    text: ask ? feelToastLine(action) : text,
    actions: [
      { label: vi.today.doMore, onClick: () => doMore(habitId, today, choices) },
      { label: vi.common.undo, onClick: undo, undo: true },
    ],
    choices,
  });
  return true;
}

/** A pick extends the check-off's undo snapshot rather than replacing it, so "Hoàn tác" still restores
 *  the day as it was before the check-off, feel included. Once that snapshot is gone ("Làm nhiều hơn"),
 *  extendUndo finds no match and the pick applies unlabelled. */
function feelChoices(habitId: Id, date: DateKey, undoLabel: string): ToastChoices {
  return {
    habitId,
    date,
    onPick: (feel) => void run(() => apply(setFeel, { habitId, date, feel }, { extendUndo: undoLabel })),
  };
}

function doMore(habitId: Id, today: DateKey, choices: ToastChoices | undefined) {
  // "Làm nhiều hơn" is extra and never raises the bar; the row itself never shows the size. An open
  // feel question stays on the follow-up toast (setSize keeps feel and feelAsked).
  if (!run(() => apply(setSize, { habitId, date: today, size: 'more' }))) return;
  showToast(choices ? { text: vi.habit.feel.toastMore, choices } : { text: vi.today.doMoreDone });
}

export function uncheck(habitId: Id, today: DateKey): boolean {
  const text = vi.today.unchecked;
  if (!run(() => apply(clearDay, { habitId, date: today }, { undoLabel: text }))) return false;
  showToast({ text, actions: [{ label: vi.common.undo, onClick: undo, undo: true }] });
  return true;
}
