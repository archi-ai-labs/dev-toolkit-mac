import { lowerFirst, placePhrase } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { addDays } from '../../domain/time';
import type { DateKey, Habit, HabitStats, Id, OneTimeTask, TimelineItem, TodayState } from '../../domain/types';

// What a habit row shows on lines A and C (SPEC §4 T1 "Habit row height budget", Flow C step 7).
// Pure, so the height-budget rules are testable without rendering.

export interface LineA {
  /** "ở bàn ăn." or "ở bàn ăn. Sau đó được: lướt tin 5 phút". */
  place?: string;
  /** "Giờ bạn được: lướt tin 5 phút" once today is done. */
  unlocked?: string;
  /** "+1 phiếu cho người đọc sách", shown for 3 s after check-off. */
  vote?: string;
  active: 'place' | 'unlocked' | 'vote';
}

export function lineA(p: {
  location: string;
  bundle?: { text: string; unlocked: boolean };
  voteText?: string;
  showVote: boolean;
}): LineA {
  // A place typed as just "ở" or "tại" says nothing, so it is left out like an empty one.
  const location = placePhrase(p.location);
  const wanted = p.bundle ? lowerFirst(p.bundle.text) : undefined;
  const place = wanted
    ? location
      ? vi.today.bundleLocked(location, wanted)
      : vi.today.bundleLockedNoPlace(wanted)
    : location
      ? vi.today.placeLine(location)
      : undefined;
  const unlocked = wanted ? vi.today.bundleUnlocked(wanted) : undefined;
  const active = p.showVote && p.voteText ? 'vote' : p.bundle?.unlocked && unlocked ? 'unlocked' : 'place';
  return { place, unlocked, vote: p.voteText, active };
}

export type LineC =
  | { kind: 'amber' }
  | { kind: 'missedOnce'; text: string }
  | { kind: 'task'; task: OneTimeTask; text: string }
  | null;

/** Line C holds the rhythm line or the amber block; a pending one-time task shows only when neither does. */
export function lineC(p: {
  state: TodayState;
  rhythm: HabitStats['rhythm'];
  /** progress.rhythmAck[habit.id] === today ("Giữ nguyên, hôm nay tôi làm"). */
  ackedToday: boolean;
  tasks: readonly OneTimeTask[];
  today: DateKey;
}): LineC {
  const pausedToday = p.state === 'paused';
  if (!pausedToday && p.rhythm.state === 'missedTwice' && !p.ackedToday) return { kind: 'amber' };
  // "Hôm nay bản 2 phút là đủ" only makes sense on a day the habit is due.
  if (p.state === 'pending' && p.rhythm.state === 'missedOnce') {
    const yesterday = p.rhythm.lastMiss === addDays(p.today, -1);
    return { kind: 'missedOnce', text: yesterday ? vi.today.missedOnceYesterday : vi.today.missedOnceEarlier };
  }
  const task = p.tasks.find((t) => !t.doneAt);
  return task ? { kind: 'task', task, text: vi.today.taskLine(lowerFirst(task.text)) } : null;
}

/** The check control shape: pending after a miss gets the centre dot. */
export function checkShape(state: TodayState, rhythm: HabitStats['rhythm']): TodayState | 'pendingAfterMiss' {
  return state === 'pending' && (rhythm.state === 'missedOnce' || rhythm.state === 'missedTwice')
    ? 'pendingAfterMiss'
    : state;
}

/** Inputs line C is computed from. A tap on the row changes today's state; until the state returns to
 *  what it was before that tap, line C keeps the pre-tap inputs so the row height never changes.
 *  The same function gives the snapshot to keep when the row is tapped. */
export interface LineCInputs {
  day: DateKey;
  state: TodayState;
  rhythm: HabitStats['rhythm'];
}
export function lineCInputs(frozen: LineCInputs | null, live: LineCInputs): LineCInputs {
  return frozen && frozen.day === live.day && frozen.state !== live.state ? frozen : live;
}

/** "Mở sách, đọc 1 trang" -> at most 18 characters, then "…" (jump pill). */
export function truncateChars(s: string, max: number): string {
  const chars = Array.from(s.trim());
  return chars.length <= max ? chars.join('') : `${chars.slice(0, max).join('').trimEnd()}…`;
}

/** Pending habits today in timeline order, and the one the jump pill points at (nextUp, else the first). */
export function pendingSummary(items: readonly TimelineItem[], nextId: Id | undefined): { count: number; next?: Habit } {
  const pending = items.flatMap((it) => (it.kind === 'habit' && it.stats.today === 'pending' ? [it.habit] : []));
  return { count: pending.length, next: pending.find((h) => h.id === nextId) ?? pending[0] };
}
