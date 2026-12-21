import { act, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi as vitest } from 'vitest';
import { clearDay, logDay, setFeel } from '../domain/commands';
import { appData, byId, entry, habit, identity } from '../domain/__fixtures__/builders';
import type { Feel } from '../domain/types';
import { setFixedNow } from '../platform/clock';
import { apply, revertUndo, useAppStore } from '../store/appStore';
import { dropUndoActions, showToast, useUIStore, type ToastAction } from '../store/uiStore';
import { ToastHost } from './Overlay';

// SPEC §14.4 "T1 check-off toast with choices": the three feel toggles inside the toast.

const NOW = new Date(2026, 9, 22, 7, 40);
const TODAY = '2026-10-22';
const LABEL = 'Đã ghi: Mở sách, đọc 1 trang.';
const TEXT = 'Đã ghi: Mở sách, đọc 1 trang. Hôm nay bạn thấy việc này nhẹ hay nặng?';
const KEY = `h1|${TODAY}` as const;

beforeEach(() => {
  setFixedNow(NOW);
  const base = appData();
  useAppStore.setState({
    status: 'ready',
    profile: 'real',
    undo: null,
    data: appData({
      identities: byId(identity('i1')),
      entries: byId(entry('e1', { label: 'Pha cà phê', timeMin: 420, order: 2000 })),
      habits: byId(habit('h1', { startDate: '2026-10-01' })),
      progress: { ...base.progress, onboardingStep: 'done' },
    }),
  });
  useUIStore.setState({ toast: null });
});

afterEach(() => {
  useUIStore.setState({ toast: null });
  vitest.useRealTimers();
  setFixedNow(null);
});

/** The asking check-off as HabitRow raises it: logged with askFeel under LABEL, picks extend it. */
function checkOff(actions: ToastAction[] = defaultActions()) {
  apply(logDay, { habitId: 'h1', date: TODAY, status: 'done', size: 'twoMinute', askFeel: true }, { undoLabel: LABEL });
  const onPick = vitest.fn((feel: Feel | null) => {
    apply(setFeel, { habitId: 'h1', date: TODAY, feel }, { extendUndo: LABEL });
  });
  showToast({ text: TEXT, actions, choices: { habitId: 'h1', date: TODAY, onPick } });
  return onPick;
}

function defaultActions(): ToastAction[] {
  return [
    { label: 'Đã làm nhiều hơn', onClick: () => {} },
    { label: 'Hoàn tác', onClick: () => void revertUndo(), undo: true },
  ];
}

const group = () => screen.getByRole('group', { name: 'Hôm nay bạn thấy việc này nhẹ hay nặng?' });
const choice = (name: string) => within(group()).getByRole('button', { name });
const pressedNames = () =>
  within(group())
    .getAllByRole('button')
    .filter((b) => b.getAttribute('aria-pressed') === 'true')
    .map((b) => b.textContent);
const checkIn = () => useAppStore.getState().data.checkIns[KEY];

describe('toast choices', () => {
  it('are a named group of three toggles, between the text and the actions', () => {
    render(<ToastHost />);
    act(() => {
      checkOff();
    });
    const toast = screen.getByRole('status');
    expect(toast).toHaveTextContent(TEXT);
    const buttons = within(group()).getAllByRole('button');
    expect(buttons.map((b) => b.textContent)).toEqual(['Nhẹ quá', 'Vừa sức', 'Nặng quá']);
    expect(buttons.map((b) => b.getAttribute('aria-pressed'))).toEqual(['false', 'false', 'false']);
    // The group comes before the actions in reading order.
    const all = within(toast).getAllByRole('button').map((b) => b.textContent);
    expect(all).toEqual(['Nhẹ quá', 'Vừa sức', 'Nặng quá', 'Đã làm nhiều hơn', 'Hoàn tác']);
  });

  it('show the saved feel as pressed; a tap sets or changes it, a tap on the pressed one clears it', () => {
    render(<ToastHost />);
    let onPick = vitest.fn();
    act(() => {
      onPick = checkOff();
    });
    fireEvent.click(choice('Vừa sức'));
    expect(onPick).toHaveBeenLastCalledWith('right');
    expect(checkIn()).toMatchObject({ feel: 'right', feelAsked: true });
    expect(pressedNames()).toEqual(['Vừa sức']);

    fireEvent.click(choice('Nặng quá'));
    expect(onPick).toHaveBeenLastCalledWith('heavy');
    expect(pressedNames()).toEqual(['Nặng quá']);

    fireEvent.click(choice('Nặng quá'));
    expect(onPick).toHaveBeenLastCalledWith(null);
    expect(checkIn()).not.toHaveProperty('feel');
    expect(pressedNames()).toEqual([]);
    // Still the same toast, with its Hoàn tác: the picks rode on the check-off's snapshot.
    expect(screen.getByRole('status')).toHaveTextContent(TEXT);
    expect(screen.getByRole('button', { name: 'Hoàn tác' })).toBeInTheDocument();
  });

  it('a feel saved elsewhere shows as pressed (the state is the document, not the toast)', () => {
    render(<ToastHost />);
    act(() => {
      checkOff();
    });
    act(() => {
      apply(setFeel, { habitId: 'h1', date: TODAY, feel: 'light' });
    });
    expect(pressedNames()).toEqual(['Nhẹ quá']);
  });

  it('never dismiss the toast and never restart its timer', () => {
    vitest.useFakeTimers();
    render(<ToastHost />);
    act(() => {
      checkOff();
    });
    const id = useUIStore.getState().toast?.id;
    act(() => {
      vitest.advanceTimersByTime(6000);
    });
    // A Safari tap: no focus on the button, a click with detail 1.
    fireEvent.click(choice('Nhẹ quá'), { detail: 1 });
    expect(useUIStore.getState().toast?.id).toBe(id);
    act(() => {
      vitest.advanceTimersByTime(3999);
    });
    expect(screen.getByText(TEXT)).toBeInTheDocument();
    act(() => {
      vitest.advanceTimersByTime(1);
    });
    expect(screen.queryByText(TEXT)).not.toBeInTheDocument();
    // The feel stays saved after the toast goes.
    expect(checkIn()).toMatchObject({ feel: 'light' });
  });

  it('last 10s even without actions (the follow-up toast after Đã làm nhiều hơn)', () => {
    vitest.useFakeTimers();
    render(<ToastHost />);
    act(() => {
      checkOff([]);
    });
    expect(useUIStore.getState().toast?.durationMs).toBe(10_000);
    act(() => {
      vitest.advanceTimersByTime(9999);
    });
    expect(group()).toBeInTheDocument();
  });

  it('Hoàn tác removes the check-in with its feel, and the toast goes', () => {
    render(<ToastHost />);
    act(() => {
      checkOff();
    });
    fireEvent.click(choice('Nặng quá'));
    fireEvent.click(screen.getByRole('button', { name: 'Hoàn tác' }));
    expect(checkIn()).toBeUndefined();
    expect(screen.queryByText(TEXT)).not.toBeInTheDocument();
  });

  it('hide once the check-in is no longer done; the rest of the toast stays', () => {
    render(<ToastHost />);
    act(() => {
      checkOff();
    });
    act(() => {
      apply(clearDay, { habitId: 'h1', date: TODAY });
    });
    expect(screen.queryByRole('group')).not.toBeInTheDocument();
    expect(screen.getByRole('status')).toHaveTextContent(TEXT);
    expect(screen.getByRole('button', { name: 'Đã làm nhiều hơn' })).toBeInTheDocument();
  });
});

describe('dropUndoActions with choices', () => {
  it('keeps the toast and drops only Hoàn tác, without restarting the timer', () => {
    vitest.useFakeTimers();
    render(<ToastHost />);
    act(() => {
      checkOff([{ label: 'Hoàn tác', onClick: () => void revertUndo(), undo: true }]);
    });
    act(() => {
      vitest.advanceTimersByTime(6000);
    });
    act(() => {
      dropUndoActions();
    });
    expect(screen.queryByRole('button', { name: 'Hoàn tác' })).not.toBeInTheDocument();
    expect(group()).toBeInTheDocument();
    act(() => {
      vitest.advanceTimersByTime(4000);
    });
    expect(screen.queryByText(TEXT)).not.toBeInTheDocument();
  });

  it('a toast without choices whose only action was Hoàn tác is still dismissed', () => {
    render(<ToastHost />);
    act(() => {
      showToast({ text: 'Đã bỏ đánh dấu.', actions: [{ label: 'Hoàn tác', onClick: () => {}, undo: true }] });
    });
    act(() => {
      dropUndoActions();
    });
    expect(useUIStore.getState().toast).toBeNull();
  });
});

describe('focus in a toast with choices', () => {
  it('a focused choice whose group hides hands focus to the first action', () => {
    render(<ToastHost />);
    act(() => {
      checkOff();
    });
    choice('Vừa sức').focus();
    act(() => {
      apply(clearDay, { habitId: 'h1', date: TODAY });
    });
    expect(screen.getByRole('button', { name: 'Đã làm nhiều hơn' })).toHaveFocus();
  });

  it('a focused Hoàn tác that goes hands focus to the choices, and the timer is still held', () => {
    vitest.useFakeTimers();
    render(<ToastHost />);
    act(() => {
      checkOff([{ label: 'Hoàn tác', onClick: () => void revertUndo(), undo: true }]);
    });
    screen.getByRole('button', { name: 'Hoàn tác' }).focus();
    act(() => {
      dropUndoActions();
    });
    expect(choice('Nhẹ quá')).toHaveFocus();
    act(() => {
      vitest.advanceTimersByTime(20_000);
    });
    expect(group()).toBeInTheDocument();
  });

  it('with nothing left to focus, lets the timer run again instead of holding the toast for good', () => {
    vitest.useFakeTimers();
    render(<ToastHost />);
    act(() => {
      checkOff([]);
    });
    choice('Nhẹ quá').focus();
    act(() => {
      apply(clearDay, { habitId: 'h1', date: TODAY });
    });
    expect(screen.queryByRole('group')).not.toBeInTheDocument();
    act(() => {
      vitest.advanceTimersByTime(10_000);
    });
    expect(screen.queryByText(TEXT)).not.toBeInTheDocument();
  });

  // Chrome and Firefox, Android included, focus a tapped button; the click that follows has detail 1. A
  // key press (Enter, Space) or an assistive technology clicks with detail 0.
  it('a tap that focuses the choice (Chrome, Android) leaves no hold: the toast goes at 10s', () => {
    vitest.useFakeTimers();
    render(<ToastHost />);
    act(() => {
      checkOff();
    });
    act(() => {
      vitest.advanceTimersByTime(6000);
    });
    const light = choice('Nhẹ quá');
    act(() => light.focus());
    fireEvent.click(light, { detail: 1 });
    expect(light).toHaveAttribute('aria-pressed', 'true');
    expect(light).toHaveFocus();
    act(() => {
      vitest.advanceTimersByTime(3999);
    });
    expect(screen.getByText(TEXT)).toBeInTheDocument();
    act(() => {
      vitest.advanceTimersByTime(1);
    });
    expect(screen.queryByText(TEXT)).not.toBeInTheDocument();
    expect(checkIn()).toMatchObject({ feel: 'light' });
  });

  it('a second tap on another choice leaves no hold either', () => {
    vitest.useFakeTimers();
    render(<ToastHost />);
    act(() => {
      checkOff();
    });
    for (const name of ['Nhẹ quá', 'Nặng quá']) {
      const b = choice(name);
      act(() => b.focus());
      fireEvent.click(b, { detail: 1 });
    }
    expect(pressedNames()).toEqual(['Nặng quá']);
    act(() => {
      vitest.advanceTimersByTime(10_000);
    });
    expect(screen.queryByText(TEXT)).not.toBeInTheDocument();
  });

  it('a key press on a focused choice holds the toast until focus leaves it', () => {
    vitest.useFakeTimers();
    render(
      <>
        <button type="button">Elsewhere</button>
        <ToastHost />
      </>,
    );
    act(() => {
      checkOff();
    });
    const right = choice('Vừa sức');
    act(() => right.focus()); // Tab
    fireEvent.click(right); // Space
    expect(right).toHaveAttribute('aria-pressed', 'true');
    act(() => {
      vitest.advanceTimersByTime(60_000);
    });
    expect(right).toHaveFocus();
    act(() => screen.getByRole('button', { name: 'Elsewhere' }).focus()); // Tab out
    act(() => {
      vitest.advanceTimersByTime(10_000);
    });
    expect(screen.queryByText(TEXT)).not.toBeInTheDocument();
  });

  it('a Safari tap on a choice while Hoàn tác has focus keeps the focus hold (the toast stays)', () => {
    vitest.useFakeTimers();
    render(<ToastHost />);
    act(() => {
      checkOff();
    });
    const undo = screen.getByRole('button', { name: 'Hoàn tác' });
    act(() => undo.focus()); // Tab
    // Safari and iPad never focus a tapped button: focus stays on Hoàn tác.
    fireEvent.click(choice('Vừa sức'), { detail: 1 });
    expect(choice('Vừa sức')).toHaveAttribute('aria-pressed', 'true');
    act(() => {
      vitest.advanceTimersByTime(60_000);
    });
    expect(screen.getByText(TEXT)).toBeInTheDocument();
    expect(undo).toHaveFocus();
  });

  it('a click with detail 0 on a choice that does not have focus never holds', () => {
    vitest.useFakeTimers();
    render(<ToastHost />);
    act(() => {
      checkOff();
    });
    // Nothing inside the toast would ever blur, so a hold here would keep it up for good.
    fireEvent.click(choice('Vừa sức'));
    act(() => {
      vitest.advanceTimersByTime(10_000);
    });
    expect(screen.queryByText(TEXT)).not.toBeInTheDocument();
  });

  it('Đã làm nhiều hơn raising the follow-up toast puts focus on its first choice', () => {
    render(<ToastHost />);
    act(() => {
      checkOff([
        {
          label: 'Đã làm nhiều hơn',
          onClick: () =>
            showToast({ text: 'Đã ghi là làm nhiều hơn.', choices: { habitId: 'h1', date: TODAY, onPick: () => {} } }),
        },
      ]);
    });
    const more = screen.getByRole('button', { name: 'Đã làm nhiều hơn' });
    more.focus();
    fireEvent.click(more);
    expect(screen.getByText('Đã ghi là làm nhiều hơn.')).toBeInTheDocument();
    expect(choice('Nhẹ quá')).toHaveFocus();
  });

  it('the choice the follow-up toast focused, pressed with a key, holds the toast and keeps focus', () => {
    vitest.useFakeTimers();
    render(
      <>
        <button type="button">Elsewhere</button>
        <ToastHost />
      </>,
    );
    act(() => {
      checkOff([
        {
          label: 'Đã làm nhiều hơn',
          onClick: () =>
            showToast({ text: 'Đã ghi là làm nhiều hơn.', choices: { habitId: 'h1', date: TODAY, onPick: () => {} } }),
        },
      ]);
    });
    const more = screen.getByRole('button', { name: 'Đã làm nhiều hơn' });
    more.focus();
    fireEvent.click(more); // Enter
    const light = choice('Nhẹ quá');
    expect(light).toHaveFocus();
    fireEvent.click(light); // Space: no new focus event
    act(() => {
      vitest.advanceTimersByTime(10_000);
    });
    expect(screen.getByText('Đã ghi là làm nhiều hơn.')).toBeInTheDocument();
    expect(light).toHaveFocus();
    act(() => screen.getByRole('button', { name: 'Elsewhere' }).focus());
    act(() => {
      vitest.advanceTimersByTime(10_000);
    });
    expect(screen.queryByText('Đã ghi là làm nhiều hơn.')).not.toBeInTheDocument();
  });

  it('the focused follow-up choice left alone still times out (that focus is the toast’s, not the user’s)', () => {
    vitest.useFakeTimers();
    render(<ToastHost />);
    act(() => {
      checkOff([
        {
          label: 'Đã làm nhiều hơn',
          onClick: () =>
            showToast({ text: 'Đã ghi là làm nhiều hơn.', choices: { habitId: 'h1', date: TODAY, onPick: () => {} } }),
        },
      ]);
    });
    const more = screen.getByRole('button', { name: 'Đã làm nhiều hơn' });
    more.focus();
    fireEvent.click(more);
    expect(choice('Nhẹ quá')).toHaveFocus();
    act(() => {
      vitest.advanceTimersByTime(10_000);
    });
    expect(screen.queryByText('Đã ghi là làm nhiều hơn.')).not.toBeInTheDocument();
  });
});
