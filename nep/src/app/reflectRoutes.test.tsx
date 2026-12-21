// The v1.2 routes (SPEC §14.2 "Route table"): five full screens inside the Switch, none of them part
// of the TodayScreen group, none with the tab bar.
import { cleanup, screen } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { vi as copy } from '../copy/vi';
import { reviewWeek } from '../domain/review';
import { runsInOrder } from '../domain/scorecardRuns';
import { makeDemoData } from '../domain/seed';
import { setFixedNow } from '../platform/clock';
import { newId } from '../platform/ids';
import { at, hashPath, NOW, renderApp, resetStores, settle, TODAY } from '../test/appHarness';
import { paths } from './routes';

/** Several full-app renders; on a busy machine that outlasts the 5 s default. */
const TIMEOUT_MS = 20_000;

beforeEach(() => {
  setFixedNow(NOW);
  vi.spyOn(console, 'error').mockImplementation(() => {});
});
afterEach(() => {
  setFixedNow(null);
  vi.restoreAllMocks();
});

describe('paths', () => {
  it('builds the five v1.2 routes', () => {
    expect(paths.review).toBe('/review');
    expect(paths.reviewWeek('2026-10-12')).toBe('/review/2026-10-12');
    expect(paths.rerun).toBe('/scorecard/again');
    expect(paths.rerunRate).toBe('/scorecard/again/rate');
    expect(paths.scorecardRun('r1')).toBe('/scorecard/runs/r1');
  });
});

describe('the v1.2 screens', () => {
  it(
    'render as full screens: one h1, no tab bar, no Ngày underneath, no error boundary',
    async () => {
      const data = makeDemoData(TODAY, newId, NOW.toISOString());
      const run = runsInOrder(data).at(-1);
      const targets = [
        paths.reviewWeek(reviewWeek(TODAY)),
        paths.rerun,
        paths.rerunRate,
        ...(run ? [paths.scorecardRun(run.id)] : []),
      ];
      expect(targets).toHaveLength(4);
      const seen: { path: string; landed: string; h1: number; tabBar: boolean; today: boolean; crashed: boolean }[] = [];
      for (const path of targets) {
        resetStores(data);
        at(path, 1);
        renderApp();
        await settle();
        seen.push({
          path,
          landed: hashPath(),
          h1: screen.queryAllByRole('heading', { level: 1 }).length,
          tabBar: screen.queryByRole('navigation') !== null,
          today: screen.queryByRole('heading', { level: 1, name: copy.today.title }) !== null,
          crashed: screen.queryByText(copy.status.errorBoundary.title) !== null,
        });
        cleanup();
      }
      expect(seen).toEqual(
        targets.map((path) => ({ path, landed: path, h1: 1, tabBar: false, today: false, crashed: false })),
      );
    },
    TIMEOUT_MS,
  );

  it(
    "'/review' never stays: it redirects with replace",
    async () => {
      resetStores(makeDemoData(TODAY, newId, NOW.toISOString()));
      at(paths.review, 1);
      renderApp();
      await settle();
      expect(hashPath()).not.toBe(paths.review);
      expect(window.history.state).toMatchObject({ nepDepth: 1 });
      cleanup();
    },
    TIMEOUT_MS,
  );
});
