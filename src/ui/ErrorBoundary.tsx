import { Component, useEffect, useRef, useState, type ReactNode } from 'react';
import { useLocation } from 'wouter';
import { paths, useNav } from '../app/routes';
import { vi } from '../copy/vi';
import { downloadRaw } from '../store/persistence';
import { Button } from './Button';
import { Screen } from './Layout';
import styles from './ErrorBoundary.module.css';

type FallbackProps = { onReset: () => void };

/** Fallback: "Đã có lỗi khi hiển thị màn hình này. Dữ liệu của bạn không bị ảnh hưởng." with
 *  `Về Ngày` (navigate to '#/' and reset) and `Tải dữ liệu gốc` (persistence.downloadRaw). */
export class ErrorBoundary extends Component<{ children: ReactNode }, { error: Error | null }> {
  override state = { error: null as Error | null };
  static getDerivedStateFromError(error: Error) {
    return { error };
  }
  private readonly reset = () => this.setState({ error: null });
  override render() {
    if (!this.state.error) return this.props.children;
    return (
      <PlainGuard onReset={this.reset}>
        <Fallback onReset={this.reset} />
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
    return this.state.failed ? <PlainFallback onReset={this.props.onReset} /> : this.props.children;
  }
}

/** Shared behaviour: leaving the failed route clears the error (browser back works too). */
function useFallbackActions(onReset: () => void) {
  const { go } = useNav();
  const [location] = useLocation();
  const failedAt = useRef(location);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    if (location !== failedAt.current) onReset();
  }, [location, onReset]);

  const toToday = () => {
    if (location === paths.today) onReset();
    else go(paths.today, { replace: true });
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
  return { toToday, download };
}

function Fallback({ onReset }: FallbackProps) {
  const { toToday, download } = useFallbackActions(onReset);
  const copy = vi.status.errorBoundary;
  return (
    <div className={styles.frame}>
      <Screen title={copy.title} focusTitle>
        <div className={styles.actions}>
          <Button onClick={toToday}>{copy.backToToday}</Button>
          <Button variant="secondary" block onClick={() => void download()}>
            {copy.downloadRaw}
          </Button>
        </div>
      </Screen>
    </div>
  );
}

function PlainFallback({ onReset }: FallbackProps) {
  const { toToday, download } = useFallbackActions(onReset);
  const copy = vi.status.errorBoundary;
  return (
    <div className={styles.frame}>
      <h1 className={styles.title}>{copy.title}</h1>
      <div className={styles.actions}>
        <button type="button" className={styles.primary} onClick={toToday}>
          {copy.backToToday}
        </button>
        <button type="button" className={styles.secondary} onClick={() => void download()}>
          {copy.downloadRaw}
        </button>
      </div>
    </div>
  );
}
