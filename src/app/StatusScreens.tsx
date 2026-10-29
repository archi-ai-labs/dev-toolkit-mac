import { useRef, useState, type ChangeEvent } from 'react';
import { MAX_BACKUP_BYTES } from '../config';
import { formatDateNumeric } from '../copy/format';
import { vi } from '../copy/vi';
import { toDateKey } from '../domain/time';
import type { AppData } from '../domain/types';
import { backupSummary, parseBackup } from '../domain/validation';
import { readFileText, reloadPage } from '../platform/device';
import { useAppStore } from '../store/appStore';
import { downloadRaw, replaceAll, retryLoad, startFresh, useReadOnlyReason } from '../store/persistence';
import { showToast, useUIStore } from '../store/uiStore';
import { Button } from '../ui/Button';
import { Screen } from '../ui/Layout';
import { Dialog } from '../ui/Overlay';
import { paths, useNav } from './routes';
import styles from './StatusScreens.module.css';

// These screens replace the whole UI (no AppShell), so they bring their own phone column.

/** Centered Phụ-size line shown when hydrate takes longer than 1000 ms. */
export function LoadingLine(props: { text: string }) {
  return (
    <div className={styles.loading}>
      <p className={styles.loadingText} role="status">
        {props.text}
      </p>
    </div>
  );
}

type Restore =
  | { kind: 'idle' }
  | { kind: 'preview'; data: AppData; exportedAt: string }
  | { kind: 'error'; message: string };

/** status 'recovery': SPEC §4 "Full-screen states". The import route cannot render while this
 *  screen is up, so "Khôi phục từ tệp" restores in place: pick, preview, confirm. When storage
 *  could not be read at all (no corrupt value is held), "Thử lại" comes first: the data is most
 *  likely intact and only needs another attempt. "Bắt đầu lại" asks first, as the wipe does: it
 *  replaces the only copy of the data the user can still download from here. */
export function RecoveryScreen() {
  const copy = vi.status.recovery;
  const { go } = useNav();
  const unreadable = useAppStore((s) => s.corruptRaw === undefined);
  const fileInput = useRef<HTMLInputElement>(null);
  const [restore, setRestore] = useState<Restore>({ kind: 'idle' });
  const [note, setNote] = useState<string | null>(null);
  const [failure, setFailure] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [askStartOver, setAskStartOver] = useState(false);

  const pickFile = () => fileInput.current?.click();

  const onFile = async (e: ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = ''; // picking the same file again still fires change
    if (!file) return;
    setNote(null);
    setFailure(null);
    let text: string;
    try {
      text = await readFileText(file, MAX_BACKUP_BYTES);
    } catch {
      setRestore({ kind: 'error', message: vi.status.restore.invalid });
      return;
    }
    let parsed: ReturnType<typeof parseBackup>;
    try {
      parsed = parseBackup(text);
    } catch {
      parsed = { ok: false, reason: 'invalid' };
    }
    if (parsed.ok) setRestore({ kind: 'preview', data: parsed.data, exportedAt: parsed.exportedAt });
    else setRestore({ kind: 'error', message: parsed.reason === 'newer' ? vi.status.restore.newer : vi.status.restore.invalid });
  };

  const confirmRestore = async (data: AppData) => {
    if (busy) return;
    setBusy(true);
    try {
      await replaceAll(data);
      showToast({ text: vi.status.restore.done });
      go(paths.today, { replace: true });
    } catch {
      setRestore({ kind: 'error', message: vi.status.restore.failed });
      setBusy(false);
    }
  };

  const onDownload = async () => {
    setNote(null);
    if (!(await downloadRaw())) setNote(copy.nothingToDownload);
  };

  const onRetry = async () => {
    if (busy) return;
    setBusy(true);
    setNote(null);
    setFailure(null);
    try {
      await retryLoad();
    } catch {
      // Reported below like any other attempt that leaves the screen up.
    }
    // When storage answered, this screen is gone; otherwise say that the attempt was made.
    if (useAppStore.getState().status === 'recovery') setNote(copy.retryFailed);
    setBusy(false);
  };

  const onStartFresh = async () => {
    if (busy) return;
    setBusy(true);
    setFailure(null);
    try {
      await startFresh();
      // Storage may have held a healthy document after all; the route guard then lands on Ngày.
      go(paths.onboarding.welcome, { replace: true });
    } catch {
      setFailure(copy.startFreshFailed);
      setBusy(false);
    }
  };

  return (
    <div className={styles.frame}>
      <Screen title={copy.title} focusTitle>
        <p className={styles.body}>{copy.body}</p>
        <input ref={fileInput} type="file" accept="application/json,.json" hidden onChange={(e) => void onFile(e)} />

        {restore.kind === 'preview' ? (
          <div className={styles.actions}>
            <p className={styles.body} role="status">
              {previewLine(restore.data, restore.exportedAt)}
            </p>
            <Button onClick={() => void confirmRestore(restore.data)} aria-busy={busy || undefined}>
              {vi.status.restore.confirm}
            </Button>
            <Button variant="text" onClick={() => setRestore({ kind: 'idle' })}>
              {vi.status.restore.cancel}
            </Button>
          </div>
        ) : (
          <div className={styles.actions}>
            {restore.kind === 'error' && (
              <p className={styles.message} role="alert">
                {restore.message}
              </p>
            )}
            {failure && (
              <p className={styles.message} role="alert">
                {failure}
              </p>
            )}
            {note && (
              <p className={styles.message} role="status">
                {note}
              </p>
            )}
            {unreadable && (
              <Button onClick={() => void onRetry()} aria-busy={busy || undefined}>
                {copy.retry}
              </Button>
            )}
            <Button variant={unreadable ? 'secondary' : 'primary'} block onClick={() => void onDownload()}>
              {copy.downloadRaw}
            </Button>
            <Button variant="secondary" block onClick={pickFile}>
              {restore.kind === 'error' ? vi.status.restore.chooseOther : copy.importBackup}
            </Button>
            <Button variant="text" onClick={() => setAskStartOver(true)} aria-busy={busy || undefined}>
              {copy.startFresh}
            </Button>
          </div>
        )}
        <Dialog
          open={askStartOver}
          title={copy.startOver.title}
          body={copy.startOver.body}
          onClose={() => setAskStartOver(false)}
          actions={[
            {
              label: copy.startFresh,
              onClick: () => {
                // Closed first, so a refusal is reported on the screen rather than behind the dialog.
                setAskStartOver(false);
                void onStartFresh();
              },
            },
            { label: vi.common.cancel, onClick: () => setAskStartOver(false) },
          ]}
        />
      </Screen>
    </div>
  );
}

function previewLine(data: AppData, exportedAt: string): string {
  const { entries, habits, done } = backupSummary(data);
  const when = new Date(exportedAt);
  const date = Number.isNaN(when.getTime()) ? '' : formatDateNumeric(toDateKey(when));
  return vi.status.restore.preview(date, entries, habits, done);
}

/** status 'readOnly': "Đã có phiên bản mới của ứng dụng. Tải lại để tiếp tục." with `Tải lại`, or,
 *  when another tab moved this localStorage session's data into IndexedDB, the moved title. A
 *  waiting service worker is activated first, so the reload lands on the new version. */
export function ReadOnlyScreen() {
  const updateReady = useUIStore((s) => s.updateReady);
  const reason = useReadOnlyReason();
  return (
    <div className={styles.frame}>
      <Screen title={reason === 'moved' ? vi.status.readOnly.moved : vi.status.readOnly.title} focusTitle>
        <div className={styles.actions}>
          <Button onClick={() => (updateReady ? updateReady() : reloadPage())}>{vi.status.readOnly.reload}</Button>
        </div>
      </Screen>
    </div>
  );
}
