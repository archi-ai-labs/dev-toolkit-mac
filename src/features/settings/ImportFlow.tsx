import { useEffect, useRef, useState, type ChangeEvent } from 'react';
import { paths, useNav } from '../../app/routes';
import { MAX_BACKUP_BYTES } from '../../config';
import { formatDateNumeric } from '../../copy/format';
import { vi } from '../../copy/vi';
import { completeOnboarding } from '../../domain/commands';
import { toDateKey } from '../../domain/time';
import type { AppData, ISODateTime } from '../../domain/types';
import { backupSummary, parseBackup } from '../../domain/validation';
import { readFileText } from '../../platform/device';
import { apply, useAppStore } from '../../store/appStore';
import { replaceAll } from '../../store/persistence';
import { showToast } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { Screen, StepHeader } from '../../ui/Layout';
import s from './ImportFlow.module.css';

const t = vi.settings.import;

type Step =
  | { kind: 'pick' }
  | { kind: 'error'; message: string }
  | { kind: 'preview'; data: AppData; exportedAt: ISODateTime };

/** Anything the user made: the bookends alone already count, since O1 creates them. */
function hasCurrentData(data: AppData): boolean {
  return (
    Object.keys(data.entries).length > 0 ||
    Object.keys(data.identities).length > 0 ||
    Object.keys(data.habits).length > 0 ||
    Object.keys(data.checkIns).length > 0
  );
}

function previewLine(data: AppData, exportedAt: ISODateTime): string {
  const { entries, habits, done } = backupSummary(data);
  return t.preview(formatDateNumeric(toDateKey(new Date(exportedAt))), entries, habits, done);
}

async function readBackup(file: File): Promise<Step> {
  let text: string;
  try {
    // A file far larger than any backup is refused unread, as a file that is not a backup.
    text = await readFileText(file, MAX_BACKUP_BYTES);
  } catch {
    return { kind: 'error', message: t.invalid };
  }
  let parsed: ReturnType<typeof parseBackup>;
  try {
    parsed = parseBackup(text);
  } catch {
    // parseBackup maps every known shape problem; anything else is still not a usable backup.
    return { kind: 'error', message: t.invalid };
  }
  if (parsed.ok) return { kind: 'preview', data: parsed.data, exportedAt: parsed.exportedAt };
  return { kind: 'error', message: parsed.reason === 'newer' ? t.newer : t.invalid };
}

/** T3a Khôi phục từ tệp (#/settings/import); onboarding mode when progress.onboardingStep !== 'done'.
 *  SPEC §4 T3a. Import replaces the document (a 'preimport' snapshot is kept); it never merges. */
export function ImportFlow() {
  const nav = useNav();
  // Fixed on entry: the imported document brings its own onboarding step.
  const [fromOnboarding] = useState(() => useAppStore.getState().data.progress.onboardingStep !== 'done');
  // From the demo, a restore replaces the real data (not the sample) and leaves the demo.
  const demo = useAppStore((st) => st.profile === 'demo');
  const replacesData = useAppStore((st) => st.profile === 'demo' || hasCurrentData(st.data));
  const [step, setStep] = useState<Step>({ kind: 'pick' });
  const [busy, setBusy] = useState(false);
  const fileInput = useRef<HTMLInputElement>(null);
  const actions = useRef<HTMLDivElement>(null);
  const preview = useRef<HTMLDivElement>(null);
  const reading = useRef(false);
  const shownKind = useRef(step.kind);

  // Moving between pick and preview replaces the control that had focus: the preview takes it,
  // and "Hủy" hands it back to the file button. On entry the title keeps it; an error is an alert.
  useEffect(() => {
    if (shownKind.current === step.kind) return;
    shownKind.current = step.kind;
    if (step.kind === 'preview') preview.current?.focus();
    else if (step.kind === 'pick') actions.current?.querySelector('button')?.focus();
  }, [step.kind]);

  const pickFile = () => fileInput.current?.click();

  const onFile = async (e: ChangeEvent<HTMLInputElement>) => {
    const file = e.currentTarget.files?.[0];
    e.currentTarget.value = ''; // choosing the same file again still fires change
    if (!file || reading.current) return;
    reading.current = true;
    try {
      setStep(await readBackup(file));
    } finally {
      reading.current = false;
    }
  };

  const restore = async (data: AppData) => {
    if (busy) return;
    setBusy(true);
    try {
      await replaceAll(data);
      if (fromOnboarding) apply(completeOnboarding, {});
      showToast({ text: t.done });
      nav.go(paths.today, { replace: true });
    } catch {
      setBusy(false);
      setStep({ kind: 'error', message: t.failed });
    }
  };

  const header = (
    <StepHeader onBack={() => nav.back(fromOnboarding ? paths.onboarding.welcome : paths.settings)} />
  );

  return (
    <Screen title={t.title} focusTitle header={header}>
      <p className={s.body}>{t.body}</p>
      <input
        ref={fileInput}
        type="file"
        accept="application/json,.json"
        hidden
        tabIndex={-1}
        onChange={(e) => void onFile(e)}
      />

      {step.kind === 'preview' ? (
        <div className={s.preview}>
          <div ref={preview} tabIndex={-1} className={s.previewText}>
            <p className={s.body}>{previewLine(step.data, step.exportedAt)}</p>
            {replacesData && <p className={s.note}>{demo ? t.replaceNoteDemo : t.replaceNote}</p>}
          </div>
          <div className={s.actions}>
            <Button onClick={() => void restore(step.data)} aria-busy={busy || undefined}>
              {t.confirm}
            </Button>
            <Button variant="text" onClick={() => setStep({ kind: 'pick' })}>
              {vi.common.cancel}
            </Button>
          </div>
        </div>
      ) : (
        <div ref={actions} className={s.actions}>
          {step.kind === 'error' && (
            <p className={s.error} role="alert">
              {step.message}
            </p>
          )}
          <Button onClick={pickFile}>{step.kind === 'error' ? t.chooseOther : t.choose}</Button>
        </div>
      )}
    </Screen>
  );
}
