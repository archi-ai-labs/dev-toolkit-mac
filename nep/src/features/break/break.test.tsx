import { act, cleanup, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import type { ReactNode } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { vi as copy } from '../../copy/vi';
import { appData, avoided, byId, done, entry, habit, identity, keyed, plan, planTask, slip } from '../../domain/__fixtures__/builders';
import type { AppData, BreakPlan, Habit, PlanEvent } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { depthNow, navState } from '../../app/routes';
import { revertUndo, useAppStore } from '../../store/appStore';
import { at, hashPath, renderApp, resetStores, settle, topDialog } from '../../test/appHarness';
import { useUIStore } from '../../store/uiStore';
import { ContractCard } from './ContractCard';
import { PlanReflect } from './PlanReflect';
import { PlanSheet } from './PlanSheet';

const startBreak = vi.fn();
const startReplacement = vi.fn();
vi.mock('./start', () => ({ useStartBreak: () => startBreak, useStartReplacement: () => startReplacement }));
const shareText = vi.fn();
vi.mock('../../platform/device', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../../platform/device')>()),
  shareText: (title: string, text: string) => shareText(title, text) as Promise<string>,
}));

const b = copy.breakPlan;
const s = b.sheet;
const TODAY = '2026-10-22'; // a Thursday
const NOW = new Date(2026, 9, 22, 7, 40);

const ENTRIES = byId(
  entry('wake', { role: 'wake', label: 'Chuông báo thức reo', kind: 'event', timeMin: 390, order: 1000, rating: '=' }),
  entry('e1', { label: 'Lướt điện thoại trên giường', timeMin: 392, order: 2000, location: 'phòng ngủ', rating: '-' }),
  entry('e2', { label: 'Đánh răng', timeMin: 410, order: 3000, rating: '+' }),
  entry('e13', { label: 'Ăn tối', timeMin: 1140, order: 4000, location: 'bàn ăn', rating: '=' }),
  entry('e14', { label: 'Xem YouTube trên sofa', timeMin: 1170, order: 5000, rating: '-' }),
  entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1410, order: 1_000_000, rating: '-' }),
);

const avoidedDays = (...days: [string, number][]): PlanEvent[] =>
  days.flatMap(([date, n]) => Array.from({ length: n }, (_, i) => avoided(date, i)));

/** Demo P1 (SPEC §13.8): review due, no check, one recovery. */
const P1 = plan('p1', {
  entryId: 'e1',
  identityId: 'i1',
  startDate: '2026-10-13',
  reviewOn: '2026-10-20',
  statement: { kind: 'iAmNot', text: 'lướt điện thoại trước khi ra khỏi giường' },
  cue: { precedingEntryId: 'wake', feelings: ['tired'] },
  need: 'rest',
  invisible: [planTask('p1-t1', 'Chuyển cục sạc ra khỏi phòng ngủ', { doneAt: '2026-10-14T12:00:00.000Z' })],
  difficult: [planTask('p1-t2', 'Đăng xuất mạng xã hội, không lưu mật khẩu', { doneAt: '2026-10-15T12:00:00.000Z' })],
  unattractive: { pointAndCall: 'Mình sắp lướt điện thoại. Việc này sẽ khiến mình dậy muộn.' },
  events: [
    ...avoidedDays(['2026-10-13', 2], ['2026-10-14', 2], ['2026-10-15', 2], ['2026-10-16', 2], ['2026-10-17', 1]),
    slip('2026-10-18', 'vừa tắt báo thức'),
    ...avoidedDays(['2026-10-19', 2], ['2026-10-20', 2], ['2026-10-21', 1]),
  ],
});

/** Demo P2: two slips in a row, a pending task, a contract with Lan. */
const P2 = plan('p2', {
  entryId: 'e14',
  identityId: 'i2',
  startDate: '2026-10-17',
  reviewOn: '2026-10-24',
  cue: { precedingEntryId: 'e13', feelings: [] },
  need: 'stress',
  invisible: [],
  difficult: [planTask('p2-t1', 'Tắt tự động phát tập tiếp theo')],
  unsatisfying: { partner: 'Lan', consequence: 'rửa bát cả tuần' },
  events: [
    avoided('2026-10-17'),
    avoided('2026-10-18'),
    slip('2026-10-20', 'vừa ăn tối xong'),
    slip('2026-10-21', 'mệt sau giờ làm'),
  ],
});

function day(plans: BreakPlan[], over: Partial<AppData> = {}): AppData {
  const base = appData();
  return appData({
    identities: byId(identity('i1', { statement: 'giữ sức khỏe' }), identity('i2', { statement: 'đọc sách', order: 2 })),
    entries: ENTRIES,
    breakPlans: byId(...plans),
    progress: { ...base.progress, onboardingStep: 'done', ratedAt: '2026-10-01T00:00:00.000Z' },
    ...over,
  });
}

function load(data: AppData) {
  useAppStore.setState({ status: 'ready', profile: 'real', data, undo: null, saveState: 'idle', storageKind: 'indexeddb' });
}

function mount(path: string, ui: ReactNode) {
  const location = memoryLocation({ path, record: true });
  render(<Router hook={location.hook}>{ui}</Router>);
  return location;
}

function openSheet(data: AppData, id: string) {
  load(data);
  const onClose = vi.fn();
  const location = mount(`/break/${id}`, <PlanSheet id={id} onClose={onClose} />);
  return { location, onClose };
}

const store = () => useAppStore.getState().data;
const planOf = (id: string) => {
  const p = store().breakPlans[id];
  if (!p) throw new Error(`no plan ${id}`);
  return p;
};
const toastText = () => useUIStore.getState().toast?.text;
const toastActions = () => useUIStore.getState().toast?.actions?.map((a) => a.label) ?? [];
const sheet = () => screen.getAllByRole('dialog')[0] as HTMLElement;
const dialogNamed = (name: string) => screen.getByRole('dialog', { name });
const section = (heading: string) => {
  const h = screen.getByRole('heading', { name: heading });
  const el = h.closest('section');
  if (!el) throw new Error(`no section for ${heading}`);
  return el;
};

beforeEach(() => {
  setFixedNow(NOW);
  startBreak.mockReset();
  startReplacement.mockReset();
  shareText.mockReset();
  window.history.replaceState(null, '');
  useUIStore.setState({ toast: null, confirm: null, justEndedPlanId: null, insertion: null, expandedRuns: new Set() });
});
afterEach(() => setFixedNow(null));

// ---------------------------------------------------------------------------------------------

const st = s.status;
/** An item of the main page, named by its page. */
const item = (page: keyof typeof s.pages) => screen.getByRole('link', { name: s.pages[page] });
/** Opens a page of the sheet from its item on the main page. */
const openPage = (page: keyof typeof s.pages) => userEvent.click(item(page));
const region = (name: string) => screen.getByRole('region', { name });
/** The big number on Tiến độ, as read: "14 lần đã tránh". */
const countText = () => screen.getByText(s.avoidedUnit).parentElement?.textContent;
const ENDED = { status: 'ended' as const, reviewOn: undefined, endedAt: '2026-10-21T03:00:00.000Z' };

describe('B1 main page and Tiến độ', () => {
  it('titles the sheet, says what comes right before, and lists the four pages with a line each', () => {
    openSheet(day([P1]), 'p1');
    expect(screen.getByRole('heading', { level: 2, name: 'Bớt: Lướt điện thoại trên giường' })).toBeInTheDocument();
    expect(screen.getByText(s.cueRow('Chuông báo thức reo, 06:30'))).toBeInTheDocument();
    expect(screen.getAllByRole('link').map((a) => a.getAttribute('aria-label'))).toEqual(Object.values(s.pages));
    expect(item('tien-do')).toHaveAccessibleDescription('Đã tránh 14 lần');
    // P1 hides, blocks and has a sentence to say; the contract is the one way left, in yellow.
    expect(item('cach-bot')).toHaveAccessibleDescription(`${st.leversMore} ${st.leversPending(1)}`);
    expect(item('thay-the')).toHaveAccessibleDescription(st.replacementNone);
    expect(item('chinh')).toHaveAccessibleDescription(st.manage);
    expect(document.body.textContent).not.toMatch(/chuỗi|streak|phiếu/i);
  });

  it('says when every way is in use, then names the tasks still open', () => {
    const all = { ...P2, invisible: [planTask('p2-t2', 'Để điều khiển ngoài phòng khách')], unattractive: { reframe: 'Có thời gian đọc sách' } };
    openSheet(day([all]), 'p2');
    expect(item('cach-bot')).toHaveAccessibleDescription(st.leversTasks(2));
    cleanup();
    const finish = (t: (typeof all.invisible)[number]) => ({ ...t, doneAt: '2026-10-20T12:00:00.000Z' });
    openSheet(day([{ ...all, invisible: all.invisible.map(finish), difficult: all.difficult.map(finish) }]), 'p2');
    expect(item('cach-bot')).toHaveAccessibleDescription(st.leversAll);
  });

  it('Tiến độ shows the total and the recoveries; a page goes back with its button, focus on its item', async () => {
    const { location } = openSheet(day([P1]), 'p1');
    await openPage('tien-do');
    expect(location.history?.at(-1)).toBe('/break/p1/tien-do');
    expect(screen.getByRole('heading', { level: 2, name: s.pages['tien-do'] })).toBeInTheDocument();
    expect(countText()).toBe('14 lần đã tránh');
    expect(screen.getByText(s.recoveries(1))).toBeInTheDocument();
    expect(screen.queryByRole('heading', { name: s.today })).not.toBeInTheDocument();

    await userEvent.click(screen.getByRole('button', { name: s.backTo('Bớt: Lướt điện thoại trên giường') }));
    expect(location.history?.at(-1)).toBe('/break/p1');
    expect(document.activeElement).toBe(item('tien-do'));
  });

  it('hides the recoveries at zero', async () => {
    openSheet(day([plan('p3', { entryId: 'e1' })]), 'p3');
    expect(item('tien-do')).toHaveAccessibleDescription(st.avoided(0));
    await openPage('tien-do');
    expect(countText()).toBe('0 lần đã tránh');
    expect(screen.queryByText(/Tránh được ngay sau một lần lỡ làm/)).not.toBeInTheDocument();
  });

  it('sends an unknown plan to Ngày', () => {
    const { location } = openSheet(day([]), 'nope');
    expect(location.history?.at(-1)).toBe('/day');
    expect(screen.queryByRole('dialog')).not.toBeInTheDocument();
  });
});

describe('B1 Hôm nay', () => {
  it('Vừa tránh được logs one avoidance with the identity toast and Hoàn tác; Ghi nhầm takes it back', async () => {
    openSheet(day([P1]), 'p1');
    const today = section(s.today);
    await userEvent.click(within(today).getByRole('button', { name: s.avoid }));
    expect(planOf('p1').events.filter((e) => e.type === 'avoided' && e.date === TODAY)).toHaveLength(1);
    expect(toastText()).toBe(b.row.loggedFor(15, 'giữ sức khỏe'));
    expect(toastActions()).toEqual([copy.common.undo]);
    expect(item('tien-do')).toHaveAccessibleDescription('Đã tránh 15 lần');
    expect(within(today).getByText('Hôm nay đã tránh 1 lần.')).toBeInTheDocument();

    await userEvent.click(within(today).getByRole('button', { name: s.unlog }));
    expect(planOf('p1').events.filter((e) => e.type === 'avoided' && e.date === TODAY)).toHaveLength(0);
    expect(toastText()).toBe(s.unlogged);
    expect(within(today).queryByText(/Hôm nay đã tránh/)).not.toBeInTheDocument();
    // The button that was pressed is gone: focus waits on the section heading.
    expect(document.activeElement).toBe(within(today).getByRole('heading', { name: s.today }));
  });

  it('uses the plain toast without an active identity', async () => {
    openSheet(day([{ ...P1, identityId: undefined }]), 'p1');
    await userEvent.click(screen.getByRole('button', { name: s.avoid }));
    expect(toastText()).toBe('Đã ghi thêm một lần tránh được. Tổng cộng 15 lần.');
  });

  it('writes nothing past 20 a day and says so', async () => {
    const twenty = avoidedDays([TODAY, 20]);
    openSheet(day([plan('p3', { entryId: 'e1', events: twenty })]), 'p3');
    const before = store();
    await userEvent.click(screen.getByRole('button', { name: s.avoid }));
    expect(store()).toBe(before);
    expect(toastText()).toBe(b.row.cap);
  });

  it('Hôm nay lỡ làm logs the slip first, then asks for the cue with focus on the title', async () => {
    openSheet(day([P2]), 'p2');
    await userEvent.click(screen.getByRole('button', { name: s.slip }));
    expect(planOf('p2').events.filter((e) => e.type === 'slip' && e.date === TODAY)).toHaveLength(1);
    const dialog = dialogNamed(b.slipDialog.title);
    expect(within(dialog).getByText(b.slipDialog.body)).toBeInTheDocument();
    // The keyboard stays closed: focus is on the title, not the input.
    expect(document.activeElement).toBe(within(dialog).getByRole('heading', { name: b.slipDialog.title }));
    // P2 chose no feelings: all six are offered. The partner never appears here.
    const chips = within(within(dialog).getByRole('group', { name: b.slipDialog.suggestLabel })).getAllByRole('button');
    expect(chips.map((c) => c.textContent)).toEqual(['Mệt', 'Chán', 'Căng thẳng', 'Lo lắng', 'Cô đơn', 'Bình thường']);
    expect(dialog.textContent).not.toMatch(/Lan|rửa bát/);

    const input = within(dialog).getByRole('textbox', { name: b.slipDialog.editTitle });
    await userEvent.click(within(dialog).getByRole('button', { name: 'Mệt' }));
    expect(input).toHaveValue('mệt');
    await userEvent.click(within(dialog).getByRole('button', { name: 'Chán' }));
    expect(input).toHaveValue('mệt, chán');
    await userEvent.click(within(dialog).getByRole('button', { name: b.slipDialog.save }));

    expect(planOf('p2').events.find((e) => e.type === 'slip' && e.date === TODAY)?.cueNote).toBe('mệt, chán');
    expect(screen.queryByRole('dialog', { name: b.slipDialog.title })).not.toBeInTheDocument();
    const today = section(s.today);
    expect(within(today).getByText(s.slipLogged)).toBeInTheDocument();
    expect(within(today).getByText(s.slipNote('mệt, chán'))).toBeInTheDocument();
    expect(within(today).queryByRole('button', { name: s.slip })).not.toBeInTheDocument();
    // A slip never takes an avoidance away.
    expect(item('tien-do')).toHaveAccessibleDescription('Đã tránh 2 lần');
    expect(document.activeElement).toBe(within(today).getByRole('heading', { name: s.today }));
  });

  it('offers the plan feelings as chips, the sentence to say, and Bỏ qua keeps the slip without a note', async () => {
    openSheet(day([{ ...P1, cue: { precedingEntryId: 'wake', feelings: ['tired', 'stressed'] } }]), 'p1');
    await userEvent.click(screen.getByRole('button', { name: s.slip }));
    const dialog = dialogNamed(b.slipDialog.title);
    const chips = within(within(dialog).getByRole('group', { name: b.slipDialog.suggestLabel })).getAllByRole('button');
    expect(chips.map((c) => c.textContent)).toEqual(['Mệt', 'Căng thẳng']);
    expect(
      within(dialog).getByText('Lần tới, thử nói: “Mình sắp lướt điện thoại. Việc này sẽ khiến mình dậy muộn.”'),
    ).toBeInTheDocument();
    await userEvent.click(within(dialog).getByRole('button', { name: b.slipDialog.skip }));
    const today = planOf('p1').events.filter((e) => e.type === 'slip' && e.date === TODAY);
    expect(today).toHaveLength(1);
    expect(today[0]?.cueNote).toBeUndefined();
  });

  it('Sửa ghi chú edits today’s note, and Ghi nhầm, bỏ đi clears the slip with Hoàn tác', async () => {
    openSheet(day([{ ...P2, events: [...P2.events, slip(TODAY, 'vừa ăn tối xong')] }]), 'p2');
    const today = section(s.today);
    expect(within(today).getByText(s.slipNote('vừa ăn tối xong'))).toBeInTheDocument();

    await userEvent.click(within(today).getByRole('button', { name: s.slipEdit }));
    const dialog = dialogNamed(b.slipDialog.editTitle);
    const input = within(dialog).getByRole('textbox', { name: b.slipDialog.editTitle });
    expect(input).toHaveValue('vừa ăn tối xong');
    await userEvent.clear(input);
    await userEvent.type(input, 'xem xong một tập{Enter}');
    expect(planOf('p2').events.filter((e) => e.type === 'slip' && e.date === TODAY).map((e) => e.cueNote)).toEqual([
      'xem xong một tập',
    ]);

    await userEvent.click(within(section(s.today)).getByRole('button', { name: s.slipClear }));
    expect(planOf('p2').events.some((e) => e.type === 'slip' && e.date === TODAY)).toBe(false);
    expect(toastText()).toBe(s.slipCleared);
    expect(toastActions()).toEqual([copy.common.undo]);
    expect(within(section(s.today)).getByRole('button', { name: s.slip })).toBeInTheDocument();
    act(() => {
      revertUndo();
    });
    expect(planOf('p2').events.some((e) => e.type === 'slip' && e.date === TODAY)).toBe(true);
  });

  it('an emptied note on edit clears it', async () => {
    openSheet(day([{ ...P2, events: [...P2.events, slip(TODAY, 'vừa ăn tối xong')] }]), 'p2');
    await userEvent.click(screen.getByRole('button', { name: s.slipEdit }));
    const dialog = dialogNamed(b.slipDialog.editTitle);
    await userEvent.clear(within(dialog).getByRole('textbox'));
    await userEvent.click(within(dialog).getByRole('button', { name: b.slipDialog.save }));
    expect(planOf('p2').events.find((e) => e.type === 'slip' && e.date === TODAY)?.cueNote).toBeUndefined();
  });
});

describe('B1 due blocks', () => {
  it('two slips in a row: the check blames the plan, lists the pending task and both notes, and offers the levers', () => {
    openSheet(day([P2]), 'p2');
    const check = section(b.check.title);
    expect(within(check).getByText(b.check.sub)).toBeInTheDocument();
    expect(within(check).getByText(b.check.pending)).toBeInTheDocument();
    expect(within(check).getByRole('checkbox', { name: 'Tắt tự động phát tập tiếp theo' })).not.toBeChecked();
    expect(within(check).getByText(b.slipNotes('vừa ăn tối xong; mệt sau giờ làm'))).toBeInTheDocument();
    const buttons = within(check).getAllByRole('button');
    expect(buttons).toHaveLength(6);
    ['Khó thấy hơn', 'Kém hấp dẫn hơn', 'Khó làm hơn', 'Kém thỏa mãn hơn', b.check.replacement, b.check.later].forEach(
      (name, i) => expect(buttons[i]).toHaveAccessibleName(name),
    );
    // The partner stays on the contract row and card only.
    expect(check.textContent).not.toMatch(/Lan/);
    // The check wins over a review, and never shows on its own as the review block.
    expect(screen.queryByRole('heading', { name: s.reviewDue })).not.toBeInTheDocument();
  });

  it('says under each lever what it opens, as the button\'s description', () => {
    openSheet(day([P2]), 'p2');
    const check = section(b.check.title);
    for (const lever of ['hide', 'attract', 'block', 'contract'] as const) {
      const button = within(check).getByRole('button', { name: b.leverNames[lever] });
      expect(button).toHaveAccessibleDescription(b.leverHints[lever]);
      expect(within(button).getByText(b.leverHints[lever])).toBeVisible();
    }
  });

  it('a lever acks the check and opens its edit screen', async () => {
    const { location } = openSheet(day([P2]), 'p2');
    await userEvent.click(within(section(b.check.title)).getByRole('button', { name: 'Khó làm hơn' }));
    expect(planOf('p2').slipCheckAckOn).toBe('2026-10-21'); // the latest slip, not today
    expect(location.history?.at(-1)).toBe('/break/p2/edit/block');
  });

  it('Để sau acks the check and hides the block until a new slip', async () => {
    openSheet(day([P2]), 'p2');
    await userEvent.click(within(section(b.check.title)).getByRole('button', { name: b.check.later }));
    expect(planOf('p2').slipCheckAckOn).toBe('2026-10-21'); // the latest slip, not today
    expect(screen.queryByRole('heading', { name: b.check.title })).not.toBeInTheDocument();
    expect(document.activeElement).toBe(screen.getByRole('heading', { name: s.today }));
  });

  it('ticking a pending task in the check completes it with the toast', async () => {
    openSheet(day([P2]), 'p2');
    await userEvent.click(within(section(b.check.title)).getByRole('checkbox', { name: 'Tắt tự động phát tập tiếp theo' }));
    expect(planOf('p2').difficult[0]?.doneAt).toBeDefined();
    expect(toastText()).toBe('Đã xong. Từ giờ “Xem YouTube trên sofa” sẽ khó xảy ra hơn.');
    expect(within(section(b.check.title)).queryByText(b.check.pending)).not.toBeInTheDocument();
  });

  it('offers a replacement only while there is no live one', async () => {
    openSheet(day([P2]), 'p2');
    await userEvent.click(within(section(b.check.title)).getByRole('button', { name: b.check.replacement }));
    expect(startReplacement).toHaveBeenCalledWith('p2');
  });

  it('leaves the replacement out of the check when one is live', () => {
    openSheet(
      day([{ ...P2, replacementHabitId: 'h9' }], { habits: byId(habit('h9', { anchor: { type: 'entry', id: 'e13' } })) }),
      'p2',
    );
    expect(within(section(b.check.title)).queryByRole('button', { name: b.check.replacement })).not.toBeInTheDocument();
  });

  it('review due: Nhìn lại opens B3 marked as coming from the sheet', async () => {
    const { location } = openSheet(day([P1]), 'p1');
    const review = section(s.reviewDue);
    await userEvent.click(within(review).getByRole('button', { name: s.reviewOpen }));
    expect(location.history?.at(-1)).toBe('/break/p1/reflect');
    expect(location.state).toMatchObject({ fromPlanSheet: true });
  });

  it('review due: Để sau snoozes with the toast', async () => {
    openSheet(day([P1]), 'p1');
    await userEvent.click(within(section(s.reviewDue)).getByRole('button', { name: s.reviewLater }));
    expect(planOf('p1').reviewOn).toBe('2026-10-29');
    expect(toastText()).toBe(s.reviewSnoozed);
    expect(screen.queryByRole('heading', { name: s.reviewDue })).not.toBeInTheDocument();
  });

  it('shows neither block when nothing is due', () => {
    openSheet(day([plan('p3', { entryId: 'e1', startDate: '2026-10-20' })]), 'p3');
    expect(screen.queryByRole('heading', { name: s.reviewDue })).not.toBeInTheDocument();
    expect(screen.queryByRole('heading', { name: b.check.title })).not.toBeInTheDocument();
  });
});

describe('B1 Cách bớt', () => {
  const describedBy = (el: HTMLElement) => {
    const id = el.getAttribute('aria-describedby');
    return id ? document.getElementById(id)?.textContent : null;
  };

  it('lists the four ways in law order, each with Thêm cách or Sửa, the tasks and the contract', async () => {
    const { location } = openSheet(day([P2]), 'p2');
    await openPage('cach-bot');
    expect(location.history?.at(-1)).toBe('/break/p2/cach-bot');
    const levers = region(s.leversHeading);
    expect(within(levers).getByText(s.contractRow('Lan', 'rửa bát cả tuần'))).toBeInTheDocument();
    expect(within(levers).getByRole('checkbox', { name: 'Tắt tự động phát tập tiếp theo' })).not.toBeChecked();
    expect(within(levers).getAllByRole('button').map((x) => [x.textContent, describedBy(x)])).toEqual([
      [s.add, 'Khó thấy hơn'],
      [s.add, 'Kém hấp dẫn hơn'],
      [s.edit, 'Khó làm hơn'],
      [s.edit, 'Kém thỏa mãn hơn'],
      [s.contractMake, null],
    ]);
    for (const lever of ['hide', 'attract', 'block', 'contract'] as const) {
      expect(within(levers).getByText(b.leverHints[lever])).toBeInTheDocument();
    }
    await userEvent.click(within(levers).getByRole('button', { name: s.contractMake }));
    expect(location.history?.at(-1)).toBe('/break/p2/contract');
  });

  it('Thêm cách opens the edit screen of its way', async () => {
    const { location } = openSheet(day([P2]), 'p2');
    await openPage('cach-bot');
    await userEvent.click(within(region(s.leversHeading)).getAllByRole('button', { name: s.add })[0] as HTMLElement);
    expect(location.history?.at(-1)).toBe('/break/p2/edit/hide');
  });

  it('ticking a task says what it buys right under it, with no toast; unticking reopens it', async () => {
    openSheet(day([P2]), 'p2');
    await openPage('cach-bot');
    const box = () => within(region(s.leversHeading)).getByRole('checkbox', { name: 'Tắt tự động phát tập tiếp theo' });
    await userEvent.click(box());
    expect(planOf('p2').difficult[0]?.doneAt).toBeDefined();
    expect(toastText()).toBeUndefined();
    expect(within(region(s.leversHeading)).getByRole('status')).toHaveTextContent(b.row.taskDone('Xem YouTube trên sofa'));
    await userEvent.click(box());
    expect(planOf('p2').difficult[0]?.doneAt).toBeUndefined();
    expect(within(region(s.leversHeading)).getByRole('status')).toBeEmptyDOMElement();
  });

  it('shows the reframe and the sentence to say, one half of the contract, and no card button without a contract', async () => {
    const call = 'Mình sắp xem YouTube. Việc này sẽ khiến mình ngủ muộn.';
    openSheet(
      day([{ ...P2, unattractive: { reframe: 'Có thời gian đọc sách', pointAndCall: call }, unsatisfying: { consequence: 'rửa bát' } }]),
      'p2',
    );
    await openPage('cach-bot');
    const levers = region(s.leversHeading);
    expect(within(levers).getByText('Có thời gian đọc sách')).toBeInTheDocument();
    expect(within(levers).getByText(s.call(call))).toBeInTheDocument();
    expect(within(levers).getByText('Nếu không giữ được: rửa bát')).toBeInTheDocument();
    openSheetAgain(day([{ ...P2, unsatisfying: undefined }]), 'p2');
    await openPage('cach-bot');
    expect(within(region(s.leversHeading)).queryByRole('button', { name: s.contractMake })).not.toBeInTheDocument();
  });

  it('the why link under the ways opens the about card', async () => {
    const { location } = openSheet(day([P1]), 'p1');
    await openPage('cach-bot');
    await userEvent.click(screen.getByRole('link', { name: s.why }));
    expect(location.history?.at(-1)).toBe('/about/bot');
  });

  it('shows the partner only on the contract row', async () => {
    openSheet(day([P2]), 'p2');
    const withPartner = () =>
      Array.from(sheet().querySelectorAll('p, span, h2, h3, label'))
        .filter((el) => Array.from(el.childNodes).some((n) => n.nodeType === Node.TEXT_NODE && /\bLan\b/.test(n.textContent ?? '')))
        .map((el) => el.textContent);
    expect(withPartner()).toEqual([]);
    await openPage('cach-bot');
    expect(withPartner()).toEqual([s.contractRow('Lan', 'rửa bát cả tuần')]);
  });
});

/** Unmounts the previous render and opens another sheet. */
function openSheetAgain(data: AppData, id: string) {
  cleanup();
  return openSheet(data, id);
}

describe('B1 Thói quen thay thế', () => {
  it('asks for a replacement after the entry above, never after the plan entry', async () => {
    openSheet(day([P2]), 'p2');
    await openPage('thay-the');
    const rep = region(s.replacementHeading);
    expect(within(rep).getByText(s.replacementAsk('Ăn tối'))).toBeInTheDocument();
    await userEvent.click(within(rep).getByRole('button', { name: s.replacementAdd }));
    expect(startReplacement).toHaveBeenCalledWith('p2');
  });

  it('shows the live replacement as a habit row with its votes, and names it on the main page', async () => {
    const h9: Habit = habit('h9', { anchor: { type: 'entry', id: 'e13' }, location: '' });
    const { location } = openSheet(
      day([{ ...P2, replacementHabitId: 'h9' }], { habits: byId(h9), checkIns: keyed(done('h9', '2026-10-20'), done('h9', '2026-10-21')) }),
      'p2',
    );
    expect(item('thay-the')).toHaveAccessibleDescription('Mở sách, đọc 1 trang');
    await openPage('thay-the');
    const rep = region(s.replacementHeading);
    await userEvent.click(within(rep).getByRole('button', { name: /Sau khi ăn tối, tôi sẽ mở sách, đọc 1 trang\.\s*Số lần đã làm: 2/u }));
    expect(location.history?.at(-1)).toBe('/habit/h9');
  });

  it('says when nothing above can take a replacement', async () => {
    const entries = { ...ENTRIES };
    delete entries.wake;
    openSheet(day([P1], { entries }), 'p1');
    await openPage('thay-the');
    expect(within(region(s.replacementHeading)).getByText(s.replacementNone)).toBeInTheDocument();
  });
});

describe('B1 Chỉnh kế hoạch', () => {
  it('writes the loop from the entries, then who the user is becoming, each row opening its edit', async () => {
    const { location } = openSheet(day([{ ...P1, cue: { precedingEntryId: 'wake', feelings: ['tired', 'bored'], people: 'một mình' } }]), 'p1');
    await openPage('chinh');
    const loop = screen.getByRole('button', { name: s.loopHeading });
    expect(loop).toHaveAccessibleDescription(s.cueRow('Chuông báo thức reo, 06:30'));
    expect(screen.getByText('Cảm giác lúc đó: mệt, chán')).toBeInTheDocument();
    expect(screen.getByText('Nhu cầu: nghỉ cho đỡ mệt')).toBeInTheDocument();
    expect(screen.getByText('Ai ở cạnh: một mình')).toBeInTheDocument();
    // The plan's own statement comes before the linked identity.
    expect(screen.getByRole('button', { name: s.whoRow })).toHaveAccessibleDescription(
      'Tôi không phải người lướt điện thoại trước khi ra khỏi giường.',
    );
    expect(screen.getByRole('button', { name: s.editEntry })).toHaveAccessibleDescription(s.editEntrySub);
    expect(screen.getByRole('button', { name: s.end })).toHaveAccessibleDescription(s.endSub);

    await userEvent.click(loop);
    expect(location.history?.at(-1)).toBe('/break/p1/edit/cue');
    act(() => location.navigate('/break/p1/chinh'));
    await userEvent.click(screen.getByRole('button', { name: s.whoRow }));
    expect(location.history?.at(-1)).toBe('/break/p1/edit/who');
  });

  it('names the linked identity without a statement, and says when there is neither', async () => {
    openSheet(day([{ ...P1, statement: undefined }]), 'p1');
    await openPage('chinh');
    expect(screen.getByRole('button', { name: s.whoRow })).toHaveAccessibleDescription('Tôi là người giữ sức khỏe');
    openSheetAgain(day([plan('p3', { entryId: 'e1' })]), 'p3');
    await openPage('chinh');
    expect(screen.getByRole('button', { name: s.whoRow })).toHaveAccessibleDescription(s.whoNone);
  });

  it('uses the note for need "Khác"', async () => {
    openSheet(day([{ ...P1, need: 'other', needNote: 'cho có việc trong tay' }]), 'p1');
    await openPage('chinh');
    expect(screen.getByText('Nhu cầu: cho có việc trong tay')).toBeInTheDocument();
  });

  it('leaves the need row out for "Khác" with nothing typed, rather than "Nhu cầu: khác"', async () => {
    openSheet(day([{ ...P1, need: 'other', needNote: '  ' }]), 'p1');
    await openPage('chinh');
    expect(screen.getByRole('button', { name: s.loopHeading })).toHaveAccessibleDescription(s.cueRow('Chuông báo thức reo, 06:30'));
    expect(screen.queryByText(/^Nhu cầu:/u)).not.toBeInTheDocument();
    openSheetAgain(day([{ ...P1, need: 'other' }]), 'p1');
    await openPage('chinh');
    expect(screen.queryByText(/^Nhu cầu:/u)).not.toBeInTheDocument();
  });

  it('Sửa việc này opens the entry sheet', async () => {
    const { location } = openSheet(day([P1]), 'p1');
    await openPage('chinh');
    await userEvent.click(screen.getByRole('button', { name: s.editEntry }));
    expect(location.history?.at(-1)).toBe('/entry/e1');
  });
});

describe('B1 ending a plan', () => {
  const endTitle = 'Kết thúc kế hoạch bớt “Lướt điện thoại trên giường”?';

  it('Kết thúc kế hoạch asks first, then ends with Hoàn tác and switches to the read-only sheet', async () => {
    const { location } = openSheet(day([P1]), 'p1');
    await openPage('chinh');
    await userEvent.click(screen.getByRole('button', { name: s.end }));
    const dialog = dialogNamed(endTitle);
    expect(within(dialog).getByText(s.endBody)).toBeInTheDocument();
    await userEvent.click(within(dialog).getByRole('button', { name: s.endConfirm }));

    expect(planOf('p1').status).toBe('ended');
    expect(useUIStore.getState().justEndedPlanId).toBe('p1');
    expect(toastText()).toBe(s.ended);
    expect(toastActions()).toEqual([copy.common.undo]);
    // Back on the one page an ended plan has, with focus on the line that says so.
    expect(location.history?.at(-1)).toBe('/break/p1');
    expect(screen.getByRole('heading', { name: 'Kế hoạch đã kết thúc: Lướt điện thoại trên giường' })).toBeInTheDocument();
    const endedLine = screen.getByText('Đã kết thúc ngày 22/10/2026. Đã tránh 14 lần.');
    expect(document.activeElement).toBe(endedLine);
    // History mode: the statement, the sentence to say, the pile and the plan as text, no controls.
    expect(screen.getByText('Tôi không phải người lướt điện thoại trước khi ra khỏi giường.')).toBeInTheDocument();
    expect(screen.getByText('Nói thành tiếng: “Mình sắp lướt điện thoại. Việc này sẽ khiến mình dậy muộn.”')).toBeInTheDocument();
    expect(screen.getByText('Tổng cộng 14 lần')).toBeInTheDocument();
    expect(screen.getByText(s.recoveries(1))).toBeInTheDocument();
    expect(screen.queryByRole('heading', { name: s.today })).not.toBeInTheDocument();
    expect(screen.queryByRole('link')).not.toBeInTheDocument();
    expect(screen.queryByRole('checkbox')).not.toBeInTheDocument();
    expect(screen.queryByRole('button', { name: s.edit })).not.toBeInTheDocument();
    expect(screen.queryByRole('button', { name: s.add })).not.toBeInTheDocument();
    expect(within(region(s.leversHeading)).getByText('Chuyển cục sạc ra khỏi phòng ngủ')).toBeInTheDocument();
    expect(screen.getByRole('button', { name: s.rerate })).toBeInTheDocument();

    act(() => {
      revertUndo();
    });
    expect(planOf('p1').status).toBe('active');
    expect(screen.getByRole('heading', { name: 'Bớt: Lướt điện thoại trên giường' })).toBeInTheDocument();
  });

  it('Giữ lại keeps the plan', async () => {
    openSheet(day([P1]), 'p1');
    await openPage('chinh');
    await userEvent.click(screen.getByRole('button', { name: s.end }));
    await userEvent.click(within(dialogNamed(endTitle)).getByRole('button', { name: s.endKeep }));
    expect(planOf('p1').status).toBe('active');
    expect(screen.queryByRole('dialog', { name: /Kết thúc kế hoạch bớt/ })).not.toBeInTheDocument();
  });

  it('opens the end dialog when B3 asked for it, once', () => {
    window.history.replaceState({ nepDepth: 1, planEnd: true }, '');
    const { location } = openSheet(day([P1]), 'p1');
    expect(dialogNamed(endTitle)).toBeInTheDocument();
    // The request is dropped from the history entry.
    expect(location.history?.at(-1)).toBe('/break/p1');
    expect(location.state).not.toMatchObject({ planEnd: true });
  });

  it('the ended sheet keeps the pile: strokes of the last 12 weeks, every avoidance in the total, a line when empty', () => {
    const old = avoided('2026-07-01');
    openSheet(day([plan('p3', { entryId: 'e1', startDate: '2026-06-30', events: [old, avoided('2026-10-21')], ...ENDED })]), 'p3');
    expect(screen.getByRole('heading', { name: s.pileHeading })).toBeInTheDocument();
    expect(screen.getByRole('img', { name: 'Đã tránh 2 lần, 1 lần trong 12 tuần gần đây' })).toBeInTheDocument();
    expect(screen.getByText('Tổng cộng 2 lần')).toBeInTheDocument();
    openSheetAgain(day([plan('p3', { entryId: 'e1', ...ENDED })]), 'p3');
    expect(screen.getByText(s.pileEmpty)).toBeInTheDocument();
    expect(screen.queryByRole('img')).not.toBeInTheDocument();
  });

  it('the ended sheet offers Đánh giá lại and Bắt đầu kế hoạch mới when the entry is still rated −', async () => {
    const { location } = openSheet(day([{ ...P1, ...ENDED }]), 'p1');
    expect(screen.getByText('Đã kết thúc ngày 21/10/2026. Đã tránh 14 lần.')).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: s.restart }));
    expect(startBreak).toHaveBeenCalledWith('e1');
    await userEvent.click(screen.getByRole('button', { name: s.rerate }));
    expect(location.history?.at(-1)).toBe('/entry/e1');
    // Opened later, not right after ending: no dependents block.
    expect(screen.queryByRole('button', { name: s.dependentsMove })).not.toBeInTheDocument();
  });

  it('has no Bắt đầu kế hoạch mới once the entry is re-rated', () => {
    const entries = {
      ...ENTRIES,
      e1: entry('e1', { label: 'Lướt điện thoại trên giường', timeMin: 392, order: 2000, location: 'phòng ngủ', rating: '=' }),
    };
    openSheet(day([{ ...P1, ...ENDED }], { entries }), 'p1');
    expect(screen.queryByRole('button', { name: s.restart })).not.toBeInTheDocument();
    expect(screen.getByRole('button', { name: s.rerate })).toBeInTheDocument();
  });
});

describe('B1 dependents block', () => {
  async function endWith(habits: Habit[]) {
    openSheet(day([P1], { habits: byId(...habits) }), 'p1');
    await openPage('chinh');
    await userEvent.click(screen.getByRole('button', { name: s.end }));
    await userEvent.click(within(dialogNamed('Kết thúc kế hoạch bớt “Lướt điện thoại trên giường”?')).getByRole('button', { name: s.endConfirm }));
  }

  it('offers to move one habit after the entry above; Chuyển moves it with Hoàn tác', async () => {
    await endWith([habit('h1', { anchor: { type: 'entry', id: 'e1' } })]);
    expect(screen.getByText(s.dependentsOne('Mở sách, đọc 1 trang', 'Chuông báo thức reo'))).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: s.dependentsMove }));
    expect(store().habits.h1?.anchor).toEqual({ type: 'entry', id: 'wake' });
    expect(toastText()).toBe('Đã chuyển 1 thói quen sang sau “Chuông báo thức reo”.');
    expect(toastActions()).toEqual([copy.common.undo]);
    expect(screen.queryByRole('button', { name: s.dependentsMove })).not.toBeInTheDocument();
    expect(useUIStore.getState().justEndedPlanId).toBeNull();
  });

  it('counts several habits, and Giữ nguyên leaves them in place', async () => {
    await endWith([
      habit('h1', { anchor: { type: 'entry', id: 'e1' } }),
      habit('h2', { anchor: { type: 'entry', id: 'e1' }, stackOrder: 2 }),
    ]);
    expect(screen.getByText(s.dependentsMany(2, 'Chuông báo thức reo'))).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: s.dependentsKeep }));
    expect(store().habits.h1?.anchor).toEqual({ type: 'entry', id: 'e1' });
    expect(screen.queryByRole('button', { name: s.dependentsMove })).not.toBeInTheDocument();
    expect(document.activeElement).toBe(screen.getByText(/Đã kết thúc ngày/));
  });

  it('does not show without habits on the entry', async () => {
    await endWith([]);
    expect(screen.queryByRole('button', { name: s.dependentsMove })).not.toBeInTheDocument();
  });
});

// ---------------------------------------------------------------------------------------------

function openReflect(data: AppData, id: string, state?: Record<string, unknown>) {
  load(data);
  if (state) window.history.replaceState(state, '');
  return mount(`/break/${id}/reflect`, <PlanReflect id={id} />);
}

describe('B3 Nhìn lại', () => {
  const rf = b.reflect;

  it('guards: not due, ended or unknown leave at once', () => {
    let location = openReflect(day([{ ...P1, reviewOn: '2026-10-30' }]), 'p1');
    expect(location.history?.at(-1)).toBe('/break/p1');
    cleanup();
    location = openReflect(day([{ ...P1, status: 'ended', reviewOn: undefined, endedAt: '2026-10-21T03:00:00.000Z' }]), 'p1');
    expect(location.history?.at(-1)).toBe('/break/p1');
    cleanup();
    location = openReflect(day([]), 'p1');
    expect(location.history?.at(-1)).toBe('/day');
  });

  it('first review: the count since the start, live tasks, only the levers in use, and the cue question', async () => {
    openReflect(day([P1]), 'p1');
    expect(screen.getByRole('heading', { level: 1, name: rf.titleFirst })).toHaveFocus();
    expect(screen.getByText('Từ khi bắt đầu: đã tránh 14 lần.')).toBeInTheDocument();
    const tasks = screen.getAllByRole('checkbox');
    expect(tasks.map((t) => t.closest('label')?.textContent)).toEqual([
      'Chuyển cục sạc ra khỏi phòng ngủ',
      'Đăng xuất mạng xã hội, không lưu mật khẩu',
    ]);
    expect(tasks.every((t) => (t as HTMLInputElement).checked)).toBe(true);
    await userEvent.click(tasks[0] as HTMLElement);
    expect(planOf('p1').invisible[0]?.doneAt).toBeUndefined();

    const helped = screen.getByRole('group', { name: rf.helpedAsk });
    // P1 uses hide, block and (through the sentence to say) attract; not the contract.
    expect(within(helped).getAllByRole('radio').map((r) => r.closest('label')?.textContent)).toEqual([
      'Khó thấy hơn',
      'Kém hấp dẫn hơn',
      'Khó làm hơn',
      rf.unsure,
    ]);
    const cue = screen.getByRole('group', { name: rf.cueAsk });
    expect(within(cue).getAllByRole('radio').map((r) => r.closest('label')?.textContent)).toEqual([
      'Vẫn còn như cũ',
      'Đã ít hơn',
      'Gần như không còn',
    ]);
    expect(screen.getByText(b.slipNotes('vừa tắt báo thức'))).toBeInTheDocument();
    expect(screen.getByText(rf.noReplacement)).toBeInTheDocument();
    expect(document.body.textContent).not.toMatch(/Lan|rửa bát/);
  });

  it('later review: counts since the last one and only its slip notes', () => {
    openReflect(day([{ ...P1, reviews: [{ on: '2026-10-19' }], reviewOn: '2026-10-22' }]), 'p1');
    expect(screen.getByRole('heading', { level: 1, name: rf.titleLater })).toBeInTheDocument();
    expect(screen.getByText('Từ lần nhìn lại trước: đã tránh 3 lần.')).toBeInTheDocument();
    expect(screen.queryByText(/Lúc lỡ/)).not.toBeInTheDocument();
  });

  it('Giữ nguyên kế hoạch records the answers once, moves the next review 4 weeks and goes back', async () => {
    const location = openReflect(day([P1]), 'p1');
    await userEvent.click(within(screen.getByRole('group', { name: rf.helpedAsk })).getByRole('radio', { name: 'Khó thấy hơn' }));
    await userEvent.click(within(screen.getByRole('group', { name: rf.cueAsk })).getByRole('radio', { name: 'Đã ít hơn' }));
    const keep = screen.getByRole('button', { name: rf.keep });
    await userEvent.dblClick(keep);
    expect(planOf('p1').reviews).toEqual([{ on: TODAY, at: NOW.toISOString(), helped: 'hide', cue: 'less' }]);
    expect(planOf('p1').reviewOn).toBe('2026-11-19');
    expect(toastText()).toBe(rf.saved);
    // A deep link has nothing to pop: back replaces with the plan sheet, once.
    expect(location.history).toEqual(['/break/p1']);
  });

  it('the four levers to adjust say what each opens, the radios above stay names only', () => {
    openReflect(day([P1]), 'p1');
    const adjust = screen.getByRole('heading', { name: rf.adjustAsk }).closest('section') as HTMLElement;
    for (const lever of ['hide', 'attract', 'block', 'contract'] as const) {
      expect(within(adjust).getByRole('button', { name: b.leverNames[lever] })).toHaveAccessibleDescription(b.leverHints[lever]);
    }
    const helped = screen.getByRole('group', { name: rf.helpedAsk });
    expect(within(helped).queryByText(b.leverHints.hide)).not.toBeInTheDocument();
  });

  it('a lever button records the review so far and replaces the screen with that edit', async () => {
    const location = openReflect(day([P1]), 'p1');
    await userEvent.click(within(screen.getByRole('group', { name: rf.cueAsk })).getByRole('radio', { name: 'Vẫn còn như cũ' }));
    await userEvent.click(screen.getByRole('button', { name: 'Kém thỏa mãn hơn' }));
    expect(planOf('p1').reviews).toEqual([{ on: TODAY, at: NOW.toISOString(), cue: 'present' }]);
    expect(location.history).toEqual(['/break/p1/edit/contract']);
    // The footer never swapped and the title did not flip while leaving.
    expect(screen.getByRole('heading', { level: 1, name: rf.titleFirst })).toBeInTheDocument();
  });

  it('Gần như không còn adds the end note and button, which records and asks B1 for the end dialog', async () => {
    const location = openReflect(day([P1]), 'p1');
    expect(screen.queryByText(rf.goneNote)).not.toBeInTheDocument();
    await userEvent.click(within(screen.getByRole('group', { name: rf.cueAsk })).getByRole('radio', { name: 'Gần như không còn' }));
    expect(screen.getByText(rf.goneNote)).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: s.end }));
    expect(planOf('p1').reviews).toEqual([{ on: TODAY, at: NOW.toISOString(), cue: 'gone' }]);
    expect(planOf('p1').status).toBe('active');
    expect(location.history).toEqual(['/break/p1']);
    expect(location.state).toMatchObject({ planEnd: true });
  });

  it('Thêm thói quen thay thế records nothing and hands off to the habit wizard', async () => {
    openReflect(day([P1]), 'p1');
    await userEvent.click(screen.getByRole('button', { name: s.replacementAdd }));
    expect(planOf('p1').reviews).toEqual([]);
    expect(startReplacement).toHaveBeenCalledWith('p1');
  });

  it('has no replacement line when a live replacement exists', () => {
    openReflect(day([{ ...P1, replacementHabitId: 'h9' }], { habits: byId(habit('h9', { anchor: { type: 'entry', id: 'wake' } })) }), 'p1');
    expect(screen.queryByText(rf.noReplacement)).not.toBeInTheDocument();
  });
});

// ---------------------------------------------------------------------------------------------

function openCard(data: AppData, id: string) {
  load(data);
  return mount(`/break/${id}/contract`, <ContractCard id={id} />);
}

describe('B4 Thẻ cam kết', () => {
  const c = b.contract;
  const P2_CARD = { ...P2, statement: { kind: 'iAmNot' as const, text: 'xem YouTube trên sofa' } };
  const TEXT = [
    'Thẻ cam kết',
    'Tôi không phải người xem YouTube trên sofa.',
    'Từ Thứ Bảy, 17 tháng 10, tôi bớt “Xem YouTube trên sofa”.',
    'Cách của tôi: tắt tự động phát tập tiếp theo.',
    'Nếu không giữ được, tôi sẽ rửa bát cả tuần.',
    'Người cùng giữ cam kết: Lan.',
    'Ký tên: ________   Lan ký: ________',
  ].join('\n');

  it('guards: no contract goes to its edit, an ended plan to the sheet, an unknown plan to Ngày', () => {
    let location = openCard(day([{ ...P2, unsatisfying: undefined }]), 'p2');
    expect(location.history?.at(-1)).toBe('/break/p2/edit/contract');
    cleanup();
    location = openCard(day([{ ...P2, status: 'ended', reviewOn: undefined, endedAt: '2026-10-21T03:00:00.000Z' }]), 'p2');
    expect(location.history?.at(-1)).toBe('/break/p2');
    cleanup();
    location = openCard(day([]), 'p2');
    expect(location.history?.at(-1)).toBe('/day');
  });

  it('shows the card text line by line, selectable, with the note that nothing is sent', () => {
    openCard(day([P2_CARD]), 'p2');
    expect(screen.getByRole('heading', { level: 1, name: c.title })).toHaveFocus();
    const card = screen.getByText('Người cùng giữ cam kết: Lan.').parentElement;
    expect(Array.from(card?.children ?? []).map((p) => p.textContent)).toEqual(TEXT.split('\n'));
    expect(screen.getByText(c.note)).toBeInTheDocument();
  });

  it('Chia sẻ hands the text to the share sheet and adds nothing when shared', async () => {
    shareText.mockResolvedValue('shared');
    openCard(day([P2_CARD]), 'p2');
    await userEvent.click(screen.getByRole('button', { name: c.share }));
    expect(shareText).toHaveBeenCalledWith(c.title, TEXT);
    expect(toastText()).toBeUndefined();
    expect(screen.queryByText(c.manual)).not.toBeInTheDocument();
  });

  it('says when the text was copied instead', async () => {
    shareText.mockResolvedValue('copied');
    openCard(day([P2_CARD]), 'p2');
    await userEvent.click(screen.getByRole('button', { name: c.share }));
    expect(toastText()).toBe(c.copied);
  });

  it('asks to copy by hand when the device can do neither', async () => {
    shareText.mockResolvedValue('unavailable');
    openCard(day([P2_CARD]), 'p2');
    await userEvent.click(screen.getByRole('button', { name: c.share }));
    expect(await screen.findByText(c.manual)).toBeInTheDocument();
  });

  it('Sửa opens the contract edit', async () => {
    const location = openCard(day([P2_CARD]), 'p2');
    await userEvent.click(screen.getByRole('button', { name: c.edit }));
    expect(location.history?.at(-1)).toBe('/break/p2/edit/contract');
  });
});

// ---------------------------------------------------------------------------------------------
// Across screens, through the real App on hash routing under StrictMode.

describe('B1 and B3 in the app', () => {
  it('Nhìn lại, then Gần như không còn and Kết thúc kế hoạch: B3 pops back to B1, which asks to end', async () => {
    resetStores(day([P1]));
    at('/break/p1', 1);
    renderApp();
    await userEvent.click(within(sheet()).getByRole('button', { name: s.reviewOpen }));
    await settle();
    expect(hashPath()).toBe('/break/p1/reflect');
    await userEvent.click(screen.getByRole('radio', { name: 'Gần như không còn' }));
    await userEvent.click(screen.getByRole('button', { name: s.end }));
    await settle();

    expect(hashPath()).toBe('/break/p1');
    expect(planOf('p1').reviews).toEqual([{ on: TODAY, at: NOW.toISOString(), cue: 'gone' }]);
    // The end dialog is the top-most overlay, over the plan sheet; the request left the history entry.
    const end = topDialog();
    expect(within(end).getByRole('heading', { name: 'Kết thúc kế hoạch bớt “Lướt điện thoại trên giường”?' })).toBeInTheDocument();
    expect(navState().planEnd).toBeUndefined();
    expect(depthNow()).toBe(1);
    await userEvent.click(within(end).getByRole('button', { name: s.endConfirm }));
    expect(planOf('p1').status).toBe('ended');
    expect(within(sheet()).getByRole('heading', { name: 'Kế hoạch đã kết thúc: Lướt điện thoại trên giường' })).toBeInTheDocument();
  });

  it('Giữ nguyên kế hoạch returns to the sheet, where the review block is gone', async () => {
    resetStores(day([P1]));
    at('/break/p1', 1);
    renderApp();
    await userEvent.click(within(sheet()).getByRole('button', { name: s.reviewOpen }));
    await settle();
    await userEvent.click(screen.getByRole('button', { name: b.reflect.keep }));
    await settle();
    expect(hashPath()).toBe('/break/p1');
    expect(depthNow()).toBe(1);
    expect(within(sheet()).queryByRole('heading', { name: s.reviewDue })).not.toBeInTheDocument();
    expect(toastText()).toBe(b.reflect.saved);
  });

  it('Kết thúc kế hoạch on a B3 opened from the row replaces B3 with the sheet and its dialog', async () => {
    resetStores(day([P1]));
    at('/day', 0);
    renderApp();
    act(() => {
      window.history.pushState({ nepDepth: 1 }, '', '#/break/p1/reflect');
      window.dispatchEvent(new HashChangeEvent('hashchange'));
    });
    await userEvent.click(screen.getByRole('radio', { name: 'Gần như không còn' }));
    await userEvent.click(screen.getByRole('button', { name: s.end }));
    await settle();
    expect(hashPath()).toBe('/break/p1');
    expect(depthNow()).toBe(1);
    expect(within(topDialog()).getByRole('heading', { name: /Kết thúc kế hoạch bớt/ })).toBeInTheDocument();
  });
});
