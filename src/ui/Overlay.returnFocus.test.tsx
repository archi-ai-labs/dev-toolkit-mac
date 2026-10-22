import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { useState } from 'react';
import { describe, expect, it, vi as vitest } from 'vitest';
import { Sheet } from './Overlay';

/** A sheet whose content can remove the button that opened it, as B1 does to its row. */
function Harness(props: { returnFocus?: () => HTMLElement | null }) {
  const [open, setOpen] = useState(false);
  const [openerShown, setOpenerShown] = useState(true);
  return (
    <>
      {openerShown ? (
        <button type="button" onClick={() => setOpen(true)}>
          Open
        </button>
      ) : null}
      <button type="button">Row</button>
      <Sheet open={open} onClose={() => setOpen(false)} title="Plan" returnFocus={props.returnFocus}>
        <button type="button" onClick={() => setOpenerShown(false)}>
          Rebuild the row
        </button>
        <button type="button" onClick={() => setOpen(false)}>
          Close
        </button>
      </Sheet>
    </>
  );
}

describe('Sheet returnFocus', () => {
  it('takes focus on close when the opener has left the document', async () => {
    const user = userEvent.setup();
    render(<Harness returnFocus={() => screen.getByRole('button', { name: 'Row' })} />);
    await user.click(screen.getByRole('button', { name: 'Open' }));
    await user.click(screen.getByRole('button', { name: 'Rebuild the row' }));
    await user.click(screen.getByRole('button', { name: 'Close' }));
    expect(screen.getByRole('button', { name: 'Row' })).toHaveFocus();
  });

  it('is not asked while the opener is still there', async () => {
    const user = userEvent.setup();
    const returnFocus = vitest.fn(() => null);
    render(<Harness returnFocus={returnFocus} />);
    const opener = screen.getByRole('button', { name: 'Open' });
    await user.click(opener);
    await user.click(screen.getByRole('button', { name: 'Close' }));
    expect(opener).toHaveFocus();
    expect(returnFocus).not.toHaveBeenCalled();
  });

  it('without it, focus falls to <body> as before', async () => {
    const user = userEvent.setup();
    render(<Harness />);
    await user.click(screen.getByRole('button', { name: 'Open' }));
    await user.click(screen.getByRole('button', { name: 'Rebuild the row' }));
    await user.click(screen.getByRole('button', { name: 'Close' }));
    expect(document.activeElement).toBe(document.body);
  });
});
