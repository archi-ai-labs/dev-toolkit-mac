import type { ReactNode } from 'react';
import styles from './Icon.module.css';

export type IconName =
  | 'day'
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
  | 'sunrise'
  | 'arrowDown'
  | 'arrowUp';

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
  week: (
    <>
      <rect x="3.75" y="5.25" width="16.5" height="15" rx="2.5" />
      <path d="M3.75 9.75h16.5M8.25 3.25v4M15.75 3.25v4" />
    </>
  ),
  steps: <path d="M3.75 19.25h5v-4.5h5v-4.5h5V5.75h1.5" />,
  bulb: (
    <>
      <path d="M9.25 17.25h5.5M10 20.25h4" />
      <path d="M9.25 17.25c0-2.25-3.5-3.75-3.5-7.5a6.25 6.25 0 0 1 12.5 0c0 3.75-3.5 5.25-3.5 7.5" />
    </>
  ),
  moon: <path d="M19.25 14.5A7.75 7.75 0 0 1 9.5 4.75a7.75 7.75 0 1 0 9.75 9.75z" />,
  eye: (
    <>
      <path d="M2.75 12S6.25 5.75 12 5.75 21.25 12 21.25 12 17.75 18.25 12 18.25 2.75 12 2.75 12z" />
      <circle cx="12" cy="12" r="2.75" />
    </>
  ),
  heart: <path d="M12 19.25s-7.25-4.35-7.25-9.5A4 4 0 0 1 12 7.4a4 4 0 0 1 7.25 2.35c0 5.15-7.25 9.5-7.25 9.5z" />,
  bolt: <path d="M13.25 3.25l-7.5 10h6l-1 7.5 7.5-10h-6z" />,
  gift: (
    <>
      <rect x="4.25" y="8.75" width="15.5" height="4" rx="1" />
      <path d="M5.75 12.75v6.5a1 1 0 0 0 1 1h10.5a1 1 0 0 0 1-1v-6.5M12 8.75v11.5" />
      <path d="M12 8.75C10.5 5.5 7.5 5.25 7.5 7.25S10 8.75 12 8.75zM12 8.75c1.5-3.25 4.5-3.5 4.5-1.5S14 8.75 12 8.75z" />
    </>
  ),
  target: (
    <>
      <circle cx="12" cy="12" r="8.25" />
      <circle cx="12" cy="12" r="4.25" />
      <circle cx="12" cy="12" r="0.75" />
    </>
  ),
  info: (
    <>
      <circle cx="12" cy="12" r="8.25" />
      <path d="M12 11v5M12 8.1v.01" />
    </>
  ),
  shield: (
    <>
      <path d="M12 3.25l7 2.75v5.5c0 4.5-3 7.75-7 9.25-4-1.5-7-4.75-7-9.25V6z" />
      <path d="M9 12l2 2 4-4" />
    </>
  ),
  swap: <path d="M5 8.5h13.25M15 5.25l3.25 3.25L15 11.75M19 15.5H5.75M9 12.25L5.75 15.5 9 18.75" />,
  thumbUp: <path d="M7.75 19.25h-3v-8.5h3m0 8.5v-8.5m0 8.5h8.6a2 2 0 0 0 1.95-1.57l1.2-5.5a2 2 0 0 0-1.95-2.43h-4.8l.75-3.25a1.9 1.9 0 0 0-1.85-2.25L7.75 10.75" />,
  // The same hand, turned upside down.
  thumbDown: <g transform="matrix(1 0 0 -1 0 24)"><path d="M7.75 19.25h-3v-8.5h3m0 8.5v-8.5m0 8.5h8.6a2 2 0 0 0 1.95-1.57l1.2-5.5a2 2 0 0 0-1.95-2.43h-4.8l.75-3.25a1.9 1.9 0 0 0-1.85-2.25L7.75 10.75" /></g>,
  minus: <path d="M5.75 12h12.5" />,
  clock: (
    <>
      <circle cx="12" cy="12" r="7.25" />
      <path d="M12 8.25V12l2.75 1.75" />
    </>
  ),
  pencil: <path d="M14.25 6.25l3.5 3.5M5.25 18.75l.9-3.9 9.6-9.6a1.6 1.6 0 0 1 2.25 0l1.25 1.25a1.6 1.6 0 0 1 0 2.25l-9.6 9.6z" />,
  sort: <path d="M8 18.75V5.25M4.75 8.5 8 5.25l3.25 3.25M16 5.25v13.5M12.75 15.5 16 18.75l3.25-3.25" />,
  // A clock face with an arrow turning back: looking back.
  history: <path d="M4.75 12a7.25 7.25 0 1 0 2.12-5.13M4.75 5.25v3.5h3.5M12 8.25V12l2.5 1.5" />,
  // Half a sun on the horizon: waking up.
  sunrise: <path d="M7.25 16.75a4.75 4.75 0 0 1 9.5 0M12 5.25v2.5M5.6 9.6l1.6 1.6M18.4 9.6l-1.6 1.6M3.25 16.75h17.5M8.25 20h7.5" />,
  arrowDown: <path d="M12 5.25v13.5M6.75 13.5 12 18.75l5.25-5.25" />,
  arrowUp: <path d="M12 18.75V5.25M6.75 10.5 12 5.25l5.25 5.25" />,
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
