// Id integrity across screens, through the whole app: no duplicate ids, no aria idref that points
// at nothing, and one <h1> on screen.
import { fireEvent, screen, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { vi as copy } from '../copy/vi';
import { byId, identity } from '../domain/__fixtures__/builders';
import { emptyData } from '../domain/empty';
import { reviewWeek } from '../domain/review';
import { runsInOrder } from '../domain/scorecardRuns';
import { makeDemoData } from '../domain/seed';
import { addDays } from '../domain/time';
import { setFixedNow } from '../platform/clock';
import { newId } from '../platform/ids';
import { at, day, hashPath, NOW, renderApp, resetStores, settle, TODAY, topDialog } from '../test/appHarness';
import { HABIT_PAGES } from './routes';

const IDREFS = ['aria-describedby', 'aria-labelledby', 'aria-controls'];
/** Demo H5: asked about its feel on today's check-off. */
const H5 = 'Rót cốc nước để sẵn cạnh giường';

function expectIntegrity() {
  const ids = [...document.querySelectorAll('[id]')].map((e) => e.id);
  expect(ids.length, 'duplicate ids').toBe(new Set(ids).size);
  for (const el of document.querySelectorAll(IDREFS.map((a) => `[${a}]`).join(','))) {
    if (el.closest('dialog:not([open])')) continue;
    for (const a of IDREFS) {
      for (const id of (el.getAttribute(a) ?? '').split(/\s+/).filter(Boolean)) {
        expect(document.getElementById(id), `${a}=${id} on ${el.outerHTML.slice(0, 120)}`).not.toBeNull();
      }
    }
  }
  const h1 = [...document.querySelectorAll('h1')].filter((h) => !h.closest('dialog:not([open])'));
  expect(h1.length, 'h1 count').toBe(1);
}

const twoIdentities = () =>
  day({
    data: { identities: byId(identity('i1', { statement: 'đọc sách' }), identity('i2', { statement: 'giữ sức khỏe', order: 2 })) },
  });

beforeEach(() => setFixedNow(NOW));
afterEach(() => setFixedNow(null));

describe('id integrity', () => {
  const habitPages = HABIT_PAGES.map((page) => `/habit/h1/${page}`);
  for (const path of ['/entry/e1', '/entry/e1/bieu-tuong', '/habit/h1', ...habitPages, '/settings', '/identities', '/identities/i1', '/habit/h1/edit']) {
    it(path, async () => {
      resetStores(twoIdentities());
      at(path, 1);
      renderApp();
      await settle();
      expectIntegrity();
    });
  }

  // v1.1 break screens (SPEC §13.8 "axe passes on B0–B4 and the wizard"), on the demo plans P1 and P2.
  const demo = makeDemoData(TODAY, newId, NOW.toISOString());
  const plans = Object.values(demo.breakPlans);
  const free = Object.values(demo.entries).find((e) => e.rating === '-' && !e.role && !plans.some((p) => p.entryId === e.id));
  const breakPaths = [
    '/',
    '/day',
    '/break/pick',
    ...plans.flatMap((p) => [
      `/break/${p.id}`,
      `/break/${p.id}/reflect`,
      `/break/${p.id}/contract`,
      ...['who', 'cue', 'hide', 'attract', 'block', 'contract'].map((part) => `/break/${p.id}/edit/${part}`),
    ]),
  ];
  for (const path of breakPaths) {
    it(`demo ${path.replace(/\/break\/[^/]+(?=\/|$)/, (m) => (m === '/break/pick' ? m : '/break/:id'))}`, async () => {
      resetStores(demo);
      at(path, 1);
      renderApp();
      await settle();
      expectIntegrity();
    });
  }

  // v1.2 screens (SPEC §14.8 "Accessibility"), on the demo: R1 in both modes, S1, S2, S3 for every
  // stored run (the baseline shows the first-run view), and the two new cards.
  const week = reviewWeek(TODAY);
  const reflectPaths: [string, string][] = [
    ['R1 full mode', `/review/${week}`],
    ['R1 notes mode', `/review/${addDays(week, -7)}`],
    ['S1', '/scorecard/again'],
    ['S2', '/scorecard/again/rate'],
    ...runsInOrder(demo).map((run): [string, string] => [`S3 (${run.kind})`, `/scorecard/runs/${run.id}`]),
    ['card vua-suc', '/about/vua-suc'],
    ['card nhin-lai', '/about/nhin-lai'],
  ];
  for (const [label, path] of reflectPaths) {
    it(`demo ${label}`, async () => {
      resetStores(demo);
      at(path, 1);
      renderApp();
      await settle();
      expect(hashPath()).toBe(path);
      expectIntegrity();
    });
  }

  it('R1 with the Tăng cường độ dialog open over it', async () => {
    resetStores(demo);
    at(`/review/${week}`, 1);
    renderApp();
    await settle();
    fireEvent.click(screen.getByRole('button', { name: copy.review.habit.adviceName(copy.review.habit.upgrade, 'Mở sách, đọc 1 trang') }));
    await settle();
    expect(document.querySelector('dialog[open]')).not.toBeNull();
    expectIntegrity();
  });

  it('the check-off toast with feel choices', async () => {
    resetStores(demo);
    at('/day', 0);
    renderApp();
    await settle();
    fireEvent.click(screen.getByRole('button', { name: copy.today.checkLabel(H5) }));
    await settle();
    const group = screen.getByRole('group', { name: copy.habit.feel.askToast });
    for (const b of within(group).getAllByRole('button')) expect(b).toHaveAttribute('aria-pressed', 'false');
    expectIntegrity();
  });

  it('the habit sheet with its feel group open', async () => {
    resetStores(demo);
    at('/day', 0);
    renderApp();
    await settle();
    fireEvent.click(screen.getByRole('button', { name: (name) => /^(Sau khi|Khi) /u.test(name) && name.endsWith(`: ${H5}`) }));
    await settle();
    // The sheet's own Đã làm (Ngày's backfill block has one too).
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.habit.today.markDone }));
    await settle();
    const sheet = topDialog();
    const reveal = within(sheet).getByRole('button', { name: copy.habit.feel.reveal });
    expect(reveal).toHaveAttribute('aria-expanded', 'true');
    expect(document.getElementById(reveal.getAttribute('aria-controls') ?? '')).not.toBeNull();
    expect(within(sheet).getByRole('group', { name: copy.habit.feel.ask })).toBeInTheDocument();
    expectIntegrity();
  });

  it('the plan wizard, step by step', async () => {
    if (!free) throw new Error('the demo has a − entry without a plan');
    resetStores(demo);
    at(`/entry/${free.id}`, 1);
    renderApp();
    await settle();
    fireEvent.click(screen.getByRole('button', { name: copy.breakPlan.start }));
    await settle();
    expectIntegrity();
    fireEvent.click(screen.getByRole('button', { name: copy.breakPlan.next }));
    await settle();
    expectIntegrity();
    fireEvent.click(screen.getAllByRole('checkbox')[0] as HTMLElement);
    fireEvent.click(screen.getByRole('button', { name: copy.breakPlan.next }));
    await settle();
    expectIntegrity();
  });

  it('the list pass asking for the times, with a prompt, then with an open editor', async () => {
    const d = emptyData(NOW.toISOString());
    resetStores({ ...d, progress: { ...d.progress, onboardingStep: 'list' } });
    at('/onboarding/list');
    renderApp();
    await settle();
    const list = copy.onboarding.list;
    // The unread-time error describes the field too.
    const clock = screen.getByRole('textbox', { name: list.askWakeInput });
    fireEvent.change(clock, { target: { value: 'sớm' } });
    fireEvent.keyDown(clock, { key: 'Enter' });
    await settle();
    expectIntegrity();
    fireEvent.click(within(screen.getByRole('group', { name: list.askWake })).getByRole('button', { name: '06:30' }));
    // Past the 400 ms in which a second time chip counts as the end of a double tap.
    await settle(450);
    fireEvent.click(within(screen.getByRole('group', { name: list.askSleep })).getByRole('button', { name: '23:00' }));
    await settle();
    const input = screen.getByRole('textbox', { name: list.inputLabel });
    fireEvent.change(input, { target: { value: 'dậy và tắm' } });
    fireEvent.keyDown(input, { key: 'Enter' });
    await settle();
    expectIntegrity();
    fireEvent.click(screen.getByRole('button', { name: /Thức dậy/ }));
    await settle();
    expectIntegrity();
  });
});
