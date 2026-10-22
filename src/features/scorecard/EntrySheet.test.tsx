import { act, cleanup, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { vi as copy } from '../../copy/vi';
import { appData, avoided, byId, entry, habit, identity, plan } from '../../domain/__fixtures__/builders';
import type { AppData } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { useAppStore } from '../../store/appStore';
import { useUIStore } from '../../store/uiStore';
import { EntrySheet } from './EntrySheet';

const startHabit = vi.fn();
vi.mock('../wizard/start', () => ({ useStartHabit: () => startHabit, useStartReanchor: () => vi.fn() }));
const startBreak = vi.fn();
vi.mock('../break/start', () => ({ useStartBreak: () => startBreak, useStartReplacement: () => vi.fn() }));

const t = copy.today.entry;
const NOW = new Date(2026, 9, 22, 7, 40);

function day(over: Partial<AppData> = {}): AppData {
  const base = appData();
  return appData({
    identities: byId(identity('i1', { statement: 'đọc sách' })),
    entries: byId(
      entry('wake', { role: 'wake', label: 'Thức dậy', timeMin: 390, order: 1000 }),
      entry('e1', { label: 'Pha cà phê', timeMin: 420, order: 2000, rating: '=' }),
      entry('e2', { label: 'Ăn sáng', timeMin: 435, order: 3000, rating: '+' }),
      entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1380, order: 1_000_000 }),
    ),
    habits: byId(habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: '2026-10-22' })),
    progress: { ...base.progress, onboardingStep: 'done', ratedAt: '2026-10-01T00:00:00.000Z' },
    ...over,
  });
}

function setup(id: string, data = day()) {
  useAppStore.setState({ status: 'ready', profile: 'real', data, undo: null, saveState: 'idle' });
  const location = memoryLocation({ path: `/entry/${id}`, record: true });
  const onClose = vi.fn();
  render(
    <Router hook={location.hook}>
      <EntrySheet id={id} onClose={onClose} />
    </Router>,
  );
  return { location, onClose };
}

const store = () => useAppStore.getState().data;
const sheet = () => screen.getAllByRole('dialog')[0] as HTMLElement;

beforeEach(() => {
  setFixedNow(NOW);
  startHabit.mockReset();
  startBreak.mockReset();
  useUIStore.setState({ toast: null });
});
afterEach(() => setFixedNow(null));

describe('T1a entry sheet', () => {
  it('is titled with the label and starts a habit after this entry', async () => {
    setup('e1');
    expect(within(sheet()).getByRole('heading', { name: 'Pha cà phê' })).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: t.addHabit }));
    expect(startHabit).toHaveBeenCalledWith({ anchor: { type: 'entry', id: 'e1' } });
  });

  it('asks to rate the day first while ratings are neither finished nor deferred', async () => {
    const data = day();
    const { location } = setup('e1', { ...data, progress: { ...data.progress, ratedAt: undefined } });
    expect(screen.queryByRole('button', { name: t.addHabit })).not.toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: t.rateFirst }));
    expect(location.history?.at(-1)).toBe('/edit-day/rate');
  });

  it('saves the label on blur', async () => {
    setup('e1');
    const input = screen.getByRole('textbox', { name: t.labelField });
    await userEvent.clear(input);
    await userEvent.type(input, 'Rót cà phê');
    expect(store().entries.e1?.label).toBe('Pha cà phê');
    await userEvent.tab();
    expect(store().entries.e1?.label).toBe('Rót cà phê');
  });

  it('reverts an emptied label instead of saving it', async () => {
    setup('e1');
    const input = screen.getByRole('textbox', { name: t.labelField });
    await userEvent.clear(input);
    await userEvent.tab();
    expect(store().entries.e1?.label).toBe('Pha cà phê');
    expect(input).toHaveValue('Pha cà phê');
  });

  it('rates the entry with three radios', async () => {
    setup('e1');
    await userEvent.click(screen.getByRole('radio', { name: copy.common.ratingLabel['-'] }));
    expect(store().entries.e1?.rating).toBe('-');
  });

  it('switches the kind to event', async () => {
    setup('e1');
    await userEvent.click(screen.getByRole('switch', { name: t.eventSwitch }));
    expect(store().entries.e1?.kind).toBe('event');
  });

  it('moves the entry and keeps the wake entry first', async () => {
    setup('e1');
    await userEvent.click(screen.getByRole('button', { name: t.up }));
    expect(store().entries.e1?.order).toBe(2000);
    await userEvent.click(screen.getByRole('button', { name: t.down }));
    expect((store().entries.e1?.order ?? 0) > (store().entries.e2?.order ?? 0)).toBe(true);
  });

  it('disables order and hides delete for bookends, and hides the add button for the sleep entry', async () => {
    setup('sleep');
    expect(screen.queryByRole('button', { name: t.remove })).not.toBeInTheDocument();
    expect(screen.getByRole('button', { name: t.up })).toHaveAttribute('aria-disabled', 'true');
    expect(screen.getByRole('button', { name: t.down })).toHaveAttribute('aria-disabled', 'true');
    await userEvent.click(screen.getByRole('button', { name: t.up }));
    expect(store().entries.sleep?.order).toBe(1_000_000);
    expect(screen.queryByRole('button', { name: t.addHabit })).not.toBeInTheDocument();
  });

  it('keeps the add button for the wake entry', () => {
    setup('wake');
    expect(screen.getByRole('button', { name: t.addHabit })).toBeInTheDocument();
  });

  it('deletes an entry without dependents, with undo', async () => {
    const { onClose } = setup('e2');
    await userEvent.click(screen.getByRole('button', { name: t.remove }));
    expect(store().entries.e2?.archivedAt).toBeDefined();
    expect(onClose).toHaveBeenCalled();
    const toast = useUIStore.getState().toast;
    expect(toast?.text).toBe('Đã xóa “Ăn sáng”');
    act(() => toast?.actions?.[0]?.onClick());
    expect(store().entries.e2?.archivedAt).toBeUndefined();
  });

  it('re-anchors dependents before deleting, defaulting to the previous entry', async () => {
    const { onClose } = setup('e1');
    await userEvent.click(screen.getByRole('button', { name: t.remove }));
    const dialog = screen.getByRole('dialog', { name: 'Có 1 thói quen đang gắn sau “Pha cà phê”. Chuyển sang gắn sau việc nào?' });
    expect(within(dialog).getByRole('radio', { name: /Thức dậy/ })).toBeChecked();

    await userEvent.click(within(dialog).getByRole('button', { name: copy.today.reanchor.other }));
    await userEvent.click(within(dialog).getByRole('radio', { name: /Ăn sáng/ }));
    expect(within(dialog).queryByRole('radio', { name: /Đi ngủ/ })).not.toBeInTheDocument();
    await userEvent.click(within(dialog).getByRole('button', { name: copy.today.reanchor.confirm }));

    expect(store().entries.e1?.archivedAt).toBeDefined();
    expect(store().habits.h1?.anchor).toEqual({ type: 'entry', id: 'e2' });
    expect(onClose).toHaveBeenCalled();
  });

  it('offers to move an entry whose new time comes before the entry above', async () => {
    setup('e2');
    const time = screen.getByLabelText(t.timeField);
    await userEvent.clear(time);
    await userEvent.type(time, '06:50');
    await userEvent.tab();
    expect(store().entries.e2?.timeMin).toBe(410);
    expect(screen.getByText('06:50 đang đứng sau 07:00. Chuyển lên đúng chỗ?')).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: t.outOfOrderMove }));
    expect((store().entries.e2?.order ?? 0) < (store().entries.e1?.order ?? 0)).toBe(true);
  });

  it('an unknown id goes back to the day', () => {
    const { location } = setup('nope');
    expect(location.history?.at(-1)).toBe('/');
  });
});

describe('T1a review fixes', () => {
  it('ties the delete toast "Hoàn tác" to the undo snapshot', async () => {
    setup('e2');
    await userEvent.click(screen.getByRole('button', { name: t.remove }));
    expect(useUIStore.getState().toast?.actions?.[0]).toMatchObject({ label: copy.common.undo, undo: true });
  });

  it('says the duration is in phút', () => {
    setup('e2');
    expect(screen.getByRole('textbox', { name: t.durationField })).toHaveAccessibleDescription(t.durationUnit);
  });

  it('offers to move the wake time when an entry is earlier than waking up, then returns focus', async () => {
    setup('e1');
    const time = screen.getByLabelText(t.timeField);
    await userEvent.clear(time);
    await userEvent.type(time, '05:45');
    await userEvent.tab();
    expect(store().entries.e1?.timeMin).toBe(345);
    expect(screen.getByText(t.beforeWake('05:45', 'Thức dậy', '06:30'))).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: t.beforeWakeMove }));
    expect(store().entries.wake?.timeMin).toBe(345);
    expect(screen.queryByText(t.beforeWake('05:45', 'Thức dậy', '06:30'))).toBeNull();
    expect(screen.getByLabelText(t.timeField)).toHaveFocus();
  });

  it('"Giữ" keeps the wake time as it is', async () => {
    setup('e1');
    const time = screen.getByLabelText(t.timeField);
    await userEvent.clear(time);
    await userEvent.type(time, '05:45');
    await userEvent.tab();
    await userEvent.click(screen.getByRole('button', { name: t.outOfOrderKeep }));
    expect(store().entries.wake?.timeMin).toBe(390);
    expect(screen.getByLabelText(t.timeField)).toHaveFocus();
  });

  it('after "Chuyển" places an entry right after waking up, asks about the wake time next', async () => {
    setup('e2');
    const time = screen.getByLabelText(t.timeField);
    await userEvent.clear(time);
    await userEvent.type(time, '06:00');
    await userEvent.tab();
    expect(screen.getByText(t.outOfOrder('06:00', '07:00'))).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: t.outOfOrderMove }));
    expect(screen.getByText(t.beforeWake('06:00', 'Thức dậy', '06:30'))).toBeInTheDocument();
  });

  it('"Chọn việc khác" hands focus to the selected row of the full list', async () => {
    setup('e1');
    await userEvent.click(screen.getByRole('button', { name: t.remove }));
    const dialog = screen.getByRole('dialog', { name: 'Có 1 thói quen đang gắn sau “Pha cà phê”. Chuyển sang gắn sau việc nào?' });
    await userEvent.click(within(dialog).getByRole('button', { name: copy.today.reanchor.other }));
    expect(within(dialog).getByRole('radio', { name: /Thức dậy/ })).toHaveFocus();
  });
});

// ---------------------------------------------------------------------------------------------
// v1.1: the break-plan block at the top of the sheet (SPEC §13.4 T1a)

const b = copy.breakPlan;
const LABEL = 'Lướt điện thoại trên giường';

/** day() plus a '−' entry e3 between Ăn sáng and Đi ngủ, and the given plans. */
function minusDay(plans: ReturnType<typeof plan>[] = [], over: Partial<AppData> = {}): AppData {
  const data = day(over);
  return {
    ...data,
    entries: { ...data.entries, e3: entry('e3', { label: LABEL, timeMin: 450, order: 4000, rating: '-' }) },
    breakPlans: Object.fromEntries(plans.map((p) => [p.id, p])),
  };
}
const live = (over: Parameters<typeof plan>[1] = {}) =>
  plan('p1', { entryId: 'e3', startDate: '2026-10-19', events: [avoided('2026-10-20'), avoided('2026-10-21')], ...over });
const ended = (over: Parameters<typeof plan>[1] = {}) =>
  plan('p0', {
    entryId: 'e3',
    status: 'ended',
    startDate: '2026-09-01',
    endedAt: '2026-09-30T08:00:00.000Z',
    events: [avoided('2026-09-02', 0), avoided('2026-09-03', 1), avoided('2026-09-03', 2)],
    createdAt: '2026-09-01T07:00:00.000Z',
    ...over,
  });

describe('T1a break-plan block', () => {
  it('a fresh "−" entry offers "Bớt việc này" as a secondary button with its helper, and no add button', async () => {
    setup('e3', minusDay());
    const start = screen.getByRole('button', { name: b.start });
    expect(start).toHaveAccessibleDescription(b.startHint);
    expect(start.className).toMatch(/secondary/);
    expect(screen.queryByRole('button', { name: t.addHabit })).not.toBeInTheDocument();
    expect(screen.queryByRole('button', { name: /Kế hoạch trước/ })).not.toBeInTheDocument();
    await userEvent.click(start);
    expect(startBreak).toHaveBeenCalledWith('e3');
  });

  it('offers the start even while ratings are neither finished nor deferred', () => {
    const data = minusDay();
    setup('e3', { ...data, progress: { ...data.progress, ratedAt: undefined } });
    expect(screen.getByRole('button', { name: b.start })).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: t.rateFirst })).not.toBeInTheDocument();
  });

  it('a "+" or "=" entry has no start and keeps v1', () => {
    for (const id of ['e1', 'e2']) {
      setup(id, minusDay());
      expect(screen.queryByRole('button', { name: b.start })).not.toBeInTheDocument();
      expect(screen.getByRole('button', { name: t.addHabit })).toBeInTheDocument();
      cleanup();
    }
  });

  it('the "−" sleep bookend keeps v1: no start and no add button', () => {
    const data = minusDay();
    const sleep = data.entries.sleep;
    if (sleep) data.entries.sleep = { ...sleep, rating: '-' };
    setup('sleep', data);
    expect(screen.queryByRole('button', { name: b.start })).not.toBeInTheDocument();
    expect(screen.queryByRole('button', { name: t.addHabit })).not.toBeInTheDocument();
  });

  it('with a live plan, the top block counts the avoidances and opens the plan, and the entry is no anchor', async () => {
    const { location } = setup('e3', minusDay([live()]));
    expect(screen.getByText('Đang bớt việc này. Đã tránh 2 lần.')).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: b.start })).not.toBeInTheDocument();
    expect(screen.queryByRole('button', { name: t.addHabit })).not.toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: b.open }));
    expect(location.history?.at(-1)).toBe('/break/p1');
  });

  it('a live plan shows the same block whatever the entry is rated now', () => {
    const data = minusDay([live()]);
    const e3 = data.entries.e3;
    if (e3) data.entries.e3 = { ...e3, rating: '=' };
    setup('e3', data);
    expect(screen.getByRole('button', { name: b.open })).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: t.addHabit })).not.toBeInTheDocument();
  });

  it('after a plan ended, a "−" entry offers a new start and links the previous plan', async () => {
    const { location } = setup('e3', minusDay([ended()]));
    expect(screen.getByRole('button', { name: b.start })).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: 'Kế hoạch trước: đã tránh 3 lần' }));
    expect(location.history?.at(-1)).toBe('/break/p0');
  });

  it('a re-rated entry whose plan ended keeps v1 at the top and links the previous plan', () => {
    const data = minusDay([ended()]);
    const e3 = data.entries.e3;
    if (e3) data.entries.e3 = { ...e3, rating: '+' };
    setup('e3', data);
    expect(screen.getByRole('button', { name: t.addHabit })).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: b.start })).not.toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Kế hoạch trước: đã tránh 3 lần' })).toBeInTheDocument();
  });

  it('with a live plan and an older ended one, only the live block shows', () => {
    setup('e3', minusDay([ended(), live({ createdAt: '2026-10-19T07:00:00.000Z' })]));
    expect(screen.getByRole('button', { name: b.open })).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: /Kế hoạch trước/ })).not.toBeInTheDocument();
  });

  it('deleting an entry with a live plan ends it in the same step, says so, and "Hoàn tác" restores both', async () => {
    const { onClose } = setup('e3', minusDay([live()]));
    await userEvent.click(screen.getByRole('button', { name: t.remove }));
    expect(screen.queryByRole('dialog', { name: /Chuyển sang gắn sau/ })).not.toBeInTheDocument();
    expect(onClose).toHaveBeenCalled();
    expect(store().entries.e3?.archivedAt).toBeDefined();
    expect(store().breakPlans.p1?.status).toBe('ended');
    const toast = useUIStore.getState().toast;
    expect(toast?.text).toBe(`Đã xóa “${LABEL}”. Kế hoạch bớt việc này cũng đã kết thúc.`);
    expect(toast?.actions).toEqual([expect.objectContaining({ label: copy.common.undo, undo: true })]);
    act(() => toast?.actions?.[0]?.onClick());
    expect(store().entries.e3?.archivedAt).toBeUndefined();
    expect(store().breakPlans.p1?.status).toBe('active');
  });

  it('deleting an entry whose plan already ended keeps the v1 toast', async () => {
    setup('e3', minusDay([ended()]));
    await userEvent.click(screen.getByRole('button', { name: t.remove }));
    expect(useUIStore.getState().toast?.text).toBe(`Đã xóa “${LABEL}”`);
  });

  it('the re-anchor list leaves out entries with a live plan', async () => {
    // e3 (with the plan) comes right before e2, so it would be the default target without the plan.
    const data = minusDay([live()]);
    data.habits = { h1: habit('h1', { anchor: { type: 'entry', id: 'e2' }, startDate: '2026-10-22' }) };
    const e3 = data.entries.e3;
    if (e3) data.entries.e3 = { ...e3, order: 2500, timeMin: 425 };
    setup('e2', data);
    await userEvent.click(screen.getByRole('button', { name: t.remove }));
    const dialog = screen.getByRole('dialog', { name: 'Có 1 thói quen đang gắn sau “Ăn sáng”. Chuyển sang gắn sau việc nào?' });
    expect(within(dialog).getByRole('radio', { name: /Pha cà phê/ })).toBeChecked();
    await userEvent.click(within(dialog).getByRole('button', { name: copy.today.reanchor.other }));
    expect(within(dialog).queryByRole('radio', { name: new RegExp(LABEL) })).not.toBeInTheDocument();
    expect(within(dialog).getByRole('radio', { name: /Thức dậy/ })).toBeInTheDocument();
  });
});
