import { act, fireEvent, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { useState } from 'react';
import { afterEach, describe, expect, it, vi as vitest } from 'vitest';
import { vi } from '../copy/vi';
import { askConfirm, showToast, useUIStore } from '../store/uiStore';
import { PinnedFooter } from './Layout';
import { ConfirmHost, Dialog, Sheet, ToastHost } from './Overlay';

afterEach(() => {
  useUIStore.setState({ toast: null, confirm: null });
  vitest.useRealTimers();
  vitest.restoreAllMocks();
});

/** Every role=status region that holds `text`. */
const liveRegionsWith = (text: string) =>
  [...document.querySelectorAll<HTMLElement>('[role="status"]')].filter((r) => r.textContent?.includes(text));

describe('Dialog', () => {
  it('is a named modal dialog whose actions call their own handlers, in order', async () => {
    const user = userEvent.setup();
    const discard = vitest.fn();
    const keep = vitest.fn();
    render(
      <Dialog
        open
        title="Discard the draft?"
        body="The steps you filled in will be lost."
        actions={[
          { label: 'Discard', onClick: discard },
          { label: 'Keep', onClick: keep },
        ]}
        onClose={() => {}}
      />,
    );

    const dialog = screen.getByRole('dialog', { name: 'Discard the draft?' });
    expect(dialog).toHaveAttribute('open');
    expect(dialog).toHaveAccessibleDescription('The steps you filled in will be lost.');
    // Focus starts on the title, not on a destructive action.
    expect(screen.getByRole('heading', { name: 'Discard the draft?' })).toHaveFocus();

    const buttons = screen.getAllByRole('button');
    expect(buttons.map((b) => b.textContent)).toEqual(['Discard', 'Keep']);
    expect(buttons[0]).toHaveAttribute('data-focus', 'double'); // primary
    expect(buttons[1]).not.toHaveAttribute('data-focus'); // text by default

    await user.click(screen.getByRole('button', { name: 'Keep' }));
    expect(keep).toHaveBeenCalledTimes(1);
    expect(discard).not.toHaveBeenCalled();
    await user.click(screen.getByRole('button', { name: 'Discard' }));
    expect(discard).toHaveBeenCalledTimes(1);
  });

  it('asks the owner to close on Esc and on a scrim tap, and returns focus to the opener', async () => {
    const user = userEvent.setup();
    const onClose = vitest.fn();
    function Harness() {
      const [open, setOpen] = useState(false);
      return (
        <>
          <button type="button" onClick={() => setOpen(true)}>
            Pause
          </button>
          <Dialog
            open={open}
            title="Pause this habit?"
            actions={[{ label: 'Pause', onClick: () => setOpen(false) }]}
            onClose={() => {
              onClose();
              setOpen(false);
            }}
          />
        </>
      );
    }
    render(<Harness />);
    const opener = screen.getByRole('button', { name: 'Pause' });
    await user.click(opener);
    const dialog = screen.getByRole('dialog', { name: 'Pause this habit?' });

    const cancel = new Event('cancel', { cancelable: true });
    act(() => {
      dialog.dispatchEvent(cancel);
    });
    expect(cancel.defaultPrevented).toBe(true);
    expect(onClose).toHaveBeenCalledTimes(1);
    expect(dialog).not.toHaveAttribute('open');
    expect(opener).toHaveFocus();

    await user.click(opener);
    const scrim = dialog.firstElementChild;
    expect(scrim).not.toBeNull();
    if (scrim) fireEvent.click(scrim);
    expect(onClose).toHaveBeenCalledTimes(2);
    expect(dialog).not.toHaveAttribute('open');
  });
});

describe('Sheet', () => {
  it('renders its content only while open and names the dialog by its title', () => {
    const { rerender } = render(
      <Sheet open={false} onClose={() => {}} title="Make coffee">
        <p>Fields</p>
      </Sheet>,
    );
    expect(screen.queryByText('Fields')).not.toBeInTheDocument();
    rerender(
      <Sheet open onClose={() => {}} title="Make coffee">
        <p>Fields</p>
      </Sheet>,
    );
    expect(screen.getByRole('dialog', { name: 'Make coffee' })).toBeInTheDocument();
    expect(screen.getByText('Fields')).toBeInTheDocument();
  });

  it('has a close button outside the scrolling content, which asks the owner to close', () => {
    const onClose = vitest.fn();
    render(
      <Sheet open onClose={onClose} title="Make coffee">
        <p>Fields</p>
      </Sheet>,
    );
    const close = screen.getByRole('button', { name: vi.common.close });
    expect(close.closest('[class*="sheetScroll"]')).toBeNull();
    fireEvent.click(close);
    expect(onClose).toHaveBeenCalledTimes(1);
  });
});

describe('ToastHost', () => {
  it('shows the toast in a status region, runs an action once and dismisses after its duration', () => {
    vitest.useFakeTimers();
    const undo = vitest.fn();
    render(<ToastHost />);
    act(() => {
      showToast({ text: 'Logged: open the book', actions: [{ label: 'Undo', onClick: undo }], durationMs: 5000 });
    });
    expect(screen.getByRole('status')).toHaveTextContent('Logged: open the book');

    act(() => {
      vitest.advanceTimersByTime(4999);
    });
    expect(screen.getByText('Logged: open the book')).toBeInTheDocument();
    act(() => {
      vitest.advanceTimersByTime(1);
    });
    expect(screen.queryByText('Logged: open the book')).not.toBeInTheDocument();

    act(() => {
      showToast({ text: 'Unmarked', actions: [{ label: 'Undo', onClick: undo }] });
    });
    fireEvent.click(screen.getByRole('button', { name: 'Undo' }));
    expect(undo).toHaveBeenCalledTimes(1);
    expect(screen.queryByText('Unmarked')).not.toBeInTheDocument();
  });

  it('moves into an open sheet so it stays above it and usable', () => {
    render(
      <>
        <Sheet open onClose={() => {}} title="Habit">
          <p>Body</p>
        </Sheet>
        <ToastHost />
      </>,
    );
    act(() => {
      showToast({ text: 'Shrunk' });
    });
    const dialog = screen.getByRole('dialog', { name: 'Habit' });
    expect(dialog).toContainElement(screen.getByText('Shrunk'));
  });

  it('pauses while focused', () => {
    vitest.useFakeTimers();
    render(<ToastHost />);
    act(() => {
      showToast({ text: 'Logged', actions: [{ label: 'More', onClick: () => {} }], durationMs: 1000 });
    });
    act(() => {
      screen.getByRole('button', { name: 'More' }).focus();
      vitest.advanceTimersByTime(5000);
    });
    expect(screen.getByText('Logged')).toBeInTheDocument();
  });
});

describe('ToastHost live regions', () => {
  it('is announced once: closing the sheet it was raised in moves it out of every live region', async () => {
    const TEXT = 'Deleted "Breakfast"';
    function Harness() {
      const [open, setOpen] = useState(true);
      return (
        <>
          <ToastHost />
          <Sheet open={open} onClose={() => setOpen(false)} title="Breakfast">
            {/* EntrySheet.remove: back() (async popstate), then showToast; the sheet closes later. */}
            <button type="button" onClick={() => showToast({ text: TEXT })}>
              Remove
            </button>
            <button type="button" onClick={() => setOpen(false)}>
              Popstate
            </button>
          </Sheet>
        </>
      );
    }
    const regions = new Set<Element>();
    const mo = new MutationObserver((records) => {
      for (const r of records)
        for (const n of r.addedNodes)
          if (n.textContent?.includes(TEXT)) {
            const live = n instanceof Element ? n.closest('[role="status"]') : null;
            const parentLive = r.target instanceof Element ? r.target.closest('[role="status"]') : null;
            if (live ?? parentLive) regions.add((live ?? parentLive) as Element);
          }
    });
    render(<Harness />);
    mo.observe(document.body, { childList: true, subtree: true });
    await userEvent.click(screen.getByRole('button', { name: 'Remove' }));
    expect(liveRegionsWith(TEXT)).toHaveLength(1);
    await userEvent.click(screen.getByRole('button', { name: 'Popstate' }));
    await act(async () => {});
    mo.disconnect();

    // Still shown and usable in the shell, but only the first region ever received it.
    expect(screen.getByText(TEXT)).toBeInTheDocument();
    expect(screen.queryByRole('dialog')).not.toBeInTheDocument();
    expect(liveRegionsWith(TEXT)).toHaveLength(0);
    expect(regions.size).toBe(1);
  });

  it('moves into a sheet opened after it without being announced again', async () => {
    function Harness() {
      const [open, setOpen] = useState(false);
      return (
        <>
          <ToastHost />
          <button type="button" onClick={() => setOpen(true)}>
            Open
          </button>
          <Sheet open={open} onClose={() => setOpen(false)} title="Habit">
            <p>Body</p>
          </Sheet>
        </>
      );
    }
    render(<Harness />);
    await act(async () => {
      showToast({ text: 'Logged: read' });
    });
    expect(liveRegionsWith('Logged: read')).toHaveLength(1);

    await userEvent.click(screen.getByRole('button', { name: 'Open' }));
    const dialog = screen.getByRole('dialog', { name: 'Habit' });
    // Inside the modal sheet, so it stays visible and usable above it...
    expect(dialog).toContainElement(screen.getByText('Logged: read'));
    // ...but not re-inserted into a live region.
    expect(liveRegionsWith('Logged: read')).toHaveLength(0);
  });

  it('is announced in the sheet when the toast and the sheet appear together', async () => {
    function Harness() {
      const [open, setOpen] = useState(false);
      return (
        <>
          <ToastHost />
          <button
            type="button"
            onClick={() => {
              setOpen(true);
              showToast({ text: 'Moved' });
            }}
          >
            Go
          </button>
          <Sheet open={open} onClose={() => setOpen(false)} title="Habit">
            <p>Body</p>
          </Sheet>
        </>
      );
    }
    render(<Harness />);
    await userEvent.click(screen.getByRole('button', { name: 'Go' }));
    const [region] = liveRegionsWith('Moved');
    expect(liveRegionsWith('Moved')).toHaveLength(1);
    expect(screen.getByRole('dialog', { name: 'Habit' })).toContainElement(region ?? null);
  });

  it('a new toast in the same sheet goes into its live region', async () => {
    render(
      <>
        <ToastHost />
        <Sheet open onClose={() => {}} title="Habit">
          <p>Body</p>
        </Sheet>
      </>,
    );
    await act(async () => {
      showToast({ text: 'First' });
    });
    await act(async () => {
      showToast({ text: 'Second' });
    });
    expect(liveRegionsWith('Second')).toHaveLength(1);
  });
});

describe('ToastHost focus', () => {
  function Rows({ plain }: { plain?: boolean }) {
    const [rows, setRows] = useState(['Breakfast']);
    return (
      <>
        <ToastHost />
        {rows.map((r) => (
          <button
            key={r}
            type="button"
            onClick={() => {
              setRows([]);
              showToast({
                text: `Deleted ${r}`,
                actions: plain ? undefined : [{ label: 'Undo', onClick: () => setRows([r]) }],
              });
            }}
          >
            {`Delete ${r}`}
          </button>
        ))}
      </>
    );
  }

  it('takes focus when the action that raised it removed the focused element, without pausing', () => {
    vitest.useFakeTimers();
    render(<Rows />);
    const remove = screen.getByRole('button', { name: 'Delete Breakfast' });
    remove.focus();
    fireEvent.click(remove);
    expect(screen.getByRole('button', { name: 'Undo' })).toHaveFocus();

    // Our focus, not the user's: the 10s timer still runs.
    act(() => {
      vitest.advanceTimersByTime(10_000);
    });
    expect(screen.queryByText('Deleted Breakfast')).not.toBeInTheDocument();
  });

  it('takes focus when the sheet it was raised in closes and its button is gone', async () => {
    const user = userEvent.setup();
    function Harness() {
      const [open, setOpen] = useState(true);
      return (
        <>
          <ToastHost />
          <Sheet open={open} onClose={() => setOpen(false)} title="Breakfast">
            <button
              type="button"
              onClick={() => showToast({ text: 'Deleted', actions: [{ label: 'Undo', onClick: () => {} }] })}
            >
              Remove
            </button>
            <button type="button" onClick={() => setOpen(false)}>
              Popstate
            </button>
          </Sheet>
        </>
      );
    }
    render(<Harness />);
    await user.click(screen.getByRole('button', { name: 'Remove' }));
    // Focus is still on "Remove" in the sheet: nothing to take yet.
    expect(screen.getByRole('button', { name: 'Remove' })).toHaveFocus();
    await user.click(screen.getByRole('button', { name: 'Popstate' }));
    expect(screen.getByRole('button', { name: 'Undo' })).toHaveFocus();
  });

  it('leaves focus where it is when the focused element is still there', async () => {
    const user = userEvent.setup();
    render(
      <>
        <ToastHost />
        <button type="button" onClick={() => showToast({ text: 'Logged', actions: [{ label: 'Undo', onClick: () => {} }] })}>
          Check
        </button>
      </>,
    );
    await user.click(screen.getByRole('button', { name: 'Check' }));
    expect(screen.getByRole('button', { name: 'Check' })).toHaveFocus();
  });

  it('leaves focus on <body> when it never left it (Safari does not focus clicked buttons)', () => {
    render(
      <>
        <ToastHost />
        <button type="button">Elsewhere</button>
      </>,
    );
    const elsewhere = screen.getByRole('button', { name: 'Elsewhere' });
    elsewhere.focus();
    elsewhere.blur();
    act(() => {
      showToast({ text: 'Logged', actions: [{ label: 'Undo', onClick: () => {} }] });
    });
    expect(document.body).toHaveFocus();
  });

  it('never takes focus for a toast without actions', () => {
    render(<Rows plain />);
    const remove = screen.getByRole('button', { name: 'Delete Breakfast' });
    remove.focus();
    fireEvent.click(remove);
    expect(screen.getByText('Deleted Breakfast')).toBeInTheDocument();
    expect(document.body).toHaveFocus();
  });
});

describe('ToastHost with a pinned footer', () => {
  it('shows the toast at the top with no footer offset, and inside an open sheet', async () => {
    vitest.spyOn(HTMLElement.prototype, 'getBoundingClientRect').mockImplementation(function (this: HTMLElement) {
      return { height: this.textContent?.startsWith('Next') ? 88 : 0 } as DOMRect;
    });
    function Harness() {
      const [sheet, setSheet] = useState(false);
      return (
        <>
          <ToastHost />
          <PinnedFooter>
            <button type="button" onClick={() => setSheet(true)}>
              Next
            </button>
          </PinnedFooter>
          <Sheet open={sheet} onClose={() => setSheet(false)} title="Sheet">
            <p>Body</p>
          </Sheet>
        </>
      );
    }
    render(<Harness />);
    await act(async () => {
      showToast({ text: 'Saved' });
    });
    const toast = () => screen.getByText('Saved').parentElement;
    // At the top since 2026-10-24: a pinned footer at the bottom no longer moves it.
    expect(toast()?.getAttribute('style')).toBeNull();

    await userEvent.click(screen.getByRole('button', { name: 'Next' }));
    expect(within(screen.getByRole('dialog')).getByText('Saved')).toBeInTheDocument();
  });
});

describe('ConfirmHost', () => {
  it('shows askConfirm as a named dialog; an action closes it, then runs', async () => {
    const user = userEvent.setup();
    let stateWhenRun: unknown = 'not run';
    const keep = vitest.fn();
    render(<ConfirmHost />);
    act(() => {
      askConfirm({
        title: 'Discard the draft?',
        body: 'The steps you filled in will be lost.',
        actions: [
          { label: 'Discard', onClick: () => (stateWhenRun = useUIStore.getState().confirm) },
          { label: 'Keep', onClick: keep },
        ],
      });
    });
    const dialog = screen.getByRole('dialog', { name: 'Discard the draft?' });
    expect(dialog).toHaveAttribute('open');
    expect(dialog).toHaveAccessibleDescription('The steps you filled in will be lost.');
    expect(screen.getByRole('heading', { name: 'Discard the draft?' })).toHaveFocus();
    expect(screen.getByRole('button', { name: 'Discard' })).toHaveAttribute('data-focus', 'double');

    await user.click(screen.getByRole('button', { name: 'Discard' }));
    expect(stateWhenRun).toBeNull();
    expect(keep).not.toHaveBeenCalled();
    expect(useUIStore.getState().confirm).toBeNull();
    expect(screen.queryByRole('dialog')).not.toBeInTheDocument();
  });

  it('closes on Esc and on a scrim tap without running an action, and returns focus', async () => {
    const user = userEvent.setup();
    const discard = vitest.fn();
    const ask = () => askConfirm({ title: 'Discard?', actions: [{ label: 'Discard', onClick: discard }] });
    render(
      <>
        <button type="button" onClick={ask}>
          Drop draft
        </button>
        <ConfirmHost />
      </>,
    );
    const opener = screen.getByRole('button', { name: 'Drop draft' });
    await user.click(opener);
    const cancel = new Event('cancel', { cancelable: true });
    act(() => {
      screen.getByRole('dialog', { name: 'Discard?' }).dispatchEvent(cancel);
    });
    expect(useUIStore.getState().confirm).toBeNull();
    expect(screen.queryByRole('dialog')).not.toBeInTheDocument();
    expect(opener).toHaveFocus();

    await user.click(opener);
    const scrim = screen.getByRole('dialog', { name: 'Discard?' }).firstElementChild;
    if (scrim) fireEvent.click(scrim);
    expect(useUIStore.getState().confirm).toBeNull();
    expect(discard).not.toHaveBeenCalled();
  });

  it('lets an action open the next confirm, which takes focus', async () => {
    const user = userEvent.setup();
    render(<ConfirmHost />);
    act(() => {
      askConfirm({
        title: 'First?',
        actions: [{ label: 'Go on', onClick: () => askConfirm({ title: 'Second?', actions: [{ label: 'Done', onClick: () => {} }] }) }],
      });
    });
    await user.click(screen.getByRole('button', { name: 'Go on' }));
    expect(screen.getByRole('dialog', { name: 'Second?' })).toHaveAttribute('open');
    expect(screen.getByRole('heading', { name: 'Second?' })).toHaveFocus();
  });
});
