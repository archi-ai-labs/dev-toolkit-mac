// The real <App /> under StrictMode on hash routing, the way main.tsx runs it, on top of a ready
// store (as after hydrate). For tests of flows that cross screens and areas; a single screen is
// tested in its own area with a memory router.
import { act, render } from '@testing-library/react';
import { createElement, StrictMode } from 'react';
import { App } from '../app/App';
import { appData, byId, entry, habit, identity } from '../domain/__fixtures__/builders';
import type { AppData, Habit, HabitDraft } from '../domain/types';
import { useAppStore } from '../store/appStore';
import { useDraftStore } from '../store/draftStore';
import { useUIStore } from '../store/uiStore';

export const TODAY = '2026-10-22'; // a Thursday
/** Local wall-clock time, so the logical day and minute hold in any TZ the suite runs in. */
export const NOW = new Date(2026, 9, 22, 7, 40);

/** Thức dậy 06:30, Pha cà phê 07:00 (anchor of h1), Ăn sáng 07:15, Chạy xe đi làm 07:45, Đi ngủ 23:30. */
export function day(over: { habits?: Habit[]; data?: Partial<AppData> } = {}): AppData {
  const base = appData();
  return appData({
    identities: byId(identity('i1', { statement: 'đọc sách' })),
    entries: byId(
      entry('wake', { role: 'wake', label: 'Thức dậy', kind: 'action', timeMin: 390, order: 1000, rating: '=' }),
      entry('e1', { label: 'Pha cà phê', timeMin: 420, order: 2000, rating: '=', location: 'bàn ăn' }),
      entry('e2', { label: 'Ăn sáng', timeMin: 435, order: 3000, rating: '+', location: 'bàn ăn' }),
      entry('e3', { label: 'Chạy xe đi làm', timeMin: 465, order: 4000, rating: '=' }),
      entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1410, order: 1_000_000, rating: '-' }),
    ),
    habits: byId(...(over.habits ?? [habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: '2026-10-01' })])),
    progress: { ...base.progress, onboardingStep: 'done', ratedAt: '2026-10-01T00:00:00.000Z' },
    ...over.data,
  });
}

export function resetStores(data: AppData, draft: HabitDraft | null = null): void {
  useAppStore.setState({ status: 'ready', profile: 'real', data, undo: null, saveState: 'idle', storageKind: 'indexeddb' });
  useDraftStore.setState({ draft, stash: null });
  useUIStore.setState({ toast: null, confirm: null, insertion: null, expandedRuns: new Set() });
}

/** Puts the browser at `#path` with a fresh history entry carrying nepDepth `depth`. */
export function at(path: string, depth = 0): void {
  window.history.replaceState({ nepDepth: depth }, '', `#${path}`);
}

export function renderApp() {
  return render(createElement(StrictMode, null, createElement(App)));
}

export const hashPath = (): string => '/' + window.location.hash.replace(/^#?\/?/, '');

/** history.back() in jsdom is asynchronous (popstate and hashchange are queued). */
export async function settle(ms = 30): Promise<void> {
  await act(async () => {
    await new Promise((r) => setTimeout(r, ms));
  });
}

export const store = (): AppData => useAppStore.getState().data;
export const toast = () => useUIStore.getState().toast;

/** The top-most open <dialog> (a sheet, or a dialog over it). */
export function topDialog(): HTMLElement {
  const all = document.querySelectorAll<HTMLElement>('dialog[open]');
  const top = all[all.length - 1];
  if (!top) throw new Error('no open dialog');
  return top;
}
