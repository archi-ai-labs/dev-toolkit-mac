import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import type { ReactNode } from 'react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { vi as copy } from '../../copy/vi';
import { makeData } from '../../domain/testFactories';
import type { OnboardingStep } from '../../domain/types';
import { useAppStore } from '../../store/appStore';
import { AboutCard } from './AboutCard';
import { AboutList } from './AboutList';
import { CARD_SLUGS } from './cards';

const startHabit = vi.fn();
vi.mock('../wizard/start', () => ({ useStartHabit: () => startHabit, useStartReanchor: () => vi.fn() }));

const t = copy.about;

function load(step: OnboardingStep) {
  const data = makeData();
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
  startHabit.mockReset();
  load('done');
});

describe('A Về phương pháp', () => {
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
