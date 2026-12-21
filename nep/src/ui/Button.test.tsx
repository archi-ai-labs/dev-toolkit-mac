import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { createRef } from 'react';
import { describe, expect, it, vi as vitest } from 'vitest';
import { Button } from './Button';

describe('Button missing behaviour', () => {
  it('stays tappable with aria-disabled and shows the missing text instead of calling onClick', async () => {
    const user = userEvent.setup();
    const onClick = vitest.fn();
    render(
      <Button missing="Write the behaviour first." onClick={onClick}>
        Next
      </Button>,
    );

    const button = screen.getByRole('button', { name: 'Next' });
    expect(button).toHaveAttribute('aria-disabled', 'true');
    expect(button).not.toBeDisabled();
    expect(screen.queryByRole('alert')).not.toBeInTheDocument();

    await user.click(button);
    expect(onClick).not.toHaveBeenCalled();
    const alert = screen.getByRole('alert');
    expect(alert).toHaveTextContent('Write the behaviour first.');
    expect(button).toHaveAttribute('aria-describedby', alert.id);
  });

  it('calls onClick and drops the message once nothing is missing', async () => {
    const user = userEvent.setup();
    const onClick = vitest.fn();
    const { rerender } = render(
      <Button missing="Pick a place." onClick={onClick}>
        Next
      </Button>,
    );
    const button = screen.getByRole('button', { name: 'Next' });
    await user.click(button);
    expect(screen.getByRole('alert')).toBeInTheDocument();

    rerender(
      <Button missing={null} onClick={onClick}>
        Next
      </Button>,
    );
    // Same element: the button keeps its place (and focus) when the requirement is met.
    expect(screen.getByRole('button', { name: 'Next' })).toBe(button);
    expect(button).not.toHaveAttribute('aria-disabled');
    expect(button).not.toHaveAttribute('aria-describedby');
    expect(screen.queryByRole('alert')).not.toBeInTheDocument();

    await user.click(button);
    expect(onClick).toHaveBeenCalledTimes(1);

    // Missing again later: the message waits for a new tap.
    rerender(
      <Button missing="Pick a place." onClick={onClick}>
        Next
      </Button>,
    );
    expect(screen.queryByRole('alert')).not.toBeInTheDocument();
  });

  it('does not submit a form while something is missing', async () => {
    const user = userEvent.setup();
    const onSubmit = vitest.fn((e: { preventDefault: () => void }) => e.preventDefault());
    render(
      <form onSubmit={onSubmit}>
        <Button type="submit" missing="Pick a place.">
          Save
        </Button>
      </form>,
    );
    await user.click(screen.getByRole('button', { name: 'Save' }));
    expect(onSubmit).not.toHaveBeenCalled();
  });

  it('renders a plain button with type="button" when missing is not used', () => {
    render(<Button variant="text">Later</Button>);
    const button = screen.getByRole('button', { name: 'Later' });
    expect(button).toHaveAttribute('type', 'button');
    expect(button).not.toHaveAttribute('aria-disabled');
  });

  it('forwards ref to the <button>, with or without missing', () => {
    const plain = createRef<HTMLButtonElement>();
    const wrapped = createRef<HTMLButtonElement>();
    render(
      <>
        <Button ref={plain} variant="text">
          Later
        </Button>
        <Button ref={wrapped} missing={null}>
          Next
        </Button>
      </>,
    );
    expect(plain.current).toBe(screen.getByRole('button', { name: 'Later' }));
    expect(wrapped.current).toBe(screen.getByRole('button', { name: 'Next' }));
  });

  it("keeps a caller's aria-disabled unless something is missing", () => {
    const { rerender } = render(
      <Button variant="secondary" aria-disabled>
        Bonus
      </Button>,
    );
    const button = screen.getByRole('button', { name: 'Bonus' });
    expect(button).toHaveAttribute('aria-disabled', 'true');

    rerender(
      <Button variant="secondary" aria-disabled missing={null}>
        Bonus
      </Button>,
    );
    expect(screen.getByRole('button', { name: 'Bonus' })).toHaveAttribute('aria-disabled', 'true');

    rerender(
      <Button variant="secondary" aria-disabled={false} missing="Pick a place.">
        Bonus
      </Button>,
    );
    // While something is missing, the button owns aria-disabled.
    expect(screen.getByRole('button', { name: 'Bonus' })).toHaveAttribute('aria-disabled', 'true');
  });
});
