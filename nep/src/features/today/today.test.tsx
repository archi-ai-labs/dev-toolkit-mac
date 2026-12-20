import { act, fireEvent, render, renderHook, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { useSaveErrorNotice } from '../../app/saveErrorNotice';
import { vi as copy } from '../../copy/vi';
import { appData, byId, done, entry, habit, identity, keyed, missed, skipped } from '../../domain/__fixtures__/builders';
import { addDays } from '../../domain/time';
import type { AppData, Habit, HabitDraft } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { useAppStore } from '../../store/appStore';
import { useDraftStore } from '../../store/draftStore';
import { requestTodayJump, useUIStore } from '../../store/uiStore';
import { BackfillBlock } from './BackfillBlock';
import { JumpPill } from './JumpPill';
import { TodayScreen, type TodaySheet } from './TodayScreen';
import { quickNav, waitingCount } from './waiting';

const startHabit = vi.fn();
const resumeDraft = vi.fn();
vi.mock('../wizard/start', () => ({
  useStartHabit: () => startHabit,
  useStartReanchor: () => vi.fn(),
  useResumeDraft: () => resumeDraft,
}));

const t = copy.today;
const TODAY = '2026-10-22'; // a Thursday
// Local wall-clock time, so the logical day and minute hold in any TZ the suite runs in.
const NOW = new Date(2026, 9, 22, 7, 40);

/** Wake 06:30, Pha cà phê 07:00 (anchor of h1), Ăn sáng 07:15, Đi ngủ 23:30. */
function day(over: { habits?: Habit[]; data?: Partial<AppData> } = {}): AppData {
  const base = appData();
  return appData({
    identities: byId(identity('i1', { statement: 'đọc sách' })),
    entries: byId(
      entry('wake', { role: 'wake', label: 'Chuông báo thức reo', kind: 'event', timeMin: 390, order: 1000, rating: '=' }),
      entry('e1', { label: 'Pha cà phê', timeMin: 420, order: 2000, rating: '=', location: 'bàn ăn' }),
      entry('e2', { label: 'Ăn sáng', timeMin: 435, order: 3000, rating: '+' }),
      entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1410, order: 1_000_000, rating: '-' }),
    ),
    habits: byId(...(over.habits ?? [habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: TODAY })])),
    progress: { ...base.progress, onboardingStep: 'done', ratedAt: '2026-10-01T00:00:00.000Z' },
    ...over.data,
  });
}

/** "Ghi từng ngày" chosen today: the per-day card even after three silent days. */
const perDay = (d: AppData): AppData => ({ ...d, progress: { ...d.progress, awayDeclinedOn: TODAY } });

function setup(data: AppData, path = '/', sheet?: TodaySheet) {
  useAppStore.setState({ status: 'ready', profile: 'real', data, undo: null, saveState: 'idle', storageKind: 'indexeddb' });
  const location = memoryLocation({ path, record: true });
  const view = render(
    <Router hook={location.hook}>
      <TodayScreen sheet={sheet} />
    </Router>,
  );
  return { ...view, location };
}

const store = () => useAppStore.getState().data;
const toast = () => useUIStore.getState().toast;
const checkButton = () => screen.getByRole('button', { name: 'Đã làm: Mở sách, đọc 1 trang' });
function clickToastAction(label: string) {
  const action = toast()?.actions?.find((a) => a.label === label);
  expect(action).toBeDefined();
  act(() => action?.onClick());
}

/** A stand-in IntersectionObserver (jsdom has none), installed before the screen renders: `report(el,
 *  where)` tells the observer watching `el` where it is now, as the pill and Ngày's tab read it. */
function watchPositions() {
  const watched = new Map<Element, IntersectionObserverCallback>();
  vi.stubGlobal(
    'IntersectionObserver',
    class {
      callback: IntersectionObserverCallback;
      constructor(callback: IntersectionObserverCallback) {
        this.callback = callback;
      }
      observe(el: Element) {
        watched.set(el, this.callback);
      }
      disconnect() {
        for (const [el, callback] of watched) if (callback === this.callback) watched.delete(el);
      }
    },
  );
  return (el: Element | null | undefined, where: 'in' | 'above' | 'below') => {
    const callback = el ? watched.get(el) : undefined;
    expect(callback).toBeDefined();
    const entry = { isIntersecting: where === 'in', boundingClientRect: { top: where === 'above' ? -400 : 2000 }, rootBounds: { top: 72 } };
    act(() => callback?.([entry as unknown as IntersectionObserverEntry], {} as IntersectionObserver));
  };
}

beforeEach(() => {
  setFixedNow(NOW);
  startHabit.mockReset();
  resumeDraft.mockReset();
  useDraftStore.setState({ draft: null, stash: null });
  useUIStore.setState({ toast: null, insertion: null, expandedRuns: new Set() });
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
  setFixedNow(null);
});

describe('T1 header and timeline', () => {
  it('shows the date and the identity line, which opens Bản thân', async () => {
    const { location } = setup(day());
    expect(screen.getByRole('heading', { level: 1, name: t.title })).toBeInTheDocument();
    expect(screen.getByText('Thứ Năm, 22 tháng 10')).toBeInTheDocument();
    await userEvent.click(screen.getByRole('link', { name: 'Tôi là người đọc sách.' }));
    expect(location.history?.at(-1)).toBe('/identities');
  });

  it('names entry rows with time, label and rating, and marks entries not on today', () => {
    const data = day();
    data.entries.e2 = entry('e2', { label: 'Ăn sáng', timeMin: 435, order: 3000, rating: '+', schedule: { kind: 'weekends' } });
    setup(data);
    expect(screen.getByRole('button', { name: '07:00, Pha cà phê, đánh giá: không giúp, cũng không cản' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: '07:15, Ăn sáng, đánh giá: có giúp, hôm nay không có' })).toBeInTheDocument();
  });

  it('marks each entry with its icon (picked, else from its name, else the node) and tags the bookends', () => {
    const data = day();
    data.entries.e2 = entry('e2', { label: 'Gọi cho mẹ', timeMin: 435, order: 3000, rating: '+' });
    data.entries.e3 = entry('e3', { label: 'Gọi cho bố', timeMin: 1300, order: 4000, rating: '+', icon: 'pillow' });
    data.entries.e4 = entry('e4', { label: 'Pha trà', timeMin: 1380, order: 5000, rating: '+', icon: 'dot' });
    setup(data);
    const row = (name: RegExp) => screen.getByRole('button', { name }).closest('li') as HTMLElement;
    const mark = (li: HTMLElement) => li.querySelector('[class*="badge"], [class*="node"]');
    // Pha cà phê names a cup; Gọi cho mẹ names nothing; Gọi cho bố names nothing but was given the
    // pillow; Pha trà names the teapot but was set to the plain node.
    expect(mark(row(/Pha cà phê/))?.className).toMatch(/badge/);
    expect(mark(row(/Pha cà phê/))?.querySelector('svg')).not.toBeNull();
    expect(mark(row(/Gọi cho mẹ/))?.className).toMatch(/node/);
    expect(mark(row(/Gọi cho bố/))?.className).toMatch(/badge/);
    expect(mark(row(/Pha trà/))?.className).toMatch(/node/);
    // The bookends: the sun and the moon in a disc, a tag over the label, the label never dimmed.
    const wake = row(/Chuông báo thức reo/);
    expect(within(wake).getByText(t.bookendTag.wake)).toBeInTheDocument();
    expect(within(wake).getByText('Chuông báo thức reo').className).not.toMatch(/dim/);
    expect(within(row(/Đi ngủ/)).getByText(t.bookendTag.sleep)).toBeInTheDocument();
    // The tag is for the eye; the row is still named by its time and label.
    expect(screen.getByRole('button', { name: /^06:30, Chuông báo thức reo/ })).toBeInTheDocument();
  });

  it('ends a habit’s branch in its icon on a disc, or in the square when it has none', () => {
    const level = (text: string) => [{ from: TODAY, text, reason: 'start' as const }];
    const data = day({
      habits: [
        habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: TODAY }),
        habit('h2', { anchor: { type: 'entry', id: 'e2' }, startDate: TODAY, icon: 'dot', levels: level('Rót cốc nước') }),
        habit('h3', { anchor: { type: 'habit', id: 'h1' }, startDate: TODAY, behavior: 'Chạy bộ 20 phút', levels: level('Xỏ giày') }),
        habit('h4', { anchor: { type: 'habit', id: 'h2' }, startDate: TODAY, behavior: 'Gọi cho mẹ', levels: level('Làm 1 lần') }),
      ],
    });
    setup(data);
    const branch = (id: string) => document.querySelector(`[data-habit-id="${id}"] [data-insert-part="branch"]`) as HTMLElement;
    const hasDisc = (id: string) => /withIcon/.test(branch(id).className) && !!branch(id).querySelector('[class*="node"] svg');
    const hasSquare = (id: string) => !/withIcon/.test(branch(id).className) && !!branch(id).querySelector('[class*="square"]');
    // h1 "Mở sách, đọc 1 trang" names a book; h2 names a glass of water but was set to the square;
    // h3 "Xỏ giày" names nothing, its behavior names a run; h4 names nothing anywhere.
    expect(hasDisc('h1')).toBe(true);
    expect(hasSquare('h2')).toBe(true);
    expect(hasDisc('h3')).toBe(true);
    expect(hasSquare('h4')).toBe(true);
  });

  it('renders the habit right after its anchor with its name, "mới", the week dots and an unpressed check', () => {
    setup(day());
    const rows = screen.getAllByRole('listitem');
    const anchorIndex = rows.findIndex((li) => within(li).queryByRole('button', { name: /Pha cà phê/ }));
    const habitRow = rows[anchorIndex + 1] as HTMLElement;
    expect(within(habitRow).getByRole('button', { name: 'Sau khi pha cà phê: Mở sách, đọc 1 trang' })).toBeInTheDocument();
    expect(within(habitRow).getByText(t.newMarker)).toBeInTheDocument();
    expect(within(habitRow).getByText('ở bàn ăn.')).toBeInTheDocument();
    expect(within(habitRow).getByRole('img', { name: t.weekLabel(0, 0) })).toBeInTheDocument();
    expect(within(habitRow).getByText(t.tallyCount(0))).toBeInTheDocument();
    expect(checkButton()).toHaveAttribute('aria-pressed', 'false');
  });

  it('shows the now line between 07:15 and 23:30, and "Bây giờ" beside the date', () => {
    setup(day());
    expect(document.querySelector('[data-now]')).toHaveTextContent('Bây giờ 07:40');
    expect(screen.getByRole('button', { name: 'Bây giờ 07:40' }).closest('header')).not.toBeNull();
  });

  it('has no "Bây giờ" beside the date when there is no now line', () => {
    setFixedNow(new Date(2026, 9, 22, 5, 0)); // before waking up at 06:30
    setup(day());
    expect(document.querySelector('[data-now]')).toBeNull();
    expect(screen.queryByRole('button', { name: /^Bây giờ/ })).toBeNull();
  });
});

describe('Flow C check-off', () => {
  it('logs a done two-minute rep, flashes the vote line for 3 s and offers more and undo', () => {
    vi.useFakeTimers();
    setup(day());
    fireEvent.click(checkButton());

    expect(store().checkIns[`h1|${TODAY}`]).toMatchObject({ status: 'done', size: 'twoMinute' });
    expect(checkButton()).toHaveAttribute('aria-pressed', 'true');
    expect(toast()?.text).toBe('Đã ghi: Mở sách, đọc 1 trang');
    expect(toast()?.actions?.map((a) => a.label)).toEqual([t.doMore, copy.common.undo]);
    const status = screen.getAllByRole('status').find((s) => s.textContent === '+1 lần là người đọc sách');
    expect(status).toBeDefined();

    act(() => {
      vi.advanceTimersByTime(3000);
    });
    expect(screen.getAllByRole('status').some((s) => s.textContent === '+1 lần là người đọc sách')).toBe(false);
  });

  it('"Đã làm nhiều hơn" sets size more without raising the bar', async () => {
    setup(day());
    await userEvent.click(checkButton());
    clickToastAction(t.doMore);
    expect(store().checkIns[`h1|${TODAY}`]).toMatchObject({ status: 'done', size: 'more' });
    expect(toast()?.text).toBe(t.doMoreDone);
  });

  it('"Hoàn tác" restores the previous state', async () => {
    setup(day());
    await userEvent.click(checkButton());
    clickToastAction(copy.common.undo);
    expect(store().checkIns[`h1|${TODAY}`]).toBeUndefined();
    expect(checkButton()).toHaveAttribute('aria-pressed', 'false');
  });

  it('a re-tap on a done check clears it, with its own undo', async () => {
    setup(day({ data: { checkIns: keyed(done('h1', TODAY)) } }));
    expect(checkButton()).toHaveAttribute('aria-pressed', 'true');
    await userEvent.click(checkButton());
    expect(store().checkIns[`h1|${TODAY}`]).toBeUndefined();
    expect(toast()?.text).toBe(t.unchecked);
    clickToastAction(copy.common.undo);
    expect(store().checkIns[`h1|${TODAY}`]).toMatchObject({ status: 'done' });
  });

  it('logs a bonus vote on a day the habit is not scheduled', async () => {
    const weekends = habit('h1', {
      anchor: { type: 'entry', id: 'e1' },
      startDate: '2026-10-01',
      schedules: [{ from: '2026-10-01', value: { kind: 'weekends' } }],
    });
    setup(day({ habits: [weekends] }));
    await userEvent.click(checkButton());
    expect(store().checkIns[`h1|${TODAY}`]).toMatchObject({ status: 'done' });
  });

  it('a paused habit opens its sheet instead of logging', async () => {
    const paused = habit('h1', {
      anchor: { type: 'entry', id: 'e1' },
      startDate: '2026-10-01',
      lifecycle: 'paused',
      pauses: [{ from: '2026-10-20' }],
    });
    const { location } = setup(day({ habits: [paused] }));
    await userEvent.click(checkButton());
    expect(store().checkIns[`h1|${TODAY}`]).toBeUndefined();
    expect(location.history?.at(-1)).toBe('/habit/h1');
  });

  it('keeps the bundle in line A and unlocks it once done', async () => {
    const bundled = habit('h1', {
      anchor: { type: 'entry', id: 'e1' },
      startDate: TODAY,
      laws: { attractive: { kind: 'bundle', wanted: 'lướt tin 5 phút' } },
    });
    setup(day({ habits: [bundled] }));
    expect(screen.getByText('ở bàn ăn. Sau đó được: lướt tin 5 phút')).toBeVisible();
    await userEvent.click(checkButton());
    expect(screen.getByText('Giờ bạn được: lướt tin 5 phút')).toBeInTheDocument();
  });
});

describe('waiting tray', () => {
  const h1 = habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: TODAY });
  /** Rót cốc nước, daily from 18/10 and never logged: four days chưa ghi, 21/10 the newest. */
  // Four silent days would show the away card (awayCard.test.tsx); "Ghi từng ngày" was chosen today.
  const fourDays = () =>
    perDay(
      day({
        habits: [
          h1,
          habit('h2', { anchor: { type: 'entry', id: 'e2' }, startDate: '2026-10-18', levels: [{ from: '2026-10-18', text: 'Rót cốc nước', reason: 'start' }] }),
        ],
      }),
    );

  it('asks about yesterday with "chưa ghi" and answers in one tap', async () => {
    const h2 = habit('h2', { anchor: { type: 'entry', id: 'e2' }, startDate: '2026-10-20', levels: [{ from: '2026-10-20', text: 'Rót cốc nước', reason: 'start' }] });
    setup(day({ habits: [h1, h2], data: { checkIns: keyed(done('h2', '2026-10-20')) } }));
    const group = screen.getByRole('group', { name: 'Hôm qua chưa ghi: Rót cốc nước' });
    expect(screen.getByText(t.backfillYesterdayShort)).toBeInTheDocument();
    expect(within(group.parentElement as HTMLElement).getByText('Rót cốc nước')).toBeInTheDocument();
    // One day left: no count.
    expect(screen.queryByText(/^Còn \d+ lần chưa ghi$/)).toBeNull();
    expect(within(group).getAllByRole('button').map((b) => b.textContent)).toEqual(['Đã làm', 'Nghỉ', 'Không làm']);
    await userEvent.click(within(group).getByRole('button', { name: t.backfillMissed }));
    expect(store().checkIns['h2|2026-10-21']).toMatchObject({ status: 'missed' });
    expect(screen.queryByRole('group', { name: /chưa ghi/ })).not.toBeInTheDocument();
  });

  it('shows one day at a time, newest first, with the count of days left', async () => {
    setup(fourDays());
    expect(screen.getAllByRole('group', { name: /chưa ghi/ })).toHaveLength(1);
    expect(screen.getByText(t.backfillLeft(4))).toBeInTheDocument();
    const group = screen.getByRole('group', { name: 'Hôm qua chưa ghi: Rót cốc nước' });
    await userEvent.click(within(group).getByRole('button', { name: t.backfillSkipped }));
    expect(store().checkIns['h2|2026-10-21']).toMatchObject({ status: 'skipped' });
    // The next older day in the same place, focus on its first answer, one fewer left.
    const next = screen.getByRole('group', { name: 'Thứ Ba 20/10 chưa ghi: Rót cốc nước' });
    expect(screen.getByText('Thứ Ba 20/10 chưa ghi')).toBeInTheDocument();
    expect(within(next).getByRole('button', { name: t.backfillDone })).toHaveFocus();
    expect(screen.getByText(t.backfillLeft(3))).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: /Xem thêm/ })).toBeNull();
  });

  it('a second tap within 400 ms of an answer does not answer the next day', async () => {
    setup(fourDays());
    // The next day takes the answered one's place, so the second tap of a double tap lands on it.
    const answer = () => fireEvent.click(within(screen.getByRole('group', { name: /chưa ghi/ })).getByRole('button', { name: t.backfillMissed }));
    answer();
    answer();
    expect(store().checkIns['h2|2026-10-21']).toMatchObject({ status: 'missed' });
    expect(store().checkIns['h2|2026-10-20']).toBeUndefined();
    expect(screen.getByText(t.backfillLeft(3))).toBeInTheDocument();
    await act(() => new Promise((r) => setTimeout(r, 450)));
    answer();
    expect(store().checkIns['h2|2026-10-20']).toMatchObject({ status: 'missed' });
  });

  it('"Để sau" hides the backfill block for today', async () => {
    const h2 = habit('h2', { anchor: { type: 'entry', id: 'e2' }, startDate: '2026-10-20' });
    setup(day({ habits: [h2], data: { checkIns: keyed(done('h2', '2026-10-20')) } }));
    await userEvent.click(screen.getByRole('button', { name: t.backfillLater }));
    expect(store().progress.backfillDismissedOn).toBe(TODAY);
    expect(screen.queryByText(/chưa ghi/)).not.toBeInTheDocument();
  });

  it('offers to resume or discard a draft', async () => {
    useDraftStore.setState({
      draft: { mode: 'create', laws: {}, dismissed: [], startedAt: NOW.toISOString(), behavior: 'Đọc sách 20 phút' },
    });
    setup(day());
    expect(screen.getByRole('button', { name: 'Làm tiếp: Đọc sách 20 phút, Đang thêm dở' })).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: t.draftDiscard }));
    const dialog = screen.getByRole('dialog', { name: t.draftDiscardTitle });
    await userEvent.click(within(dialog).getByRole('button', { name: t.draftDiscardConfirm }));
    expect(useDraftStore.getState().draft).toBeNull();
    // The card went with the dialog and the × it would hand focus back to: the title takes it.
    expect(screen.getByRole('heading', { level: 1, name: t.title })).toHaveFocus();
  });

  it('shows the storage, demo and empty-state blocks when they apply', () => {
    useAppStore.setState({ storageKind: 'memory' });
    const data = day({ habits: [] });
    useAppStore.setState({ status: 'ready', profile: 'demo', data, saveState: 'idle', storageKind: 'memory' });
    const location = memoryLocation({ path: '/' });
    render(
      <Router hook={location.hook}>
        <TodayScreen />
      </Router>,
    );
    // Inside the demo the backup still saves the real data (persistence.exportBackup), and the hint says so.
    const warning = screen.getByText(`${t.storageMemory} ${t.storageDemoHint}`);
    expect(screen.getByRole('button', { name: t.exportBackup })).toBeInTheDocument();
    const demo = screen.getByText(t.demoBanner);
    expect(screen.getByRole('button', { name: t.demoExit })).toHaveTextContent(t.demoExitShort);
    // The warning first, the demo last; the first-day line is outside the tray, under it.
    expect(warning.compareDocumentPosition(demo) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(demo.parentElement?.parentElement?.contains(screen.getByText(t.emptyText))).toBe(false);
    expect(screen.queryByRole('button', { name: 'Xem gợi ý' })).toBeNull();
  });

  it('is not there at all when nothing waits', () => {
    const { container } = setup(day());
    const header = container.querySelector('header');
    expect(header?.nextElementSibling?.tagName).toBe('OL');
  });

  it('starts a new habit from the foot of the day', async () => {
    setup(day());
    await userEvent.click(screen.getByRole('button', { name: t.addHabit }));
    expect(startHabit).toHaveBeenCalledWith({});
  });
});

describe('jump pill', () => {
  const at = (over: Partial<Parameters<typeof quickNav>[0]>) =>
    quickNav({ trayAbove: true, nowWhere: 'below', chipIn: false, waiting: 5, hasNow: true, jumping: false, ...over });

  it('shows "↑" once the tray is scrolled past and something waits', () => {
    expect(at({}).up).toBe(true);
    expect(at({ trayAbove: false }).up).toBe(false);
    expect(at({ waiting: 0 }).up).toBe(false);
  });

  it('shows "Bây giờ" only while both the now line and the chip beside the date are out of view', () => {
    expect(at({}).now).toBe('down');
    expect(at({ nowWhere: 'above' }).now).toBe('up');
    expect(at({ nowWhere: 'in' }).now).toBeUndefined();
    expect(at({ chipIn: true }).now).toBeUndefined();
    expect(at({ hasNow: false }).now).toBeUndefined();
    // On the way to the now line or the top, the part does not pop in for the trip.
    expect(at({ jumping: true })).toEqual({ up: true, now: undefined });
    // At the top of the page: nothing floats over the date.
    expect(at({ trayAbove: false, chipIn: true })).toEqual({ up: false, now: undefined });
  });

  it('counts the storage warning, each day chưa ghi and the draft, never the demo', () => {
    expect(waitingCount({ storage: true, away: false, backfillRows: 4, draft: true })).toBe(6);
    expect(waitingCount({ storage: false, away: false, backfillRows: 0, draft: false })).toBe(0);
    expect(waitingCount({ storage: false, away: true, backfillRows: 0, draft: false })).toBe(1);
  });

  it('"↑ 5" goes back to the tray and "Bây giờ" to the now line, and both step aside for a toast', async () => {
    const onUp = vi.fn();
    const onNow = vi.fn();
    const pill = <JumpPill waiting={5} nowMin={460} tray="above" now="below" chip="above" jumping={false} onUp={onUp} onNow={onNow} />;
    const { rerender } = render(pill);
    const up = screen.getByRole('button', { name: t.jumpUp(5) });
    expect(up).toHaveTextContent(/^5$/);
    await userEvent.click(up);
    await userEvent.click(screen.getByRole('button', { name: 'Bây giờ 07:40' }));
    expect(onUp).toHaveBeenCalledTimes(1);
    expect(onNow).toHaveBeenCalledTimes(1);

    act(() => {
      useUIStore.setState({ toast: { id: 1, text: 'Đã ghi', tone: 'success', durationMs: 5000 } });
    });
    rerender(pill);
    expect(screen.queryByRole('button', { name: t.jumpUp(5) })).toBeNull();
    expect(screen.queryByRole('button', { name: 'Bây giờ 07:40' })).toBeNull();
  });

  it('does not float inside the screen while the tray and the chip are in view, and "Tiếp theo" is gone', () => {
    useDraftStore.setState({ draft: createDraft, stash: null });
    setup(day());
    expect(screen.queryByRole('button', { name: t.jumpUp(1) })).toBeNull();
    expect(screen.getAllByRole('button', { name: 'Bây giờ 07:40' })).toHaveLength(1);
    expect(screen.queryByRole('button', { name: /Tiếp theo/ })).toBeNull();
  });

  /** The pill's "Bây giờ", told from the chip beside the date by where it sits. */
  const pillNow = (header: HTMLElement) =>
    screen.queryAllByRole('button', { name: 'Bây giờ 07:40' }).filter((b) => !header.contains(b));

  it('inside the screen, floats "↑ n" once the tray is scrolled past, and "Bây giờ" once the chip is gone too', async () => {
    const report = watchPositions();
    useDraftStore.setState({ draft: createDraft, stash: null });
    const h2 = habit('h2', { anchor: { type: 'entry', id: 'e2' }, startDate: '2026-10-18', levels: [{ from: '2026-10-18', text: 'Rót cốc nước', reason: 'start' }] });
    const { container } = setup(perDay(day({ habits: [habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: TODAY }), h2] })));
    act(() => useAppStore.setState({ profile: 'demo' }));
    const header = container.querySelector('header') as HTMLElement;
    const tray = header.nextElementSibling;
    // At the top, under a header tall enough to push the tray below the band: nothing points up at it.
    report(tray, 'below');
    expect(screen.queryByRole('button', { name: /^Lên đầu trang/ })).toBeNull();
    report(tray, 'above');
    // Four days chưa ghi and the draft; the demo card counts nothing.
    const up = screen.getByRole('button', { name: t.jumpUp(5) });
    expect(pillNow(header)).toHaveLength(0);
    report(within(header).getByRole('button', { name: 'Bây giờ 07:40' }), 'above');
    expect(pillNow(header)).toHaveLength(1);
    await userEvent.click(up);
    expect(screen.getByRole('heading', { level: 1, name: t.title })).toHaveFocus();
  });

  it('holds its "Bây giờ" while a jump is on its way, until the scroll ends (or 1 s without scrollend)', async () => {
    const report = watchPositions();
    const { container } = setup(day());
    const header = container.querySelector('header') as HTMLElement;
    report(within(header).getByRole('button', { name: 'Bây giờ 07:40' }), 'above');
    await userEvent.click(pillNow(header)[0] as HTMLElement);
    expect(document.querySelector('[data-now]')).toHaveFocus();
    // The now line has not reached the band yet, and the pill does not offer it again on the way.
    expect(pillNow(header)).toHaveLength(0);
    act(() => {
      window.dispatchEvent(new Event('scrollend'));
    });
    expect(pillNow(header)).toHaveLength(1);

    vi.useFakeTimers();
    fireEvent.click(pillNow(header)[0] as HTMLElement);
    expect(pillNow(header)).toHaveLength(0);
    act(() => {
      vi.advanceTimersByTime(1000);
    });
    expect(pillNow(header)).toHaveLength(1);
  });
});

describe('scrolling', () => {
  const realScroll = Element.prototype.scrollIntoView;
  let calls: { el: HTMLElement; margin: string }[] = [];
  // jsdom has no document.scrollingElement, where the jumps to the top scroll.
  let scrollTo = vi.fn();
  beforeEach(() => {
    calls = [];
    Element.prototype.scrollIntoView = function scrollIntoView(this: HTMLElement) {
      calls.push({ el: this, margin: this.style.scrollMarginTop });
    };
    scrollTo = vi.fn();
    Object.defineProperty(document, 'scrollingElement', { value: { scrollTo }, configurable: true });
  });
  afterEach(() => {
    Element.prototype.scrollIntoView = realScroll;
    Reflect.deleteProperty(document, 'scrollingElement');
    vi.restoreAllMocks();
  });

  it('opens with the next pending habit at 40% of the viewport', () => {
    setup(day());
    expect(calls).toHaveLength(1);
    expect(calls[0]?.el.dataset.habitId).toBe('h1');
    expect(calls[0]?.margin).toBe('40dvh');
  });

  it('falls back to the now line when nothing is pending', () => {
    setup(day({ data: { checkIns: keyed(done('h1', TODAY)) } }));
    expect(calls[0]?.el.hasAttribute('data-now')).toBe(true);
  });

  it('plays the insertion moment instead, scrolling the anchor to 35%, then clears it', () => {
    vi.useFakeTimers();
    useUIStore.setState({ insertion: { habitId: 'h1' } });
    setup(day());
    expect(calls).toHaveLength(1);
    expect(calls[0]?.el.dataset.entryId).toBe('e1');
    expect(calls[0]?.margin).toBe('35dvh');
    act(() => {
      vi.advanceTimersByTime(800);
    });
    expect(useUIStore.getState().insertion).toBeNull();
  });

  it('a tap during the insertion finishes it at once', () => {
    useUIStore.setState({ insertion: { habitId: 'h1' } });
    setup(day());
    fireEvent.pointerDown(document.body);
    expect(useUIStore.getState().insertion).toBeNull();
  });

  it('with no habit yet, opens with the first "+ Thói quen" entry at 40%, not the now line', () => {
    setup(day({ habits: [] }));
    expect(calls).toHaveLength(1);
    expect(calls[0]?.el.dataset.entryId).toBe('wake');
    expect(calls[0]?.margin).toBe('40dvh');
  });

  it('with no habit and no mark, stays at the top rather than going to the now line', () => {
    const data = day({ habits: [] });
    for (const e of Object.values(data.entries)) e.rating = '-';
    setup(data);
    expect(calls).toEqual([]);
  });

  it('leaves focus to a sheet opened over a day with no habit', () => {
    setup(day({ habits: [] }), '/entry/e1', { kind: 'entry', id: 'e1' });
    expect(screen.getByText(t.emptyText)).not.toHaveFocus();
  });

  it('"Bây giờ" beside the date puts the now line at 40% and focuses it', async () => {
    setup(day());
    calls = [];
    await userEvent.click(screen.getByRole('button', { name: 'Bây giờ 07:40' }));
    expect(calls).toHaveLength(1);
    expect(calls[0]?.el.hasAttribute('data-now')).toBe(true);
    expect(calls[0]?.margin).toBe('40dvh');
    expect(document.querySelector('[data-now]')).toHaveFocus();
  });

  it('Ngày\'s tab tapped again goes to the now line while it is out of view', () => {
    setup(day());
    calls = [];
    act(() => requestTodayJump());
    expect(calls[0]?.el.hasAttribute('data-now')).toBe(true);
    expect(calls[0]?.margin).toBe('40dvh');
    expect(document.querySelector('[data-now]')).toHaveFocus();
  });

  it('and to the top, focusing the title, when there is no now line', () => {
    setFixedNow(new Date(2026, 9, 22, 5, 0)); // before waking up at 06:30
    setup(day());
    calls = [];
    act(() => requestTodayJump());
    expect(calls).toEqual([]);
    expect(scrollTo).toHaveBeenLastCalledWith({ top: 0, behavior: 'smooth' });
    expect(screen.getByRole('heading', { level: 1, name: t.title })).toHaveFocus();
  });

  it('and to the top while the now line is in view, then back to it once it is not', () => {
    const report = watchPositions();
    setup(day());
    const line = document.querySelector<HTMLElement>('[data-now]');
    report(line, 'in');
    calls = [];
    act(() => requestTodayJump());
    expect(calls).toEqual([]);
    expect(scrollTo).toHaveBeenLastCalledWith({ top: 0, behavior: 'smooth' });
    expect(screen.getByRole('heading', { level: 1, name: t.title })).toHaveFocus();
    report(line, 'below');
    act(() => requestTodayJump());
    expect(calls.map((c) => c.el)).toEqual([line]);
    expect(line).toHaveFocus();
  });

  it('goes to the top at once under reduced motion', () => {
    vi.spyOn(window, 'matchMedia').mockImplementation(
      (query) => ({ matches: query === '(prefers-reduced-motion: reduce)', media: query, addEventListener() {}, removeEventListener() {} }) as unknown as MediaQueryList,
    );
    setFixedNow(new Date(2026, 9, 22, 5, 0));
    setup(day());
    act(() => requestTodayJump());
    expect(scrollTo).toHaveBeenLastCalledWith({ top: 0, behavior: 'auto' });
  });

  it('after the last day chưa ghi, scrolls to the next habit once the card has gone', async () => {
    const h2 = habit('h2', { anchor: { type: 'entry', id: 'e2' }, startDate: '2026-10-20', levels: [{ from: '2026-10-20', text: 'Rót cốc nước', reason: 'start' }] });
    setup(day({ habits: [h2], data: { checkIns: keyed(done('h2', '2026-10-20')) } }));
    // The rows below move up by the card's height as it goes, so the scroll is measured after that.
    const cardThere: boolean[] = [];
    Element.prototype.scrollIntoView = function scrollIntoView(this: HTMLElement) {
      calls.push({ el: this, margin: this.style.scrollMarginTop });
      cardThere.push(screen.queryByRole('group', { name: /chưa ghi/ }) !== null);
    };
    calls = [];
    const group = screen.getByRole('group', { name: 'Hôm qua chưa ghi: Rót cốc nước' });
    await userEvent.click(within(group).getByRole('button', { name: t.backfillMissed }));
    expect(calls.map((c) => c.el.dataset.habitId)).toEqual(['h2']);
    expect(cardThere).toEqual([false]);
  });

  it('a tap counted before the screen opened moves nothing', () => {
    act(() => requestTodayJump());
    setup(day());
    expect(calls).toHaveLength(1); // the scroll on open, to the next habit
    expect(calls[0]?.el.dataset.habitId).toBe('h1');
    expect(document.querySelector('[data-now]')).not.toHaveFocus();
  });
});

describe('left-handed mode', () => {
  it('moves only the check control and hides the habit time', () => {
    const data = day({ habits: [habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: TODAY, timeMin: 425 })] });
    const { unmount } = setup(data);
    expect(screen.getByText('07:05')).toBeInTheDocument();
    unmount();
    setup({ ...data, settings: { ...data.settings, handedness: 'left' } });
    expect(screen.queryByText('07:05')).not.toBeInTheDocument();
    expect(checkButton().closest('li')?.className).toMatch(/left/);
  });
});

describe('sheets', () => {
  it('an unknown habit id goes back to the day', () => {
    const { location } = setup(day(), '/habit/nope', { kind: 'habit', id: 'nope' });
    expect(location.history?.at(-1)).toBe('/');
  });
});

// ---------------------------------------------------------------------------------------------
// Review fixes

const createDraft: HabitDraft = {
  mode: 'create',
  laws: {},
  dismissed: [],
  startedAt: NOW.toISOString(),
  behavior: 'Viết nhật ký 10 phút',
  twoMinute: 'Viết 1 dòng',
};
const reanchorDraft: HabitDraft = {
  mode: 'reanchor',
  reanchorHabitId: 'h1',
  anchor: { type: 'entry', id: 'e1' },
  laws: {},
  dismissed: [],
  startedAt: NOW.toISOString(),
  behavior: 'Đọc sách 20 phút',
  twoMinute: 'Mở sách, đọc 1 trang',
};

/** h1 done from 10-01, then confirmed misses on the last two scheduled days: rhythm missedTwice. */
function missedTwice(): AppData {
  const doneDays = Array.from({ length: 19 }, (_, i) => done('h1', addDays('2026-10-01', i)));
  return day({
    habits: [habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: '2026-10-01' })],
    data: { checkIns: keyed(...doneDays, missed('h1', addDays(TODAY, -2)), missed('h1', addDays(TODAY, -1))) },
  });
}

describe('storage warnings', () => {
  it('warns about the localStorage fallback too, with "Sao lưu ra tệp"', () => {
    const data = day();
    useAppStore.setState({ status: 'ready', profile: 'real', data, saveState: 'idle', storageKind: 'localstorage' });
    render(
      <Router hook={memoryLocation({ path: '/' }).hook}>
        <TodayScreen />
      </Router>,
    );
    expect(screen.getByText(t.storageLocal)).toBeInTheDocument();
    expect(screen.getByRole('button', { name: t.exportBackup })).toBeInTheDocument();
  });

  it('shows no storage warning on IndexedDB', () => {
    setup(day());
    expect(screen.queryByText(t.storageLocal)).toBeNull();
    expect(screen.queryByText(t.storageMemory)).toBeNull();
  });

  // The toast comes from AppShell (src/app/saveErrorNotice.ts), on every screen; the banner from Ngày.
  it('raises the save error as a toast with "Sao lưu ra tệp" when a save fails mid-session', () => {
    setup(day());
    renderHook(() => useSaveErrorNotice());
    expect(toast()).toBeNull();
    act(() => useAppStore.setState({ saveState: 'error' }));
    expect(screen.getByText(t.storageSaveError)).toBeInTheDocument(); // the banner
    expect(toast()?.text).toBe(t.storageSaveError);
    expect(toast()?.actions?.map((a) => a.label)).toEqual([t.exportBackup]);
  });

  it('waits for an actionable toast (a check-off with Hoàn tác) before raising the save error', () => {
    setup(day());
    renderHook(() => useSaveErrorNotice());
    act(() => {
      useUIStore.setState({ toast: { id: 1, text: 'Đã ghi', tone: 'success', actions: [{ label: 'Hoàn tác', onClick: () => {}, undo: true }], durationMs: 10_000 } });
      useAppStore.setState({ saveState: 'error' });
    });
    expect(toast()?.text).toBe('Đã ghi');
    act(() => useUIStore.setState({ toast: null }));
    expect(toast()?.text).toBe(t.storageSaveError);
  });

  it('skips the deferred save-error toast when saving recovered meanwhile', () => {
    setup(day());
    renderHook(() => useSaveErrorNotice());
    act(() => {
      useUIStore.setState({ toast: { id: 1, text: 'Đã ghi', tone: 'success', actions: [{ label: 'Hoàn tác', onClick: () => {} }], durationMs: 10_000 } });
      useAppStore.setState({ saveState: 'error' });
    });
    act(() => useAppStore.setState({ saveState: 'idle' }));
    act(() => useUIStore.setState({ toast: null }));
    expect(toast()).toBeNull();
  });

  it('inside the demo, offers the backup of the real data and says what the file holds', () => {
    const data = day();
    useAppStore.setState({ status: 'ready', profile: 'demo', data, saveState: 'error', storageKind: 'indexeddb' });
    render(
      <Router hook={memoryLocation({ path: '/' }).hook}>
        <TodayScreen />
      </Router>,
    );
    renderHook(() => useSaveErrorNotice());
    expect(screen.getByText(`${t.storageSaveError} ${t.storageDemoHint}`)).toBeInTheDocument();
    expect(screen.getByRole('button', { name: t.exportBackup })).toBeInTheDocument();
    expect(toast()?.text).toBe(`${t.storageSaveError} ${t.storageDemoHint}`);
    expect(toast()?.actions?.map((a) => a.label)).toEqual([t.exportBackup]);
  });
});

describe('"Hoàn tác" is tied to the undo snapshot', () => {
  it('marks the check-off and uncheck undo actions, and drops them after an unlabelled change', async () => {
    const h2 = habit('h2', {
      anchor: { type: 'entry', id: 'e2' },
      startDate: '2026-10-20',
      levels: [{ from: '2026-10-20', text: 'Rót cốc nước', reason: 'start' }],
    });
    setup(day({ habits: [habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: TODAY }), h2], data: { checkIns: keyed(done('h2', '2026-10-20')) } }));
    await userEvent.click(checkButton());
    expect(toast()?.actions?.find((a) => a.label === copy.common.undo)?.undo).toBe(true);

    // A backfill answer is an unlabelled change: the snapshot goes, and so does Hoàn tác.
    const group = screen.getByRole('group', { name: 'Hôm qua chưa ghi: Rót cốc nước' });
    await userEvent.click(within(group).getByRole('button', { name: t.backfillDone }));
    expect(useAppStore.getState().undo).toBeNull();
    expect(toast()?.actions?.map((a) => a.label)).toEqual([t.doMore]);

    await userEvent.click(checkButton()); // re-tap: uncheck, with its own undo
    expect(toast()?.text).toBe(t.unchecked);
    expect(toast()?.actions?.[0]).toMatchObject({ label: copy.common.undo, undo: true });
  });
});

describe('amber block after a check-off that repairs the rhythm', () => {
  it('goes away, leaving an empty box that holds the row height', async () => {
    setup(missedTwice());
    expect(screen.getByText(copy.habit.missedTwice.text)).toBeInTheDocument();
    await userEvent.click(checkButton());
    expect(store().checkIns[`h1|${TODAY}`]).toMatchObject({ status: 'done' });
    expect(screen.queryByText(copy.habit.missedTwice.text)).toBeNull();
    expect(screen.queryByRole('button', { name: copy.habit.missedTwice.shrink })).toBeNull();
    const row = checkButton().closest('li') as HTMLElement;
    const held = row.querySelector('[aria-hidden="true"][class*="amberHold"]');
    expect(held).not.toBeNull();
    expect(held?.childElementCount).toBe(0);

    // Unchecking brings back the state the block belongs to.
    await userEvent.click(checkButton());
    expect(screen.getByText(copy.habit.missedTwice.text)).toBeInTheDocument();
  });

  it('"Giữ nguyên, hôm nay tôi làm" hands focus to the row check when the block goes away', async () => {
    setup(missedTwice());
    await userEvent.click(screen.getByRole('button', { name: copy.habit.missedTwice.keep }));
    expect(screen.queryByText(copy.habit.missedTwice.text)).toBeNull();
    expect(checkButton()).toHaveFocus();
  });
});

describe('check control state in words', () => {
  it('describes pending, rested, paused and not-today checks differently', () => {
    const lvl = (text: string) => [{ from: '2026-10-01', text, reason: 'start' as const }];
    setup(
      day({
        habits: [
          habit('hp', { anchor: { type: 'entry', id: 'e1' }, levels: lvl('Đọc 1 trang'), startDate: '2026-10-01' }),
          habit('hs', { anchor: { type: 'entry', id: 'e2' }, levels: lvl('Rót cốc nước'), startDate: '2026-10-01' }),
          habit('hz', {
            anchor: { type: 'entry', id: 'e1' },
            levels: lvl('Nghe 1 phút podcast'),
            startDate: '2026-10-01',
            lifecycle: 'paused',
            pauses: [{ from: '2026-10-20' }],
          }),
          habit('hn', {
            anchor: { type: 'entry', id: 'e2' },
            levels: lvl('Giãn cơ 1 động tác'),
            startDate: '2026-10-01',
            schedules: [{ from: '2026-10-01', value: { kind: 'weekends' } }],
          }),
        ],
        data: { checkIns: keyed(skipped('hs', TODAY)) },
      }),
    );
    const said = (action: string) => screen.getByRole('button', { name: t.checkLabel(action) });
    expect(said('Đọc 1 trang')).toHaveAccessibleDescription(t.checkState.pending);
    expect(said('Rót cốc nước')).toHaveAccessibleDescription(t.checkState.skipped);
    expect(said('Nghe 1 phút podcast')).toHaveAccessibleDescription(t.checkState.paused);
    expect(said('Giãn cơ 1 động tác')).toHaveAccessibleDescription(t.checkState.notScheduled);
  });
});

describe('draft resume block', () => {
  const draftCard = (name: string) => screen.queryByRole('button', { name: `${t.draftContinue}: ${name}, ${t.draftShort}` });

  it('the card hands over to the wizard\'s resume, which pushes the steps in order', async () => {
    useDraftStore.setState({ draft: createDraft, stash: null });
    setup(day());
    const card = draftCard('Viết 1 dòng');
    expect(card).toHaveTextContent('Viết 1 dòng');
    expect(card).toHaveTextContent(t.draftShort);
    await userEvent.click(card as HTMLElement);
    expect(resumeDraft).toHaveBeenCalledTimes(1);
  });

  it('names a draft with nothing typed yet "Thói quen mới"', () => {
    useDraftStore.setState({ draft: { ...createDraft, behavior: undefined, twoMinute: '  ' }, stash: null });
    setup(day());
    expect(draftCard(t.draftNameFallback)).toBeInTheDocument();
  });

  it('never presents a re-anchor draft as a habit being added', () => {
    useDraftStore.setState({ draft: reanchorDraft, stash: null });
    setup(day());
    expect(screen.queryByRole('button', { name: /^Làm tiếp/ })).toBeNull();
  });

  it('shows the create draft a re-anchor session set aside, and "Bỏ nháp" discards that one', async () => {
    useDraftStore.setState({ draft: reanchorDraft, stash: createDraft });
    setup(day());
    expect(draftCard('Viết 1 dòng')).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: t.draftDiscard }));
    const dialog = screen.getByRole('dialog', { name: t.draftDiscardTitle });
    await userEvent.click(within(dialog).getByRole('button', { name: t.draftDiscardConfirm }));
    expect(useDraftStore.getState()).toMatchObject({ draft: null, stash: null });
    expect(screen.queryByRole('button', { name: /^Làm tiếp/ })).toBeNull();
  });
});

describe('a day with no habit yet', () => {
  const markNames = () => screen.queryAllByRole('button', { name: /^Thêm thói quen sau / }).map((b) => b.getAttribute('aria-label'));

  it('marks the suggested entries with "+ Thói quen", which starts the wizard after that entry', async () => {
    setup(day({ habits: [] }));
    expect(markNames()).toEqual([
      t.anchorMarkName('Chuông báo thức reo'),
      t.anchorMarkName('Pha cà phê'),
      t.anchorMarkName('Ăn sáng'),
    ]);
    const mark = screen.getByRole('button', { name: t.anchorMarkName('Pha cà phê') });
    expect(mark).toHaveTextContent(t.anchorMark);
    // Beside the row's own button, not inside it: the row still opens its sheet.
    const row = mark.closest('li') as HTMLElement;
    expect(row.querySelector('button')).toHaveAccessibleName(/^07:00, Pha cà phê/);
    await userEvent.click(mark);
    expect(startHabit).toHaveBeenCalledWith({ anchor: { type: 'entry', id: 'e1' } });
  });

  it('shows one short line, which takes focus on open, and no suggestion button', () => {
    setup(day({ habits: [] }));
    expect(screen.getByText(t.emptyText)).toHaveFocus();
    expect(screen.queryByRole('button', { name: 'Xem gợi ý' })).toBeNull();
  });

  it('drops the line and every mark once there is a habit', () => {
    setup(day());
    expect(markNames()).toEqual([]);
    expect(screen.queryByText(t.emptyText)).toBeNull();
    expect(screen.queryByText(t.emptyTextNoMarks)).toBeNull();
  });

  it('with nothing that suits a first habit, points at the foot button and marks none', () => {
    const data = day({ habits: [] });
    for (const e of Object.values(data.entries)) e.rating = '-';
    setup(data);
    expect(screen.getByText(t.emptyTextNoMarks)).toHaveFocus();
    expect(markNames()).toEqual([]);
  });

  it('sends the old #/suggest link to the day, with or without habits', () => {
    const empty = setup(day({ habits: [] }), '/suggest', { kind: 'suggest' });
    expect(empty.location.history?.at(-1)).toBe('/');
    expect(document.querySelector('dialog[open]')).toBeNull();
    empty.unmount();
    const { location } = setup(day(), '/suggest', { kind: 'suggest' });
    expect(location.history?.at(-1)).toBe('/');
    expect(document.querySelector('dialog[open]')).toBeNull();
  });
});

describe('focus after the backfill block goes away', () => {
  it('moves to the next pending habit\'s check when the last row is answered', async () => {
    const h2 = habit('h2', {
      anchor: { type: 'entry', id: 'e2' },
      startDate: '2026-10-20',
      levels: [{ from: '2026-10-20', text: 'Rót cốc nước', reason: 'start' }],
    });
    setup(day({ habits: [h2], data: { checkIns: keyed(done('h2', '2026-10-20')) } }));
    const group = screen.getByRole('group', { name: 'Hôm qua chưa ghi: Rót cốc nước' });
    await userEvent.click(within(group).getByRole('button', { name: t.backfillMissed }));
    expect(screen.queryByText(/chưa ghi/)).toBeNull();
    expect(screen.getByRole('button', { name: t.checkLabel('Rót cốc nước') })).toHaveFocus();
  });

  it('also after "Để sau"', async () => {
    const h2 = habit('h2', { anchor: { type: 'entry', id: 'e2' }, startDate: '2026-10-20' });
    setup(day({ habits: [h2], data: { checkIns: keyed(done('h2', '2026-10-20')) } }));
    await userEvent.click(screen.getByRole('button', { name: t.backfillLater }));
    // h2 is still pending today, so its check takes the focus.
    expect(document.activeElement?.closest('[data-habit-id]')?.getAttribute('data-habit-id')).toBe('h2');
  });
});

// ---------------------------------------------------------------------------------------------
// v1.2: the feel question on the check-off toast, the review offer, BackfillBlock in R1

describe('feel question on the check-off toast (SPEC §14.4 T1)', () => {
  const f = copy.habit.feel;
  const e2Habit = (startDate: string) =>
    habit('h2', { anchor: { type: 'entry', id: 'e2' }, startDate, levels: [{ from: startDate, text: 'Rót cốc nước', reason: 'start' }] });
  /** h1 has been on its start level for 7 days: its next check-off asks how the level felt. */
  const settled = (more: Habit[] = []) =>
    day({ habits: [habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: '2026-10-15' }), ...more] });

  it('saves the check first, then asks on the same toast with the usual actions', async () => {
    setup(settled());
    await userEvent.click(checkButton());
    expect(store().checkIns[`h1|${TODAY}`]).toMatchObject({ status: 'done', size: 'twoMinute', feelAsked: true });
    expect(toast()?.text).toBe(f.toast('Mở sách, đọc 1 trang'));
    expect(toast()?.text).toBe('Đã ghi: Mở sách, đọc 1 trang. Hôm nay bạn thấy việc này nhẹ hay nặng?');
    expect(toast()?.actions?.map((a) => a.label)).toEqual([t.doMore, copy.common.undo]);
    expect(toast()?.choices).toMatchObject({ habitId: 'h1', date: TODAY });
    expect(toast()?.durationMs).toBe(10_000);
    expect(checkButton()).toHaveAttribute('aria-pressed', 'true');
  });

  it('never doubles the full stop after an action typed with its own', async () => {
    const dotted = habit('h1', {
      anchor: { type: 'entry', id: 'e1' },
      startDate: '2026-10-15',
      levels: [{ from: '2026-10-15', text: 'Mở sách, đọc 1 trang.', reason: 'start' }],
    });
    setup(day({ habits: [dotted] }));
    await userEvent.click(screen.getByRole('button', { name: 'Đã làm: Mở sách, đọc 1 trang.' }));
    expect(toast()?.text).toBe('Đã ghi: Mở sách, đọc 1 trang. Hôm nay bạn thấy việc này nhẹ hay nặng?');
  });

  it('a pick sets, changes and clears the feel on the same toast, and Hoàn tác still undoes the check-off', async () => {
    setup(settled());
    await userEvent.click(checkButton());
    const asked = toast();
    act(() => asked?.choices?.onPick('heavy'));
    expect(store().checkIns[`h1|${TODAY}`]).toMatchObject({ feel: 'heavy', feelAsked: true });
    act(() => asked?.choices?.onPick('light'));
    expect(store().checkIns[`h1|${TODAY}`]).toMatchObject({ feel: 'light' });
    act(() => asked?.choices?.onPick(null));
    expect(store().checkIns[`h1|${TODAY}`]).not.toHaveProperty('feel');
    expect(store().checkIns[`h1|${TODAY}`]).toMatchObject({ status: 'done', feelAsked: true });
    act(() => asked?.choices?.onPick('right'));
    // The picks extend the check-off's undo: the toast is never replaced and keeps Hoàn tác.
    expect(toast()).toBe(asked);
    expect(useAppStore.getState().undo?.label).toBe('Đã ghi: Mở sách, đọc 1 trang');

    clickToastAction(copy.common.undo);
    expect(store().checkIns[`h1|${TODAY}`]).toBeUndefined();
    expect(checkButton()).toHaveAttribute('aria-pressed', 'false');

    // Undo took feelAsked with it, so the next check-off asks again.
    await userEvent.click(checkButton());
    expect(toast()?.choices).toMatchObject({ habitId: 'h1', date: TODAY });
  });

  it('"Đã làm nhiều hơn" keeps the question on its follow-up toast; a pick then applies without undo', async () => {
    setup(settled());
    await userEvent.click(checkButton());
    const choices = toast()?.choices;
    clickToastAction(t.doMore);
    expect(store().checkIns[`h1|${TODAY}`]).toMatchObject({ size: 'more', feelAsked: true });
    expect(toast()?.text).toBe(f.toastMore);
    expect(toast()?.choices).toBe(choices);
    act(() => toast()?.choices?.onPick('right'));
    expect(store().checkIns[`h1|${TODAY}`]).toMatchObject({ size: 'more', feel: 'right', feelAsked: true });
    expect(useAppStore.getState().undo).toBeNull();
  });

  it('asks once a day across habits: the next check-off gets the plain toast', async () => {
    setup(settled([e2Habit('2026-10-01')]));
    await userEvent.click(checkButton());
    expect(toast()?.choices).toBeDefined();
    await userEvent.click(screen.getByRole('button', { name: t.checkLabel('Rót cốc nước') }));
    expect(toast()?.text).toBe('Đã ghi: Rót cốc nước');
    expect(toast()?.choices).toBeUndefined();
    expect(store().checkIns[`h2|${TODAY}`]).not.toHaveProperty('feelAsked');
  });

  it('never asks in the first week of a habit, nor for a bonus vote', async () => {
    const weekends = habit('h2', {
      anchor: { type: 'entry', id: 'e2' },
      startDate: '2026-10-01',
      levels: [{ from: '2026-10-01', text: 'Rót cốc nước', reason: 'start' }],
      schedules: [{ from: '2026-10-01', value: { kind: 'weekends' } }],
    });
    setup(day({ habits: [habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: '2026-10-19' }), weekends] }));
    await userEvent.click(checkButton());
    expect(toast()?.text).toBe('Đã ghi: Mở sách, đọc 1 trang');
    expect(toast()?.choices).toBeUndefined();
    await userEvent.click(screen.getByRole('button', { name: t.checkLabel('Rót cốc nước') }));
    expect(toast()?.choices).toBeUndefined();
    expect(store().checkIns[`h1|${TODAY}`]).not.toHaveProperty('feelAsked');
    expect(store().checkIns[`h2|${TODAY}`]).not.toHaveProperty('feelAsked');
  });
});

describe('weekly review offer in the foot (SPEC §14.2)', () => {
  const r = copy.review;
  /** h1 done every day from 01/10 to 12/10: the week of 12/10 is reviewable, and with 12 check-ins and
   *  no export the backup reminder shows too. */
  const reviewable = () =>
    day({
      habits: [habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: '2026-10-01' })],
      data: { checkIns: keyed(...Array.from({ length: 12 }, (_, i) => done('h1', addDays('2026-10-01', i)))) },
    });
  const follows = (a: Node, b: Node) => (a.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_FOLLOWING) !== 0;

  it('on Monday sits between Thêm thói quen mới and the backup reminder; Để sau hands focus back up', async () => {
    setFixedNow(new Date(2026, 9, 19, 8, 0)); // Monday 19/10
    setup(reviewable());
    const add = screen.getByRole('button', { name: t.addHabit });
    const offer = screen.getByText(r.offer);
    expect(follows(add, offer)).toBe(true);
    expect(follows(offer, screen.getByText(t.backupReminder(t.backupNever)))).toBe(true);

    await userEvent.click(screen.getByRole('button', { name: r.offerLaterName }));
    expect(store().progress.reviewDismissedWeek).toBe('2026-10-12');
    expect(screen.queryByText(r.offer)).toBeNull();
    expect(toast()?.text).toBe(r.offerLaterToast);
    expect(add).toHaveFocus();
  });

  it('on Sunday only from 17:00, with the Sunday wording', () => {
    setFixedNow(new Date(2026, 9, 25, 10, 0)); // Sunday 25/10, morning
    const { unmount } = setup(reviewable());
    expect(screen.queryByText(r.offerSunday)).toBeNull();
    unmount();
    setFixedNow(new Date(2026, 9, 25, 18, 0));
    setup(reviewable());
    expect(screen.getByText(r.offerSunday)).toBeInTheDocument();
  });

  it('is not offered mid-week', () => {
    setup(reviewable()); // Thursday
    expect(screen.queryByText(r.offer)).toBeNull();
    expect(screen.queryByText(r.offerSunday)).toBeNull();
  });
});

describe('BackfillBlock showLater', () => {
  const h2 = habit('h2', { startDate: '2026-10-20', levels: [{ from: '2026-10-20', text: 'Rót cốc nước', reason: 'start' }] });
  const pending = [{ habitId: 'h2', date: '2026-10-21' }];

  it('keeps "Để sau" by default and drops it with showLater={false}, as R1 does', () => {
    useAppStore.setState({ status: 'ready', profile: 'real', data: day({ habits: [h2] }), undo: null });
    const { unmount } = render(<BackfillBlock pending={pending} />);
    expect(screen.getByRole('button', { name: t.backfillLater })).toBeInTheDocument();
    unmount();

    render(<BackfillBlock pending={pending} showLater={false} />);
    expect(screen.getByRole('group', { name: 'Hôm qua chưa ghi: Rót cốc nước' })).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: t.backfillLater })).toBeNull();
  });

  it('lists three rows, and "Xem thêm" moves focus to the first row it brings in', async () => {
    useAppStore.setState({ status: 'ready', profile: 'real', data: day({ habits: [h2] }), undo: null });
    const four = ['2026-10-21', '2026-10-20', '2026-10-19', '2026-10-18'].map((date) => ({ habitId: 'h2', date }));
    render(<BackfillBlock pending={four} showLater={false} />);
    expect(screen.getAllByRole('group')).toHaveLength(3);
    await userEvent.click(screen.getByRole('button', { name: t.backfillMore(1) }));
    const fourth = screen.getByRole('group', { name: 'Chủ nhật 18/10 chưa ghi: Rót cốc nước' });
    expect(within(fourth).getByRole('button', { name: t.backfillDone })).toHaveFocus();
  });
});
