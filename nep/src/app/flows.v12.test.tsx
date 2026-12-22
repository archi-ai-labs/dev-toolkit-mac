// v1.2 end to end (SPEC §14.8 acceptance checklist), through the whole app under StrictMode on hash
// routing, over the demo built for the pinned day: the Ngày offer, R1 and the screens it opens, the
// Scorecard re-run from R1 and from Bản thân, the feel question on the toast and in the habit sheet,
// Bản thân and About, and a v2 document migrating on load. Each screen's own details are tested in
// its area; these walk the paths a person takes between them.
import { act, cleanup, fireEvent, screen, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('../platform/device', async (importOriginal) => {
  const real = await importOriginal<typeof import('../platform/device')>();
  return { ...real, registerServiceWorker: vi.fn(), checkForAppUpdate: vi.fn(), requestPersist: vi.fn(async () => true) };
});

import { vi as copy } from '../copy/vi';
import { byId, done, habit, keyed } from '../domain/__fixtures__/builders';
import { BASELINE_RUN_ID } from '../domain/migrations';
import { reflectHistory } from '../domain/review';
import { checkInKey } from '../domain/rhythm';
import { makeDemoData } from '../domain/seed';
import { logicalToday } from '../domain/time';
import { SCHEMA_VERSION, type AppData, type DateKey } from '../domain/types';
import { setFixedNow } from '../platform/clock';
import { newId } from '../platform/ids';
import { memoryKV } from '../platform/kv';
import { useAppStore } from '../store/appStore';
import { initPersistence, stopPersistence } from '../store/persistence';
import { at, day, goBack, hashPath, renderApp, resetStores, settle, store, toast, topDialog } from '../test/appHarness';

vi.setConfig({ testTimeout: 20_000 });

const r = copy.review;
const sr = copy.scorecardRun;
const f = copy.habit.feel;
const reflect = copy.identities.reflect;

const H1 = 'Mở sách, đọc 1 trang';
const H3 = 'Viết 1 dòng vào sổ';
const H4 = 'Trải thảm, giãn cơ 1 động tác';
const H5 = 'Rót cốc nước để sẵn cạnh giường';
const P1 = 'Lướt điện thoại trên giường';
const P2 = 'Xem YouTube trên sofa';

/** Local wall-clock times, so the logical day and minute hold in any TZ the suite runs in. */
const SUNDAY_18 = new Date(2026, 9, 25, 18, 0);
const SUNDAY_10 = new Date(2026, 9, 25, 10, 0);
/** 00:40 on the calendar Monday: with the day starting at 04:00 it is still Sunday 25/10. */
const MONDAY_0040 = new Date(2026, 9, 26, 0, 40);
const MONDAY = new Date(2026, 9, 19, 8, 0);
const TUESDAY = new Date(2026, 9, 20, 18, 0);
const THURSDAY = new Date(2026, 9, 22, 7, 40);
/** The default "Ngày mới bắt đầu lúc" (04:00), which the demo keeps. */
const DAY_START = 240;
/** The review week on Monday 19/10 (and any day to Saturday 24/10). */
const WEEK: DateKey = '2026-10-12';

afterEach(() => {
  setFixedNow(null);
  vi.restoreAllMocks();
});

/** The demo as the device would build it at `now` (on its logical day), opened at `path` on a fresh
 *  history entry of depth 0. */
async function openDemo(now: Date, path = '/day'): Promise<AppData> {
  setFixedNow(now);
  const data = makeDemoData(logicalToday(now, DAY_START), newId, now.toISOString());
  resetStores(data);
  useAppStore.setState({ profile: 'demo' });
  at(path, 0);
  renderApp();
  await settle();
  return data;
}

type Name = string | RegExp | ((accessibleName: string, element: Element) => boolean);
/** An item to tap (as on the sheets): a link named by its title, its line as the description. */
function itemWith(title: string, sub: string, scope: HTMLElement = document.body): HTMLElement {
  const el = within(scope).getByRole('link', { name: title });
  expect(el).toHaveAccessibleDescription(sub);
  return el;
}
const button = (name: Name) => screen.getByRole('button', { name });
const click = async (name: Name) => {
  fireEvent.click(button(name));
  await settle();
};
const depth = () => ((window.history.state ?? {}) as { nepDepth?: number }).nepDepth ?? 0;
const navState = () => (window.history.state ?? {}) as Record<string, unknown>;
const h1 = () => screen.getByRole('heading', { level: 1 });
const offerOpen = () => screen.queryByRole('button', { name: r.offerOpen });
const field = (label: string) => screen.getByRole('textbox', { name: label });

const habitIdOf = (data: AppData, text: string): string => {
  const h = Object.values(data.habits).find((x) => x.levels.some((l) => l.text === text));
  if (!h) throw new Error(`no demo habit "${text}"`);
  return h.id;
};

/** "Các lần nhìn lại trước" opened, as its rows read. */
function historyRows(): string[] {
  const toggle = button(reflect.history);
  if (toggle.getAttribute('aria-expanded') !== 'true') fireEvent.click(toggle);
  const list = document.getElementById(toggle.getAttribute('aria-controls') ?? '');
  if (!list) throw new Error('no history list');
  return within(list)
    .getAllByRole('button')
    .map((b) => b.textContent ?? '');
}

/** The page scrolls on the document; jsdom has no layout, so scrollTop is a plain value here. */
function mockScroll() {
  const s = { top: 0 };
  Object.defineProperty(document.documentElement, 'scrollTop', {
    configurable: true,
    get: () => s.top,
    set: (v: number) => {
      s.top = v;
    },
  });
  return s;
}
const unmockScroll = () => Reflect.deleteProperty(document.documentElement, 'scrollTop');

// -----------------------------------------------------------------------------------------------

describe('the Ngày offer (SPEC §14.2 "How the review is offered")', () => {
  it('Sunday 18:00: this week, in Sunday words, in the foot under "Thêm thói quen mới"', async () => {
    await openDemo(SUNDAY_18);
    expect(screen.getByText(r.offerSunday)).toBeInTheDocument();
    const add = button(copy.today.addHabit);
    // In the foot: after "Thêm thói quen mới" in document order.
    expect(add.compareDocumentPosition(button(r.offerOpen)) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    // Not a live region: offered, never announced.
    expect(screen.getByText(r.offerSunday).closest('[role="status"], [aria-live]')).toBeNull();

    await click(r.offerOpen);
    expect(hashPath()).toBe('/review/2026-10-19');
    expect(screen.getByText(r.leadToday('19/10'))).toBeInTheDocument();
  });

  it('Sunday 10:00: no offer yet', async () => {
    await openDemo(SUNDAY_10);
    expect(offerOpen()).toBeNull();
    expect(screen.queryByText(r.offerSunday)).toBeNull();
  });

  it('Monday: the offer for last week, in Monday words', async () => {
    await openDemo(MONDAY);
    expect(screen.getByText(r.offer)).toBeInTheDocument();
    await click(r.offerOpen);
    expect(hashPath()).toBe(`/review/${WEEK}`);
    expect(navState()).toMatchObject({ nepDepth: 1, reviewBase: 0 });
    expect(h1()).toHaveTextContent(r.title);
    expect(h1()).toHaveFocus();
    expect(screen.getByText(r.lead('12/10', '18/10'))).toBeInTheDocument();
  });

  it('Tuesday: no offer, and Bản thân still has the review', async () => {
    await openDemo(TUESDAY);
    expect(offerOpen()).toBeNull();
    cleanup();
    at('/identities', 0);
    renderApp();
    await settle();
    expect(itemWith(reflect.topRow, reflect.topSub('12/10', '18/10'))).toBeInTheDocument();
  });

  it('00:40 on a calendar Monday is still Sunday: the offer and R1 are for the week ending today', async () => {
    await openDemo(MONDAY_0040);
    expect(screen.getByText(r.offerSunday)).toBeInTheDocument();
    await click(r.offerOpen);
    expect(hashPath()).toBe('/review/2026-10-19');
    expect(screen.getByText(r.leadToday('19/10'))).toBeInTheDocument();
  });

  it('"Để sau" is named for the review, quiets the week with a toast, and hands focus to "Thêm thói quen mới"', async () => {
    await openDemo(MONDAY);
    const later = button(r.offerLaterName);
    expect(later).toHaveTextContent(r.offerLater);
    later.focus();
    fireEvent.click(later);
    await settle();
    expect(toast()?.text).toBe(r.offerLaterToast);
    expect(offerOpen()).toBeNull();
    expect(button(copy.today.addHabit)).toHaveFocus();
    expect(store().progress.reviewDismissedWeek).toBe(WEEK);
    expect(store().weeklyReviews[WEEK]).toBeUndefined();

    // Bản thân keeps the review: the dismissal only quiets the pushed offer.
    cleanup();
    at('/identities', 0);
    renderApp();
    await settle();
    expect(itemWith(reflect.topRow, reflect.topSub('12/10', '18/10'))).toBeInTheDocument();
  });
});

// -----------------------------------------------------------------------------------------------

describe('R1 over the demo on Monday 19/10 (SPEC §14.8 "Demo R1 on Monday")', () => {
  let scroll: { top: number };
  beforeEach(() => {
    scroll = mockScroll();
  });
  afterEach(unmockScroll);

  /** Ngày, then the offer's "Nhìn lại tuần": R1 at depth 1 over Ngày. */
  async function openFromNgay() {
    const data = await openDemo(MONDAY);
    await click(r.offerOpen);
    expect(hashPath()).toBe(`/review/${WEEK}`);
    return data;
  }

  it('quotes last week’s plan, then H5’s unanswered day with no "Để sau"; answering it updates H5’s line', async () => {
    await openFromNgay();
    expect(screen.getByText(r.lastNext('Giãn cơ ngay khi thay quần áo'))).toBeInTheDocument();
    expect(screen.getByText(copy.today.backfillYesterday(H5))).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: copy.today.backfillLater })).toBeNull();
    const h5Row = () => button(new RegExp(`^${H5}`));
    expect(h5Row()).toHaveAccessibleName(`${H5} ${r.habit.done(6)}`);

    await click(copy.today.backfillDone);
    expect(screen.queryByText(copy.today.backfillYesterday(H5))).toBeNull();
    expect(h5Row()).toHaveAccessibleName(`${H5} ${r.habit.done(7)}`);
    // The block went with the focused button: focus moved on, not to <body>.
    expect(document.activeElement).not.toBe(document.body);
  });

  it('draws each identity’s week as a strip of strokes and counts only the cumulative votes', async () => {
    const data = await openFromNgay();
    const identities = Object.values(data.identities);
    expect(identities).toHaveLength(3);
    for (const i of identities) expect(button(r.identityEditName(i.statement))).toBeInTheDocument();
    const strips = screen.getAllByRole('img', { name: / lần là người .+, \d+ lần trong tuần qua$/u });
    expect(strips.length).toBeGreaterThan(0);
    expect(screen.getAllByText(/^Tổng cộng \d+ lần là người này(, không mất lần nào)?\.$/u)).toHaveLength(3);
    // Reflection, not a report card.
    expect(document.body.textContent).not.toMatch(/trong 7|\/7|%|tốt nhất|tuần trước có/u);
    expect(screen.getByText(r.identityNote)).toBeInTheDocument();
  });

  it('H1’s "Tăng cường độ" opens the dialog over R1 without a push; H4 says it was missed twice', async () => {
    await openFromNgay();
    const upgrade = button(r.habit.adviceName(r.habit.upgrade, H1));
    upgrade.focus();
    fireEvent.click(upgrade);
    await settle();
    expect(hashPath()).toBe(`/review/${WEEK}`);
    expect(depth()).toBe(1);
    expect(within(topDialog()).getByRole('heading', { name: copy.habit.level.upgradeTitle })).toBeInTheDocument();
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.common.cancel }));
    await settle();
    expect(document.querySelector('dialog[open]')).toBeNull();
    expect(button(r.habit.adviceName(r.habit.upgrade, H1))).toHaveFocus();

    expect(button(new RegExp(`^${H4}`))).toHaveAccessibleName(`${H4} ${r.habit.nowMissedTwice}`);
    expect(screen.queryByRole('button', { name: r.habit.adviceName(r.habit.upgrade, H4) })).toBeNull();
  });

  it('P2 reads its avoidances, both slip notes and the check, and opens B1; P1 opens B3, whose back restores R1', async () => {
    await openFromNgay();
    const p2 = button(new RegExp(`^Bớt: ${P2}`));
    expect(p2).toHaveAccessibleName(
      `Bớt: ${P2} Đã tránh 2 lần trong tuần qua. ${copy.breakPlan.slipNotes('mệt sau giờ làm; vừa ăn tối xong')} ${copy.breakPlan.row.check}`,
    );
    fireEvent.click(p2);
    await settle();
    expect(hashPath()).toMatch(/^\/break\/[^/]+$/);
    await goBack();
    expect(hashPath()).toBe(`/review/${WEEK}`);

    const p1 = button(new RegExp(`^Bớt: ${P1}`));
    expect(p1.textContent).toMatch(/Đến lúc nhìn lại kế hoạch này\.$/u);
    scroll.top = 1100;
    fireEvent.click(p1);
    await settle();
    expect(hashPath()).toMatch(/^\/break\/[^/]+\/reflect$/);
    expect(depth()).toBe(2);
    await click(copy.common.back);
    expect(hashPath()).toBe(`/review/${WEEK}`);
    expect(depth()).toBe(1);
    expect(scroll.top).toBe(1100);
    expect(button(new RegExp(`^Bớt: ${P1}`))).toHaveFocus();
  });

  it('a habit row opens its sheet; back returns to R1 at the same scroll, on that row, with the typed note', async () => {
    const data = await openFromNgay();
    fireEvent.change(field(r.hardLabel), { target: { value: 'Hai tối về muộn' } });
    scroll.top = 640;
    await click(new RegExp(`^${H3}`));
    expect(hashPath()).toBe(`/habit/${habitIdOf(data, H3)}`);
    expect(topDialog()).toBeInTheDocument();

    await goBack();
    expect(hashPath()).toBe(`/review/${WEEK}`);
    expect(scroll.top).toBe(640);
    expect(button(new RegExp(`^${H3}`))).toHaveFocus();
    expect(field(r.hardLabel)).toHaveValue('Hai tối về muộn');
    expect(navState()).toMatchObject({ nepDepth: 1, reviewBase: 0 });
  });

  it('Xong with nothing typed saves, lands back on Ngày, and the offer is gone with no history row added', async () => {
    const data = await openFromNgay();
    const before = reflectHistory(data).length;
    await click(r.done);
    expect(hashPath()).toBe('/day');
    expect(depth()).toBe(0);
    expect(toast()?.text).toBe(r.saved);
    expect(store().weeklyReviews[WEEK]).toMatchObject({ week: WEEK });
    expect(offerOpen()).toBeNull();
    expect(reflectHistory(store())).toHaveLength(before);

    cleanup();
    at('/identities', 0);
    renderApp();
    await settle();
    expect(screen.queryByRole('link', { name: reflect.topRow })).toBeNull();
    expect(historyRows()).toEqual([reflect.historyWeek('05/10', '11/10'), reflect.historyRun('19/09/2026')]);
  });

  it('back without saving hides the Ngày offer for the week, and Bản thân still shows the top row', async () => {
    await openFromNgay();
    await click(copy.common.back);
    expect(hashPath()).toBe('/day');
    expect(offerOpen()).toBeNull();
    expect(store().progress.reviewDismissedWeek).toBe(WEEK);
    expect(store().weeklyReviews[WEEK]).toBeUndefined();

    cleanup();
    at('/identities', 0);
    renderApp();
    await settle();
    expect(itemWith(reflect.topRow, reflect.topSub('12/10', '18/10'))).toBeInTheDocument();
  });

  it('a typed note puts the week under "Các lần nhìn lại trước", and the next week it reopens in notes mode', async () => {
    await openFromNgay();
    fireEvent.change(field(r.nextLabel), { target: { value: 'Uống nước trước khi ăn tối' } });
    await click(r.done);
    expect(store().weeklyReviews[WEEK]?.next).toBe('Uống nước trước khi ăn tối');
    const kept = store();
    cleanup();

    // Monday a week later: last week is history, opened from Bản thân.
    setFixedNow(new Date(2026, 9, 26, 8, 0));
    resetStores(kept);
    at('/identities', 0);
    renderApp();
    await settle();
    expect(historyRows()[0]).toBe(reflect.historyWeek('12/10', '18/10'));
    await click(reflect.historyWeek('12/10', '18/10'));
    expect(hashPath()).toBe(`/review/${WEEK}`);
    expect(h1()).toHaveTextContent(r.titlePast('12/10', '18/10'));
    expect(field(r.nextLabel)).toHaveValue('Uống nước trước khi ăn tối');
    expect(screen.queryByRole('img')).toBeNull();
    expect(screen.queryByRole('heading', { name: r.weekHeading })).toBeNull();
    expect(screen.queryByText(/phiếu/u)).toBeNull();
  });

  it('an old week that was never saved redirects to Bản thân when opened by URL', async () => {
    await openDemo(MONDAY, '/review/2026-09-28');
    expect(hashPath()).toBe('/identities');
    expect(toast()).toBeNull();
  });
});

// -----------------------------------------------------------------------------------------------

describe('the Scorecard re-run (SPEC §14.8 "Scorecard re-run")', () => {
  it('from R1: counts as reviewed, S1 back returns to R1, then S2 to S3 and Xong lands on Ngày', async () => {
    await openDemo(MONDAY);
    await click(r.offerOpen);
    expect(screen.getByText(r.dayDue('19/09/2026'))).toBeInTheDocument();

    await click(r.dayOpen);
    expect(hashPath()).toBe('/scorecard/again');
    expect(depth()).toBe(2);
    expect(navState()).toMatchObject({ rerunBase: 0 });
    expect(screen.getByRole('progressbar', { name: copy.common.stepOf(1, 2) })).toBeInTheDocument();
    expect(h1()).toHaveTextContent(sr.listTitle);
    expect(screen.getByText(sr.listLead('19/09/2026'))).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: copy.onboarding.editDay.rerate })).toBeNull();
    expect(store().weeklyReviews[WEEK]).toBeDefined();

    await click(copy.common.back);
    expect(hashPath()).toBe(`/review/${WEEK}`);
    expect(button(r.dayOpen)).toHaveFocus();

    await click(r.dayOpen);
    await click(sr.next);
    expect(hashPath()).toBe('/scorecard/again/rate');
    expect(depth()).toBe(3);
    expect(screen.getByRole('progressbar', { name: copy.common.stepOf(2, 2) })).toBeInTheDocument();
    // The current rating is checked; no previous-run rating is shown.
    expect(screen.getByRole('radio', { name: copy.common.ratingLabel['='] })).toHaveAttribute('aria-checked', 'true');
    expect(screen.queryByText(/Lần trước/u)).toBeNull();

    const runsBefore = Object.keys(store().scorecardRuns).length;
    await click(copy.onboarding.rate.skip);
    await click(copy.onboarding.rate.skip);
    expect(screen.getByText(copy.onboarding.rate.counter(3, 20))).toBeInTheDocument();
    await click(sr.keepRest);
    expect(hashPath()).toMatch(/^\/scorecard\/runs\/[^/]+$/);
    expect(depth()).toBe(1);
    expect(Object.keys(store().scorecardRuns)).toHaveLength(runsBefore + 1);
    expect(h1()).toHaveTextContent(sr.diff.title);
    expect(h1()).toHaveFocus();

    await click(sr.diff.done);
    expect(hashPath()).toBe('/day');
    expect(depth()).toBe(0);
    expect(offerOpen()).toBeNull();
  });

  it('from Bản thân: S2 finishes with "Xem thay đổi", and S3’s Xong lands on Bản thân, never on S1 or S2', async () => {
    await openDemo(MONDAY, '/identities');
    const section = screen.getByRole('region', { name: reflect.heading });
    fireEvent.click(itemWith(reflect.day, reflect.daySub('19/09/2026'), section));
    await settle();
    expect(hashPath()).toBe('/scorecard/again');
    expect(navState()).toMatchObject({ nepDepth: 1, rerunBase: 0 });
    await click(sr.next);
    // Rate every entry by keeping its rating: on the last one the primary is "Xem thay đổi".
    for (let i = 0; i < 20; i++) await click(copy.onboarding.rate.skip);
    expect(button(sr.finish)).toBeInTheDocument();
    await click(sr.finish);
    expect(hashPath()).toMatch(/^\/scorecard\/runs\/[^/]+$/);
    expect(depth()).toBe(1);
    // Nothing was re-rated, so only the habits and plans started since the last run are named.
    expect(screen.queryByRole('heading', { name: sr.diff.changed })).toBeNull();
    expect(screen.getByText(sr.diff.note)).toBeInTheDocument();

    await click(sr.diff.done);
    expect(hashPath()).toBe('/identities');
    expect(depth()).toBe(0);
    // Today's run is now the latest and has a history row of its own; the baseline never does.
    const again = screen.getByRole('region', { name: reflect.heading });
    expect(itemWith(reflect.day, reflect.daySub('19/10/2026'), again)).toBeInTheDocument();
    expect(historyRows()).toEqual([
      reflect.historyRun('19/10/2026'),
      reflect.historyWeek('05/10', '11/10'),
      reflect.historyRun('19/09/2026'),
    ]);
  });

  it('the demo history row shows the R0 -> R1 diff, with no before or after counts, and back lands on Bản thân', async () => {
    await openDemo(MONDAY, '/identities');
    const rows = historyRows();
    expect(rows).toEqual([reflect.historyWeek('05/10', '11/10'), reflect.historyRun('19/09/2026')]);
    await click(reflect.historyRun('19/09/2026'));
    expect(hashPath()).toMatch(/^\/scorecard\/runs\/[^/]+$/);
    expect(depth()).toBe(1);
    expect(screen.getByText(sr.diff.lead('08/09/2026'))).toBeInTheDocument();

    const group = (heading: string) =>
      within(screen.getByRole('list', { name: heading }))
        .getAllByRole('listitem')
        .map((li) => li.textContent);
    expect(group(sr.diff.changed)).toEqual([
      `+Ăn tối ${sr.diff.fromTo('không giúp, cũng không cản', 'có giúp')}`,
      `+Lên giường ${sr.diff.fromTo('không giúp, cũng không cản', 'có giúp')}`,
    ]);
    expect(group(sr.diff.added)).toEqual([`=Về đến nhà ${sr.diff.addedRating('không giúp, cũng không cản')}`]);
    expect(group(sr.diff.gone)).toEqual([`−Xem điện thoại lúc ăn sáng ${sr.diff.from('đi ngược')}`]);
    expect(group(sr.diff.habitsAdded)).toEqual([H1, H4]);
    expect(screen.getByText(sr.diff.unchanged(17))).toBeInTheDocument();
    expect(screen.getByText(sr.diff.note)).toBeInTheDocument();
    expect(screen.queryByText(/^\d+ việc có giúp/u)).toBeNull();
    expect(screen.queryByRole('button', { name: /Ăn tối/u })).toBeNull();

    await click(sr.diff.done);
    expect(hashPath()).toBe('/identities');
    expect(depth()).toBe(0);
  });
});

// -----------------------------------------------------------------------------------------------

describe('the feel question over the demo on Thursday (SPEC §14.8 "Feel rating")', () => {
  const checkOf = (action: string) => button(copy.today.checkLabel(action));
  const toastGroup = () => screen.getByRole('group', { name: f.askToast });
  /** The habit sheet from the row's label on Ngày ("Sau khi …: {action}"). */
  const openSheetOf = async (action: string) => {
    fireEvent.click(button((name) => /^(Sau khi|Khi) /u.test(name) && name.endsWith(`: ${action}`)));
    await settle();
    return topDialog();
  };
  /** Cường độ, from its item on the sheet's main page; the advice and the recent feels live there. */
  const openLevel = async () => {
    fireEvent.click(within(topDialog()).getByRole('link', { name: copy.habit.sheet.pages.muc }));
    await settle();
    return topDialog();
  };
  const backToMain = async () => {
    fireEvent.click(within(topDialog()).getByRole('button', { name: /^Quay lại /u }));
    await settle();
    return topDialog();
  };

  it('H1 never asks; H5 asks with three choices that toggle in place; H4 right after gets the plain toast', async () => {
    const data = await openDemo(THURSDAY);
    const h5 = checkInKey(habitIdOf(data, H5), '2026-10-22');
    fireEvent.click(checkOf(H1));
    expect(toast()?.text).toBe(copy.today.logged(H1));
    expect(screen.queryByRole('group', { name: f.askToast })).toBeNull();

    fireEvent.click(checkOf(H5));
    expect(toast()?.text).toBe(`Đã ghi: ${H5}. Hôm nay bạn thấy việc này nhẹ hay nặng?`);
    const asked = toast();
    const choices = within(toastGroup()).getAllByRole('button');
    expect(choices.map((b) => b.textContent)).toEqual([f.options.light, f.options.right, f.options.heavy]);
    expect(choices.every((b) => b.getAttribute('aria-pressed') === 'false')).toBe(true);
    expect(store().checkIns[h5]).toMatchObject({ status: 'done', feelAsked: true });

    fireEvent.click(within(toastGroup()).getByRole('button', { name: f.options.light }));
    expect(within(toastGroup()).getByRole('button', { name: f.options.light })).toHaveAttribute('aria-pressed', 'true');
    fireEvent.click(within(toastGroup()).getByRole('button', { name: f.options.heavy }));
    expect(store().checkIns[h5]).toMatchObject({ feel: 'heavy' });
    expect(within(toastGroup()).getByRole('button', { name: f.options.light })).toHaveAttribute('aria-pressed', 'false');
    fireEvent.click(within(toastGroup()).getByRole('button', { name: f.options.heavy }));
    expect(store().checkIns[h5]).not.toHaveProperty('feel');
    // A choice never dismisses or replaces the toast, so its timer runs on.
    expect(toast()).toBe(asked);

    fireEvent.click(checkOf(H4));
    expect(toast()?.text).toBe(copy.today.logged(H4));
    expect(screen.queryByRole('group', { name: f.askToast })).toBeNull();
  });

  it('Hoàn tác removes the check-in with its feel, and the next check-off asks again', async () => {
    const data = await openDemo(THURSDAY);
    const h5 = checkInKey(habitIdOf(data, H5), '2026-10-22');
    fireEvent.click(checkOf(H5));
    fireEvent.click(within(toastGroup()).getByRole('button', { name: f.options.right }));
    expect(store().checkIns[h5]).toMatchObject({ feel: 'right', feelAsked: true });
    await click(copy.common.undo);
    expect(store().checkIns[h5]).toBeUndefined();
    expect(screen.queryByRole('group', { name: f.askToast })).toBeNull();

    fireEvent.click(checkOf(H5));
    expect(toast()?.choices).toMatchObject({ habitId: habitIdOf(data, H5), date: '2026-10-22' });
    expect(toastGroup()).toBeInTheDocument();
  });

  it('the sheet’s Đã làm asks in the sheet: plain toast, group open; a rating shows as the recent line', async () => {
    const data = await openDemo(THURSDAY);
    const h5 = checkInKey(habitIdOf(data, H5), '2026-10-22');
    await openSheetOf(H5);
    let sheet = await openLevel();
    expect(within(sheet).getByText(f.recent(`${f.spoken.right} 1 lần`))).toBeInTheDocument();
    sheet = await backToMain();
    fireEvent.click(within(sheet).getByRole('button', { name: copy.habit.today.markDone }));
    await settle();
    sheet = topDialog();
    expect(toast()?.text).toBe(copy.habit.today.logged(H5));
    expect(toast()?.choices).toBeUndefined();
    expect(store().checkIns[h5]).toMatchObject({ status: 'done', feelAsked: true });
    expect(within(sheet).getByRole('button', { name: f.reveal })).toHaveAttribute('aria-expanded', 'true');
    const group = within(sheet).getByRole('group', { name: f.ask });
    fireEvent.click(within(group).getByRole('button', { name: f.options.right }));
    expect(within(group).getByRole('button', { name: f.options.right })).toHaveAttribute('aria-pressed', 'true');
    // A plain unlabelled change: no toast of its own, and the check-off's Hoàn tác goes.
    expect(toast()?.actions ?? []).toEqual([]);
    sheet = await openLevel();
    expect(within(sheet).getByText(f.recent(`${f.spoken.right} 2 lần`))).toBeInTheDocument();
    expect(within(sheet).getByRole('link', { name: f.why })).toHaveAttribute('href', '#/about/vua-suc');
  });

  it('Cường độ: H1 the light upgrade with Tăng cường độ, H3 only the heavy shrink, H4 (amber) no Tăng cường độ and no advice', async () => {
    const open = async (text: string) => {
      cleanup();
      await openDemo(THURSDAY);
      await openSheetOf(text);
      return openLevel();
    };
    const l = copy.habit.level;

    let sheet = await open(H1);
    expect(within(sheet).getByText(/^Bản 2 phút nhẹ là để dễ bắt đầu\./u)).toBeInTheDocument();
    expect(within(sheet).getByRole('button', { name: l.upgrade })).toBeInTheDocument();
    expect(within(sheet).getByRole('button', { name: l.shrink })).toBeInTheDocument();

    sheet = await open(H3);
    expect(within(sheet).getByText(f.adviceHeavy)).toBeInTheDocument();
    expect(within(sheet).queryByRole('button', { name: l.upgrade })).toBeNull();
    expect(within(sheet).getByRole('button', { name: l.shrink })).toBeInTheDocument();

    cleanup();
    await openDemo(THURSDAY);
    expect(within(await openSheetOf(H4)).getByText(copy.habit.missedTwice.text)).toBeInTheDocument();
    sheet = await openLevel();
    expect(within(sheet).queryByRole('button', { name: l.upgrade })).toBeNull();
    for (const line of [f.adviceHeavy, f.adviceCue, /^Bản 2 phút nhẹ là để/u, /^Hai lần gần đây bạn thấy/u]) {
      expect(within(sheet).queryByText(line)).toBeNull();
    }
  });

  it('"Nặng quá" then Giảm cường độ the same day leaves no feel on the new level, asks no other habit that day, and asks again the next day', async () => {
    const data = await openDemo(THURSDAY);
    const id = habitIdOf(data, H5);
    fireEvent.click(checkOf(H5));
    fireEvent.click(within(toastGroup()).getByRole('button', { name: f.options.heavy }));

    await openSheetOf(H5);
    let sheet = await openLevel();
    expect(within(sheet).getByText(f.adviceHeavy)).toBeInTheDocument();
    fireEvent.click(within(sheet).getByRole('button', { name: copy.habit.level.shrink }));
    await settle();
    const dialog = topDialog();
    fireEvent.change(within(dialog).getByRole('textbox'), { target: { value: 'Rót nửa cốc nước' } });
    fireEvent.click(within(dialog).getByRole('button', { name: copy.common.save }));
    await settle();
    sheet = topDialog();
    expect(store().checkIns[checkInKey(id, '2026-10-22')]).toMatchObject({ status: 'done' });
    expect(store().checkIns[checkInKey(id, '2026-10-22')]).not.toHaveProperty('feel');
    expect(store().checkIns[checkInKey(id, '2026-10-22')]).not.toHaveProperty('feelAsked');
    expect(within(sheet).queryByText(f.adviceHeavy)).toBeNull();

    // The day's one ask stays used (progress.feelAskedOn), so H4 back on Ngày gets the plain toast.
    await goBack();
    await goBack();
    expect(hashPath()).toBe('/day');
    fireEvent.click(checkOf(H4));
    expect(toast()?.text).toBe(copy.today.logged(H4));
    expect(toast()?.choices).toBeUndefined();

    const kept = store();
    cleanup();
    setFixedNow(new Date(2026, 9, 23, 7, 40));
    resetStores(kept);
    at('/day', 0);
    renderApp();
    await settle();
    fireEvent.click(checkOf('Rót nửa cốc nước'));
    expect(toast()?.choices).toMatchObject({ habitId: id, date: '2026-10-23' });
  });
});

// -----------------------------------------------------------------------------------------------

describe('Bản thân and About (SPEC §14.8 "Bản thân, About and Cài đặt")', () => {
  it('Bản thân: the top row under the title, then "Nhìn lại" with the re-run row and "Các lần nhìn lại trước"', async () => {
    await openDemo(MONDAY, '/identities');
    const top = itemWith(reflect.topRow, reflect.topSub('12/10', '18/10'));
    expect(h1().compareDocumentPosition(top) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    const section = screen.getByRole('region', { name: reflect.heading });
    expect(itemWith(reflect.day, reflect.daySub('19/09/2026'), section)).toBeInTheDocument();
    expect(button(reflect.history)).toHaveAttribute('aria-expanded', 'false');
    expect(historyRows()).toEqual([reflect.historyWeek('05/10', '11/10'), reflect.historyRun('19/09/2026')]);

    fireEvent.click(itemWith(reflect.topRow, reflect.topSub('12/10', '18/10')));
    await settle();
    expect(hashPath()).toBe(`/review/${WEEK}`);
    expect(navState()).toMatchObject({ nepDepth: 1, reviewBase: 0 });
  });

  it('About lists Vừa sức and Nhìn lại in order; Nhìn lại’s tool opens R1, Vừa sức has none', async () => {
    await openDemo(MONDAY, '/about');
    const links = screen.getAllByRole('link').map((a) => a.textContent ?? '');
    const at5 = links.indexOf(copy.about.cards['vua-suc'].title);
    expect(at5).toBe(links.indexOf(copy.about.cards['hai-phut'].title) + 1);
    expect(links.indexOf(copy.about.cards['nhin-lai'].title)).toBe(links.indexOf(copy.about.cards.bot.title) + 1);

    fireEvent.click(screen.getByRole('link', { name: copy.about.cards['vua-suc'].title }));
    await settle();
    expect(hashPath()).toBe('/about/vua-suc');
    expect(screen.queryByRole('button', { name: copy.about.tools.review })).toBeNull();
    await goBack();

    fireEvent.click(screen.getByRole('link', { name: copy.about.cards['nhin-lai'].title }));
    await settle();
    expect(depth()).toBe(1);
    await click(copy.about.tools.review);
    expect(hashPath()).toBe(`/review/${WEEK}`);
    expect(navState()).toMatchObject({ nepDepth: 2, reviewBase: 1 });
  });

  it('the review tool is hidden before any week is reviewable, and #/review then says so once', async () => {
    setFixedNow(MONDAY);
    // The only habit starts on Saturday 17/10, after the review week's Friday.
    resetStores(day({ habits: [habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: '2026-10-17' })] }));
    at('/about/nhin-lai', 0);
    renderApp();
    await settle();
    expect(h1()).toHaveTextContent(copy.about.cards['nhin-lai'].title);
    expect(screen.queryByRole('button', { name: copy.about.tools.review })).toBeNull();
    cleanup();

    at('/review', 1);
    renderApp();
    await settle();
    expect(hashPath()).toBe('/identities');
    expect(toast()?.text).toBe(r.notYet);
    expect(screen.queryByRole('link', { name: reflect.topRow })).toBeNull();
  });
});

// -----------------------------------------------------------------------------------------------

describe('a v2 document (SPEC §14.3 "What an existing v2 user gets")', () => {
  afterEach(() => stopPersistence());

  it('migrates on load with a premigrate backup and a baseline run, and nothing else on screen changes', async () => {
    setFixedNow(THURSDAY);
    // Last saved at 01:30 on 22/10 local time (UTC+7, from the check-in), before the 04:00 day start.
    const { weeklyReviews: _reviews, scorecardRuns: _runs, ...v3 } = day({
      data: {
        updatedAt: '2026-10-21T18:30:00.000Z',
        checkIns: keyed(done('h1', '2026-10-21')),
      },
    });
    const raw = JSON.stringify({ ...v3, schemaVersion: 2 });
    const kv = memoryKV({ 'nep:data:real': raw });
    await act(async () => {
      await initPersistence(kv);
    });
    expect(useAppStore.getState().status).toBe('ready');
    expect(store().schemaVersion).toBe(SCHEMA_VERSION);
    expect(await kv.get(`nep:backup:premigrate:${THURSDAY.toISOString()}`)).toBe(raw);
    expect(store().weeklyReviews).toEqual({});
    expect(store().scorecardRuns).toEqual({
      [BASELINE_RUN_ID]: {
        id: BASELINE_RUN_ID,
        kind: 'baseline',
        on: '2026-10-21',
        at: '2026-10-21T18:30:00.000Z',
        entries: [
          { id: 'wake', label: 'Thức dậy', rating: '=', role: 'wake' },
          { id: 'e1', label: 'Pha cà phê', rating: '=' },
          { id: 'e2', label: 'Ăn sáng', rating: '+' },
          { id: 'e3', label: 'Chạy xe đi làm', rating: '=' },
          { id: 'sleep', label: 'Đi ngủ', rating: '-', role: 'sleep' },
        ],
      },
    });
    expect(store().habits).toEqual(byId(...Object.values(v3.habits)));
    expect(store().checkIns).toEqual(v3.checkIns);

    at('/day', 0);
    renderApp();
    await settle();
    expect(button(copy.today.checkLabel(H1))).toBeInTheDocument();
    cleanup();

    // The baseline dates the re-run row and is the "before" of the next re-run, never a history row.
    at('/identities', 0);
    renderApp();
    await settle();
    const section = screen.getByRole('region', { name: reflect.heading });
    expect(itemWith(reflect.day, reflect.daySub('21/10/2026'), section)).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: reflect.history })).toBeNull();
  });
});
