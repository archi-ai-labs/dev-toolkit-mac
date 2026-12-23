import { act, fireEvent, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import type { ReactNode } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { vi as copy } from '../../copy/vi';
import {
  addEntry,
  createBookends,
  createHabitFromDraft,
  finishRating,
  rateEntry,
  setOnboardingStep,
  updateEntry,
  upsertIdentity,
} from '../../domain/commands';
import { emptyData } from '../../domain/empty';
import { sortedEntries } from '../../domain/scorecard';
import type { OnboardingStep } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { apply, useAppStore } from '../../store/appStore';
import { useBreakDraftStore } from '../../store/breakDraftStore';
import { useUIStore } from '../../store/uiStore';
import { EntryEditor } from './EntryEditor';
import { IdentityStep } from './IdentityStep';
import { ListPass } from './ListPass';
import { RatePass } from './RatePass';
import { Summary } from './Summary';
import { Welcome } from './Welcome';

const startHabit = vi.fn();
vi.mock('../wizard/start', () => ({ useStartHabit: () => startHabit, useStartReanchor: () => vi.fn() }));

const t = copy.onboarding;
const NOW = new Date('2026-10-22T07:30:00+07:00');
const realMatchMedia = window.matchMedia;

function resetStore(step: OnboardingStep) {
  const data = emptyData(NOW.toISOString());
  useAppStore.setState({
    status: 'ready',
    profile: 'real',
    data: { ...data, progress: { ...data.progress, onboardingStep: step } },
    undo: null,
    saveState: 'idle',
  });
}

function renderAt(path: string, ui: ReactNode) {
  const location = memoryLocation({ path, record: true });
  const view = render(<Router hook={location.hook}>{ui}</Router>);
  return { ...view, location };
}

/** Bookends at 06:30 and 23:00 (as if O2's two questions were answered), plus the given labels, in order. */
function seedDay(labels: string[]) {
  apply(createBookends, { wakeMin: 390, sleepMin: 1380 });
  for (const label of labels) apply(addEntry, { label });
}

const data = () => useAppStore.getState().data;
const labels = () => sortedEntries(data().entries).map((e) => e.label);
const input = () => screen.getByRole('textbox', { name: t.list.inputLabel });
const samplesTitle = () => screen.getByRole('heading', { name: copy.onboarding.samples.title });
/** The first run's count under its deck of cards: "2/4". */
const deckCount = (i: number, n: number) => `${i}/${n}`;

function reducedMotion(on: boolean) {
  window.matchMedia = (query: string) =>
    ({
      matches: on && query.includes('reduce'),
      media: query,
      onchange: null,
      addListener: () => {},
      removeListener: () => {},
      addEventListener: () => {},
      removeEventListener: () => {},
      dispatchEvent: () => false,
    }) as MediaQueryList;
}

beforeEach(() => {
  setFixedNow(NOW);
  startHabit.mockReset();
  reducedMotion(false);
  useUIStore.setState({ toast: null });
});

afterEach(() => {
  setFixedNow(null);
  window.matchMedia = realMatchMedia;
});

describe('O2 opening questions', () => {
  beforeEach(() => resetStore('list'));

  const group = (name: string) => screen.getByRole('group', { name });
  const bookends = () => sortedEntries(data().entries).filter((e) => e.role);
  const timed = () => sortedEntries(data().entries).map((e) => [e.label, e.timeMin]);
  /** Waits out the moment in which a second time chip counts as the end of a double tap (400 ms). */
  const pastDoubleTap = () => act(() => new Promise((r) => setTimeout(r, 450)));

  it('creates the bookends on entering and asks for their times first, one tap each', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    expect(bookends().map((e) => [e.role, e.timeMin])).toEqual([
      ['wake', undefined],
      ['sleep', undefined],
    ]);
    expect(screen.getByRole('button', { name: `Thức dậy, ${t.list.noTime}` })).toBeInTheDocument();
    expect(within(group(t.list.askWake)).getAllByRole('button').map((b) => b.textContent)).toEqual([
      '05:30',
      '06:00',
      '06:30',
      '07:00',
      '07:30',
      '08:00',
    ]);
    // Nothing to count or finish yet, and the keyboard stays closed.
    expect(screen.queryByRole('button', { name: t.list.finish })).toBeNull();
    expect(screen.queryByText(t.list.count(0))).toBeNull();
    expect(screen.queryByText(t.list.caret('Thức dậy'))).toBeNull();
    const field = screen.getByRole('textbox', { name: t.list.askWakeInput });
    expect(field).not.toHaveFocus();
    expect(field).toHaveAttribute('placeholder', t.list.askOther(t.list.clockExample.wake));

    await user.click(within(group(t.list.askWake)).getByRole('button', { name: '06:30' }));
    expect(bookends()[0]?.timeMin).toBe(390);
    expect(screen.getByRole('button', { name: '06:30, Thức dậy' })).toBeInTheDocument();
    expect(document.querySelector('[aria-live]')).toHaveTextContent(t.list.askSleep);

    await pastDoubleTap();
    await user.click(within(group(t.list.askSleep)).getByRole('button', { name: '23:00' }));
    expect(bookends()[1]?.timeMin).toBe(1380);
    // The sample days are on offer: their title takes focus, so no keyboard covers them.
    expect(samplesTitle()).toHaveFocus();
    expect(screen.getByText(t.list.caret('Thức dậy'))).toBeInTheDocument();
    expect(group(t.list.chipsLabel)).toBeInTheDocument();
    // Nothing told yet: the sample days stand where "0 việc" and Xong would.
    expect(screen.queryByText(t.list.count(0))).toBeNull();
  });

  it('takes a typed time, keeps a line typed after it, and says when it cannot read one', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    const field = () => screen.getByRole('textbox', { name: t.list.askWakeInput });
    await user.type(field(), 'sớm{Enter}');
    expect(field()).toHaveValue('sớm');
    expect(field()).toHaveAccessibleDescription(t.list.timeUnread(t.list.clockExample.wake));
    // A focused field's description is not read out again: the live region says it.
    expect(document.querySelector('[aria-live]')).toHaveTextContent(t.list.timeUnread(t.list.clockExample.wake));
    await user.clear(field());
    await user.type(field(), '6h35 tắt báo thức{Enter}');
    expect(sortedEntries(data().entries).map((e) => [e.label, e.timeMin])).toEqual([
      ['Thức dậy', 395],
      ['Tắt báo thức', 395],
      ['Đi ngủ', undefined],
    ]);
    // "11" for bed time is 23:00, and the day is told next.
    await user.type(screen.getByRole('textbox', { name: t.list.askSleepInput }), '11{Enter}');
    expect(bookends()[1]?.timeMin).toBe(1380);
    expect(samplesTitle()).toHaveFocus();
    expect(screen.getByText(t.list.caret('Tắt báo thức'))).toBeInTheDocument();
  });

  it('takes only the time from "6h20 thức dậy"', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    await user.type(screen.getByRole('textbox', { name: t.list.askWakeInput }), '6h20 thức dậy{Enter}');
    expect(labels()).toEqual(['Thức dậy', 'Đi ngủ']);
    expect(bookends()[0]?.timeMin).toBe(380);
  });

  it('puts words typed after the bed time last before Đi ngủ, and keeps the caret in the morning', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    await user.type(screen.getByRole('textbox', { name: t.list.askWakeInput }), '6h35 tắt báo thức{Enter}');
    await user.type(screen.getByRole('textbox', { name: t.list.askSleepInput }), '23h đọc sách{Enter}');
    expect(timed()).toEqual([
      ['Thức dậy', 395],
      ['Tắt báo thức', 395],
      ['Đọc sách', 1380],
      ['Đi ngủ', 1380],
    ]);
    expect(screen.getByText(t.list.caret('Tắt báo thức'))).toBeInTheDocument();
    await user.type(input(), 'Đánh răng{Enter}');
    expect(labels()).toEqual(['Thức dậy', 'Tắt báo thức', 'Đánh răng', 'Đọc sách', 'Đi ngủ']);
  });

  it('takes only the time from "23h đi ngủ" at the bed time question', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    await user.click(within(group(t.list.askWake)).getByRole('button', { name: '06:30' }));
    await user.type(screen.getByRole('textbox', { name: t.list.askSleepInput }), '23h đi ngủ{Enter}');
    expect(timed()).toEqual([
      ['Thức dậy', 390],
      ['Đi ngủ', 1380],
    ]);
  });

  it('sets the bookend the words name, read as its own time, and asks the open question again', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    await user.type(screen.getByRole('textbox', { name: t.list.askWakeInput }), '11h đi ngủ{Enter}');
    expect(timed()).toEqual([
      ['Thức dậy', undefined],
      ['Đi ngủ', 1380],
    ]);
    expect(group(t.list.askWake)).toBeInTheDocument();
    await user.click(within(group(t.list.askWake)).getByRole('button', { name: '06:30' }));
    expect(bookends()[0]?.timeMin).toBe(390);
    expect(samplesTitle()).toHaveFocus();
  });

  it('lets a double tap on a time chip answer only the wake question', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    await user.dblClick(within(group(t.list.askWake)).getByRole('button', { name: '06:30' }));
    expect(timed()).toEqual([
      ['Thức dậy', 390],
      ['Đi ngủ', undefined],
    ]);
    expect(group(t.list.askSleep)).toBeInTheDocument();
  });

  it('starts the day on the hour of a wake time earlier than the day start', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    expect(data().settings.dayStartMin).toBe(240);
    await user.type(screen.getByRole('textbox', { name: t.list.askWakeInput }), '3h30{Enter}');
    expect(data().settings.dayStartMin).toBe(180);
    await user.type(screen.getByRole('textbox', { name: t.list.askSleepInput }), '21h{Enter}');
    // A line after waking up is not "earlier than waking up".
    await user.type(input(), '4h15 tập thể dục{Enter}');
    expect(screen.queryByText(t.list.beforeWake('03:30'))).toBeNull();
  });

  it('asks the next question after a reload half-way', () => {
    act(() => void apply(createBookends, { wakeMin: 390 }));
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    expect(group(t.list.askSleep)).toBeInTheDocument();
    expect(screen.getByRole('textbox', { name: t.list.askSleepInput })).toBeInTheDocument();
  });
});

describe('O2 list pass', () => {
  beforeEach(() => {
    resetStore('list');
    act(() => seedDay([]));
  });

  it('adds a timed line on Enter, clears the field and keeps focus', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    await user.click(input());
    await user.type(input(), '6h45 đánh răng{Enter}');
    expect(screen.getByRole('button', { name: '06:45, Đánh răng' })).toBeInTheDocument();
    expect(input()).toHaveValue('');
    expect(input()).toHaveFocus();
    // The caret moved to the new row.
    expect(screen.getByText(t.list.caret('Đánh răng'))).toBeInTheDocument();
  });

  it('keeps a duration in the label instead of reading it as a time', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    await user.type(input(), 'đọc sách 20 phút{Enter}');
    const added = sortedEntries(data().entries).find((e) => !e.role);
    expect(added?.label).toBe('Đọc sách 20 phút');
    expect(added?.timeMin).toBeUndefined();
  });

  it('ignores Enter on an empty field', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    await user.type(input(), '   {Enter}');
    expect(labels()).toHaveLength(2);
  });

  it('offers to split a compound line', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    await user.type(input(), 'dậy và tắm{Enter}');
    expect(screen.getByText(t.list.compound('Dậy', 'tắm'))).toBeInTheDocument();
    await user.click(screen.getByRole('button', { name: t.list.split }));
    expect(labels().slice(1, 3)).toEqual(['Dậy', 'Tắm']);
    expect(screen.queryByText(t.list.compound('Dậy', 'tắm'))).not.toBeInTheDocument();
  });

  it('offers to move an entry that comes before a later time above it', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    await user.type(input(), '8h15 họp{Enter}');
    await user.type(input(), '7h30 ăn sáng{Enter}');
    const list = screen.getByRole('list', { name: t.list.listLabel });
    expect(within(list).getByText(t.list.outOfOrder('08:15'))).toBeInTheDocument();
    await user.click(screen.getByRole('button', { name: t.list.move }));
    expect(labels().slice(1, 3)).toEqual(['Ăn sáng', 'Họp']);
    // The caret stays where the day was being told, and a toast says where the line went.
    expect(screen.getByText(t.list.caret('Họp'))).toBeInTheDocument();
    expect(useUIStore.getState().toast?.text).toBe(t.list.moved('Ăn sáng', 'Thức dậy'));
  });

  it('keeps the row being told where it was on screen when the line moves up', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    await user.type(input(), '8h15 họp{Enter}');
    await user.type(input(), '7h30 ăn sáng{Enter}');
    // jsdom lays nothing out: each row sits 50px below the one before it, under a stand-in page scroll.
    const page = { scrollTop: 0 };
    Object.defineProperty(document, 'scrollingElement', { configurable: true, get: () => page });
    const rect = vi.spyOn(Element.prototype, 'getBoundingClientRect').mockImplementation(function (this: Element) {
      const rows = [...(this.parentElement?.children ?? [])];
      return { top: rows.indexOf(this) * 50 - page.scrollTop } as DOMRect;
    });
    try {
      await user.click(screen.getByRole('button', { name: t.list.move }));
      // "Họp" goes one row down as "Ăn sáng" moves above it; the page follows, so "Họp" stays put.
      expect(page.scrollTop).toBe(50);
    } finally {
      rect.mockRestore();
      Reflect.deleteProperty(document, 'scrollingElement');
    }
  });

  it('adds a chip after the caret with its defaults and hides it', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    const chip = copy.onboarding.chips.makeCoffee;
    const chipRow = () => screen.getByRole('group', { name: t.list.chipsLabel });
    await user.click(within(chipRow()).getByRole('button', { name: chip.label }));
    const added = sortedEntries(data().entries)[1];
    expect(added).toMatchObject({ label: chip.label, location: chip.location, schedule: { kind: 'daily' } });
    expect(within(chipRow()).queryByRole('button', { name: chip.label })).not.toBeInTheDocument();
  });

  it('asks for 3 entries before finishing, then moves on to the identity step', async () => {
    const user = userEvent.setup();
    const { location } = renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    // With nothing told, the sample days take the end row's place.
    expect(screen.queryByRole('button', { name: t.list.finish })).toBeNull();
    await user.type(input(), 'đánh răng{Enter}');
    await user.click(screen.getByRole('button', { name: t.list.finish }));
    expect(screen.getByRole('alert')).toHaveTextContent(t.list.finishMissing(2));
    expect(data().progress.onboardingStep).toBe('list');

    for (const line of ['pha cà phê', 'ăn sáng']) await user.type(input(), `${line}{Enter}`);
    expect(screen.getByText(t.list.count(3))).toBeInTheDocument();
    await user.click(screen.getByRole('button', { name: t.list.finish }));
    expect(data().progress.onboardingStep).toBe('identity');
    expect(data().progress.listedAt).toBeDefined();
    expect(location.history.at(-1)).toBe('/onboarding/identity');
  });

  it('fills the day from a sample day under one Hoàn tác, and hides the samples once the day is told', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    const samples = () => screen.queryByRole('region', { name: copy.onboarding.samples.title });
    const office = copy.onboarding.samples.days.office;
    await user.click(within(samples()!).getByRole('button', { name: new RegExp(office) }));

    const added = labels().length - 2;
    expect(added).toBeGreaterThanOrEqual(14);
    expect(labels()).toContain(copy.onboarding.chips.lunch.label);
    expect(labels().at(-1)).toBe('Đi ngủ');
    expect(samples()).toBeNull();
    const toast = useUIStore.getState().toast;
    expect(toast?.text).toBe(copy.onboarding.samples.added(added, office));

    act(() => toast?.actions?.[0]?.onClick());
    expect(labels()).toEqual(['Thức dậy', 'Đi ngủ']);
    expect(samples()).not.toBeNull();
  });

  it('moves an entry down with Xuống and never past the sleep bookend', async () => {
    const user = userEvent.setup();
    act(() => seedDay(['A', 'B']));
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    await user.click(screen.getByRole('button', { name: 'A' }));
    await user.click(screen.getByRole('button', { name: copy.common.down }));
    expect(labels().slice(1, 3)).toEqual(['B', 'A']);
    // A is now right above the sleep bookend: Xuống stays in its place in the bar, unavailable.
    const down = screen.getByRole('button', { name: copy.common.down });
    expect(down).toHaveAttribute('aria-disabled', 'true');
    expect(down).toHaveFocus();
    await user.click(down);
    expect(labels().slice(1, 3)).toEqual(['B', 'A']);
  });

  it('opens a row with a bar of five, and lights its mark on the day strip with its time and name', async () => {
    const user = userEvent.setup();
    act(() => seedDay(['A', 'B']));
    const { container } = renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    const label = () => container.querySelector('[class*="stripLabel"]');
    expect(label()).toBeNull();
    await user.click(screen.getByRole('button', { name: 'A' }));
    const bar = screen.getByRole('group', { name: 'A' });
    expect(within(bar).getAllByRole('button').map((b) => b.getAttribute('aria-label') ?? b.textContent)).toEqual([
      copy.common.edit,
      copy.common.up,
      copy.common.down,
      t.list.addAfter,
      copy.common.remove,
    ]);
    // A comes right after Thức dậy: it cannot go up.
    expect(within(bar).getByRole('button', { name: copy.common.up })).toHaveAttribute('aria-disabled', 'true');
    expect(label()).toHaveTextContent(/^A$/);

    // A tap near the end of the strip opens what is drawn there: Đi ngủ's moon.
    const strip = container.querySelector('[class*="stripPick"]');
    if (!(strip instanceof HTMLElement)) throw new Error('no strip');
    strip.getBoundingClientRect = () => ({ left: 0, top: 0, width: 300, height: 40, right: 300, bottom: 40, x: 0, y: 0, toJSON: () => ({}) });
    fireEvent.click(strip, { clientX: 290 });
    expect(screen.getByRole('button', { name: '23:00, Đi ngủ' })).toHaveAttribute('aria-expanded', 'true');
    expect(label()).toHaveTextContent('23:00 Đi ngủ');
  });
});

describe('T4 edit day', () => {
  it('shows the counts summary and links to the rating pass', async () => {
    resetStore('done');
    const user = userEvent.setup();
    act(() => seedDay(['A', 'B', 'C']));
    const [, a] = sortedEntries(data().entries);
    if (a) act(() => void apply(rateEntry, { id: a.id, rating: '+' }));
    const { location } = renderAt('/edit-day', <ListPass mode="editDay" />);
    expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent(t.editDay.title);
    expect(screen.getByText(t.counts(1, 0, 0, 4))).toBeInTheDocument();
    await user.click(screen.getByRole('button', { name: t.editDay.rerate }));
    expect(location.history.at(-1)).toBe('/edit-day/rate');
  });

  it('points out times that are out of order', () => {
    resetStore('done');
    act(() => {
      apply(createBookends, {});
      apply(addEntry, { label: 'A', timeMin: 9 * 60 });
      apply(addEntry, { label: 'B', timeMin: 8 * 60 });
    });
    renderAt('/edit-day', <ListPass mode="editDay" />);
    expect(screen.getByText(t.editDay.inversions(1))).toBeInTheDocument();
    expect(screen.getByRole('button', { name: `08:00, B, ${t.editDay.inversionMark}` })).toBeInTheDocument();
    // Bookends without a time (an old backup) show the blank mark; only onboarding asks for the time.
    expect(screen.getByRole('button', { name: `Thức dậy, ${t.list.noTime}` })).toHaveTextContent(t.list.noTimeMark);
    expect(screen.queryByRole('group', { name: t.list.askWake })).toBeNull();
    expect(screen.getByRole('textbox', { name: t.list.inputLabel })).toBeInTheDocument();
  });

  it('asks where the habits go before deleting the entry they hang off', async () => {
    resetStore('done');
    const user = userEvent.setup();
    act(() => seedDay(['A', 'B']));
    const [, a, b] = sortedEntries(data().entries);
    if (!a || !b) throw new Error('seed');
    act(() => {
      apply(finishRating, {});
      apply(createHabitFromDraft, {
        id: 'h1',
        draft: {
          mode: 'create',
          anchor: { type: 'entry', id: b.id },
          identity: { statement: 'x' },
          behavior: 'y',
          twoMinute: 'z',
          location: 'w',
          schedule: { kind: 'daily' },
          laws: {},
          dismissed: [],
          startedAt: NOW.toISOString(),
        },
      });
    });
    renderAt('/edit-day', <ListPass mode="editDay" />);
    await user.click(screen.getByRole('button', { name: 'B' }));
    await user.click(screen.getByRole('button', { name: copy.common.remove }));
    const dialog = screen.getByRole('dialog', { name: copy.today.reanchor.title(1, 'B') });
    // The suggested target is the previous entry, preselected.
    expect(within(dialog).getByRole('radio', { name: /A/ })).toBeChecked();
    await user.click(within(dialog).getByRole('button', { name: copy.today.reanchor.confirm }));
    expect(data().entries[b.id]?.archivedAt).toBeDefined();
    expect(data().habits.h1?.anchor).toEqual({ type: 'entry', id: a.id });
    expect(useUIStore.getState().toast?.text).toBe(t.list.deleted('B'));
  });
});

describe('O3 identity step', () => {
  beforeEach(() => {
    resetStore('identity');
    act(() => seedDay(['A', 'B', 'C']));
  });

  it('explains what is missing when the statement is empty', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/identity', <IdentityStep />);
    await user.click(screen.getByRole('button', { name: copy.common.next }));
    expect(screen.getByRole('alert')).toHaveTextContent(t.identity.missing);
    expect(data().progress.onboardingStep).toBe('identity');
  });

  it('fills the field from a chip and saves the identity on Tiếp', async () => {
    const user = userEvent.setup();
    const { location } = renderAt('/onboarding/identity', <IdentityStep />);
    const chip = t.identity.chips[0];
    await user.click(screen.getByRole('button', { name: chip }));
    expect(screen.getByRole('textbox', { name: t.identity.statementLabel(1) })).toHaveValue(chip);
    await user.click(screen.getByRole('button', { name: copy.common.next }));
    expect(Object.values(data().identities).map((i) => i.statement)).toEqual([chip]);
    expect(data().progress.onboardingStep).toBe('rate');
    expect(location.history.at(-1)).toBe('/onboarding/rate');
  });

  it('turns each chip into a statement of its own, drops it on a second tap, and stops at three', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/identity', <IdentityStep />);
    const [a, b, c, d] = t.identity.chips;
    const chip = (label: string | undefined) => screen.getByRole('button', { name: label });
    const values = () => screen.getAllByRole('textbox').map((el) => (el as HTMLInputElement).value);

    await user.click(chip(a));
    await user.click(chip(b));
    expect(values()).toEqual([a, b]);
    expect(chip(a)).toHaveAttribute('aria-pressed', 'true');

    await user.click(chip(a));
    expect(values()).toEqual([b]);
    expect(chip(a)).toHaveAttribute('aria-pressed', 'false');

    await user.click(chip(a));
    await user.click(chip(c));
    expect(values()).toEqual([b, a, c]);
    await user.click(chip(d));
    expect(screen.getByText(t.identity.full)).toBeInTheDocument();
    expect(values()).toEqual([b, a, c]);

    await user.click(screen.getByRole('button', { name: copy.common.next }));
    expect(Object.values(data().identities).map((i) => i.statement)).toEqual([b, a, c]);
  });

  it('lights the chip a typed statement matches, and archives a saved one a chip takes away', async () => {
    act(() => {
      apply(upsertIdentity, { statement: 'đọc sách' });
      apply(upsertIdentity, { statement: 'giữ sức khỏe' });
    });
    const user = userEvent.setup();
    renderAt('/onboarding/identity', <IdentityStep />);
    const typed = screen.getAllByRole('textbox')[1] as HTMLInputElement;
    await user.clear(typed);
    await user.type(typed, 'Ngu du giac');
    expect(screen.getByRole('button', { name: t.identity.chips[2] })).toHaveAttribute('aria-pressed', 'true');

    await user.click(screen.getByRole('button', { name: t.identity.chips[0] }));
    await user.click(screen.getByRole('button', { name: copy.common.next }));
    const live = Object.values(data().identities).filter((i) => !i.archivedAt);
    expect(live.map((i) => i.statement)).toEqual(['Ngu du giac']);
  });

  it('warns once about an outcome, then keeps it when asked', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/identity', <IdentityStep />);
    await user.type(screen.getByRole('textbox', { name: t.identity.statementLabel(1) }), 'giảm 5 kg');
    await user.click(screen.getByRole('button', { name: copy.common.next }));
    expect(screen.getByText(t.identity.outcomeWarning)).toBeInTheDocument();
    expect(data().progress.onboardingStep).toBe('identity');
    await user.click(screen.getByRole('button', { name: t.identity.keepStatement }));
    await user.click(screen.getByRole('button', { name: copy.common.next }));
    expect(data().progress.onboardingStep).toBe('rate');
  });

  it('skips with Để sau', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/identity', <IdentityStep />);
    await user.click(screen.getByRole('button', { name: copy.common.later }));
    expect(Object.keys(data().identities)).toHaveLength(0);
    expect(data().progress.onboardingStep).toBe('rate');
  });
});

describe('O4 rate pass', () => {
  beforeEach(() => {
    resetStore('rate');
    act(() => seedDay(['A', 'B']));
  });

  const ratingGroup = () => screen.getByRole('radiogroup', { name: t.rate.questionNoIdentity });

  it('uses the fallback question without an identity and rates with auto-advance', async () => {
    reducedMotion(true);
    const user = userEvent.setup();
    renderAt('/onboarding/rate', <RatePass mode="onboarding" />);
    expect(screen.getByText(t.rate.firstNote)).toBeInTheDocument();
    expect(screen.getByText(deckCount(1, 4))).toBeInTheDocument();
    const plus = within(ratingGroup()).getByRole('radio', { name: copy.common.ratingLabel['+'] });
    expect(plus).toHaveAccessibleDescription(t.rate.jarCount(0));
    await user.click(plus);
    expect(sortedEntries(data().entries)[0]?.rating).toBe('+');
    expect(screen.getByText(deckCount(2, 4))).toBeInTheDocument();
    // Each jar says how many entries went into it.
    expect(within(ratingGroup()).getByRole('radio', { name: copy.common.ratingLabel['+'] })).toHaveAccessibleDescription(
      t.rate.jarCount(1),
    );
    expect(screen.queryByText(t.rate.firstNote)).not.toBeInTheDocument();

    // The header's "‹ Quay lại" leaves the step; the one under the answers goes to the previous entry.
    const previousEntry = screen.getAllByRole('button', { name: copy.common.back }).at(-1);
    if (!previousEntry) throw new Error('no Quay lại');
    await user.click(previousEntry);
    expect(screen.getByText(deckCount(1, 4))).toBeInTheDocument();
    expect(within(ratingGroup()).getByRole('radio', { name: copy.common.ratingLabel['+'] })).toBeChecked();
  });

  it('shows the choice for a moment before advancing when motion is allowed', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/rate', <RatePass mode="onboarding" />);
    const neutral = within(ratingGroup()).getByRole('radio', { name: copy.common.ratingLabel['='] });
    await user.click(neutral);
    expect(neutral).toBeChecked();
    expect(screen.getByText(deckCount(1, 4))).toBeInTheDocument();
    expect(await screen.findByText(deckCount(2, 4))).toBeInTheDocument();
    expect(neutral).not.toBeChecked();
  });

  it('rates by dragging the card into a jar, and lets a card dropped elsewhere go back', () => {
    reducedMotion(true);
    renderAt('/onboarding/rate', <RatePass mode="onboarding" />);
    const jars = within(ratingGroup()).getAllByRole('radio');
    jars.forEach((jar, i) => {
      jar.getBoundingClientRect = () => ({ left: 100 * i, right: 100 * i + 90, top: 600, bottom: 720, width: 90, height: 120, x: 100 * i, y: 600, toJSON: () => ({}) });
    });
    const card = screen.getByText('Thức dậy').parentElement;
    if (!card) throw new Error('no card');
    const at = (clientX: number, clientY: number) => ({ clientX, clientY, pointerId: 1, isPrimary: true, button: 0 });

    // Dropped short of the jars: nothing is rated.
    fireEvent.pointerDown(card, at(150, 200));
    fireEvent.pointerMove(card, at(150, 400));
    fireEvent.pointerUp(card, at(150, 400));
    expect(sortedEntries(data().entries)[0]?.rating).toBeNull();

    // Over Bình thường, its jar lights up; let go, the entry goes into it.
    fireEvent.pointerDown(card, at(150, 200));
    fireEvent.pointerMove(card, at(145, 650));
    expect(jars[1]?.className).toMatch(/hot/);
    fireEvent.pointerUp(card, at(145, 650));
    expect(sortedEntries(data().entries)[0]?.rating).toBe('=');
    expect(screen.getByText(deckCount(2, 4))).toBeInTheDocument();
  });

  it('asks about the identity when there is one', () => {
    act(() => void apply(upsertIdentity, { statement: 'đọc sách' }));
    renderAt('/onboarding/rate', <RatePass mode="onboarding" />);
    expect(screen.getByRole('radiogroup', { name: t.rate.question('người đọc sách') })).toBeInTheDocument();
  });

  it('finishes with Xem tổng kết after the last entry', async () => {
    reducedMotion(true);
    const user = userEvent.setup();
    const { location } = renderAt('/onboarding/rate', <RatePass mode="onboarding" />);
    for (let i = 0; i < 4; i++) {
      await user.click(within(ratingGroup()).getByRole('radio', { name: copy.common.ratingLabel['-'] }));
    }
    expect(screen.queryByRole('radiogroup')).not.toBeInTheDocument();
    const finish = screen.getByRole('button', { name: t.rate.finish });
    expect(finish).toHaveFocus();
    await user.click(finish);
    expect(data().progress.ratedAt).toBeDefined();
    expect(data().progress.onboardingStep).toBe('summary');
    expect(location.history.at(-1)).toBe('/onboarding/summary');
  });

  it('defers with Để sau, leaving the rest unrated', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/rate', <RatePass mode="onboarding" />);
    await user.click(screen.getByRole('button', { name: copy.common.later }));
    expect(data().progress.ratedAt).toBeDefined();
    expect(data().progress.onboardingStep).toBe('summary');
    expect(sortedEntries(data().entries).every((e) => e.rating === null)).toBe(true);
  });

  it('changes the schedule of the focused entry inline', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/rate', <RatePass mode="onboarding" />);
    await user.click(screen.getByRole('button', { name: t.rate.notEveryDay }));
    await user.click(screen.getByRole('radio', { name: copy.common.schedule.weekdays }));
    expect(sortedEntries(data().entries)[0]?.schedule).toEqual({ kind: 'weekdays' });
  });

  it('starts edit-day re-rating at the first unrated entry', () => {
    const [first] = sortedEntries(data().entries);
    if (first) act(() => void apply(rateEntry, { id: first.id, rating: '+' }));
    act(() => void apply(setOnboardingStep, { step: 'done' }));
    renderAt('/edit-day/rate', <RatePass mode="editDay" />);
    expect(screen.getByText(t.rate.counter(2, 4))).toBeInTheDocument();
  });
});

describe('O5 summary', () => {
  beforeEach(() => {
    resetStore('summary');
    act(() => seedDay(['A', 'B', 'C']));
  });

  it('shows the counts and finishes onboarding on Xem ngày của tôi', async () => {
    const user = userEvent.setup();
    const { location } = renderAt('/onboarding/summary', <Summary />);
    // Read out as one sentence, without the two bookends; drawn as one tile while nothing is rated.
    expect(screen.getByText(t.counts(0, 0, 0, 3))).toBeInTheDocument();
    expect(screen.getByText(t.summary.unrated)).toBeInTheDocument();
    expect(screen.queryByText(copy.today.entry.ratingShort['+'])).toBeNull();
    // A way out, not the main action, while there is something to pick.
    expect(screen.getByRole('button', { name: t.summary.seeDay }).className).toMatch(/text/);
    await user.click(screen.getByRole('button', { name: t.summary.seeDay }));
    expect(data().progress.onboardingStep).toBe('done');
    expect(data().progress.firstHabitPromptAt).toBeDefined();
    expect(location.history.at(-1)).toBe('/day');
  });

  it('finishes onboarding before starting the wizard from a suggestion', async () => {
    const user = userEvent.setup();
    let stepWhenStarted: OnboardingStep | undefined;
    startHabit.mockImplementation(() => {
      stepWhenStarted = useAppStore.getState().data.progress.onboardingStep;
    });
    renderAt('/onboarding/summary', <Summary />);
    const [first] = within(screen.getByRole('list')).getAllByRole('button');
    if (!first) throw new Error('no suggestion');
    await user.click(first);
    expect(startHabit).toHaveBeenCalledWith({ anchor: expect.objectContaining({ type: 'entry' }) });
    expect(stepWhenStarted).toBe('done');
  });

  it('opens the other entries as short rows and starts the wizard from one', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/summary', <Summary />);
    // Thức dậy, A and B are the cards: C is the one left over.
    expect(screen.getByRole('button', { name: /^Sau khi thức dậy/ })).toBeInTheDocument();
    await user.click(screen.getByRole('button', { name: copy.today.collapsed(1) }));
    expect(screen.queryByRole('button', { name: copy.today.collapsed(1) })).toBeNull();
    const c = sortedEntries(data().entries).find((e) => e.label === 'C');
    const row = screen.getByRole('button', { name: 'C' });
    expect(row).toHaveFocus();
    await user.click(row);
    expect(startHabit).toHaveBeenCalledWith({ anchor: { type: 'entry', id: c?.id } });
  });

  it('gives each card its time, and how often for an entry that is not on every day', () => {
    act(() => {
      useAppStore.setState((st) => ({ data: { ...st.data, entries: {} } }));
      apply(createBookends, { wakeMin: 390, sleepMin: 1380 });
      // Two daily entries (with Thức dậy), so the cards fall back to those covering the weekdays.
      apply(addEntry, { label: 'Uống cốc nước' });
      apply(addEntry, { label: 'Họp nhóm', timeMin: 780, schedule: { kind: 'custom', days: [1, 2, 3, 4, 5, 6] } });
      apply(addEntry, { label: 'Chạy xe về nhà', timeMin: 1050, schedule: { kind: 'weekdays' } });
    });
    rate({ 'Uống cốc nước': '+' });
    renderAt('/onboarding/summary', <Summary />);
    // A daily entry without a time has no sub line; a day list keeps its capitals, "ngày làm việc" does not.
    for (const name of [
      'Sau khi uống cốc nước',
      'Sau khi họp nhóm 13:00, T2, T3, T4, T5, T6, T7',
      'Sau khi chạy xe về nhà 17:30, ngày làm việc',
    ]) {
      expect(screen.getByRole('button', { name })).toBeInTheDocument();
    }
    const water = sortedEntries(data().entries).find((e) => e.label === 'Uống cốc nước');
    act(() => void apply(updateEntry, { id: water?.id ?? '', patch: { timeMin: 400 } }));
    // A daily one with a time shows only the time.
    expect(screen.getByRole('button', { name: 'Sau khi uống cốc nước 06:40' })).toBeInTheDocument();
  });

  /** Rates the entries with those labels. */
  function rate(ratings: Record<string, '+' | '=' | '-'>) {
    act(() => {
      for (const e of sortedEntries(data().entries)) {
        const rating = ratings[e.label];
        if (rating) apply(rateEntry, { id: e.id, rating });
      }
    });
  }

  it('names the − entries, bookends left out, and opens the pick screen over Ngày for two or more', async () => {
    rate({ 'Thức dậy': '-', A: '-', C: '-' });
    const user = userEvent.setup();
    const { location } = renderAt('/onboarding/summary', <Summary />);
    expect(screen.getByText(t.counts(0, 2, 0, 1))).toBeInTheDocument();
    const row = screen.getByRole('button', { name: t.summary.cutDown });
    expect(row).toHaveAccessibleDescription(t.summary.cutDownNames('A, C', 0));
    await user.click(row);
    expect(data().progress.onboardingStep).toBe('done');
    expect(location.history?.slice(-2)).toEqual(['/day', '/break/pick']);
  });

  it('starts the plan straight away for a single − entry', async () => {
    useBreakDraftStore.setState({ draft: null });
    rate({ B: '-' });
    const user = userEvent.setup();
    const { location } = renderAt('/onboarding/summary', <Summary />);
    const b = sortedEntries(data().entries).find((e) => e.label === 'B');
    await user.click(screen.getByRole('button', { name: t.summary.cutDown }));
    expect(data().progress.onboardingStep).toBe('done');
    expect(location.history?.slice(-2)).toEqual(['/day', `/break/new/${b?.id}/cue`]);
  });

  it('counts the rest in the names line from the fourth − entry on', () => {
    act(() => void apply(addEntry, { label: 'D' }));
    rate({ A: '-', B: '-', C: '-', D: '-' });
    renderAt('/onboarding/summary', <Summary />);
    expect(screen.getByRole('button', { name: t.summary.cutDown })).toHaveAccessibleDescription(
      t.summary.cutDownNames('A, B, C', 1),
    );
  });

  it('has no Bớt row without a − entry', () => {
    rate({ A: '=', B: '+' });
    renderAt('/onboarding/summary', <Summary />);
    expect(screen.queryByRole('button', { name: t.summary.cutDown })).toBeNull();
  });

  it('offers Sửa ngày when nothing can carry a habit, and makes Xem ngày của tôi the main button', async () => {
    rate({ 'Thức dậy': '-', A: '-', B: '-', C: '-' });
    const user = userEvent.setup();
    const { location } = renderAt('/onboarding/summary', <Summary />);
    expect(screen.getByText(t.summary.noAnchors)).toBeInTheDocument();
    expect(screen.getByRole('button', { name: t.summary.seeDay }).className).toMatch(/primary/);
    await user.click(screen.getByRole('button', { name: t.summary.editDay }));
    expect(data().progress.onboardingStep).toBe('done');
    expect(location.history?.slice(-2)).toEqual(['/day', '/edit-day']);
  });
});

describe('O1 welcome', () => {
  const realUA = navigator.userAgent;
  const setUA = (ua: string) => Object.defineProperty(window.navigator, 'userAgent', { value: ua, configurable: true });

  beforeEach(() => resetStore('welcome'));
  afterEach(() => setUA(realUA));

  it('starts the list pass with the bookends', async () => {
    const user = userEvent.setup();
    const { location } = renderAt('/onboarding', <Welcome />);
    await user.click(screen.getByRole('button', { name: t.welcome.start }));
    expect(data().progress.onboardingStep).toBe('list');
    expect(sortedEntries(data().entries).map((e) => e.role)).toEqual(['wake', 'sleep']);
    expect(location.history.at(-1)).toBe('/onboarding/list');
  });

  it('asks iPhone Safari users to add to the home screen first', async () => {
    setUA(
      'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Version/18.0 Mobile/15E148 Safari/604.1',
    );
    const user = userEvent.setup();
    renderAt('/onboarding', <Welcome />);
    expect(screen.getByText(t.welcome.iosIntro)).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: t.welcome.start })).not.toBeInTheDocument();
    await user.click(screen.getByRole('button', { name: t.welcome.iosStay }));
    expect(screen.queryByText(t.welcome.iosIntro)).not.toBeInTheDocument();
    expect(screen.getByRole('button', { name: t.welcome.start })).toHaveFocus();
  });

  it('opens the import flow', async () => {
    const user = userEvent.setup();
    const { location } = renderAt('/onboarding', <Welcome />);
    await user.click(screen.getByRole('button', { name: t.welcome.restore }));
    expect(location.history.at(-1)).toBe('/settings/import');
  });
});

// ---------------------------------------------------------------------------------------------
// Review fixes

describe('O2 review fixes', () => {
  beforeEach(() => {
    resetStore('list');
    act(() => seedDay([]));
  });

  it('announces a new line\'s prompt through a live region that was there before the line', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    const before = new Set(document.querySelectorAll('[aria-live]'));
    await user.type(input(), 'dậy và tắm{Enter}');
    const regions = [...document.querySelectorAll('[aria-live]')];
    // One region only, so nothing is read twice, and it existed before Enter.
    expect(regions).toHaveLength(1);
    expect(before.has(regions[0] as Element)).toBe(true);
    expect(regions[0]).toHaveTextContent(`${t.list.compound('Dậy', 'tắm')} ${t.list.compoundHelp}`);
    // The prompt and its buttons still show under the new row.
    const list = screen.getByRole('list', { name: t.list.listLabel });
    expect(within(list).getByText(t.list.compound('Dậy', 'tắm'))).toBeInTheDocument();
    await user.click(screen.getByRole('button', { name: t.list.split }));
    expect(regions[0]).toHaveTextContent('');
  });

  it('asks to move the wake time for a line earlier than waking up', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    await user.type(input(), '5h45 tắt báo thức{Enter}');
    const list = screen.getByRole('list', { name: t.list.listLabel });
    expect(within(list).getByText(t.list.beforeWake('06:30'))).toBeInTheDocument();
    // The caret line steps aside while the question is open.
    expect(screen.queryByText(t.list.caret('Tắt báo thức'))).toBeNull();
    expect(input()).not.toHaveAccessibleDescription(expect.stringContaining(t.list.caret('Tắt báo thức')));
    await user.click(screen.getByRole('button', { name: t.list.moveWake('05:45') }));
    const [wake, alarm] = sortedEntries(data().entries);
    expect(wake).toMatchObject({ role: 'wake', timeMin: 345 });
    expect(alarm).toMatchObject({ label: 'Tắt báo thức', timeMin: 345 });
    expect(input()).toHaveFocus();
    // Already right after waking up, the line did not move: the caret stays on it, and no toast.
    expect(screen.getByText(t.list.caret('Tắt báo thức'))).toBeInTheDocument();
    expect(useUIStore.getState().toast).toBeNull();
  });

  it('"Giữ" leaves the wake time alone', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    await user.type(input(), '5h45 tắt báo thức{Enter}');
    expect(screen.getByRole('button', { name: t.list.keepOrder }).className).toMatch(/keep/);
    await user.click(screen.getByRole('button', { name: t.list.keepOrder }));
    expect(sortedEntries(data().entries)[0]).toMatchObject({ role: 'wake', timeMin: 390 });
    expect(screen.queryByText(t.list.beforeWake('06:30'))).toBeNull();
  });

  it('asks about the wake time first and only once, for a line both early and out of order', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    await user.type(input(), '7h đánh răng{Enter}');
    await user.type(input(), '6h tắt báo thức{Enter}');
    const list = screen.getByRole('list', { name: t.list.listLabel });
    expect(within(list).getByText(t.list.beforeWake('06:30'))).toBeInTheDocument();
    expect(within(list).queryByText(t.list.outOfOrder('07:00'))).toBeNull();
    await user.click(screen.getByRole('button', { name: t.list.moveWake('06:00') }));
    expect(sortedEntries(data().entries).map((e) => [e.label, e.timeMin])).toEqual([
      ['Thức dậy', 360],
      ['Tắt báo thức', 360],
      ['Đánh răng', 420],
      ['Đi ngủ', 1380],
    ]);
    expect(within(list).queryByText(t.list.outOfOrder('07:00'))).toBeNull();
    expect(screen.getByText(t.list.caret('Đánh răng'))).toBeInTheDocument();
  });

  it('keeps the caret at the end of the day after a late line moves up to the morning', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    for (const line of ['7h đánh răng', '22h30 lên giường', '6h20 uống cốc nước']) {
      await user.type(input(), `${line}{Enter}`);
    }
    await user.click(screen.getByRole('button', { name: t.list.moveWake('06:20') }));
    expect(labels()).toEqual(['Thức dậy', 'Uống cốc nước', 'Đánh răng', 'Lên giường', 'Đi ngủ']);
    expect(sortedEntries(data().entries)[0]?.timeMin).toBe(380);
    expect(screen.getByText(t.list.caret('Lên giường'))).toBeInTheDocument();
    expect(useUIStore.getState().toast?.text).toBe(t.list.moved('Uống cốc nước', 'Thức dậy'));
    expect(input()).toHaveFocus();
    // The next line goes where the day was being told.
    await user.type(input(), 'tắt đèn{Enter}');
    expect(labels().at(-2)).toBe('Tắt đèn');
  });

  it('offers a later bed time for a line later than going to bed', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    await user.type(input(), '22h30 lên giường{Enter}');
    await user.type(input(), '23h30 tắt đèn{Enter}');
    const list = screen.getByRole('list', { name: t.list.listLabel });
    expect(within(list).getByText(t.list.afterSleep('23:00'))).toBeInTheDocument();
    await user.click(screen.getByRole('button', { name: t.list.moveSleep('23:30') }));
    expect(sortedEntries(data().entries).at(-1)).toMatchObject({ role: 'sleep', timeMin: 1410 });
    // Already right before going to bed: nothing moves, the caret stays on it, and no toast.
    expect(labels().slice(-2)).toEqual(['Tắt đèn', 'Đi ngủ']);
    expect(screen.getByText(t.list.caret('Tắt đèn'))).toBeInTheDocument();
    expect(useUIStore.getState().toast).toBeNull();
  });

  it('retimes a bookend typed by name with a time instead of adding it again', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    await user.type(input(), '23h30 đi ngủ{Enter}');
    await user.type(input(), '6h15 thức dậy{Enter}');
    expect(sortedEntries(data().entries).map((e) => [e.label, e.timeMin])).toEqual([
      ['Thức dậy', 375],
      ['Đi ngủ', 1410],
    ]);
    // "dạy" (teach) is not "dậy", and without a time a bookend's name is an ordinary line.
    await user.type(input(), '7h dạy{Enter}');
    await user.type(input(), 'đi ngủ{Enter}');
    expect(labels()).toEqual(['Thức dậy', 'Dạy', 'Đi ngủ', 'Đi ngủ']);
  });

  it('returns focus to the row after "Xong" closes the editor', async () => {
    const user = userEvent.setup();
    act(() => seedDay(['Đánh răng']));
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    await user.click(screen.getByRole('button', { name: 'Đánh răng' }));
    await user.click(screen.getByRole('button', { name: copy.common.edit }));
    await user.click(screen.getByRole('button', { name: copy.common.done }));
    expect(screen.getByRole('button', { name: 'Đánh răng' })).toHaveFocus();
  });
});

describe('T4 review fixes', () => {
  it('ties the delete toast "Hoàn tác" to the undo snapshot', async () => {
    resetStore('done');
    const user = userEvent.setup();
    act(() => seedDay(['A', 'B']));
    renderAt('/edit-day', <ListPass mode="editDay" />);
    await user.click(screen.getByRole('button', { name: 'B' }));
    await user.click(screen.getByRole('button', { name: copy.common.remove }));
    expect(useUIStore.getState().toast?.actions?.[0]).toMatchObject({ label: copy.common.undo, undo: true });
  });

  it('"Chọn việc khác" hands focus to the selected row of the full list', async () => {
    resetStore('done');
    const user = userEvent.setup();
    act(() => seedDay(['A', 'B']));
    const [, , b] = sortedEntries(data().entries);
    if (!b) throw new Error('seed');
    act(() => {
      apply(finishRating, {});
      apply(createHabitFromDraft, {
        id: 'h1',
        draft: {
          mode: 'create',
          anchor: { type: 'entry', id: b.id },
          identity: { statement: 'x' },
          behavior: 'y',
          twoMinute: 'z',
          location: 'w',
          schedule: { kind: 'daily' },
          laws: {},
          dismissed: [],
          startedAt: NOW.toISOString(),
        },
      });
    });
    renderAt('/edit-day', <ListPass mode="editDay" />);
    await user.click(screen.getByRole('button', { name: 'B' }));
    await user.click(screen.getByRole('button', { name: copy.common.remove }));
    const dialog = screen.getByRole('dialog', { name: copy.today.reanchor.title(1, 'B') });
    await user.click(within(dialog).getByRole('button', { name: copy.today.reanchor.other }));
    expect(within(dialog).getByRole('radio', { name: /A/ })).toHaveFocus();
  });
});

describe('O3 review fixes', () => {
  beforeEach(() => {
    resetStore('identity');
    act(() => seedDay(['A', 'B', 'C']));
  });

  it('returns focus to the statement after "Giữ câu này"', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/identity', <IdentityStep />);
    const field = screen.getByRole('textbox', { name: t.identity.statementLabel(1) });
    await user.type(field, 'giảm 5 kg');
    await user.click(screen.getByRole('button', { name: copy.common.next }));
    await user.click(screen.getByRole('button', { name: t.identity.keepStatement }));
    expect(field).toHaveFocus();
    expect(screen.queryByText(t.identity.outcomeWarning)).toBeNull();
  });

  it('moves focus into the outcome field it opens', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/identity', <IdentityStep />);
    await user.click(screen.getByRole('button', { name: t.identity.addOutcome }));
    expect(screen.getByRole('textbox', { name: t.identity.outcomeLabel })).toHaveFocus();
  });

  it('keeps what was typed on "Quay lại", and the step reopens with it', async () => {
    const user = userEvent.setup();
    const { unmount } = renderAt('/onboarding/identity', <IdentityStep />);
    await user.type(screen.getByRole('textbox', { name: t.identity.statementLabel(1) }), 'chạy bộ mỗi sáng');
    await user.click(screen.getAllByRole('button', { name: copy.common.back })[0] as HTMLElement);
    expect(Object.values(data().identities).map((i) => i.statement)).toEqual(['chạy bộ mỗi sáng']);
    unmount();
    renderAt('/onboarding/identity', <IdentityStep />);
    expect(screen.getByRole('textbox', { name: t.identity.statementLabel(1) })).toHaveValue('chạy bộ mỗi sáng');
  });
});

describe('O4 review fixes', () => {
  beforeEach(() => {
    resetStore('rate');
    act(() => seedDay(['A', 'B']));
  });

  it('keeps focus when the bottom "Quay lại" returns to the first entry and hides itself', async () => {
    reducedMotion(true);
    const user = userEvent.setup();
    renderAt('/onboarding/rate', <RatePass mode="onboarding" />);
    await user.click(screen.getByRole('radio', { name: copy.common.ratingLabel['+'] }));
    expect(screen.getByText(deckCount(2, 4))).toBeInTheDocument();
    await user.click(screen.getAllByRole('button', { name: copy.common.back }).at(-1) as HTMLElement);
    expect(screen.getByText(deckCount(1, 4))).toBeInTheDocument();
    // The first entry was rated "Có giúp", which is its tab stop.
    expect(screen.getByRole('radio', { name: copy.common.ratingLabel['+'] })).toHaveFocus();
  });

  it('keeps only the question part pinned, and nothing pinned while the reason field has focus', async () => {
    const user = userEvent.setup();
    const { container } = renderAt('/onboarding/rate', <RatePass mode="onboarding" />);
    const screenEl = container.firstElementChild as HTMLElement;
    const question = screen.getByRole('heading', { level: 1 });
    const back = screen.getAllByRole('button', { name: copy.common.back })[0] as HTMLElement;
    // The header (with the step's "Quay lại") is not inside the sticky block that holds the question.
    expect(question.parentElement?.contains(back)).toBe(false);

    await user.click(screen.getByRole('button', { name: t.rate.addReason }));
    const reason = screen.getByRole('textbox', { name: t.rate.reasonLabel });
    expect(reason).toHaveFocus();
    expect(screenEl.className).toMatch(/typing/);
    // The footer with the answers stops being pinned too.
    expect((screenEl.lastElementChild as HTMLElement).className).toMatch(/footerStatic/);

    // Enter saves and hands focus to the answers, which closes the keyboard.
    await user.type(reason, 'vì vội{Enter}');
    expect(screen.getAllByRole('radio')[0]).toHaveFocus();
    expect(screenEl.className).not.toMatch(/typing/);
    expect((screenEl.lastElementChild as HTMLElement).className).not.toMatch(/footerStatic/);
    expect(sortedEntries(data().entries)[0]?.ratingNote).toBe('vì vội');
  });

  it('keeps a reason still in its field when the card is answered without leaving it (a drag)', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/rate', <RatePass mode="onboarding" />);
    await user.click(screen.getByRole('button', { name: t.rate.addReason }));
    await user.type(screen.getByRole('textbox', { name: t.rate.reasonLabel }), 'giúp tỉnh táo');
    // fireEvent leaves the focus in the field, as a drag does.
    fireEvent.click(screen.getByRole('radio', { name: copy.common.ratingLabel['+'] }));
    const first = sortedEntries(data().entries)[0];
    expect(first?.rating).toBe('+');
    expect(first?.ratingNote).toBe('giúp tỉnh táo');
  });
});

describe('EntryEditor', () => {
  beforeEach(() => {
    resetStore('done');
    act(() => seedDay(['Đánh răng']));
  });

  it('saves a label still being typed when it unmounts (Android back), and nothing when nothing changed', async () => {
    const user = userEvent.setup();
    const entry = sortedEntries(data().entries).find((e) => e.label === 'Đánh răng');
    if (!entry) throw new Error('missing entry');
    const rev = data().rev;
    const quiet = render(<EntryEditor entry={entry} withSchedule onTimeSaved={() => {}} onDone={() => {}} />);
    quiet.unmount();
    expect(data().rev).toBe(rev);

    const { unmount } = render(<EntryEditor entry={entry} withSchedule onTimeSaved={() => {}} onDone={() => {}} />);
    const field = screen.getByRole('textbox', { name: t.list.labelField });
    await user.clear(field);
    await user.type(field, 'đánh răng + dùng chỉ nha khoa');
    unmount();
    expect(data().entries[entry.id]?.label).toBe('Đánh răng + dùng chỉ nha khoa');
  });
});

