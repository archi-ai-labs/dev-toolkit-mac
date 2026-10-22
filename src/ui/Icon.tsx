import type { ReactNode } from 'react';
import styles from './Icon.module.css';

export type IconName = 'day' | 'self' | 'settings' | 'chevron' | 'back' | 'close' | 'plus' | 'check';

// 24px grid, 1.75px round strokes: drawn with the same pen as everything else, never filled.
const SHAPES: Record<IconName, ReactNode> = {
  day: (
    <>
      <circle cx="12" cy="12" r="4" />
      <path d="M12 2.75v2M12 19.25v2M2.75 12h2M19.25 12h2M5.46 5.46l1.42 1.42M17.12 17.12l1.42 1.42M5.46 18.54l1.42-1.42M17.12 6.88l1.42-1.42" />
    </>
  ),
  self: (
    <>
      <circle cx="12" cy="8" r="3.75" />
      <path d="M4.75 20.25c0-3.9 3.25-6.5 7.25-6.5s7.25 2.6 7.25 6.5" />
    </>
  ),
  settings: (
    <>
      <path d="M4 7h8.75M17.25 7H20M4 17h2.75M11.25 17H20" />
      <circle cx="15" cy="7" r="2.25" />
      <circle cx="9" cy="17" r="2.25" />
    </>
  ),
  chevron: <path d="M9.5 5.75L15.75 12L9.5 18.25" />,
  back: <path d="M14.5 5.75L8.25 12L14.5 18.25" />,
  close: <path d="M6.5 6.5l11 11M17.5 6.5l-11 11" />,
  plus: <path d="M12 5v14M5 12h14" />,
  check: <path d="M5 12.5l4.5 4.5L19 7.5" />,
};

/** Inline SVG, currentColor, aria-hidden. Default size 24. */
export function Icon({ name, size = 24 }: { name: IconName; size?: number }) {
  return (
    <svg
      className={styles.icon}
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth={1.75}
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
      focusable="false"
    >
      {SHAPES[name]}
    </svg>
  );
}

/** 44px icon-only button; `label` is its accessible name. */
export function IconButton({ name, label, onClick }: { name: IconName; label: string; onClick: () => void }) {
  return (
    <button type="button" className={styles.iconButton} aria-label={label} onClick={onClick}>
      <Icon name={name} />
    </button>
  );
}
