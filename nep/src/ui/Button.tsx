import { useId, useState, type ButtonHTMLAttributes, type MouseEvent, type Ref } from 'react';
import styles from './Button.module.css';
import { cx } from './cx';

export interface ButtonProps extends Omit<ButtonHTMLAttributes<HTMLButtonElement>, 'disabled'> {
  /** primary: 52px Mực tím fill, full width. secondary: Trang fill, 1px Mực tím border.
   *  text: no box, Mực tím text, 44px hit area. Default primary. */
  variant?: 'primary' | 'secondary' | 'text';
  /** sm = 44px tall (inline secondary buttons, e.g. backfill answers). Default md. */
  size?: 'md' | 'sm';
  /** Full width inside the gutters. Default: true for primary, false otherwise. */
  block?: boolean;
  /** When set, the button stays tappable with aria-disabled="true"; a tap shows this text
   *  inline under the button (role=alert) instead of calling onClick. SPEC §4 "Disabled primary".
   *  Pass the prop on every render (string or null) so the button keeps its DOM position.
   *  While something is missing it owns aria-disabled; otherwise a caller's aria-disabled applies. */
  missing?: string | null;
  ref?: Ref<HTMLButtonElement>;
}

export function Button({
  variant = 'primary',
  size = 'md',
  block,
  missing,
  onClick,
  className,
  type = 'button',
  'aria-describedby': describedByProp,
  'aria-disabled': ariaDisabledProp,
  ref,
  children,
  ...rest
}: ButtonProps) {
  const messageId = useId();
  // Number of taps while something is missing; 0 hides the message. Each tap remounts the
  // alert so a screen reader hears it again.
  const [taps, setTaps] = useState(0);
  const isMissing = typeof missing === 'string' && missing.length > 0;
  if (!isMissing && taps !== 0) setTaps(0);
  const showMessage = isMissing && taps > 0;
  const full = block ?? variant === 'primary';

  const handleClick = (e: MouseEvent<HTMLButtonElement>) => {
    if (isMissing) {
      e.preventDefault();
      setTaps((n) => n + 1);
      return;
    }
    onClick?.(e);
  };

  const describedBy = [describedByProp, showMessage ? messageId : undefined].filter(Boolean).join(' ') || undefined;

  const button = (
    <button
      {...rest}
      ref={ref}
      type={type}
      className={cx(
        styles.button,
        styles[variant],
        variant !== 'text' && size === 'sm' && styles.sm,
        full && styles.block,
        className,
      )}
      aria-disabled={isMissing ? true : ariaDisabledProp}
      aria-describedby={describedBy}
      data-focus={variant === 'primary' ? 'double' : undefined}
      onClick={handleClick}
    >
      {children}
    </button>
  );

  if (missing === undefined) return button;
  return (
    <div className={cx(styles.wrap, full && styles.wrapBlock)}>
      {button}
      {showMessage && (
        <p key={taps} id={messageId} role="alert" className={styles.missing}>
          {missing}
        </p>
      )}
    </div>
  );
}
