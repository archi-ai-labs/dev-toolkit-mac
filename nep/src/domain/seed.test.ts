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
import { feelAskDue } from './feel';
import { reflectHistory, reviewOffered, reviewWeek, weekSummary } from './review';
import { habitStats, pendingConfirmations, rhythm, todayState } from './rhythm';
import { ratingCounts, sortedEntries } from './scorecard';
import { previousRun, rerunDue, runCounts, runsInOrder, scorecardDiff } from './scorecardRuns';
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
const H6 = 'Đọc lại code của mình 15 phút';
const H7 = 'Đi bộ 10 phút sau họp';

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

    it('has the weekday Scorecard of 20 entries with the bookends at the ends', () => {
      const seq = sortedEntries(data.entries);
      expect(seq).toHaveLength(20);
      expect(seq[0]).toMatchObject({ role: 'wake', label: 'Chuông báo thức reo', kind: 'event', timeMin: 390 });
      expect(seq[19]).toMatchObject({ role: 'sleep', label: 'Đi ngủ', timeMin: 1410, rating: '-', ratingNote: 'Muốn ngủ trước 23:00' });
      expect(seq.find((e) => e.label === 'Ăn sáng cùng gia đình')?.oftenRushed).toBe(true);
      expect(seq.filter((e) => e.kind === 'event').map((e) => e.label)).toEqual(['Chuông báo thức reo', 'Họp đầu ngày', 'Họp nhóm buổi chiều', 'Hết giờ làm']);
      // The SPEC §6 table: 7 +, 4 −, 9 = (the working day's four rows add 3 + and 1 =).
      expect(ratingCounts(data.entries)).toEqual({ plus: 7, minus: 4, neutral: 9, unrated: 0 });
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

    // ----- v1.2 additions (SPEC §14.3) -----

    const weekday = weekdayOf(today);
    const isWeekend = weekday === 0 || weekday === 6;

    it('Mức advice: H1 the light upgrade on its start level, H3 the shrink, H4 and H5 nothing', () => {
      const h1 = byBehavior(data, H1);
      expect(habitStats(data, h1, today)).toMatchObject({
        feel: { recent: ['light', 'light', 'right'], signal: 'light' },
        advice: { kind: 'upgrade', reason: 'light', done: expect.any(Number), window: 14 },
      });
      expect(h1.levels.at(-1)?.reason).toBe('start');
      const h3 = habitStats(data, byBehavior(data, H3), today);
      expect(h3).toMatchObject({ feel: { recent: ['heavy', 'heavy'], signal: 'heavy' }, advice: { kind: 'shrink' } });
      expect(h3.rhythm.state).toBe('missedOnce');
      const h4 = habitStats(data, byBehavior(data, H4), today);
      expect(h4).toMatchObject({ feel: { recent: [] }, advice: null });
      expect(habitStats(data, byBehavior(data, H5), today)).toMatchObject({ feel: { recent: ['right'] }, advice: null });
    });

    it(`feelAskDue: H5 yes, H4 ${isWeekend ? 'no (not scheduled)' : 'yes'}, H1 and H3 no (felt this week)`, () => {
      expect(feelAskDue(data, byBehavior(data, H5), today)).toBe(true);
      expect(feelAskDue(data, byBehavior(data, H4), today)).toBe(!isWeekend);
      expect(feelAskDue(data, byBehavior(data, H1), today)).toBe(false);
      expect(feelAskDue(data, byBehavior(data, H3), today)).toBe(false);
    });

    it('has the baseline R0 and the re-run R1 with the §14.3 counts, and the re-run is due', () => {
      const [r0, r1, ...rest] = runsInOrder(data);
      expect(rest).toEqual([]);
      expect(r0).toMatchObject({ kind: 'baseline', on: addDays(today, -41), at: data.progress.ratedAt });
      expect(r1).toMatchObject({ kind: 'rerun', on: addDays(today, -30) });
      expect(runCounts(r0?.entries ?? [])).toEqual({ plus: 5, minus: 5, neutral: 10, unrated: 0 });
      expect(runCounts(r1?.entries ?? [])).toEqual({ plus: 7, minus: 4, neutral: 9, unrated: 0 });
      expect(r0?.entries[5]?.label).toBe('Xem điện thoại lúc ăn sáng');
      expect(rerunDue(data, today)).toBe(true);
    });

    it('the R0 -> R1 diff is the one §14.3 describes', () => {
      const r1 = runsInOrder(data)[1];
      if (!r1) throw new Error('no R1');
      const diff = scorecardDiff(data, previousRun(data, r1.id), r1);
      expect(diff.first).toBe(false);
      expect(diff.changed.map((r) => [r.label, r.from, r.to])).toEqual([
        ['Ăn tối', '=', '+'],
        ['Lên giường', '=', '+'],
      ]);
      expect(diff.added.map((r) => r.label)).toEqual(['Về đến nhà']);
      expect(diff.gone.map((r) => [r.label, r.from])).toEqual([['Xem điện thoại lúc ăn sáng', '-']]);
      expect(diff.unchanged).toBe(17);
      expect(diff.habitsAdded.map((h) => h.text)).toEqual(['Mở sách, đọc 1 trang', 'Trải thảm, giãn cơ 1 động tác']);
      expect(diff.habitsRetired).toEqual([]);
      expect(diff.plansStarted).toEqual([]);
    });

    it('saved last review week with three notes, quoted on the current review week', () => {
      const week = reviewWeek(today);
      const last = data.weeklyReviews[addDays(week, -7)];
      expect(last).toEqual({
        week: addDays(week, -7),
        at: expect.any(String),
        helped: 'Để sách sẵn trên bàn ăn từ tối',
        hard: 'Hai tối về muộn, quên giãn cơ',
        next: 'Giãn cơ ngay khi thay quần áo',
      });
      expect((last?.at ?? '') < NOW).toBe(true);
      expect(data.weeklyReviews[week]).toBeUndefined();
      expect(weekSummary(data, week, today).lastNext).toBe('Giãn cơ ngay khi thay quần áo');
      expect(reflectHistory(data).map((x) => x.kind)).toEqual(['week', 'run']);
    });

    it(`offers the review at 18:00 ${weekday === 0 || weekday === 1 ? 'today' : 'only on CN and T2'}`, () => {
      expect(reviewOffered(data, today, 18 * 60)).toBe(weekday === 0 || weekday === 1);
    });

    it('R1 lists every habit, with H4 missed twice and H5 waiting for an answer', () => {
      const week = reviewWeek(today);
      const s = weekSummary(data, week, today);
      const rows = s.identities.flatMap((x) => x.habits);
      expect(rows.map((r) => r.habit.behavior).sort()).toEqual([H1, H3, H4, H5, H6, H7].sort());
      expect(rows.find((r) => r.habit.behavior === H4)?.rhythm).toBe('missedTwice');
      expect(rows.find((r) => r.habit.behavior === H1)?.advice?.kind).toBe('upgrade');
      for (const x of s.identities) expect(x.added).toBe(x.strokes.length);
      // H5's unanswered yesterday is part of the review week only on CN (this week) and T2 (last week).
      const h5Yesterday = [{ habitId: byBehavior(data, H5).id, date: yesterday }];
      expect(s.pending).toEqual(weekday === 0 || weekday === 1 ? h5Yesterday : []);
    });
  });

  it('on a Monday, P2 avoided twice last week with both slip notes and its check due; P1 is due a review', () => {
    const monday = '2026-10-19';
    const data = makeDemoData(monday, counter(), NOW);
    const s = weekSummary(data, reviewWeek(monday), monday);
    const p2 = s.plans.find((p) => p.entry.label === P2);
    expect(p2).toMatchObject({ avoided: 2, notes: ['mệt sau giờ làm', 'vừa ăn tối xong'], checkDue: true });
    expect(s.plans.find((p) => p.entry.label === P1)).toMatchObject({ reviewDue: true });
    expect(s.pending).toEqual([{ habitId: byBehavior(data, H5).id, date: '2026-10-18' }]);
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
      ...Object.keys(data.scorecardRuns),
      ...Object.values(data.scorecardRuns).flatMap((r) => r.entries.map((e) => e.id).filter((id) => !data.entries[id])),
    ];
    expect(used.sort()).toEqual([...seen].sort());
  });

  it('draws the v1.2 ids last, R0, the gone entry, then R1, so no v1.1 id moves', () => {
    const data = makeDemoData('2026-10-22', counter(), NOW);
    const [r0, r1] = runsInOrder(data);
    const gone = r0?.entries.find((e) => !data.entries[e.id]);
    // Identities, entries, habits, H1's task, P1 with its two tasks, P2 with its task.
    const v11 = 3 + 20 + 6 + 1 + 3 + 2;
    expect([r0?.id, gone?.id, r1?.id]).toEqual([v11 + 1, v11 + 2, v11 + 3].map((n) => `demo-${String(n).padStart(2, '0')}`));
  });
});
