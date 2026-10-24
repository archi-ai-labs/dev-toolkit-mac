import { beforeEach, describe, expect, it } from 'vitest';
import { dismissWeeklyReview, logDay, setFeel, setSize, updateEntry } from '../domain/commands';
import { appData, byId, entry, habit, identity } from '../domain/__fixtures__/builders';
import type { Feel } from '../domain/types';
import { setFixedNow } from '../platform/clock';
import { apply, revertUndo, useAppStore } from './appStore';
import { showToast, useUIStore } from './uiStore';

const NOW = new Date(2026, 9, 22, 7, 40);
const TODAY = '2026-10-22';

function load() {
  const base = appData();
  useAppStore.setState({
    status: 'ready',
    profile: 'real',
    undo: null,
    data: appData({
      identities: byId(identity('i1')),
      entries: byId(entry('e1', { label: 'Pha cà phê', timeMin: 420, order: 2000 })),
      habits: byId(habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: '2026-10-01' })),
      progress: { ...base.progress, onboardingStep: 'done' },
    }),
  });
}

/** A labelled check-off with its toast, as HabitRow raises it. */
function checkOffWithToast() {
  apply(logDay, { habitId: 'h1', date: TODAY, status: 'done', size: 'twoMinute' }, { undoLabel: 'Đã ghi' });
  showToast({
    text: 'Đã ghi',
    actions: [
      { label: 'Đã làm nhiều hơn', onClick: () => {} },
      { label: 'Hoàn tác', onClick: () => void revertUndo(), undo: true },
    ],
  });
}

const actionLabels = () => useUIStore.getState().toast?.actions?.map((a) => a.label);

beforeEach(() => {
  setFixedNow(NOW);
  useUIStore.setState({ toast: null });
  load();
});

describe('"Hoàn tác" follows the undo snapshot', () => {
  it('goes when an unlabelled change drops the snapshot', () => {
    checkOffWithToast();
    expect(actionLabels()).toEqual(['Đã làm nhiều hơn', 'Hoàn tác']);
    apply(updateEntry, { id: 'e1', patch: { label: 'Rót cà phê' } });
    expect(useAppStore.getState().undo).toBeNull();
    expect(actionLabels()).toEqual(['Đã làm nhiều hơn']);
  });

  it('goes when the snapshot is cleared without a command (another tab\'s document was adopted)', () => {
    checkOffWithToast();
    useAppStore.setState({ data: { ...useAppStore.getState().data, rev: 99 }, undo: null });
    expect(actionLabels()).toEqual(['Đã làm nhiều hơn']);
  });

  it('stays while the next change is labelled too (that change brings its own toast)', () => {
    checkOffWithToast();
    apply(updateEntry, { id: 'e1', patch: { label: 'Rót cà phê' } }, { undoLabel: 'Đã đổi' });
    expect(actionLabels()).toEqual(['Đã làm nhiều hơn', 'Hoàn tác']);
  });

  it('a toast whose only action was Hoàn tác is dismissed', () => {
    apply(logDay, { habitId: 'h1', date: TODAY, status: 'done', size: 'twoMinute' }, { undoLabel: 'Đã ghi' });
    showToast({ text: 'Đã ghi', actions: [{ label: 'Hoàn tác', onClick: () => void revertUndo(), undo: true }] });
    expect(revertUndo()).toBe(true);
    expect(useUIStore.getState().toast).toBeNull();
    expect(useAppStore.getState().data.checkIns[`h1|${TODAY}`]).toBeUndefined();
  });
});

describe('extendUndo (SPEC §14.6 Undo): the feel choices ride on the check-off snapshot', () => {
  const LABEL = 'Đã ghi: Mở sách, đọc 1 trang.';
  const KEY = `h1|${TODAY}` as const;
  const checkIn = () => useAppStore.getState().data.checkIns[KEY];
  const pick = (feel: Feel | null, label = LABEL) => apply(setFeel, { habitId: 'h1', date: TODAY, feel }, { extendUndo: label });

  function askingCheckOff() {
    apply(logDay, { habitId: 'h1', date: TODAY, status: 'done', size: 'twoMinute', askFeel: true }, { undoLabel: LABEL });
    showToast({
      text: LABEL,
      actions: [
        { label: 'Đã làm nhiều hơn', onClick: () => {} },
        { label: 'Hoàn tác', onClick: () => void revertUndo(), undo: true },
      ],
      choices: { habitId: 'h1', date: TODAY, onPick: () => {} },
    });
  }

  it('with the check-off label keeps the snapshot, so Hoàn tác removes the check-in, its feel and feelAsked', () => {
    const before = useAppStore.getState().data;
    askingCheckOff();
    const snapshot = useAppStore.getState().undo;
    pick('light');
    pick('heavy');
    expect(checkIn()).toMatchObject({ status: 'done', feel: 'heavy', feelAsked: true });
    expect(useAppStore.getState().undo).toBe(snapshot);
    expect(actionLabels()).toEqual(['Đã làm nhiều hơn', 'Hoàn tác']);
    // The pick still bumps the rev, so it is saved like any other change.
    expect(useAppStore.getState().data.rev).toBe(before.rev + 3);

    expect(revertUndo()).toBe(true);
    expect(checkIn()).toBeUndefined();
    expect(useAppStore.getState().data.checkIns).toEqual(before.checkIns);
    expect(useAppStore.getState().undo).toBeNull();
  });

  it('a toggle-off (null) keeps the snapshot too, and feelAsked stays', () => {
    askingCheckOff();
    pick('right');
    pick(null);
    expect(checkIn()).toMatchObject({ status: 'done', feelAsked: true });
    expect(checkIn()).not.toHaveProperty('feel');
    expect(useAppStore.getState().undo?.label).toBe(LABEL);
  });

  it('with another label behaves as an unlabelled apply: the snapshot and its Hoàn tác go', () => {
    askingCheckOff();
    pick('light', 'Đã ghi: Viết 1 dòng.');
    expect(checkIn()).toMatchObject({ feel: 'light' });
    expect(useAppStore.getState().undo).toBeNull();
    // The toast stays for its choices; only Hoàn tác is dropped.
    expect(actionLabels()).toEqual(['Đã làm nhiều hơn']);
    expect(useUIStore.getState().toast?.choices).toBeDefined();
  });

  it('with no snapshot left (after Đã làm nhiều hơn) applies unlabelled and keeps none', () => {
    askingCheckOff();
    apply(setSize, { habitId: 'h1', date: TODAY, size: 'more' });
    expect(useAppStore.getState().undo).toBeNull();
    pick('right');
    expect(useAppStore.getState().undo).toBeNull();
    expect(checkIn()).toMatchObject({ size: 'more', feel: 'right', feelAsked: true });
  });

  it('a no-op pick changes nothing, the snapshot included', () => {
    askingCheckOff();
    pick('light');
    const data = useAppStore.getState().data;
    const undo = useAppStore.getState().undo;
    expect(pick('light', 'another label')).toBe(data);
    expect(useAppStore.getState().data).toBe(data);
    expect(useAppStore.getState().undo).toBe(undo);
  });

  it('undoLabel wins over extendUndo: the change takes its own snapshot', () => {
    askingCheckOff();
    const afterCheckOff = useAppStore.getState().data;
    apply(updateEntry, { id: 'e1', patch: { label: 'Rót cà phê' } }, { undoLabel: 'Đã đổi', extendUndo: LABEL });
    expect(useAppStore.getState().undo).toEqual({ label: 'Đã đổi', data: afterCheckOff });
  });
});

describe('keepOnUndo (SPEC §14.2): R1’s dismissal survives a later Hoàn tác', () => {
  const WEEK = '2026-10-12';
  const dismiss = () => apply(dismissWeeklyReview, { week: WEEK }, { keepOnUndo: true });

  it('is made on the snapshot too, which keeps its label: Hoàn tác takes back the check-off only', () => {
    checkOffWithToast();
    dismiss();
    expect(useAppStore.getState().undo?.label).toBe('Đã ghi');
    expect(useAppStore.getState().undo?.data.progress.reviewDismissedWeek).toBe(WEEK);
    expect(actionLabels()).toEqual(['Đã làm nhiều hơn', 'Hoàn tác']);

    expect(revertUndo()).toBe(true);
    expect(useAppStore.getState().data.checkIns[`h1|${TODAY}`]).toBeUndefined();
    expect(useAppStore.getState().data.progress.reviewDismissedWeek).toBe(WEEK);
  });

  it('with no snapshot keeps none', () => {
    dismiss();
    expect(useAppStore.getState().undo).toBeNull();
    expect(useAppStore.getState().data.progress.reviewDismissedWeek).toBe(WEEK);
  });
});
