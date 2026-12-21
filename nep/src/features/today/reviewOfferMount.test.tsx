// Where Ngày mounts the weekly review offer and what it hands it (SPEC §14.2, §14.5 "Foot, in order").
// The offer itself is features/review's; a stand-in here records its props and, like the real one,
// unmounts with its focused "Để sau" before calling onLater.
import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { useState } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { vi as copy } from '../../copy/vi';
import { appData, byId, done, entry, habit, identity, keyed } from '../../domain/__fixtures__/builders';
import { addDays } from '../../domain/time';
import type { AppData } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { useAppStore } from '../../store/appStore';
import { useUIStore } from '../../store/uiStore';
import type { ReviewOfferProps } from '../review/ReviewOffer';
import { TodayScreen } from './TodayScreen';

const seen = vi.hoisted(() => ({ props: [] as ReviewOfferProps[] }));
vi.mock('../review/ReviewOffer', () => ({
  ReviewOffer: function StandIn(p: ReviewOfferProps) {
    const [gone, setGone] = useState(false);
    seen.props.push(p);
    if (gone) return null;
    return (
      <button
        type="button"
        onClick={() => {
          setGone(true);
          p.onLater?.();
        }}
      >
        stand-in offer
      </button>
    );
  },
}));
vi.mock('../wizard/start', () => ({ useStartHabit: () => vi.fn(), useStartReanchor: () => vi.fn(), useResumeDraft: () => vi.fn() }));

const t = copy.today;
const NOW = new Date(2026, 9, 22, 7, 40); // Thursday 22/10, 07:40

/** Twelve check-ins and no export: the backup reminder shows under the offer. */
function day(): AppData {
  const base = appData();
  return appData({
    identities: byId(identity('i1', { statement: 'đọc sách' })),
    entries: byId(
      entry('wake', { role: 'wake', label: 'Thức dậy', timeMin: 390, order: 1000 }),
      entry('e1', { label: 'Pha cà phê', timeMin: 420, order: 2000 }),
      entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1410, order: 1_000_000 }),
    ),
    habits: byId(habit('h1', { startDate: '2026-10-01' })),
    checkIns: keyed(...Array.from({ length: 12 }, (_, i) => done('h1', addDays('2026-10-01', i)))),
    progress: { ...base.progress, onboardingStep: 'done', ratedAt: '2026-10-01T00:00:00.000Z' },
  });
}

beforeEach(() => {
  setFixedNow(NOW);
  seen.props = [];
  useAppStore.setState({ status: 'ready', profile: 'real', data: day(), undo: null, saveState: 'idle', storageKind: 'indexeddb' });
  useUIStore.setState({ toast: null, insertion: null, expandedRuns: new Set() });
  render(
    <Router hook={memoryLocation({ path: '/' }).hook}>
      <TodayScreen />
    </Router>,
  );
});
afterEach(() => setFixedNow(null));

describe('the review offer in the foot of Ngày', () => {
  it('follows Thêm thói quen mới and precedes the backup reminder, with the now-line minute', () => {
    const add = screen.getByRole('button', { name: t.addHabit });
    const offer = screen.getByRole('button', { name: 'stand-in offer' });
    const backup = screen.getByText(t.backupReminder(t.backupNever));
    expect(add.compareDocumentPosition(offer) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(offer.compareDocumentPosition(backup) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(seen.props.at(-1)?.nowMin).toBe(7 * 60 + 40);
  });

  it('after "Để sau" takes the offer away, focus lands on Thêm thói quen mới', async () => {
    await userEvent.click(screen.getByRole('button', { name: 'stand-in offer' }));
    expect(screen.queryByRole('button', { name: 'stand-in offer' })).toBeNull();
    expect(screen.getByRole('button', { name: t.addHabit })).toHaveFocus();
  });
});
