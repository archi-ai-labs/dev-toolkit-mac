// Regression tests for the wizard's history, its draft slot and the commit fallbacks, through real
// hash routing (window.history), the way the app runs.
import { act, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { useState } from 'react';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { Route, Router, Switch } from 'wouter';
import { useHashLocation } from 'wouter/use-hash-location';
import { vi as copy } from '../../copy/vi';
import { appData, byId, entry, habit, identity } from '../../domain/__fixtures__/builders';
import type { AppData, FourLaws, HabitDraft } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { useAppStore } from '../../store/appStore';
import { useDraftStore } from '../../store/draftStore';
import { useUIStore } from '../../store/uiStore';
import { ConfirmHost } from '../../ui/Overlay';
import { LeversFields } from './LeversFields';
import { useResumeDraft, useStartHabit, useStartReanchor } from './start';
import { Wizard } from './Wizard';

const w = copy.wizard;
const EARLY = new Date(2026, 9, 22, 6, 0); // Thursday, before every anchor of the day

function day(over: Partial<AppData> = {}): AppData {
  const base = appData();
  return appData({
    identities: byId(identity('i1', { statement: 'đọc sách' })),
    entries: byId(
      entry('wake', { role: 'wake', label: 'Thức dậy', timeMin: 390, order: 1000 }),
      entry('e1', { label: 'Pha cà phê', timeMin: 420, location: 'bếp', order: 2000, rating: '=' }),
      entry('e2', { label: 'Ăn sáng', timeMin: 435, location: 'bàn ăn', order: 3000, rating: '+' }),
      entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1380, order: 1_000_000 }),
    ),
    habits: byId(habit('h1', { anchor: { type: 'entry', id: 'e1' }, location: 'bếp' })),
    progress: { ...base.progress, onboardingStep: 'done', ratedAt: '2026-10-01T00:00:00.000Z' },
    ...over,
  });
}

function draftOf(over: Partial<HabitDraft> = {}): HabitDraft {
  return {
    mode: 'create',
    identity: { existingId: 'i1' },
    behavior: 'Viết nhật ký 10 phút',
    schedule: { kind: 'daily' },
    twoMinute: 'Viết 1 dòng',
    anchor: { type: 'entry', id: 'e2' },
    location: 'bàn ăn',
    laws: {},
    dismissed: [],
    startedAt: '2026-10-22T00:00:00.000Z',
    ...over,
  };
}

/** Half written: only the behavior. */
const half = (): HabitDraft => draftOf({ twoMinute: undefined, anchor: undefined, location: undefined });

/** The entry points as buttons, the wizard route and the confirm host, on real hash routing. */
function Shell() {
  const start = useStartHabit();
  const resume = useResumeDraft();
  const reanchor = useStartReanchor();
  return (
    <>
      <button type="button" onClick={() => start({})}>
        start
      </button>
      <button type="button" onClick={() => start({ anchor: { type: 'entry', id: 'e2' } })}>
        start-e2
      </button>
      <button type="button" onClick={resume}>
        resume
      </button>
      <button type="button" onClick={() => reanchor('h1')}>
        reanchor
      </button>
      <Switch>
        <Route path="/new/:step">{(p: { step: string }) => <Wizard step={p.step} />}</Route>
      </Switch>
      <ConfirmHost />
    </>
  );
}

/** `stack` is the history below the current entry: each path is pushed with the next depth. */
function setup(opts: { data?: AppData; draft?: HabitDraft | null; stack?: string[] } = {}) {
  useAppStore.setState({ status: 'ready', profile: 'real', data: opts.data ?? day(), undo: null, saveState: 'idle' });
  useDraftStore.setState({ draft: opts.draft ?? null, stash: null });
  const [first = '/', ...rest] = opts.stack ?? ['/'];
  window.history.replaceState({ nepDepth: 0 }, '', `#${first}`);
  rest.forEach((p, i) => window.history.pushState({ nepDepth: i + 1 }, '', `#${p}`));
  render(
    <Router hook={useHashLocation}>
      <Shell />
    </Router>,
  );
}

const hash = () => '/' + window.location.hash.replace(/^#?\/?/, '');
const depth = () => (window.history.state as { nepDepth?: number } | null)?.nepDepth;
const store = () => useAppStore.getState().data;
const draft = () => useDraftStore.getState().draft;
const click = (name: string | RegExp) => userEvent.click(screen.getByRole('button', { name }));

/** jsdom queues popstate/hashchange: let a history move land. */
async function settle() {
  await act(async () => {
    await new Promise((r) => setTimeout(r, 30));
  });
}
async function historyBack() {
  act(() => window.history.back());
  await settle();
}

beforeEach(() => {
  setFixedNow(EARLY);
  useUIStore.setState({ toast: null, insertion: null, confirm: null });
});
afterEach(() => setFixedNow(null));

describe('leaving the wizard takes its steps out of history', () => {
  it('Đóng lands on Ngày, keeps the draft, and back does not reopen a step', async () => {
    setup({ stack: ['/', '/entry/e2'] });
    await click('start-e2');
    expect(hash()).toBe('/new/behavior');
    expect(window.history.state).toMatchObject({ nepDepth: 2, wizardBase: 1 });
    await userEvent.type(screen.getByRole('textbox'), 'Viết nhật ký 10 phút');
    await click(copy.common.next);
    expect(hash()).toBe('/new/tiny');
    expect(window.history.state).toMatchObject({ nepDepth: 3, wizardBase: 1 });

    await click(copy.common.close);
    await settle();
    expect(hash()).toBe('/');
    expect(depth()).toBe(1);
    expect(useUIStore.getState().toast?.text).toBe(w.closed);
    expect(draft()?.behavior).toBe('Viết nhật ký 10 phút');

    await historyBack();
    expect(hash()).toBe('/');
    expect(depth()).toBe(0);
  });

  it('Bắt đầu lands on Ngày once, with the insertion, and nothing of the wizard stays behind', async () => {
    setup({ draft: draftOf(), stack: ['/', '/entry/e2'] });
    await click('resume');
    expect(hash()).toBe('/new/review');
    await click(w.review.start);
    await settle();
    expect(hash()).toBe('/');
    expect(depth()).toBe(1);
    expect(Object.keys(store().habits)).toHaveLength(2);
    expect(draft()).toBeNull();
    expect(useUIStore.getState().insertion).not.toBeNull();

    await historyBack();
    expect(hash()).toBe('/');
    expect(depth()).toBe(0);
  });

  it('a deep-linked step (no wizard base) still closes with a replace', async () => {
    setup({ draft: draftOf(), stack: ['/new/tiny'] });
    await click(copy.common.close);
    await settle();
    expect(hash()).toBe('/');
    expect(depth()).toBe(0);
    expect(draft()?.behavior).toBe('Viết nhật ký 10 phút');
  });

  it('a guard that moves to another step keeps the way out', async () => {
    // The identity step is not shown with one identity: the guard replaces it with the first step.
    setup({ draft: half(), stack: ['/'] });
    act(() => window.history.pushState({ nepDepth: 1, wizardBase: 0 }, '', '#/new/identity'));
    act(() => window.dispatchEvent(new HashChangeEvent('hashchange')));
    await settle();
    expect(hash()).toBe('/new/behavior');
    expect(window.history.state).toMatchObject({ nepDepth: 1, wizardBase: 0 });
  });
});

describe('Làm tiếp', () => {
  it('opens a complete draft on review with every earlier step behind it', async () => {
    setup({ draft: draftOf() });
    await click('resume');
    expect(hash()).toBe('/new/review');
    expect(window.history.state).toMatchObject({ nepDepth: 4, wizardBase: 0 });

    await click(w.review.backToEdit);
    await settle();
    expect(hash()).toBe('/new/anchor');
    await click(copy.common.back);
    await settle();
    expect(hash()).toBe('/new/tiny');
    await historyBack();
    expect(hash()).toBe('/new/behavior');
    expect(draft()).not.toBeNull();
  });

  it('stops at the first step that still misses something', async () => {
    setup({ draft: half() });
    await click('resume');
    expect(hash()).toBe('/new/tiny');
    await click(copy.common.back);
    await settle();
    expect(hash()).toBe('/new/behavior');
  });
});

describe('a draft in progress is never replaced silently', () => {
  it('asks first; "Làm tiếp" resumes the old draft, "Bỏ, thêm thói quen mới" starts over', async () => {
    setup({ draft: half() });
    await click('start-e2');
    const dialog = screen.getByRole('dialog', { name: w.pendingDraft.title('Viết nhật ký 10 phút') });
    expect(hash()).toBe('/');
    expect(draft()?.behavior).toBe('Viết nhật ký 10 phút');

    await userEvent.click(within(dialog).getByRole('button', { name: w.pendingDraft.resume }));
    expect(hash()).toBe('/new/tiny');
    expect(draft()?.behavior).toBe('Viết nhật ký 10 phút');

    await click('start-e2');
    await userEvent.click(
      within(screen.getByRole('dialog', { name: w.pendingDraft.title('Viết nhật ký 10 phút') })).getByRole('button', {
        name: w.pendingDraft.startOver,
      }),
    );
    expect(hash()).toBe('/new/behavior');
    expect(draft()).toMatchObject({ anchor: { type: 'entry', id: 'e2' } });
    expect(draft()?.behavior).toBeUndefined();
  });

  it('a draft with nothing written yet is simply replaced', async () => {
    setup({ draft: draftOf({ behavior: undefined, twoMinute: undefined, anchor: { type: 'entry', id: 'e1' } }) });
    await click('start-e2');
    expect(screen.queryByRole('dialog')).not.toBeInTheDocument();
    expect(hash()).toBe('/new/behavior');
    expect(draft()?.anchor).toEqual({ type: 'entry', id: 'e2' });
  });
});

describe('re-anchoring beside a draft in progress', () => {
  it('Quay lại lands on the sheet and gives the create draft back', async () => {
    setup({ draft: half(), stack: ['/', '/habit/h1'] });
    await click('reanchor');
    expect(hash()).toBe('/new/anchor');
    expect(window.history.state).toMatchObject({ nepDepth: 2, wizardBase: 1 });
    expect(draft()?.mode).toBe('reanchor');

    await click(copy.common.back);
    await settle();
    expect(hash()).toBe('/habit/h1');
    expect(depth()).toBe(1);
    expect(draft()).toEqual(half());
  });

  it('Tiếp re-anchors, lands on the sheet, and gives the create draft back', async () => {
    setup({ draft: half(), stack: ['/', '/habit/h1'] });
    await click('reanchor');
    await userEvent.click(screen.getByRole('radio', { name: '07:15 Ăn sáng' }));
    await click(copy.common.next);
    await settle();
    expect(store().habits.h1?.anchor).toEqual({ type: 'entry', id: 'e2' });
    expect(hash()).toBe('/habit/h1');
    expect(depth()).toBe(1);
    expect(draft()).toEqual(half());
    await historyBack();
    expect(hash()).toBe('/');
  });
});

describe('Bắt đầu never fails silently', () => {
  it('a prep attached to an entry deleted since becomes a one-time task', async () => {
    const data = day();
    data.entries.e1 = { ...data.entries.e1!, archivedAt: '2026-10-22T00:10:00.000Z' };
    data.habits = {};
    const prep = { easy: { prep: 'Để sẵn sổ trên bàn', attachToEntryId: 'e1' } };
    setup({ data, draft: draftOf({ laws: prep }) });
    await click('resume');
    expect(hash()).toBe('/new/review');
    await click(w.review.start);
    await settle();
    const created = Object.values(store().habits);
    expect(created).toHaveLength(1);
    expect(created[0]?.laws.easy?.attachToEntryId).toBeUndefined();
    expect(created[0]?.tasks.map((t) => t.text)).toEqual(['Để sẵn sổ trên bàn']);
    expect(hash()).toBe('/');
  });

  it('any other refusal says so and keeps the draft on review', async () => {
    // A time outside the day passes the steps' checks but not the commit.
    setup({ draft: draftOf({ timeMin: 5000 }) });
    await click('resume');
    await click(w.review.start);
    await settle();
    expect(useUIStore.getState().toast?.text).toBe(w.commitFailed);
    expect(Object.keys(store().habits)).toHaveLength(1);
    expect(hash()).toBe('/new/review');
    expect(draft()?.timeMin).toBe(5000);
  });
});

describe('focus after an interruption is answered', () => {
  it('"Giữ nguyên" returns focus to the field the warning was about', async () => {
    setup({ draft: draftOf({ twoMinute: 'Đọc 10 trang sách thật chậm rãi' }), stack: ['/'] });
    act(() => window.history.pushState({ nepDepth: 1 }, '', '#/new/tiny'));
    act(() => window.dispatchEvent(new HashChangeEvent('hashchange')));
    await settle();
    await click(copy.common.next);
    expect(screen.getByText(w.tiny.warning)).toBeInTheDocument();
    await click(copy.common.keep);
    expect(screen.queryByText(w.tiny.warning)).not.toBeInTheDocument();
    expect(screen.getByRole('textbox', { name: w.tiny.title })).toHaveFocus();
  });
});

describe('LeversFields with a prep on a deleted entry', () => {
  function Levers({ initial }: { initial: FourLaws }) {
    const [laws, setLaws] = useState<FourLaws>(initial);
    return (
      <>
        <LeversFields value={laws} onChange={setLaws} anchorEntryId="e2" />
        <output data-testid="laws">{JSON.stringify(laws)}</output>
      </>
    );
  }

  it('neither offers nor keeps it', async () => {
    const data = day();
    data.entries.e1 = { ...data.entries.e1!, archivedAt: '2026-10-22T00:10:00.000Z' };
    useAppStore.setState({ status: 'ready', data });
    render(<Levers initial={{ easy: { prep: 'Kẹp bút', attachToEntryId: 'e1' } }} />);
    const select = screen.getByRole('combobox', { name: w.levers.easy.attachLabel });
    expect(select).toHaveValue('');
    expect(within(select).getAllByRole('option').map((o) => o.textContent)).toEqual([
      w.levers.easy.attachNone,
      '06:30 Thức dậy',
    ]);
    await userEvent.type(screen.getByRole('textbox', { name: w.levers.motive.name }), 'thư thả');
    const laws = JSON.parse(screen.getByTestId('laws').textContent ?? '{}') as FourLaws;
    expect(laws).toEqual({ easy: { prep: 'Kẹp bút' }, motive: 'thư thả' });
  });
});
