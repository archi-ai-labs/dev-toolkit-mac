import { useInsertionEffect, useRef, type ReactNode } from 'react';
import { useLocation } from 'wouter';
import { cx } from '../ui/cx';
import { ErrorBoundary } from '../ui/ErrorBoundary';
import { ConfirmHost, ToastHost } from '../ui/Overlay';
import styles from './AppShell.module.css';
import { useSaveErrorNotice } from './saveErrorNotice';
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
 *  A screen that fails to render is replaced inside <main> by the ErrorBoundary fallback, so the tab bar
 *  stays: stored data that breaks Ngày, where the installed app opens, must not hide the way to
 *  Cài đặt. Tapping a tab leaves the failed route, which clears the error.
 *
 *  Custom properties for anything fixed or sticky near the bottom (footers; toasts sit at the top):
 *  - `--chrome-bottom`: height of the fixed tab bar including the safe area (0px when hidden);
 *  - `--free-bottom`: safe-area inset still to clear (0px when the tab bar already covers it);
 *  - `--float-bottom`: room kept above the tab bar for something floating there (none since the jump
 *    pill moved to the top of Ngày, 2026-10-24). */
export function AppShell(props: { children: ReactNode }) {
  const [location] = useLocation();
  const withTabs = showsTabBar(location);
  useScrollTopOnNavigate(location);
  useSaveErrorNotice();

  return (
    <div className={cx(styles.shell, withTabs && styles.withTabs)}>
      <main className={styles.main}>
        <ErrorBoundary>{props.children}</ErrorBoundary>
      </main>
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
