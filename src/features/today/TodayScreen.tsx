import { useEffect, useMemo, useRef, type RefObject } from 'react';
import { depthNow, paths, useNav } from '../../app/routes';
import { formatDateLong, relativeDays } from '../../copy/format';
import { identityLine } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { dismissBackupReminder } from '../../domain/commands';
import { diffDays, logicalToday } from '../../domain/time';
import { nextUp } from '../../domain/timeline';
import type { AnchorRef, AppData, DateKey, Id, Progress } from '../../domain/types';
import { prefersReducedMotion } from '../../platform/env';
import { apply, useAppStore, type SaveState } from '../../store/appStore';
import { exportBackup, switchProfile } from '../../store/persistence';
import {
  useActiveIdentities,
  useData,
  usePendingConfirmations,
  useProgress,
  useSettings,
  useTimeline,
  useToday,
} from '../../store/selectors';
import { showToast, useUIStore } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { Banner, type BannerAction } from '../../ui/Layout';
import { Sheet } from '../../ui/Overlay';
import { HabitSheet } from '../habit/HabitSheet';
import { AnchorSuggestions } from '../onboarding/AnchorSuggestions';
import { EntrySheet } from '../scorecard/EntrySheet';
import { useStartHabit } from '../wizard/start';
import { BackfillBlock } from './BackfillBlock';
import { DraftResume } from './DraftResume';
import { useInsertionMoment } from './insertion';
import { JumpPill } from './JumpPill';
import { checkButtonOf, findHabitEl, findNowEl, scrollToFraction } from './scroll';
import { Timeline } from './Timeline';
import styles from './TodayScreen.module.css';

const BACKUP_REMINDER_DAYS = 14;
const BACKUP_REMINDER_MIN_CHECKINS = 10;
/** The row the screen opens on sits at 40% of the viewport height (SPEC §4 T1). */
const FOCUS_FRACTION = 0.4;

/** A sheet over Ngày; each is its own route, so back closes it (SPEC §3). */
export type TodaySheet = { kind: 'entry' | 'habit'; id: string } | { kind: 'suggest' };

/** T1 Ngày của bạn (#/). Also renders the sheets over itself: #/entry/:id, #/habit/:id and the empty-day
  "Gợi ý chỗ gắn" sheet (#/suggest). SPEC §4 T1, Flow C. Plays the insertion moment when
  useUIStore().insertion is set. */
export function TodayScreen(props: { sheet?: TodaySheet }) {
  const { go, back, unwind } = useNav();
  const items = useTimeline();
  const data = useData();
  const { today } = useToday();
  const settings = useSettings();
  const progress = useProgress();
  const identities = useActiveIdentities();
  const confirmations = usePendingConfirmations();
  const profile = useAppStore((s) => s.profile);
  const storageKind = useAppStore((s) => s.storageKind);
  const saveState = useAppStore((s) => s.saveState);
  const startHabit = useStartHabit();
  const demo = profile === 'demo';

  const listRef = useRef<HTMLOListElement>(null);

  const next = useMemo(() => nextUp(items), [items]);
  useInsertionMoment(listRef);
  useScrollOnOpen(listRef, today, next);
  useSaveErrorNotice(saveState, demo);

  const { sheet } = props;
  const hasHabits = Object.values(data.habits).some((h) => h.lifecycle !== 'retired');
  const unknownHabit = sheet?.kind === 'habit' && data.habits[sheet.id] === undefined;
  // The suggestions only serve an empty day; '/suggest' with habits falls back to the day itself.
  const staleSuggest = sheet?.kind === 'suggest' && hasHabits;
  useEffect(() => {
    if (unknownHabit || staleSuggest) go(paths.today, { replace: true });
  }, [unknownHabit, staleSuggest, go]);

  const showBackfill = confirmations.length > 0 && progress.backfillDismissedOn !== today;
  const backupWhen = backupReminder(data, progress, today, settings.dayStartMin, demo);

  const jumpTo = (id: Id) => {
    const row = listRef.current ? findHabitEl(listRef.current, id) : null;
    if (!row) return;
    scrollToFraction(row, FOCUS_FRACTION, !prefersReducedMotion());
    checkButtonOf(row)?.focus({ preventScroll: true });
  };

  // The backfill block is about to unmount with the button that had focus: continue at what is next today.
  const focusAfterBackfill = () => {
    const list = listRef.current;
    if (next && list && findHabitEl(list, next)) jumpTo(next);
    else list?.querySelector<HTMLElement>('button')?.focus();
  };

  // Leave '/suggest' first, so the wizard opens over Ngày: leaving the wizard then lands on the day,
  // not back on the sheet. A deep-linked '/suggest' (depth 0) has nothing to pop and is replaced.
  const startFromSuggestion = (anchor: AnchorRef) => {
    const depth = depthNow();
    if (depth > 0) {
      unwind(depth - 1, () => startHabit({ anchor }));
      return;
    }
    go(paths.today, { replace: true });
    startHabit({ anchor });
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
  const backupAction: BannerAction = { label: vi.today.exportBackup, onClick: () => backup(demo) };

  return (
    <div className={styles.screen}>
      <header className={styles.header}>
        <h1 className="visually-hidden">{vi.today.title}</h1>
        <p className={styles.date}>{formatDateLong(today)}</p>
        {identities.length > 0 ? (
          <a
            className={styles.identity}
            href={`#${paths.identities}`}
            onClick={(e) => {
              // A modified click keeps the browser's own behaviour (new tab or window).
              if (e.metaKey || e.ctrlKey || e.shiftKey || e.altKey || e.button !== 0) return;
              e.preventDefault();
              go(paths.identities);
            }}
          >
            {identityLine(identities.map((i) => i.statement))}
          </a>
        ) : null}
      </header>

      <div className={styles.blocks}>
        {storageText ? (
          <Banner text={demo ? `${storageText} ${vi.today.storageDemoHint}` : storageText} actions={[backupAction]} />
        ) : null}

        {demo ? (
          <Banner
            text={vi.today.demoBanner}
            actions={[{ label: vi.today.demoExit, onClick: () => void switchProfile('real') }]}
          />
        ) : null}

        <DraftResume />

        {showBackfill ? <BackfillBlock pending={confirmations} onLeave={focusAfterBackfill} /> : null}

        {hasHabits ? null : (
          <div className={styles.empty}>
            <p className={styles.emptyText}>{vi.today.emptyText}</p>
            <Button variant="secondary" onClick={() => go(paths.suggest)}>
              {vi.today.emptySuggest}
            </Button>
          </div>
        )}
      </div>

      <Timeline items={items} listRef={listRef} />

      <div className={styles.foot}>
        <Button variant="secondary" block onClick={() => startHabit({})}>
          {vi.today.addHabit}
        </Button>
        {backupWhen ? (
          <Banner
            text={vi.today.backupReminder(backupWhen)}
            actions={[
              backupAction,
              { label: vi.today.backupLater, onClick: () => apply(dismissBackupReminder, {}) },
            ]}
          />
        ) : null}
      </div>

      <JumpPill items={items} nextId={next} today={today} onJump={jumpTo} />

      {hasHabits ? null : (
        <Sheet open={sheet?.kind === 'suggest'} onClose={() => back()} title={vi.today.suggestTitle}>
          <p className={styles.lead}>{vi.today.suggestLead}</p>
          <AnchorSuggestions onPick={startFromSuggestion} />
        </Sheet>
      )}

      {sheet?.kind === 'entry' ? <EntrySheet key={sheet.id} id={sheet.id} onClose={() => back()} /> : null}
      {sheet?.kind === 'habit' && !unknownHabit ? (
        <HabitSheet key={sheet.id} id={sheet.id} onClose={() => back()} />
      ) : null}
    </div>
  );
}

/** A save that fails mid-session is announced and shown wherever the user has scrolled: the banner sits
 *  above the timeline, which the screen scrolls past on open. The toast slot is a live region.
 *  A toast with actions already up (the check-off whose save just failed, with its Hoàn tác) is not
 *  replaced: the notice waits until it is gone, and is skipped if saving has recovered by then. */
function useSaveErrorNotice(saveState: SaveState, demo: boolean) {
  useEffect(() => {
    if (saveState !== 'error') return;
    const notice = () => {
      if (useAppStore.getState().saveState !== 'error') return;
      showToast({
        text: demo ? `${vi.today.storageSaveError} ${vi.today.storageDemoHint}` : vi.today.storageSaveError,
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

/** "Sao lưu ra tệp" from the storage banner, the save-error toast and the backup reminder. From the demo
 *  the file holds the real data (exportBackup never saves the sample), and the toast says so. */
function backup(demo: boolean) {
  exportBackup().then(
    (result) => {
      if (result !== 'cancelled') showToast({ text: demo ? vi.today.exportDoneDemo : vi.today.exportDone });
    },
    // The banner or reminder stays in place, so the user can simply try again.
    () => showToast({ text: vi.today.exportFailed }),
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

/** On open, and whenever the logical day changes: nextUp at 40% height, else the now line, else the top.
 *  Instant under reduced motion. */
function useScrollOnOpen(listRef: RefObject<HTMLOListElement | null>, today: DateKey, next: Id | undefined) {
  const scrolledFor = useRef<DateKey | null>(null);
  useEffect(() => {
    if (scrolledFor.current === today) return;
    scrolledFor.current = today;
    // The insertion moment owns the scroll right after a habit is created.
    if (useUIStore.getState().insertion) return;
    const list = listRef.current;
    if (!list) return;
    const target = (next ? findHabitEl(list, next) : null) ?? findNowEl(list);
    const smooth = !prefersReducedMotion();
    // The shell keeps the previous screen's offset for the today routes, so "the top" is explicit.
    if (target) scrollToFraction(target, FOCUS_FRACTION, smooth);
    else document.scrollingElement?.scrollTo?.({ top: 0, behavior: smooth ? 'smooth' : 'auto' });
  }, [today, next, listRef]);
}
