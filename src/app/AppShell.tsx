import { useInsertionEffect, useRef, type ReactNode } from 'react';
import { useLocation } from 'wouter';
import { cx } from '../ui/cx';
import { ConfirmHost, ToastHost } from '../ui/Overlay';
import styles from './AppShell.module.css';
import { paths } from './routes';
import { TabBar } from './TabBar';

/** '/', '/entry/:id', '/habit/:id', '/break/:id' (not '/break/pick'), '/suggest': one TodayScreen,
 *  with or without a sheet over it. */
const TODAY_GROUP = /^\/(?:(?:entry|habit)\/[^/]+|break\/(?!pick$)[^/]+|suggest)?$/;

const showsTabBar = (location: string): boolean =>
  TODAY_GROUP.test(location) || location === paths.identities || location === paths.settings;

/** Phone column (max 430px, centered, 16px gutters, 100dvh, safe-area padding), the bottom TabBar on
 *  '/', '/entry/:id', '/habit/:id', '/break/:id', '/suggest', '/identities' and '/settings', and ToastHost and
 *  ConfirmHost mounted once.
 *
 *  Custom properties for anything fixed or sticky near the bottom (the jump pill, toasts, footers):
 *  - `--chrome-bottom`: height of the fixed tab bar including the safe area (0px when hidden);
 *  - `--free-bottom`: safe-area inset still to clear (0px when the tab bar already covers it);
 *  - `--float-bottom`: room kept above the tab bar for the jump pill on the today routes.
 *  The jump pill sits at `bottom: calc(var(--chrome-bottom) + var(--free-bottom) + var(--space-3))`. */
export function AppShell(props: { children: ReactNode }) {
  const [location] = useLocation();
  const withTabs = showsTabBar(location);
  useScrollTopOnNavigate(location);

  return (
    <div className={cx(styles.shell, withTabs && styles.withTabs, TODAY_GROUP.test(location) && styles.withPill)}>
      <main className={styles.main}>{props.children}</main>
      {withTabs && <TabBar />}
      <ToastHost />
      <ConfirmHost />
    </div>
  );
}

/** Hash navigation keeps the window's scroll offset; a new full screen should start at its top.
 *  The today group is left alone: sheets keep the timeline in place and TodayScreen positions
 *  itself on open. An insertion effect runs before any child layout effect, so a screen that
 *  scrolls itself on mount (the rating pass) still wins. */
function useScrollTopOnNavigate(location: string) {
  const previous = useRef(location);
  useInsertionEffect(() => {
    if (previous.current === location) return;
    previous.current = location;
    if (TODAY_GROUP.test(location)) return;
    const root = document.scrollingElement;
    if (root) root.scrollTop = 0;
  }, [location]);
}
