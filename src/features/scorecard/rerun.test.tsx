// Kể lại ngày bình thường (SPEC §14.4 S1–S3, §14.2 History contract): S1 and S2 as ListPass and
// RatePass in 'rerun' mode, the run recorded on finishing, the hand-off to S3 at rerunBase, and S3
// itself. Screens alone run in a memory router; history depth runs through the whole app under
// StrictMode on hash routing.
import { act, fireEvent, render, screen, within } from '@testing-library/react';
import type { ReactNode } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { useHashLocation } from 'wouter/use-hash-location';
import { depthNow, navState } from '../../app/routes';
import { formatDateNumeric } from '../../copy/format';
import { vi as copy } from '../../copy/vi';
import { byId, entry, habit } from '../../domain/__fixtures__/builders';
import { DomainError } from '../../domain/errors';
import { recordScorecardRun } from '../../domain/reflectCommands';
import { scorecardDiff } from '../../domain/scorecardRuns';
import { makeDemoData } from '../../domain/seed';
import { addDays } from '../../domain/time';
import type { Id, RunDiff, ScorecardRun, ScorecardRunEntry } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { newId } from '../../platform/ids';
import { useAppStore } from '../../store/appStore';
import { at, day, goBack, hashPath, NOW, renderApp, resetStores, settle, store, toast, TODAY } from '../../test/appHarness';
import { ListPass } from '../onboarding/ListPass';
import { RatePass } from '../onboarding/RatePass';
import { RunDiffScreen } from './RunDiff';
import s from './RunDiff.module.css';
import { useStartRerun } from './rerun';

// Spies over the real functions: S2's finish is counted and can be made to fail, and S3's tests give
// it a diff of their own (the diff itself is tested in domain/scorecardRuns.test.ts).
vi.mock('../../domain/scorecardRuns', async (importOriginal) => {
  const real = await importOriginal<typeof import('../../domain/scorecardRuns')>();
  return { ...real, scorecardDiff: vi.fn(real.scorecardDiff) };
});
vi.mock('../../domain/reflectCommands', async (importOriginal) => {
  const real = await importOriginal<typeof import('../../domain/reflectCommands')>();
  return { ...real, recordScorecardRun: vi.fn(real.recordScorecardRun) };
});

// Whole-app flows wait for real history pops; on a busy machine some outlast the default.
vi.setConfig({ testTimeout: 20_000 });

// A computed specifier keeps node typings out of the app tsconfig (as in ui/Field.test.tsx).
const fsModule: string = 'node:fs';
const fs = (await import(/* @vite-ignore */ fsModule)) as { readFileSync(path: string, encoding: 'utf8'): string };

const sr = copy.scorecardRun;
const d = sr.diff;

const run = (id: Id, on: string, entries: ScorecardRunEntry[], kind: ScorecardRun['kind'] = 'rerun'): ScorecardRun => ({
  id,
  kind,
  on,
  at: `${on}T13:00:00.000Z`,
  entries,
});
/** The day() entries as a run saw them, with Ăn sáng still neutral. */
const seen: ScorecardRunEntry[] = [
  { id: 'wake', label: 'Thức dậy', rating: '=', role: 'wake' },
  { id: 'e1', label: 'Pha cà phê', rating: '=' },
  { id: 'e2', label: 'Ăn sáng', rating: '=' },
  { id: 'e3', label: 'Chạy xe đi làm', rating: '=' },
  { id: 'sleep', label: 'Đi ngủ', rating: '-', role: 'sleep' },
];
const R0 = run('r0', '2026-09-11', seen, 'baseline');
const R1 = run('r1', '2026-09-22', seen);

const withRuns = (...runs: ScorecardRun[]) => day({ data: { scorecardRuns: byId(...runs) } });
const click = (name: string | RegExp) => fireEvent.click(screen.getByRole('button', { name }));
const h1 = () => screen.getByRole('heading', { level: 1 });

function renderAt(path: string, ui: ReactNode) {
  const location = memoryLocation({ path, record: true });
  const view = render(<Router hook={location.hook}>{ui}</Router>);
  return { ...view, location };
}

/** Builds the history stack bottom to top, as the in-app pushes would have, then opens the app on its
 *  top entry. Each entry carries its depth plus the given state. */
async function openStack(...stack: [path: string, state?: Record<string, unknown>][]) {
  const [bottom, ...rest] = stack;
  if (!bottom) throw new Error('empty stack');
  at(bottom[0], 0);
  window.history.replaceState({ ...bottom[1], nepDepth: 0 }, '');
  rest.forEach(([path, state], i) => window.history.pushState({ ...state, nepDepth: i + 1 }, '', `#${path}`));
  renderApp();
  await settle();
}

/** A row's text as a screen reader gets it: decoration (aria-hidden) left out. */
function rowText(li: HTMLElement): string {
  const copyOf = li.cloneNode(true) as HTMLElement;
  copyOf.querySelectorAll('[aria-hidden="true"]').forEach((n) => n.remove());
  return (copyOf.textContent ?? '').replace(/\s+/g, ' ').trim();
}
const rowsOf = (heading: string) =>
  within(screen.getByRole('list', { name: heading }))
    .getAllByRole('listitem')
    .map(rowText);

beforeEach(() => {
  setFixedNow(NOW);
  // Back to the real implementation each spy wraps, with no calls or return values left over.
  vi.mocked(recordScorecardRun).mockReset();
  vi.mocked(scorecardDiff).mockReset();
});
afterEach(() => setFixedNow(null));

// ---------- S1 ----------

describe('S1 Kể lại ngày (ListPass rerun)', () => {
  it('is step 1 of 2 with the re-run title and the date of the last run, and no Đánh giá lại or counts', () => {
    resetStores(withRuns(R0, R1));
    renderAt('/scorecard/again', <ListPass mode="rerun" />);
    expect(h1()).toHaveTextContent(sr.listTitle);
    expect(h1()).toHaveFocus();
    expect(screen.getByRole('progressbar', { name: copy.common.stepOf(1, 2) })).toBeInTheDocument();
    expect(screen.getByText(sr.listLead('22/09/2026'))).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: copy.onboarding.editDay.rerate })).not.toBeInTheDocument();
    // Sửa ngày's counts line would grade the day before it is retold.
    expect(screen.queryByText(/việc có giúp/)).not.toBeInTheDocument();
    expect(screen.getByRole('button', { name: sr.next })).not.toHaveAttribute('aria-disabled');
  });

  it('without any run asks only to retell the day', () => {
    resetStores(day());
    renderAt('/scorecard/again', <ListPass mode="rerun" />);
    expect(screen.getByText(sr.listLeadFirst)).toBeInTheDocument();
  });

  it('keeps the hint about times out of order', () => {
    const base = day();
    resetStores({ ...base, entries: { ...base.entries, e3: entry('e3', { label: 'Chạy xe đi làm', timeMin: 400, order: 4000 }) } });
    renderAt('/scorecard/again', <ListPass mode="rerun" />);
    expect(screen.getByText(copy.onboarding.editDay.inversions(1))).toBeInTheDocument();
  });

  it('edits the live day as Sửa ngày does, and records no run', () => {
    resetStores(day());
    renderAt('/scorecard/again', <ListPass mode="rerun" />);
    const input = screen.getByRole('textbox', { name: copy.onboarding.list.inputLabel });
    fireEvent.change(input, { target: { value: 'Tưới cây' } });
    fireEvent.keyDown(input, { key: 'Enter' });
    expect(Object.values(store().entries).some((e) => e.label === 'Tưới cây')).toBe(true);
    expect(store().scorecardRuns).toEqual({});
  });
});

// ---------- S2 ----------

describe('S2 Đánh giá lại (RatePass rerun)', () => {
  it('is step 2 of 2 with Bỏ qua phần còn lại in place of Để sau', () => {
    resetStores(day());
    renderAt('/scorecard/again/rate', <RatePass mode="rerun" />);
    expect(screen.getByRole('progressbar', { name: copy.common.stepOf(2, 2) })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: sr.keepRest })).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: copy.common.later })).not.toBeInTheDocument();
    expect(h1()).toHaveFocus();
  });

  it('starts at the first entry with its current rating checked, not the last run’s', () => {
    // The last run saw Thức dậy as '+'; only the current '=' may show.
    resetStores(withRuns(run('r1', '2026-09-22', [{ id: 'wake', label: 'Thức dậy', rating: '+', role: 'wake' }, ...seen.slice(1)])));
    renderAt('/scorecard/again/rate', <RatePass mode="rerun" />);
    expect(screen.getByText(copy.onboarding.rate.counter(1, 5))).toBeInTheDocument();
    const group = screen.getByRole('radiogroup');
    expect(within(group).getByRole('radio', { name: copy.common.ratingLabel['='] })).toBeChecked();
    expect(within(group).getByRole('radio', { name: copy.common.ratingLabel['+'] })).not.toBeChecked();
  });

  it('Bỏ qua keeps the rating and moves on', () => {
    resetStores(day());
    renderAt('/scorecard/again/rate', <RatePass mode="rerun" />);
    click(copy.onboarding.rate.skip);
    expect(screen.getByText(copy.onboarding.rate.counter(2, 5))).toBeInTheDocument();
    expect(store().entries.wake?.rating).toBe('=');
  });

  it('a failed save shows the failed toast and stays; the next tap can still finish', () => {
    resetStores(day());
    const ratedAt = store().progress.ratedAt;
    const { location } = renderAt('/scorecard/again/rate', <RatePass mode="rerun" />);
    vi.mocked(recordScorecardRun).mockImplementationOnce(() => {
      throw new DomainError('INVALID_INPUT', { reason: 'empty' });
    });
    click(sr.keepRest);
    expect(toast()?.text).toBe(sr.failed);
    expect(location.history.at(-1)).toBe('/scorecard/again/rate');
    expect(store().scorecardRuns).toEqual({});
    expect(store().progress.ratedAt).toBe(ratedAt);

    click(sr.keepRest);
    const [saved] = Object.values(store().scorecardRuns);
    expect(saved?.kind).toBe('baseline');
    expect(location.history.at(-1)).toBe(`/scorecard/runs/${saved?.id}`);
  });

  it('a read-only tab cannot record a run either', () => {
    resetStores(day());
    renderAt('/scorecard/again/rate', <RatePass mode="rerun" />);
    act(() => useAppStore.setState({ status: 'readOnly' }));
    click(sr.keepRest);
    expect(toast()?.text).toBe(sr.failed);
  });

  it('records one run however fast the finish is tapped twice', async () => {
    resetStores(day());
    await openStack(['/'], ['/identities'], ['/scorecard/again', { rerunBase: 1 }], ['/scorecard/again/rate', { rerunBase: 1 }]);
    const keep = screen.getByRole('button', { name: sr.keepRest });
    fireEvent.click(keep);
    fireEvent.click(keep);
    await settle();
    expect(recordScorecardRun).toHaveBeenCalledTimes(1);
    expect(hashPath()).toMatch(/^\/scorecard\/runs\//);
    expect(depthNow()).toBe(2);
  });
});

// ---------- history (SPEC §14.2) ----------

describe('re-run history', () => {
  it('useStartRerun pushes S1 with the opener’s depth as rerunBase', () => {
    resetStores(day());
    at('/identities', 3);
    function Probe() {
      const start = useStartRerun();
      return (
        <button type="button" onClick={start}>
          start
        </button>
      );
    }
    render(
      <Router hook={useHashLocation}>
        <Probe />
      </Router>,
    );
    click('start');
    expect(hashPath()).toBe('/scorecard/again');
    expect(navState()).toMatchObject({ rerunBase: 3, nepDepth: 4 });
  });

  it('Bản thân -> S1 -> S2 -> Bỏ qua phần còn lại -> S3; Xong lands on Bản thân, never on S1 or S2', async () => {
    resetStores(day());
    const ratedAt = store().progress.ratedAt;
    await openStack(['/'], ['/identities'], ['/scorecard/again', { rerunBase: 1 }]);
    expect(h1()).toHaveTextContent(sr.listTitle);
    expect(h1()).toHaveFocus();

    click(sr.next);
    await settle();
    expect(hashPath()).toBe('/scorecard/again/rate');
    expect(navState()).toMatchObject({ rerunBase: 1, nepDepth: 3 });
    expect(h1()).toHaveFocus();

    click(sr.keepRest);
    await settle();
    const [saved] = Object.values(store().scorecardRuns);
    if (!saved) throw new Error('no run recorded');
    expect(saved.entries.map((e) => e.id)).toEqual(['wake', 'e1', 'e2', 'e3', 'sleep']);
    expect(store().progress.ratedAt).toBe(ratedAt); // finishRating is not called
    expect(hashPath()).toBe(`/scorecard/runs/${saved.id}`);
    expect(navState()).toMatchObject({ fromRerun: true, rerunBase: 1, nepDepth: 2 });
    expect(h1()).toHaveTextContent(d.title);
    expect(h1()).toHaveFocus();

    click(d.done);
    await settle();
    expect(hashPath()).toBe('/identities');
    expect(depthNow()).toBe(1);
    await goBack();
    expect(hashPath()).toBe('/');
    expect(depthNow()).toBe(0);
  });

  it('opened from R1 on Ngày: Xem thay đổi after the last entry, and Xong lands on Ngày', async () => {
    resetStores(day());
    await openStack(['/'], ['/review/2026-10-12', { reviewBase: 0 }], ['/scorecard/again', { rerunBase: 0 }]);
    click(sr.next);
    await settle();
    for (let i = 0; i < 5; i++) click(copy.onboarding.rate.skip);
    const finish = screen.getByRole('button', { name: sr.finish });
    expect(finish).toHaveFocus();
    fireEvent.click(finish);
    await settle();
    expect(hashPath()).toMatch(/^\/scorecard\/runs\//);
    expect(depthNow()).toBe(1);

    click(d.done);
    await settle();
    expect(hashPath()).toBe('/');
    expect(depthNow()).toBe(0);
  });

  it('S1’s ‹ Quay lại returns to its opener', async () => {
    resetStores(day());
    await openStack(['/'], ['/identities'], ['/scorecard/again', { rerunBase: 1 }]);
    click(copy.common.back);
    await settle();
    expect(hashPath()).toBe('/identities');
    expect(depthNow()).toBe(1);
  });

  it('S2’s ‹ Quay lại pops back to S1 instead of stacking another one', async () => {
    resetStores(day());
    await openStack(['/'], ['/identities'], ['/scorecard/again', { rerunBase: 1 }]);
    click(sr.next);
    await settle();
    click(copy.common.back);
    await settle();
    expect(hashPath()).toBe('/scorecard/again');
    expect(navState()).toMatchObject({ rerunBase: 1, nepDepth: 2 });
    click(sr.next);
    await settle();
    expect(depthNow()).toBe(3);
  });

  it('with only the bookends left, S2 returns to S1 once (StrictMode runs its guard twice)', async () => {
    const base = day();
    resetStores({ ...base, entries: { wake: base.entries.wake!, sleep: base.entries.sleep! }, habits: {} });
    await openStack(['/'], ['/identities'], ['/scorecard/again', { rerunBase: 1 }]);
    click(sr.next);
    await settle();
    expect(hashPath()).toBe('/scorecard/again');
    expect(navState()).toMatchObject({ rerunBase: 1, nepDepth: 2 });
    expect(store().scorecardRuns).toEqual({});
  });

  it('a deep-linked S1 hands its place to S3, whose Xong replaces it with Bản thân', async () => {
    resetStores(day());
    await openStack(['/scorecard/again']);
    click(sr.next);
    await settle();
    expect(depthNow()).toBe(1);
    click(sr.keepRest);
    await settle();
    expect(hashPath()).toMatch(/^\/scorecard\/runs\//);
    expect(depthNow()).toBe(0);
    click(d.done);
    await settle();
    expect(hashPath()).toBe('/identities');
    expect(depthNow()).toBe(0);
  });

  it('a second re-run on the same day opens the run it replaced', async () => {
    const today = run('r-today', '2026-10-22', seen);
    resetStores(withRuns(R0, { ...today, at: '2026-10-22T00:10:00.000Z' }));
    await openStack(['/'], ['/identities'], ['/scorecard/again', { rerunBase: 1 }], ['/scorecard/again/rate', { rerunBase: 1 }]);
    click(sr.keepRest);
    await settle();
    expect(hashPath()).toBe('/scorecard/runs/r-today');
    expect(Object.keys(store().scorecardRuns).sort()).toEqual(['r-today', 'r0']);
  });

  it('S3 opened from the history list goes back to Bản thân', async () => {
    resetStores(withRuns(R0, R1));
    await openStack(['/'], ['/identities'], ['/scorecard/runs/r1']);
    click(d.done);
    await settle();
    expect(hashPath()).toBe('/identities');
    expect(depthNow()).toBe(1);
  });
});

// ---------- S3 ----------

const counts0 = { plus: 0, minus: 0, neutral: 0, unrated: 0 };
const emptyDiff: RunDiff = {
  first: false,
  changed: [],
  added: [],
  gone: [],
  unchanged: 0,
  after: counts0,
  habitsAdded: [],
  habitsRetired: [],
  plansStarted: [],
};
/** The demo's R0 -> R1 diff (SPEC §14.3), plus a rename, a plan on an entry and the groups it lacks. */
const demoDiff: RunDiff = {
  ...emptyDiff,
  changed: [
    { id: 'e13', label: 'Ăn tối', from: '=', to: '+', previousLabel: 'Ăn cơm tối' },
    { id: 'sleep', label: 'Lên giường', from: '=', to: '+' },
  ],
  added: [{ id: 'e12', label: 'Về đến nhà', from: null, to: '=', plan: 'live' }],
  gone: [{ id: 'gone', label: 'Xem điện thoại lúc ăn sáng', from: '-', to: null, plan: 'ended' }],
  unchanged: 13,
  after: { plus: 4, minus: 4, neutral: 8, unrated: 0 },
  habitsAdded: [
    { id: 'h1', text: 'Mở sách, đọc 1 trang' },
    { id: 'h4', text: 'Trải thảm, giãn cơ 1 động tác' },
  ],
  habitsRetired: [{ id: 'h9', text: 'Viết 1 dòng nhật ký' }],
  plansStarted: [{ id: 'p1', label: 'Xem YouTube trên sofa' }],
};

describe('S3 Ngày bình thường đã đổi thế nào', () => {
  it('names every change in its group, in order, with its sub lines, and no buttons in the rows', () => {
    resetStores(withRuns(R0, R1));
    vi.mocked(scorecardDiff).mockReturnValue(demoDiff);
    const { container } = renderAt('/scorecard/runs/r1', <RunDiffScreen id="r1" />);
    expect(h1()).toHaveTextContent(d.title);
    expect(h1()).toHaveFocus();
    expect(screen.getByText(d.lead('11/09/2026'))).toBeInTheDocument();
    expect(vi.mocked(scorecardDiff).mock.calls.at(-1)?.slice(1)).toEqual([R0, R1]);

    expect(screen.getAllByRole('heading', { level: 2 }).map((h) => h.textContent)).toEqual([
      d.changed,
      d.added,
      d.gone,
      d.habitsAdded,
      d.habitsRetired,
      d.plansStarted,
    ]);
    const spoken = copy.common.ratingSpoken;
    expect(rowsOf(d.changed)).toEqual([
      `Ăn tối ${d.fromTo(spoken['='], spoken['+'])} ${d.renamed('Ăn cơm tối')}`,
      `Lên giường ${d.fromTo(spoken['='], spoken['+'])}`,
    ]);
    expect(rowsOf(d.added)).toEqual([`Về đến nhà ${d.addedRating(spoken['='])} ${d.planLive}`]);
    expect(rowsOf(d.gone)).toEqual([`Xem điện thoại lúc ăn sáng ${d.from(spoken['-'])} ${d.planEnded}`]);
    expect(rowsOf(d.habitsAdded)).toEqual(['Mở sách, đọc 1 trang', 'Trải thảm, giãn cơ 1 động tác']);
    expect(rowsOf(d.habitsRetired)).toEqual(['Viết 1 dòng nhật ký']);
    expect(rowsOf(d.plansStarted)).toEqual([d.plansStartedRow('Xem YouTube trên sofa')]);

    // The glyph is the new rating for a change, the old one for an entry that left.
    const glyphs = (heading: string) =>
      within(screen.getByRole('list', { name: heading }))
        .getAllByRole('listitem')
        .map((li) => li.querySelector('[aria-hidden="true"]')?.textContent);
    expect(glyphs(d.changed)).toEqual(['+', '+']);
    expect(glyphs(d.gone)).toEqual([copy.common.ratingGlyph['-']]);

    for (const list of screen.getAllByRole('list')) expect(within(list).queryByRole('button')).not.toBeInTheDocument();
    // The built-habit squares: Mực tím for the two added, Chì for the retired one.
    expect(container.querySelectorAll(`.${s.square}`)).toHaveLength(3);
    expect(container.querySelectorAll(`.${s.square}.${s.retired}`)).toHaveLength(1);

    expect(screen.getByText(d.unchanged(13))).toBeInTheDocument();
    expect(screen.getByText(d.note)).toBeInTheDocument();
    expect(screen.getByRole('link', { name: d.why })).toHaveAttribute('href', '#/about/nhin');
    // Never a before or after count next to the changes.
    expect(screen.queryByText(/việc có giúp/)).not.toBeInTheDocument();
  });

  it('with the real diff, matches a renamed entry and one deleted and added again with the same text', () => {
    const prev = run(
      'r0',
      '2026-09-11',
      [
        { id: 'wake', label: 'Thức dậy', rating: '=', role: 'wake' },
        { id: 'e1', label: 'Pha cà phê', rating: '=' },
        { id: 'e2', label: 'Ăn sáng ở nhà', rating: '=' },
        { id: 'phone', label: 'Xem điện thoại', rating: '-' },
        { id: 'old-e3', label: 'chạy xe đi làm', rating: '=' },
        { id: 'sleep', label: 'Đi ngủ', rating: '-', role: 'sleep' },
      ],
      'baseline',
    );
    const next = run('r1', '2026-09-22', [
      { id: 'wake', label: 'Thức dậy', rating: '=', role: 'wake' },
      { id: 'e1', label: 'Pha cà phê', rating: '=' },
      { id: 'e2', label: 'Ăn sáng', rating: '+' },
      { id: 'e3', label: 'Chạy xe đi làm', rating: '=' },
      { id: 'e4', label: 'Tưới cây', rating: null },
      { id: 'sleep', label: 'Đi ngủ', rating: '-', role: 'sleep' },
    ]);
    const built = habit('h1', { startDate: '2026-09-15', createdAt: '2026-09-15T00:00:00.000Z' });
    resetStores(day({ habits: [built], data: { scorecardRuns: byId(prev, next) } }));
    const { container } = renderAt('/scorecard/runs/r1', <RunDiffScreen id="r1" />);
    const spoken = copy.common.ratingSpoken;
    expect(rowsOf(d.changed)).toEqual([`Ăn sáng ${d.fromTo(spoken['='], spoken['+'])} ${d.renamed('Ăn sáng ở nhà')}`]);
    expect(rowsOf(d.added)).toEqual([`Tưới cây ${d.addedRating(copy.onboarding.rate.unrated)}`]);
    expect(rowsOf(d.gone)).toEqual([`Xem điện thoại ${d.from(spoken['-'])}`]);
    expect(rowsOf(d.habitsAdded)).toEqual(['Mở sách, đọc 1 trang']);
    expect(container.querySelectorAll(`.${s.square}`)).toHaveLength(1);
    expect(screen.getByText(d.unchanged(4))).toBeInTheDocument();
  });

  it('leaves out empty groups and an unchanged count of zero', () => {
    resetStores(withRuns(R0, R1));
    vi.mocked(scorecardDiff).mockReturnValue({ ...emptyDiff, added: [{ id: 'x', label: 'Tưới cây', from: null, to: null }] });
    renderAt('/scorecard/runs/r1', <RunDiffScreen id="r1" />);
    expect(screen.getAllByRole('heading', { level: 2 }).map((h) => h.textContent)).toEqual([d.added]);
    expect(rowsOf(d.added)).toEqual([`Tưới cây ${d.addedRating(copy.onboarding.rate.unrated)}`]);
    expect(screen.queryByText(/giữ nguyên như lần trước/)).not.toBeInTheDocument();
  });

  it('the first run shows the counts sentence and no groups', () => {
    resetStores(withRuns(R0));
    vi.mocked(scorecardDiff).mockReturnValue({ ...emptyDiff, first: true, after: { plus: 2, minus: 5, neutral: 9, unrated: 0 } });
    renderAt('/scorecard/runs/r0', <RunDiffScreen id="r0" />);
    expect(screen.getByText(d.first)).toBeInTheDocument();
    expect(screen.getByText(copy.onboarding.counts(2, 5, 9, 0))).toBeInTheDocument();
    expect(screen.queryAllByRole('heading', { level: 2 })).toHaveLength(0);
    expect(screen.queryByText(d.note)).not.toBeInTheDocument();
    expect(screen.getByRole('link', { name: d.why })).toBeInTheDocument();
  });

  it('with nothing changed, one line replaces the groups and the unchanged count', () => {
    resetStores(withRuns(R0, R1));
    vi.mocked(scorecardDiff).mockReturnValue({ ...emptyDiff, unchanged: 5 });
    renderAt('/scorecard/runs/r1', <RunDiffScreen id="r1" />);
    expect(screen.getByText(d.nothing)).toBeInTheDocument();
    expect(screen.queryAllByRole('heading', { level: 2 })).toHaveLength(0);
    expect(screen.queryByText(d.unchanged(5))).not.toBeInTheDocument();
    expect(screen.getByText(d.note)).toBeInTheDocument();
  });

  it('an unknown run replaces itself with Bản thân', () => {
    resetStores(withRuns(R0, R1));
    const { location } = renderAt('/scorecard/runs/nope', <RunDiffScreen id="nope" />);
    expect(location.history).toEqual(['/identities']);
    expect(screen.queryByRole('heading', { level: 1 })).not.toBeInTheDocument();
  });

  it('uses Mực tím only for the built-habit square and the link (SPEC §14.5 color rule)', () => {
    const here = (import.meta as ImportMeta & { dirname?: string }).dirname ?? 'src/features/scorecard';
    const css = fs.readFileSync(`${here}/RunDiff.module.css`, 'utf8').replace(/\/\*[\s\S]*?\*\//g, '');
    const violet = [...css.matchAll(/([^{}]+)\{([^}]*)\}/g)]
      .filter(([, , body]) => body?.includes('--color-violet'))
      .map(([, selector]) => selector?.trim());
    expect(violet).toEqual(['.square', '.link']);
    expect(css).not.toMatch(/#[0-9a-f]{3,8}\b/i);
  });
});

// ---------- the demo (SPEC §14.3 R0, R1; §14.8 acceptance "Demo history row") ----------

describe('the demo re-run', () => {
  const demo = () => makeDemoData(TODAY, newId, NOW.toISOString());
  const rerunOf = (data: ReturnType<typeof demo>) => {
    const r = Object.values(data.scorecardRuns).find((x) => x.kind === 'rerun');
    if (!r) throw new Error('the demo has no re-run');
    return r;
  };

  it('S3 for R1 names the §14.3 changes against R0, with no before or after counts', () => {
    const data = demo();
    const r1 = rerunOf(data);
    resetStores(data);
    const { container } = renderAt(`/scorecard/runs/${r1.id}`, <RunDiffScreen id={r1.id} />);
    expect(screen.getByText(d.lead(formatDateNumeric(addDays(TODAY, -41))))).toBeInTheDocument();
    expect(rowsOf(d.changed).map((t) => t.split(' Trước đây')[0])).toEqual(['Ăn tối', 'Lên giường']);
    expect(rowsOf(d.added).map((t) => t.split(' Đánh giá')[0])).toEqual(['Về đến nhà']);
    expect(rowsOf(d.gone).map((t) => t.split(' Trước đây')[0])).toEqual(['Xem điện thoại lúc ăn sáng']);
    expect(rowsOf(d.habitsAdded)).toHaveLength(2);
    expect(container.querySelectorAll(`.${s.square}`)).toHaveLength(2);
    expect(screen.getByText(d.unchanged(17))).toBeInTheDocument();
    expect(screen.queryByText(/việc có giúp/)).not.toBeInTheDocument();
  });

  it('S1 dates its lead by R1', () => {
    resetStores(demo());
    renderAt('/scorecard/again', <ListPass mode="rerun" />);
    expect(screen.getByText(sr.listLead(formatDateNumeric(addDays(TODAY, -30))))).toBeInTheDocument();
  });

  // Id integrity as in app/a11y.test.tsx: no duplicate ids, every aria idref resolves, one <h1>.
  const IDREFS = ['aria-describedby', 'aria-labelledby', 'aria-controls'];
  for (const path of ['/scorecard/again', '/scorecard/again/rate', 'S3']) {
    it(`keeps ids whole on ${path}`, async () => {
      const data = demo();
      resetStores(data);
      at(path === 'S3' ? `/scorecard/runs/${rerunOf(data).id}` : path, 1);
      renderApp();
      await settle();
      const ids = [...document.querySelectorAll('[id]')].map((e) => e.id);
      expect(ids.length, 'duplicate ids').toBe(new Set(ids).size);
      for (const el of document.querySelectorAll(IDREFS.map((a) => `[${a}]`).join(','))) {
        for (const a of IDREFS) {
          for (const id of (el.getAttribute(a) ?? '').split(/\s+/).filter(Boolean)) {
            expect(document.getElementById(id), `${a}=${id}`).not.toBeNull();
          }
        }
      }
      expect(document.querySelectorAll('h1')).toHaveLength(1);
    });
  }
});
