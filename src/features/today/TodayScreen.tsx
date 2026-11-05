import { useEffect, useMemo, useRef, useState, type RefObject } from 'react';
import { paths, useNav } from '../../app/routes';
import { formatDateLong, relativeDays } from '../../copy/format';
import { vi } from '../../copy/vi';
import { dismissBackupReminder } from '../../domain/commands';
import { own } from '../../domain/records';
import { diffDays, logicalToday } from '../../domain/time';
import { sleepEntry, wakeEntry } from '../../domain/scorecard';
import { nextUp } from '../../domain/timeline';
import type { AppData, DateKey, Id, Minute, Progress, TimelineItem } from '../../domain/types';
import { prefersReducedMotion } from '../../platform/env';
import { apply, useAppStore, type SaveState } from '../../store/appStore';
import { createDraftOf, useDraftStore } from '../../store/draftStore';
import { exportBackup } from '../../store/persistence';
import {
  useActiveIdentities,
  useData,
  usePendingConfirmations,
  useProgress,
  useSettings,
  useTimeline,
  useToday,
} from '../../store/selectors';
import { setPlanStarted, showToast, useUIStore } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { IdentityText } from '../../ui/IdentityText';
import { Banner } from '../../ui/Layout';
import { PlanSheet } from '../break/PlanSheet';
import { HabitSheet } from '../habit/HabitSheet';
import { useFirstHabitAnchors } from '../onboarding/flow';
import { ReviewOffer } from '../review/ReviewOffer';
import { EntrySheet } from '../scorecard/EntrySheet';
import { useStartHabit } from '../wizard/start';
import { DaySky } from './DaySky';
import { useInsertionMoment } from './insertion';
import { JumpPill } from './JumpPill';
import { NowChip } from './NowMarker';
import { avoidButtonOf, checkButtonOf, findEntryEl, findHabitEl, findNowEl, scrollToFraction } from './scroll';
import { Timeline } from './Timeline';
import styles from './TodayScreen.module.css';
import { awaySpan } from '../../domain/away';
import { reminderAskDue } from '../../domain/reminder';
import { backfillRows, useWhere, waitingCount, WATCH_CHIP, WATCH_NOW, WATCH_TRAY } from './waiting';
import { WaitingTray } from './WaitingTray';

const BACKUP_REMINDER_DAYS = 14;
const BACKUP_REMINDER_MIN_CHECKINS = 10;
/** The row the screen opens on sits at 40% of the viewport height (SPEC §4 T1). */
const FOCUS_FRACTION = 0.4;
/** Ends a jump's hold on the pill where `scrollend` is missing: longer than a smooth scroll down the day. */
const JUMP_HOLD_MS = 1000;

/** A sheet over Ngày; each is its own route, so back closes it (SPEC §3, §13.2). 'suggest' is the old
 *  #/suggest sheet, gone since the suggestions became marks on the day: the route only leads back to '/'. */
export type TodaySheet = { kind: 'entry' | 'habit' | 'break'; id: string } | { kind: 'suggest' };

const NO_MARKS: ReadonlySet<Id> = new Set();

/** T1 Ngày của bạn (#/). Also renders the sheets over itself: #/entry/:id, #/habit/:id and the plan
  sheet #/break/:id. SPEC §4 T1, Flow C, §13.2. With no habit yet, the entries suggested for a first
  habit carry "+ Thói quen", which starts the wizard after that entry. Plays the insertion moment when
  useUIStore().insertion is set, and focuses a just-started plan's AvoidControl when
  useUIStore().planStarted is set. The weekly review offer sits in the foot (SPEC §14.2). Moving
  around the day: "Bây giờ" beside the date, the two-part pill at the top, and Ngày's tab tapped again
  (useUIStore().todayJump) go to the now line or back to the top. */
export function TodayScreen(props: { sheet?: TodaySheet }) {
  const { go, back } = useNav();
  const items = useTimeline();
  const data = useData();
  const { today, nowMin: clockMin } = useToday();
  const settings = useSettings();
  const progress = useProgress();
  const identities = useActiveIdentities();
  const confirmations = usePendingConfirmations();
  const profile = useAppStore((s) => s.profile);
  const storageKind = useAppStore((s) => s.storageKind);
  const saveState = useAppStore((s) => s.saveState);
  const createDraft = useDraftStore(createDraftOf);
  const startHabit = useStartHabit();
  const { top } = useFirstHabitAnchors();
  const demo = profile === 'demo';

  const listRef = useRef<HTMLOListElement>(null);
  const hintRef = useRef<HTMLParagraphElement>(null);
  const addHabitRef = useRef<HTMLButtonElement>(null);
  const titleRef = useRef<HTMLHeadingElement>(null);
  const trayRef = useRef<HTMLDivElement>(null);
  const chipRef = useRef<HTMLButtonElement>(null);

  const hasHabits = Object.values(data.habits).some((h) => h.lifecycle !== 'retired');
  const marked = useMemo(
    () => (hasHabits ? NO_MARKS : new Set(top.filter((c) => c.ref.type === 'entry').map((c) => c.ref.id))),
    [hasHabits, top],
  );
  const next = useMemo(() => nextUp(items), [items]);
  const { sheet } = props;
  // The suggestion sheet is gone (the day carries the marks now); an old '/suggest' link lands on the day.
  const staleSuggest = sheet?.kind === 'suggest';
  useInsertionMoment(listRef);
  useScrollOnOpen(
    listRef,
    hintRef,
    today,
    hasHabits ? next : firstMark(items, marked),
    !hasHabits,
    sheet !== undefined && !staleSuggest,
  );
  usePlanStartedFocus(listRef, sheet !== undefined);
  useSaveErrorNotice(saveState, demo);

  const unknownHabit = sheet?.kind === 'habit' && own(data.habits, sheet.id) === undefined;
  const unknownPlan = sheet?.kind === 'break' && own(data.breakPlans, sheet.id) === undefined;
  useEffect(() => {
    if (unknownHabit || unknownPlan || staleSuggest) go(paths.today, { replace: true });
  }, [unknownHabit, unknownPlan, staleSuggest, go]);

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
  const nowMin = useMemo(() => nowLineMin(items), [items]);

  const jumpTo = (id: Id) => {
    const row = listRef.current ? findHabitEl(listRef.current, id) : null;
    if (!row) return;
    scrollToFraction(row, FOCUS_FRACTION, !prefersReducedMotion());
    checkButtonOf(row)?.focus({ preventScroll: true });
  };

  // The plan sheet can rebuild the row it was opened from while it is open (Kết thúc swaps in the
  // plain row, Để sau takes the Line Q button away): focus returns to that row, at its AvoidControl
  // while the plan is live, else at its label.
  const rowFocus = (entryId: Id) => {
    const row = listRef.current ? findEntryEl(listRef.current, entryId) : null;
    return row ? (avoidButtonOf(row) ?? row.querySelector<HTMLElement>('button')) : null;
  };

  // A card of the tray is about to unmount with the button that had focus. Where focus goes next runs
  // once the card has gone, so a scroll is measured without it: everything below moves up by its
  // height, and scroll anchoring does not make up for that at the top of the page (nor in Safari).
  const afterCard = useRef<(() => void) | null>(null);
  useEffect(() => {
    const then = afterCard.current;
    afterCard.current = null;
    then?.();
  });
  // The backfill card: continue at what is next today.
  const focusAfterBackfill = () => {
    afterCard.current = () => {
      const list = listRef.current;
      if (next && list && findHabitEl(list, next)) jumpTo(next);
      else list?.querySelector<HTMLElement>('button')?.focus();
    };
  };
  // "Ghi từng ngày": the per-day card takes the away card's place, and focus goes to its first answer
  // without scrolling the day.
  const focusBackfillCard = () => {
    afterCard.current = () => trayRef.current?.querySelector<HTMLElement>('[data-backfill] [role="group"] button')?.focus({ preventScroll: true });
  };
  // The draft card, discarded from its dialog: the title, just above where the card was.
  const focusAfterDraft = () => {
    afterCard.current = () => titleRef.current?.focus({ preventScroll: true });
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

  const waiting = waitingCount({
    storage: storageText !== undefined,
    away: away !== null,
    backfillRows: backfill.length,
    reminder: askReminder,
    draft: draft !== null,
  });
  const trayShown = waiting > 0 || demo;
  const trayWhere = useWhere(trayRef, trayShown, WATCH_TRAY);
  const nowWhere = useWhere(listRef, items, WATCH_NOW);
  const chipWhere = useWhere(chipRef, nowMin !== undefined, WATCH_CHIP);
  const [jumping, setJumping] = useJumping();

  const jumpToNow = () => {
    const line = listRef.current ? findNowEl(listRef.current) : null;
    if (!line) return;
    const smooth = !prefersReducedMotion();
    scrollToFraction(line, FOCUS_FRACTION, smooth);
    line.focus({ preventScroll: true });
    setJumping(smooth);
  };
  const jumpToTop = () => {
    const smooth = !prefersReducedMotion();
    document.scrollingElement?.scrollTo?.({ top: 0, behavior: smooth ? 'smooth' : 'auto' });
    titleRef.current?.focus({ preventScroll: true });
    setJumping(smooth);
  };
  // Ngày's tab tapped again: to the now line while it is out of view, else to the top, so taps go back
  // and forth. Only requests made after mount count; an older count is not a tap on this screen.
  const todayJump = useUIStore((s) => s.todayJump);
  const seenJump = useRef(todayJump);
  useEffect(() => {
    if (todayJump === seenJump.current) return;
    seenJump.current = todayJump;
    if (nowMin !== undefined && nowWhere !== 'in') jumpToNow();
    else jumpToTop();
  });

  return (
    <div className={styles.screen}>
      <DaySky
        wake={wakeEntry(data.entries)?.timeMin}
        sleep={sleepEntry(data.entries)?.timeMin}
        motion={settings.skyMotion}
        version={items}
      />
      <header className={styles.header}>
        {/* Focused after a jump to the top, or once the draft card is discarded, so a screen reader
            starts from the title. */}
        <h1 ref={titleRef} tabIndex={-1} className="visually-hidden">
          {vi.today.title}
        </h1>
        <div className={styles.dateRow}>
          <p className={styles.date}>{formatDateLong(today)}</p>
          {nowMin !== undefined ? <NowChip ref={chipRef} nowMin={nowMin} direction="down" onClick={jumpToNow} /> : null}
        </div>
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
            <IdentityText statements={identities.map((i) => i.statement)} />
          </a>
        ) : null}
      </header>

      <WaitingTray
        ref={trayRef}
        storage={
          storageText ? { text: demo ? `${storageText} ${vi.today.storageDemoHint}` : storageText, onBackup } : undefined
        }
        away={away ? { span: away, onLeave: focusAfterBackfill, onOneByOne: focusBackfillCard } : undefined}
        backfill={backfill.length > 0 ? { pending: backfill, onLeave: focusAfterBackfill } : undefined}
        reminder={askReminder ? { onLeave: focusAfterBackfill } : undefined}
        draft={draft}
        onDraftLeave={focusAfterDraft}
        demo={demo}
      />

      {/* Not in the tray: nothing waits there yet. Focused on open (useScrollOnOpen), so a screen reader
          starts here and not at the first mark. */}
      {hasHabits ? null : (
        <p ref={hintRef} tabIndex={-1} className={styles.emptyText}>
          {marked.size > 0 ? vi.today.emptyText : vi.today.emptyTextNoMarks}
        </p>
      )}

      <Timeline
        items={items}
        listRef={listRef}
        marked={marked}
        onMark={(id) => startHabit({ anchor: { type: 'entry', id } })}
      />

      <div className={styles.foot}>
        <Button ref={addHabitRef} variant="secondary" block onClick={() => startHabit({})}>
          {vi.today.addHabit}
        </Button>
        {/* In the foot, not in the tray: the screen opens scrolled to the next habit or the now line, far
            below the tray at the hour the offer is for. "Để sau" unmounts the offer with the button
            that had focus. */}
        <ReviewOffer nowMin={clockMin} onLater={() => addHabitRef.current?.focus()} />
        {backupWhen ? (
          <Banner
            text={vi.today.backupReminder(backupWhen)}
            actions={[
              { label: vi.today.exportBackup, onClick: onBackup },
              { label: vi.today.backupLater, onClick: () => apply(dismissBackupReminder, {}) },
            ]}
          />
        ) : null}
      </div>

      <JumpPill
        waiting={waiting}
        nowMin={nowMin}
        tray={trayWhere}
        now={nowWhere}
        chip={chipWhere}
        jumping={jumping}
        onUp={jumpToTop}
        onNow={jumpToNow}
      />

      {sheet?.kind === 'entry' ? <EntrySheet key={sheet.id} id={sheet.id} onClose={() => back()} /> : null}
      {sheet?.kind === 'habit' && !unknownHabit ? (
        <HabitSheet key={sheet.id} id={sheet.id} onClose={() => back()} />
      ) : null}
      {sheet?.kind === 'break' && !unknownPlan ? (
        <PlanSheet key={sheet.id} id={sheet.id} onClose={() => back()} returnFocus={rowFocus} />
      ) : null}
    </div>
  );
}

/** Whether a jump the screen started is still scrolling, for the pill's "Bây giờ" (quickNav); set it
 *  to whether the jump scrolls smoothly, as an instant one holds nothing. The hold ends with the
 *  scroll (`scrollend`, which also comes when the user takes the scroll over), else after JUMP_HOLD_MS. */
function useJumping() {
  const [jumping, setJumping] = useState(false);
  useEffect(() => {
    if (!jumping) return;
    const end = () => setJumping(false);
    window.addEventListener('scrollend', end, { once: true });
    const timer = setTimeout(end, JUMP_HOLD_MS);
    return () => {
      window.removeEventListener('scrollend', end);
      clearTimeout(timer);
    };
  }, [jumping]);
  return [jumping, setJumping] as const;
}

/** A save that fails mid-session is announced and shown wherever the user has scrolled: the warning sits
 *  in the tray above the timeline, which the screen scrolls past on open. The toast slot is a live region.
 *  A toast with actions already up (the check-off whose save just failed, with its Hoàn tác) is not
 *  replaced: the notice waits until it is gone, and is skipped if saving has recovered by then. */
function useSaveErrorNotice(saveState: SaveState, demo: boolean) {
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

/** "Sao lưu ra tệp" from the storage warning, the save-error toast and the backup reminder. From the demo
 *  the file holds the real data (exportBackup never saves the sample), and the toast says so. */
function backup(demo: boolean) {
  exportBackup().then(
    (result) => {
      if (result !== 'cancelled') showToast({ text: demo ? vi.today.exportDoneDemo : vi.today.exportDone });
    },
    // The warning or reminder stays in place, so the user can simply try again.
    () => showToast({ text: vi.today.exportFailed, tone: 'error' }),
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

/** The minute on the now line, when the day has one (§8.8 rule 4). */
function nowLineMin(items: readonly TimelineItem[]): Minute | undefined {
  for (const it of items) if (it.kind === 'now') return it.nowMin;
  return undefined;
}

/** The first entry in day order that carries "+ Thói quen". */
function firstMark(items: readonly TimelineItem[], marked: ReadonlySet<Id>): Id | undefined {
  for (const it of items) if (it.kind === 'entry' && marked.has(it.entry.id)) return it.entry.id;
  return undefined;
}

/** On open, and whenever the logical day changes. With habits: nextUp (`target`) at 40% height, else
 *  the now line, else the top. With no habit yet (`firstDay`): the first marked entry (`target`) at 40%
 *  height, else the top, never the now line (at 13:00 it would hide the morning, where the marks
 *  usually are); then the short line above the day takes focus, unless a sheet is open over it.
 *  Instant under reduced motion. */
function useScrollOnOpen(
  listRef: RefObject<HTMLOListElement | null>,
  hintRef: RefObject<HTMLElement | null>,
  today: DateKey,
  target: Id | undefined,
  firstDay: boolean,
  sheetOpen: boolean,
) {
  const scrolledFor = useRef<DateKey | null>(null);
  useEffect(() => {
    if (scrolledFor.current === today) return;
    scrolledFor.current = today;
    // The insertion moment owns the scroll right after a habit is created, and the plan-start focus
    // right after a break plan is created.
    const ui = useUIStore.getState();
    if (ui.insertion || ui.planStarted) return;
    const list = listRef.current;
    if (!list) return;
    const row = target ? (firstDay ? findEntryEl(list, target) : findHabitEl(list, target)) : null;
    const el = row ?? (firstDay ? null : findNowEl(list));
    const smooth = !prefersReducedMotion();
    // The shell keeps the previous screen's offset for the today routes, so "the top" is explicit.
    if (el) scrollToFraction(el, FOCUS_FRACTION, smooth);
    else document.scrollingElement?.scrollTo?.({ top: 0, behavior: smooth ? 'smooth' : 'auto' });
    if (firstDay && !sheetOpen) hintRef.current?.focus({ preventScroll: true });
  }, [today, target, firstDay, sheetOpen, listRef, hintRef]);
}

/** Right after "Bắt đầu bớt" (SPEC §13.2 History): once the day is showing with no sheet over it, the
 *  plan's row scrolls to 40% height and its AvoidControl takes focus, then the target is cleared. It
 *  waits while a sheet is open, because the wizard unwinds through the entry sheet it was opened from,
 *  and that sheet hands focus back to its opener as it closes. */
function usePlanStartedFocus(listRef: RefObject<HTMLOListElement | null>, sheetOpen: boolean) {
  const planStarted = useUIStore((s) => s.planStarted);
  useEffect(() => {
    if (!planStarted || sheetOpen) return;
    const list = listRef.current;
    const row = list ? findEntryEl(list, planStarted.entryId) : null;
    // Cleared whatever happens, so a missing row never leaves the target dangling.
    setPlanStarted(null);
    if (!row) return;
    scrollToFraction(row, FOCUS_FRACTION, !prefersReducedMotion());
    avoidButtonOf(row)?.focus({ preventScroll: true });
  }, [planStarted, sheetOpen, listRef]);
}
