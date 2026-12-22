// The whole app under StrictMode on hash routing: every route renders, odd but valid documents do
// not crash, the first run reaches the wizard, and the theme hint is not replaced before hydrate.
import { act, cleanup, fireEvent, screen } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { vi as copy } from '../copy/vi';
import { appData, byId, entry, habit } from '../domain/__fixtures__/builders';
import { emptyData } from '../domain/empty';
import { reviewWeek } from '../domain/review';
import { makeDemoData } from '../domain/seed';
import { addDays } from '../domain/time';
import type { AppData } from '../domain/types';
import { setFixedNow } from '../platform/clock';
import { newId } from '../platform/ids';
import { useAppStore } from '../store/appStore';
import { useDraftStore } from '../store/draftStore';
import { at, day, goBack, hashPath, NOW, renderApp, resetStores, settle, store, TODAY } from '../test/appHarness';

/** A sweep renders the whole app once per route; on a busy machine that outlasts the 5 s default. */
const SWEEP_TIMEOUT_MS = 30_000;

let errors: unknown[][] = [];
beforeEach(() => {
  setFixedNow(NOW);
  errors = [];
  vi.spyOn(console, 'error').mockImplementation((...args: unknown[]) => {
    errors.push(args);
  });
});
afterEach(() => {
  setFixedNow(null);
  vi.restoreAllMocks();
});

const fallbackShown = () => screen.queryByText(copy.status.errorBoundary.title) !== null;
/** console.error output other than React's act() warnings. */
const loudErrors = () =>
  errors.filter((e) => !String(e[0]).includes('not wrapped in act')).map((e) => String(e[0]).slice(0, 300));

async function visit(data: AppData, path: string, profile: 'real' | 'demo' = 'real') {
  resetStores(data);
  useAppStore.setState({ profile });
  at(path, 1);
  renderApp();
  await settle();
  const result = { path, landed: hashPath(), crashed: fallbackShown() };
  cleanup();
  return result;
}

describe('the app shell', () => {
  it('opens and closes the habit sheet through history', async () => {
    resetStores(day());
    at('/day');
    renderApp();
    expect(screen.getByRole('heading', { level: 1 })).toBeInTheDocument();
    fireEvent.click(screen.getByRole('button', { name: 'Sau khi pha cà phê: Mở sách, đọc 1 trang' }));
    expect(hashPath()).toBe('/habit/h1');
    expect(window.history.state).toEqual({ nepDepth: 1 });
    await settle();
    expect(document.querySelector('dialog[open]')).not.toBeNull();
    await goBack();
    expect(hashPath()).toBe('/day');
  });
});

describe('every route renders without the error boundary', () => {
  it('the demo profile, on every screen and every sheet', async () => {
    const data = makeDemoData(TODAY, newId, NOW.toISOString());
    const paths = [
      '/',
      '/day',
      '/identities',
      '/settings',
      '/edit-day',
      '/edit-day/rate',
      '/about',
      '/about/cham',
      ...Object.keys(data.habits).flatMap((id) => [`/habit/${id}`, `/habit/${id}/edit`]),
      ...Object.keys(data.identities).map((id) => `/identities/${id}`),
      ...Object.keys(data.entries).map((id) => `/entry/${id}`),
      '/about/bot',
      '/break/pick',
      ...Object.values(data.breakPlans).flatMap((p) => [
        `/break/${p.id}`,
        `/break/${p.id}/reflect`,
        `/break/${p.id}/contract`,
        ...['who', 'cue', 'hide', 'attract', 'block', 'contract'].map((part) => `/break/${p.id}/edit/${part}`),
        `/break/new/${p.entryId}/cue`,
      ]),
      ...Object.values(data.entries)
        .filter((e) => e.rating === '-' && !e.role)
        .map((e) => `/break/new/${e.id}/cue`),
      // v1.2 (SPEC §14.2): R1 in full and notes mode, the re-run, every stored run, the two new cards.
      '/review',
      `/review/${reviewWeek(TODAY)}`,
      `/review/${addDays(reviewWeek(TODAY), -7)}`,
      '/scorecard/again',
      '/scorecard/again/rate',
      ...Object.keys(data.scorecardRuns).map((id) => `/scorecard/runs/${id}`),
      '/about/vua-suc',
      '/about/nhin-lai',
    ];
    const results = [];
    for (const p of paths) results.push(await visit(data, p, 'demo'));
    expect(results.filter((r) => r.crashed)).toEqual([]);
    expect(loudErrors()).toEqual([]);
  }, SWEEP_TIMEOUT_MS);

  it('unknown ids land on the nearest list', async () => {
    const results = [];
    for (const p of [
      '/habit/nope',
      '/habit/nope/edit',
      '/entry/nope',
      '/identities/nope',
      '/about/nope',
      '/new/nope',
      '/nope',
      '/break/nope',
      '/break/nope/reflect',
      '/break/nope/contract',
      '/break/nope/edit/hide',
      '/break/new/nope/cue',
      '/review/nope',
      '/review/2026-10-13',
      '/review/2026-09-28',
      '/scorecard/runs/nope',
    ]) {
      results.push(await visit(day(), p));
    }
    expect(results.map((r) => [r.path, r.landed, r.crashed])).toEqual([
      ['/habit/nope', '/day', false],
      ['/habit/nope/edit', '/day', false],
      ['/entry/nope', '/day', false],
      ['/identities/nope', '/identities', false],
      ['/about/nope', '/about', false],
      ['/new/nope', '/day', false],
      ['/nope', '/', false],
      ['/break/nope', '/day', false],
      ['/break/nope/reflect', '/day', false],
      ['/break/nope/contract', '/day', false],
      ['/break/nope/edit/hide', '/day', false],
      ['/break/new/nope/cue', '/day', false],
      // Not a Monday, not a date, an old week never saved: R1's guard. An unknown run: S3's.
      ['/review/nope', '/identities', false],
      ['/review/2026-10-13', '/identities', false],
      ['/review/2026-09-28', '/identities', false],
      ['/scorecard/runs/nope', '/identities', false],
    ]);

    // Names every plain object answers to are unknown ids too: a record must not find Object's
    // constructor or prototype under them.
    const routes: [string, string][] = [
      ['/habit/:id', '/day'],
      ['/habit/:id/edit', '/day'],
      ['/entry/:id', '/day'],
      ['/identities/:id', '/identities'],
      ['/break/:id', '/day'],
      ['/break/:id/reflect', '/day'],
      ['/break/:id/contract', '/day'],
      ['/break/:id/edit/hide', '/day'],
      ['/break/new/:id/cue', '/day'],
      ['/scorecard/runs/:id', '/identities'],
    ];
    const inherited = [];
    const expected = [];
    for (const name of ['constructor', '__proto__', 'toString']) {
      for (const [route, landed] of routes) {
        const path = route.replace(':id', name);
        inherited.push(await visit(day(), path));
        expected.push([path, landed, false]);
      }
    }
    expect(inherited.map((r) => [r.path, r.landed, r.crashed])).toEqual(expected);
    expect(loudErrors()).toEqual([]);
  }, SWEEP_TIMEOUT_MS);
});

describe('odd but valid documents', () => {
  it('an orphan, a habit without identity, a retired anchor and a paused habit crash no screen', async () => {
    const data = day({
      habits: [
        habit('orphan', { anchor: { type: 'entry', id: 'gone' } }),
        habit('noIdentity', { identityId: 'nobody', anchor: { type: 'entry', id: 'e2' } }),
        habit('retired', { lifecycle: 'retired', retiredAt: '2026-10-10T00:00:00.000Z', anchor: { type: 'entry', id: 'e1' } }),
        habit('onRetired', { anchor: { type: 'habit', id: 'retired' } }),
        habit('paused', { lifecycle: 'paused', pauses: [{ from: '2026-10-20' }], anchor: { type: 'entry', id: 'e3' } }),
      ],
    });
    const results = [];
    for (const p of [
      '/',
      '/day',
      '/identities',
      '/identities/i1',
      '/edit-day',
      ...['orphan', 'noIdentity', 'retired', 'onRetired'].flatMap((id) => [`/habit/${id}`, `/habit/${id}/edit`]),
      '/habit/paused',
      `/review/${reviewWeek(TODAY)}`,
      '/scorecard/again',
      '/scorecard/again/rate',
    ]) {
      results.push(await visit(data, p));
    }
    expect(results.filter((r) => r.crashed)).toEqual([]);
    expect(loudErrors()).toEqual([]);
  }, SWEEP_TIMEOUT_MS);

  it('only the bookends and no identity: Ngày, "+ Thói quen" and "Thêm thói quen mới" do not crash', async () => {
    const base = appData();
    resetStores(
      appData({
        entries: byId(
          entry('wake', { role: 'wake', label: 'Thức dậy', timeMin: 390, order: 1000 }),
          entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1380, order: 1_000_000 }),
        ),
        progress: { ...base.progress, onboardingStep: 'done', ratedAt: '2026-10-01T00:00:00.000Z' },
      }),
    );
    at('/day', 0);
    renderApp();
    await settle();
    // The wake bookend is the only entry a first habit can follow, so it carries the mark; the wizard
    // asks for the day first.
    fireEvent.click(screen.getByRole('button', { name: copy.today.anchorMarkName('Thức dậy') }));
    await settle();
    expect(hashPath()).toBe('/edit-day');
    expect(fallbackShown()).toBe(false);
    await goBack();
    expect(hashPath()).toBe('/day');
    fireEvent.click(screen.getByRole('button', { name: copy.today.addHabit }));
    await settle();
    expect(hashPath()).toBe('/edit-day');
    expect(fallbackShown()).toBe(false);
  });
});

describe('first run', () => {
  async function addLine(text: string) {
    const input = screen.getByRole('textbox', { name: copy.onboarding.list.inputLabel });
    fireEvent.change(input, { target: { value: text } });
    fireEvent.keyDown(input, { key: 'Enter' });
    await settle(5);
  }

  it('walks O1 to O5 and into the wizard without bouncing', async () => {
    const o = copy.onboarding;
    resetStores(emptyData('2026-10-22T00:00:00.000Z'));
    at('/day');
    renderApp();
    await settle();
    expect(hashPath()).toBe('/onboarding');

    fireEvent.click(screen.getByRole('button', { name: o.welcome.start }));
    await settle();
    expect(hashPath()).toBe('/onboarding/list');
    // The bookends exist once, although both O1 and the list pass's mount effect create them.
    expect(Object.values(store().entries).filter((e) => e.role)).toHaveLength(2);
    // Their times come first, one tap each.
    fireEvent.click(screen.getByRole('button', { name: '06:30' }));
    // Past the 400 ms in which a second time chip counts as the end of a double tap.
    await settle(450);
    fireEvent.click(screen.getByRole('button', { name: '23:00' }));
    await settle();
    expect(Object.values(store().entries).filter((e) => e.role).map((e) => e.timeMin).sort()).toEqual([1380, 390]);

    await addLine('6h45 đánh răng');
    await addLine('7h pha cà phê');
    await addLine('7h15 ăn sáng');
    fireEvent.click(screen.getByRole('button', { name: o.list.finish }));
    await settle();
    expect(hashPath()).toBe('/onboarding/identity');

    fireEvent.click(screen.getByRole('button', { name: 'đọc sách' }));
    fireEvent.click(screen.getByRole('button', { name: copy.common.next }));
    await settle();
    expect(hashPath()).toBe('/onboarding/rate');

    for (let i = 0; i < 5; i++) {
      const radio = screen.queryAllByRole('radio')[0];
      if (!radio) break;
      fireEvent.click(radio);
      // The first run flies the card into its jar (420ms) before the next one comes.
      await settle(480);
    }
    fireEvent.click(screen.getByRole('button', { name: o.rate.finish }));
    await settle();
    expect(hashPath()).toBe('/onboarding/summary');

    fireEvent.click(screen.getByRole('button', { name: /pha cà phê/i }));
    await settle();
    expect(store().progress.onboardingStep).toBe('done');
    expect(useDraftStore.getState().draft?.anchor?.type).toBe('entry');
    expect(hashPath()).toBe('/new/behavior');
  }, SWEEP_TIMEOUT_MS);
});

describe('theme', () => {
  afterEach(() => {
    delete document.documentElement.dataset.theme;
  });

  it('keeps the first-paint theme while loading, then applies the document\'s choice', async () => {
    document.documentElement.dataset.theme = 'dark';
    useAppStore.setState({ status: 'loading', data: emptyData(new Date(0).toISOString()) });
    at('/day');
    renderApp();
    await settle();
    // emptyData says 'system' until hydrate: the hint main.tsx applied stays.
    expect(document.documentElement.dataset.theme).toBe('dark');

    const data = day();
    act(() => useAppStore.setState({ status: 'ready', data: { ...data, settings: { ...data.settings, theme: 'light' } } }));
    expect(document.documentElement.dataset.theme).toBe('light');
  });

  it('keeps it on the recovery screen, which has no document to read the choice from', async () => {
    document.documentElement.dataset.theme = 'dark';
    useAppStore.setState({ status: 'recovery', data: emptyData(new Date(0).toISOString()) });
    at('/day');
    renderApp();
    await settle();
    expect(document.documentElement.dataset.theme).toBe('dark');
  });
});
