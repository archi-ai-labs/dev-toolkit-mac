// The Goldilocks feel question through the whole app under StrictMode (SPEC §14.4 T1, T1b): the
// check-off on a Ngày row, the choices on its toast, Hoàn tác, then the habit sheet over the same day.
import { act, cleanup, fireEvent, screen, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { vi as copy } from '../../copy/vi';
import { makeDemoData } from '../../domain/seed';
import { setFixedNow } from '../../platform/clock';
import { newId } from '../../platform/ids';
import { dismissToast } from '../../store/uiStore';
import { at, day, hashPath, NOW, renderApp, resetStores, settle, store, toast, TODAY, topDialog } from '../../test/appHarness';

vi.setConfig({ testTimeout: 20_000 });

const f = copy.habit.feel;
const ACTION = 'Mở sách, đọc 1 trang'; // h1, three weeks on its start level: due for the question
const KEY = `h1|${TODAY}`;
const check = () => screen.getByRole('button', { name: copy.today.checkLabel(ACTION) });
const toastGroup = () => screen.getByRole('group', { name: f.askToast });

beforeEach(() => {
  setFixedNow(NOW);
  resetStores(day());
  at('/day');
});
afterEach(() => setFixedNow(null));

describe('feel question on the check-off toast', () => {
  it('asks once, toggles in place, and Hoàn tác takes the check-off and the feel away together', async () => {
    renderApp();
    await settle();
    fireEvent.click(check());
    expect(screen.getByText(f.toast(ACTION))).toBeInTheDocument();
    // Named by the toast line's own question, not the sheet's "cường độ này" one.
    expect(f.toast(ACTION).endsWith(` ${f.askToast}`)).toBe(true);
    expect(screen.queryByRole('group', { name: f.ask })).toBeNull();
    const asked = toast();

    fireEvent.click(within(toastGroup()).getByRole('button', { name: f.options.heavy }));
    expect(store().checkIns[KEY]).toMatchObject({ status: 'done', feel: 'heavy', feelAsked: true });
    expect(within(toastGroup()).getByRole('button', { name: f.options.heavy })).toHaveAttribute('aria-pressed', 'true');
    fireEvent.click(within(toastGroup()).getByRole('button', { name: f.options.right }));
    expect(store().checkIns[KEY]).toMatchObject({ feel: 'right' });
    fireEvent.click(within(toastGroup()).getByRole('button', { name: f.options.right }));
    expect(store().checkIns[KEY]).not.toHaveProperty('feel');
    // A choice never dismisses or replaces the toast.
    expect(toast()).toBe(asked);

    fireEvent.click(screen.getByRole('button', { name: copy.common.undo }));
    expect(store().checkIns[KEY]).toBeUndefined();
    expect(screen.queryByRole('group', { name: f.askToast })).toBeNull();
    expect(check()).toHaveAttribute('aria-pressed', 'false');
  });

  it('a feel given on the toast is what the habit sheet shows, already open', async () => {
    renderApp();
    await settle();
    fireEvent.click(check());
    fireEvent.click(within(toastGroup()).getByRole('button', { name: f.options.light }));
    // The toast would follow into the sheet with its own copy of the choices; let it time out first.
    act(() => dismissToast());

    fireEvent.click(screen.getByRole('button', { name: `Sau khi pha cà phê: ${ACTION}` }));
    await settle();
    expect(hashPath()).toBe('/habit/h1');
    const sheet = topDialog();
    expect(within(sheet).getByRole('button', { name: f.reveal })).toHaveAttribute('aria-expanded', 'true');
    const group = within(sheet).getByRole('group', { name: f.ask });
    expect(within(group).getByRole('button', { name: f.options.light })).toHaveAttribute('aria-pressed', 'true');

    fireEvent.click(within(group).getByRole('button', { name: f.options.light }));
    expect(store().checkIns[KEY]).toMatchObject({ status: 'done', feelAsked: true });
    expect(store().checkIns[KEY]).not.toHaveProperty('feel');
  });
});

describe('the demo on a weekday (SPEC §14.8 "What the demo must show")', () => {
  const H1 = 'Mở sách, đọc 1 trang';
  const H3 = 'Viết 1 dòng vào sổ';
  const H4 = 'Trải thảm, giãn cơ 1 động tác';
  const H5 = 'Rót cốc nước để sẵn cạnh giường';
  const checkOf = (action: string) => screen.getByRole('button', { name: copy.today.checkLabel(action) });
  const l = copy.habit.level;

  beforeEach(() => resetStores(makeDemoData(TODAY, newId, NOW.toISOString())));

  it('H1 is not asked, H5 is, and H4 right after gets the plain toast: one ask a day', async () => {
    renderApp();
    await settle();
    fireEvent.click(checkOf(H1));
    expect(toast()?.text).toBe(`Đã ghi: ${H1}`);
    expect(toast()?.choices).toBeUndefined();

    fireEvent.click(checkOf(H5));
    expect(toast()?.text).toBe('Đã ghi: Rót cốc nước để sẵn cạnh giường. Hôm nay bạn thấy việc này nhẹ hay nặng?');
    expect(within(toastGroup()).getAllByRole('button').map((b) => b.textContent)).toEqual(['Nhẹ quá', 'Vừa sức', 'Nặng quá']);

    fireEvent.click(checkOf(H4));
    expect(toast()?.text).toBe(`Đã ghi: ${H4}`);
    expect(toast()?.choices).toBeUndefined();
  });

  /** Ngày, then the habit sheet from the row's label ("Sau khi …: {action}"). */
  async function openSheetOf(action: string) {
    at('/day');
    renderApp();
    await settle();
    fireEvent.click(screen.getByRole('button', { name: (name) => /^(Sau khi|Khi) /.test(name) && name.endsWith(`: ${action}`) }));
    await settle();
    return topDialog();
  }

  /** Cường độ, from its item on the sheet's main page. */
  async function openLevel() {
    fireEvent.click(within(topDialog()).getByRole('link', { name: copy.habit.sheet.pages.muc }));
    await settle();
    return topDialog();
  }

  it('Mức: H1 offers the light upgrade, H3 only the shrink, and H4 (amber) no Tăng cường độ and no advice', async () => {
    await openSheetOf(H1);
    let sheet = await openLevel();
    expect(within(sheet).getByText(/^Bản 2 phút nhẹ là để dễ bắt đầu\./u)).toBeInTheDocument();
    expect(within(sheet).getByRole('button', { name: l.upgrade })).toBeInTheDocument();
    expect(within(sheet).getByRole('link', { name: f.why })).toBeInTheDocument();
    cleanup();

    await openSheetOf(H3);
    sheet = await openLevel();
    expect(within(sheet).getByText(f.adviceHeavy)).toBeInTheDocument();
    expect(within(sheet).queryByRole('button', { name: l.upgrade })).toBeNull();
    cleanup();

    expect(within(await openSheetOf(H4)).getByText(copy.habit.missedTwice.text)).toBeInTheDocument();
    sheet = await openLevel();
    expect(within(sheet).queryByRole('button', { name: l.upgrade })).toBeNull();
    for (const line of [f.adviceHeavy, f.adviceCue, /^Bản 2 phút nhẹ là để/u, /^Hai lần gần đây bạn thấy/]) {
      expect(within(sheet).queryByText(line)).toBeNull();
    }
  });
});
