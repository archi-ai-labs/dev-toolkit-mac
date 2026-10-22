import { act, fireEvent, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { vi as copy } from '../../copy/vi';
import {
  appData,
  avoided,
  byId,
  entry,
  habit,
  identity,
  plan,
  planTask,
  slip,
} from '../../domain/__fixtures__/builders';
import { addDays } from '../../domain/time';
import type { AppData, BreakPlan } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { useAppStore } from '../../store/appStore';
import { setPlanStarted, useUIStore } from '../../store/uiStore';
import { TodayScreen, type TodaySheet } from './TodayScreen';

vi.mock('../wizard/start', () => ({
  useStartHabit: () => vi.fn(),
  useStartReanchor: () => vi.fn(),
  useResumeDraft: () => vi.fn(),
}));
// B1 belongs to the break feature; here it only has to be mounted with the right id and onClose.
vi.mock('../break/PlanSheet', () => ({
  PlanSheet: (p: { id: string; onClose: () => void }) => (
    <button type="button" onClick={p.onClose}>
      plan sheet {p.id}
    </button>
  ),
}));

const t = copy.breakPlan.row;
const TODAY = '2026-10-22';
const NOW = new Date(2026, 9, 22, 7, 40);
const LABEL = 'Lướt điện thoại trên giường';
const ROW_NAME = `06:32, ${LABEL}, đánh giá: đi ngược, đang bớt`;
const AVOID_NAME = `Đã tránh được: ${LABEL}`;

/** P1 on e1: two pending tasks (hide, then block), three avoidances before today, identity i1. */
function livePlan(over: Partial<BreakPlan> = {}): BreakPlan {
  return plan('p1', {
    entryId: 'e1',
    identityId: 'i1',
    startDate: addDays(TODAY, -3),
    invisible: [planTask('t1', 'Chuyển cục sạc ra khỏi phòng ngủ')],
    difficult: [planTask('t2', 'Đăng xuất mạng xã hội, không lưu mật khẩu')],
    events: [avoided(addDays(TODAY, -2), 0), avoided(addDays(TODAY, -1), 1), avoided(addDays(TODAY, -1), 2)],
    ...over,
  });
}

/** Wake 06:30, the '−' entry 06:32, Đánh răng 06:50 (anchor of h1), Đi ngủ 23:30. */
function day(plans: BreakPlan[] = [livePlan()], over: Partial<AppData> = {}): AppData {
  const base = appData();
  return appData({
    identities: byId(identity('i1', { statement: 'giữ sức khỏe' })),
    entries: byId(
      entry('wake', { role: 'wake', label: 'Chuông báo thức reo', kind: 'event', timeMin: 390, order: 1000, rating: '=' }),
      entry('e1', { label: LABEL, timeMin: 392, order: 2000, rating: '-', location: 'phòng ngủ' }),
      entry('e2', { label: 'Đánh răng', timeMin: 410, order: 3000, rating: '+' }),
      entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1410, order: 1_000_000, rating: '-' }),
    ),
    habits: byId(habit('h1', { anchor: { type: 'entry', id: 'e2' }, startDate: TODAY })),
    breakPlans: byId(...plans),
    progress: { ...base.progress, onboardingStep: 'done', ratedAt: '2026-10-01T00:00:00.000Z' },
    ...over,
  });
}

function view(sheet?: TodaySheet) {
  return <TodayScreen sheet={sheet} />;
}

function setup(data: AppData, path = '/', sheet?: TodaySheet) {
  useAppStore.setState({ status: 'ready', profile: 'real', data, undo: null, saveState: 'idle', storageKind: 'indexeddb' });
  const location = memoryLocation({ path, record: true });
  const result = render(<Router hook={location.hook}>{view(sheet)}</Router>);
  const rerender = (next?: TodaySheet) => result.rerender(<Router hook={location.hook}>{view(next)}</Router>);
  return { ...result, rerender, location };
}

const store = () => useAppStore.getState().data;
const toast = () => useUIStore.getState().toast;
const avoidButton = () => screen.getByRole('button', { name: AVOID_NAME });
const planRowEl = () => avoidButton().closest('li') as HTMLElement;
const avoidedCount = () => store().breakPlans.p1?.events.filter((e) => e.type === 'avoided').length;
function clickToastAction(label: string) {
  const action = toast()?.actions?.find((a) => a.label === label);
  expect(action).toBeDefined();
  act(() => action?.onClick());
}

const vibrate = vi.fn();
beforeEach(() => {
  setFixedNow(NOW);
  vibrate.mockReset();
  Object.defineProperty(navigator, 'vibrate', { value: vibrate, configurable: true, writable: true });
  useUIStore.setState({ toast: null, insertion: null, planStarted: null, expandedRuns: new Set() });
});
afterEach(() => {
  setFixedNow(null);
  Reflect.deleteProperty(navigator, 'vibrate');
});

describe('T1 row with a live plan (SPEC §13.5)', () => {
  it('names the label "…, đánh giá: đi ngược, đang bớt", drops the rating glyph and opens the plan sheet', async () => {
    const { location } = setup(day());
    const label = screen.getByRole('button', { name: ROW_NAME });
    expect(within(planRowEl()).queryByText('−')).not.toBeInTheDocument();
    await userEvent.click(label);
    expect(location.history?.at(-1)).toBe('/break/p1');
  });

  it('the AvoidControl is named for the entry, described in words, and never pressed', () => {
    setup(day());
    expect(avoidButton()).toHaveAccessibleDescription('chạm mỗi khi bạn vừa tránh được');
    expect(avoidButton()).not.toHaveAttribute('aria-pressed');
  });

  it('Line P is the hollow pile, named with the total and the 4-week count, with the count after it', () => {
    setup(day());
    expect(
      within(planRowEl()).getByRole('img', {
        name: `Kế hoạch bớt ${LABEL}: đã tránh 3 lần, 3 lần trong 4 tuần gần đây`,
      }),
    ).toBeInTheDocument();
    expect(within(planRowEl()).getByText('Đã tránh 3 lần')).toBeInTheDocument();
  });

  it('with nothing logged yet, Line P is the hint and draws no strip', () => {
    setup(day([livePlan({ events: [] })]));
    expect(within(planRowEl()).getByText(t.empty)).toBeInTheDocument();
    expect(within(planRowEl()).queryByRole('img')).not.toBeInTheDocument();
  });

  it('keeps the DOM order of a habit row: label, control, pile, Line Q', () => {
    setup(day());
    const order = Array.from(planRowEl().querySelectorAll('button, [role="img"], input')).map(
      (el) => el.getAttribute('aria-label') ?? el.closest('label')?.textContent ?? '',
    );
    expect(order).toEqual([
      ROW_NAME,
      AVOID_NAME,
      `Kế hoạch bớt ${LABEL}: đã tránh 3 lần, 3 lần trong 4 tuần gần đây`,
      'Làm một lần: chuyển cục sạc ra khỏi phòng ngủ',
    ]);
  });

  it('a tap logs one avoidance with haptics and a toast with "Hoàn tác", naming the identity', () => {
    setup(day());
    fireEvent.click(avoidButton());

    expect(avoidedCount()).toBe(4);
    expect(store().breakPlans.p1?.events.at(-1)).toMatchObject({ type: 'avoided', date: TODAY });
    expect(vibrate).toHaveBeenCalledTimes(1);
    expect(toast()?.text).toBe('Đã ghi thêm một lần tránh được, đúng với người giữ sức khỏe. Tổng cộng 4 lần.');
    expect(toast()?.actions).toEqual([expect.objectContaining({ label: copy.common.undo, undo: true })]);
    // The control looks the same; today's count is only in its description and the pile.
    expect(avoidButton()).toHaveAccessibleDescription('hôm nay đã ghi 1 lần, chạm mỗi khi bạn vừa tránh được');
    expect(within(planRowEl()).getByText('Đã tránh 4 lần')).toBeInTheDocument();

    clickToastAction(copy.common.undo);
    expect(avoidedCount()).toBe(3);
  });

  it('without an active identity the toast gives only the total, and no haptics when they are off', () => {
    const data = day([livePlan({ identityId: undefined })]);
    setup({ ...data, settings: { ...data.settings, haptics: false } });
    fireEvent.click(avoidButton());
    expect(toast()?.text).toBe('Đã ghi thêm một lần tránh được. Tổng cộng 4 lần.');
    expect(vibrate).not.toHaveBeenCalled();
  });

  it('the first avoidance swaps the hint for the strip', () => {
    setup(day([livePlan({ events: [] })]));
    fireEvent.click(avoidButton());
    expect(within(planRowEl()).queryByText(t.empty)).not.toBeInTheDocument();
    expect(
      within(planRowEl()).getByRole('img', { name: `Kế hoạch bớt ${LABEL}: đã tránh 1 lần, 1 lần trong 4 tuần gần đây` }),
    ).toBeInTheDocument();
  });

  it('the 21st tap of a day writes nothing and says the daily maximum', () => {
    const full = Array.from({ length: 20 }, (_, i) => avoided(TODAY, i));
    setup(day([livePlan({ events: full })]));
    fireEvent.click(avoidButton());
    expect(avoidedCount()).toBe(20);
    expect(toast()?.text).toBe('Mỗi ngày ghi được tối đa 20 lần.');
    expect(toast()?.actions).toBeUndefined();
  });

  it('ticking the Line Q task completes it, moves on to the next task and puts focus on the control', async () => {
    setup(day());
    await userEvent.click(screen.getByRole('checkbox', { name: 'Làm một lần: chuyển cục sạc ra khỏi phòng ngủ' }));
    expect(store().breakPlans.p1?.invisible[0]?.doneAt).toBeDefined();
    expect(toast()?.text).toBe(`Đã xong. Từ giờ “${LABEL}” sẽ khó xảy ra hơn.`);
    expect(screen.getByRole('checkbox', { name: 'Làm một lần: đăng xuất mạng xã hội, không lưu mật khẩu' })).not.toBeChecked();
    expect(avoidButton()).toHaveFocus();
  });

  it('after two slips Line Q says the plan needs adjusting and opens the plan sheet', async () => {
    const events = [slip(addDays(TODAY, -2), 'vừa tắt báo thức'), slip(addDays(TODAY, -1))];
    const { location } = setup(day([livePlan({ events })]));
    await userEvent.click(within(planRowEl()).getByRole('button', { name: t.check }));
    expect(location.history?.at(-1)).toBe('/break/p1');
  });

  it('when the review is due and no task is left, Line Q opens Nhìn lại', async () => {
    const done = { doneAt: '2026-10-16T08:00:00.000Z' };
    const p = livePlan({
      startDate: addDays(TODAY, -7),
      invisible: [planTask('t1', 'Chuyển cục sạc ra khỏi phòng ngủ', done)],
      difficult: [],
    });
    const { location } = setup(day([p]));
    await userEvent.click(within(planRowEl()).getByRole('button', { name: t.review }));
    expect(location.history?.at(-1)).toBe('/break/p1/reflect');
  });

  it('with no next step there is no Line Q', () => {
    const p = livePlan({ invisible: [planTask('t1', 'Chuyển cục sạc ra khỏi phòng ngủ', { doneAt: '2026-10-20T08:00:00.000Z' })], difficult: [] });
    setup(day([p]));
    expect(within(planRowEl()).queryByRole('checkbox')).not.toBeInTheDocument();
    expect(within(planRowEl()).getAllByRole('button').map((b) => b.getAttribute('aria-label'))).toEqual([ROW_NAME, AVOID_NAME]);
  });

  it('left-handed, the control moves to the time column and the row leaves out its time', () => {
    const data = day();
    const { unmount } = setup(data);
    expect(within(planRowEl()).getByText('06:32')).toBeInTheDocument();
    unmount();
    setup({ ...data, settings: { ...data.settings, handedness: 'left' } });
    expect(within(planRowEl()).queryByText('06:32')).not.toBeInTheDocument();
    expect(planRowEl().className).toMatch(/left/);
  });

  it('on a day the entry is not scheduled the control still shows and still logs', () => {
    const data = day();
    const e1 = data.entries.e1;
    if (e1) data.entries.e1 = { ...e1, schedule: { kind: 'weekends' } };
    setup(data);
    expect(screen.getByRole('button', { name: `06:32, ${LABEL}, đánh giá: đi ngược, hôm nay không có, đang bớt` })).toBeInTheDocument();
    fireEvent.click(avoidButton());
    expect(avoidedCount()).toBe(4);
  });

  it('an ended plan leaves the row exactly as in v1', () => {
    setup(day([livePlan({ status: 'ended', reviewOn: undefined, endedAt: '2026-10-21T08:00:00.000Z' })]));
    const row = screen.getByRole('button', { name: `06:32, ${LABEL}, đánh giá: đi ngược` });
    expect(within(row).getByText('−')).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: AVOID_NAME })).not.toBeInTheDocument();
  });
});

describe('the plan sheet over Ngày', () => {
  it('mounts B1 for /break/:id and closes it with back', async () => {
    const { location } = setup(day(), '/break/p1', { kind: 'break', id: 'p1' });
    await userEvent.click(screen.getByRole('button', { name: 'plan sheet p1' }));
    expect(location.history?.at(-1)).toBe('/');
  });

  it('an unknown plan id goes back to the day', () => {
    const { location } = setup(day(), '/break/nope', { kind: 'break', id: 'nope' });
    expect(screen.queryByRole('button', { name: /plan sheet/ })).not.toBeInTheDocument();
    expect(location.history?.at(-1)).toBe('/');
  });
});

describe('landing on Ngày after "Bắt đầu bớt" (SPEC §13.2)', () => {
  const realScroll = Element.prototype.scrollIntoView;
  let calls: { el: HTMLElement; margin: string }[] = [];
  beforeEach(() => {
    calls = [];
    Element.prototype.scrollIntoView = function scrollIntoView(this: HTMLElement) {
      calls.push({ el: this, margin: this.style.scrollMarginTop });
    };
  });
  afterEach(() => {
    Element.prototype.scrollIntoView = realScroll;
  });

  it('scrolls the plan row to 40% and focuses its AvoidControl once, instead of the next habit', () => {
    setPlanStarted('e1');
    setup(day());
    expect(calls).toHaveLength(1);
    expect(calls[0]?.el.dataset.entryId).toBe('e1');
    expect(calls[0]?.margin).toBe('40dvh');
    expect(avoidButton()).toHaveFocus();
    expect(useUIStore.getState().planStarted).toBeNull();
  });

  it('waits while the entry sheet the wizard unwinds through is still open', () => {
    setPlanStarted('e1');
    const { rerender } = setup(day(), '/entry/e1', { kind: 'entry', id: 'e1' });
    expect(useUIStore.getState().planStarted).toEqual({ entryId: 'e1' });
    expect(calls.some((c) => c.el.dataset.entryId === 'e1')).toBe(false);

    rerender(undefined);
    expect(useUIStore.getState().planStarted).toBeNull();
    expect(calls.at(-1)?.el.dataset.entryId).toBe('e1');
    expect(avoidButton()).toHaveFocus();
  });

  it('clears the target when the row is not on the day', () => {
    setPlanStarted('gone');
    setup(day());
    expect(useUIStore.getState().planStarted).toBeNull();
  });
});
