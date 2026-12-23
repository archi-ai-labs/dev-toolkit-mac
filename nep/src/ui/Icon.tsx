import type { ReactNode } from 'react';
import styles from './Icon.module.css';

export type IconName =
  | 'day'
  | 'sprout'
  | 'self'
  | 'settings'
  | 'chevron'
  | 'back'
  | 'close'
  | 'plus'
  | 'check'
  | 'week'
  | 'steps'
  | 'bulb'
  | 'moon'
  | 'eye'
  | 'heart'
  | 'bolt'
  | 'gift'
  | 'target'
  | 'info'
  | 'shield'
  | 'swap'
  | 'thumbUp'
  | 'thumbDown'
  | 'minus'
  | 'clock'
  | 'pencil'
  | 'sort'
  | 'history'
  | 'refresh'
  | 'sunrise'
  | 'arrowDown'
  | 'arrowUp'
  | 'alert'
  | 'trash'
  | 'suitcase';

// 24px grid, 2px round strokes and joins, one weight everywhere (2026-10-24: a hand-drawn set was
// tried and set aside). Drawn, never filled.
const SHAPES: Record<IconName, ReactNode> = {
  day: <path d="M12 8a4 4 0 1 1 0 8a4 4 0 1 1 0-8zM12 3v2M12 19v2M3 12h2M19 12h2M5.6 5.6l1.4 1.4M17 17l1.4 1.4M5.6 18.4L7 17M17 7l1.4-1.4" />,
  self: <path d="M12 4a3.5 3.5 0 1 1 0 7a3.5 3.5 0 1 1 0-7zM5 20c.6-3.6 3.4-6 7-6s6.4 2.4 7 6" />,
  settings: <path d="M4 7h9M17 7h3M4 17h3M11 17h9M15 5a2 2 0 1 1 0 4a2 2 0 1 1 0-4zM9 15a2 2 0 1 1 0 4a2 2 0 1 1 0-4z" />,
  chevron: <path d="M9.5 5.5L16 12l-6.5 6.5" />,
  back: <path d="M14.5 5.5L8 12l6.5 6.5" />,
  close: <path d="M6.5 6.5l11 11M17.5 6.5l-11 11" />,
  plus: <path d="M12 5v14M5 12h14" />,
  check: <path d="M5 12.5l4.5 4.5L19 7.5" />,
  // A week with a day ticked: the calendar of things done.
  week: <path d="M6 5h12a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2zM4 10h16M8.5 3v4M15.5 3v4M9 15.2l2 2 4-4" />,
  // Bars rising: how much each time.
  steps: <path d="M5 20v-4M10 20v-8M15 20V9M20 20V5" />,
  bulb: <path d="M9 17.5h6M10 20.5h4M9 17.5c0-2.4-3.5-3.9-3.5-7.8a6.5 6.5 0 0 1 13 0c0 3.9-3.5 5.4-3.5 7.8" />,
  moon: <path d="M19.5 14.5A8 8 0 0 1 9.5 4.5a8 8 0 1 0 10 10z" />,
  eye: <path d="M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12zM12 9a3 3 0 1 1 0 6a3 3 0 1 1 0-6z" />,
  heart: <path d="M12 20s-7.5-4.5-7.5-10A4.2 4.2 0 0 1 12 7.6 4.2 4.2 0 0 1 19.5 10c0 5.5-7.5 10-7.5 10z" />,
  bolt: <path d="M13.5 3L5.5 13.5h6L10.5 21l8-10.5h-6z" />,
  gift: <path d="M4 8.5h16v4H4zM5.5 12.5V20h13v-7.5M12 8.5V20M12 8.5C10.5 5 7 4.8 7 7s2.6 1.5 5 1.5zM12 8.5c1.5-3.5 5-3.7 5-1.5s-2.6 1.5-5 1.5z" />,
  target: <path d="M12 3.5a8.5 8.5 0 1 1 0 17a8.5 8.5 0 1 1 0-17zM12 7.5a4.5 4.5 0 1 1 0 9a4.5 4.5 0 1 1 0-9zM12 11a1 1 0 1 1 0 2a1 1 0 1 1 0-2z" />,
  info: <path d="M12 3.5a8.5 8.5 0 1 1 0 17a8.5 8.5 0 1 1 0-17zM12 11v5M12 8v.01" />,
  shield: <path d="M12 3.5l7 2.6v5.4c0 4.4-2.9 7.6-7 9.1-4.1-1.5-7-4.7-7-9.1V6.1zM9 12l2 2 4-4" />,
  swap: <path d="M5 8.5h13.5M15.5 5.5l3 3-3 3M19 15.5H5.5M8.5 12.5l-3 3 3 3" />,
  thumbUp: <path d="M7.5 20H4.5v-9h3m0 9v-9m0 9h8.8a2 2 0 0 0 2-1.6l1.2-5.6a2 2 0 0 0-2-2.4H14.6l.8-3.4a2 2 0 0 0-2-2.4L7.5 11" />,
  // The same hand, turned upside down.
  thumbDown: <g transform="matrix(1 0 0 -1 0 24)"><path d="M7.5 20H4.5v-9h3m0 9v-9m0 9h8.8a2 2 0 0 0 2-1.6l1.2-5.6a2 2 0 0 0-2-2.4H14.6l.8-3.4a2 2 0 0 0-2-2.4L7.5 11" /></g>,
  minus: <path d="M5 12h14" />,
  clock: <path d="M12 4a8 8 0 1 1 0 16a8 8 0 1 1 0-16zM12 8v4l3 2" />,
  pencil: <path d="M14.5 6.5l3 3M5 19l1-4 10-10a2.1 2.1 0 0 1 3 3l-10 10z" />,
  sort: <path d="M8 19V5M4.5 8.5L8 5l3.5 3.5M16 5v14M12.5 15.5L16 19l3.5-3.5" />,
  // A clock face with an arrow turning back: looking back.
  history: <path d="M4.5 12a7.5 7.5 0 1 0 2.2-5.3M4.5 4.5v3.7h3.7M12 8v4l2.5 1.5" />,
  refresh: <path d="M19.5 12a7.5 7.5 0 1 1-2.2-5.3M19.5 4v4.5H15" />,
  // Half a sun on the horizon: waking up.
  sunrise: <path d="M3 17h18M7 17a5 5 0 0 1 10 0M12 5v2.5M5.6 9.6l1.6 1.6M18.4 9.6l-1.6 1.6M8 20.5h8" />,
  arrowDown: <path d="M12 5v14M6.5 13.5L12 19l5.5-5.5" />,
  arrowUp: <path d="M12 19V5M6.5 10.5L12 5l5.5 5.5" />,
  // Something went wrong: a ring with an exclamation mark.
  alert: <path d="M12 3.5a8.5 8.5 0 1 1 0 17a8.5 8.5 0 1 1 0-17zM12 7.5v5.5M12 16.5v.01" />,
  trash: <path d="M4.5 7h15M9.5 7V4.5h5V7M6.5 7l1 12.5h9l1-12.5M10 11v5M14 11v5" />,
  suitcase: <path d="M9 7V5.5A1.5 1.5 0 0 1 10.5 4h3A1.5 1.5 0 0 1 15 5.5V7M5 7h14v12H5zM9 7v12M15 7v12" />,
  // A first habit: a stem with two leaves.
  sprout: <path d="M12 20.5V12M12 12C12 8.5 9.5 6 5.5 6c0 3.5 2.5 6 6.5 6zM12 10c0-3.5 2.5-6 6.5-6 0 3.5-2.5 6-6.5 6z" />,
};

/** Inline SVG, currentColor, aria-hidden. Default size 24. */
export function Icon({ name, size = 24 }: { name: IconName; size?: number }) {
  return <Drawing size={size}>{SHAPES[name]}</Drawing>;
}

/** The pen every icon is drawn with: 24px grid, 2px round strokes. */
export function Drawing({ size, children }: { size: number; children: ReactNode }) {
  return (
    <svg
      className={styles.icon}
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth={2}
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
      focusable="false"
    >
      {children}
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
