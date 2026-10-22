// Id integrity across screens, through the whole app: no duplicate ids, no aria idref that points
// at nothing, and one <h1> on screen.
import { fireEvent, screen } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { vi as copy } from '../copy/vi';
import { byId, identity } from '../domain/__fixtures__/builders';
import { emptyData } from '../domain/empty';
import { setFixedNow } from '../platform/clock';
import { at, day, NOW, renderApp, resetStores, settle } from '../test/appHarness';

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
