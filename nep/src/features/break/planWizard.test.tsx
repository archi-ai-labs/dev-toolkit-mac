// The plan wizard (BW), B0 and B2 through real hash routing (window.history), under StrictMode, the
// way the app runs: routes, guards, the wizardBase history contract, the draft and the commit.
import { act, cleanup, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { StrictMode } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

// Browser-only effects (service worker, persist prompt) are observed, not performed.
vi.mock('../../platform/device', async (importOriginal) => {
  const real = await importOriginal<typeof import('../../platform/device')>();
  return { ...real, registerServiceWorker: vi.fn(), checkForAppUpdate: vi.fn(), requestPersist: vi.fn(async () => true) };
});

import { Route, Router, Switch } from 'wouter';
import { useHashLocation } from 'wouter/use-hash-location';
import { vi as copy } from '../../copy/vi';
import { appData, avoided, byId, entry, identity, plan, planTask } from '../../domain/__fixtures__/builders';
import { newBreakDraft } from '../../domain/breakDraft';
import type { AppData, BreakDraft, BreakPlan } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import * as device from '../../platform/device';
import { memoryKV } from '../../platform/kv';
import { goBack, renderApp, settle } from '../../test/appHarness';
import { useAppStore } from '../../store/appStore';
import { useBreakDraftStore } from '../../store/breakDraftStore';
import { useDraftStore } from '../../store/draftStore';
import { initPersistence, stopPersistence } from '../../store/persistence';
import { useUIStore } from '../../store/uiStore';
import { ConfirmHost } from '../../ui/Overlay';
import { BreakWizard } from './BreakWizard';
import { PickScreen } from './PickScreen';
import { PlanEdit } from './PlanEdit';
import { useStartBreak, useStartReplacement } from './start';

const b = copy.breakPlan;
const NOW = new Date(2026, 9, 22, 7, 40); // Thursday 2026-10-22, local time
const TODAY = '2026-10-22';
const PHONE = 'Lướt điện thoại trên giường';
const VIDEO = 'Xem YouTube trên sofa';

/** Thức dậy 06:00, Chuông báo thức reo 06:30 (phòng ngủ), Lướt điện thoại 06:32 '−', Đánh răng 06:50,
 *  Ăn tối 19:00, Xem YouTube 20:00 '−', Đi ngủ '−' bookend. */
function day(over: Partial<AppData> = {}): AppData {
  const base = appData();
  return appData({
    identities: byId(identity('i1', { statement: 'giữ sức khỏe' })),
    entries: byId(
      entry('wake', { role: 'wake', label: 'Thức dậy', timeMin: 360, order: 1000, rating: '=' }),
      entry('alarm', { label: 'Chuông báo thức reo', kind: 'event', timeMin: 390, location: 'phòng ngủ', order: 2000, rating: '=' }),
      entry('e2', { label: PHONE, timeMin: 392, location: 'phòng ngủ', order: 3000, rating: '-' }),
      entry('teeth', { label: 'Đánh răng', timeMin: 410, order: 4000, rating: '+' }),
      entry('dinner', { label: 'Ăn tối', timeMin: 1140, location: 'bàn ăn', order: 5000, rating: '=' }),
      entry('e4', { label: VIDEO, timeMin: 1200, order: 6000, rating: '-' }),
      entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1410, order: 1_000_000, rating: '-' }),
    ),
    progress: { ...base.progress, onboardingStep: 'done', ratedAt: '2026-10-01T00:00:00.000Z' },
    ...over,
  });
}

const livePlan = (id: string, over: Partial<BreakPlan> = {}): BreakPlan =>
  plan(id, { entryId: 'e4', createdAt: '2026-10-20T00:00:00.000Z', ...over });

/** The entry points as buttons, the break routes, stand-ins for the screens around them. */
function Shell() {
  const startBreak = useStartBreak();
  const startReplacement = useStartReplacement();
  return (
    <>
      <button type="button" onClick={() => startBreak('e2')}>
        start-e2
      </button>
      <button type="button" onClick={() => startBreak('e4')}>
        start-e4
      </button>
      <button type="button" onClick={() => startReplacement('p1')}>
        replace-p1
      </button>
      <Switch>
        <Route path="/break/pick" component={PickScreen} />
        <Route path="/break/new/:entryId/:step">
          {(p: { entryId: string; step: string }) => <BreakWizard entryId={p.entryId} step={p.step} />}
        </Route>
        <Route path="/break/:id/edit/:part">{(p: { id: string; part: string }) => <PlanEdit id={p.id} part={p.part} />}</Route>
        <Route path="/break/:id/contract">{(p: { id: string }) => <p>contract {p.id}</p>}</Route>
        <Route path="/break/:id">{(p: { id: string }) => <p>plan sheet {p.id}</p>}</Route>
        <Route path="/entry/:id">{(p: { id: string }) => <p>entry sheet {p.id}</p>}</Route>
        <Route path="/new/:step">{(p: { step: string }) => <p>habit wizard {p.step}</p>}</Route>
        <Route>
          <p>elsewhere</p>
        </Route>
      </Switch>
      <ConfirmHost />
    </>
  );
}

/** `stack` is the history: the first path replaces the current entry at depth 0, each later one is
 *  pushed with the next depth. `state` is merged into the last entry. */
function setup(opts: { data?: AppData; draft?: BreakDraft | null; stack?: string[]; state?: Record<string, unknown> } = {}) {
  useAppStore.setState({ status: 'ready', profile: 'real', data: opts.data ?? day(), undo: null, saveState: 'idle' });
  useBreakDraftStore.setState({ draft: opts.draft ?? null });
  const [first = '/day', ...rest] = opts.stack ?? ['/day'];
  const lastState = (depth: number, isLast: boolean) => ({ nepDepth: depth, ...(isLast ? opts.state : {}) });
  window.history.replaceState(lastState(0, rest.length === 0), '', `#${first}`);
  rest.forEach((p, i) => window.history.pushState(lastState(i + 1, i === rest.length - 1), '', `#${p}`));
  render(
    <StrictMode>
      <Router hook={useHashLocation}>
        <Shell />
      </Router>
    </StrictMode>,
  );
}

const hash = () => '/' + window.location.hash.replace(/^#?\/?/, '');
const navState = () => (window.history.state ?? {}) as { nepDepth?: number; wizardBase?: number };
const store = () => useAppStore.getState().data;
const draft = () => useBreakDraftStore.getState().draft;
const toast = () => useUIStore.getState().toast;
const click = (name: string | RegExp) => userEvent.click(screen.getByRole('button', { name }));
const plans = () => Object.values(store().breakPlans);

async function historyBack() {
  await goBack();
}

/** A draft for e2 with one ticked suggestion, as after the levers step. */
const readyDraft = (over: Partial<BreakDraft> = {}): BreakDraft => ({
  ...newBreakDraft(day(), 'e2', NOW.toISOString()),
  hide: ['Chuyển cục sạc ra khỏi phòng ngủ'],
  ...over,
});

beforeEach(() => {
  setFixedNow(NOW);
  useUIStore.setState({ toast: null, confirm: null, insertion: null, planStarted: null, justEndedPlanId: null });
  useDraftStore.setState({ draft: null, stash: null });
});
afterEach(() => {
  // Unmount first: a wizard still on screen would take the cleared draft for a reload and unwind.
  cleanup();
  setFixedNow(null);
  useBreakDraftStore.setState({ draft: null });
});

// ---------------------------------------------------------------------------------------------

describe('starting the wizard', () => {
  it('pushes the cue step with the opener as wizardBase and a fresh draft', async () => {
    setup({ stack: ['/day', '/entry/e2'] });
    await click('start-e2');
    expect(hash()).toBe('/break/new/e2/cue');
    expect(navState()).toMatchObject({ nepDepth: 2, wizardBase: 1 });
    expect(draft()).toMatchObject({ entryId: 'e2', precedingEntryId: 'alarm', statementKind: 'iAmNot', hide: [], block: [] });
    expect(draft()?.identityId).toBeUndefined();
    expect(screen.getByRole('progressbar', { name: 'Bước 1 trên 3' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { level: 1, name: b.cue.title })).toHaveFocus();
    expect(screen.getByText(`Bớt: ${PHONE}`)).toBeInTheDocument();
  });

  it('reuses the draft for the same entry, so going back from step 1 loses nothing', async () => {
    setup({ stack: ['/day', '/entry/e2'] });
    await click('start-e2');
    await click(b.cue.feelings.tired);
    await click(copy.common.back);
    await settle();
    expect(hash()).toBe('/entry/e2');
    await click('start-e2');
    expect(draft()?.feelings).toEqual(['tired']);
    expect(screen.getByRole('button', { name: b.cue.feelings.tired })).toHaveAttribute('aria-pressed', 'true');
  });

  it('replaces an empty draft for another entry without asking', async () => {
    setup({ draft: newBreakDraft(day(), 'e4', NOW.toISOString()) });
    await click('start-e2');
    expect(useUIStore.getState().confirm).toBeNull();
    expect(draft()?.entryId).toBe('e2');
  });

  it('asks before dropping a draft with content for another entry: Bỏ starts over', async () => {
    setup({ draft: { ...newBreakDraft(day(), 'e4', NOW.toISOString()), block: ['Tắt tự động phát tập tiếp theo'] } });
    await click('start-e2');
    const dialog = screen.getByRole('dialog', { name: b.closeTitle });
    await userEvent.click(within(dialog).getByRole('button', { name: b.closeConfirm }));
    expect(hash()).toBe('/break/new/e2/cue');
    expect(draft()).toMatchObject({ entryId: 'e2', block: [] });
  });

  it('Làm tiếp reopens the other draft at its furthest step, each step in history', async () => {
    setup({ draft: { ...newBreakDraft(day(), 'e4', NOW.toISOString()), block: ['Tắt tự động phát tập tiếp theo'] } });
    await click('start-e2');
    await userEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: b.closeKeep }));
    expect(hash()).toBe('/break/new/e4/review');
    expect(navState()).toMatchObject({ nepDepth: 3, wizardBase: 0 });
    expect(draft()?.entryId).toBe('e4');
    await historyBack();
    expect(hash()).toBe('/break/new/e4/levers');
  });

  it('an entry that already has a live plan opens that plan instead', async () => {
    setup({ data: day({ breakPlans: byId(livePlan('p1', { entryId: 'e2' })) }) });
    await click('start-e2');
    expect(hash()).toBe('/break/p1');
    expect(draft()).toBeNull();
  });
});

describe('BW-cue', () => {
  it('prefills the entry just before, and Đổi lists only earlier entries, nearest first', async () => {
    setup({ stack: ['/day', '/entry/e2'] });
    await click('start-e2');
    expect(screen.getByText('Ngay trước: Chuông báo thức reo, 06:30, ở phòng ngủ')).toBeInTheDocument();
    await click(b.cue.change);
    const list = screen.getByRole('group', { name: b.cue.listLabel });
    const radios = within(list).getAllByRole('radio');
    expect(radios.map((r) => r.closest('label')?.textContent)).toEqual(['06:30Chuông báo thức reo', '06:00Thức dậy']);
    expect(radios[0]).toBeChecked();
    await userEvent.click(within(list).getByRole('radio', { name: /Thức dậy/ }));
    expect(draft()?.precedingEntryId).toBe('wake');
    expect(screen.queryByRole('group', { name: b.cue.listLabel })).toBeNull();
    expect(screen.getByText('Ngay trước: Thức dậy, 06:00')).toBeInTheDocument();
    expect(screen.getByRole('button', { name: b.cue.change })).toHaveFocus();
  });

  it('hides the cue line when there is no earlier entry', async () => {
    const data = day();
    data.entries.wake = { ...data.entries.wake!, archivedAt: '2026-10-01T00:00:00.000Z' };
    data.entries.alarm = { ...data.entries.alarm!, archivedAt: '2026-10-01T00:00:00.000Z' };
    setup({ data });
    await click('start-e2');
    expect(screen.queryByText(/Ngay trước:/)).toBeNull();
    expect(screen.queryByRole('button', { name: b.cue.change })).toBeNull();
  });

  it('feelings toggle, the need is single-select and clears on a second tap, Khác and people reveal fields', async () => {
    setup();
    await click('start-e2');
    await click(b.cue.feelings.tired);
    await click(b.cue.feelings.bored);
    await click(b.cue.feelings.tired);
    expect(draft()?.feelings).toEqual(['bored']);

    await click(b.cue.needs.rest);
    await click(b.cue.needs.stress);
    expect(draft()?.need).toBe('stress');
    expect(screen.getByRole('button', { name: b.cue.needs.rest })).toHaveAttribute('aria-pressed', 'false');
    await click(b.cue.needs.stress);
    expect(draft()?.need).toBeUndefined();

    expect(screen.queryByLabelText(b.cue.needOther)).toBeNull();
    await click(b.cue.needs.other);
    await userEvent.type(screen.getByLabelText(b.cue.needOther), 'cho có việc');
    expect(draft()?.needNote).toBe('cho có việc');

    await click(b.cue.peopleToggle);
    const people = screen.getByLabelText(b.cue.peopleLabel);
    expect(people).toHaveFocus();
    expect(people).toHaveAttribute('placeholder', b.cue.peoplePlaceholder);
    await userEvent.type(people, 'một mình');
    expect(draft()?.people).toBe('một mình');
  });

  it('Tiếp is always enabled and pushes the levers step with the same wizardBase', async () => {
    setup({ stack: ['/day', '/entry/e2'] });
    await click('start-e2');
    await click(b.next);
    expect(hash()).toBe('/break/new/e2/levers');
    expect(navState()).toMatchObject({ nepDepth: 3, wizardBase: 1 });
    expect(screen.getByRole('progressbar', { name: 'Bước 2 trên 3' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { level: 1, name: b.levers.title })).toHaveFocus();
  });
});

describe('BW-levers', () => {
  async function toLevers(entry: 'e2' | 'e4' = 'e2') {
    setup({ stack: ['/day', `/entry/${entry}`] });
    await click(`start-${entry}`);
    await click(b.next);
  }

  it('lists the topic suggestions as checkbox rows under each lever', async () => {
    await toLevers();
    const hide = screen.getByRole('region', { name: b.leverNames.hide });
    expect(within(hide).getAllByRole('checkbox').map((c) => c.closest('label')?.textContent)).toEqual([
      ...b.suggest.hide.phone,
    ]);
    const block = screen.getByRole('region', { name: b.leverNames.block });
    expect(within(block).getAllByRole('checkbox')).toHaveLength(b.suggest.block.phone.length);
    expect(within(block).getByText(b.levers.blockNote)).toBeInTheDocument();
    expect(screen.getByRole('button', { name: b.levers.why })).toBeInTheDocument();
  });

  it('gets video suggestions for "Xem YouTube…"', async () => {
    await toLevers('e4');
    expect(screen.getByRole('checkbox', { name: b.suggest.block.video[1] })).toBeInTheDocument();
  });

  it('ticking adds to the lever list in order, unticking removes it', async () => {
    await toLevers();
    await userEvent.click(screen.getByRole('checkbox', { name: b.suggest.hide.phone[2] }));
    await userEvent.click(screen.getByRole('checkbox', { name: b.suggest.hide.phone[0] }));
    await userEvent.click(screen.getByRole('checkbox', { name: b.suggest.block.phone[1] }));
    expect(draft()).toMatchObject({ hide: [b.suggest.hide.phone[2], b.suggest.hide.phone[0]], block: [b.suggest.block.phone[1]] });
    await userEvent.click(screen.getByRole('checkbox', { name: b.suggest.hide.phone[2] }));
    expect(draft()?.hide).toEqual([b.suggest.hide.phone[0]]);
  });

  it('Tiếp with nothing ticked says what is missing and stays', async () => {
    await toLevers();
    const next = screen.getByRole('button', { name: b.next });
    expect(next).toHaveAttribute('aria-disabled', 'true');
    await userEvent.click(next);
    expect(screen.getByRole('alert')).toHaveTextContent(b.levers.missing);
    expect(hash()).toBe('/break/new/e2/levers');
  });

  it('Viết cách khác adds a ticked row; duplicates across both lists are ignored', async () => {
    await toLevers();
    const hide = screen.getByRole('region', { name: b.leverNames.hide });
    await userEvent.click(within(hide).getByRole('button', { name: b.levers.write }));
    const input = within(hide).getByRole('textbox', { name: b.levers.write });
    expect(input).toHaveFocus();
    expect(input).toHaveAttribute('placeholder', b.levers.hidePlaceholder);
    await userEvent.type(input, 'Để điện thoại ở phòng khách{Enter}');
    expect(within(hide).getByRole('checkbox', { name: 'Để điện thoại ở phòng khách' })).toBeChecked();
    expect(draft()?.hide).toEqual(['Để điện thoại ở phòng khách']);

    // The same text again, in the other list, and a suggestion typed by hand.
    const block = screen.getByRole('region', { name: b.leverNames.block });
    await userEvent.click(within(block).getByRole('button', { name: b.levers.write }));
    const blockInput = within(block).getByRole('textbox', { name: b.levers.write });
    await userEvent.type(blockInput, 'để điện thoại ở phòng khách');
    await userEvent.click(within(block).getByRole('button', { name: b.levers.add }));
    await userEvent.type(blockInput, 'hẹn giờ tắt wifi lúc 23:00{Enter}');
    expect(draft()?.block).toEqual([b.suggest.block.phone[1]]);
    expect(within(block).getByRole('checkbox', { name: b.suggest.block.phone[1] })).toBeChecked();

    // An own row stays listed after an untick, so it can be ticked again.
    await userEvent.click(within(hide).getByRole('checkbox', { name: 'Để điện thoại ở phòng khách' }));
    expect(draft()?.hide).toEqual([]);
    expect(within(hide).getByRole('checkbox', { name: 'Để điện thoại ở phòng khách' })).not.toBeChecked();
  });

  it('shows the non-blocking one-time note while the text sounds recurring', async () => {
    await toLevers();
    const block = screen.getByRole('region', { name: b.leverNames.block });
    await userEvent.click(within(block).getByRole('button', { name: b.levers.write }));
    const input = within(block).getByRole('textbox', { name: b.levers.write });
    await userEvent.type(input, 'Đăng xuất sau mỗi lần dùng');
    expect(within(block).getByText(b.levers.recurring)).toBeInTheDocument();
    expect(input).toHaveAccessibleDescription(b.levers.recurring);
    await userEvent.click(within(block).getByRole('button', { name: b.levers.add }));
    expect(draft()?.block).toEqual(['Đăng xuất sau mỗi lần dùng']);
    expect(within(block).queryByText(b.levers.recurring)).toBeNull();
  });

  it('Tiếp keeps text typed but not added, and moves on', async () => {
    await toLevers();
    const hide = screen.getByRole('region', { name: b.leverNames.hide });
    await userEvent.click(within(hide).getByRole('button', { name: b.levers.write }));
    await userEvent.type(within(hide).getByRole('textbox'), '  Cất sạc vào ngăn kéo  ');
    const next = screen.getByRole('button', { name: b.next });
    expect(next).not.toHaveAttribute('aria-disabled');
    await userEvent.click(next);
    expect(draft()?.hide).toEqual(['Cất sạc vào ngăn kéo']);
    expect(hash()).toBe('/break/new/e2/review');
    expect(navState()).toMatchObject({ nepDepth: 4, wizardBase: 1 });
  });

  it('coming back shows what was chosen, own texts included', async () => {
    setup({ draft: readyDraft({ block: ['Đưa điện thoại cho người nhà giữ'] }), stack: ['/day', '/break/new/e2/levers'], state: { wizardBase: 0 } });
    expect(screen.getByRole('checkbox', { name: b.suggest.hide.phone[0] })).toBeChecked();
    expect(screen.getByRole('checkbox', { name: 'Đưa điện thoại cho người nhà giữ' })).toBeChecked();
  });
});

describe('BW-review', () => {
  const review = (over: Partial<BreakDraft> = {}, data?: AppData) =>
    setup({ data, draft: readyDraft(over), stack: ['/day', '/entry/e2', '/break/new/e2/cue', '/break/new/e2/levers', '/break/new/e2/review'], state: { wizardBase: 1 } });

  it('shows the plan card, defaults identity to "Chưa rõ, để sau" and the statement to iAmNot', () => {
    review();
    expect(screen.getByRole('heading', { level: 1, name: `Kế hoạch bớt: ${PHONE}` })).toHaveFocus();
    expect(screen.getByRole('progressbar', { name: 'Bước 3 trên 3' })).toBeInTheDocument();
    expect(screen.getByText(b.review.cue('Chuông báo thức reo, 06:30, ở phòng ngủ'))).toBeInTheDocument();
    expect(screen.getByText('Chuyển cục sạc ra khỏi phòng ngủ')).toBeInTheDocument();
    expect(screen.getByText(b.review.howToTrack)).toBeInTheDocument();

    const who = screen.getByRole('group', { name: b.review.whoLabel });
    expect(within(who).getByRole('radio', { name: b.review.whoUnsure })).toBeChecked();
    expect(within(who).getByRole('radio', { name: 'Tôi là người giữ sức khỏe' })).not.toBeChecked();
    expect(who).toHaveAccessibleDescription(b.review.whoHint);

    const kinds = screen.getByRole('radiogroup', { name: b.review.statementLabel });
    expect(within(kinds).getByRole('radio', { name: 'Tôi không phải người' })).toHaveAttribute('aria-checked', 'true');
    expect(screen.getByRole('textbox', { name: 'Tôi không phải người' })).toHaveAttribute(
      'placeholder',
      'lướt điện thoại trên giường',
    );
    expect(screen.getByRole('button', { name: b.review.more })).toHaveAttribute('aria-expanded', 'false');
    expect(screen.queryByText(/Bớt từng việc một/)).toBeNull();
  });

  it('shows no identity question without an active identity', () => {
    review({}, day({ identities: {} }));
    expect(screen.queryByRole('group', { name: b.review.whoLabel })).toBeNull();
    expect(screen.getByRole('radiogroup', { name: b.review.statementLabel })).toBeInTheDocument();
  });

  it('switching to iAm changes the prefix and placeholder', async () => {
    review();
    await userEvent.click(screen.getByRole('radio', { name: 'Tôi là người' }));
    expect(draft()?.statementKind).toBe('iAm');
    expect(screen.getByRole('textbox', { name: 'Tôi là người' })).toHaveAttribute('placeholder', b.review.statementPlaceholderIAm);
  });

  it('the folded fields open in order and write the draft', async () => {
    review();
    await click(b.review.more);
    expect(screen.getByText(b.review.moreSub)).toBeInTheDocument();
    const labels = [b.review.reframeLabel, b.review.callLabel, b.review.partnerLabel, b.review.consequenceLabel];
    const inputs = labels.map((l) => screen.getByLabelText(l));
    expect(inputs[1]).toHaveAccessibleDescription(b.review.callHint);
    expect(inputs[3]).toHaveAccessibleDescription(b.review.contractNote);
    await userEvent.type(inputs[2]!, 'Lan');
    await userEvent.type(inputs[3]!, 'rửa bát cả tuần');
    expect(draft()?.unsatisfying).toEqual({ partner: 'Lan', consequence: 'rửa bát cả tuần' });
    await userEvent.clear(inputs[2]!);
    expect(draft()?.unsatisfying).toEqual({ consequence: 'rửa bát cả tuần' });
  });

  it('shows the pacing note while another plan is live', () => {
    review({}, day({ breakPlans: byId(livePlan('p1')) }));
    expect(screen.getByText(b.review.pacing(VIDEO))).toBeInTheDocument();
  });

  it('Quay lại sửa goes back to the levers step', async () => {
    review();
    await click(b.review.edit);
    await settle();
    expect(hash()).toBe('/break/new/e2/levers');
  });

  it('Bắt đầu bớt commits once, clears the draft, unwinds and lands on Ngày with the toast', async () => {
    review({ identityId: 'i1', statementText: 'Tôi không phải người lướt điện thoại trước khi dậy.' });
    const start = screen.getByRole('button', { name: b.review.start });
    // Two taps land before React re-renders: the leaving ref lets only the first one through.
    act(() => {
      start.click();
      start.click();
    });
    await settle();
    expect(plans()).toHaveLength(1);
    const p = plans()[0]!;
    expect(p).toMatchObject({
      entryId: 'e2',
      identityId: 'i1',
      status: 'active',
      startDate: TODAY,
      reviewOn: '2026-10-29',
      statement: { kind: 'iAmNot', text: 'lướt điện thoại trước khi dậy' },
      cue: { precedingEntryId: 'alarm' },
    });
    expect(p.invisible.map((t) => t.text)).toEqual(['Chuyển cục sạc ra khỏi phòng ngủ']);
    expect(draft()).toBeNull();
    expect(hash()).toBe('/day');
    // The wizard steps are gone: the base (the entry sheet, depth 1) was replaced by Ngày.
    expect(navState().nepDepth).toBe(1);
    expect(useUIStore.getState().planStarted).toEqual({ entryId: 'e2' });
    expect(toast()?.text).toBe(b.review.started(PHONE));
  });

  it('a refused commit keeps the draft, says so, and can be tried again', async () => {
    review();
    act(() => useAppStore.setState({ status: 'readOnly' }));
    await click(b.review.start);
    expect(toast()?.text).toBe(b.review.failed);
    expect(plans()).toHaveLength(0);
    expect(draft()).not.toBeNull();
    expect(hash()).toBe('/break/new/e2/review');
    act(() => useAppStore.setState({ status: 'ready' }));
    await click(b.review.start);
    await settle();
    expect(plans()).toHaveLength(1);
    expect(hash()).toBe('/day');
  });

  it('a plan started for the entry elsewhere (another tab) sends the wizard to it', async () => {
    review();
    act(() => useAppStore.setState({ data: day({ breakPlans: byId(livePlan('p9', { entryId: 'e2' })) }) }));
    await settle();
    expect(hash()).toBe('/break/p9');
  });

  it('falls back from a stale cue and an archived identity when committing', async () => {
    const data = day();
    data.identities.i1 = { ...data.identities.i1!, archivedAt: '2026-10-21T00:00:00.000Z' };
    data.entries.alarm = { ...data.entries.alarm!, order: 3500 };
    review({ identityId: 'i1', precedingEntryId: 'alarm' }, data);
    await click(b.review.start);
    await settle();
    expect(plans()).toHaveLength(1);
    expect(plans()[0]?.cue.precedingEntryId).toBe('wake');
    expect(plans()[0]?.identityId).toBeUndefined();
  });
});

describe('Đóng and history', () => {
  it('without content, Đóng leaves at once and the draft goes', async () => {
    setup({ stack: ['/day', '/entry/e2'] });
    await click('start-e2');
    await click(b.next);
    await click(copy.common.close);
    await settle();
    expect(useUIStore.getState().confirm).toBeNull();
    expect(hash()).toBe('/entry/e2');
    expect(navState().nepDepth).toBe(1);
    expect(draft()).toBeNull();
  });

  it('with content, Đóng asks; Làm tiếp stays, Bỏ unwinds to the base and clears', async () => {
    setup({ stack: ['/day', '/entry/e2'] });
    await click('start-e2');
    await click(b.next);
    await userEvent.click(screen.getByRole('checkbox', { name: b.suggest.hide.phone[0] }));
    await click(copy.common.close);
    let dialog = screen.getByRole('dialog', { name: b.closeTitle });
    expect(dialog).toHaveAccessibleDescription(b.closeBody);
    await userEvent.click(within(dialog).getByRole('button', { name: b.closeKeep }));
    expect(hash()).toBe('/break/new/e2/levers');
    expect(draft()?.hide).toHaveLength(1);

    await click(copy.common.close);
    dialog = screen.getByRole('dialog', { name: b.closeTitle });
    await userEvent.click(within(dialog).getByRole('button', { name: b.closeConfirm }));
    await settle();
    expect(hash()).toBe('/entry/e2');
    expect(navState().nepDepth).toBe(1);
    expect(draft()).toBeNull();
  });

  it('Quay lại goes back one step; on step 1 it returns to where the wizard was opened', async () => {
    setup({ stack: ['/day', '/break/pick'] });
    await userEvent.click(screen.getByRole('button', { name: new RegExp(PHONE) }));
    await click(b.next);
    await click(copy.common.back);
    await settle();
    expect(hash()).toBe('/break/new/e2/cue');
    await click(copy.common.back);
    await settle();
    expect(hash()).toBe('/break/pick');
  });

  it('browser back walks the steps', async () => {
    setup({ stack: ['/day', '/entry/e2'] });
    await click('start-e2');
    await click(b.next);
    await historyBack();
    expect(hash()).toBe('/break/new/e2/cue');
    expect(screen.getByRole('heading', { level: 1, name: b.cue.title })).toBeInTheDocument();
  });

  it('a reload (no draft) on the levers step lands on the entry sheet it was opened from', async () => {
    setup({ stack: ['/day', '/entry/e2', '/break/new/e2/cue', '/break/new/e2/levers'], state: { wizardBase: 1 } });
    await settle();
    expect(hash()).toBe('/entry/e2');
    expect(navState().nepDepth).toBe(1);
  });

  it('opened from B0, a reload unwinds to B0 and pushes the entry sheet over it', async () => {
    setup({ stack: ['/day', '/break/pick', '/break/new/e2/cue', '/break/new/e2/levers'], state: { wizardBase: 1 } });
    await settle();
    expect(hash()).toBe('/entry/e2');
    expect(navState().nepDepth).toBe(2);
    await historyBack();
    expect(hash()).toBe('/break/pick');
  });

  it('a deep link with no draft and no wizardBase becomes the entry sheet', async () => {
    setup({ stack: ['/break/new/e2/review'] });
    await settle();
    expect(hash()).toBe('/entry/e2');
    expect(navState().nepDepth).toBe(0);
  });

  it('a draft for another entry counts as no draft', async () => {
    setup({ draft: newBreakDraft(day(), 'e4', NOW.toISOString()), stack: ['/break/new/e2/cue'] });
    await settle();
    expect(hash()).toBe('/entry/e2');
    expect(draft()?.entryId).toBe('e4');
  });
});

describe('wizard guards', () => {
  const at = (path: string, data?: AppData, d: BreakDraft | null = readyDraft()) =>
    setup({ data, draft: d, stack: ['/day', path], state: { wizardBase: 0 } });

  it('an unknown entry goes to Ngày', async () => {
    at('/break/new/nope/cue');
    await settle();
    expect(hash()).toBe('/day');
  });

  it('an archived entry goes to Ngày', async () => {
    const data = day();
    data.entries.e2 = { ...data.entries.e2!, archivedAt: '2026-10-21T00:00:00.000Z' };
    at('/break/new/e2/cue', data);
    await settle();
    expect(hash()).toBe('/day');
  });

  it('an entry with a live plan opens that plan', async () => {
    at('/break/new/e2/cue', day({ breakPlans: byId(livePlan('p1', { entryId: 'e2' })) }));
    await settle();
    expect(hash()).toBe('/break/p1');
  });

  it('an entry not rated − goes to its entry sheet', async () => {
    at('/break/new/teeth/cue', undefined, { ...readyDraft(), entryId: 'teeth' });
    await settle();
    expect(hash()).toBe('/entry/teeth');
  });

  it('a bookend goes to its entry sheet', async () => {
    at('/break/new/sleep/cue', undefined, { ...readyDraft(), entryId: 'sleep' });
    await settle();
    expect(hash()).toBe('/entry/sleep');
  });

  it('an unknown step becomes the cue step and keeps the way out', async () => {
    at('/break/new/e2/nope');
    await settle();
    expect(hash()).toBe('/break/new/e2/cue');
    expect(navState()).toMatchObject({ nepDepth: 1, wizardBase: 0 });
  });
});

describe('B0 Chọn việc muốn bớt', () => {
  it('lists the − entries that are not bookends, in day order, with their sub lines', () => {
    setup({ data: day({ breakPlans: byId(livePlan('p1', { events: [avoided('2026-10-21'), avoided('2026-10-21', 1)] })) }), stack: ['/break/pick'] });
    expect(screen.getByRole('heading', { level: 1, name: b.pickTitle })).toHaveFocus();
    expect(screen.getByText(b.pickLead)).toBeInTheDocument();
    const rows = screen.getAllByRole('listitem');
    expect(rows.map((r) => r.textContent)).toEqual([`${PHONE} 06:32, ở phòng ngủ`, `${VIDEO} ${b.pickLive(2)}`]);
  });

  it('a row with a live plan opens it; another row starts the wizard with B0 as its base', async () => {
    setup({ data: day({ breakPlans: byId(livePlan('p1')) }), stack: ['/day', '/break/pick'] });
    await userEvent.click(screen.getByRole('button', { name: new RegExp(VIDEO) }));
    expect(hash()).toBe('/break/p1');
    await historyBack();
    await userEvent.click(screen.getByRole('button', { name: new RegExp(PHONE) }));
    expect(hash()).toBe('/break/new/e2/cue');
    expect(navState()).toMatchObject({ nepDepth: 2, wizardBase: 1 });
  });

  it('empty: offers Đánh giá lại', async () => {
    const data = day();
    for (const id of ['e2', 'e4']) data.entries[id] = { ...data.entries[id]!, rating: '=' };
    setup({ data, stack: ['/break/pick'] });
    expect(screen.getByText(b.pickEmpty)).toBeInTheDocument();
    await click(b.pickRate);
    expect(hash()).toBe('/edit-day/rate');
  });

  it('Quay lại on a deep link goes to the method card', async () => {
    setup({ stack: ['/break/pick'] });
    await click(copy.common.back);
    expect(hash()).toBe('/about/bot');
  });
});

describe('B2 edit one part', () => {
  const p1 = (over: Partial<BreakPlan> = {}) =>
    plan('p1', {
      entryId: 'e2',
      invisible: [planTask('t1', 'Chuyển cục sạc ra khỏi phòng ngủ', { doneAt: '2026-10-20T00:00:00.000Z' })],
      difficult: [planTask('t2', 'Tắt wifi lúc 23:00')],
      ...over,
    });
  const edit = (part: string, over: Partial<BreakPlan> = {}, data?: AppData) =>
    setup({ data: data ?? day({ breakPlans: byId(p1(over)) }), stack: ['/day', '/break/p1', `/break/p1/edit/${part}`] });
  const saved = () => store().breakPlans.p1!;

  it('an unknown plan goes to Ngày', async () => {
    setup({ stack: ['/day', '/break/zzz/edit/hide'] });
    await settle();
    expect(hash()).toBe('/day');
  });

  it('an ended plan goes to its sheet', async () => {
    edit('hide', { status: 'ended', reviewOn: undefined, endedAt: '2026-10-21T00:00:00.000Z' });
    await settle();
    expect(hash()).toBe('/break/p1');
  });

  it('an unknown part goes to the plan sheet', async () => {
    edit('nope');
    await settle();
    expect(hash()).toBe('/break/p1');
  });

  it('tasks: done ones ticked, undone ones removable, an unchosen suggestion becomes a task', async () => {
    edit('block');
    expect(screen.getByRole('heading', { level: 1, name: b.edit.titles.block })).toHaveFocus();
    expect(screen.getByText(b.levers.blockAsk)).toBeInTheDocument();
    expect(screen.getByText(b.levers.blockNote)).toBeInTheDocument();
    expect(screen.getByRole('checkbox', { name: 'Tắt wifi lúc 23:00' })).not.toBeChecked();
    await userEvent.click(screen.getByRole('checkbox', { name: 'Tắt wifi lúc 23:00' }));
    expect(saved().difficult[0]?.doneAt).toBeDefined();
    expect(screen.queryByRole('button', { name: b.levers.removeName('Tắt wifi lúc 23:00') })).toBeNull();
    await userEvent.click(screen.getByRole('checkbox', { name: 'Tắt wifi lúc 23:00' }));
    expect(saved().difficult[0]?.doneAt).toBeUndefined();

    // An unchosen suggestion is an add button, not a checkbox: here a checkbox only means done.
    expect(screen.queryByRole('checkbox', { name: b.suggest.block.phone[0] })).toBeNull();
    await userEvent.click(screen.getByRole('button', { name: b.edit.addName(b.suggest.block.phone[0]!) }));
    expect(saved().difficult.map((t) => t.text)).toEqual(['Tắt wifi lúc 23:00', b.suggest.block.phone[0]]);
    // It becomes an undone task row; focus moves to the next suggestion, not onto the new checkbox.
    expect(screen.getByRole('checkbox', { name: b.suggest.block.phone[0] })).not.toBeChecked();
    expect(screen.getByRole('button', { name: b.edit.addName(b.suggest.block.phone[1]!) })).toHaveFocus();
    expect(screen.getByRole('button', { name: b.levers.removeName(b.suggest.block.phone[0]) })).toBeInTheDocument();

    await click(b.levers.removeName('Tắt wifi lúc 23:00'));
    expect(saved().difficult.map((t) => t.text)).toEqual([b.suggest.block.phone[0]]);
  });

  it('the last task cannot be removed: the inline line says why', async () => {
    edit('hide', { invisible: [planTask('t1', 'Chuyển cục sạc ra khỏi phòng ngủ')], difficult: [] });
    await click(b.levers.removeName('Chuyển cục sạc ra khỏi phòng ngủ'));
    expect(screen.getByText(b.levers.lastTask)).toBeInTheDocument();
    expect(saved().invisible).toHaveLength(1);
  });

  it('Viết cách khác adds a task; Xong adds what is still typed and goes back', async () => {
    edit('hide');
    await click(b.levers.write);
    await userEvent.type(screen.getByRole('textbox', { name: b.levers.write }), 'Cất sạc vào tủ{Enter}');
    expect(saved().invisible.map((t) => t.text)).toEqual(['Chuyển cục sạc ra khỏi phòng ngủ', 'Cất sạc vào tủ']);
    await userEvent.type(screen.getByRole('textbox', { name: b.levers.write }), 'Gỡ app khỏi màn hình chính');
    const done = screen.getByRole('button', { name: b.edit.done });
    act(() => {
      done.click();
      done.click();
    });
    await settle();
    expect(saved().invisible.map((t) => t.text)).toEqual([
      'Chuyển cục sạc ra khỏi phòng ngủ',
      'Cất sạc vào tủ',
      'Gỡ app khỏi màn hình chính',
    ]);
    expect(hash()).toBe('/break/p1');
  });

  it('who: the identity saves at once, the statement on blur', async () => {
    edit('who');
    await userEvent.click(screen.getByRole('radio', { name: 'Tôi là người giữ sức khỏe' }));
    expect(saved().identityId).toBe('i1');
    await userEvent.click(screen.getByRole('radio', { name: b.review.whoUnsure }));
    expect(saved().identityId).toBeUndefined();

    await userEvent.click(screen.getByRole('radio', { name: 'Tôi là người' }));
    expect(saved().statement).toBeUndefined();
    const input = screen.getByRole('textbox', { name: 'Tôi là người' });
    await userEvent.type(input, 'để điện thoại ngoài phòng ngủ.');
    expect(saved().statement).toBeUndefined();
    await userEvent.tab();
    expect(saved().statement).toEqual({ kind: 'iAm', text: 'để điện thoại ngoài phòng ngủ' });
    await userEvent.click(screen.getByRole('radio', { name: 'Tôi không phải người' }));
    expect(saved().statement).toEqual({ kind: 'iAmNot', text: 'để điện thoại ngoài phòng ngủ' });
  });

  it('cue: choices save at once, texts on blur and an emptied text clears', async () => {
    edit('cue', { cue: { feelings: ['tired'], people: 'một mình' }, need: 'other', needNote: 'cho có việc' });
    expect(screen.getByRole('heading', { level: 1, name: b.edit.titles.cue })).toBeInTheDocument();
    await click(b.cue.feelings.lonely);
    expect(saved().cue.feelings).toEqual(['tired', 'lonely']);
    const people = screen.getByLabelText(b.cue.peopleLabel);
    await userEvent.clear(people);
    await userEvent.tab();
    expect(saved().cue.people).toBeUndefined();
    await click(b.cue.change);
    await userEvent.click(screen.getByRole('radio', { name: /Thức dậy/ }));
    expect(saved().cue.precedingEntryId).toBe('wake');
    await click(b.cue.needs.rest);
    expect(saved().need).toBe('rest');
    expect(saved().needNote).toBeUndefined();
  });

  it('attract: the reframe and the sentence to say out loud, cleared one at a time', async () => {
    edit('attract', { unattractive: { reframe: 'Dậy nhẹ đầu', pointAndCall: 'Mình sắp lướt' } });
    const reframe = screen.getByLabelText(b.review.reframeLabel);
    expect(screen.getByLabelText(b.review.callLabel)).toHaveAccessibleDescription(b.review.callHint);
    await userEvent.clear(reframe);
    await userEvent.tab();
    expect(saved().unattractive).toEqual({ pointAndCall: 'Mình sắp lướt' });
  });

  it('contract: the fields save on blur, then Tạo thẻ cam kết opens the card', async () => {
    edit('contract');
    expect(screen.queryByRole('button', { name: b.sheet.contractMake })).toBeNull();
    await userEvent.type(screen.getByLabelText(b.review.partnerLabel), 'Lan');
    await userEvent.tab();
    expect(saved().unsatisfying).toEqual({ partner: 'Lan' });
    expect(screen.getByLabelText(b.review.consequenceLabel)).not.toHaveAccessibleDescription(b.review.contractNote);
    await click(b.sheet.contractMake);
    expect(hash()).toBe('/break/p1/contract');
  });
});

describe('replacement hand-off', () => {
  it('starts the habit wizard anchored above the entry, with the plan and its identity', async () => {
    const data = day({ breakPlans: byId(plan('p1', { entryId: 'e2', identityId: 'i1', cue: { precedingEntryId: 'alarm', feelings: [] } })) });
    setup({ data, stack: ['/day', '/break/p1'] });
    await click('replace-p1');
    const d = useDraftStore.getState().draft;
    expect(d).toMatchObject({ mode: 'create', breakPlanId: 'p1', anchor: { type: 'entry', id: 'alarm' }, identity: { existingId: 'i1' } });
    expect(hash()).toMatch(/^\/new\//);
    expect(navState()).toMatchObject({ nepDepth: 2, wizardBase: 1 });
  });

  it('never anchors on the − entry itself, and leaves out an archived identity', async () => {
    const data = day({ breakPlans: byId(plan('p1', { entryId: 'e2', identityId: 'i1', cue: { feelings: [] } })) });
    data.identities.i2 = identity('i2', { statement: 'đọc sách' });
    data.identities.i1 = { ...data.identities.i1!, archivedAt: '2026-10-21T00:00:00.000Z' };
    setup({ data });
    await click('replace-p1');
    const d = useDraftStore.getState().draft;
    expect(d?.anchor).not.toEqual({ type: 'entry', id: 'e2' });
    expect(d?.identity).not.toEqual({ existingId: 'i1' });
  });
});

describe('the update toast', () => {
  afterEach(() => {
    stopPersistence();
    window.location.hash = '';
  });

  it('waits while the plan wizard is open, so its reload cannot drop the draft', async () => {
    await initPersistence(memoryKV());
    useUIStore.setState({ toast: null });
    window.location.hash = '#/break/new/e2/levers';
    const register = vi.mocked(device.registerServiceWorker).mock.calls.at(-1);
    if (!register) throw new Error('service worker not registered');
    register[0](vi.fn());
    expect(toast()).toBeNull();
    window.location.hash = '#/break/p1';
    window.dispatchEvent(new HashChangeEvent('hashchange'));
    await settle();
    expect(toast()?.text).toBe(copy.status.update.text);
  });
});

describe('in the app', () => {
  it('the shortest path from the row to a saved plan is 6 taps', async () => {
    useAppStore.setState({ status: 'ready', profile: 'real', data: day(), undo: null, saveState: 'idle', storageKind: 'indexeddb' });
    window.history.replaceState({ nepDepth: 0 }, '', '#/day');
    renderApp();
    await userEvent.click(screen.getAllByRole('button', { name: new RegExp(`^06:32, ${PHONE}`) })[0]!); // 1
    await userEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: b.start })); // 2
    expect(hash()).toBe('/break/new/e2/cue');
    await click(b.next); // 3
    await userEvent.click(screen.getByRole('checkbox', { name: b.suggest.hide.phone[0] })); // 4
    await click(b.next); // 5
    await click(b.review.start); // 6
    await settle();
    expect(hash()).toBe('/day');
    expect(plans()).toHaveLength(1);
    expect(toast()?.text).toBe(b.review.started(PHONE));
  });
});
