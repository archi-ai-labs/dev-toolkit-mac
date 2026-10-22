import { describe, expect, it } from 'vitest';
import {
  avoidedTotal,
  cueEntry,
  isLive,
  pendingTasks,
  planLine,
  planRecoveries,
  replacementAnchor,
  reviewDue,
  slipCheckDue,
  slipRunNotes,
} from './breakPlan';
import { habitStats, pendingConfirmations, rhythm, todayState } from './rhythm';
import { ratingCounts, sortedEntries } from './scorecard';
import { makeDemoData } from './seed';
import { addDays, weekdayOf } from './time';
import type { AppData, BreakPlan, Habit } from './types';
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

function planOn(data: AppData, label: string): BreakPlan {
  const p = Object.values(data.breakPlans).find((x) => data.entries[x.entryId]?.label === label);
  if (!p) throw new Error(`no plan on "${label}"`);
  return p;
}

const P1 = 'Lướt điện thoại trên giường';
const P2 = 'Xem YouTube trên sofa';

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
    });

    it('has two live plans, P1 and P2, on daily entries', () => {
      const plans = Object.values(data.breakPlans);
      expect(plans).toHaveLength(2);
      expect(plans.every(isLive)).toBe(true);
      for (const p of plans) expect(data.entries[p.entryId]).toMatchObject({ rating: '-', schedule: { kind: 'daily' } });
    });

    it('P1: review due, no two-slips check, one recovery, row line = review', () => {
      const p = planOn(data, P1);
      const entry = data.entries[p.entryId];
      expect(p).toMatchObject({
        identityId: Object.values(data.identities).find((i) => i.statement === 'giữ sức khỏe')?.id,
        startDate: addDays(today, -9),
        reviewOn: addDays(today, -2),
        cue: { feelings: ['tired'] },
        need: 'rest',
        statement: { kind: 'iAmNot', text: 'lướt điện thoại trước khi ra khỏi giường' },
        unattractive: { pointAndCall: 'Mình sắp lướt điện thoại. Việc này sẽ khiến mình dậy muộn.' },
        reviews: [],
      });
      expect(cueEntry(data, p)?.label).toBe('Chuông báo thức reo');
      expect(p.invisible.map((t) => t.text)).toEqual(['Chuyển cục sạc ra khỏi phòng ngủ']);
      expect(p.difficult.map((t) => t.text)).toEqual(['Đăng xuất mạng xã hội, không lưu mật khẩu']);
      expect(p.invisible[0]?.doneAt?.startsWith(addDays(today, -8))).toBe(true);
      expect(p.difficult[0]?.doneAt?.startsWith(addDays(today, -7))).toBe(true);
      expect(pendingTasks(p)).toEqual([]);
      expect(avoidedTotal(p)).toBe(14);
      const avoidedDays = new Set(p.events.filter((e) => e.type === 'avoided').map((e) => e.date));
      expect([...avoidedDays].sort()).toEqual([9, 8, 7, 6, 5, 3, 2, 1].map((n) => addDays(today, -n)).sort());
      expect(p.events.filter((e) => e.type === 'slip')).toEqual([
        expect.objectContaining({ date: addDays(today, -4), cueNote: 'vừa tắt báo thức' }),
      ]);
      expect(reviewDue(p, today)).toBe(true);
      expect(slipCheckDue(p, entry, today)).toBe(false);
      expect(planRecoveries(p, entry, today)).toBe(1);
      expect(planLine(p, entry, today)).toEqual({ kind: 'review' });
    });

    it('P2: two-slips check due with the pending task and both notes, review not due, row line = check', () => {
      const p = planOn(data, P2);
      const entry = data.entries[p.entryId];
      expect(p).toMatchObject({
        identityId: Object.values(data.identities).find((i) => i.statement === 'đọc sách')?.id,
        startDate: addDays(today, -5),
        reviewOn: addDays(today, 2),
        need: 'stress',
        unsatisfying: { partner: 'Lan', consequence: 'rửa bát cả tuần' },
        invisible: [],
      });
      expect(cueEntry(data, p)?.label).toBe('Ăn tối');
      expect(replacementAnchor(data, p)).toEqual({ type: 'entry', id: cueEntry(data, p)?.id });
      expect(p.events.map((e) => [e.date, e.type])).toEqual([
        [addDays(today, -5), 'avoided'],
        [addDays(today, -4), 'avoided'],
        [addDays(today, -2), 'slip'],
        [addDays(today, -1), 'slip'],
      ]);
      expect(slipCheckDue(p, entry, today)).toBe(true);
      expect(reviewDue(p, today)).toBe(false);
      expect(planLine(p, entry, today)).toEqual({ kind: 'check' });
      expect(pendingTasks(p).map((t) => [t.lever, t.task.text])).toEqual([['block', 'Tắt tự động phát tập tiếp theo']]);
      expect(slipRunNotes(p, entry, today)).toEqual(['mệt sau giờ làm', 'vừa ăn tối xong']);
    });

    it('logs plan events only before today, each on its own logical day in UTC+7', () => {
      for (const p of Object.values(data.breakPlans)) {
        for (const e of p.events) {
          expect(e.date < today).toBe(true);
          const local = new Date(Date.parse(e.at) + 7 * 3_600_000).toISOString().slice(0, 10);
          expect(local).toBe(e.date);
        }
        expect(p.updatedAt >= p.createdAt).toBe(true);
      }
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
      ...Object.keys(data.breakPlans),
      ...Object.values(data.breakPlans).flatMap((p) => [...p.invisible, ...p.difficult].map((t) => t.id)),
    ];
    expect(used.sort()).toEqual([...seen].sort());
  });
});
