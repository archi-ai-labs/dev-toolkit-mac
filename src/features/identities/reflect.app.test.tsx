// Bản thân's reflection rows and the About "Nhìn lại" tool through the whole app (StrictMode, hash
// routing) over the demo: what the demo must show (SPEC §14.8), and the depth each opener records.
import { fireEvent, screen, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { vi as copy } from '../../copy/vi';
import { makeDemoData } from '../../domain/seed';
import { setFixedNow } from '../../platform/clock';
import { newId } from '../../platform/ids';
import { at, goBack, hashPath, NOW, renderApp, resetStores, settle, TODAY } from '../../test/appHarness';

vi.setConfig({ testTimeout: 20_000 });

const r = copy.identities.reflect;

beforeEach(() => setFixedNow(NOW));
afterEach(() => setFixedNow(null));

/** The demo on Thursday 2026-10-22: the review week is 12/10–18/10, the week before it is saved with
 *  three notes, the re-run was on today − 30 (22/09/2026) and the baseline on today − 41. */
async function openDemo(path: string, depth = 1) {
  resetStores(makeDemoData(TODAY, newId, NOW.toISOString()));
  at(path, depth);
  renderApp();
  await settle();
}

/** An item to tap (as on the sheets): a link named by its title, its line as the description. */
function itemWith(title: string, sub: string, scope: HTMLElement = document.body): HTMLElement {
  const el = within(scope).getByRole('link', { name: title });
  expect(el).toHaveAccessibleDescription(sub);
  return el;
}

const historyList = () => {
  const toggle = screen.getByRole('button', { name: r.history });
  fireEvent.click(toggle);
  const list = document.getElementById(toggle.getAttribute('aria-controls') ?? '');
  if (!list) throw new Error('no history list');
  return list;
};

describe('Bản thân over the demo', () => {
  it('shows the top row, the re-run row and the history without the baseline', async () => {
    await openDemo('/identities');
    expect(itemWith(r.topRow, r.topSub('12/10', '18/10'))).toBeInTheDocument();
    const section = screen.getByRole('region', { name: r.heading });
    expect(itemWith(r.day, r.daySub('22/09/2026'), section)).toBeInTheDocument();
    expect(within(historyList()).getAllByRole('button').map((b) => b.textContent)).toEqual([
      r.historyWeek('05/10', '11/10'),
      r.historyRun('22/09/2026'),
    ]);
  });

  it('the top row opens R1 one step deeper, recording Bản thân as its base, and back returns', async () => {
    await openDemo('/identities');
    fireEvent.click(screen.getByRole('link', { name: r.topRow }));
    await settle();
    expect(hashPath()).toBe('/review/2026-10-12');
    expect(window.history.state).toMatchObject({ nepDepth: 2, reviewBase: 1 });
    expect(screen.getByRole('heading', { level: 1 })).toHaveFocus();

    await goBack();
    expect(hashPath()).toBe('/identities');
    expect(screen.getByRole('heading', { level: 1, name: copy.identities.title })).toBeInTheDocument();
    // Leaving R1 unsaved quiets only the Ngày offer; Bản thân keeps the review.
    expect(screen.getByRole('link', { name: r.topRow })).toBeInTheDocument();
  });

  it('"Kể lại ngày bình thường" opens S1 recording Bản thân as the re-run base', async () => {
    await openDemo('/identities');
    fireEvent.click(itemWith(r.day, r.daySub('22/09/2026')));
    await settle();
    expect(hashPath()).toBe('/scorecard/again');
    expect(window.history.state).toMatchObject({ nepDepth: 2, rerunBase: 1 });
  });

  it('a history run opens S3, and a past week opens R1 for that week', async () => {
    await openDemo('/identities');
    fireEvent.click(within(historyList()).getByRole('button', { name: r.historyRun('22/09/2026') }));
    await settle();
    expect(hashPath()).toMatch(/^\/scorecard\/runs\/.+/);
    expect(screen.getByRole('heading', { level: 1, name: copy.scorecardRun.diff.title })).toHaveFocus();

    await goBack();
    expect(hashPath()).toBe('/identities');
    fireEvent.click(within(historyList()).getByRole('button', { name: r.historyWeek('05/10', '11/10') }));
    await settle();
    expect(hashPath()).toBe('/review/2026-10-05');
    expect(window.history.state).toMatchObject({ nepDepth: 2, reviewBase: 1 });
  });
});

describe('About "Nhìn lại" over the demo', () => {
  it('"Nhìn lại tuần" opens R1 for the review week', async () => {
    await openDemo('/about/nhin-lai');
    fireEvent.click(screen.getByRole('button', { name: copy.about.tools.review }));
    await settle();
    expect(hashPath()).toBe('/review/2026-10-12');
    expect(window.history.state).toMatchObject({ nepDepth: 2, reviewBase: 1 });
  });
});
