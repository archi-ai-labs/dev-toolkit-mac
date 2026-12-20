import { render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { vi as copy } from '../../copy/vi';
import { appData, byId, entry, habit, plan } from '../../domain/__fixtures__/builders';
import type { AppData, BreakPlan } from '../../domain/types';
import { useAppStore } from '../../store/appStore';
import { ReanchorDialog as EditDayReanchorDialog } from '../onboarding/ReanchorDialog';
import { ReanchorDialog } from './ReanchorDialog';

// Both re-anchor dialogs leave out entries with a live break plan (SPEC §13.6 "Interaction with anchors").

/** Thức dậy, Lướt điện thoại (live plan unless `plans` says otherwise), Ăn sáng (carries h1), Đi làm,
 *  Đi ngủ. */
function day(plans: BreakPlan[] = [plan('p1', { entryId: 'e1' })]): AppData {
  return appData({
    entries: byId(
      entry('wake', { role: 'wake', label: 'Thức dậy', timeMin: 390, order: 1000 }),
      entry('e1', { label: 'Lướt điện thoại trên giường', timeMin: 392, order: 2000, rating: '-' }),
      entry('e2', { label: 'Ăn sáng', timeMin: 435, order: 3000, rating: '+' }),
      entry('e3', { label: 'Đi làm', timeMin: 480, order: 4000, rating: '=' }),
      entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1380, order: 1_000_000 }),
    ),
    habits: byId(habit('h1', { anchor: { type: 'entry', id: 'e2' } })),
    breakPlans: byId(...plans),
  });
}

const radios = (dialog: HTMLElement) => within(dialog).getAllByRole('radio').map((r) => r.closest('label')?.textContent);

beforeEach(() => {
  useAppStore.setState({ status: 'ready', profile: 'real', undo: null, saveState: 'idle' });
});

describe('entry sheet re-anchor dialog', () => {
  function setup(data: AppData) {
    useAppStore.setState({ data });
    const onConfirm = vi.fn();
    const e2 = data.entries.e2;
    if (!e2) throw new Error('fixture');
    render(<ReanchorDialog entry={e2} open onCancel={vi.fn()} onConfirm={onConfirm} />);
    return { onConfirm, dialog: screen.getByRole('dialog') };
  }

  it('defaults past the entry above when it has a live plan, and never lists it', async () => {
    const { dialog, onConfirm } = setup(day());
    expect(within(dialog).getByRole('radio', { name: /Thức dậy/ })).toBeChecked();
    await userEvent.click(within(dialog).getByRole('button', { name: copy.today.reanchor.other }));
    expect(radios(dialog)).toEqual(['06:30Thức dậy', '08:00Đi làm']);
    await userEvent.click(within(dialog).getByRole('button', { name: copy.today.reanchor.confirm }));
    expect(onConfirm).toHaveBeenCalledWith({ type: 'entry', id: 'wake' });
  });

  it('lists an entry again once its plan has ended', async () => {
    const { dialog } = setup(day([plan('p1', { entryId: 'e1', status: 'ended' })]));
    expect(within(dialog).getByRole('radio', { name: /Lướt điện thoại/ })).toBeChecked();
    await userEvent.click(within(dialog).getByRole('button', { name: copy.today.reanchor.other }));
    expect(radios(dialog)).toEqual(['06:30Thức dậy', '06:32Lướt điện thoại trên giường', '08:00Đi làm']);
  });
});

describe('edit-day re-anchor dialog', () => {
  const t = copy.onboarding.list;
  function setup(data: AppData) {
    useAppStore.setState({ data });
    const onConfirm = vi.fn();
    render(<EditDayReanchorDialog entryId="e2" onConfirm={onConfirm} onClose={vi.fn()} />);
    return { onConfirm, dialog: screen.getByRole('dialog') };
  }

  it('defaults past the entry above when it has a live plan, and never lists it', async () => {
    const { dialog, onConfirm } = setup(day());
    expect(within(dialog).getByRole('radio', { name: /Thức dậy/ })).toBeChecked();
    await userEvent.click(within(dialog).getByRole('button', { name: t.reanchorOther }));
    expect(radios(dialog)).toEqual(['06:30Thức dậy', '08:00Đi làm']);
    await userEvent.click(within(dialog).getByRole('button', { name: t.reanchorConfirm }));
    expect(onConfirm).toHaveBeenCalledWith({ type: 'entry', id: 'wake' });
  });

  it('lists an entry again once its plan has ended', async () => {
    const { dialog } = setup(day([plan('p1', { entryId: 'e1', status: 'ended' })]));
    await userEvent.click(within(dialog).getByRole('button', { name: t.reanchorOther }));
    expect(radios(dialog)).toEqual(['06:30Thức dậy', '06:32Lướt điện thoại trên giường', '08:00Đi làm']);
  });
});
