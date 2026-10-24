// R1 Nhìn lại tuần (SPEC §14.2, §14.4 R1) through the whole app under StrictMode on hash routing: what
// the week shows, the history contract (opener, pushes and returns, Xong, leaving unsaved, the re-run
// hand-off), the mount-time guards, the notes, and the dialogs it opens over itself.
import { act, cleanup, fireEvent, screen, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('../../platform/device', async (importOriginal) => {
  const real = await importOriginal<typeof import('../../platform/device')>();
  return { ...real, registerServiceWorker: vi.fn(), checkForAppUpdate: vi.fn(), requestPersist: vi.fn(async () => true) };
});

import { vi as copy } from '../../copy/vi';
import { byId, done, entry, habit, identity, keyed, missed, plan, slip, avoided } from '../../domain/__fixtures__/builders';
import { weekSummary } from '../../domain/review';
import { addDays } from '../../domain/time';
import type { AppData, CheckIn, DateKey, Habit, WeeklyReview } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { useAppStore } from '../../store/appStore';
import { at, day, goBack, hashPath, renderApp, resetStores, settle, store, toast, topDialog } from '../../test/appHarness';

vi.setConfig({ testTimeout: 20_000 });

const r = copy.review;
/** Monday 19/10/2026, 08:00: the review week is 12/10 to 18/10. */
const MONDAY = new Date(2026, 9, 19, 8, 0);
const TODAY: DateKey = '2026-10-19';
const WEEK: DateKey = '2026-10-12';
const LAST_WEEK: DateKey = '2026-10-05';
const PHONE = 'Lướt điện thoại trên giường';

beforeEach(() => setFixedNow(MONDAY));
afterEach(() => {
  setFixedNow(null);
  vi.restoreAllMocks();
});

const dates = (from: DateKey, to: DateKey): DateKey[] => {
  const out: DateKey[] = [];
  for (let d = from; d <= to; d = addDays(d, 1)) out.push(d);
  return out;
};
const doneOn = (habitId: string, from: DateKey, to: DateKey) => dates(from, to).map((d) => done(habitId, d));
const felt = (c: CheckIn, feel: 'light' | 'right' | 'heavy'): CheckIn => (c.status === 'done' ? { ...c, feel } : c);

/** i1 "đọc sách": h1 done every day from 20/09 to 16/10 (upgrade-eligible), 17/10 and 18/10 unanswered;
 *  h3 done all week, felt heavy on 18/10 (shrink advice). i2 "giữ sức khỏe": h2 missed the last two days
 *  (missed twice). A plan on "Lướt điện thoại trên giường", review due, with two avoidances and two slip
 *  notes in the week. Last week's review planned "Giãn cơ ngay khi thay quần áo". No Scorecard run. */
function reviewData(over: { habits?: Habit[]; data?: Partial<AppData> } = {}): AppData {
  const base = day();
  const level = (from: DateKey, text: string) => [{ from, text, reason: 'start' as const }];
  const habits = over.habits ?? [
    habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: '2026-09-20' }),
    habit('h2', {
      identityId: 'i2',
      anchor: { type: 'entry', id: 'e2' },
      startDate: '2026-10-01',
      behavior: 'Giãn cơ 10 phút',
      levels: level('2026-10-01', 'Trải thảm, giãn cơ 1 động tác'),
    }),
    habit('h3', {
      anchor: { type: 'entry', id: 'e3' },
      startDate: '2026-10-05',
      behavior: 'Ghi lại 1 điều học được',
      levels: level('2026-10-05', 'Viết 1 dòng vào sổ'),
    }),
  ];
  const lastWeek: WeeklyReview = { week: LAST_WEEK, at: '2026-10-11T14:00:00.000Z', next: 'Giãn cơ ngay khi thay quần áo' };
  return {
    ...base,
    identities: byId(identity('i1', { statement: 'đọc sách' }), identity('i2', { statement: 'giữ sức khỏe', order: 2 })),
    entries: { ...base.entries, phone: entry('phone', { label: PHONE, timeMin: 395, order: 1500, rating: '-' }) },
    habits: byId(...habits),
    checkIns: keyed(
      ...doneOn('h1', '2026-09-20', '2026-10-16'),
      ...doneOn('h2', '2026-10-01', '2026-10-12'),
      missed('h2', '2026-10-13'),
      ...doneOn('h2', '2026-10-14', '2026-10-16'),
      missed('h2', '2026-10-17'),
      missed('h2', '2026-10-18'),
      ...doneOn('h3', '2026-10-05', '2026-10-17'),
      felt(done('h3', '2026-10-18'), 'heavy'),
    ),
    breakPlans: byId(
      plan('p1', {
        entryId: 'phone',
        startDate: '2026-10-08',
        events: [
          avoided('2026-10-10'),
          avoided('2026-10-13'),
          avoided('2026-10-14'),
          slip('2026-10-16', 'mệt sau giờ làm'),
          slip('2026-10-17', 'vừa ăn tối xong.'),
        ],
      }),
    ),
    weeklyReviews: { [LAST_WEEK]: lastWeek },
    ...over.data,
  };
}

/** R1 for `week`, pushed by an opener at `from` the way useOpenReview pushes it. */
async function openReview(opts: { from?: string; week?: string; data?: AppData } = {}) {
  resetStores(opts.data ?? reviewData());
  at(opts.from ?? '/identities', 0);
  window.history.pushState({ nepDepth: 1, reviewBase: 0 }, '', `#/review/${opts.week ?? WEEK}`);
  renderApp();
  await settle();
}

const button = (name: string | RegExp) => screen.getByRole('button', { name });
const click = (name: string | RegExp) => fireEvent.click(button(name));
const title = () => screen.getByRole('heading', { level: 1 });
const field = (label: string) => screen.getByRole('textbox', { name: label });
const review = () => store().weeklyReviews[WEEK];
const navStateNow = () => (window.history.state ?? {}) as Record<string, unknown>;

describe('R1 in full mode (the demo shape on a Monday)', () => {
  it('opens on its title with the week, last week’s plan, the unanswered days and every section', async () => {
    await openReview();
    expect(hashPath()).toBe(`/review/${WEEK}`);
    expect(title()).toHaveTextContent(r.title);
    expect(title()).toHaveFocus();
    expect(screen.getByText(r.lead('12/10', '18/10'))).toBeInTheDocument();
    expect(screen.getByText(r.lastNext('Giãn cơ ngay khi thay quần áo'))).toBeInTheDocument();

    // Confirm before you reflect: the week's two unanswered days, with no "Để sau".
    expect(screen.getByText(copy.today.backfillYesterday('Mở sách, đọc 1 trang'))).toBeInTheDocument();
    expect(screen.getAllByRole('button', { name: copy.today.backfillDone })).toHaveLength(2);
    expect(screen.queryByRole('button', { name: copy.today.backfillLater })).not.toBeInTheDocument();

    for (const name of [r.weekHeading, r.plansHeading, r.dayHeading, r.notesHeading]) {
      expect(screen.getByRole('heading', { level: 2, name })).toBeInTheDocument();
    }
    expect(screen.getByRole('link', { name: r.why })).toHaveAttribute('href', '#/about/nhin-lai');
    expect(button(r.done)).toBeInTheDocument();
  });

  it('gives each identity its row, a strip of the week’s strokes and the cumulative count only', async () => {
    await openReview();
    const summary = weekSummary(store(), WEEK, TODAY);
    const read = summary.identities.find((x) => x.identity.id === 'i1');
    expect(read?.added).toBe(12);
    expect(button('Sửa câu: Tôi là người đọc sách')).toBeInTheDocument();
    expect(button('Sửa câu: Tôi là người giữ sức khỏe')).toBeInTheDocument();
    expect(screen.getByRole('img', { name: r.votesStripLabel(read?.total ?? -1, 12, 'đọc sách') })).toBeInTheDocument();
    expect(screen.getByText(r.votesTotal(read?.total ?? -1))).toBeInTheDocument();
    expect(screen.getAllByText(r.identityNote)).toHaveLength(1);
  });

  it('describes each habit in plain sentences, with the advice as a button under the row', async () => {
    await openReview();
    expect(button(/^Mở sách, đọc 1 trang/)).toHaveAccessibleName('Mở sách, đọc 1 trang Đã làm 5 lần trong tuần qua.');
    expect(button(/^Trải thảm, giãn cơ 1 động tác/)).toHaveAccessibleName(
      `Trải thảm, giãn cơ 1 động tác ${r.habit.nowMissedTwice}`,
    );
    expect(button(/^Viết 1 dòng vào sổ/)).toHaveAccessibleName('Viết 1 dòng vào sổ Đã làm 7 lần trong tuần qua.');

    expect(button(r.habit.adviceName(r.habit.upgrade, 'Mở sách, đọc 1 trang'))).toHaveTextContent(r.habit.upgrade);
    expect(button(r.habit.adviceName(r.habit.shrink, 'Viết 1 dòng vào sổ'))).toHaveTextContent(r.habit.shrink);
    // Missed twice: the amber advice is the only one, so R1 offers no button for it.
    expect(screen.queryByRole('button', { name: /: Trải thảm, giãn cơ 1 động tác$/ })).not.toBeInTheDocument();
  });

  it('never grades the week: no "n trong 7", percentage, slip count or week total', async () => {
    await openReview();
    const text = document.body.textContent ?? '';
    expect(text).not.toMatch(/trong 7|%|\d+\s*\/\s*7|lần lỡ|Tuần này thêm/u);
  });

  it('gives each live plan its avoidances, its slip notes newest first and its pointer', async () => {
    await openReview();
    const row = button(new RegExp(`^Bớt: ${PHONE}`));
    expect(row).toHaveAccessibleName(
      expect.stringMatching(/^Bớt: Lướt điện thoại trên giường Đã tránh 2 lần trong tuần qua\. Lúc lỡ làm: vừa ăn tối xong; mệt sau giờ làm\. /u),
    );
  });

  it('offers the re-run when there is no run yet', async () => {
    await openReview();
    expect(screen.getByText(r.dayNever)).toBeInTheDocument();
    expect(button(r.dayOpen)).toBeInTheDocument();
  });

  it('dates the last run when it is 28 days old or more, and hides the block before that', async () => {
    const run = (on: DateKey) => ({
      r1: { id: 'r1', kind: 'baseline' as const, on, at: `${on}T13:00:00.000Z`, entries: [{ id: 'e1', label: 'Pha cà phê', rating: '=' as const }] },
    });
    await openReview({ data: reviewData({ data: { scorecardRuns: run('2026-09-19') } }) });
    expect(screen.getByText(r.dayDue('19/09/2026'))).toBeInTheDocument();
    act(() => useAppStore.setState({ data: { ...store(), scorecardRuns: run('2026-09-25') } }));
    expect(screen.queryByRole('heading', { name: r.dayHeading })).not.toBeInTheDocument();
  });

  it('says on Sunday that the week runs to today', async () => {
    setFixedNow(new Date(2026, 9, 25, 18, 0));
    await openReview({ week: '2026-10-19' });
    expect(title()).toHaveTextContent(r.title);
    expect(screen.getByText(r.leadToday('19/10'))).toBeInTheDocument();
  });

  it('shows the empty line in place of both sections when no identity or plan is left to look at', async () => {
    // The only habit serves an identity that is gone, and there is no plan.
    const orphan = habit('h9', { identityId: 'gone', startDate: '2026-10-01' });
    await openReview({ data: reviewData({ habits: [orphan], data: { checkIns: {}, breakPlans: {} } }) });
    expect(screen.getByText(r.empty)).toBeInTheDocument();
    expect(screen.queryByRole('heading', { name: r.weekHeading })).not.toBeInTheDocument();
    expect(screen.queryByRole('heading', { name: r.plansHeading })).not.toBeInTheDocument();
    expect(field(r.helpedLabel)).toBeInTheDocument();
  });
});

describe('answering the week’s unanswered days on R1', () => {
  it('updates the habit line, and focus moves on once the block is gone', async () => {
    await openReview();
    const yes = () => screen.getAllByRole('button', { name: copy.today.backfillDone });
    fireEvent.click(yes()[0] as HTMLElement);
    await settle();
    expect(button(/^Mở sách, đọc 1 trang/)).toHaveAccessibleName('Mở sách, đọc 1 trang Đã làm 6 lần trong tuần qua.');
    fireEvent.click(yes()[0] as HTMLElement);
    await settle();
    expect(screen.queryByRole('button', { name: copy.today.backfillDone })).not.toBeInTheDocument();
    expect(button(/^Mở sách, đọc 1 trang/)).toHaveAccessibleName('Mở sách, đọc 1 trang Đã làm 7 lần trong tuần qua.');
    expect(button('Sửa câu: Tôi là người đọc sách')).toHaveFocus();
  });

  it('lists only the days inside the week, not the rest of the backfill window', async () => {
    setFixedNow(new Date(2026, 9, 22, 8, 0)); // Thursday: still last week; 19/10 to 21/10 are this week
    await openReview();
    expect(screen.getAllByRole('button', { name: copy.today.backfillDone })).toHaveLength(2);
    expect(screen.getByText(copy.today.backfillOn('Chủ nhật 18/10', 'Mở sách, đọc 1 trang'))).toBeInTheDocument();
  });
});

describe('Xong and the other ways out', () => {
  it('Xong with nothing typed saves the week once, says so, and returns to the opener', async () => {
    await openReview();
    click(r.done);
    click(r.done); // a second tap must not record or pop again
    await settle();
    expect(hashPath()).toBe('/identities');
    expect(review()).toEqual({ week: WEEK, at: expect.any(String) });
    expect(toast()?.text).toBe(r.saved);
  });

  it('back without saving keeps the Ngày offer hidden for the week and saves nothing', async () => {
    await openReview();
    click(copy.common.back);
    await settle();
    expect(hashPath()).toBe('/identities');
    expect(review()).toBeUndefined();
    expect(store().progress.reviewDismissedWeek).toBe(WEEK);
  });

  it('the system back with a typed note saves the note', async () => {
    await openReview();
    fireEvent.change(field(r.helpedLabel), { target: { value: 'Để sách sẵn trên bàn ăn từ tối' } });
    await goBack();
    expect(hashPath()).toBe('/identities');
    expect(review()?.helped).toBe('Để sách sẵn trên bàn ăn từ tối');
  });

  it('a deep link (no history) leaves for Bản thân with a replace', async () => {
    resetStores(reviewData());
    at(`/review/${WEEK}`, 0);
    renderApp();
    await settle();
    click(r.done);
    await settle();
    expect(hashPath()).toBe('/identities');
    expect(navStateNow().nepDepth).toBe(0);
  });
});

describe('the Ngày offer once R1 has been looked at (SPEC §14.2)', () => {
  const offer = () => screen.queryByRole('button', { name: r.offerOpen });

  it('goes as R1 opens, so it stays away after the app is closed with R1 on screen', async () => {
    resetStores(reviewData());
    at('/', 0);
    renderApp();
    await settle();
    expect(offer()).toBeInTheDocument();
    fireEvent.click(offer() as HTMLElement);
    await settle();
    expect(hashPath()).toBe(`/review/${WEEK}`);
    // A swipe-away or an OS kill never unmounts R1: what was saved while it was on screen is all there is.
    const stored = store();
    expect(stored.progress.reviewDismissedWeek).toBe(WEEK);
    expect(stored.weeklyReviews[WEEK]).toBeUndefined();

    cleanup();
    await act(async () => {
      await Promise.resolve();
    });
    resetStores(stored);
    at('/', 0); // an installed app relaunches at its start_url
    renderApp();
    await settle();
    expect(screen.getByRole('heading', { level: 1 })).toBeInTheDocument();
    expect(offer()).not.toBeInTheDocument();
  });

  /** Ngày with a check-off of h1 and its toast, then R1 opened from the offer. */
  async function checkOffThenOpen() {
    resetStores(reviewData());
    at('/', 0);
    renderApp();
    await settle();
    fireEvent.click(button(copy.today.checkLabel('Mở sách, đọc 1 trang')));
    await settle();
    const snapshot = useAppStore.getState().undo;
    expect(snapshot).not.toBeNull();
    fireEvent.click(offer() as HTMLElement);
    await settle();
    expect(store().progress.reviewDismissedWeek).toBe(WEEK);
    expect(useAppStore.getState().undo?.label).toBe(snapshot?.label);
  }

  it('keeps a check-off’s Hoàn tác from Ngày working, and an undo with R1 on screen keeps the offer away', async () => {
    await checkOffThenOpen();
    click(copy.common.undo);
    await settle();
    expect(store().checkIns[`h1|${TODAY}`]).toBeUndefined();
    // Already saved without the offer, so an app killed now relaunches without it too.
    expect(store().progress.reviewDismissedWeek).toBe(WEEK);
    click(copy.common.back);
    await settle();
    expect(hashPath()).toBe('/');
    expect(offer()).not.toBeInTheDocument();
  });

  it('that Hoàn tác tapped on Ngày after leaving R1 takes back the check-off but not the look', async () => {
    await checkOffThenOpen();
    click(copy.common.back);
    await settle();
    expect(hashPath()).toBe('/');
    expect(offer()).not.toBeInTheDocument();
    click(copy.common.undo);
    await settle();
    expect(store().checkIns[`h1|${TODAY}`]).toBeUndefined();
    expect(store().progress.reviewDismissedWeek).toBe(WEEK);
    expect(offer()).not.toBeInTheDocument();
  });

  it('a past week in notes mode dismisses nothing', async () => {
    const past: WeeklyReview = { week: LAST_WEEK, at: '2026-10-11T14:00:00.000Z', next: 'Giãn cơ ngay khi thay quần áo' };
    await openReview({ week: LAST_WEEK, data: reviewData({ data: { weeklyReviews: { [LAST_WEEK]: past } } }) });
    expect(title()).toHaveTextContent(r.titlePast('05/10', '11/10'));
    expect(store().progress.reviewDismissedWeek).toBeUndefined();
  });
});

describe('the notes', () => {
  it('save on blur and on Enter; the first non-empty one creates the record; clearing clears', async () => {
    await openReview();
    const helped = field(r.helpedLabel);
    expect(helped).toHaveAttribute('placeholder', r.helpedPlaceholder);
    expect(helped).toHaveAttribute('autocapitalize', 'sentences');

    fireEvent.change(helped, { target: { value: '   ' } });
    fireEvent.blur(helped);
    expect(review()).toBeUndefined(); // a blank field never creates the week's record

    fireEvent.change(helped, { target: { value: '  Để sách sẵn trên bàn ăn  ' } });
    fireEvent.blur(helped);
    expect(review()?.helped).toBe('Để sách sẵn trên bàn ăn');
    expect(helped).toHaveValue('Để sách sẵn trên bàn ăn');

    const next = field(r.nextLabel);
    next.focus();
    fireEvent.change(next, { target: { value: 'Giãn cơ ngay sau khi thay quần áo' } });
    fireEvent.keyDown(next, { key: 'Enter' });
    expect(review()?.next).toBe('Giãn cơ ngay sau khi thay quần áo');

    fireEvent.change(helped, { target: { value: '' } });
    fireEvent.blur(helped);
    expect(review()?.helped).toBeUndefined();
    expect(review()?.next).toBe('Giãn cơ ngay sau khi thay quần áo');
  });

  it('cap a note at 200 characters', async () => {
    await openReview();
    const hard = field(r.hardLabel);
    fireEvent.change(hard, { target: { value: 'a'.repeat(250) } });
    fireEvent.blur(hard);
    expect(review()?.hard).toHaveLength(200);
    expect(hard).toHaveValue('a'.repeat(200));
  });

  it('unpin the footer while a note has focus, so the keyboard does not cover the next field', async () => {
    await openReview();
    const footer = () => button(r.done).parentElement as HTMLElement;
    expect(footer().className).not.toMatch(/footerStatic/);
    fireEvent.focus(field(r.hardLabel));
    expect(footer().className).toMatch(/footerStatic/);
    fireEvent.blur(field(r.hardLabel), { relatedTarget: field(r.nextLabel) });
    fireEvent.focus(field(r.nextLabel));
    expect(footer().className).toMatch(/footerStatic/);
    fireEvent.blur(field(r.nextLabel));
    expect(footer().className).not.toMatch(/footerStatic/);
  });
});

describe('screens R1 opens, and coming back to it', () => {
  let top = 0;
  beforeEach(() => {
    top = 0;
    Object.defineProperty(document.documentElement, 'scrollTop', {
      configurable: true,
      get: () => top,
      set: (v: number) => {
        top = v;
      },
    });
  });
  afterEach(() => {
    Reflect.deleteProperty(document.documentElement, 'scrollTop');
  });

  it('a habit row opens its sheet; back lands on R1 at the same scroll, on that row, notes kept', async () => {
    await openReview();
    fireEvent.change(field(r.hardLabel), { target: { value: 'Hai tối về muộn' } });
    top = 420;
    click(/^Viết 1 dòng vào sổ/);
    await settle();
    expect(hashPath()).toBe('/habit/h3');
    expect(topDialog()).toBeInTheDocument();
    expect(review()?.hard).toBe('Hai tối về muộn');

    await goBack();
    expect(hashPath()).toBe(`/review/${WEEK}`);
    expect(top).toBe(420);
    expect(button(/^Viết 1 dòng vào sổ/)).toHaveFocus();
    expect(field(r.hardLabel)).toHaveValue('Hai tối về muộn');
    // R1 kept its own state through the replace: the opener's depth is still there for the re-run.
    expect(navStateNow().reviewBase).toBe(0);
    expect(navStateNow().nepDepth).toBe(1);
  });

  it('an identity row opens its screen and back returns to that row', async () => {
    await openReview();
    click('Sửa câu: Tôi là người giữ sức khỏe');
    await settle();
    expect(hashPath()).toBe('/identities/i2');
    await goBack();
    expect(hashPath()).toBe(`/review/${WEEK}`);
    expect(button('Sửa câu: Tôi là người giữ sức khỏe')).toHaveFocus();
  });

  it('a plan whose review is due opens B3 directly, and B3’s back returns to R1', async () => {
    await openReview();
    top = 900;
    click(new RegExp(`^Bớt: ${PHONE}`));
    await settle();
    expect(hashPath()).toBe('/break/p1/reflect');
    click(copy.common.back);
    await settle();
    expect(hashPath()).toBe(`/review/${WEEK}`);
    expect(top).toBe(900);
    expect(button(new RegExp(`^Bớt: ${PHONE}`))).toHaveFocus();
  });

  it('"Vì sao nên nhìn lại?" opens the card, telling it which R1 it came from, and back returns', async () => {
    await openReview();
    fireEvent.click(screen.getByRole('link', { name: r.why }));
    await settle();
    expect(hashPath()).toBe('/about/nhin-lai');
    expect(navStateNow()).toMatchObject({ nepDepth: 2, fromReview: WEEK });
    await goBack();
    expect(hashPath()).toBe(`/review/${WEEK}`);
    expect(screen.getByRole('link', { name: r.why })).toHaveFocus();
  });

  it('the card’s own "Nhìn lại tuần" goes back to that R1 instead of stacking a second one', async () => {
    await openReview();
    fireEvent.click(screen.getByRole('link', { name: r.why }));
    await settle();
    click(copy.about.tools.review);
    await settle();
    expect(hashPath()).toBe(`/review/${WEEK}`);
    expect(navStateNow()).toMatchObject({ nepDepth: 1, reviewBase: 0 });
    expect(screen.getByRole('link', { name: r.why })).toHaveFocus();
    click(r.done);
    await settle();
    expect(hashPath()).toBe('/identities');
    expect(navStateNow().nepDepth).toBe(0);
  });

  it('any other plan opens its sheet B1', async () => {
    const data = reviewData();
    const p1 = data.breakPlans.p1;
    if (!p1) throw new Error('fixture');
    await openReview({ data: { ...data, breakPlans: { p1: { ...p1, reviewOn: '2026-10-30' } } } });
    click(new RegExp(`^Bớt: ${PHONE}`));
    await settle();
    expect(hashPath()).toBe('/break/p1');
  });

  it('leaving for another screen without a saved review still counts as having looked', async () => {
    await openReview();
    click('Sửa câu: Tôi là người đọc sách');
    await settle();
    expect(store().progress.reviewDismissedWeek).toBe(WEEK);
    await goBack();
    // R1 opens again from history: the guard does not look at the dismissal.
    expect(hashPath()).toBe(`/review/${WEEK}`);
  });
});

describe('advice buttons open the habit dialogs over R1', () => {
  it('Tăng cường độ pushes nothing; after a save the advice is recomputed and focus goes to the row', async () => {
    await openReview();
    const depth = navStateNow().nepDepth;
    // A click focuses the button it lands on (jsdom does not), so the dialog returns focus to it.
    const upgrade = button(r.habit.adviceName(r.habit.upgrade, 'Mở sách, đọc 1 trang'));
    upgrade.focus();
    fireEvent.click(upgrade);
    await settle();
    expect(hashPath()).toBe(`/review/${WEEK}`);
    expect(navStateNow().nepDepth).toBe(depth);
    const dialog = topDialog();
    fireEvent.change(within(dialog).getByRole('textbox'), { target: { value: 'Đọc 2 trang' } });
    fireEvent.click(within(dialog).getByRole('button', { name: copy.common.save }));
    await settle();
    expect(store().habits.h1?.levels.at(-1)?.text).toBe('Đọc 2 trang');
    expect(screen.queryByRole('button', { name: new RegExp(`^${r.habit.upgrade}:`, 'u') })).not.toBeInTheDocument();
    expect(button(/^Đọc 2 trang/)).toHaveFocus();
  });

  it('Giảm cường độ cancelled returns focus to the button that opened it', async () => {
    await openReview();
    const shrink = button(r.habit.adviceName(r.habit.shrink, 'Viết 1 dòng vào sổ'));
    shrink.focus();
    fireEvent.click(shrink);
    await settle();
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.common.cancel }));
    await settle();
    expect(document.querySelector('dialog[open]')).toBeNull();
    expect(button(r.habit.adviceName(r.habit.shrink, 'Viết 1 dòng vào sổ'))).toHaveFocus();
  });

  it('Giảm cường độ saved: the heavy feel stays with the old level, so the button goes', async () => {
    await openReview();
    const shrink = button(r.habit.adviceName(r.habit.shrink, 'Viết 1 dòng vào sổ'));
    shrink.focus();
    fireEvent.click(shrink);
    await settle();
    const dialog = topDialog();
    fireEvent.change(within(dialog).getByRole('textbox'), { target: { value: 'Mở sổ ra' } });
    fireEvent.click(within(dialog).getByRole('button', { name: copy.common.save }));
    await settle();
    expect(screen.queryByRole('button', { name: /^Giảm cường độ:/ })).not.toBeInTheDocument();
    expect(button(/^Mở sổ ra/)).toHaveFocus();
    expect(toast()?.text).toBe(copy.habit.level.shrinkDone);
  });
});

describe('the re-run hand-off', () => {
  it('counts as reviewed, pushes S1 carrying the opener’s depth, and S1’s back returns to R1', async () => {
    await openReview();
    fireEvent.change(field(r.nextLabel), { target: { value: 'Giãn cơ trước khi ăn tối' } });
    click(r.dayOpen);
    await settle();
    expect(hashPath()).toBe('/scorecard/again');
    expect(navStateNow().rerunBase).toBe(0);
    expect(navStateNow().nepDepth).toBe(2);
    expect(review()?.next).toBe('Giãn cơ trước khi ăn tối');

    await goBack();
    expect(hashPath()).toBe(`/review/${WEEK}`);
    expect(button(r.dayOpen)).toHaveFocus();
  });

  it('the whole re-run ends where R1 was opened, never on R1, S1 or S2', async () => {
    await openReview();
    click(r.dayOpen);
    await settle();
    click(copy.scorecardRun.next);
    await settle();
    expect(hashPath()).toBe('/scorecard/again/rate');
    click(copy.scorecardRun.keepRest);
    await settle();
    expect(hashPath()).toMatch(/^\/scorecard\/runs\/[^/]+$/);
    expect(Object.keys(store().scorecardRuns)).toHaveLength(1);
    click(copy.scorecardRun.diff.done);
    await settle();
    expect(hashPath()).toBe('/identities');
    expect(navStateNow().nepDepth).toBe(0);
  });

  it('opened by a deep link, the re-run carries no base: S3 takes R1’s place and Xong lands on Bản thân', async () => {
    resetStores(reviewData());
    at(`/review/${WEEK}`, 0);
    renderApp();
    await settle();
    click(r.dayOpen);
    await settle();
    expect(hashPath()).toBe('/scorecard/again');
    expect(navStateNow().rerunBase).toBeUndefined();
    click(copy.scorecardRun.next);
    await settle();
    click(copy.scorecardRun.keepRest);
    await settle();
    expect(hashPath()).toMatch(/^\/scorecard\/runs\/[^/]+$/);
    expect(navStateNow().nepDepth).toBe(0);
    click(copy.scorecardRun.diff.done);
    await settle();
    expect(hashPath()).toBe('/identities');
    expect(navStateNow().nepDepth).toBe(0);
  });
});

describe('guards (checked once on mount, every redirect a replace)', () => {
  it.each([
    ['not a Monday', '2026-10-13'],
    ['not a date', 'tuan-truoc'],
    ['an old week never saved', '2026-09-28'],
    ['the week still running', TODAY],
  ])('%s -> Bản thân, with no toast', async (_label, week) => {
    await openReview({ week });
    expect(hashPath()).toBe('/identities');
    expect(navStateNow().nepDepth).toBe(1);
    expect(toast()).toBeNull();
  });

  it('a saved old week without a note -> Bản thân', async () => {
    const data = reviewData();
    await openReview({ week: LAST_WEEK, data: { ...data, weeklyReviews: { [LAST_WEEK]: { week: LAST_WEEK, at: '2026-10-11T14:00:00.000Z' } } } });
    expect(hashPath()).toBe('/identities');
  });

  it('saving on R1 never redirects it, even when the save changes what the guard would say', async () => {
    await openReview();
    fireEvent.change(field(r.helpedLabel), { target: { value: 'x' } });
    fireEvent.blur(field(r.helpedLabel));
    fireEvent.change(field(r.helpedLabel), { target: { value: '' } });
    fireEvent.blur(field(r.helpedLabel));
    await settle();
    expect(hashPath()).toBe(`/review/${WEEK}`);
  });
});

describe('notes mode (a past saved week with a note)', () => {
  const past: WeeklyReview = {
    week: LAST_WEEK,
    at: '2026-10-11T14:00:00.000Z',
    helped: 'Để sách sẵn trên bàn ăn từ tối',
    hard: 'Hai tối về muộn, quên giãn cơ',
    next: 'Giãn cơ ngay khi thay quần áo',
  };

  it('shows only what the user wrote, editable, and leaving it dismisses nothing', async () => {
    await openReview({ week: LAST_WEEK, data: reviewData({ data: { weeklyReviews: { [LAST_WEEK]: past } } }) });
    expect(title()).toHaveTextContent(r.titlePast('05/10', '11/10'));
    expect(title()).toHaveFocus();
    expect(screen.getByText(r.pastLead)).toBeInTheDocument();
    expect(field(r.helpedLabel)).toHaveValue(past.helped);
    expect(field(r.hardLabel)).toHaveValue(past.hard);
    expect(field(r.nextLabel)).toHaveValue(past.next);
    expect(screen.getByRole('link', { name: r.why })).toBeInTheDocument();

    for (const name of [r.weekHeading, r.plansHeading, r.dayHeading]) {
      expect(screen.queryByRole('heading', { name })).not.toBeInTheDocument();
    }
    expect(screen.queryByRole('img')).not.toBeInTheDocument();
    expect(screen.queryByRole('button', { name: copy.today.backfillDone })).not.toBeInTheDocument();
    expect(document.body.textContent).not.toMatch(/phiếu|Đã làm/u);

    fireEvent.change(field(r.hardLabel), { target: { value: 'Hai tối về muộn' } });
    fireEvent.blur(field(r.hardLabel));
    expect(store().weeklyReviews[LAST_WEEK]?.hard).toBe('Hai tối về muộn');

    click(copy.common.back);
    await settle();
    expect(hashPath()).toBe('/identities');
    expect(store().progress.reviewDismissedWeek).toBeUndefined();
  });

  it('Xong saves and returns', async () => {
    await openReview({ week: LAST_WEEK, data: reviewData({ data: { weeklyReviews: { [LAST_WEEK]: past } } }) });
    click(r.done);
    await settle();
    expect(hashPath()).toBe('/identities');
    expect(toast()?.text).toBe(r.saved);
  });
});

describe('the logical day rolling over while R1 is open', () => {
  it('keeps R1 on its week and never writes the review to another week', async () => {
    setFixedNow(new Date(2026, 9, 24, 23, 0)); // Saturday: last week (12/10) is still the review week
    await openReview();
    act(() => setFixedNow(new Date(2026, 9, 25, 9, 0))); // Sunday: this week (19/10) is now
    await settle();
    expect(title()).toHaveTextContent(r.title);
    expect(screen.getByText(r.lead('12/10', '18/10'))).toBeInTheDocument();
    click(r.done);
    await settle();
    expect(hashPath()).toBe('/identities');
    expect(store().weeklyReviews['2026-10-19']).toBeUndefined();
  });
});
