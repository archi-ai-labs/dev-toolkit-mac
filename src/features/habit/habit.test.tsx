import { cleanup, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { vi as copy } from '../../copy/vi';
import { appData, byId, done, entry, habit, identity, keyed, missed, skipped } from '../../domain/__fixtures__/builders';
import { habitStats } from '../../domain/rhythm';
import { addDays, diffDays } from '../../domain/time';
import type { AppData, CheckIn, Feel, Habit, HabitStats } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { useAppStore } from '../../store/appStore';
import { useUIStore } from '../../store/uiStore';
import { HabitEdit } from './HabitEdit';
import { HabitSheet } from './HabitSheet';
import { LevelSection } from './LevelSection';
import { MissedTwiceBlock } from './MissedTwiceBlock';

const startReanchor = vi.fn();
vi.mock('../wizard/start', () => ({ useStartHabit: () => vi.fn(), useStartReanchor: () => startReanchor }));
// The wizard owns the lever fields; here they only need to hand a new laws object back.
vi.mock('../wizard/LeversFields', () => ({
  LeversFields: (p: { onChange: (laws: object) => void }) => (
    <button type="button" onClick={() => p.onChange({ motive: 'đầu óc thư thả' })}>
      stub-levers
    </button>
  ),
}));

const h = copy.habit;
const TODAY = '2026-10-22'; // a Thursday
const NOW = new Date(2026, 9, 22, 7, 40);

function day(over: { habits?: Habit[]; checkIns?: CheckIn[]; data?: Partial<AppData> } = {}): AppData {
  const base = appData();
  return appData({
    identities: byId(identity('i1', { statement: 'đọc sách' }), identity('i2', { statement: 'giữ sức khỏe', order: 2 })),
    entries: byId(
      entry('wake', { role: 'wake', label: 'Chuông báo thức reo', kind: 'event', timeMin: 390, order: 1000 }),
      entry('e1', { label: 'Pha cà phê', timeMin: 420, order: 2000, location: 'bàn ăn' }),
      entry('e2', { label: 'Ăn sáng', timeMin: 435, order: 3000 }),
      entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1410, order: 1_000_000 }),
    ),
    habits: byId(...(over.habits ?? [habit('h1', { startDate: '2026-10-15' })])),
    checkIns: keyed(...(over.checkIns ?? [])),
    progress: { ...base.progress, onboardingStep: 'done', ratedAt: '2026-10-01T00:00:00.000Z' },
    ...over.data,
  });
}

/** Done 15–17, a confirmed miss on 18, done 19–21: one recovery, today pending. */
const WEEK: CheckIn[] = [
  done('h1', '2026-10-15'),
  done('h1', '2026-10-16'),
  done('h1', '2026-10-17'),
  missed('h1', '2026-10-18'),
  done('h1', '2026-10-19'),
  done('h1', '2026-10-20'),
  done('h1', '2026-10-21'),
];

function load(data: AppData) {
  useAppStore.setState({ status: 'ready', profile: 'real', data, undo: null, saveState: 'idle', storageKind: 'indexeddb' });
}

function openSheet(data: AppData, id = 'h1') {
  load(data);
  const onClose = vi.fn();
  const location = memoryLocation({ path: `/habit/${id}`, record: true });
  render(
    <Router hook={location.hook}>
      <HabitSheet id={id} onClose={onClose} />
    </Router>,
  );
  return { onClose, location };
}

const store = () => useAppStore.getState().data;
const toastText = () => useUIStore.getState().toast?.text;
const dialogNamed = (name: string) => screen.getByRole('dialog', { name });

beforeEach(() => {
  setFixedNow(NOW);
  startReanchor.mockReset();
  useUIStore.setState({ toast: null, insertion: null, expandedRuns: new Set() });
});
afterEach(() => setFixedNow(null));

const pages = h.sheet.pages;
/** Opens a page of the sheet from its item on the main page. */
const openPage = (name: string) => userEvent.click(screen.getByRole('link', { name }));
const item = (name: string) => screen.getByRole('link', { name });
/** The habit's icon beside the title, the way to Biểu tượng. */
const iconLink = () => screen.getByRole('link', { name: copy.icons.change });
const backToMain = () => userEvent.click(screen.getByRole('button', { name: h.sheet.backTo('Mở sách, đọc 1 trang') }));
/** The big number on Tiến độ, as read: "6 lần". */
const countText = () => screen.getByText(h.progress.unit).parentElement?.textContent;

describe('T1b main page', () => {
  it('titles the sheet with the habit and its icon, says when and where, and lists four pages with a line each', () => {
    openSheet(day({ checkIns: WEEK }));
    expect(screen.getByRole('heading', { level: 2, name: 'Mở sách, đọc 1 trang' })).toBeInTheDocument();
    expect(screen.getByText('Sau khi pha cà phê, ở bàn ăn')).toBeInTheDocument();
    expect(item(pages['tien-do'])).toHaveAccessibleDescription('Đã làm 6 lần');
    expect(item(pages.muc)).toHaveAccessibleDescription('Khi đã quen: Đọc sách 20 phút');
    expect(item(pages.meo)).toHaveAccessibleDescription(`${h.sheet.status.tipsMore} ${h.sheet.status.tipsPending(5)}`);
    expect(item(pages.chinh)).toHaveAccessibleDescription(h.sheet.status.manage);
    // The icon comes right after the title, then the items; Biểu tượng is no item of its own.
    expect(iconLink()).toHaveAccessibleDescription(copy.icons.line(undefined, 'book', 'square'));
    expect(iconLink()).toHaveAttribute('href', '#/habit/h1/bieu-tuong');
    expect(screen.getAllByRole('link').map((a) => a.getAttribute('aria-label'))).toEqual([
      copy.icons.change,
      pages['tien-do'],
      pages.muc,
      pages.meo,
      pages.chinh,
    ]);
    expect(item(pages.muc)).toHaveAttribute('href', '#/habit/h1/muc');
    expect(document.body.textContent).not.toMatch(/phiếu|chuỗi|streak/i);
  });

  it('Biểu tượng follows the habit’s text, then its behavior, until a pick', async () => {
    openSheet(day());
    await userEvent.click(iconLink());
    const auto = () => screen.getByRole('radio', { name: new RegExp(`^${copy.icons.auto}`) });
    expect(auto()).toBeChecked();
    expect(auto()).toHaveAccessibleName(new RegExp(copy.icons.autoNow(copy.icons.names.book)));
    await userEvent.click(screen.getByRole('radio', { name: copy.icons.names.journal }));
    expect(store().habits.h1?.icon).toBe('journal');
    await userEvent.click(screen.getByRole('radio', { name: copy.icons.plain('square') }));
    expect(store().habits.h1?.icon).toBe('dot');
    await userEvent.click(auto());
    expect(store().habits.h1).not.toHaveProperty('icon');
    // Back on the main page, focus returns to the icon it was opened from.
    await backToMain();
    expect(document.activeElement).toBe(iconLink());
    cleanup();
    // A two-minute text that names nothing falls back to the full behavior.
    openSheet(day({ habits: [habit('h1', { startDate: '2026-10-15', behavior: 'Chạy bộ 20 phút', levels: [{ from: '2026-10-15', text: 'Xỏ giày', reason: 'start' }] })] }));
    expect(iconLink()).toHaveAccessibleDescription(copy.icons.line(undefined, 'run', 'square'));
  });

  it('a page has the habit as its way back, and back on the main page focus returns to its item', async () => {
    const { location } = openSheet(day({ checkIns: WEEK }));
    await openPage(pages['tien-do']);
    expect(location.history?.at(-1)).toBe('/habit/h1/tien-do');
    expect(screen.getByRole('heading', { level: 2, name: pages['tien-do'] })).toHaveFocus();
    expect(screen.queryByRole('link', { name: pages.muc })).not.toBeInTheDocument();

    await backToMain();
    expect(location.history?.at(-1)).toBe('/habit/h1');
    expect(item(pages['tien-do'])).toHaveFocus();
  });

  it('Mẹo invites more tips with no number, counts the unused ones in yellow, then names the setup left; Cường độ names the advice', () => {
    const start = '2026-09-20';
    const reps = Array.from({ length: diffDays(TODAY, start) }, (_, i) => done('h1', addDays(start, i)));
    openSheet(
      day({
        habits: [
          habit('h1', {
            startDate: start,
            laws: { obvious: { cue: 'Đặt sách lên bàn ăn', taskId: 't1' }, motive: 'Thư thả' },
            tasks: [{ id: 't1', text: 'Đặt sách lên bàn ăn', lever: 'obvious', createdAt: '2026-09-20T00:00:00.000Z' }],
          }),
        ],
        checkIns: reps,
      }),
    );
    expect(item(pages.meo)).toHaveAccessibleDescription(`${h.sheet.status.tipsMore} Còn 3 mẹo chưa áp dụng`);
    expect(within(item(pages.meo)).getByText('3')).toHaveAttribute('aria-hidden', 'true');
    expect(item(pages.muc)).toHaveAccessibleDescription(h.sheet.status.upgrade);
  });

  it('Mẹo with all five tips: no yellow number, then the setup left, then "đủ 5 mẹo"', () => {
    const laws = {
      obvious: { cue: 'Đặt sách lên bàn ăn', taskId: 't1' },
      attractive: { kind: 'bundle', wanted: 'uống cà phê' },
      easy: { prep: 'Kẹp sẵn bút' },
      satisfying: { reward: 'Gạch chân câu hay' },
      motive: 'Thư thả',
    } as const;
    const task = { id: 't1', text: 'Đặt sách lên bàn ăn', lever: 'obvious', createdAt: '2026-10-15T00:00:00.000Z' } as const;
    openSheet(day({ habits: [habit('h1', { startDate: '2026-10-15', laws, tasks: [task] })] }));
    expect(item(pages.meo)).toHaveAccessibleDescription(h.sheet.status.tipsTasks(1));
    cleanup();
    openSheet(day({ habits: [habit('h1', { startDate: '2026-10-15', laws, tasks: [{ ...task, doneAt: '2026-10-16T00:00:00.000Z' }] })] }));
    expect(item(pages.meo)).toHaveAccessibleDescription(h.sheet.status.tipsAll);
  });
});

describe('T1b Hôm nay', () => {
  it('pending: Đã làm logs a two-minute rep with the check-off toast', async () => {
    openSheet(day({ checkIns: WEEK }));
    expect(screen.getByText(h.today.pending)).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: h.today.markDone }));
    expect(store().checkIns[`h1|${TODAY}`]).toMatchObject({ status: 'done', size: 'twoMinute' });
    expect(toastText()).toBe('Đã ghi: Mở sách, đọc 1 trang');
    expect(screen.getByText(h.today.done)).toBeInTheDocument();
    expect(item(pages['tien-do'])).toHaveAccessibleDescription('Đã làm 7 lần');
  });

  it('pending: Hôm nay nghỉ offers the four reasons and records a rest that is not a miss', async () => {
    openSheet(day({ checkIns: WEEK }));
    await userEvent.click(screen.getByRole('button', { name: h.today.rest }));
    for (const label of Object.values(h.today.restReasons)) expect(screen.getByRole('button', { name: label })).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: 'Ốm' }));
    expect(store().checkIns[`h1|${TODAY}`]).toMatchObject({ status: 'skipped', reason: 'sick' });
    expect(toastText()).toBe('Đã ghi: nghỉ hôm nay. Không tính là lỡ.');
    expect(screen.getByText('Hôm nay nghỉ: ốm.')).toBeInTheDocument();

    await userEvent.click(screen.getByRole('button', { name: h.today.unskip }));
    expect(store().checkIns[`h1|${TODAY}`]).toBeUndefined();
  });

  it('done: "Hôm nay làm nhiều hơn" toggles the size and Bỏ đánh dấu clears the day', async () => {
    openSheet(day({ checkIns: [...WEEK, done('h1', TODAY)] }));
    const more = screen.getByRole('button', { name: h.today.doMore });
    expect(more).toHaveAttribute('aria-pressed', 'false');
    await userEvent.click(more);
    expect(store().checkIns[`h1|${TODAY}`]).toMatchObject({ status: 'done', size: 'more' });
    expect(toastText()).toBe(h.today.doMoreDone);
    expect(screen.getByRole('button', { name: h.today.doMore })).toHaveAttribute('aria-pressed', 'true');
    await userEvent.click(screen.getByRole('button', { name: h.today.doMore }));
    expect(store().checkIns[`h1|${TODAY}`]).toMatchObject({ size: 'twoMinute' });

    await userEvent.click(screen.getByRole('button', { name: h.today.unmark }));
    expect(store().checkIns[`h1|${TODAY}`]).toBeUndefined();
    expect(toastText()).toBe(h.today.unmarked);
  });

  it('a day off the schedule still takes a bonus rep', async () => {
    // Weekdays only; 2026-10-24 is a Saturday.
    setFixedNow(new Date(2026, 9, 24, 9, 0));
    openSheet(day({ habits: [habit('h1', { startDate: '2026-10-15', schedules: [{ from: '2026-10-15', value: { kind: 'weekdays' } }] })] }));
    expect(screen.getByText(h.today.notScheduled)).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: h.today.markDone }));
    expect(store().checkIns['h1|2026-10-24']).toMatchObject({ status: 'done' });
  });
});

describe('T1b Tiến độ', () => {
  const week = () => screen.getByRole('list', { name: h.progress.thisWeek });

  it('one number for every rep so far, also before the first', async () => {
    openSheet(day({ checkIns: WEEK }));
    await openPage(pages['tien-do']);
    expect(countText()).toBe('6 lần');
    cleanup();
    openSheet(day({ habits: [habit('h1', { startDate: TODAY })] }));
    await openPage(pages['tien-do']);
    expect(countText()).toBe('0 lần');
  });

  it('this week: a mark per day over its weekday, "Nay" under today, and three marks named under it', async () => {
    openSheet(day({ checkIns: [...WEEK.filter((c) => c.date !== '2026-10-20'), done('h1', '2026-10-20', 'more')] }));
    await openPage(pages['tien-do']);
    const days = within(week()).getAllByRole('listitem');
    expect(days.map((d) => d.textContent)).toEqual(['T2', 'T3', 'T4', h.progress.today, 'T6', 'T7', 'CN']);
    expect(screen.getByRole('button', { name: 'Thứ Hai 19/10: đã làm' })).toHaveAttribute('data-shape', 'done');
    expect(screen.getByRole('button', { name: 'Thứ Ba 20/10: làm nhiều hơn' })).toHaveAttribute('data-shape', 'more');
    // Today, due and not logged, is the same open ring as a past day left open.
    expect(screen.getByRole('button', { name: 'Thứ Năm 22/10, hôm nay: chưa ghi' })).toHaveAttribute('data-shape', 'unconfirmed');
    expect(screen.getByRole('img', { name: 'Thứ Sáu 23/10: chưa tới' })).toHaveAttribute('data-shape', 'future');
    const legend = screen.getByRole('list', { name: h.calendar.legendName });
    expect(within(legend).getAllByRole('listitem').map((li) => li.textContent)).toEqual(['đã làm', 'lỡ', 'nghỉ']);
  });

  it('earlier weeks wait behind "Các tuần trước", newest first, and only days inside the backfill window are buttons', async () => {
    openSheet(day({ checkIns: [...WEEK.filter((c) => c.date !== '2026-10-16'), skipped('h1', '2026-10-16')] }));
    await openPage(pages['tien-do']);
    const toggle = screen.getByRole('button', { name: h.progress.earlier });
    expect(toggle).toHaveAttribute('aria-expanded', 'false');
    expect(screen.queryByRole('button', { name: 'Chủ nhật 18/10: lỡ' })).not.toBeInTheDocument();
    await userEvent.click(toggle);
    expect(toggle).toHaveAttribute('aria-expanded', 'true');
    expect(screen.getByRole('list', { name: h.progress.weekRange('12/10', '18/10') })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Chủ nhật 18/10: lỡ' })).toHaveAttribute('data-shape', 'missed');
    expect(screen.getByRole('button', { name: 'Thứ Sáu 16/10: nghỉ' })).toHaveAttribute('data-shape', 'skipped');
    // 8 days back is outside the window, and before the start: a dot, not tappable.
    expect(screen.getByRole('img', { name: h.calendar.cell('Thứ Tư 14/10', h.calendar.words.notScheduled) })).toHaveAttribute('data-shape', 'blank');
  });

  it('offers only the weeks since the habit started, at most 4 before this one', async () => {
    openSheet(day({ habits: [habit('h1', { startDate: '2026-10-21' })] }));
    await openPage(pages['tien-do']);
    expect(screen.queryByRole('button', { name: h.progress.earlier })).not.toBeInTheDocument();
    cleanup();
    openSheet(day({ habits: [habit('h1', { startDate: '2026-06-01' })] }));
    await openPage(pages['tien-do']);
    await userEvent.click(screen.getByRole('button', { name: h.progress.earlier }));
    const ranges = screen.getAllByRole('heading', { level: 4 }).map((el) => el.textContent);
    expect(ranges).toEqual(['12/10 – 18/10', '05/10 – 11/10', '28/09 – 04/10', '21/09 – 27/09']);
  });

  it('a past day opens the menu: Lỡ records a miss, Chưa ghi clears it', async () => {
    openSheet(day({ checkIns: WEEK }));
    await openPage(pages['tien-do']);
    await userEvent.click(screen.getByRole('button', { name: 'Thứ Ba 20/10: đã làm' }));
    const menu = dialogNamed('Thứ Ba 20/10: đã làm');
    for (const label of Object.values(h.calendar.menu)) expect(within(menu).getByRole('button', { name: label })).toBeInTheDocument();
    await userEvent.click(within(menu).getByRole('button', { name: h.calendar.menu.missed }));
    expect(store().checkIns['h1|2026-10-20']).toMatchObject({ status: 'missed' });

    await userEvent.click(screen.getByRole('button', { name: 'Thứ Ba 20/10: lỡ' }));
    await userEvent.click(within(dialogNamed('Thứ Ba 20/10: lỡ')).getByRole('button', { name: h.calendar.menu.clear }));
    expect(store().checkIns['h1|2026-10-20']).toBeUndefined();
    expect(screen.getByRole('button', { name: 'Thứ Ba 20/10: chưa ghi' })).toHaveAttribute('data-shape', 'unconfirmed');
  });
});

/** The bar on Cường độ: the value under "Bây giờ". */
const levelNow = () => screen.getByText(h.level.now).nextElementSibling?.textContent;

describe('T1b Cường độ', () => {
  it('Giảm cường độ asks for the smaller step, says what is missing, and saves a new level', async () => {
    openSheet(day({ checkIns: WEEK }));
    await openPage(pages.muc);
    expect(levelNow()).toBe('Mở sách, đọc 1 trang');
    expect(screen.getByText(h.level.later).nextElementSibling).toHaveTextContent('Đọc sách 20 phút');
    expect(screen.queryByRole('button', { name: h.level.upgrade })).not.toBeInTheDocument();

    await userEvent.click(screen.getByRole('button', { name: h.level.shrink }));
    const dialog = dialogNamed(h.level.shrinkTitle);
    const input = within(dialog).getByRole('textbox', { name: h.level.shrinkTitle });
    expect(input).toHaveAttribute('placeholder', h.level.shrinkPlaceholder);
    await userEvent.click(within(dialog).getByRole('button', { name: copy.common.save }));
    expect(screen.getByText(h.level.shrinkMissing)).toBeInTheDocument();

    await userEvent.type(input, 'Chỉ lấy sách ra khỏi giá');
    await userEvent.click(within(dialog).getByRole('button', { name: copy.common.save }));
    expect(store().habits.h1?.levels.at(-1)).toMatchObject({ from: TODAY, text: 'Chỉ lấy sách ra khỏi giá', reason: 'shrink' });
    expect(toastText()).toBe(h.level.shrinkDone);
    expect(levelNow()).toBe('Chỉ lấy sách ra khỏi giá');
  });

  it('offers Tăng cường độ after 12 of 14 and three weeks on the level, then hides it on the new level', async () => {
    const start = '2026-09-20';
    const reps = Array.from({ length: diffDays(TODAY, start) }, (_, i) => done('h1', addDays(start, i)));
    openSheet(day({ habits: [habit('h1', { startDate: start })], checkIns: reps }));
    await openPage(pages.muc);
    expect(screen.getByText(h.level.upgradeLine(14, 14))).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: h.level.upgrade }));
    const dialog = dialogNamed(h.level.upgradeTitle);
    const input = within(dialog).getByRole('textbox', { name: h.level.upgradeTitle });
    expect(input).toHaveAttribute('placeholder', 'Đọc sách 20 phút');
    expect(within(dialog).getByText(h.level.upgradeNote)).toBeInTheDocument();
    await userEvent.type(input, 'Đọc 2 trang{Enter}');
    expect(store().habits.h1?.levels.at(-1)).toMatchObject({ text: 'Đọc 2 trang', reason: 'upgrade' });
    expect(screen.queryByRole('button', { name: h.level.upgrade })).not.toBeInTheDocument();
  });

  it('the why link opens the two-minute card', async () => {
    const { location } = openSheet(day({ checkIns: WEEK }));
    await openPage(pages.muc);
    await userEvent.click(screen.getByRole('link', { name: h.actions.whyTwoMinutes }));
    expect(location.history?.at(-1)).toBe('/about/hai-phut');
  });
});

describe('T1b Mẹo cho dễ làm (the four laws and the motive)', () => {
  const card = (name: string) => screen.getByRole('region', { name });

  it('one card per tip: in use or not, why it helps, and the bar of tips in use; the motive is written in place', async () => {
    openSheet(day({ habits: [habit('h1', { startDate: '2026-10-15', laws: { satisfying: { reward: 'Gạch chân câu thích nhất' } } })] }));
    await openPage(pages.meo);
    expect(screen.getByText(h.levers.progress(1))).toBeInTheDocument();
    expect(within(card(h.levers.satisfying)).getByText('Gạch chân câu thích nhất')).toBeInTheDocument();
    expect(within(card(h.levers.satisfying)).getByText(h.levers.used)).toBeInTheDocument();
    expect(within(card(h.levers.easy)).getByText(h.levers.why.easy)).toBeInTheDocument();
    expect(within(card(h.levers.easy)).getByText(h.levers.unused)).toBeInTheDocument();
    expect(screen.getAllByRole('region').map((r) => r.getAttribute('aria-labelledby') && r.querySelector('h3')?.textContent)).toEqual([
      h.levers.motive,
      h.levers.obvious,
      h.levers.attractive,
      h.levers.easy,
      h.levers.satisfying,
    ]);

    await userEvent.click(screen.getByRole('button', { name: h.levers.addMotive }));
    await userEvent.type(screen.getByRole('textbox', { name: h.levers.motiveField }), 'Đầu óc thư thả{Enter}');
    expect(store().habits.h1?.laws).toEqual({ satisfying: { reward: 'Gạch chân câu thích nhất' }, motive: 'Đầu óc thư thả' });
    expect(within(card(h.levers.motive)).getByText('Đầu óc thư thả')).toBeInTheDocument();
    expect(screen.getByText(h.levers.progress(2))).toBeInTheDocument();
    expect(screen.getByRole('button', { name: h.levers.editFor('lý do của bạn') })).toHaveFocus();
  });

  it('"Vì sao?" opens the study behind a tip, number and source; the motive has none', async () => {
    openSheet(day({ checkIns: WEEK }));
    await openPage(pages.meo);
    const why = within(card(h.levers.attractive)).getByRole('button', { name: h.levers.whyButton });
    expect(why).toHaveAttribute('aria-expanded', 'false');
    expect(why).toHaveAccessibleDescription(h.levers.attractive);
    expect(screen.getByText(copy.about.facts.attractive.number)).not.toBeVisible();
    await userEvent.click(why);
    expect(why).toHaveAttribute('aria-expanded', 'true');
    expect(screen.getByText(copy.about.facts.attractive.number)).toBeVisible();
    expect(screen.getByText(copy.about.facts.attractive.source)).toBeVisible();
    expect(within(card(h.levers.motive)).queryByRole('button', { name: h.levers.whyButton })).not.toBeInTheDocument();
  });

  it('a quick suggestion fills the field, to keep or change before Lưu', async () => {
    openSheet(day({ checkIns: WEEK }));
    await openPage(pages.meo);
    await userEvent.click(screen.getByRole('button', { name: h.levers.addFor('dễ làm') }));
    const group = screen.getByRole('group', { name: h.levers.suggest });
    await userEvent.click(within(group).getByRole('button', { name: 'Chuẩn bị từ tối hôm trước' }));
    expect(screen.getByRole('textbox', { name: h.levers.easyField })).toHaveValue('Chuẩn bị từ tối hôm trước');
    await userEvent.click(screen.getByRole('button', { name: copy.common.save }));
    expect(store().habits.h1?.laws.easy?.prep).toBe('Chuẩn bị từ tối hôm trước');
  });

  it('a lever edited in place creates its one-time task in its card, and ticking it says what it buys there, with no toast', async () => {
    openSheet(day({ checkIns: WEEK }));
    await openPage(pages.meo);
    await userEvent.click(screen.getByRole('button', { name: 'Thêm mẹo dễ thấy' }));
    await userEvent.type(screen.getByRole('textbox', { name: h.levers.obviousField }), 'Đặt sách lên bàn ăn');
    await userEvent.click(screen.getByRole('button', { name: copy.common.save }));
    const saved = store().habits.h1;
    expect(saved?.laws.obvious?.cue).toBe('Đặt sách lên bàn ăn');
    expect(saved?.tasks).toHaveLength(1);
    expect(screen.getByRole('button', { name: 'Sửa dễ thấy' })).toHaveFocus();

    const task = within(card(h.levers.obvious)).getByRole('checkbox', { name: h.levers.taskLabel('Đặt sách lên bàn ăn') });
    await userEvent.click(task);
    expect(store().habits.h1?.tasks[0]?.doneAt).toBeDefined();
    expect(within(card(h.levers.obvious)).getByRole('status')).toHaveTextContent(h.levers.taskDone);
    expect(toastText()).toBeUndefined();
    await userEvent.click(task);
    expect(store().habits.h1?.tasks[0]?.doneAt).toBeUndefined();
    expect(within(card(h.levers.obvious)).getByRole('status')).toBeEmptyDOMElement();
  });

  it('Hấp dẫn switches between a bundle and a reframe', async () => {
    openSheet(day({ habits: [habit('h1', { startDate: '2026-10-15', laws: { attractive: { kind: 'bundle', wanted: 'lướt tin 5 phút' } } })] }));
    await openPage(pages.meo);
    expect(screen.getByText('Sau đó được: lướt tin 5 phút')).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: 'Sửa hấp dẫn' }));
    await userEvent.click(screen.getByRole('button', { name: h.levers.reframeLink }));
    await userEvent.type(screen.getByRole('textbox', { name: h.levers.reframeField }), 'Tôi được ngồi yên vì sáng là của tôi{Enter}');
    expect(store().habits.h1?.laws.attractive).toEqual({ kind: 'reframe', text: 'Tôi được ngồi yên vì sáng là của tôi' });
  });
});

describe('T1b Chỉnh thói quen', () => {
  it('each action says what it does, and the cue problems are named under Gắn sau việc khác', async () => {
    const data = day({ checkIns: WEEK });
    const e1 = data.entries.e1;
    if (!e1) throw new Error('fixture');
    data.entries.e1 = { ...e1, schedule: { kind: 'weekdays' } };
    openSheet(data);
    expect(item(pages.chinh)).toHaveAccessibleDescription(h.sheet.status.manageIssue);
    await openPage(pages.chinh);
    expect(screen.getByRole('button', { name: h.actions.edit })).toHaveAccessibleDescription(h.actions.editSub);
    expect(screen.getByRole('button', { name: h.actions.schedule })).toHaveAccessibleDescription(copy.common.schedule.daily);
    expect(screen.getByRole('button', { name: h.actions.reanchor })).toHaveAccessibleDescription('Đang sau: Pha cà phê');
    expect(screen.getByText(h.loop.frequencyGap('thứ Bảy và Chủ nhật'))).toBeInTheDocument();
  });

  it('Tạm dừng asks first, then the main page says since when and offers Tiếp tục', async () => {
    const { location } = openSheet(day({ checkIns: WEEK }));
    await openPage(pages.chinh);
    await userEvent.click(screen.getByRole('button', { name: h.actions.pause }));
    await userEvent.click(within(dialogNamed(h.pauseDialog.title)).getByRole('button', { name: h.pauseDialog.confirm }));
    expect(store().habits.h1?.lifecycle).toBe('paused');
    expect(location.history?.at(-1)).toBe('/habit/h1');
    expect(screen.getByText(h.today.paused(h.today.sinceToday))).toBeInTheDocument();
    expect(screen.getByRole('heading', { level: 3, name: h.today.heading })).toHaveFocus();

    // While paused, Chỉnh thói quen has no Tạm dừng; "Tiếp tục" is in Hôm nay.
    await openPage(pages.chinh);
    expect(screen.queryByRole('button', { name: h.actions.pause })).not.toBeInTheDocument();
    await backToMain();
    await userEvent.click(screen.getByRole('button', { name: h.today.resume }));
    expect(store().habits.h1?.lifecycle).toBe('active');
  });

  it('Thôi thói quen này lifts the habits stacked on it and says where they went', async () => {
    const h2 = habit('h2', {
      startDate: '2026-10-15',
      anchor: { type: 'habit', id: 'h1' },
      levels: [{ from: '2026-10-15', text: 'Viết 1 dòng vào sổ', reason: 'start' }],
      createdAt: '2026-10-15T00:00:00.000Z',
    });
    const { onClose } = openSheet(day({ habits: [habit('h1', { startDate: '2026-10-15' }), h2], checkIns: WEEK }));
    await openPage(pages.chinh);
    await userEvent.click(screen.getByRole('button', { name: h.actions.retire }));
    const dialog = dialogNamed(h.retireDialog.title('đọc sách'));
    await userEvent.click(within(dialog).getByRole('button', { name: h.retireDialog.confirm }));
    expect(store().habits.h1?.lifecycle).toBe('retired');
    expect(store().habits.h2?.anchor).toEqual({ type: 'entry', id: 'e1' });
    expect(toastText()).toBe('“Viết 1 dòng vào sổ” giờ gắn sau “Pha cà phê”.');
    expect(onClose).toHaveBeenCalled();
    // Reps stay: the check-ins are untouched.
    expect(Object.keys(store().checkIns)).toHaveLength(WEEK.length);
  });

  it('Gắn sau việc khác starts the re-anchor wizard and Đổi lịch saves from today on', async () => {
    openSheet(day({ checkIns: WEEK }));
    await openPage(pages.chinh);
    await userEvent.click(screen.getByRole('button', { name: h.actions.reanchor }));
    expect(startReanchor).toHaveBeenCalledWith('h1');

    await userEvent.click(screen.getByRole('button', { name: h.actions.schedule }));
    const dialog = dialogNamed(h.scheduleDialog.title);
    await userEvent.click(within(dialog).getByRole('radio', { name: copy.common.schedule.weekdays }));
    await userEvent.click(within(dialog).getByRole('button', { name: copy.common.save }));
    expect(store().habits.h1?.schedules.at(-1)).toEqual({ from: TODAY, value: { kind: 'weekdays' } });
    expect(screen.getByRole('button', { name: h.actions.schedule })).toHaveAccessibleDescription(copy.common.schedule.weekdays);
  });

  it('Sửa nội dung opens the edit screen', async () => {
    const { location } = openSheet(day({ checkIns: WEEK }));
    await openPage(pages.chinh);
    await userEvent.click(screen.getByRole('button', { name: h.actions.edit }));
    expect(location.history?.at(-1)).toBe('/habit/h1/edit');
  });
});

describe('amber missed-twice block', () => {
  const twoMisses = [...WEEK.slice(0, 5), missed('h1', '2026-10-20'), missed('h1', '2026-10-21')];

  it('shows at the top of the sheet with the cause wording and its four ways out', async () => {
    const { location } = openSheet(day({ checkIns: twoMisses }));
    expect(screen.getByText(h.missedTwice.text)).toBeInTheDocument();
    await userEvent.click(screen.getAllByRole('button', { name: h.missedTwice.reanchor })[0] as HTMLElement);
    expect(startReanchor).toHaveBeenCalledWith('h1');
    await userEvent.click(screen.getByRole('link', { name: h.missedTwice.why }));
    expect(location.history?.at(-1)).toBe('/about/khong-lo-hai-lan');
  });

  it('"Giữ nguyên, hôm nay tôi làm" hides it for today', async () => {
    openSheet(day({ checkIns: twoMisses }));
    await userEvent.click(screen.getByRole('button', { name: h.missedTwice.keep }));
    expect(store().progress.rhythmAck.h1).toBe(TODAY);
    expect(screen.queryByText(h.missedTwice.text)).not.toBeInTheDocument();
  });

  it('renders nothing for one miss, an unconfirmed day, or a paused habit', () => {
    const cases: AppData[] = [
      day({ checkIns: [...WEEK.slice(0, 6), missed('h1', '2026-10-21')] }),
      day({ checkIns: [...WEEK.slice(0, 5), missed('h1', '2026-10-20')] }),
      day({ habits: [habit('h1', { startDate: '2026-10-15', lifecycle: 'paused', pauses: [{ from: TODAY }] })], checkIns: twoMisses }),
    ];
    for (const data of cases) {
      load(data);
      const hb = data.habits.h1 as Habit;
      const location = memoryLocation({ path: '/' });
      const { container, unmount } = render(
        <Router hook={location.hook}>
          <MissedTwiceBlock habit={hb} stats={habitStats(data, hb, TODAY)} placement="row" />
        </Router>,
      );
      expect(container).toBeEmptyDOMElement();
      unmount();
    }
  });

  it('Giảm cường độ from the block opens the shrink dialog', async () => {
    openSheet(day({ checkIns: twoMisses }));
    const block = screen.getByText(h.missedTwice.text).closest('div[class]')?.parentElement as HTMLElement;
    await userEvent.click(within(block).getByRole('button', { name: h.missedTwice.shrink }));
    expect(dialogNamed(h.level.shrinkTitle)).toBeInTheDocument();
  });
});

describe('T1c edit habit', () => {
  function openEdit(data: AppData) {
    load(data);
    const location = memoryLocation({ path: '/habit/h1/edit', record: true });
    render(
      <Router hook={location.hook}>
        <HabitEdit id="h1" />
      </Router>,
    );
    return location;
  }

  it('saves the fields in one revision and goes back to the sheet', async () => {
    const location = openEdit(day({ checkIns: WEEK }));
    expect(screen.getByRole('heading', { level: 1, name: h.edit.title })).toBeInTheDocument();
    const rev = store().rev;

    await userEvent.click(screen.getByRole('radio', { name: 'Tôi là người giữ sức khỏe' }));
    const behavior = screen.getByRole('textbox', { name: h.edit.behavior });
    await userEvent.clear(behavior);
    await userEvent.type(behavior, 'Đọc sách 30 phút');
    const tiny = screen.getByRole('textbox', { name: h.edit.twoMinute });
    await userEvent.clear(tiny);
    await userEvent.type(tiny, 'Mở sách ra');
    await userEvent.click(screen.getByRole('button', { name: 'stub-levers' }));
    await userEvent.click(screen.getByRole('button', { name: copy.common.save }));

    const saved = store().habits.h1;
    expect(saved).toMatchObject({ identityId: 'i2', behavior: 'Đọc sách 30 phút', laws: { motive: 'đầu óc thư thả' } });
    // The two-minute text changes in place: no new level.
    expect(saved?.levels).toEqual([{ from: '2026-10-15', text: 'Mở sách ra', reason: 'start' }]);
    expect(store().rev).toBe(rev + 1);
    expect(location.history?.at(-1)).toBe('/habit/h1');
  });

  it('a time override can be reset to follow the anchor', async () => {
    openEdit(day({ habits: [habit('h1', { startDate: '2026-10-15', timeMin: 480 })] }));
    await userEvent.click(screen.getByRole('button', { name: h.edit.timeReset }));
    expect(screen.queryByRole('button', { name: h.edit.timeReset })).not.toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: copy.common.save }));
    expect(store().habits.h1?.timeMin).toBeUndefined();
  });

  it('an empty required field explains itself and saves nothing', async () => {
    const before = day({ checkIns: WEEK });
    openEdit(before);
    await userEvent.clear(screen.getByRole('textbox', { name: h.edit.location }));
    const save = screen.getByRole('button', { name: copy.common.save });
    expect(save).toHaveAttribute('aria-disabled', 'true');
    await userEvent.click(save);
    expect(screen.getByRole('alert')).toHaveTextContent(h.edit.missingLocation);
    expect(store().habits.h1?.location).toBe('bàn ăn');
  });

  it('Hủy leaves without saving', async () => {
    const location = openEdit(day());
    await userEvent.type(screen.getByRole('textbox', { name: h.edit.behavior }), ' nữa');
    await userEvent.click(screen.getByRole('button', { name: copy.common.cancel }));
    expect(store().habits.h1?.behavior).toBe('Đọc sách 20 phút');
    expect(location.history?.at(-1)).toBe('/habit/h1');
  });
});

// ---------------------------------------------------------------------------------------------
// v1.2: Goldilocks feel in Hôm nay, and the Mức advice (SPEC §14.4 T1b)

/** A done two-minute check-in with the v1.2 feel fields. */
function doneWith(date: string, over: { feel?: Feel; feelAsked?: true }): CheckIn {
  const c = done('h1', date);
  return c.status === 'done' ? { ...c, ...over } : c;
}

describe('Hôm nay: the feel group', () => {
  const f = h.feel;
  const reveal = () => screen.getByRole('button', { name: f.reveal });
  const choices = () =>
    within(screen.getByRole('group', { name: f.ask }))
      .getAllByRole('button')
      .map((b) => [b.textContent, b.getAttribute('aria-pressed')]);
  const doneToday = (over: { feel?: Feel; feelAsked?: true } = {}) => doneWith(TODAY, over);

  it('done: the reveal button opens a named group of three toggles', async () => {
    openSheet(day({ checkIns: [...WEEK, doneToday()] }));
    expect(reveal()).toHaveAttribute('aria-expanded', 'false');
    expect(screen.queryByRole('group', { name: f.ask })).toBeNull();
    await userEvent.click(reveal());
    expect(reveal()).toHaveAttribute('aria-expanded', 'true');
    expect(screen.getByText(f.ask)).toBeVisible();
    expect(choices()).toEqual([
      ['Nhẹ quá', 'false'],
      ['Vừa sức', 'false'],
      ['Nặng quá', 'false'],
    ]);
  });

  it('a toggle sets the feel quietly, another changes it, and the pressed one clears it', async () => {
    openSheet(day({ checkIns: [...WEEK, doneToday()] }));
    await userEvent.click(reveal());
    await userEvent.click(screen.getByRole('button', { name: f.options.right }));
    expect(store().checkIns[`h1|${TODAY}`]).toMatchObject({ status: 'done', feel: 'right' });
    expect(choices()).toEqual([
      ['Nhẹ quá', 'false'],
      ['Vừa sức', 'true'],
      ['Nặng quá', 'false'],
    ]);
    // A plain unlabelled change: no toast, no undo.
    expect(toastText()).toBeUndefined();
    expect(useAppStore.getState().undo).toBeNull();

    await userEvent.click(screen.getByRole('button', { name: f.options.heavy }));
    expect(store().checkIns[`h1|${TODAY}`]).toMatchObject({ feel: 'heavy' });
    await userEvent.click(screen.getByRole('button', { name: f.options.heavy }));
    expect(store().checkIns[`h1|${TODAY}`]).not.toHaveProperty('feel');
    expect(choices().map(([, pressed]) => pressed)).toEqual(['false', 'false', 'false']);
    // The toggle never goes away under the finger.
    expect(screen.getByRole('button', { name: f.options.heavy })).toHaveFocus();
  });

  it('opens expanded when today already has a feel', () => {
    openSheet(day({ checkIns: [...WEEK, doneToday({ feel: 'light' })] }));
    expect(reveal()).toHaveAttribute('aria-expanded', 'true');
    expect(screen.getByRole('button', { name: f.options.light })).toHaveAttribute('aria-pressed', 'true');
  });

  it('opens expanded when today was asked and not answered', () => {
    openSheet(day({ checkIns: [...WEEK, doneToday({ feelAsked: true })] }));
    expect(reveal()).toHaveAttribute('aria-expanded', 'true');
    expect(choices().map(([, pressed]) => pressed)).toEqual(['false', 'false', 'false']);
  });

  it("the sheet's own Đã làm asks in the sheet: the group opens, the toast stays plain", async () => {
    openSheet(day({ checkIns: WEEK })); // a week on the start level: due
    await userEvent.click(screen.getByRole('button', { name: h.today.markDone }));
    expect(store().checkIns[`h1|${TODAY}`]).toMatchObject({ status: 'done', feelAsked: true });
    expect(reveal()).toHaveAttribute('aria-expanded', 'true');
    expect(screen.getByRole('group', { name: f.ask })).toBeInTheDocument();
    expect(toastText()).toBe('Đã ghi: Mở sách, đọc 1 trang');
    expect(useUIStore.getState().toast?.choices).toBeUndefined();
  });

  it('a habit in its first week is not asked: Đã làm leaves the group closed', async () => {
    openSheet(day({ habits: [habit('h1', { startDate: '2026-10-19' })] }));
    await userEvent.click(screen.getByRole('button', { name: h.today.markDone }));
    expect(store().checkIns[`h1|${TODAY}`]).not.toHaveProperty('feelAsked');
    expect(reveal()).toHaveAttribute('aria-expanded', 'false');
  });

  it('pending, skipped and paused show no feel control', () => {
    const cases: AppData[] = [
      day({ checkIns: WEEK }),
      day({ checkIns: [...WEEK, skipped('h1', TODAY)] }),
      day({ habits: [habit('h1', { startDate: '2026-10-15', lifecycle: 'paused', pauses: [{ from: TODAY }] })], checkIns: WEEK }),
    ];
    for (const data of cases) {
      openSheet(data);
      expect(screen.queryByRole('button', { name: f.reveal })).toBeNull();
      cleanup();
    }
  });
});

describe('Mức: advice from stats.advice', () => {
  const f = h.feel;

  /** LevelSection on its own, with the advice and feels given rather than derived. */
  function openLevel(over: Partial<HabitStats>, hb: Habit = habit('h1', { startDate: '2026-10-15' })) {
    const data = day({ habits: [hb], checkIns: WEEK });
    load(data);
    const stats: HabitStats = { ...habitStats(data, hb, TODAY), ...over };
    const location = memoryLocation({ path: '/habit/h1', record: true });
    render(
      <Router hook={location.hook}>
        <LevelSection habit={hb} stats={stats} />
      </Router>,
    );
    return location;
  }
  const buttons = () => screen.getAllByRole('button').map((b) => b.textContent);
  const lightFeels: HabitStats['feel'] = { recent: ['light', 'light'], signal: 'light' };

  it('steady upgrade: the v1 line with Giảm cường độ and Tăng cường độ, and no why link without feels', () => {
    openLevel({ advice: { kind: 'upgrade', reason: 'steady', done: 14, window: 14 } });
    expect(screen.getByText(h.level.upgradeLine(14, 14))).toBeInTheDocument();
    expect(buttons()).toEqual([h.level.shrink, h.level.upgrade]);
    expect(screen.queryByRole('link', { name: f.why })).toBeNull();
  });

  it('light upgrade on the start level says the two-minute version is meant to feel light', () => {
    openLevel({ advice: { kind: 'upgrade', reason: 'light', done: 13, window: 14 }, feel: lightFeels });
    expect(screen.getByText(f.adviceLightStart(13, 14))).toBeInTheDocument();
    expect(buttons()).toEqual([h.level.shrink, h.level.upgrade]);
    expect(screen.getByRole('link', { name: f.why })).toBeInTheDocument();
  });

  it('light upgrade on a later level says boredom is normal', () => {
    const later = habit('h1', {
      startDate: '2026-09-01',
      levels: [
        { from: '2026-09-01', text: 'Mở sách, đọc 1 trang', reason: 'start' },
        { from: '2026-09-25', text: 'Đọc 2 trang', reason: 'upgrade' },
      ],
    });
    openLevel({ advice: { kind: 'upgrade', reason: 'light', done: 12, window: 14 }, feel: lightFeels }, later);
    expect(screen.getByText(f.adviceLight(12, 14))).toBeInTheDocument();
    expect(levelNow()).toBe('Đọc 2 trang');
  });

  it('heavy: the shrink line, and only Giảm cường độ', () => {
    openLevel({ advice: { kind: 'shrink' }, feel: { recent: ['heavy'], signal: 'heavy' } });
    expect(screen.getByText(f.adviceHeavy)).toBeInTheDocument();
    expect(buttons()).toEqual([h.level.shrink]);
  });

  it('cue: points at the cue, and Gắn sau việc khác starts the re-anchor', async () => {
    openLevel({ advice: { kind: 'cue' }, feel: lightFeels });
    expect(screen.getByText(f.adviceCue)).toBeInTheDocument();
    expect(buttons()).toEqual([h.level.shrink, h.missedTwice.reanchor]);
    await userEvent.click(screen.getByRole('button', { name: h.missedTwice.reanchor }));
    expect(startReanchor).toHaveBeenCalledWith('h1');
  });

  it('no advice: no line and only Giảm cường độ; recent feels show as a fact, with the why link', async () => {
    const location = openLevel({ advice: null, feel: { recent: ['right', 'light', 'right'] } });
    expect(screen.getByText(f.recent('nhẹ quá 1 lần, vừa sức 2 lần'))).toBeInTheDocument();
    expect(buttons()).toEqual([h.level.shrink]);
    await userEvent.click(screen.getByRole('link', { name: f.why }));
    expect(location.history?.at(-1)).toBe('/about/vua-suc');
  });

  it('no advice and no feels: nothing but the level and Giảm cường độ', () => {
    openLevel({ advice: null, feel: { recent: [] } });
    expect(screen.queryByText(/Gần đây bạn thấy/)).toBeNull();
    expect(screen.queryByRole('link', { name: f.why })).toBeNull();
    expect(buttons()).toEqual([h.level.shrink]);
  });

  it('missed twice in the sheet: the amber block is the only advice, with no Tăng cường độ (a v1 change)', async () => {
    // Done every day from 20/09 to 19/10 (two "Nhẹ quá" at the end), then two misses: still 12 of the
    // last 14 and a month on the level, which v1 offered an upgrade for.
    const start = '2026-09-20';
    const reps = Array.from({ length: diffDays('2026-10-19', start) + 1 }, (_, i) => {
      const date = addDays(start, i);
      return date >= '2026-10-18' ? doneWith(date, { feel: 'light' }) : done('h1', date);
    });
    openSheet(day({ habits: [habit('h1', { startDate: start })], checkIns: [...reps, missed('h1', '2026-10-20'), missed('h1', '2026-10-21')] }));
    expect(screen.getByText(h.missedTwice.text)).toBeInTheDocument();
    expect(item(pages.muc)).toHaveAccessibleDescription('Khi đã quen: Đọc sách 20 phút');
    await openPage(pages.muc);
    expect(screen.queryByRole('button', { name: h.level.upgrade })).toBeNull();
    expect(screen.queryByText(f.adviceLightStart(12, 14))).toBeNull();
    expect(screen.queryByText(h.level.upgradeLine(12, 14))).toBeNull();
    expect(screen.getByText(f.recent('nhẹ quá 2 lần'))).toBeInTheDocument();
  });

  it('after Tăng cường độ is saved, focus waits on the new bar instead of falling to the page', async () => {
    const start = '2026-09-20';
    const reps = Array.from({ length: diffDays(TODAY, start) }, (_, i) => done('h1', addDays(start, i)));
    openSheet(day({ habits: [habit('h1', { startDate: start })], checkIns: reps }));
    await openPage(pages.muc);
    await userEvent.click(screen.getByRole('button', { name: h.level.upgrade }));
    await userEvent.type(within(dialogNamed(h.level.upgradeTitle)).getByRole('textbox'), 'Đọc 2 trang{Enter}');
    expect(screen.queryByRole('button', { name: h.level.upgrade })).toBeNull();
    expect(screen.getByText(h.level.now).parentElement).toHaveFocus();
    expect(levelNow()).toBe('Đọc 2 trang');
  });
});
