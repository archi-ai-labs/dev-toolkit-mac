import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

// The service worker is observed, not registered; the rest of the device layer is real.
vi.mock('../platform/device', async (importOriginal) => {
  const real = await importOriginal<typeof import('../platform/device')>();
  return { ...real, requestPersist: vi.fn(async () => true), registerServiceWorker: vi.fn(), checkForAppUpdate: vi.fn() };
});

import { emptyData } from '../domain/empty';
import { setFixedNow } from '../platform/clock';
import * as device from '../platform/device';
import { memoryKV } from '../platform/kv';
import { useAppStore } from './appStore';
import { initPersistence, stopPersistence } from './persistence';
import { useUIStore } from './uiStore';

// SPEC §13.2 "Update toast": the plan wizard keeps its draft in memory only, so the reload offered by
// the update toast must never appear inside it.

const UPDATE_TEXT = 'Đã có bản cập nhật.';

function offerUpdate(): void {
  const call = vi.mocked(device.registerServiceWorker).mock.calls[0];
  if (!call) throw new Error('service worker not registered');
  call[0](vi.fn());
}

function goTo(hash: string): void {
  window.location.hash = hash;
  window.dispatchEvent(new HashChangeEvent('hashchange'));
}

beforeEach(() => {
  vi.clearAllMocks();
  setFixedNow(new Date('2026-10-22T07:30:00+07:00'));
  useAppStore.setState({ status: 'loading', profile: 'real', data: emptyData(new Date(0).toISOString()), undo: null });
  useUIStore.setState({ toast: null });
});

afterEach(() => {
  stopPersistence();
  setFixedNow(null);
  window.location.hash = '';
});

describe('update toast and the break plan wizard', () => {
  it.each(['#/break/new/e1/cue', '#/break/new/e1/levers', '#/break/new/e1/review'])('waits while on %s', async (hash) => {
    await initPersistence(memoryKV());
    expect(useAppStore.getState().status).toBe('ready');
    window.location.hash = hash;
    offerUpdate();
    expect(useUIStore.getState().toast).toBeNull();
    goTo('#/break/new/e1/review');
    expect(useUIStore.getState().toast).toBeNull();
    goTo('#/');
    expect(useUIStore.getState().toast?.text).toBe(UPDATE_TEXT);
  });

  it('shows on the other break routes, which hold no draft', async () => {
    await initPersistence(memoryKV());
    window.location.hash = '#/break/pick';
    offerUpdate();
    expect(useUIStore.getState().toast?.text).toBe(UPDATE_TEXT);
  });
});

// SPEC §14.2: a reload must never drop typed review notes or a re-run pass half done.
describe('update toast and the v1.2 reflection flows', () => {
  it.each(['#/review/2026-10-12', '#/scorecard/again', '#/scorecard/again/rate'])('waits while on %s', async (hash) => {
    await initPersistence(memoryKV());
    window.location.hash = hash;
    offerUpdate();
    expect(useUIStore.getState().toast).toBeNull();
    goTo('#/scorecard/again/rate');
    expect(useUIStore.getState().toast).toBeNull();
    goTo('#/identities');
    expect(useUIStore.getState().toast?.text).toBe(UPDATE_TEXT);
  });

  it.each(['#/review', '#/scorecard/runs/r1'])('shows on %s, which holds nothing typed', async (hash) => {
    await initPersistence(memoryKV());
    window.location.hash = hash;
    offerUpdate();
    expect(useUIStore.getState().toast?.text).toBe(UPDATE_TEXT);
  });
});
