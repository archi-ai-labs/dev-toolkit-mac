// The plan forms (BW and B2) through the whole app under StrictMode on hash routing: what a checkbox
// means in B2, where focus goes when a pressed button takes itself away, a typed whole statement,
// the way back from the contract edit, the levers step's why link and the cue list by keyboard.
import { act, fireEvent, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('../../platform/device', async (importOriginal) => {
  const real = await importOriginal<typeof import('../../platform/device')>();
  return {
    ...real,
    shareText: vi.fn(async () => 'copied' as const),
    registerServiceWorker: vi.fn(),
    checkForAppUpdate: vi.fn(),
    requestPersist: vi.fn(async () => true),
  };
});

import { vi as copy } from '../../copy/vi';
import { byId, entry, plan, planTask } from '../../domain/__fixtures__/builders';
import type { AppData, BreakPlan } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { useBreakDraftStore } from '../../store/breakDraftStore';
import { at, day, goBack, hashPath, NOW, renderApp, resetStores, settle, store, topDialog } from '../../test/appHarness';
import { parseStatement } from './guards';

vi.setConfig({ testTimeout: 20_000 });
beforeEach(() => setFixedNow(NOW));
afterEach(() => {
  setFixedNow(null);
  vi.restoreAllMocks();
});

const b = copy.breakPlan;
const PHONE = 'Lướt điện thoại trên giường';
const [S0, S1, S2] = b.suggest.hide.phone as readonly [string, string, string];

/** Thức dậy 06:30, Pha cà phê 07:00, Lướt điện thoại 07:05 '−' (two earlier entries for the cue list). */
function badDay(plans: BreakPlan[] = []): AppData {
  const base = day();
  const phone = entry('phone', { label: PHONE, timeMin: 425, location: 'phòng ngủ', order: 2500, rating: '-' });
  return { ...base, entries: { ...base.entries, phone }, breakPlans: byId(...plans) };
}
const phonePlan = (over: Partial<BreakPlan> = {}): BreakPlan =>
  plan('p1', { entryId: 'phone', cue: { precedingEntryId: 'e1', feelings: [] }, startDate: '2026-10-16', ...over });

async function openApp(data: AppData, path = '/', depth = 0) {
  resetStores(data);
  at(path, depth);
  renderApp();
  await settle();
}
const saved = () => store().breakPlans.p1 as BreakPlan;
const draft = () => useBreakDraftStore.getState().draft;

/** Ngày → the row's entry sheet → Bớt việc này: the cue step, with the entry sheet as wizardBase. */
async function startWizard() {
  await openApp(badDay());
  fireEvent.click(screen.getByRole('button', { name: new RegExp(`^07:05, ${PHONE}`) }));
  await settle();
  fireEvent.click(within(topDialog()).getByRole('button', { name: b.start }));
  await settle();
  expect(hashPath()).toBe('/break/new/phone/cue');
}

describe('B2 Khó thấy hơn: suggestions not in the plan are add buttons', () => {
  const twoTasks = () =>
    phonePlan({ invisible: [planTask('t1', 'Để điện thoại ở phòng khách')], difficult: [planTask('t2', 'Tắt wifi lúc 23:00')] });

  it('a checkbox only means done: adding a suggestion twice in a row never records it as done', async () => {
    const user = userEvent.setup();
    await openApp(badDay([twoTasks()]), '/break/p1/edit/hide', 2);
    const list = screen.getByRole('list', { name: b.edit.suggestions });
    expect(within(list).getAllByRole('button').map((x) => x.getAttribute('aria-label'))).toEqual([
      b.edit.addName(S0),
      b.edit.addName(S1),
      b.edit.addName(S2),
    ]);
    expect(screen.queryByRole('checkbox', { name: S1 })).toBeNull();

    await user.click(screen.getByRole('button', { name: b.edit.addName(S1) }));
    expect(saved().invisible.map((t) => [t.text, t.doneAt])).toEqual([
      ['Để điện thoại ở phòng khách', undefined],
      [S1, undefined],
    ]);
    // The new task is an undone row; focus waits on the next suggestion, not on its checkbox.
    expect(screen.getByRole('checkbox', { name: S1 })).not.toBeChecked();
    expect(screen.queryByRole('button', { name: b.edit.addName(S1) })).toBeNull();
    expect(screen.getByRole('button', { name: b.edit.addName(S2) })).toHaveFocus();

    // "It didn't take", so the same key again: that adds the next suggestion, and marks nothing done.
    await user.keyboard('{Enter}');
    expect(saved().invisible.map((t) => t.text)).toEqual(['Để điện thoại ở phòng khách', S1, S2]);
    expect(saved().invisible.every((t) => t.doneAt === undefined)).toBe(true);
    // The last suggestion went: focus falls back to the one before it.
    expect(screen.getByRole('button', { name: b.edit.addName(S0) })).toHaveFocus();
    await user.keyboard('{Enter}');
    expect(screen.queryByRole('list', { name: b.edit.suggestions })).toBeNull();
    expect(screen.getByRole('button', { name: b.levers.write })).toHaveFocus();
  });

  it('Bỏ keeps focus in the list: the next row, the one before at the end, a suggestion when none is left', async () => {
    const user = userEvent.setup();
    const p = twoTasks();
    p.invisible.push(planTask('t3', 'Cất sạc vào tủ'), planTask('t4', S0));
    await openApp(badDay([p]), '/break/p1/edit/hide', 2);

    await user.click(screen.getByRole('button', { name: b.levers.removeName('Để điện thoại ở phòng khách') }));
    expect(saved().invisible.map((t) => t.text)).toEqual(['Cất sạc vào tủ', S0]);
    expect(screen.getByRole('checkbox', { name: 'Cất sạc vào tủ' })).toHaveFocus();

    // A suggestion that was a task goes back to the suggestions; focus stays with the rows.
    await user.click(screen.getByRole('button', { name: b.levers.removeName(S0) }));
    expect(screen.getByRole('button', { name: b.edit.addName(S0) })).toBeInTheDocument();
    expect(screen.getByRole('checkbox', { name: 'Cất sạc vào tủ' })).toHaveFocus();

    await user.click(screen.getByRole('button', { name: b.levers.removeName('Cất sạc vào tủ') }));
    expect(saved().invisible).toEqual([]);
    expect(screen.getByRole('button', { name: b.edit.addName(S0) })).toHaveFocus();
  });

  it('a refused Bỏ (the last task) leaves focus on it, with the line that says why', async () => {
    const user = userEvent.setup();
    await openApp(badDay([phonePlan({ invisible: [planTask('t1', 'Cất sạc vào tủ')], difficult: [] })]), '/break/p1/edit/hide', 2);
    const remove = screen.getByRole('button', { name: b.levers.removeName('Cất sạc vào tủ') });
    await user.click(remove);
    expect(screen.getByText(b.levers.lastTask)).toBeInTheDocument();
    expect(remove).toHaveFocus();
  });
});

describe('a whole statement typed in the field keeps the kind it was typed with', () => {
  it('parseStatement: the typed prefix gives the kind, in any case, without its full stop', () => {
    expect(parseStatement('Tôi là người để điện thoại ngoài phòng ngủ')).toEqual({ kind: 'iAm', text: 'để điện thoại ngoài phòng ngủ' });
    expect(parseStatement(' tôi không phải người hút thuốc. ')).toEqual({ kind: 'iAmNot', text: 'hút thuốc' });
    expect(parseStatement('đọc sách mỗi tối.')).toEqual({ kind: undefined, text: 'đọc sách mỗi tối' });
    expect(parseStatement('Tôi là người')).toEqual({ kind: 'iAm', text: '' });
  });

  async function toReview() {
    await startWizard();
    fireEvent.click(screen.getByRole('button', { name: b.next }));
    await settle();
    fireEvent.click(screen.getByRole('checkbox', { name: S0 }));
    fireEvent.click(screen.getByRole('button', { name: b.next }));
    await settle();
    expect(hashPath()).toBe('/break/new/phone/review');
  }
  const created = () => Object.values(store().breakPlans)[0] as BreakPlan;

  it('BW-review: "Tôi là người …" under the default segment starts the plan with "Tôi là người"', async () => {
    await toReview();
    const input = screen.getByRole('textbox', { name: b.review.statementKinds.iAmNot });
    fireEvent.change(input, { target: { value: 'Tôi là người để điện thoại ngoài phòng ngủ' } });
    fireEvent.click(screen.getByRole('button', { name: b.review.start }));
    await settle(60);
    expect(created().statement).toEqual({ kind: 'iAm', text: 'để điện thoại ngoài phòng ngủ' });
  });

  it('BW-review: "Tôi không phải người …" under "Tôi là người" starts the plan with "Tôi không phải người"', async () => {
    await toReview();
    fireEvent.click(screen.getByRole('radio', { name: b.review.statementKinds.iAm }));
    const input = screen.getByRole('textbox', { name: b.review.statementKinds.iAm });
    fireEvent.change(input, { target: { value: 'Tôi không phải người lướt điện thoại trên giường' } });
    fireEvent.click(screen.getByRole('button', { name: b.review.start }));
    await settle(60);
    expect(created().statement).toEqual({ kind: 'iAmNot', text: 'lướt điện thoại trên giường' });
  });

  it('B2 who: the sentence saves with its own kind on blur, and the segment follows it', async () => {
    await openApp(badDay([phonePlan({ statement: { kind: 'iAm', text: 'ngủ đủ giấc' } })]), '/break/p1/edit/who', 2);
    const input = screen.getByRole('textbox', { name: b.review.statementKinds.iAm });
    fireEvent.change(input, { target: { value: 'Tôi không phải người lướt điện thoại trên giường.' } });
    fireEvent.blur(input);
    await settle();
    expect(saved().statement).toEqual({ kind: 'iAmNot', text: 'lướt điện thoại trên giường' });
    expect(screen.getByRole('radio', { name: b.review.statementKinds.iAmNot })).toBeChecked();
    expect(screen.getByRole('textbox', { name: b.review.statementKinds.iAmNot })).toHaveValue('lướt điện thoại trên giường');
  });
});

describe('B4 → Sửa → both contract fields cleared', () => {
  const contractPlan = () => phonePlan({ unsatisfying: { partner: 'Lan', consequence: 'rửa bát cả tuần' } });

  async function clearContract() {
    fireEvent.click(screen.getByRole('button', { name: b.contract.edit }));
    await settle();
    expect(hashPath()).toBe('/break/p1/edit/contract');
    for (const label of [b.review.partnerLabel, b.review.consequenceLabel]) {
      const field = screen.getByRole('textbox', { name: label });
      fireEvent.change(field, { target: { value: '' } });
      fireEvent.blur(field);
    }
    expect(saved().unsatisfying).toBeUndefined();
  }

  it('Xong goes on back to B1 (there is no card left), in one tap', async () => {
    await openApp(badDay([contractPlan()]), '/break/p1', 1);
    fireEvent.click(within(topDialog()).getByRole('button', { name: b.sheet.contractMake }));
    await settle();
    expect(hashPath()).toBe('/break/p1/contract');
    await clearContract();
    fireEvent.click(screen.getByRole('button', { name: b.edit.done }));
    await settle(60);
    expect(hashPath()).toBe('/break/p1');
    expect((window.history.state as { nepDepth: number }).nepDepth).toBe(1);
  });

  it('the system back does the same, and a card opened by a deep link lands on B1 too', async () => {
    await openApp(badDay([contractPlan()]), '/break/p1/contract', 0);
    await clearContract();
    await goBack(60);
    expect(hashPath()).toBe('/break/p1');
  });

  // Android's first back only closes the keyboard, so the cleared field keeps focus: it saves on B2's
  // unmount, after B4 has already rendered with the old contract.
  it.each([
    ['the system back', () => goBack()],
    ['Xong', () => fireEvent.click(screen.getByRole('button', { name: b.edit.done }))],
  ])('the last field cleared but still focused: %s lands on B1 too', async (_name, leave) => {
    await openApp(badDay([contractPlan()]), '/break/p1', 1);
    fireEvent.click(within(topDialog()).getByRole('button', { name: b.sheet.contractMake }));
    await settle();
    fireEvent.click(screen.getByRole('button', { name: b.contract.edit }));
    await settle();
    const partner = screen.getByRole('textbox', { name: b.review.partnerLabel });
    fireEvent.change(partner, { target: { value: '' } });
    fireEvent.blur(partner);
    const consequence = screen.getByRole('textbox', { name: b.review.consequenceLabel });
    act(() => consequence.focus());
    fireEvent.change(consequence, { target: { value: '' } });
    expect(saved().unsatisfying).toEqual({ consequence: 'rửa bát cả tuần' });
    await leave();
    await waitFor(() => expect(hashPath()).toBe('/break/p1'));
    expect(saved().unsatisfying).toBeUndefined();
    expect((window.history.state as { nepDepth: number }).nepDepth).toBe(1);
    expect(screen.queryByRole('button', { name: b.contract.share })).toBeNull();
  });

  it('with the contract kept, Xong still returns to the card', async () => {
    await openApp(badDay([contractPlan()]), '/break/p1', 1);
    fireEvent.click(within(topDialog()).getByRole('button', { name: b.sheet.contractMake }));
    await settle();
    fireEvent.click(screen.getByRole('button', { name: b.contract.edit }));
    await settle();
    fireEvent.click(screen.getByRole('button', { name: b.edit.done }));
    await settle(60);
    expect(hashPath()).toBe('/break/p1/contract');
  });
});

describe('BW-levers: the why link', () => {
  it('keeps the text still typed in "Viết cách khác", as a chosen task of its own', async () => {
    await startWizard();
    fireEvent.click(screen.getByRole('button', { name: b.next }));
    await settle();
    expect(hashPath()).toBe('/break/new/phone/levers');
    fireEvent.click(screen.getAllByRole('button', { name: b.levers.write })[0] as HTMLElement);
    fireEvent.change(screen.getByRole('textbox', { name: b.levers.write }), { target: { value: 'Cất điện thoại vào ngăn kéo' } });
    fireEvent.click(screen.getByRole('button', { name: b.levers.why }));
    await settle();
    expect(hashPath()).toBe('/about/bot');
    await goBack();
    expect(hashPath()).toBe('/break/new/phone/levers');
    expect(draft()?.hide).toEqual(['Cất điện thoại vào ngăn kéo']);
    expect(screen.getByRole('checkbox', { name: 'Cất điện thoại vào ngăn kéo' })).toBeChecked();
  });
});

describe('BW-cue: the "Đổi" list by keyboard', () => {
  it('arrow keys move the choice and keep the list open; Enter chooses and closes it', async () => {
    const user = userEvent.setup();
    await startWizard();
    expect(draft()?.precedingEntryId).toBe('e1');
    await user.click(screen.getByRole('button', { name: b.cue.change }));
    const list = screen.getByRole('group', { name: b.cue.listLabel });
    const [coffee, wake] = within(list).getAllByRole('radio') as [HTMLInputElement, HTMLInputElement];
    expect(coffee).toBeChecked();
    coffee.focus();
    await user.keyboard('{ArrowDown}');
    expect(screen.getByRole('group', { name: b.cue.listLabel })).toBeInTheDocument();
    expect(wake).toBeChecked();
    expect(wake).toHaveFocus();
    expect(draft()?.precedingEntryId).toBe('wake');

    await user.keyboard('{Enter}');
    expect(screen.queryByRole('group', { name: b.cue.listLabel })).toBeNull();
    expect(screen.getByRole('button', { name: b.cue.change })).toHaveFocus();
    expect(screen.getByText(b.cue.before('Thức dậy, 06:30'))).toBeInTheDocument();
  });
});
