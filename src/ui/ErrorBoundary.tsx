import { Component, useEffect, useRef, useState, type ReactNode } from 'react';
import { useLocation } from 'wouter';
import { paths, useNav } from '../app/routes';
import { vi } from '../copy/vi';
import { downloadRaw } from '../store/persistence';
import { Button } from './Button';
import { Screen } from './Layout';
import styles from './ErrorBoundary.module.css';

/** `frame`: the wrapper's class, styles.fill inside AppShell or styles.column outside it. */
type FallbackProps = { onReset: () => void; frame: string | undefined };

/** Fallback: "Đã có lỗi khi hiển thị màn hình này. Dữ liệu của bạn không bị ảnh hưởng." with
 *  `Về mục Ngày` (navigate to '#/' and reset), `Tải dữ liệu gốc` (persistence.downloadRaw) and
 *  `Mở Cài đặt` (navigate to '#/settings' and reset). When stored data breaks Ngày itself, Cài đặt is
 *  where Xóa toàn bộ and Khôi phục từ tệp stay reachable.
 *
 *  AppShell puts one around the screen inside <main>, so the tab bar stays and a tab tap clears the
 *  error. `outsideShell` is the last resort around AppShell itself (a broken tab bar or toast host): its
 *  fallback replaces the whole shell, so it draws the phone column on its own. */
export class ErrorBoundary extends Component<{ children: ReactNode; outsideShell?: boolean }, { error: Error | null }> {
  override state = { error: null as Error | null };
  static getDerivedStateFromError(error: Error) {
    return { error };
  }
  private readonly reset = () => this.setState({ error: null });
  override render() {
    if (!this.state.error) return this.props.children;
    const frame = this.props.outsideShell ? styles.column : styles.fill;
    return (
      <PlainGuard onReset={this.reset} frame={frame}>
        <Fallback onReset={this.reset} frame={frame} />
      </PlainGuard>
    );
  }
}

/** If the styled fallback itself throws (a broken primitive), show the same content in plain HTML. */
class PlainGuard extends Component<{ children: ReactNode } & FallbackProps, { failed: boolean }> {
  override state = { failed: false };
  static getDerivedStateFromError() {
    return { failed: true };
  }
  override render() {
    return this.state.failed ? <PlainFallback onReset={this.props.onReset} frame={this.props.frame} /> : this.props.children;
  }
}

/** Shared behaviour: leaving the failed route clears the error (browser back and the tab bar work too). */
function useFallbackActions(onReset: () => void) {
  const { go } = useNav();
  const [location] = useLocation();
  const failedAt = useRef(location);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    if (location !== failedAt.current) onReset();
  }, [location, onReset]);

  // Already there: render again in place. Elsewhere: replace the failed route, so back cannot land on it.
  const leaveTo = (path: string) => {
    if (location === path) onReset();
    else go(path, { replace: true });
  };
  const download = async () => {
    if (busy) return;
    setBusy(true);
    try {
      await downloadRaw();
    } finally {
      setBusy(false);
    }
  };
  return { toToday: () => leaveTo(paths.today), toSettings: () => leaveTo(paths.settings), download };
}

function Fallback({ onReset, frame }: FallbackProps) {
  const { toToday, toSettings, download } = useFallbackActions(onReset);
  const copy = vi.status.errorBoundary;
  return (
    <div className={frame}>
      <Screen title={copy.title} focusTitle>
        <div className={styles.actions}>
          <Button onClick={toToday}>{copy.backToToday}</Button>
          <Button variant="secondary" block onClick={() => void download()}>
            {copy.downloadRaw}
          </Button>
          <Button variant="text" onClick={toSettings}>
            {copy.openSettings}
          </Button>
        </div>
      </Screen>
    </div>
  );
}

function PlainFallback({ onReset, frame }: FallbackProps) {
  const { toToday, toSettings, download } = useFallbackActions(onReset);
  const copy = vi.status.errorBoundary;
  return (
    <div className={frame}>
      <h1 className={styles.title}>{copy.title}</h1>
      <div className={styles.actions}>
        <button type="button" className={styles.primary} onClick={toToday}>
          {copy.backToToday}
        </button>
        <button type="button" className={styles.secondary} onClick={() => void download()}>
          {copy.downloadRaw}
        </button>
        <button type="button" className={styles.text} onClick={toSettings}>
          {copy.openSettings}
        </button>
      </div>
    </div>
  );
}
