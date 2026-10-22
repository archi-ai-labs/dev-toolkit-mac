import { act, render, screen, within } from '@testing-library/react';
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
  upsertIdentity,
} from '../../domain/commands';
import { emptyData } from '../../domain/empty';
import { sortedEntries } from '../../domain/scorecard';
import type { OnboardingStep } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { apply, useAppStore } from '../../store/appStore';
import { useUIStore } from '../../store/uiStore';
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

/** Bookends plus the given labels, in order. */
function seedDay(labels: string[]) {
  apply(createBookends, {});
  for (const label of labels) apply(addEntry, { label });
}

const data = () => useAppStore.getState().data;
const labels = () => sortedEntries(data().entries).map((e) => e.label);
const input = () => screen.getByRole('textbox', { name: t.list.inputLabel });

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
});

afterEach(() => {
  setFixedNow(null);
  window.matchMedia = realMatchMedia;
});

describe('O2 list pass', () => {
  beforeEach(() => resetStore('list'));

  it('creates the bookends on entering', () => {
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    const wake = sortedEntries(data().entries)[0];
    const sleep = sortedEntries(data().entries).at(-1);
    expect(wake).toMatchObject({ role: 'wake', timeMin: 390 });
    expect(sleep).toMatchObject({ role: 'sleep', timeMin: 1380 });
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
    expect(within(list).getByText(t.list.outOfOrder('07:30', '08:15'))).toBeInTheDocument();
    await user.click(screen.getByRole('button', { name: t.list.move }));
    expect(labels().slice(1, 3)).toEqual(['Ăn sáng', 'Họp']);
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
    await user.click(screen.getByRole('button', { name: t.list.finish }));
    expect(screen.getByRole('alert')).toHaveTextContent(t.list.finishMissing);
    expect(data().progress.onboardingStep).toBe('list');

    for (const line of ['đánh răng', 'pha cà phê', 'ăn sáng']) await user.type(input(), `${line}{Enter}`);
    expect(screen.getByText(t.list.count(3))).toBeInTheDocument();
    await user.click(screen.getByRole('button', { name: t.list.finish }));
    expect(data().progress.onboardingStep).toBe('identity');
    expect(data().progress.listedAt).toBeDefined();
    expect(location.history.at(-1)).toBe('/onboarding/identity');
  });

  it('moves an entry down with Xuống and never past the sleep bookend', async () => {
    const user = userEvent.setup();
    act(() => seedDay(['A', 'B']));
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    await user.click(screen.getByRole('button', { name: 'A' }));
    await user.click(screen.getByRole('button', { name: copy.common.down }));
    expect(labels().slice(1, 3)).toEqual(['B', 'A']);
    // A is now right above the sleep bookend: no Xuống any more.
    expect(screen.queryByRole('button', { name: copy.common.down })).not.toBeInTheDocument();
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
    const dialog = screen.getByRole('dialog', { name: t.list.reanchorTitle(1, 'B') });
    // The suggested target is the previous entry, preselected.
    expect(within(dialog).getByRole('radio', { name: /A/ })).toBeChecked();
    await user.click(within(dialog).getByRole('button', { name: t.list.reanchorConfirm }));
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
    expect(screen.getByText(t.rate.counter(1, 4))).toBeInTheDocument();
    await user.click(within(ratingGroup()).getByRole('radio', { name: copy.common.ratingLabel['+'] }));
    expect(sortedEntries(data().entries)[0]?.rating).toBe('+');
    expect(screen.getByText(t.rate.counter(2, 4))).toBeInTheDocument();
    expect(screen.queryByText(t.rate.firstNote)).not.toBeInTheDocument();

    // The header's "‹ Quay lại" leaves the step; the one under the answers goes to the previous entry.
    const previousEntry = screen.getAllByRole('button', { name: copy.common.back }).at(-1);
    if (!previousEntry) throw new Error('no Quay lại');
    await user.click(previousEntry);
    expect(screen.getByText(t.rate.counter(1, 4))).toBeInTheDocument();
    expect(within(ratingGroup()).getByRole('radio', { name: copy.common.ratingLabel['+'] })).toBeChecked();
  });

  it('shows the choice for a moment before advancing when motion is allowed', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/rate', <RatePass mode="onboarding" />);
    const neutral = within(ratingGroup()).getByRole('radio', { name: copy.common.ratingLabel['='] });
    await user.click(neutral);
    expect(neutral).toBeChecked();
    expect(screen.getByText(t.rate.counter(1, 4))).toBeInTheDocument();
    expect(await screen.findByText(t.rate.counter(2, 4))).toBeInTheDocument();
    expect(neutral).not.toBeChecked();
  });

  it('asks about the identity when there is one', () => {
    act(() => void apply(upsertIdentity, { statement: 'đọc sách' }));
    renderAt('/onboarding/rate', <RatePass mode="onboarding" />);
    expect(screen.getByRole('radiogroup', { name: t.rate.question })).toBeInTheDocument();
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
    expect(screen.getByText(t.counts(0, 0, 0, 5))).toBeInTheDocument();
    await user.click(screen.getByRole('button', { name: t.summary.seeDay }));
    expect(data().progress.onboardingStep).toBe('done');
    expect(data().progress.firstHabitPromptAt).toBeDefined();
    expect(location.history.at(-1)).toBe('/');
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
  beforeEach(() => resetStore('list'));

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
    expect(within(list).getByText(t.list.beforeWake('05:45', 'Thức dậy', '06:30'))).toBeInTheDocument();
    await user.click(screen.getByRole('button', { name: t.list.moveWake }));
    const [wake, alarm] = sortedEntries(data().entries);
    expect(wake).toMatchObject({ role: 'wake', timeMin: 345 });
    expect(alarm).toMatchObject({ label: 'Tắt báo thức', timeMin: 345 });
    expect(input()).toHaveFocus();
  });

  it('"Giữ" leaves the wake time alone', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    await user.type(input(), '5h45 tắt báo thức{Enter}');
    await user.click(screen.getByRole('button', { name: t.list.keepOrder }));
    expect(sortedEntries(data().entries)[0]).toMatchObject({ role: 'wake', timeMin: 390 });
    expect(screen.queryByText(t.list.beforeWake('05:45', 'Thức dậy', '06:30'))).toBeNull();
  });

  it('after "Chuyển" lands a line right after waking up, asks about the wake time next', async () => {
    const user = userEvent.setup();
    renderAt('/onboarding/list', <ListPass mode="onboarding" />);
    await user.type(input(), '7h đánh răng{Enter}');
    await user.type(input(), '6h tắt báo thức{Enter}');
    const list = screen.getByRole('list', { name: t.list.listLabel });
    expect(within(list).getByText(t.list.outOfOrder('06:00', '07:00'))).toBeInTheDocument();
    await user.click(screen.getByRole('button', { name: t.list.move }));
    expect(labels().slice(1, 3)).toEqual(['Tắt báo thức', 'Đánh răng']);
    expect(within(list).getByText(t.list.beforeWake('06:00', 'Thức dậy', '06:30'))).toBeInTheDocument();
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
    const dialog = screen.getByRole('dialog', { name: t.list.reanchorTitle(1, 'B') });
    await user.click(within(dialog).getByRole('button', { name: t.list.reanchorOther }));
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
    expect(screen.getByText(t.rate.counter(2, 4))).toBeInTheDocument();
    await user.click(screen.getAllByRole('button', { name: copy.common.back }).at(-1) as HTMLElement);
    expect(screen.getByText(t.rate.counter(1, 4))).toBeInTheDocument();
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
});

