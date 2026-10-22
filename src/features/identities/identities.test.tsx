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
  wake,
} from '../../domain/testFactories';
import type { AppData, BreakPlan, CheckIn, Habit, Identity } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { useAppStore } from '../../store/appStore';
import { useUIStore } from '../../store/uiStore';
import { IdentitiesScreen } from './IdentitiesScreen';
import { IdentityDetail } from './IdentityDetail';

const startHabit = vi.fn();
vi.mock('../wizard/start', () => ({ useStartHabit: () => startHabit, useStartReanchor: () => vi.fn() }));

const t = copy.identities;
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

beforeEach(() => {
  setFixedNow(NOW);
  startHabit.mockReset();
  useUIStore.setState({ toast: null });
  load(seed());
});

afterEach(() => setFixedNow(null));

describe('T2 Bạn đang trở thành', () => {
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

  it('links the statement to the detail and "Vì sao?" to the phieu card', async () => {
    const user = userEvent.setup();
    const { location } = renderAt('/identities', <IdentitiesScreen />);
    expect(screen.getByRole('link', { name: t.statement('đọc sách') })).toHaveAttribute('href', '#/identities/ident');
    await user.click(screen.getByRole('link', { name: copy.common.why }));
    expect(location.history.at(-1)).toBe('/about/phieu');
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

  it('cancels the inline input and returns focus to "Thêm một người"', async () => {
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
    // After the identities and "Thêm một người", before "Đã cất".
    const headings = screen.getAllByRole('heading', { level: 2 }).map((h) => h.textContent);
    expect(headings.slice(-2)).toEqual([t.plansHeading, t.archivedGroup]);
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
