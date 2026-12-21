import { avoidLoggedLine, lowerFirst } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { AVOID_DAILY_CAP } from '../../domain/breakPlan';
import { isDomainError } from '../../domain/errors';
import type { Id, PlanLine, PlanRow } from '../../domain/types';

// What a timeline row with a live break plan shows (SPEC §13.4 "T1 row: avoidance control", §13.5).
// Pure, so the copy choices are testable without rendering.

const t = vi.breakPlan.row;

/** The line over the button: the all-time total, which a slip never lowers. */
export function statusLine(row: PlanRow): string {
  return t.status(row.total);
}

/** Line Q from plan.line: one thing to do about the plan, never about the bad act itself. */
export type LineQ =
  | { kind: 'check'; text: string }
  | { kind: 'task'; taskId: Id; text: string }
  | { kind: 'review'; text: string }
  | null;

export function lineQ(line: PlanLine): LineQ {
  if (!line) return null;
  switch (line.kind) {
    case 'check':
      return { kind: 'check', text: t.check };
    case 'task':
      return { kind: 'task', taskId: line.task.id, text: t.taskLine(lowerFirst(line.task.text)) };
    case 'review':
      return { kind: 'review', text: t.review };
  }
}

/** The avoid button's description. The button itself never changes during the day, so today's count
 *  lives only here (SPEC §13.5 "Accessible names"). */
export function avoidHint(todayCount: number): string {
  return todayCount > 0 ? t.avoidHintSome(todayCount) : t.avoidHint;
}

/** Toast and undo label after one more avoidance; names the plan's identity when it is active. */
export function avoidToast(total: number, statement: string | undefined): string {
  return avoidLoggedLine(total, statement);
}

/** Today already holds the daily maximum: the tap writes nothing and says so. */
export function atDailyCap(row: PlanRow): boolean {
  return row.today >= AVOID_DAILY_CAP;
}

/** logAvoided refused because today is full (INVALID_INPUT { reason: 'dailyCap' }). */
export function isDailyCapError(e: unknown): boolean {
  if (!isDomainError(e, 'INVALID_INPUT')) return false;
  const detail: unknown = e.detail;
  return typeof detail === 'object' && detail !== null && (detail as { reason?: unknown }).reason === 'dailyCap';
}
