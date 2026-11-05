import { useEffect } from 'react';
import { vi } from '../copy/vi';
import { useAppStore } from '../store/appStore';
import { exportBackup } from '../store/persistence';
import { showToast, useUIStore } from '../store/uiStore';

/** "Sao lưu ra tệp" from the storage warning, the save-error toast and the backup reminder. From the demo
 *  the file holds the real data (exportBackup never saves the sample), and the toast says so. */
export function backup(demo: boolean): void {
  exportBackup().then(
    (result) => {
      if (result !== 'cancelled') showToast({ text: demo ? vi.today.exportDoneDemo : vi.today.exportDone });
    },
    // The warning or reminder stays in place, so the user can simply try again.
    () => showToast({ text: vi.today.exportFailed, tone: 'error' }),
  );
}

/** A save that fails is said on whatever screen is open (AppShell), as a toast with "Sao lưu ra tệp";
 *  it waits for a toast with actions (a Hoàn tác) to go first. Ngày also keeps its storage warning. */
export function useSaveErrorNotice(): void {
  const saveState = useAppStore((s) => s.saveState);
  const demo = useAppStore((s) => s.profile) === 'demo';
  useEffect(() => {
    if (saveState !== 'error') return;
    const notice = () => {
      if (useAppStore.getState().saveState !== 'error') return;
      showToast({
        text: demo ? `${vi.today.storageSaveError} ${vi.today.storageDemoHint}` : vi.today.storageSaveError,
        tone: 'error',
        actions: [{ label: vi.today.exportBackup, onClick: () => backup(demo) }],
      });
    };
    if (!useUIStore.getState().toast?.actions?.length) {
      notice();
      return;
    }
    const unsub = useUIStore.subscribe((st) => {
      if (st.toast?.actions?.length) return;
      unsub();
      notice();
    });
    return unsub;
  }, [saveState, demo]);
}
