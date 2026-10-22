// The slip dialog bound to its slip, slip notes in sentences, and the avoid toast on the plan sheet
// (SPEC §13.4 B1 "Dialogs", item 4 and item 6).
import { act, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { vi as copy } from '../../copy/vi';
import { appData, avoided, byId, entry, identity, plan, slip } from '../../domain/__fixtures__/builders';
import { slipCheckDue } from '../../domain/breakPlan';
import type { AppData, BreakPlan } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { useAppStore } from '../../store/appStore';
import { useUIStore } from '../../store/uiStore';
import { PlanSheet } from './PlanSheet';

const b = copy.breakPlan;
const s = b.sheet;
const d = b.slipDialog;
const TODAY = '2026-10-22';

function data(plans: BreakPlan[], statement = 'giữ sức khỏe'): AppData {
  const base = appData();
  return appData({
    identities: byId(identity('i1', { statement })),
    entries: byId(
      entry('wake', { role: 'wake', label: 'Thức dậy', timeMin: 390, order: 1000, rating: '=' }),
      entry('e1', { label: 'Lướt điện thoại trên giường', timeMin: 392, order: 2000, rating: '-' }),
      entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1410, order: 1_000_000, rating: '-' }),
    ),
    breakPlans: byId(...plans),
    progress: { ...base.progress, onboardingStep: 'done', ratedAt: '2026-10-01T00:00:00.000Z' },
  });
}

function openSheet(d: AppData) {
  useAppStore.setState({ status: 'ready', profile: 'real', data: d, undo: null, saveState: 'idle' });
  const location = memoryLocation({ path: '/break/p1', record: true });
  render(
    <Router hook={location.hook}>
      <PlanSheet id="p1" onClose={() => {}} />
    </Router>,
  );
}

const plan1 = () => useAppStore.getState().data.breakPlans.p1 as BreakPlan;
const slips = () => plan1().events.filter((e) => e.type === 'slip').map((e) => [e.date, e.cueNote ?? null]);

beforeEach(() => {
  setFixedNow(new Date(2026, 9, 22, 7, 40));
  useUIStore.setState({ toast: null, confirm: null, justEndedPlanId: null });
});
afterEach(() => setFixedNow(null));

describe('the slip dialog stays on its slip across the logical day boundary (dayStartMin 04:00)', () => {
  it('Hôm nay lỡ làm at 03:58, Lưu at 04:01: one slip, on the first day, with the note', async () => {
    // 03:58 on Oct 23 is still the logical day Oct 22.
    setFixedNow(new Date(2026, 9, 23, 3, 58));
    openSheet(data([plan('p1', { events: [avoided('2026-10-20')] })]));
    await userEvent.click(screen.getByRole('button', { name: s.slip }));
    act(() => setFixedNow(new Date(2026, 9, 23, 4, 1)));
    const dialog = screen.getByRole('dialog', { name: d.title });
    await userEvent.click(within(dialog).getByRole('button', { name: 'Mệt' }));
    await userEvent.click(within(dialog).getByRole('button', { name: d.save }));
    expect(slips()).toEqual([['2026-10-22', 'mệt']]);
    expect(slipCheckDue(plan1(), useAppStore.getState().data.entries.e1, '2026-10-23')).toBe(false);
  });

  it('Sửa ghi chú opened before 04:00 and saved after edits that slip and never logs one for the new day', async () => {
    setFixedNow(new Date(2026, 9, 23, 3, 58));
    openSheet(data([plan('p1', { events: [slip(TODAY, 'chán')] })]));
    await userEvent.click(screen.getByRole('button', { name: s.slipEdit }));
    act(() => setFixedNow(new Date(2026, 9, 23, 4, 1)));
    const input = within(screen.getByRole('dialog', { name: d.editTitle })).getByRole('textbox');
    expect(input).toHaveValue('chán');
    await userEvent.clear(input);
    await userEvent.type(input, 'vừa tắt báo thức{Enter}');
    expect(slips()).toEqual([[TODAY, 'vừa tắt báo thức']]);
  });

  it('an emptied note saved after 04:00 clears the note of that slip, with no new slip', async () => {
    setFixedNow(new Date(2026, 9, 23, 3, 58));
    openSheet(data([plan('p1', { events: [slip(TODAY, 'chán')] })]));
    await userEvent.click(screen.getByRole('button', { name: s.slipEdit }));
    act(() => setFixedNow(new Date(2026, 9, 23, 4, 1)));
    const dialog = screen.getByRole('dialog', { name: d.editTitle });
    await userEvent.clear(within(dialog).getByRole('textbox'));
    await userEvent.click(within(dialog).getByRole('button', { name: d.save }));
    expect(slips()).toEqual([[TODAY, null]]);
  });
});

describe('the note reads mid-sentence', () => {
  it('a chip fills an empty note in lowercase, and follows a note after its own full stop is dropped', async () => {
    openSheet(data([plan('p1')]));
    await userEvent.click(screen.getByRole('button', { name: s.slip }));
    const dialog = screen.getByRole('dialog', { name: d.title });
    const input = within(dialog).getByRole('textbox');
    expect(input).toHaveAttribute('autocapitalize', 'none');
    await userEvent.click(within(dialog).getByRole('button', { name: 'Căng thẳng' }));
    expect(input).toHaveValue('căng thẳng');
    await userEvent.clear(input);
    await userEvent.type(input, 'vừa ăn tối xong.');
    await userEvent.click(within(dialog).getByRole('button', { name: 'Mệt' }));
    expect(input).toHaveValue('vừa ăn tối xong, mệt');
  });

  it('the check block drops each note’s own full stop: "Lúc lỡ: …; …."', () => {
    const events = [slip('2026-10-21', 'vừa ăn tối xong.'), slip(TODAY, 'mệt sau giờ làm!  ')];
    openSheet(data([plan('p1', { events })]));
    expect(screen.getByText(b.check.title)).toBeInTheDocument();
    expect(screen.getByText(/^Lúc lỡ: /)).toHaveTextContent(/^Lúc lỡ: vừa ăn tối xong; mệt sau giờ làm\.$/);
  });
});

describe('Đã tránh được on the sheet', () => {
  it('names an identity saved with its full stop without doubling it', async () => {
    openSheet(data([plan('p1', { identityId: 'i1' })], 'đọc sách.'));
    await userEvent.click(screen.getByRole('button', { name: s.avoid }));
    expect(useUIStore.getState().toast?.text).toBe('Đã ghi thêm một lần tránh được, đúng với người đọc sách. Tổng cộng 1 lần.');
  });
});
