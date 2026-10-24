import { render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import type { ReactNode } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { vi as copy } from '../../copy/vi';
import {
  avoidedEvent,
  back,
  doneRange,
  hm,
  makeData,
  makeEntry,
  makeHabit,
  makeIdentity,
  makePlan,
  sleep,
  slipEvent,
  TODAY,
  wake,
} from '../../domain/testFactories';
import * as reviewDomain from '../../domain/review';
import * as runDomain from '../../domain/scorecardRuns';
import type { AppData, BreakPlan, CheckIn, DateKey, Habit, Identity, ScorecardRun, WeeklyReview } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { useAppStore } from '../../store/appStore';
import { useUIStore } from '../../store/uiStore';
import { IdentitiesScreen } from './IdentitiesScreen';
import { IdentityDetail } from './IdentityDetail';

const startHabit = vi.fn();
vi.mock('../wizard/start', () => ({ useStartHabit: () => startHabit, useStartReanchor: () => vi.fn() }));

// What Bản thân asks of the review and run domains goes through these doubles, so each test says what
// the domain answers; the last describe hands them back to the real functions.
vi.mock('../../domain/review', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../../domain/review')>()),
  reviewWeek: vi.fn(),
  canOpenReview: vi.fn(),
  reflectHistory: vi.fn(),
}));
vi.mock('../../domain/scorecardRuns', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../../domain/scorecardRuns')>()),
  latestRun: vi.fn(),
}));

const t = copy.identities;
const r = copy.identities.reflect;
const NOW = new Date('2026-10-22T10:00:00+07:00');

const H1 = makeHabit({ id: 'h1', identityId: 'ident', twoMinute: 'Mở sách, đọc 1 trang', location: 'bàn ăn' });
const H2 = makeHabit({
  id: 'h2',
  identityId: 'health',
  twoMinute: 'Trải thảm, giãn cơ 1 động tác',
  location: 'phòng khách',
  lifecycle: 'paused',
  pauses: [{ from: back(3) }],
});

/** Two people: "đọc sách" with an active habit and 10 votes (7 of them this week), and
 *  "giữ sức khỏe" with a paused habit. */
function seed(
  extra: { identities?: Identity[]; habits?: Habit[]; checkIns?: CheckIn[]; plans?: BreakPlan[] } = {},
  habits = [H1, H2],
) {
  return makeData({
    entries: [
      wake(),
      makeEntry({ id: 'e1', label: 'Pha cà phê', order: 2000, timeMin: hm(7), location: 'bàn ăn' }),
      makeEntry({ id: 'phone', label: 'Lướt điện thoại trên giường', order: 1500, timeMin: hm(6, 32), rating: '-' }),
      makeEntry({ id: 'tv', label: 'Xem YouTube trên sofa', order: 3000, timeMin: hm(20), rating: '-' }),
      makeEntry({ id: 'snack', label: 'Ăn vặt buổi tối', order: 4000, timeMin: hm(21), rating: '-' }),
      sleep(),
    ],
    plans: extra.plans,
    identities: [
      makeIdentity({ id: 'ident', statement: 'đọc sách', order: 1 }),
      makeIdentity({ id: 'health', statement: 'giữ sức khỏe', order: 2 }),
      ...(extra.identities ?? []),
    ],
    habits: [...habits, ...(extra.habits ?? [])],
    checkIns: [...doneRange('h1', back(9), back(0)), ...(extra.checkIns ?? [])],
  });
}

function load(data: AppData) {
  useAppStore.setState({ status: 'ready', profile: 'real', data, undo: null, saveState: 'idle' });
}

const data = () => useAppStore.getState().data;

function renderAt(path: string, ui: ReactNode) {
  const location = memoryLocation({ path, record: true });
  const view = render(<Router hook={location.hook}>{ui}</Router>);
  return { ...view, location };
}

/** The review week for a Thursday 2026-10-22: last week. */
const WEEK = '2026-10-12';

const weekReview = (week: DateKey, notes: Partial<WeeklyReview> = {}): WeeklyReview => ({
  week,
  at: `${week}T14:00:00.000Z`,
  ...notes,
});

const run = (id: string, on: DateKey, kind: ScorecardRun['kind'] = 'rerun'): ScorecardRun => ({
  id,
  kind,
  on,
  at: `${on}T13:00:00.000Z`,
  entries: [wake(), makeEntry({ id: 'e1', label: 'Pha cà phê', order: 2000 }), sleep()].map((e) => ({
    id: e.id,
    label: e.label,
    rating: e.rating,
    ...(e.role ? { role: e.role } : {}),
  })),
});

beforeEach(() => {
  setFixedNow(NOW);
  startHabit.mockReset();
  window.history.replaceState(null, '');
  useUIStore.setState({ toast: null });
  vi.mocked(reviewDomain.reviewWeek).mockClear().mockReturnValue(WEEK);
  vi.mocked(reviewDomain.canOpenReview).mockClear().mockReturnValue(false);
  vi.mocked(reviewDomain.reflectHistory).mockClear().mockReturnValue([]);
  vi.mocked(runDomain.latestRun).mockClear().mockReturnValue(undefined);
  load(seed());
});

afterEach(() => setFixedNow(null));

describe('T2 Người bạn đang trở thành', () => {
  it('shows each active identity with its tally, cumulative total and recent pace', () => {
    renderAt('/identities', <IdentitiesScreen />);
    expect(screen.getByRole('heading', { level: 1, name: t.title })).toBeInTheDocument();
    const section = screen.getByRole('region', { name: t.statement('đọc sách') });
    expect(within(section).getByRole('img', { name: t.tallyLabel(10, 'đọc sách') })).toBeInTheDocument();
    expect(within(section).getByText(t.total(10))).toBeInTheDocument();
    expect(within(section).getByText(t.pace(7, 10))).toBeInTheDocument();
    // Identities follow their order.
    const statements = screen.getAllByRole('heading', { level: 2 }).map((h) => h.textContent);
    expect(statements.slice(0, 2)).toEqual([t.statement('đọc sách'), t.statement('giữ sức khỏe')]);
  });

  it('lists habit sentences that open the habit sheet', async () => {
    const user = userEvent.setup();
    const { location } = renderAt('/identities', <IdentitiesScreen />);
    const link = screen.getByRole('link', { name: 'Sau khi pha cà phê, tôi sẽ mở sách, đọc 1 trang ở bàn ăn.' });
    expect(link).toHaveAttribute('href', '#/habit/h1');
    await user.click(link);
    expect(location.history.at(-1)).toBe('/habit/h1');
  });

  it('marks a paused habit and resumes it in place', async () => {
    const user = userEvent.setup();
    renderAt('/identities', <IdentitiesScreen />);
    const link = screen.getByRole('link', { name: /trải thảm, giãn cơ 1 động tác ở phòng khách\. Đang tạm dừng/ });
    expect(link).toHaveTextContent(t.paused);
    await user.click(screen.getByRole('button', { name: t.resumeLabel('Trải thảm, giãn cơ 1 động tác') }));
    expect(data().habits.h2?.lifecycle).toBe('active');
    expect(screen.queryByText(t.paused)).not.toBeInTheDocument();
    expect(link).toHaveFocus();
  });

  it('starts a habit for that person', async () => {
    const user = userEvent.setup();
    renderAt('/identities', <IdentitiesScreen />);
    const section = screen.getByRole('region', { name: t.statement('giữ sức khỏe') });
    await user.click(within(section).getByRole('button', { name: t.addHabit }));
    expect(startHabit).toHaveBeenCalledWith({ identity: { existingId: 'health' } });
  });

  it('links the statement to the detail and "Vì sao gọi là phiếu?" to the phieu card', async () => {
    const user = userEvent.setup();
    const { location } = renderAt('/identities', <IdentitiesScreen />);
    expect(screen.getByRole('link', { name: t.statement('đọc sách') })).toHaveAttribute('href', '#/identities/ident');
    await user.click(screen.getByRole('link', { name: t.why }));
    expect(location.history.at(-1)).toBe('/about/phieu');
  });

  it('says what a phiếu is under the title, before the first count uses the word', () => {
    renderAt('/identities', <IdentitiesScreen />);
    const lead = screen.getByText(t.lead);
    expect(screen.getByRole('heading', { level: 1, name: t.title }).compareDocumentPosition(lead) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(lead.compareDocumentPosition(screen.getByText(t.total(10))) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    // The link has its own words, not the bare "Vì sao?" shared with other screens.
    expect(screen.queryByRole('link', { name: copy.common.why })).not.toBeInTheDocument();
  });

  it('adds a person from the inline prefixed input', async () => {
    const user = userEvent.setup();
    renderAt('/identities', <IdentitiesScreen />);
    await user.click(screen.getByRole('button', { name: t.addIdentity }));
    const input = screen.getByRole('textbox', { name: copy.common.identityPrefix });
    expect(input).toHaveFocus();
    // The prefix typed again is dropped.
    await user.type(input, 'Tôi là người chạy bộ{Enter}');
    const added = Object.values(data().identities).find((i) => i.statement === 'chạy bộ');
    expect(added?.order).toBe(3);
    expect(screen.getByRole('link', { name: t.statement('chạy bộ') })).toHaveFocus();
  });

  it('explains what is missing on an empty statement', async () => {
    const user = userEvent.setup();
    renderAt('/identities', <IdentitiesScreen />);
    await user.click(screen.getByRole('button', { name: t.addIdentity }));
    await user.click(screen.getByRole('button', { name: copy.common.save }));
    expect(screen.getByRole('alert')).toHaveTextContent(t.statementMissing);
    expect(Object.keys(data().identities)).toHaveLength(2);
  });

  it('questions a statement that reads like a result, and keeps it on request', async () => {
    const user = userEvent.setup();
    renderAt('/identities', <IdentitiesScreen />);
    await user.click(screen.getByRole('button', { name: t.addIdentity }));
    await user.type(screen.getByRole('textbox', { name: copy.common.identityPrefix }), 'giảm 5 kg trước Tết{Enter}');
    expect(screen.getByText(t.outcomeWarning)).toBeInTheDocument();
    expect(Object.keys(data().identities)).toHaveLength(2);
    await user.click(screen.getByRole('button', { name: t.keepStatement }));
    expect(Object.values(data().identities).some((i) => i.statement === 'giảm 5 kg trước Tết')).toBe(true);
  });

  it('cancels the inline input and returns focus to "Thêm câu “Tôi là người…”"', async () => {
    const user = userEvent.setup();
    renderAt('/identities', <IdentitiesScreen />);
    await user.click(screen.getByRole('button', { name: t.addIdentity }));
    await user.click(screen.getByRole('button', { name: copy.common.cancel }));
    expect(screen.queryByRole('textbox')).not.toBeInTheDocument();
    expect(screen.getByRole('button', { name: t.addIdentity })).toHaveFocus();
  });

  it('shows the empty state with a primary that opens the input', async () => {
    const user = userEvent.setup();
    load(makeData({ identities: [] }));
    renderAt('/identities', <IdentitiesScreen />);
    expect(screen.getByText(t.empty)).toBeInTheDocument();
    await user.click(screen.getByRole('button', { name: t.writeFirst }));
    await user.type(screen.getByRole('textbox', { name: copy.common.identityPrefix }), 'đọc sách{Enter}');
    expect(Object.values(data().identities).map((i) => i.statement)).toEqual(['đọc sách']);
    expect(screen.queryByText(t.empty)).not.toBeInTheDocument();
  });

  it('the empty state, with no strokes "bên dưới" to point at, still says what a phiếu is', () => {
    load(makeData({ identities: [] }));
    renderAt('/identities', <IdentitiesScreen />);
    expect(screen.getByText(t.empty)).toBeInTheDocument();
    expect(screen.queryByText(t.lead)).not.toBeInTheDocument();
    expect(screen.getByText(t.leadNoStrokes)).toBeInTheDocument();
    expect(screen.getByRole('link', { name: t.why })).toBeInTheDocument();
  });

  it('with only archived people, the short lead explains the phiếu their totals count', async () => {
    load(
      makeData({
        identities: [makeIdentity({ id: 'old', statement: 'dậy sớm', archivedAt: NOW.toISOString() })],
        habits: [makeHabit({ id: 'h3', identityId: 'old', lifecycle: 'retired' })],
        checkIns: doneRange('h3', back(40), back(38)),
      }),
    );
    renderAt('/identities', <IdentitiesScreen />);
    expect(screen.getByText(t.leadNoStrokes)).toBeInTheDocument();
    await userEvent.setup().click(screen.getByRole('button', { name: t.archivedGroup }));
    expect(screen.getByRole('link', { name: `${t.statement('dậy sớm')} ${t.total(3)}` })).toBeInTheDocument();
  });

  it('keeps archived people in a collapsed "Đã cất" group with their totals', async () => {
    const user = userEvent.setup();
    load(
      seed({
        identities: [makeIdentity({ id: 'old', statement: 'dậy sớm', order: 3, archivedAt: NOW.toISOString() })],
        habits: [makeHabit({ id: 'h3', identityId: 'old', lifecycle: 'retired' })],
        checkIns: doneRange('h3', back(40), back(38)),
      }),
    );
    renderAt('/identities', <IdentitiesScreen />);
    expect(screen.queryByRole('region', { name: t.statement('dậy sớm') })).not.toBeInTheDocument();
    const toggle = screen.getByRole('button', { name: t.archivedGroup });
    expect(toggle).toHaveAttribute('aria-expanded', 'false');
    expect(screen.queryByRole('link', { name: /dậy sớm/ })).not.toBeInTheDocument();
    await user.click(toggle);
    const row = screen.getByRole('link', { name: `${t.statement('dậy sớm')} ${t.total(3)}` });
    expect(row).toHaveAttribute('href', '#/identities/old');
  });
});

describe('T2a identity detail', () => {
  it('redirects an unknown id to the list', () => {
    const { location } = renderAt('/identities/nope', <IdentityDetail id="nope" />);
    expect(location.history.at(-1)).toBe('/identities');
  });

  it('saves the statement and the desired outcome', async () => {
    const user = userEvent.setup();
    renderAt('/identities/ident', <IdentityDetail id="ident" />);
    expect(screen.getByRole('heading', { level: 1, name: t.statement('đọc sách') })).toBeInTheDocument();
    const input = screen.getByRole('textbox', { name: copy.common.identityPrefix });
    await user.clear(input);
    await user.type(input, 'đọc sách mỗi tối');
    await user.click(screen.getByRole('button', { name: t.detail.outcomeToggle }));
    const outcome = screen.getByRole('textbox', { name: t.detail.outcomeLabel });
    expect(outcome).toHaveFocus();
    await user.type(outcome, 'đọc hết 12 cuốn');
    await user.click(screen.getByRole('button', { name: copy.common.save }));
    expect(data().identities.ident).toMatchObject({ statement: 'đọc sách mỗi tối', desiredOutcome: 'đọc hết 12 cuốn' });
    expect(useUIStore.getState().toast?.text).toBe(t.detail.saved);
    expect(screen.getByRole('heading', { level: 1, name: t.statement('đọc sách mỗi tối') })).toBeInTheDocument();
  });

  it('focuses the title on open, and keeps focus in the form after a save renames the person', async () => {
    const user = userEvent.setup();
    renderAt('/identities/ident', <IdentityDetail id="ident" />);
    expect(screen.getByRole('heading', { level: 1, name: t.statement('đọc sách') })).toHaveFocus();
    const input = screen.getByRole('textbox', { name: copy.common.identityPrefix });
    await user.clear(input);
    await user.type(input, 'viết mỗi ngày{Enter}');
    expect(data().identities.ident?.statement).toBe('viết mỗi ngày');
    expect(screen.getByRole('heading', { level: 1, name: t.statement('viết mỗi ngày') })).not.toHaveFocus();
    expect(document.activeElement).not.toBe(document.body);
  });

  it('lists the habits and starts a new one for this person', async () => {
    const user = userEvent.setup();
    renderAt('/identities/ident', <IdentityDetail id="ident" />);
    expect(screen.getByRole('link', { name: /mở sách, đọc 1 trang/ })).toHaveAttribute('href', '#/habit/h1');
    await user.click(screen.getByRole('button', { name: t.addHabit }));
    expect(startHabit).toHaveBeenCalledWith({ identity: { existingId: 'ident' } });
  });

  it('explains why a person with habits cannot be put away', async () => {
    const user = userEvent.setup();
    renderAt('/identities/ident', <IdentityDetail id="ident" />);
    await user.click(screen.getByRole('button', { name: t.detail.archive }));
    const dialog = screen.getByRole('dialog');
    expect(dialog).toHaveTextContent(t.detail.archiveBlockedTitle(1));
    expect(dialog).toHaveTextContent(t.detail.archiveBlockedBody);
    expect(within(dialog).queryByRole('button', { name: t.detail.archive })).not.toBeInTheDocument();
    await user.click(within(dialog).getByRole('button', { name: copy.common.understood }));
    expect(data().identities.ident?.archivedAt).toBeUndefined();
  });

  it('puts a person away after confirming, and brings them back', async () => {
    const user = userEvent.setup();
    // The votes came from a habit that has since been let go.
    load(seed({}, [{ ...H1, lifecycle: 'retired' }, H2]));
    renderAt('/identities/ident', <IdentityDetail id="ident" />);
    await user.click(screen.getByRole('button', { name: t.detail.archive }));
    const dialog = screen.getByRole('dialog');
    expect(dialog).toHaveTextContent(t.detail.archiveTitle);
    expect(dialog).toHaveTextContent(t.detail.archiveBody);
    await user.click(within(dialog).getByRole('button', { name: t.detail.archive }));
    expect(data().identities.ident?.archivedAt).toBeDefined();
    expect(screen.getByText(t.detail.archivedNote)).toBeInTheDocument();
    // Votes stay with the archived person.
    expect(screen.getByText(t.total(10))).toBeInTheDocument();
    const restore = screen.getByRole('button', { name: t.detail.restore });
    expect(restore).toHaveFocus();
    await user.click(restore);
    expect(data().identities.ident?.archivedAt).toBeUndefined();
    expect(screen.getByRole('button', { name: t.detail.archive })).toBeInTheDocument();
  });
});

describe('T2 plan rows (SPEC §13.2)', () => {
  const PHONE = makePlan({
    id: 'p-phone',
    entryId: 'phone',
    identityId: 'health',
    events: [avoidedEvent(back(2)), avoidedEvent(back(1)), slipEvent(back(1)), avoidedEvent(back(0))],
  });
  const TV = makePlan({ id: 'p-tv', entryId: 'tv' });
  const SNACK = makePlan({ id: 'p-snack', entryId: 'snack', identityId: 'old', events: [avoidedEvent(back(0))] });
  const OLD = makeIdentity({ id: 'old', statement: 'dậy sớm', order: 3, archivedAt: NOW.toISOString() });

  const planButton = (label: string, n: number) =>
    screen.getByRole('button', { name: `${t.planRow(label)} ${t.planSub(n)}` });

  it('lists a live plan under its identity, after the habits, and opens its sheet', async () => {
    const user = userEvent.setup();
    load(seed({ plans: [PHONE] }));
    const { location } = renderAt('/identities', <IdentitiesScreen />);
    const section = screen.getByRole('region', { name: t.statement('giữ sức khỏe') });
    const row = within(section).getByRole('button', { name: /^Bớt: Lướt điện thoại trên giường/ });
    // Slips never lower the count.
    expect(row).toHaveTextContent(t.planSub(3));
    // After the habit rows, before "Thêm thói quen cho người này".
    const order = Array.from(section.querySelectorAll('a, button'), (el) => el.textContent ?? '');
    const at = (text: string) => order.findIndex((x) => x.includes(text));
    expect(at('Trải thảm')).toBeLessThan(at(t.planRow('Lướt điện thoại trên giường')));
    expect(at(t.planRow('Lướt điện thoại trên giường'))).toBeLessThan(at(t.addHabit));
    expect(within(screen.getByRole('region', { name: t.statement('đọc sách') })).queryByText(/^Bớt:/)).toBeNull();
    // Every plan has an identity, so there is no "Đang bớt" group.
    expect(screen.queryByRole('heading', { name: t.plansHeading })).not.toBeInTheDocument();

    await user.click(row);
    expect(location.history.at(-1)).toBe('/break/p-phone');
  });

  it('puts plans without an identity, or with an archived one, in a final "Đang bớt" group', async () => {
    const user = userEvent.setup();
    load(seed({ identities: [OLD], plans: [SNACK, PHONE, TV] }));
    const { location } = renderAt('/identities', <IdentitiesScreen />);
    const group = screen.getByRole('region', { name: t.plansHeading });
    expect(within(group).getAllByRole('button').map((b) => b.textContent)).toEqual([
      `${t.planRow('Xem YouTube trên sofa')} ${t.planSub(0)}`,
      `${t.planRow('Ăn vặt buổi tối')} ${t.planSub(1)}`,
    ]);
    // After the identities and "Thêm câu “Tôi là người…”", before "Nhìn lại" and "Đã cất".
    const headings = screen.getAllByRole('heading', { level: 2 }).map((h) => h.textContent);
    expect(headings.slice(-3)).toEqual([t.plansHeading, r.heading, t.archivedGroup]);
    expect(
      screen.getByRole('button', { name: t.addIdentity }).compareDocumentPosition(group) &
        Node.DOCUMENT_POSITION_FOLLOWING,
    ).toBeTruthy();

    await user.click(planButton('Xem YouTube trên sofa', 0));
    expect(location.history.at(-1)).toBe('/break/p-tv');
  });

  it('leaves out ended plans and plans whose entry was deleted', () => {
    const data = seed({
      plans: [
        { ...PHONE, status: 'ended', endedAt: NOW.toISOString(), reviewOn: undefined },
        makePlan({ id: 'p-gone', entryId: 'gone' }),
      ],
    });
    const gone = makeEntry({ id: 'gone', label: 'Lướt Facebook', rating: '-', archivedAt: NOW.toISOString() });
    load({ ...data, entries: { ...data.entries, gone } });
    renderAt('/identities', <IdentitiesScreen />);
    expect(screen.queryByText(/^Bớt:/)).not.toBeInTheDocument();
    expect(screen.queryByRole('heading', { name: t.plansHeading })).not.toBeInTheDocument();
  });

  it('shows the "Đang bớt" group under the empty state when no identity exists yet', () => {
    const minus = makeEntry({ id: 'minus', label: 'Lướt điện thoại', rating: '-' });
    load(makeData({ identities: [], entries: [wake(), minus, sleep()], plans: [makePlan({ id: 'p1' })] }));
    renderAt('/identities', <IdentitiesScreen />);
    expect(screen.getByText(t.empty)).toBeInTheDocument();
    const group = screen.getByRole('region', { name: t.plansHeading });
    expect(within(group).getByText(t.planRow('Lướt điện thoại'))).toBeInTheDocument();
  });
});

/** The list a disclosure button controls. */
function controlled(toggle: HTMLElement): HTMLElement {
  const id = toggle.getAttribute('aria-controls');
  const el = id ? document.getElementById(id) : null;
  if (!el) throw new Error('no controlled list');
  return el;
}

describe('T2 Nhìn lại (SPEC §14.4 T2)', () => {
  const topRow = () => screen.queryByRole('button', { name: /^Nhìn lại tuần/ });
  const reflectRegion = () => screen.getByRole('region', { name: r.heading });
  const historyToggle = () => screen.getByRole('button', { name: r.history });

  it('shows "Nhìn lại tuần" for the review week under the phieu link, and opens R1 recording where it came from', async () => {
    const user = userEvent.setup();
    vi.mocked(reviewDomain.canOpenReview).mockReturnValue(true);
    window.history.replaceState({ nepDepth: 2 }, '');
    const { location } = renderAt('/identities', <IdentitiesScreen />);
    expect(reviewDomain.reviewWeek).toHaveBeenCalledWith(TODAY);
    expect(reviewDomain.canOpenReview).toHaveBeenCalledWith(data(), WEEK, TODAY);

    const row = screen.getByRole('button', { name: `${r.topRow} ${r.topSub('12/10', '18/10')}` });
    const why = screen.getByRole('link', { name: t.why });
    const first = screen.getByRole('region', { name: t.statement('đọc sách') });
    expect(why.compareDocumentPosition(row) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(row.compareDocumentPosition(first) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();

    await user.click(row);
    expect(location.history.at(-1)).toBe('/review/2026-10-12');
    // useOpenReview: S3's Xong unwinds to this depth after a re-run started from R1.
    expect(location.state).toMatchObject({ reviewBase: 2, nepDepth: 3 });
  });

  it('shows no top row while the review week cannot open', () => {
    renderAt('/identities', <IdentitiesScreen />);
    expect(topRow()).not.toBeInTheDocument();
  });

  it('hides the top row once the week is saved, even with nothing written', () => {
    vi.mocked(reviewDomain.canOpenReview).mockReturnValue(true);
    load({ ...seed(), weeklyReviews: { [WEEK]: weekReview(WEEK) } });
    renderAt('/identities', <IdentitiesScreen />);
    expect(topRow()).not.toBeInTheDocument();
  });

  it('keeps the top row after "Để sau" on Ngày: only the pushed offer is dismissed', () => {
    vi.mocked(reviewDomain.canOpenReview).mockReturnValue(true);
    const base = seed();
    load({ ...base, progress: { ...base.progress, reviewDismissedWeek: WEEK } });
    renderAt('/identities', <IdentitiesScreen />);
    expect(topRow()).toBeInTheDocument();
  });

  it('offers the re-run with "Chưa có lần nào" before any run, and starts it from this depth', async () => {
    const user = userEvent.setup();
    window.history.replaceState({ nepDepth: 1 }, '');
    const { location } = renderAt('/identities', <IdentitiesScreen />);
    expect(within(reflectRegion()).getByRole('heading', { level: 2, name: r.heading })).toBeInTheDocument();
    const day = within(reflectRegion()).getByRole('button', { name: `${r.day} ${r.dayNever}` });
    await user.click(day);
    expect(location.history.at(-1)).toBe('/scorecard/again');
    expect(location.state).toMatchObject({ rerunBase: 1, nepDepth: 2 });
  });

  it('dates the re-run row with the latest run', () => {
    vi.mocked(runDomain.latestRun).mockReturnValue(run('r1', '2026-09-19'));
    renderAt('/identities', <IdentitiesScreen />);
    expect(runDomain.latestRun).toHaveBeenCalledWith(data());
    expect(
      within(reflectRegion()).getByRole('button', { name: `${r.day} ${r.daySub('19/09/2026')}` }),
    ).toBeInTheDocument();
  });

  it('leaves "Các lần nhìn lại trước" out while there is nothing to list', () => {
    renderAt('/identities', <IdentitiesScreen />);
    expect(screen.queryByRole('button', { name: r.history })).not.toBeInTheDocument();
  });

  it('keeps "Các lần nhìn lại trước" collapsed, then lists weeks and runs in history order', async () => {
    const user = userEvent.setup();
    vi.mocked(reviewDomain.reflectHistory).mockReturnValue([
      { kind: 'run', run: run('r2', '2026-10-11') },
      { kind: 'week', review: weekReview('2026-10-05', { next: 'Giãn cơ ngay khi thay quần áo' }) },
      { kind: 'run', run: run('r1', '2026-09-19') },
    ]);
    renderAt('/identities', <IdentitiesScreen />);
    expect(screen.getByRole('heading', { level: 3, name: r.history })).toBeInTheDocument();
    const toggle = historyToggle();
    expect(toggle).toHaveAttribute('aria-expanded', 'false');
    expect(screen.queryByRole('button', { name: r.historyRun('11/10/2026') })).not.toBeInTheDocument();

    await user.click(toggle);
    expect(toggle).toHaveAttribute('aria-expanded', 'true');
    expect(toggle).toHaveFocus();
    const list = controlled(toggle);
    expect(list.tagName).toBe('UL');
    expect(within(list).getAllByRole('button').map((b) => b.textContent)).toEqual([
      r.historyRun('11/10/2026'),
      r.historyWeek('05/10', '11/10'),
      r.historyRun('19/09/2026'),
    ]);

    await user.click(toggle);
    expect(toggle).toHaveAttribute('aria-expanded', 'false');
    expect(screen.queryByRole('button', { name: r.historyWeek('05/10', '11/10') })).not.toBeInTheDocument();
  });

  it('reopens a past week through the R1 opener and a run on S3', async () => {
    const user = userEvent.setup();
    vi.mocked(reviewDomain.reflectHistory).mockReturnValue([
      { kind: 'week', review: weekReview('2026-10-05', { hard: 'Hai tối về muộn' }) },
      { kind: 'run', run: run('r1', '2026-09-19') },
    ]);
    const { location } = renderAt('/identities', <IdentitiesScreen />);
    await user.click(historyToggle());

    await user.click(screen.getByRole('button', { name: r.historyWeek('05/10', '11/10') }));
    expect(location.history.at(-1)).toBe('/review/2026-10-05');
    expect(location.state).toMatchObject({ reviewBase: 0, nepDepth: 1 });

    window.history.replaceState(null, '');
    await user.click(screen.getByRole('button', { name: r.historyRun('19/09/2026') }));
    expect(location.history.at(-1)).toBe('/scorecard/runs/r1');
  });

  it('shows "Nhìn lại" in the empty state too, before "Đã cất"', () => {
    load(
      makeData({
        identities: [makeIdentity({ id: 'old', statement: 'dậy sớm', archivedAt: NOW.toISOString() })],
      }),
    );
    renderAt('/identities', <IdentitiesScreen />);
    expect(screen.getByText(t.empty)).toBeInTheDocument();
    const headings = screen.getAllByRole('heading', { level: 2 }).map((h) => h.textContent);
    expect(headings).toEqual([r.heading, t.archivedGroup]);
  });
});

describe('T2 Nhìn lại over the review and run domains (SPEC §14.6)', () => {
  beforeEach(async () => {
    const review = await vi.importActual<typeof import('../../domain/review')>('../../domain/review');
    const runs = await vi.importActual<typeof import('../../domain/scorecardRuns')>('../../domain/scorecardRuns');
    vi.mocked(reviewDomain.reviewWeek).mockImplementation(review.reviewWeek);
    vi.mocked(reviewDomain.canOpenReview).mockImplementation(review.canOpenReview);
    vi.mocked(reviewDomain.reflectHistory).mockImplementation(review.reflectHistory);
    vi.mocked(runDomain.latestRun).mockImplementation(runs.latestRun);
  });

  /** seed() after onboarding, with the given reviews, runs and progress fields. */
  function reflecting(over: Partial<Pick<AppData, 'weeklyReviews' | 'scorecardRuns'>> & { dismissed?: DateKey } = {}) {
    const base = seed();
    return {
      ...base,
      progress: {
        ...base.progress,
        onboardingStep: 'done' as const,
        ...(over.dismissed ? { reviewDismissedWeek: over.dismissed } : {}),
      },
      weeklyReviews: over.weeklyReviews ?? {},
      scorecardRuns: over.scorecardRuns ?? {},
    };
  }

  it('on a Thursday: last week on top, the latest run, and the history newest first without the baseline', async () => {
    const user = userEvent.setup();
    load(
      reflecting({
        weeklyReviews: {
          '2026-10-05': weekReview('2026-10-05', { next: 'Giãn cơ ngay khi thay quần áo' }),
          // Saved without a note: no history row.
          '2026-09-28': weekReview('2026-09-28'),
        },
        scorecardRuns: {
          base: run('base', '2026-09-01', 'baseline'),
          r2: run('r2', '2026-09-22'),
          r1: run('r1', '2026-10-11'),
        },
      }),
    );
    renderAt('/identities', <IdentitiesScreen />);
    expect(screen.getByRole('button', { name: `${r.topRow} ${r.topSub('12/10', '18/10')}` })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: `${r.day} ${r.daySub('11/10/2026')}` })).toBeInTheDocument();

    const toggle = screen.getByRole('button', { name: r.history });
    await user.click(toggle);
    const list = controlled(toggle);
    // The run of 11/10 comes before the week that ends that day.
    expect(within(list).getAllByRole('button').map((b) => b.textContent)).toEqual([
      r.historyRun('11/10/2026'),
      r.historyWeek('05/10', '11/10'),
      r.historyRun('22/09/2026'),
    ]);
  });

  it('on a Sunday the top row is this week, ending today', () => {
    // Local wall-clock time, so the logical Sunday holds in any TZ.
    setFixedNow(new Date(2026, 9, 25, 10, 0));
    load(reflecting());
    renderAt('/identities', <IdentitiesScreen />);
    expect(screen.getByRole('button', { name: `${r.topRow} ${r.topSub('19/10', '25/10')}` })).toBeInTheDocument();
  });

  it('hides the top row once the week is saved, and ignores a dismissed offer', () => {
    load(reflecting({ weeklyReviews: { [WEEK]: weekReview(WEEK) } }));
    const saved = renderAt('/identities', <IdentitiesScreen />);
    expect(screen.queryByRole('button', { name: /^Nhìn lại tuần/ })).not.toBeInTheDocument();
    // Saved with nothing written: no history row either.
    expect(screen.queryByRole('button', { name: r.history })).not.toBeInTheDocument();
    saved.unmount();

    load(reflecting({ dismissed: WEEK }));
    renderAt('/identities', <IdentitiesScreen />);
    expect(screen.getByRole('button', { name: /^Nhìn lại tuần/ })).toBeInTheDocument();
  });

  it('shows no top row before a week is reviewable (first habit started on that Saturday)', () => {
    const saturday = makeHabit({ id: 'h1', identityId: 'ident', startDate: '2026-10-17' });
    const base = makeData({ identities: [makeIdentity({ id: 'ident' })], habits: [saturday] });
    load({ ...base, progress: { ...base.progress, onboardingStep: 'done' } });
    renderAt('/identities', <IdentitiesScreen />);
    expect(screen.queryByRole('button', { name: /^Nhìn lại tuần/ })).not.toBeInTheDocument();
    expect(screen.getByRole('button', { name: `${r.day} ${r.dayNever}` })).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: r.history })).not.toBeInTheDocument();
  });
});
