import { useEffect, useMemo, useRef } from 'react';
import { backup } from '../../app/saveErrorNotice';
import { relativeDays } from '../../copy/format';
import { vi } from '../../copy/vi';
import { awaySpan } from '../../domain/away';
import { dismissBackupReminder } from '../../domain/commands';
import { reminderAskDue } from '../../domain/reminder';
import { diffDays, logicalToday } from '../../domain/time';
import type { AppData, DateKey, Minute, Progress } from '../../domain/types';
import { apply, useAppStore } from '../../store/appStore';
import { createDraftOf, useDraftStore } from '../../store/draftStore';
import { useData, usePendingConfirmations, useProgress, useSettings, useToday } from '../../store/selectors';
import { Banner } from '../../ui/Layout';
import { ReviewOffer } from '../review/ReviewOffer';
import { backfillRows } from './waiting';
import { WaitingTray } from './WaitingTray';

const BACKUP_REMINDER_DAYS = 14;
const BACKUP_REMINDER_MIN_CHECKINS = 10;

/** Everything that waits for an answer, on Hôm nay and beside Cả ngày: the tray (storage, unlogged days, the
 *  reminder, a draft, the demo), the weekly review offer and the backup reminder. Nothing when nothing waits. An
 *  answer takes its card away with the button that had focus, so each callback says where focus goes. */
export function WaitingCards(props: {
  /** Hôm nay splits them round its list: 'first' is about the habits and the data (storage, unlogged days, a draft,
   *  the demo), 'last' can wait (the reminder, the review, the backup). Both when left out. */
  part?: 'first' | 'last';
  nowMin: Minute;
  /** After the unlogged days or the reminder card. */
  onAnswered: () => void;
  onDraftLeave: () => void;
  onReviewLater: () => void;
}) {
  const data = useData();
  const { today } = useToday();
  const settings = useSettings();
  const progress = useProgress();
  const confirmations = usePendingConfirmations();
  const demo = useAppStore((s) => s.profile) === 'demo';
  const storageKind = useAppStore((s) => s.storageKind);
  const saveState = useAppStore((s) => s.saveState);
  const createDraft = useDraftStore(createDraftOf);
  const trayRef = useRef<HTMLDivElement>(null);

  const backfillHidden = progress.backfillDismissedOn === today;
  // Three or more silent days ask once for the whole stretch, unless "Ghi từng ngày" chose the
  // per-day card for today.
  const away = useMemo(
    () => (backfillHidden || progress.awayDeclinedOn === today ? null : awaySpan(data, today)),
    [backfillHidden, progress.awayDeclinedOn, data, today],
  );
  const backfill = backfillHidden || away ? [] : backfillRows(confirmations, data.habits);
  const askReminder = reminderAskDue(data, today, demo);
  const backupWhen = backupReminder(data, progress, today, settings.dayStartMin, demo);
  const draft = createDraft?.mode === 'create' ? createDraft : null;

  // Where focus goes runs once the card has gone, so a scroll is measured without it: everything below moves up
  // by its height, and scroll anchoring does not make up for that at the top of the page (nor in Safari).
  const afterCard = useRef<(() => void) | null>(null);
  useEffect(() => {
    const then = afterCard.current;
    afterCard.current = null;
    then?.();
  });
  const answered = () => {
    afterCard.current = props.onAnswered;
  };
  // "Ghi từng ngày": the per-day card takes the away card's place, and focus goes to its first answer
  // without scrolling the day.
  const focusBackfillCard = () => {
    afterCard.current = () => trayRef.current?.querySelector<HTMLElement>('[data-backfill] [role="group"] button')?.focus({ preventScroll: true });
  };

  const storageText =
    storageKind === 'memory'
      ? vi.today.storageMemory
      : saveState === 'error'
        ? vi.today.storageSaveError
        : storageKind === 'localstorage'
          ? vi.today.storageLocal
          : undefined;
  // In the demo too: exportBackup saves the real document, never the sample (the hint says so).
  const onBackup = () => backup(demo);

  const first = props.part !== 'last';
  const last = props.part !== 'first';
  return (
    <>
      <WaitingTray
        ref={trayRef}
        storage={
          first && storageText ? { text: demo ? `${storageText} ${vi.today.storageDemoHint}` : storageText, onBackup } : undefined
        }
        away={first && away ? { span: away, onLeave: answered, onOneByOne: focusBackfillCard } : undefined}
        backfill={first && backfill.length > 0 ? { pending: backfill, onLeave: answered } : undefined}
        reminder={last && askReminder ? { onLeave: answered } : undefined}
        draft={first ? draft : null}
        onDraftLeave={() => {
          afterCard.current = props.onDraftLeave;
        }}
        demo={first && demo}
      />
      {last ? <ReviewOffer nowMin={props.nowMin} onLater={props.onReviewLater} /> : null}
      {last && backupWhen ? (
        <Banner
          text={vi.today.backupReminder(backupWhen)}
          actions={[
            { label: vi.today.exportBackup, onClick: onBackup },
            { label: vi.today.backupLater, onClick: () => apply(dismissBackupReminder, {}) },
          ]}
        />
      ) : null}
    </>
  );
}

/** The "Lần sao lưu gần nhất" wording when the backup reminder row should show, else undefined:
 *  last export more than 14 days ago (or never), at least 10 check-ins, not dismissed today. */
function backupReminder(
  data: AppData,
  progress: Progress,
  today: DateKey,
  dayStartMin: number,
  demo: boolean,
): string | undefined {
  // Demo data is rebuilt on demand; reminding to back it up would only be noise.
  if (demo || progress.backupReminderDismissedOn === today) return undefined;
  if (Object.keys(data.checkIns).length < BACKUP_REMINDER_MIN_CHECKINS) return undefined;
  const exportedAt = progress.lastExportAt ? new Date(progress.lastExportAt) : undefined;
  if (!exportedAt || Number.isNaN(exportedAt.getTime())) return vi.today.backupNever;
  const days = diffDays(today, logicalToday(exportedAt, dayStartMin));
  return days > BACKUP_REMINDER_DAYS ? relativeDays(days) : undefined;
}
