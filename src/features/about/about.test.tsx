import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import type { ReactNode } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { vi as copy } from '../../copy/vi';
import * as reviewDomain from '../../domain/review';
import { makeData, makeHabit, TODAY } from '../../domain/testFactories';
import type { AppData, DateKey, OnboardingStep } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { useAppStore } from '../../store/appStore';
import { AboutCard } from './AboutCard';
import { AboutList } from './AboutList';
import { CARD_SLUGS, CARD_TOOL, isCardSlug } from './cards';

const startHabit = vi.fn();
vi.mock('../wizard/start', () => ({ useStartHabit: () => startHabit, useStartReanchor: () => vi.fn() }));

// The nhin-lai tool asks the review domain whether a week can open; these doubles answer per test,
// and the last describe hands them back to the real functions.
vi.mock('../../domain/review', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../../domain/review')>()),
  reviewWeek: vi.fn(),
  canOpenReview: vi.fn(),
}));

const t = copy.about;
/** The review week for a Thursday 2026-10-22: last week. */
const WEEK = '2026-10-12';
/** Local wall-clock time, so the logical Thursday holds in any TZ. */
const NOW = new Date(2026, 9, 22, 10, 0);

function load(step: OnboardingStep, data: AppData = makeData()) {
  useAppStore.setState({
    status: 'ready',
    profile: 'real',
    data: { ...data, progress: { ...data.progress, onboardingStep: step } },
    undo: null,
    saveState: 'idle',
  });
}

function renderAt(path: string, ui: ReactNode) {
  const location = memoryLocation({ path, record: true });
  const view = render(<Router hook={location.hook}>{ui}</Router>);
  return { ...view, location };
}

beforeEach(() => {
  setFixedNow(NOW);
  startHabit.mockReset();
  window.history.replaceState(null, '');
  vi.mocked(reviewDomain.reviewWeek).mockClear().mockReturnValue(WEEK);
  vi.mocked(reviewDomain.canOpenReview).mockClear().mockReturnValue(false);
  load('done');
});
afterEach(() => setFixedNow(null));

describe('A Về phương pháp', () => {
  it('keeps the card order, with Vừa sức after the 2-minute card and Nhìn lại last', () => {
    expect(CARD_SLUGS).toEqual([
      'nhin',
      'phieu',
      'gan',
      'hai-phut',
      'vua-suc',
      'don-bay',
      'khong-lo-hai-lan',
      'cham',
      'bot',
      'nhin-lai',
    ]);
  });

  it('lists every card title in order, then the credit line', () => {
    renderAt('/about', <AboutList />);
    expect(screen.getByRole('heading', { level: 1, name: t.title })).toBeInTheDocument();
    const links = screen.getAllByRole('link');
    expect(links.map((a) => a.textContent)).toEqual(CARD_SLUGS.map((slug) => t.cards[slug].title));
    expect(links.map((a) => a.getAttribute('href'))).toEqual(CARD_SLUGS.map((slug) => `#/about/${slug}`));
    expect(screen.getByText(t.credit)).toBeInTheDocument();
  });

  it('goes back to settings, or to onboarding before it is done', async () => {
    const user = userEvent.setup();
    const first = renderAt('/about', <AboutList />);
    await user.click(screen.getByRole('button', { name: copy.common.back }));
    expect(first.location.history.at(-1)).toBe('/settings');
    first.unmount();

    load('rate');
    const second = renderAt('/about', <AboutList />);
    await user.click(screen.getByRole('button', { name: copy.common.back }));
    expect(second.location.history.at(-1)).toBe('/onboarding');
  });
});

describe('A1 one card', () => {
  it('shows the cham card with the compounding numbers', () => {
    renderAt('/about/cham', <AboutCard slug="cham" />);
    expect(screen.getByRole('heading', { level: 1, name: t.cards.cham.title })).toBeInTheDocument();
    expect(screen.getByText(t.cards.cham.body('37,8', '0,03'))).toBeInTheDocument();
    // Cards that only explain have no button besides "Quay lại".
    expect(screen.getAllByRole('button').map((b) => b.textContent)).toEqual([copy.common.back]);
  });

  it.each([
    ['nhin', t.tools.editDay, '/edit-day'],
    ['phieu', t.tools.identities, '/identities'],
    ['bot', t.tools.breakPick, '/break/pick'],
  ] as const)('the %s card opens its tool', async (slug, label, path) => {
    const user = userEvent.setup();
    const { location } = renderAt(`/about/${slug}`, <AboutCard slug={slug} />);
    expect(screen.getByText(t.cards[slug].body)).toBeInTheDocument();
    await user.click(screen.getByRole('button', { name: label }));
    expect(location.history.at(-1)).toBe(path);
  });

  it('the gan card starts a new habit', async () => {
    const user = userEvent.setup();
    renderAt('/about/gan', <AboutCard slug="gan" />);
    await user.click(screen.getByRole('button', { name: t.tools.newHabit }));
    expect(startHabit).toHaveBeenCalledWith({});
  });

  it('the bot card has "Chọn việc muốn bớt" as its one tool', () => {
    renderAt('/about/bot', <AboutCard slug="bot" />);
    expect(screen.getAllByRole('button').map((b) => b.textContent)).toEqual([copy.common.back, 'Chọn việc muốn bớt']);
  });

  it('hides the tool before onboarding is done', () => {
    load('list');
    renderAt('/about/nhin', <AboutCard slug="nhin" />);
    expect(screen.queryByRole('button', { name: t.tools.editDay })).not.toBeInTheDocument();
  });

  it('redirects an unknown card to the list', () => {
    const { location } = renderAt('/about/nope', <AboutCard slug="nope" />);
    expect(location.history.at(-1)).toBe('/about');
  });

  it('goes back to the list', async () => {
    const user = userEvent.setup();
    const { location } = renderAt('/about/bot', <AboutCard slug="bot" />);
    await user.click(screen.getByRole('button', { name: copy.common.back }));
    expect(location.history.at(-1)).toBe('/about');
  });
});

describe('A1 the v1.2 cards (SPEC §14.4 A)', () => {
  it.each(['vua-suc', 'nhin-lai'] as const)('%s is a card the contextual links can open', (slug) => {
    expect(isCardSlug(slug)).toBe(true);
    const { location } = renderAt(`/about/${slug}`, <AboutCard slug={slug} />);
    expect(screen.getByRole('heading', { level: 1, name: t.cards[slug].title })).toHaveFocus();
    expect(screen.getByText(t.cards[slug].body)).toBeInTheDocument();
    // No redirect to the list.
    expect(location.history).toEqual([`/about/${slug}`]);
  });

  it('Vừa sức only explains', () => {
    renderAt('/about/vua-suc', <AboutCard slug="vua-suc" />);
    expect(CARD_TOOL['vua-suc']).toBeUndefined();
    expect(screen.getAllByRole('button').map((b) => b.textContent)).toEqual([copy.common.back]);
  });

  it('Nhìn lại opens the review week through the R1 opener while it can open', async () => {
    const user = userEvent.setup();
    vi.mocked(reviewDomain.canOpenReview).mockReturnValue(true);
    window.history.replaceState({ nepDepth: 1 }, '');
    const { location } = renderAt('/about/nhin-lai', <AboutCard slug="nhin-lai" />);
    expect(reviewDomain.reviewWeek).toHaveBeenCalledWith(TODAY);
    expect(reviewDomain.canOpenReview).toHaveBeenCalledWith(useAppStore.getState().data, WEEK, TODAY);
    await user.click(screen.getByRole('button', { name: t.tools.review }));
    expect(location.history.at(-1)).toBe('/review/2026-10-12');
    expect(location.state).toMatchObject({ reviewBase: 1, nepDepth: 2 });
  });

  it('Nhìn lại hides its tool while no week can open', () => {
    renderAt('/about/nhin-lai', <AboutCard slug="nhin-lai" />);
    expect(screen.queryByRole('button', { name: t.tools.review })).not.toBeInTheDocument();
    expect(screen.getByText(t.cards['nhin-lai'].body)).toBeInTheDocument();
  });

  it('Nhìn lại hides its tool before onboarding is done, without asking the review domain', () => {
    vi.mocked(reviewDomain.canOpenReview).mockReturnValue(true);
    load('rate');
    renderAt('/about/nhin-lai', <AboutCard slug="nhin-lai" />);
    expect(screen.queryByRole('button', { name: t.tools.review })).not.toBeInTheDocument();
    expect(reviewDomain.canOpenReview).not.toHaveBeenCalled();
  });

  it('the other cards never ask the review domain', () => {
    for (const slug of CARD_SLUGS.filter((x) => x !== 'nhin-lai')) {
      const view = renderAt(`/about/${slug}`, <AboutCard slug={slug} />);
      view.unmount();
    }
    expect(reviewDomain.reviewWeek).not.toHaveBeenCalled();
    expect(reviewDomain.canOpenReview).not.toHaveBeenCalled();
  });
});

describe('A1 Nhìn lại over the review domain (SPEC §14.2 First week)', () => {
  beforeEach(async () => {
    const review = await vi.importActual<typeof import('../../domain/review')>('../../domain/review');
    vi.mocked(reviewDomain.reviewWeek).mockImplementation(review.reviewWeek);
    vi.mocked(reviewDomain.canOpenReview).mockImplementation(review.canOpenReview);
  });

  const startingOn = (startDate: DateKey) => makeData({ habits: [makeHabit({ id: 'h1', startDate })] });

  it('hides the tool while the first habit started after that Friday', () => {
    load('done', startingOn('2026-10-17'));
    renderAt('/about/nhin-lai', <AboutCard slug="nhin-lai" />);
    expect(screen.queryByRole('button', { name: t.tools.review })).not.toBeInTheDocument();
  });

  it('opens last week once a habit started by its Friday', async () => {
    const user = userEvent.setup();
    load('done', startingOn('2026-10-16'));
    const { location } = renderAt('/about/nhin-lai', <AboutCard slug="nhin-lai" />);
    await user.click(screen.getByRole('button', { name: t.tools.review }));
    expect(location.history.at(-1)).toBe('/review/2026-10-12');
  });
});
