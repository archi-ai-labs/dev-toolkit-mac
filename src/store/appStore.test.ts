import { beforeEach, describe, expect, it } from 'vitest';
import { logDay, updateEntry } from '../domain/commands';
import { appData, byId, entry, habit, identity } from '../domain/__fixtures__/builders';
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
      { label: 'Làm nhiều hơn', onClick: () => {} },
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
    expect(actionLabels()).toEqual(['Làm nhiều hơn', 'Hoàn tác']);
    apply(updateEntry, { id: 'e1', patch: { label: 'Rót cà phê' } });
    expect(useAppStore.getState().undo).toBeNull();
    expect(actionLabels()).toEqual(['Làm nhiều hơn']);
  });

  it('goes when the snapshot is cleared without a command (another tab\'s document was adopted)', () => {
    checkOffWithToast();
    useAppStore.setState({ data: { ...useAppStore.getState().data, rev: 99 }, undo: null });
    expect(actionLabels()).toEqual(['Làm nhiều hơn']);
  });

  it('stays while the next change is labelled too (that change brings its own toast)', () => {
    checkOffWithToast();
    apply(updateEntry, { id: 'e1', patch: { label: 'Rót cà phê' } }, { undoLabel: 'Đã đổi' });
    expect(actionLabels()).toEqual(['Làm nhiều hơn', 'Hoàn tác']);
  });

  it('a toast whose only action was Hoàn tác is dismissed', () => {
    apply(logDay, { habitId: 'h1', date: TODAY, status: 'done', size: 'twoMinute' }, { undoLabel: 'Đã ghi' });
    showToast({ text: 'Đã ghi', actions: [{ label: 'Hoàn tác', onClick: () => void revertUndo(), undo: true }] });
    expect(revertUndo()).toBe(true);
    expect(useUIStore.getState().toast).toBeNull();
    expect(useAppStore.getState().data.checkIns[`h1|${TODAY}`]).toBeUndefined();
  });
});
