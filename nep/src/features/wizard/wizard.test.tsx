import { render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { useState } from 'react';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { Route, Router, Switch } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { vi as copy } from '../../copy/vi';
import { appData, byId, done, entry, habit, identity, keyed, plan } from '../../domain/__fixtures__/builders';
import { addDays } from '../../domain/time';
import type { AppData, BreakPlan, FourLaws, HabitDraft } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { useAppStore } from '../../store/appStore';
import { useDraftStore } from '../../store/draftStore';
import { useUIStore } from '../../store/uiStore';
import { useStartReplacement } from '../break/start';
import { LeversFields } from './LeversFields';
import { useStartHabit, useStartReanchor } from './start';
import { Wizard } from './Wizard';

const w = copy.wizard;
const TODAY = '2026-10-22'; // a Thursday
const EARLY = new Date(2026, 9, 22, 6, 0);

function day(over: Partial<AppData> = {}): AppData {
  const base = appData();
  return appData({
    identities: byId(identity('i1', { statement: 'đọc sách' })),
    entries: byId(
      entry('wake', { role: 'wake', label: 'Thức dậy', timeMin: 390, order: 1000 }),
      entry('alarm', { label: 'Chuông báo thức reo', kind: 'event', timeMin: 395, location: 'phòng ngủ', order: 1500 }),
      entry('e1', { label: 'Pha cà phê', timeMin: 420, location: 'bếp', order: 2000, rating: '=' }),
      entry('e2', { label: 'Ăn sáng', timeMin: 435, location: 'bàn ăn', order: 3000, rating: '+' }),
      entry('commute', { label: 'Chạy xe đi làm', timeMin: 465, schedule: { kind: 'weekdays' }, order: 4000 }),
      entry('vague', { label: 'Giờ làm việc', timeMin: 540, location: 'văn phòng', schedule: { kind: 'weekdays' }, order: 5000 }),
      entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1380, order: 1_000_000 }),
    ),
    progress: { ...base.progress, onboardingStep: 'done', ratedAt: '2026-10-01T00:00:00.000Z' },
    ...over,
  });
}

/** A start button that runs the real entry hooks, plus the wizard route. */
function Harness(props: {
  init?: Parameters<ReturnType<typeof useStartHabit>>[0];
  reanchor?: string;
  replacement?: string;
}) {
  const start = useStartHabit();
  const reanchor = useStartReanchor();
  const replace = useStartReplacement();
  const [n, setN] = useState(0);
  return (
    <>
      <button
        type="button"
        onClick={() => {
          setN(n + 1);
          if (props.reanchor) reanchor(props.reanchor);
          else if (props.replacement) replace(props.replacement);
          else start(props.init ?? {});
        }}
      >
        start
      </button>
      <Switch>
        <Route path="/new/:step">{(p: { step: string }) => <Wizard step={p.step} />}</Route>
      </Switch>
    </>
  );
}

function setup(opts: { data?: AppData; path?: string; draft?: HabitDraft | null } & Parameters<typeof Harness>[0] = {}) {
  useAppStore.setState({ status: 'ready', profile: 'real', data: opts.data ?? day(), undo: null, saveState: 'idle' });
  useDraftStore.setState({ draft: opts.draft ?? null });
  const location = memoryLocation({ path: opts.path ?? '/', record: true });
  render(
    <Router hook={location.hook}>
      <Harness init={opts.init} reanchor={opts.reanchor} replacement={opts.replacement} />
    </Router>,
  );
  return location;
}

const store = () => useAppStore.getState().data;
const draft = () => useDraftStore.getState().draft;
const at = (location: ReturnType<typeof setup>) => location.history?.at(-1);
const next = () => userEvent.click(screen.getByRole('button', { name: copy.common.next }));
const start = () => userEvent.click(screen.getByRole('button', { name: 'start' }));

function createDraft(over: Partial<HabitDraft> = {}): HabitDraft {
  return {
    mode: 'create',
    identity: { existingId: 'i1' },
    behavior: 'Đọc sách 20 phút',
    schedule: { kind: 'daily' },
    twoMinute: 'Mở sách, đọc 1 trang',
    laws: {},
    dismissed: [],
    startedAt: '2026-10-22T00:00:00.000Z',
    ...over,
  };
}

beforeEach(() => {
  setFixedNow(EARLY);
  useUIStore.setState({ toast: null, insertion: null });
});
afterEach(() => setFixedNow(null));

describe('Flow B: add a habit after an entry', () => {
  it('takes the 7-tap path and plays the insertion', async () => {
    const location = setup({ path: '/entry/e1', init: { anchor: { type: 'entry', id: 'e1' } } });
    await start(); // tap 2 on the entry sheet

    expect(at(location)).toBe('/new/behavior');
    expect(screen.getByRole('progressbar', { name: 'Bước 1 trên 4' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { level: 1, name: 'Một người đọc sách sẽ làm gì?' })).toHaveFocus();
    expect(screen.getByRole('radio', { name: copy.common.schedule.daily })).toHaveAttribute('aria-checked', 'true');
    await userEvent.type(screen.getByRole('textbox', { name: 'Một người đọc sách sẽ làm gì?' }), 'Đọc sách 20 phút');
    expect(screen.getByText('Tôi là người đọc sách. Đọc sách 20 phút.')).toBeInTheDocument();
    await next(); // tap 3

    expect(at(location)).toBe('/new/tiny');
    await userEvent.click(screen.getByRole('button', { name: 'Mở sách, đọc 1 trang' })); // tap 4
    await next(); // tap 5

    expect(at(location)).toBe('/new/anchor');
    expect(screen.getByText('Gắn sau: Pha cà phê, khoảng 07:00')).toBeInTheDocument();
    expect(screen.getByText('Sau khi pha cà phê, tôi sẽ mở sách, đọc 1 trang ở bếp.')).toBeInTheDocument();
    expect(screen.getByRole('textbox', { name: w.anchor.locationLabel })).toHaveValue('bếp');
    await next(); // tap 6

    expect(at(location)).toBe('/new/review');
    expect(screen.getByText(w.review.votesFor('đọc sách'))).toBeInTheDocument();
    expect(screen.getByText('Hằng ngày, bắt đầu từ hôm nay.')).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: w.review.start })); // tap 7

    const created = Object.values(store().habits);
    expect(created).toHaveLength(1);
    expect(created[0]).toMatchObject({
      anchor: { type: 'entry', id: 'e1' },
      behavior: 'Đọc sách 20 phút',
      location: 'bếp',
      startDate: TODAY,
      levels: [{ from: TODAY, text: 'Mở sách, đọc 1 trang', reason: 'start' }],
    });
    expect(draft()).toBeNull();
    expect(useUIStore.getState().insertion).toEqual({ habitId: created[0]?.id });
    expect(at(location)).toBe('/');
  });

  it('starts tomorrow when the anchor has already passed today', async () => {
    setFixedNow(new Date(2026, 9, 22, 8, 0));
    const location = setup({ path: '/new/review', draft: createDraft({ anchor: { type: 'entry', id: 'e1' }, location: 'bếp' }) });
    expect(at(location)).toBe('/new/review');
    expect(screen.getByText('Hằng ngày, bắt đầu từ ngày mai, vì hôm nay đã qua giờ pha cà phê.')).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: w.review.start }));
    expect(Object.values(store().habits)[0]?.startDate).toBe(addDays(TODAY, 1));
  });

  it('shows the pacing note while the newest habit is under a week old', () => {
    const data = day({ habits: byId(habit('h1', { anchor: { type: 'entry', id: 'e2' }, startDate: addDays(TODAY, -3) })) });
    setup({ data, path: '/new/review', draft: createDraft({ anchor: { type: 'entry', id: 'e1' }, location: 'bếp' }) });
    expect(screen.getByText(w.review.pacingDaysAgo)).toBeInTheDocument();
  });
});

describe('wizard guards', () => {
  it('sends a missing draft home', () => {
    const location = setup({ path: '/new/behavior' });
    expect(at(location)).toBe('/');
  });

  it('asks for the ratings first', () => {
    const data = day();
    const location = setup({
      data: { ...data, progress: { ...data.progress, ratedAt: undefined } },
      path: '/new/behavior',
      draft: createDraft(),
    });
    expect(at(location)).toBe('/edit-day/rate');
  });

  it('sends a day with only the bookends to Sửa ngày, with a toast, and keeps the draft', () => {
    const data = day();
    const bookends = Object.fromEntries(Object.entries(data.entries).filter(([, e]) => e.role));
    const location = setup({ data: { ...data, entries: bookends }, path: '/new/behavior', draft: createDraft() });
    expect(at(location)).toBe('/edit-day');
    expect(useUIStore.getState().toast?.text).toBe(w.emptyDay);
    expect(draft()).not.toBeNull();
  });

  it('the start hook applies the same day and rating guards', async () => {
    const data = day();
    const location = setup({ data: { ...data, progress: { ...data.progress, ratedAt: undefined } } });
    await start();
    expect(at(location)).toBe('/edit-day/rate');
    expect(draft()).toBeNull();
  });

  it('moves a step that is not shown to the first shown step', () => {
    const location = setup({ path: '/new/identity', draft: createDraft() });
    expect(at(location)).toBe('/new/behavior');
  });
});

describe('frame', () => {
  it('Đóng keeps the draft and says where to resume', async () => {
    const location = setup({ path: '/new/tiny', draft: createDraft() });
    await userEvent.click(screen.getByRole('button', { name: copy.common.close }));
    expect(at(location)).toBe('/');
    expect(draft()).not.toBeNull();
    expect(useUIStore.getState().toast?.text).toBe(w.closed);
  });

  it('a disabled primary says what is missing and stays put', async () => {
    const location = setup({ path: '/new/behavior', draft: createDraft({ behavior: undefined }) });
    const button = screen.getByRole('button', { name: copy.common.next });
    expect(button).toHaveAttribute('aria-disabled', 'true');
    await next();
    expect(screen.getByRole('alert')).toHaveTextContent(w.missing.behavior);
    expect(at(location)).toBe('/new/behavior');
  });

  it('interrupts once for an outcome, then Tiếp keeps it', async () => {
    const location = setup({ path: '/new/behavior', draft: createDraft({ behavior: 'Giảm 5 kg' }) });
    await next();
    expect(screen.getByText(w.behavior.outcomeWarning)).toBeInTheDocument();
    expect(at(location)).toBe('/new/behavior');
    await next();
    expect(at(location)).toBe('/new/tiny');
    expect(draft()?.dismissed).toContain('outcome');
  });
  it('a Tiếp tap that leaves the field shows the warning instead of keeping it', async () => {
    const location = setup({ path: '/new/tiny', draft: createDraft({ twoMinute: undefined }) });
    await userEvent.type(screen.getByRole('textbox', { name: w.tiny.title }), 'Đọc 10 trang');
    await next();
    expect(screen.getByText(w.tiny.warning)).toBeInTheDocument();
    expect(at(location)).toBe('/new/tiny');
    await userEvent.click(screen.getByRole('button', { name: w.tiny.shrink }));
    expect(screen.getByRole('textbox', { name: w.tiny.title })).toHaveFocus();
    await userEvent.keyboard('Mở sách');
    await next();
    expect(at(location)).toBe('/new/anchor');
    expect(draft()?.twoMinute).toBe('Mở sách');
  });
});

describe('W-identity', () => {
  it('preselects the newest identity and reveals the input for another one', async () => {
    const data = day({
      identities: byId(
        identity('i1', { statement: 'đọc sách', createdAt: '2026-01-01T00:00:00.000Z' }),
        identity('i2', { statement: 'giữ sức khỏe', order: 2, createdAt: '2026-02-01T00:00:00.000Z' }),
      ),
    });
    const location = setup({ data });
    await start();
    expect(at(location)).toBe('/new/identity');
    expect(screen.getByRole('progressbar', { name: 'Bước 1 trên 5' })).toBeInTheDocument();
    expect(screen.getByRole('radio', { name: 'Tôi là người giữ sức khỏe' })).toBeChecked();

    await userEvent.click(screen.getByRole('radio', { name: w.identity.other }));
    const input = screen.getByRole('textbox', { name: copy.common.identityPrefix });
    expect(input).toHaveFocus();
    await userEvent.type(input, 'Tôi là người chạy bộ');
    await next();
    expect(draft()?.identity).toEqual({ statement: 'chạy bộ' });
    expect(at(location)).toBe('/new/behavior');
    expect(screen.getByRole('heading', { level: 1, name: 'Một người chạy bộ sẽ làm gì?' })).toBeInTheDocument();
  });
});

describe('W-anchor', () => {
  it('lists the best three, the rest of the day in order, and unavailable rows with their reason', async () => {
    setup({ path: '/new/anchor', draft: createDraft() });
    const best = screen.getByRole('group', { name: w.anchor.best });
    expect(within(best).getAllByRole('radio')).toHaveLength(3);
    const others = screen.getByRole('group', { name: w.anchor.others });
    expect(within(others).getByRole('radio', { name: '07:45 Chạy xe đi làm' })).toBeInTheDocument();
    expect(within(others).getAllByText('Không có vào thứ Bảy và Chủ nhật')).toHaveLength(2);

    const sleep = within(others).getByRole('button', { name: /Đi ngủ/ });
    expect(sleep).toHaveAttribute('aria-expanded', 'false');
    await userEvent.click(sleep);
    expect(sleep).toHaveAttribute('aria-expanded', 'true');
    expect(within(others).getByText(w.anchor.afterSleep)).toBeVisible();
  });

  it('asks for a choice and a place before Tiếp', async () => {
    const location = setup({ path: '/new/anchor', draft: createDraft() });
    await next();
    expect(screen.getByRole('alert')).toHaveTextContent(w.missing.anchor);
    await userEvent.click(screen.getByRole('radio', { name: '07:15 Ăn sáng' }));
    expect(screen.getByRole('textbox', { name: w.anchor.locationLabel })).toHaveValue('bàn ăn');
    await userEvent.clear(screen.getByRole('textbox', { name: w.anchor.locationLabel }));
    await next();
    expect(screen.getByRole('alert')).toHaveTextContent(w.missing.location);
    expect(at(location)).toBe('/new/anchor');
  });

  it('builds the event sentence', () => {
    setup({ path: '/new/anchor', draft: createDraft({ anchor: { type: 'entry', id: 'alarm' }, location: 'phòng ngủ' }) });
    expect(screen.getByText('Khi chuông báo thức reo, tôi sẽ mở sách, đọc 1 trang ở phòng ngủ.')).toBeInTheDocument();
  });

  it('warns about a vague anchor with a keep option', async () => {
    setup({
      path: '/new/anchor',
      draft: createDraft({ anchor: { type: 'entry', id: 'vague' }, schedule: { kind: 'weekdays' }, location: 'văn phòng' }),
    });
    expect(screen.getByText(w.anchor.vague('Giờ làm việc'), { selector: 'p:not([role])' })).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: w.anchor.keepChoice }));
    expect(draft()?.dismissed).toContain('vagueAnchor');
    expect(screen.queryByRole('button', { name: w.anchor.keepChoice })).not.toBeInTheDocument();
    // The answer took its button away; focus waits on the collapsed choice.
    expect(screen.getByRole('button', { name: w.anchor.change })).toHaveFocus();
  });

  it('offers the anchor days, another anchor or keeping a frequency gap, one prompt at a time', async () => {
    setup({ path: '/new/anchor', draft: createDraft() });
    await userEvent.click(screen.getByRole('radio', { name: '07:45 Chạy xe đi làm' }));
    const prompt = w.anchor.frequencyGap('thứ Bảy và Chủ nhật');
    expect(screen.getByText(prompt, { selector: 'p:not([role])' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: w.anchor.onlyOn('ngày làm việc') })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: w.anchor.pickOther })).toBeInTheDocument();
    expect(screen.getAllByRole('button', { name: w.anchor.keepChoice })).toHaveLength(1);

    await userEvent.click(screen.getByRole('button', { name: w.anchor.onlyOn('ngày làm việc') }));
    expect(draft()?.schedule).toEqual({ kind: 'weekdays' });
    expect(screen.queryByText(prompt, { selector: 'p:not([role])' })).not.toBeInTheDocument();
    expect(screen.getByRole('radio', { name: '07:45 Chạy xe đi làm' })).toHaveFocus();
  });

  it('offers to chain after a consistent habit already on the anchor', async () => {
    const days = Array.from({ length: 14 }, (_, i) => addDays(TODAY, -(i + 1)));
    const data = day({
      habits: byId(habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: addDays(TODAY, -30) })),
      checkIns: keyed(...days.map((d) => done('h1', d))),
    });
    setup({ data, path: '/new/anchor', draft: createDraft({ anchor: { type: 'entry', id: 'e1' }, location: 'bếp' }) });
    await userEvent.click(screen.getByRole('button', { name: 'Gắn sau “Mở sách, đọc 1 trang”' }));
    expect(draft()?.anchor).toEqual({ type: 'habit', id: 'h1' });
    expect(screen.getByText('Sau khi mở sách, đọc 1 trang, tôi sẽ mở sách, đọc 1 trang ở bàn ăn.')).toBeInTheDocument();
  });

  it('describes a young habit that cannot carry an anchor yet by its age, not by misses it never had', async () => {
    const days = [1, 2, 3].map((i) => addDays(TODAY, -i));
    const data = day({
      habits: byId(habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: addDays(TODAY, -3) })),
      checkIns: keyed(...days.map((d) => done('h1', d))),
    });
    setup({ data, path: '/new/anchor', draft: createDraft() });
    await userEvent.click(screen.getByRole('button', { name: /Mở sách, đọc 1 trang/ }));
    expect(screen.getByText(/“Mở sách, đọc 1 trang” mới có 3 lần theo lịch\./)).toBeVisible();
    expect(screen.queryByText(/trong 14 lần gần nhất/)).toBeNull();
  });

  it('re-ranks after "Thường vội"', async () => {
    setup({ path: '/new/anchor', draft: createDraft({ anchor: { type: 'entry', id: 'e1' }, location: 'bếp' }) });
    await userEvent.click(screen.getByRole('radio', { name: w.anchor.spareRushed }));
    expect(draft()?.anchorRushed).toBe(true);
    expect(screen.getByRole('group', { name: w.anchor.bestRushed })).toBeInTheDocument();
  });

  it('re-anchors a habit and returns to its sheet', async () => {
    const data = day({ habits: byId(habit('h1', { anchor: { type: 'entry', id: 'e1' }, location: 'bếp' })) });
    const location = setup({ data, reanchor: 'h1' });
    await start();
    expect(location.history).toEqual(['/', '/habit/h1', '/new/anchor']);
    expect(screen.queryByRole('progressbar')).not.toBeInTheDocument();
    expect(screen.getByRole('radio', { name: '07:00 Pha cà phê' })).toBeChecked();

    await userEvent.click(screen.getByRole('radio', { name: '07:15 Ăn sáng' }));
    await next();
    expect(store().habits.h1).toMatchObject({ anchor: { type: 'entry', id: 'e2' }, location: 'bàn ăn' });
    expect(draft()).toBeNull();
    expect(at(location)).toBe('/habit/h1');
  });
});

describe('LeversFields', () => {
  function Levers(props: { initial?: FourLaws; statement?: string }) {
    const [laws, setLaws] = useState<FourLaws>(props.initial ?? {});
    return (
      <>
        <LeversFields value={laws} onChange={setLaws} anchorEntryId="e1" statement={props.statement} />
        <output data-testid="laws">{JSON.stringify(laws)}</output>
      </>
    );
  }
  const laws = (): FourLaws => JSON.parse(screen.getByTestId('laws').textContent ?? '{}') as FourLaws;
  const l = w.levers;

  beforeEach(() => {
    useAppStore.setState({ status: 'ready', data: day() });
  });

  it('emits each lever and removes it when emptied', async () => {
    render(<Levers />);
    const obvious = screen.getByRole('textbox', { name: l.obvious.name });
    await userEvent.type(obvious, 'Đặt sách lên bàn');
    expect(laws().obvious).toEqual({ cue: 'Đặt sách lên bàn' });
    await userEvent.clear(obvious);
    expect(laws().obvious).toBeUndefined();

    await userEvent.type(screen.getByRole('textbox', { name: l.motive.name }), 'thư thả');
    expect(laws().motive).toBe('thư thả');
  });

  it('switches Hấp dẫn between a bundle and a reframe', async () => {
    render(<Levers />);
    await userEvent.type(screen.getByRole('textbox', { name: l.attractive.name }), 'lướt tin');
    expect(laws().attractive).toEqual({ kind: 'bundle', wanted: 'lướt tin' });
    await userEvent.click(screen.getByRole('button', { name: l.attractive.toReframe }));
    expect(laws().attractive).toBeUndefined();
    const reframe = screen.getByRole('textbox', { name: l.attractive.name });
    expect(reframe).toHaveFocus();
    await userEvent.type(reframe, 'Tôi được ngồi yên');
    expect(laws().attractive).toEqual({ kind: 'reframe', text: 'Tôi được ngồi yên' });
    await userEvent.click(screen.getByRole('button', { name: l.attractive.toBundle }));
    expect(laws().attractive).toEqual({ kind: 'bundle', wanted: 'lướt tin' });
  });

  it('attaches the prep to an earlier entry', async () => {
    render(<Levers />);
    await userEvent.type(screen.getByRole('textbox', { name: l.easy.name }), 'Kẹp bút');
    const select = screen.getByRole('combobox', { name: l.easy.attachLabel });
    expect(within(select).getAllByRole('option').map((o) => o.textContent)).toEqual([
      l.easy.attachNone,
      '06:30 Thức dậy',
      '06:35 Chuông báo thức reo',
    ]);
    await userEvent.selectOptions(select, 'alarm');
    expect(laws().easy).toEqual({ prep: 'Kẹp bút', attachToEntryId: 'alarm' });
  });

  it('asks once about a reward that may go against the identity', async () => {
    render(<Levers statement="giữ sức khỏe" />);
    const question = l.rewardConflict('giữ sức khỏe');
    const reward = screen.getByRole('textbox', { name: l.satisfying.name });
    await userEvent.type(reward, 'trà sữa');
    expect(screen.queryByText(question)).not.toBeInTheDocument();
    await userEvent.tab();
    expect(screen.getByText(question)).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: l.keepReward }));
    expect(screen.queryByText(question)).not.toBeInTheDocument();
    expect(reward).toHaveFocus();
    await userEvent.click(reward);
    await userEvent.tab();
    expect(screen.queryByText(question)).not.toBeInTheDocument();
    expect(laws().satisfying).toEqual({ reward: 'trà sữa' });
  });
});

describe('replacement habit from a break plan (SPEC §13.4 hand-off)', () => {
  const r = w.replacement;
  const PHONE = 'Lướt điện thoại trên giường';

  /** day() plus the '−' entry "Lướt điện thoại trên giường" right after the alarm, carrying plan p1. */
  function withPlan(over: Partial<BreakPlan> = {}, data = day()): AppData {
    const phone = entry('phone', { label: PHONE, timeMin: 397, location: 'phòng ngủ', order: 1700, rating: '-' });
    return {
      ...data,
      entries: { ...data.entries, phone },
      breakPlans: byId(plan('p1', { entryId: 'phone', cue: { precedingEntryId: 'alarm', feelings: [] }, ...over })),
    };
  }

  const behaviorDraft = (over: Partial<HabitDraft> = {}) =>
    createDraft({ behavior: undefined, twoMinute: undefined, breakPlanId: 'p1', ...over });
  const suggestions = () => screen.queryByRole('group', { name: r.suggestLabel });
  const chipTexts = () =>
    within(screen.getByRole('group', { name: r.suggestLabel }))
      .getAllByRole('button')
      .map((b) => b.textContent);

  it('runs from the plan to a linked habit anchored above the entry, never on it', async () => {
    const location = setup({ data: withPlan({ need: 'rest' }), path: '/break/p1', replacement: 'p1' });
    await start();

    expect(at(location)).toBe('/new/behavior');
    expect(screen.getByText(r.lead(PHONE, 'nghỉ cho đỡ mệt'))).toBeInTheDocument();
    expect(chipTexts()).toEqual(r.chips.rest);
    await userEvent.click(screen.getByRole('button', { name: 'Nhắm mắt nghe một bài nhạc' }));
    expect(screen.getByRole('textbox', { name: 'Một người đọc sách sẽ làm gì?' })).toHaveValue('Nhắm mắt nghe một bài nhạc');
    expect(screen.getByRole('button', { name: 'Nhắm mắt nghe một bài nhạc' })).toHaveAttribute('aria-pressed', 'true');
    await next();

    await userEvent.type(screen.getByRole('textbox', { name: w.tiny.title }), 'Nhắm mắt, nghe 1 bài');
    await next();

    expect(at(location)).toBe('/new/anchor');
    expect(screen.getByText('Gắn sau: Chuông báo thức reo, khoảng 06:35')).toBeInTheDocument();
    await next();

    expect(at(location)).toBe('/new/review');
    expect(screen.getByText(r.reviewLine(PHONE))).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: w.review.start }));

    const created = Object.values(store().habits);
    expect(created).toHaveLength(1);
    expect(created[0]?.anchor).toEqual({ type: 'entry', id: 'alarm' });
    expect(store().breakPlans.p1?.replacementHabitId).toBe(created[0]?.id);
    expect(at(location)).toBe('/');
  });

  it('names the need the user wrote under "Khác", without suggestions', () => {
    const data = withPlan({ need: 'other', needNote: 'Cho có việc trong tay.' });
    setup({ data, path: '/new/behavior', draft: behaviorDraft() });
    expect(screen.getByText(r.lead(PHONE, 'cho có việc trong tay'))).toBeInTheDocument();
    expect(suggestions()).not.toBeInTheDocument();
  });

  it('falls back to the feelings for suggestions when no need was chosen', () => {
    setup({ data: withPlan({ cue: { feelings: ['bored', 'stressed'] } }), path: '/new/behavior', draft: behaviorDraft() });
    expect(screen.getByText(r.leadNoNeed(PHONE))).toBeInTheDocument();
    expect(chipTexts()).toEqual(r.chips.stress);
  });

  it('shows the lead without a chip row when neither need nor feelings name one', () => {
    setup({ data: withPlan(), path: '/new/behavior', draft: behaviorDraft() });
    expect(screen.getByText(r.leadNoNeed(PHONE))).toBeInTheDocument();
    expect(suggestions()).not.toBeInTheDocument();
  });

  it('says nothing about a plan that has ended meanwhile', () => {
    const location = setup({ data: withPlan({ status: 'ended', need: 'rest' }), path: '/new/behavior', draft: behaviorDraft() });
    expect(at(location)).toBe('/new/behavior');
    expect(screen.queryByText(/^Thay cho/)).not.toBeInTheDocument();
    expect(suggestions()).not.toBeInTheDocument();
  });

  it('W-review says which habit the new one replaces, under the card', () => {
    const draft = createDraft({ breakPlanId: 'p1', anchor: { type: 'entry', id: 'alarm' }, location: 'phòng ngủ' });
    setup({ data: withPlan({ need: 'rest' }), path: '/new/review', draft });
    const line = screen.getByText(r.reviewLine(PHONE));
    expect(line.previousElementSibling).toHaveTextContent('Khi chuông báo thức reo, tôi sẽ mở sách, đọc 1 trang ở phòng ngủ.');
  });

  it('W-review has no replacement line for an ordinary habit', () => {
    const draft = createDraft({ anchor: { type: 'entry', id: 'alarm' }, location: 'phòng ngủ' });
    setup({ data: withPlan({ need: 'rest' }), path: '/new/review', draft });
    expect(screen.queryByText(r.reviewLine(PHONE))).not.toBeInTheDocument();
  });

  it('W-anchor greys out an entry being cut down and says why on tap', async () => {
    setup({ data: withPlan(), path: '/new/anchor', draft: createDraft() });
    expect(screen.queryByRole('radio', { name: `06:37 ${PHONE}` })).not.toBeInTheDocument();
    const others = screen.getByRole('group', { name: w.anchor.others });
    const row = within(others).getByRole('button', { name: new RegExp(PHONE) });
    expect(row).toHaveAttribute('aria-expanded', 'false');
    await userEvent.click(row);
    expect(row).toHaveAttribute('aria-expanded', 'true');
    expect(within(others).getByText(w.anchor.unavailableBreak(PHONE))).toBeVisible();
  });

  it('W-anchor asks for another choice when the prefilled anchor has since got a live plan', async () => {
    const location = setup({
      data: withPlan(),
      path: '/new/anchor',
      draft: createDraft({ anchor: { type: 'entry', id: 'phone' }, location: 'phòng ngủ' }),
    });
    expect(screen.queryByText(/^Gắn sau:/)).not.toBeInTheDocument();
    await next();
    expect(screen.getByRole('alert')).toHaveTextContent(w.missing.anchor);
    expect(at(location)).toBe('/new/anchor');
  });
});
