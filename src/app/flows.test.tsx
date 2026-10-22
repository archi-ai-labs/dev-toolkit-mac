// Flows that cross screens and areas, through the whole app under StrictMode on hash routing (the
// history stack, the shared TodayScreen behind its sheets, the wizard over Ngày). Each screen's own
// behaviour is tested in its area.
import { act, fireEvent, screen, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { vi as copy } from '../copy/vi';
import { done, habit, keyed, missed } from '../domain/__fixtures__/builders';
import { addDays } from '../domain/time';
import type { HabitDraft } from '../domain/types';
import { setFixedNow } from '../platform/clock';
import { useAppStore } from '../store/appStore';
import { useDraftStore } from '../store/draftStore';
import { useUIStore } from '../store/uiStore';
import { at, day, hashPath, NOW, renderApp, resetStores, settle, store, toast, TODAY, topDialog } from '../test/appHarness';

const w = copy.wizard;

// Whole-app flows wait for real timers (history pops, the 3 s vote line, the insertion moment); on a
// busy machine some outlast the 5 s default.
vi.setConfig({ testTimeout: 20_000 });

beforeEach(() => setFixedNow(NOW));
afterEach(() => {
  setFixedNow(null);
  vi.restoreAllMocks();
});

const click = (name: string | RegExp) => fireEvent.click(screen.getByRole('button', { name }));
const draft = () => useDraftStore.getState().draft;
const checkOf = (action: string) => screen.getByRole('button', { name: copy.today.checkLabel(action) });

/** Complete except for the commit; anchored on Ăn sáng. */
const completeDraft: HabitDraft = {
  mode: 'create',
  anchor: { type: 'entry', id: 'e2' },
  identity: { existingId: 'i1' },
  behavior: 'Viết nhật ký 10 phút',
  schedule: { kind: 'daily' },
  twoMinute: 'Viết 1 dòng',
  location: 'bàn ăn',
  laws: {},
  dismissed: [],
  startedAt: '2026-10-22T00:00:00.000Z',
};
/** Only the behavior is written. */
const halfDraft: HabitDraft = { ...completeDraft, twoMinute: undefined, anchor: undefined, location: undefined };

/** h1 done every day from 10-01, then confirmed misses on the last two scheduled days: missedTwice. */
function missedTwiceDay() {
  const doneDays = Array.from({ length: 19 }, (_, i) => done('h1', addDays('2026-10-01', i)));
  return day({ data: { checkIns: keyed(...doneDays, missed('h1', addDays(TODAY, -2)), missed('h1', addDays(TODAY, -1))) } });
}

async function openApp(path = '/', depth = 0) {
  at(path, depth);
  renderApp();
  await settle();
}

async function walkToTiny() {
  fireEvent.click(screen.getByRole('button', { name: /^07:15, Ăn sáng/ }));
  await settle();
  click(copy.today.entry.addHabit);
  await settle();
  expect(hashPath()).toBe('/new/behavior');
  fireEvent.change(screen.getByPlaceholderText(w.behavior.placeholder), { target: { value: 'Viết nhật ký 10 phút' } });
  click(copy.common.next);
  await settle();
  expect(hashPath()).toBe('/new/tiny');
}

describe('sheets and screens return along the path they came', () => {
  it('Bản thân -> habit sheet -> edit -> Lưu -> back lands on Bản thân again', async () => {
    resetStores(day());
    await openApp('/identities/i1');
    fireEvent.click(screen.getByRole('link', { name: /mở sách, đọc 1 trang/i }));
    await settle();
    expect(hashPath()).toBe('/habit/h1');
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.habit.actions.edit }));
    await settle();
    expect(hashPath()).toBe('/habit/h1/edit');
    fireEvent.change(screen.getByRole('textbox', { name: copy.habit.edit.location }), { target: { value: 'ban công' } });
    click(copy.common.save);
    await settle();
    expect(store().habits.h1?.location).toBe('ban công');
    expect(hashPath()).toBe('/habit/h1');
    act(() => window.history.back());
    await settle();
    expect(hashPath()).toBe('/identities/i1');
  });

  it('deleting an entry with a habit on it moves the habit, closes the sheet, and Hoàn tác restores both', async () => {
    resetStores(day());
    await openApp();
    fireEvent.click(screen.getByRole('button', { name: /^07:00, Pha cà phê/ }));
    await settle();
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.today.entry.remove }));
    await settle();
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.today.reanchor.confirm }));
    await settle();
    expect(store().entries.e1?.archivedAt).toBeDefined();
    expect(store().habits.h1?.anchor).toEqual({ type: 'entry', id: 'wake' });
    expect(hashPath()).toBe('/');
    click(copy.common.undo);
    expect(store().entries.e1?.archivedAt).toBeUndefined();
    expect(store().habits.h1?.anchor).toEqual({ type: 'entry', id: 'e1' });
  });
});

describe('Ngày on open', () => {
  it('scrolls to the next pending habit after now, and the jump pill focuses its check', async () => {
    const calls: Element[] = [];
    Element.prototype.scrollIntoView = vi.fn(function (this: Element) {
      calls.push(this);
    });
    resetStores(
      day({
        habits: [
          habit('h1', { anchor: { type: 'entry', id: 'e1' } }),
          habit('h2', {
            anchor: { type: 'entry', id: 'e3' },
            levels: [{ from: '2026-10-01', text: 'Nghe 1 bài podcast', reason: 'start' }],
          }),
        ],
      }),
    );
    try {
      await openApp();
      expect(calls.map((el) => (el as HTMLElement).dataset.habitId)).toContain('h2');
      fireEvent.click(screen.getByRole('button', { name: /^Tiếp theo: Nghe 1 bài podcast/ }));
      expect(checkOf('Nghe 1 bài podcast')).toHaveFocus();
    } finally {
      delete (Element.prototype as { scrollIntoView?: unknown }).scrollIntoView;
    }
  });
});

describe('check-off', () => {
  it('on a habit that starts tomorrow, shows as done, and a re-tap undoes it (Flow C 3-4)', async () => {
    resetStores(day({ habits: [habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: addDays(TODAY, 1) })] }));
    await openApp();
    const action = 'Mở sách, đọc 1 trang';
    fireEvent.click(checkOf(action));
    await settle();
    expect(store().checkIns[`h1|${TODAY}`]?.status).toBe('done');
    expect(checkOf(action)).toHaveAttribute('aria-pressed', 'true');
    expect(screen.getByText(copy.today.tallyCount(1))).toBeInTheDocument();
    expect(screen.getAllByText('+1 phiếu cho người đọc sách').some((el) => !el.className.includes('inactive'))).toBe(true);

    // The sheet offers the unmark too.
    fireEvent.click(screen.getByRole('button', { name: `Sau khi pha cà phê: ${action}` }));
    await settle();
    expect(within(topDialog()).getByRole('button', { name: copy.habit.today.unmark })).toBeInTheDocument();
    act(() => window.history.back());
    await settle();

    fireEvent.click(checkOf(action));
    await settle();
    expect(store().checkIns[`h1|${TODAY}`]).toBeUndefined();
  });

  it('on a day off the schedule, also logs a bonus that a re-tap undoes', async () => {
    resetStores(
      day({
        habits: [
          habit('h1', {
            anchor: { type: 'entry', id: 'e1' },
            schedules: [{ from: '2026-10-01', value: { kind: 'weekends' } }],
          }),
        ],
      }),
    );
    await openApp();
    fireEvent.click(checkOf('Mở sách, đọc 1 trang'));
    await settle();
    expect(checkOf('Mở sách, đọc 1 trang')).toHaveAttribute('aria-pressed', 'true');
    fireEvent.click(checkOf('Mở sách, đọc 1 trang'));
    await settle();
    expect(store().checkIns[`h1|${TODAY}`]).toBeUndefined();
  });

  it('a backfill answer after it takes "Hoàn tác" off the check-off toast (the snapshot is gone)', async () => {
    const doneDays = Array.from({ length: 19 }, (_, i) => done('h1', addDays('2026-10-01', i)));
    resetStores(day({ data: { checkIns: keyed(...doneDays) } }));
    await openApp();
    fireEvent.click(checkOf('Mở sách, đọc 1 trang'));
    await settle();
    expect(toast()?.actions?.map((a) => a.label)).toContain(copy.common.undo);

    fireEvent.click(screen.getAllByRole('button', { name: copy.today.backfillDone })[0] as HTMLElement);
    await settle();
    expect(useAppStore.getState().undo).toBeNull();
    expect(screen.queryByRole('button', { name: copy.common.undo })).toBeNull();
    expect(store().checkIns[`h1|${TODAY}`]?.status).toBe('done');
  });

  it('the amber block leaves the row once the check-off repairs the rhythm', async () => {
    resetStores(missedTwiceDay());
    await openApp();
    expect(screen.getByText(copy.habit.missedTwice.text)).toBeInTheDocument();
    fireEvent.click(checkOf('Mở sách, đọc 1 trang'));
    await settle(3100);
    expect(store().checkIns[`h1|${TODAY}`]?.status).toBe('done');
    expect(screen.queryByText(copy.habit.missedTwice.text)).toBeNull();
  });
});

describe('the wizard over Ngày', () => {
  it('Flow B from the entry sheet commits once, then plays and clears the insertion', async () => {
    resetStores(day());
    await openApp();
    await walkToTiny();
    fireEvent.change(screen.getByRole('textbox'), { target: { value: 'Viết 1 dòng' } });
    click(copy.common.next);
    await settle();
    expect(hashPath()).toBe('/new/anchor');
    click(copy.common.next);
    await settle();
    expect(hashPath()).toBe('/new/review');
    click(w.review.start);
    await settle();
    expect(hashPath()).toBe('/');
    expect(Object.keys(store().habits)).toHaveLength(2);
    expect(draft()).toBeNull();
    await settle(900);
    expect(useUIStore.getState().insertion).toBeNull();
  });

  it('after Đóng, back does not reopen the wizard', async () => {
    resetStores(day());
    await openApp();
    await walkToTiny();
    click(copy.common.close);
    await settle();
    expect(hashPath()).toBe('/');
    expect(toast()?.text).toBe(w.closed);
    act(() => window.history.back());
    await settle();
    expect(hashPath()).not.toMatch(/^\/new\//);
  });

  it('after Bắt đầu, back finds no wizard step and no entry sheet left behind', async () => {
    resetStores(day());
    await openApp();
    await walkToTiny();
    fireEvent.change(screen.getByRole('textbox'), { target: { value: 'Viết 1 dòng' } });
    click(copy.common.next);
    await settle();
    click(copy.common.next);
    await settle();
    click(w.review.start);
    await settle(900);
    expect(hashPath()).toBe('/');
    const seen: string[] = [];
    for (let i = 0; i < 4; i++) {
      act(() => window.history.back());
      await settle();
      seen.push(hashPath());
    }
    expect(seen).toEqual(['/', '/', '/', '/']);
  });

  it('Bắt đầu with a prep attached to an entry deleted since creates the habit, the prep as a task', async () => {
    const data = day();
    data.entries.e2 = { ...data.entries.e2!, archivedAt: '2026-10-22T00:10:00.000Z' };
    resetStores(data, {
      ...completeDraft,
      anchor: { type: 'entry', id: 'e3' },
      location: 'xe',
      laws: { easy: { prep: 'Để sổ trong túi', attachToEntryId: 'e2' } },
    });
    const thrown: unknown[] = [];
    const onError = (e: ErrorEvent) => {
      thrown.push(e.error);
      e.preventDefault();
    };
    window.addEventListener('error', onError);
    try {
      await openApp();
      click(copy.today.draftContinue);
      await settle();
      expect(hashPath()).toBe('/new/review');
      click(w.review.start);
      await settle();
    } finally {
      window.removeEventListener('error', onError);
    }
    expect(thrown).toEqual([]);
    const created = Object.values(store().habits).find((h) => h.id !== 'h1');
    expect(created?.laws.easy?.attachToEntryId).toBeUndefined();
    expect(created?.tasks.some((t) => t.text === 'Để sổ trong túi')).toBe(true);
  });

  it('Làm tiếp on a complete draft: "Quay lại sửa" and the header "Quay lại" go one step back', async () => {
    resetStores(day(), completeDraft);
    await openApp();
    click(copy.today.draftContinue);
    await settle();
    expect(hashPath()).toBe('/new/review');
    click(w.review.backToEdit);
    await settle();
    expect(hashPath()).toBe('/new/anchor');
    click(copy.common.back);
    await settle();
    expect(hashPath()).toBe('/new/tiny');
    expect(draft()).not.toBeNull();
  });

  it('a draft the user wrote into is not replaced without asking from the foot of Ngày', async () => {
    resetStores(day(), halfDraft);
    await openApp();
    expect(screen.getByText(copy.today.draftResume('Viết nhật ký 10 phút'))).toBeInTheDocument();
    click(copy.today.addHabit);
    await settle();
    expect(within(topDialog()).getByRole('button', { name: w.pendingDraft.resume })).toBeInTheDocument();
    fireEvent.click(within(topDialog()).getByRole('button', { name: w.pendingDraft.resume }));
    await settle();
    expect(hashPath()).toMatch(/^\/new\//);
    expect(draft()?.behavior).toBe('Viết nhật ký 10 phút');
  });

  it('nor from "Thêm thói quen sau việc này" on an entry sheet', async () => {
    resetStores(day(), halfDraft);
    await openApp('/entry/e2', 1);
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.today.entry.addHabit }));
    await settle();
    expect(within(topDialog()).getByRole('button', { name: w.pendingDraft.startOver })).toBeInTheDocument();
    expect(draft()?.behavior).toBe('Viết nhật ký 10 phút');
  });
});

describe('re-anchoring ("Đổi việc gắn vào")', () => {
  it('from the amber block on the timeline: Quay lại lands on the habit sheet, then back closes it', async () => {
    resetStores(missedTwiceDay());
    await openApp();
    fireEvent.click(screen.getAllByRole('button', { name: copy.habit.missedTwice.reanchor })[0] as HTMLElement);
    await settle();
    expect(hashPath()).toBe('/new/anchor');
    expect(draft()?.mode).toBe('reanchor');
    click(copy.common.back);
    await settle();
    expect(hashPath()).toBe('/habit/h1');
    expect(draft()).toBeNull();
    expect(document.querySelector('dialog[open]')).not.toBeNull();
    act(() => window.history.back());
    await settle();
    expect(hashPath()).toBe('/');
  });

  it('from the habit sheet: picking Ăn sáng and Tiếp re-anchors and returns to the sheet', async () => {
    resetStores(day());
    await openApp();
    fireEvent.click(screen.getByRole('button', { name: 'Sau khi pha cà phê: Mở sách, đọc 1 trang' }));
    await settle();
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.habit.actions.reanchor }));
    await settle();
    expect(hashPath()).toBe('/new/anchor');
    fireEvent.click(screen.getByRole('radio', { name: /Ăn sáng/ }));
    click(copy.common.next);
    await settle();
    expect(store().habits.h1?.anchor).toEqual({ type: 'entry', id: 'e2' });
    expect(hashPath()).toBe('/habit/h1');
    expect(draft()).toBeNull();
  });

  it('re-picking its own anchor keeps a habit\'s own time', async () => {
    resetStores(day({ habits: [habit('h1', { anchor: { type: 'entry', id: 'e1' }, timeMin: 425 })] }));
    await openApp('/habit/h1', 1);
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.habit.actions.reanchor }));
    await settle();
    click(copy.common.next);
    await settle();
    expect(store().habits.h1?.timeMin).toBe(425);
  });

  it('gives a saved "Bạn đang thêm dở" draft back when it ends with Quay lại', async () => {
    resetStores(day(), halfDraft);
    await openApp();
    fireEvent.click(screen.getByRole('button', { name: 'Sau khi pha cà phê: Mở sách, đọc 1 trang' }));
    await settle();
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.habit.actions.reanchor }));
    await settle();
    click(copy.common.back);
    await settle();
    act(() => window.history.back());
    await settle();
    expect(hashPath()).toBe('/');
    expect(draft()).toEqual(halfDraft);
    expect(screen.getByText(copy.today.draftResume('Viết nhật ký 10 phút'))).toBeInTheDocument();
  });

  it('and when it ends with Đóng', async () => {
    resetStores(day(), halfDraft);
    await openApp('/habit/h1', 1);
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.habit.actions.reanchor }));
    await settle();
    click(copy.common.close);
    await settle(60);
    expect(draft()?.behavior).toBe('Viết nhật ký 10 phút');
  });

  it('a re-anchor draft left from a closed session is not shown as a habit being added', async () => {
    resetStores(day(), {
      ...completeDraft,
      mode: 'reanchor',
      reanchorHabitId: 'h1',
      anchor: { type: 'entry', id: 'e1' },
      behavior: 'Đọc sách 20 phút',
      twoMinute: 'Mở sách, đọc 1 trang',
    });
    await openApp();
    expect(screen.queryByText(copy.today.draftResume('Mở sách, đọc 1 trang'))).toBeNull();
  });
});

describe('a prep line whose entry is deleted', () => {
  it('moves with the delete, and every lever of the habit still saves', async () => {
    resetStores(
      day({
        habits: [
          habit('h1', {
            anchor: { type: 'entry', id: 'e3' },
            laws: { easy: { prep: 'Để chìa khóa xe cạnh cửa', attachToEntryId: 'e2' } },
          }),
        ],
      }),
    );
    await openApp();
    // "Ăn sáng" carries only the prep, so it is deleted without the re-anchor dialog.
    fireEvent.click(screen.getByRole('button', { name: /^07:15, Ăn sáng/ }));
    await settle();
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.today.entry.remove }));
    await settle();
    expect(store().entries.e2?.archivedAt).toBeDefined();
    // It now hangs off the entry before the deleted one.
    expect(store().habits.h1?.laws.easy?.attachToEntryId).toBe('e1');

    fireEvent.click(screen.getByRole('button', { name: 'Sau khi chạy xe đi làm: Mở sách, đọc 1 trang' }));
    await settle();
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.habit.levers.addFor('thỏa mãn') }));
    await settle();
    fireEvent.change(within(topDialog()).getByRole('textbox', { name: copy.habit.levers.satisfyingField }), {
      target: { value: 'Gạch chân câu thích nhất' },
    });
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.common.save }));
    await settle();
    expect(store().habits.h1?.laws.satisfying?.reward).toBe('Gạch chân câu thích nhất');
  });
});
