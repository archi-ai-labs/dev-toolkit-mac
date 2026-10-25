import type { MouseEvent } from 'react';
import { useLocation } from 'wouter';
import { vi } from '../copy/vi';
import { requestTodayJump } from '../store/uiStore';
import { cx } from '../ui/cx';
import { Icon, type IconName } from '../ui/Icon';
import { paths, useNav } from './routes';
import styles from './TabBar.module.css';

interface Tab {
  path: string;
  label: string;
  icon: IconName;
  /** The entry, habit and plan sheets open over Ngày, so Ngày stays the current tab under them (and on the
   *  old '/suggest' link, on its way to '/'). */
  current: (location: string) => boolean;
}

const TABS: readonly Tab[] = [
  {
    path: paths.today,
    label: vi.common.tabs.today,
    icon: 'day',
    current: (l) => l === paths.today || l === paths.suggest || /^\/(?:(?:entry|habit)\/[^/]+|break\/(?!pick$)[^/]+)$/.test(l),
  },
  {
    path: paths.identities,
    label: vi.common.tabs.identities,
    icon: 'self',
    current: (l) => l === paths.identities,
  },
  {
    path: paths.settings,
    label: vi.common.tabs.settings,
    icon: 'settings',
    current: (l) => l === paths.settings,
  },
];

/** Ngày / Bản thân / Cài đặt: fixed to the bottom of the phone column, above the safe area.
 *  Real links (so they can be opened in a new tab), navigated in-app so history depth is kept.
 *  The current tab does nothing on a tap, except Ngày on '/' (requestTodayJump). */
export function TabBar() {
  const [location] = useLocation();
  const { go } = useNav();

  return (
    <nav className={styles.bar}>
      <ul className={styles.list}>
        {TABS.map((tab) => {
          const current = tab.current(location);
          const onClick = (e: MouseEvent<HTMLAnchorElement>) => {
            if (e.metaKey || e.ctrlKey || e.shiftKey || e.altKey || e.button !== 0) return;
            e.preventDefault();
            if (location !== tab.path) go(tab.path);
            // Ngày again, from Ngày itself: TodayScreen goes to the now line or back to the top. A sheet over
            // Ngày is modal, so the bar cannot be tapped while one is open.
            else if (tab.path === paths.today) requestTodayJump();
          };
          return (
            <li key={tab.path} className={styles.item}>
              <a
                href={`#${tab.path}`}
                className={cx(styles.tab, current && styles.current)}
                aria-current={current ? 'page' : undefined}
                onClick={onClick}
              >
                <span className={styles.mark}>
                  <Icon name={tab.icon} />
                </span>
                <span className={styles.label}>{tab.label}</span>
              </a>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}
