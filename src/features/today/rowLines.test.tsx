import { describe, expect, it } from 'vitest';
import { vi as copy } from '../../copy/vi';
import { habit } from '../../domain/__fixtures__/builders';
import type { HabitStats, OneTimeTask, TimelineItem } from '../../domain/types';
import { checkShape, lineA, lineC, lineCInputs, pendingSummary, truncateChars } from './rowLines';

const TODAY = '2026-10-22';
const YESTERDAY = '2026-10-21';
const onTrack: HabitStats['rhythm'] = { state: 'onTrack', pending: [] };
const missedOnce = (lastMiss: string): HabitStats['rhythm'] => ({ state: 'missedOnce', pending: [], lastMiss });
const missedTwice: HabitStats['rhythm'] = { state: 'missedTwice', pending: [], lastMiss: YESTERDAY };
const task = (id: string, doneAt?: string): OneTimeTask => ({
  id,
  text: 'Đặt sách lên bàn ăn',
  lever: 'obvious',
  createdAt: '2026-10-01T00:00:00.000Z',
  ...(doneAt ? { doneAt } : {}),
});

describe('line A', () => {
  it('is the place line by default', () => {
    expect(lineA({ location: 'bàn ăn', showVote: false })).toMatchObject({ place: 'ở bàn ăn.', active: 'place' });
  });

  it('adds the bundle until today is done, then unlocks it', () => {
    const locked = lineA({ location: 'bàn ăn', bundle: { text: 'Lướt tin 5 phút', unlocked: false }, showVote: false });
    expect(locked.place).toBe('ở bàn ăn. Sau đó được: lướt tin 5 phút');
    expect(locked.active).toBe('place');
    const open = lineA({ location: 'bàn ăn', bundle: { text: 'lướt tin 5 phút', unlocked: true }, showVote: false });
    expect(open.unlocked).toBe('Giờ bạn được: lướt tin 5 phút');
    expect(open.active).toBe('unlocked');
  });

  it('shows the vote line while it is flashing, over the bundle', () => {
    const a = lineA({
      location: 'bàn ăn',
      bundle: { text: 'lướt tin 5 phút', unlocked: true },
      voteText: '+1 phiếu cho người đọc sách',
      showVote: true,
    });
    expect(a.active).toBe('vote');
    // Every variant stays available, so the row reserves the tallest one.
    expect(a.place).toBeTruthy();
    expect(a.unlocked).toBeTruthy();
  });

  it('keeps the place line when there is no statement to vote for', () => {
    expect(lineA({ location: 'bàn ăn', showVote: true }).active).toBe('place');
  });

  it('keeps a name at the start of the bundle, and never doubles a typed "ở"', () => {
    const a = lineA({ location: 'ở phòng khách', bundle: { text: 'Netflix 1 tập', unlocked: false }, showVote: false });
    expect(a.place).toBe('ở phòng khách. Sau đó được: Netflix 1 tập');
    expect(lineA({ location: 'tại nhà.', showVote: false }).place).toBe('ở nhà.');
    // A place that is only the preposition says nothing, like an empty one.
    expect(lineA({ location: 'ở', showVote: false }).place).toBeUndefined();
  });
});

describe('line C', () => {
  const base = { ackedToday: false, tasks: [] as OneTimeTask[], today: TODAY };

  it('shows nothing when on track and no task is pending', () => {
    expect(lineC({ ...base, state: 'pending', rhythm: onTrack })).toBeNull();
  });

  it('words a miss yesterday and an older miss differently', () => {
    expect(lineC({ ...base, state: 'pending', rhythm: missedOnce(YESTERDAY) })).toEqual({
      kind: 'missedOnce',
      text: copy.today.missedOnceYesterday,
    });
    expect(lineC({ ...base, state: 'pending', rhythm: missedOnce('2026-10-19') })).toEqual({
      kind: 'missedOnce',
      text: copy.today.missedOnceEarlier,
    });
  });

  it('does not say "Hôm nay chỉ cần làm như mọi lần" on a day the habit is not due', () => {
    expect(lineC({ ...base, state: 'notScheduled', rhythm: missedOnce(YESTERDAY) })).toBeNull();
  });

  it('shows the amber block for missedTwice until acknowledged today, and never while paused', () => {
    expect(lineC({ ...base, state: 'pending', rhythm: missedTwice })).toEqual({ kind: 'amber' });
    expect(lineC({ ...base, state: 'pending', rhythm: missedTwice, ackedToday: true })).toBeNull();
    expect(lineC({ ...base, state: 'paused', rhythm: missedTwice })).toBeNull();
  });

  it('shows the first pending one-time task only when there is no rhythm line', () => {
    const tasks = [task('t1', '2026-10-02T00:00:00.000Z'), task('t2')];
    expect(lineC({ ...base, tasks, state: 'pending', rhythm: onTrack })).toMatchObject({
      kind: 'task',
      task: { id: 't2' },
      text: 'Chuẩn bị một lần: đặt sách lên bàn ăn',
    });
    expect(lineC({ ...base, tasks, state: 'pending', rhythm: missedOnce(YESTERDAY) })?.kind).toBe('missedOnce');
  });
});

describe('check shape', () => {
  it('adds the centre dot only to a pending habit after a miss', () => {
    expect(checkShape('pending', onTrack)).toBe('pending');
    expect(checkShape('pending', missedOnce(YESTERDAY))).toBe('pendingAfterMiss');
    expect(checkShape('pending', missedTwice)).toBe('pendingAfterMiss');
    expect(checkShape('done', onTrack)).toBe('done');
    expect(checkShape('notScheduled', missedTwice)).toBe('notScheduled');
  });
});

describe('row height on check-off', () => {
  const before = { day: TODAY, state: 'pending' as const, rhythm: missedOnce(YESTERDAY) };

  it('keeps the pre-tap line C while the tap changed today', () => {
    const frozen = lineCInputs(null, before);
    const afterCheck = { day: TODAY, state: 'done' as const, rhythm: onTrack };
    expect(lineCInputs(frozen, afterCheck)).toBe(frozen);
  });

  it('goes back to live inputs once the state returns, or on a new day', () => {
    const frozen = lineCInputs(null, before);
    const undone = { ...before, rhythm: missedTwice };
    expect(lineCInputs(frozen, undone)).toBe(undone);
    const tomorrow = { day: '2026-10-23', state: 'done' as const, rhythm: onTrack };
    expect(lineCInputs(frozen, tomorrow)).toBe(tomorrow);
  });

  it('a second tap keeps the first snapshot', () => {
    const first = lineCInputs(null, before);
    const afterCheck = { day: TODAY, state: 'done' as const, rhythm: onTrack };
    expect(lineCInputs(first, afterCheck)).toBe(first);
  });
});

describe('jump pill', () => {
  const item = (id: string, today: HabitStats['today']): TimelineItem =>
    ({ kind: 'habit', habit: habit(id), stats: { today } }) as unknown as TimelineItem;

  it('counts pending habits and points at nextUp, else the first pending', () => {
    const items = [item('a', 'done'), item('b', 'pending'), item('c', 'pending'), { kind: 'now', nowMin: 460 } as const];
    expect(pendingSummary(items, 'c')).toMatchObject({ count: 2, next: { id: 'c' } });
    expect(pendingSummary(items, undefined)).toMatchObject({ count: 2, next: { id: 'b' } });
    expect(pendingSummary([item('a', 'done')], undefined)).toEqual({ count: 0, next: undefined });
  });

  it('truncates the name to 18 characters', () => {
    expect(truncateChars('Mở sách, đọc 1 trang', 18)).toBe('Mở sách, đọc 1 tra…');
    expect(truncateChars('Mở sách', 18)).toBe('Mở sách');
    expect(Array.from(truncateChars('Trải thảm, giãn cơ 1 động tác', 18).replace('…', '')).length).toBeLessThanOrEqual(18);
  });
});
