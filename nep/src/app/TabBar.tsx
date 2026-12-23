import type { MouseEvent } from 'react';
import { useLocation } from 'wouter';
import { vi } from '../copy/vi';
import { requestTodayJump, useUIStore, type DayBase } from '../store/uiStore';
import { AddWithBuddy } from '../features/home/AddWithBuddy';
import { cx } from '../ui/cx';
import { Icon, type IconName } from '../ui/Icon';
import { paths, useNav } from './routes';
import styles from './TabBar.module.css';

interface Tab {
  path: string;
  label: string;
  icon: IconName;
  /** The entry, habit and plan sheets open over Hôm nay or Cả ngày (`base`), which stays the current tab under
   *  them. The old '/suggest' link and the welcome belong to Cả ngày. */
  current: (location: string, base: DayBase) => boolean;
}

const SHEET = /^\/(?:(?:entry|habit)\/[^/]+|break\/(?!pick$)[^/]+)$/;

const TABS: readonly Tab[] = [
  {
    path: paths.home,
    label: vi.common.tabs.home,
    icon: 'day',
    current: (l, base) => l === paths.home || (base === 'home' && SHEET.test(l)),
  },
  {
    path: paths.today,
    label: vi.common.tabs.today,
    icon: 'clock',
    current: (l, base) =>
      l === paths.today || l === paths.suggest || l === paths.onboarding.welcome || (base === 'today' && SHEET.test(l)),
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

/** The page's header: "Thói quen", then Hôm nay / Cả ngày / Bản thân / Cài đặt, and on Hôm nay "Thêm với buddy"
 *  (AddWithBuddy, which the empty day has in its middle instead).
 *  Real links (so they can be opened in a new tab), navigated in-app so history depth is kept.
 *  The current tab does nothing on a tap, except Cả ngày on itself (requestTodayJump). */
export function TabBar() {
  const [location] = useLocation();
  const { go } = useNav();
  const base = useUIStore((s) => s.dayBase);

  return (
    <nav className={styles.bar}>
      <span className={styles.name} aria-hidden="true">
        {vi.common.tabs.app}
      </span>
      <ul className={styles.list}>
        {TABS.map((tab) => {
          const current = tab.current(location, base);
          const onClick = (e: MouseEvent<HTMLAnchorElement>) => {
            if (e.metaKey || e.ctrlKey || e.shiftKey || e.altKey || e.button !== 0) return;
            e.preventDefault();
            if (location !== tab.path) go(tab.path);
            // Cả ngày again, from itself: TodayScreen goes to the now line or back to the top. A sheet over
            // it is modal, so the bar cannot be tapped while one is open.
            else if (tab.path === paths.today) requestTodayJump();
          };
          return (
            <li key={tab.path} className={styles.item}>
              <a
                href={`#${tab.path}`}
                className={cx(styles.tab, current && styles.current)}
                title={tab.label}
                aria-current={current ? 'page' : undefined}
                onClick={onClick}
              >
                <Icon name={tab.icon} size={16} />
                <span className={styles.label}>{tab.label}</span>
              </a>
            </li>
          );
        })}
      </ul>
      {TABS[0]?.current(location, base) ? <AddWithBuddy className={styles.add} /> : null}
    </nav>
  );
}
