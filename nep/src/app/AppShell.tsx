import { useInsertionEffect, useRef, type ReactNode } from 'react';
import { useLocation } from 'wouter';
import { cx } from '../ui/cx';
import { ErrorBoundary } from '../ui/ErrorBoundary';
import { ConfirmHost, ToastHost } from '../ui/Overlay';
import styles from './AppShell.module.css';
import { useSaveErrorNotice } from './saveErrorNotice';
import { paths } from './routes';
import { TabBar } from './TabBar';

/** '/', '/day', '/entry/:id', '/habit/:id', '/break/:id' (not '/break/pick'), '/suggest': Hôm nay or Cả ngày,
 *  with or without a sheet over it. */
const TODAY_GROUP = /^\/(?:day|(?:entry|habit)\/[^/]+|break\/(?!pick$)[^/]+|suggest)?$/;

/** '/onboarding' (the welcome) keeps the tabs too: it stands where Cả ngày will be, and Hôm nay is a tap away. */
const showsTabBar = (location: string): boolean =>
  TODAY_GROUP.test(location) || location === paths.onboarding.welcome || location === paths.identities || location === paths.settings;

/** The panel's content area: the header with the tabs (TabBar) on
 *  '/', '/day', their sheets, '/identities', '/settings' and the welcome, and ToastHost and ConfirmHost mounted once.
 *
 *  A screen that fails to render is replaced inside <main> by the ErrorBoundary fallback, so the tab bar
 *  stays: stored data that breaks Ngày, where the installed app opens, must not hide the way to
 *  Cài đặt. Tapping a tab leaves the failed route, which clears the error.
 *
 *  `--free-bottom` is the safe-area inset a footer still has to clear. */
export function AppShell(props: { children: ReactNode }) {
  const [location] = useLocation();
  const withTabs = showsTabBar(location);
  useScrollTopOnNavigate(location);
  useSaveErrorNotice();

  return (
    <div className={cx(styles.shell, withTabs && styles.withTabs)}>
      {withTabs && <TabBar />}
      <main className={styles.main}>
        <ErrorBoundary>{props.children}</ErrorBoundary>
      </main>
      <ToastHost />
      <ConfirmHost />
    </div>
  );
}

/** Hash navigation keeps the window's scroll offset; a new full screen should start at its top.
 *  The today group is left alone: sheets keep the page under them in place, and HomeScreen and
 *  TodayScreen position themselves on open. An insertion effect runs before any child layout effect, so a screen that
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
