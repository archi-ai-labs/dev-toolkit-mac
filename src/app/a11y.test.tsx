// Id integrity across screens, through the whole app: no duplicate ids, no aria idref that points
// at nothing, and one <h1> on screen.
import { fireEvent, screen } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { vi as copy } from '../copy/vi';
import { byId, identity } from '../domain/__fixtures__/builders';
import { emptyData } from '../domain/empty';
import { makeDemoData } from '../domain/seed';
import { setFixedNow } from '../platform/clock';
import { newId } from '../platform/ids';
import { at, day, NOW, renderApp, resetStores, settle, TODAY } from '../test/appHarness';

const IDREFS = ['aria-describedby', 'aria-labelledby', 'aria-controls'];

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
  for (const path of ['/entry/e1', '/habit/h1', '/settings', '/identities', '/identities/i1', '/habit/h1/edit']) {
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

  it('the list pass with a prompt, then with an open editor', async () => {
    const d = emptyData(NOW.toISOString());
    resetStores({ ...d, progress: { ...d.progress, onboardingStep: 'list' } });
    at('/onboarding/list');
    renderApp();
    await settle();
    const input = screen.getByRole('textbox', { name: copy.onboarding.list.inputLabel });
    fireEvent.change(input, { target: { value: 'dậy và tắm' } });
    fireEvent.keyDown(input, { key: 'Enter' });
    await settle();
    expectIntegrity();
    fireEvent.click(screen.getByRole('button', { name: /Thức dậy/ }));
    await settle();
    expectIntegrity();
  });
});
