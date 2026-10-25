import { fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi as vitest } from 'vitest';
import { footerHeight } from './footerInset';
import { Banner, PinnedFooter, RowButton, Screen } from './Layout';

afterEach(() => vitest.restoreAllMocks());

describe('Screen focusTitle', () => {
  it('focuses the title on mount but not when the title text changes', () => {
    const { rerender } = render(
      <Screen title="Reader" focusTitle>
        <input aria-label="Statement" />
      </Screen>,
    );
    expect(screen.getByRole('heading', { level: 1, name: 'Reader' })).toHaveFocus();

    const input = screen.getByRole('textbox', { name: 'Statement' });
    input.focus();
    // e.g. IdentityDetail after saving a new statement: the title is the statement.
    rerender(
      <Screen title="Writer" focusTitle>
        <input aria-label="Statement" />
      </Screen>,
    );
    expect(screen.getByRole('heading', { level: 1, name: 'Writer' })).toBeInTheDocument();
    expect(input).toHaveFocus();
  });

  it('focuses the title again when focusKey changes (the same screen reused for another item)', () => {
    const { rerender } = render(
      <Screen title="Card one" focusTitle focusKey="one">
        <button type="button">Open</button>
      </Screen>,
    );
    screen.getByRole('button', { name: 'Open' }).focus();
    rerender(
      <Screen title="Card two" focusTitle focusKey="two">
        <button type="button">Open</button>
      </Screen>,
    );
    expect(screen.getByRole('heading', { level: 1, name: 'Card two' })).toHaveFocus();
  });

  it('leaves focus alone without focusTitle', () => {
    render(<Screen title="Settings" />);
    expect(screen.getByRole('heading', { level: 1, name: 'Settings' })).not.toHaveFocus();
  });
});

describe('Screen footerSticky', () => {
  const footerOf = (container: HTMLElement) => container.querySelector('button')?.parentElement as HTMLElement;

  it('pins the footer by default and lets it scroll with footerSticky={false}', () => {
    const footer = <button type="button">Xong</button>;
    const { container, rerender } = render(<Screen title="Nhìn lại tuần qua" footer={footer} />);
    expect(footerOf(container).className).not.toMatch(/footerStatic/);
    rerender(<Screen title="Nhìn lại tuần qua" footer={footer} footerSticky={false} />);
    expect(footerOf(container).className).toMatch(/footerStatic/);
    // The same footer element: a note losing focus does not remount the primary button.
    const button = screen.getByRole('button', { name: 'Xong' });
    rerender(<Screen title="Nhìn lại tuần qua" footer={footer} />);
    expect(screen.getByRole('button', { name: 'Xong' })).toBe(button);
  });
});

describe('Banner', () => {
  it('names an action by ariaLabel when its visible label is shared on screen', () => {
    const later = vitest.fn();
    render(
      <Banner
        text="Một tuần đã qua."
        actions={[
          { label: 'Nhìn lại tuần', onClick: () => {} },
          { label: 'Để sau', ariaLabel: 'Để sau, nhìn lại tuần', onClick: later },
        ]}
      />,
    );
    const button = screen.getByRole('button', { name: 'Để sau, nhìn lại tuần' });
    // The visible text stays the short label, and starts the accessible name (label in name).
    expect(button).toHaveTextContent(/^Để sau$/);
    fireEvent.click(button);
    expect(later).toHaveBeenCalledTimes(1);
    expect(screen.getByRole('button', { name: 'Nhìn lại tuần' })).not.toHaveAttribute('aria-label');
  });
});

describe('PinnedFooter', () => {
  it('reports its height while mounted, so toasts can sit above it', () => {
    vitest.spyOn(HTMLElement.prototype, 'getBoundingClientRect').mockImplementation(function (this: HTMLElement) {
      return { height: this.textContent === 'Next' ? 88 : 0 } as DOMRect;
    });
    const { unmount } = render(
      <PinnedFooter>
        <button type="button">Next</button>
      </PinnedFooter>,
    );
    expect(footerHeight()).toBe(88);
    unmount();
    expect(footerHeight()).toBe(0);
  });

  it('can stop being pinned for a while', () => {
    const { container, rerender } = render(<PinnedFooter sticky={false}>x</PinnedFooter>);
    expect((container.firstElementChild as HTMLElement).className).toMatch(/footerStatic/);
    rerender(<PinnedFooter>x</PinnedFooter>);
    expect((container.firstElementChild as HTMLElement).className).not.toMatch(/footerStatic/);
  });
});

describe('RowButton', () => {
  it('keeps label and sub apart in the accessible name', () => {
    render(<RowButton label="Bớt: Lướt điện thoại" sub="Đã tránh 3 lần" onClick={() => {}} />);
    expect(screen.getByRole('button', { name: 'Bớt: Lướt điện thoại Đã tránh 3 lần' })).toBeInTheDocument();
  });

  it('adds nothing without a sub', () => {
    render(<RowButton label="Thêm câu “Tôi là người…”" onClick={() => {}} />);
    expect(screen.getByRole('button').textContent).toBe('Thêm câu “Tôi là người…”');
  });

  it('shows an icon tile before the text, and the card look only when asked', () => {
    const { rerender } = render(
      <RowButton card icon={<svg data-testid="glyph" />} label="Sau khi uống cốc nước" sub="06:20" chevron onClick={() => {}} />,
    );
    const button = screen.getByRole('button', { name: 'Sau khi uống cốc nước 06:20' });
    expect(button.className).toMatch(/card/);
    expect(button.firstElementChild).toContainElement(screen.getByTestId('glyph'));
    rerender(<RowButton label="Sau khi uống cốc nước" sub="06:20" onClick={() => {}} />);
    expect(screen.getByRole('button').className).not.toMatch(/card/);
    expect(screen.queryByTestId('glyph')).toBeNull();
  });
});
