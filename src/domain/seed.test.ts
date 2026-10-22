import { describe, expect, it } from 'vitest';
import { habitStats, pendingConfirmations, rhythm, todayState } from './rhythm';
import { ratingCounts, sortedEntries } from './scorecard';
import { makeDemoData } from './seed';
import { addDays, weekdayOf } from './time';
import type { AppData, Habit } from './types';
import { validateAppData } from './validation';

const counter = () => {
  let n = 0;
  return () => `demo-${String(++n).padStart(2, '0')}`;
};
const NOW = '2026-10-22T00:30:00.000Z';

/** Monday 2026-10-19 through Sunday 2026-10-25: every weekday once. */
const WEEK = Array.from({ length: 7 }, (_, i) => addDays('2026-10-19', i));

function byBehavior(data: AppData, behavior: string): Habit {
  const h = Object.values(data.habits).find((x) => x.behavior === behavior);
  if (!h) throw new Error(`no habit "${behavior}"`);
  return h;
}

const H1 = 'Đọc sách 20 phút';
const H3 = 'Ghi lại 1 điều học được hôm qua';
const H4 = 'Giãn cơ 10 phút';
const H5 = 'Uống đủ nước buổi tối';

describe('makeDemoData', () => {
  it('covers every weekday in the test week', () => {
    expect(new Set(WEEK.map(weekdayOf)).size).toBe(7);
  });

  describe.each(WEEK)('today = %s', (today) => {
    const data = makeDemoData(today, counter(), NOW);
    const yesterday = addDays(today, -1);

    it('validates unchanged', () => {
      expect(validateAppData(data)).toEqual(data);
    });

    it('has the weekday Scorecard of 16 entries with the bookends at the ends', () => {
      const seq = sortedEntries(data.entries);
      expect(seq).toHaveLength(16);
      expect(seq[0]).toMatchObject({ role: 'wake', label: 'Chuông báo thức reo', kind: 'event', timeMin: 390 });
      expect(seq[15]).toMatchObject({ role: 'sleep', label: 'Đi ngủ', timeMin: 1410, rating: '-', ratingNote: 'Muốn ngủ trước 23:00' });
      expect(seq.find((e) => e.label === 'Ăn sáng cùng gia đình')?.oftenRushed).toBe(true);
      expect(seq.filter((e) => e.kind === 'event').map((e) => e.label)).toEqual(['Chuông báo thức reo', 'Họp đầu ngày', 'Hết giờ làm']);
      // SPEC §6 says "5 +, 4 −, 7 =", but its own table rates 4 / 4 / 8; the table wins.
      expect(ratingCounts(data.entries)).toEqual({ plus: 4, minus: 4, neutral: 8, unrated: 0 });
    });

    it('has the three identities in order', () => {
      const ids = Object.values(data.identities).sort((a, b) => a.order - b.order);
      expect(ids.map((i) => i.statement)).toEqual(['đọc sách', 'giữ sức khỏe', 'viết code cẩn thận']);
    });

    it('is a finished onboarding', () => {
      expect(data.progress.onboardingStep).toBe('done');
      expect(data.progress.ratedAt).toBeDefined();
      expect(data.breakPlans).toEqual({});
    });

    it('H1 is on track, pending today, with one recovery and an upgrade offer', () => {
      const h = byBehavior(data, H1);
      const stats = habitStats(data, h, today);
      expect(stats.today).toBe('pending');
      expect(stats.rhythm.state).toBe('onTrack');
      expect(stats.recoveries).toBe(1);
      expect(stats.upgrade.eligible).toBe(true);
      expect(stats.canAnchor.ok).toBe(true);
      expect(h.startDate).toBe(addDays(today, -40));
      expect(h.levels).toEqual([{ from: h.startDate, text: 'Mở sách, đọc 1 trang', reason: 'start' }]);
      const done = Object.values(data.checkIns).filter((c) => c.habitId === h.id && c.status === 'done');
      expect(done.filter((c) => c.status === 'done' && c.size === 'more')).toHaveLength(3);
      expect(data.checkIns[`${h.id}|${addDays(today, -12)}`]).toMatchObject({ status: 'skipped', reason: 'sick' });
      expect(data.checkIns[`${h.id}|${addDays(today, -20)}`]?.status).toBe('missed');
    });

    it('H1 carries the Four Laws of row H2 with its setup task done', () => {
      const h = byBehavior(data, H1);
      expect(h.laws).toMatchObject({
        motive: 'đầu óc thư thả trước giờ làm',
        attractive: { kind: 'bundle', wanted: 'lướt tin 5 phút' },
        obvious: { cue: 'Đặt sách lên bàn ăn từ tối hôm trước' },
        satisfying: { reward: 'Gạch chân câu thích nhất' },
      });
      expect(h.tasks).toHaveLength(1);
      expect(h.tasks[0]?.id).toBe(h.laws.obvious?.taskId);
      expect(h.tasks[0]?.doneAt).toBeDefined();
      expect(data.entries[h.anchor.id]?.label).toBe('Pha cà phê');
    });

    it('H3 is chained after H1 and missed once, yesterday', () => {
      const h = byBehavior(data, H3);
      expect(h.anchor).toEqual({ type: 'habit', id: byBehavior(data, H1).id });
      expect(rhythm(h, data.checkIns, today, 7)).toEqual({ state: 'missedOnce', pending: [], lastMiss: yesterday });
    });

    it('H4 is missed twice in a row, after a past double miss it recovered from', () => {
      const h = byBehavior(data, H4);
      const stats = habitStats(data, h, today);
      expect(stats.rhythm.state).toBe('missedTwice');
      expect(stats.recoveries).toBe(1);
      expect(stats.today).toBe(weekdayOf(today) === 0 || weekdayOf(today) === 6 ? 'notScheduled' : 'pending');
      expect(data.entries[h.anchor.id]?.label).toBe('Về đến nhà');
      expect(h.laws.easy?.prep).toBe('Để thảm tập dựng sẵn cạnh sofa');
      expect(data.entries[h.laws.easy?.attachToEntryId ?? '']?.label).toBe('Hết giờ làm');
      expect(h.tasks).toEqual([]);
    });

    it('H5 is unconfirmed: yesterday has no check-in and shows as a backfill row', () => {
      const h = byBehavior(data, H5);
      expect(rhythm(h, data.checkIns, today, 7)).toEqual({ state: 'unconfirmed', pending: [yesterday] });
      expect(data.checkIns[`${h.id}|${yesterday}`]).toBeUndefined();
      expect(todayState(h, data.checkIns, today)).toBe('pending');
      expect(pendingConfirmations(data, today)).toEqual([{ habitId: h.id, date: yesterday }]);
    });

    it('logs nothing on or after today', () => {
      expect(Object.values(data.checkIns).filter((c) => c.date >= today)).toEqual([]);
    });
  });

  it('is deterministic for a given today, id sequence and now', () => {
    expect(makeDemoData('2026-10-22', counter(), NOW)).toEqual(makeDemoData('2026-10-22', counter(), NOW));
  });

  it('takes every id from newId, each one once', () => {
    const seen: string[] = [];
    const next = counter();
    const data = makeDemoData('2026-10-22', () => {
      const id = next();
      seen.push(id);
      return id;
    }, NOW);
    expect(new Set(seen).size).toBe(seen.length);
    const used = [
      ...Object.keys(data.identities),
      ...Object.keys(data.entries),
      ...Object.keys(data.habits),
      ...Object.values(data.habits).flatMap((h) => h.tasks.map((t) => t.id)),
    ];
    expect(used.sort()).toEqual([...seen].sort());
  });
});
