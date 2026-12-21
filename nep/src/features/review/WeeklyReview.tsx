import { useEffect, useLayoutEffect, useRef, useState, type MouseEvent, type ReactNode, type RefObject } from 'react';
import { navState, paths, useNav } from '../../app/routes';
import { formatDayMonth } from '../../copy/format';
import { vi } from '../../copy/vi';
import { dismissWeeklyReview, recordWeeklyReview } from '../../domain/commands';
import { reviewWeek, weekRange } from '../../domain/review';
import type { DateKey } from '../../domain/types';
import { apply, useAppStore } from '../../store/appStore';
import { useData, useToday, useWeekSummary } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { Screen, StepHeader } from '../../ui/Layout';
import { attempt } from '../habit/actions';
import { useFocusWhenLost } from '../habit/useFocusWhenLost';
import { AppLink } from '../identities/AppLink';
import { BackfillBlock } from '../today/BackfillBlock';
import { DayBlock, RERUN_RETURN } from './DayBlock';
import { isWeekKey, reviewWeekGuard } from './guards';
import { IdentityWeek } from './IdentityWeek';
import { NotesFields } from './NotesFields';
import { PlanWeekRows } from './PlanWeekRows';
import { findReturn, readReturn, returnAttr, scrollOffset, scrollToOffset, type ReviewReturn } from './returnTo';
import styles from './review.module.css';

const r = vi.review;
const WHY_RETURN = 'why';

/** R1 Nhìn lại tuần (#/review/:week), full screen (SPEC §14.4 R1). `week` is the raw route part:
 *  the mount-time guard (guards.reviewWeekGuard) checks it once and replaces to Bản thân when it is
 *  not a Monday DateKey or the week cannot open. Full mode when week === reviewWeek(today) at open,
 *  notes mode for a past saved week with a note. A new :week is another review, so everything starts
 *  again for it. */
export function WeeklyReview({ week }: { week: string }) {
  return <ReviewRoute key={week} week={week} />;
}

function ReviewRoute({ week }: { week: string }) {
  const { go } = useNav();
  const data = useData();
  const { today } = useToday();
  // Both are fixed when R1 opens: saving the review, or the logical day rolling over while R1 is open,
  // must neither redirect it nor turn it into the other mode under the user's finger.
  const [open] = useState(() => {
    const redirect = reviewWeekGuard(data, week, today);
    return { redirect, full: redirect === null && week === reviewWeek(today) };
  });
  useEffect(() => {
    if (open.redirect !== null) go(open.redirect, { replace: true });
  }, [open, go]);

  if (open.redirect !== null || !isWeekKey(week)) return null;
  return open.full ? <FullReview week={week} /> : <NotesReview week={week} />;
}

/** Full mode: last week's "next" note, the week's unanswered days, then Tuần qua, Đang bớt and Ngày
 *  bình thường from the week summary, then the notes. */
function FullReview({ week }: { week: DateKey }) {
  const titleRef = useRef<HTMLHeadingElement>(null);
  const bodyRef = useRef<HTMLDivElement>(null);
  const frame = useReviewFrame(week, true, titleRef, bodyRef);
  const summary = useWeekSummary(week);
  const afterBackfill = useRef<HTMLDivElement>(null);
  const hasPending = summary.pending.length > 0;
  // Answering the last unanswered day removes the block with the focused button in it.
  const focusAfterBackfill = useFocusWhenLost(
    hasPending,
    () => afterBackfill.current?.querySelector('button') ?? titleRef.current,
  );

  const day = (k: DateKey) => formatDayMonth(k);
  const lead = (
    <>
      <p>{summary.includesToday ? r.leadToday(day(summary.from)) : r.lead(day(summary.from), day(summary.to))}</p>
      {summary.lastNext ? <p className={styles.lastNext}>{r.lastNext(summary.lastNext)}</p> : null}
    </>
  );
  const nothing = summary.identities.length === 0 && summary.plans.length === 0;

  return (
    <ReviewFrame frame={frame} titleRef={titleRef} bodyRef={bodyRef} title={r.title} lead={lead}>
      {hasPending ? <BackfillBlock pending={summary.pending} showLater={false} onLeave={focusAfterBackfill} /> : null}
      <div ref={afterBackfill} className={styles.content}>
        {nothing ? <p className={styles.line}>{r.empty}</p> : null}
        {summary.identities.length > 0 ? <IdentityWeek identities={summary.identities} onOpen={frame.open} /> : null}
        {summary.plans.length > 0 ? <PlanWeekRows plans={summary.plans} onOpen={frame.open} /> : null}
        {summary.rerunDue ? <DayBlock lastRun={summary.lastRun} onStart={frame.startRerun} /> : null}
        <NotesFields week={week} onFocusChange={frame.setNoteFocus} />
      </div>
    </ReviewFrame>
  );
}

/** Notes mode (a past saved week): only what the user wrote, editable. No votes, habits, plans,
 *  backfill or counts are computed, so a past week never turns into a grade history. */
function NotesReview({ week }: { week: DateKey }) {
  const titleRef = useRef<HTMLHeadingElement>(null);
  const bodyRef = useRef<HTMLDivElement>(null);
  const frame = useReviewFrame(week, false, titleRef, bodyRef);
  const { today } = useToday();
  const { from, to } = weekRange(week, today);
  return (
    <ReviewFrame
      frame={frame}
      titleRef={titleRef}
      bodyRef={bodyRef}
      title={r.titlePast(formatDayMonth(from), formatDayMonth(to))}
      lead={r.pastLead}
    >
      <NotesFields week={week} onFocusChange={frame.setNoteFocus} />
    </ReviewFrame>
  );
}

interface Frame {
  week: DateKey;
  back: () => void;
  finish: () => void;
  open: (path: string, returnKey: string, state?: Record<string, unknown>) => void;
  startRerun: () => void;
  noteFocus: boolean;
  setNoteFocus: (focused: boolean) => void;
  returning: ReviewReturn;
}

/** The history contract of R1 (SPEC §14.2). Every way out sets `leaving`, so a second tap can neither
 *  record twice nor pop the history twice. */
function useReviewFrame(
  week: DateKey,
  full: boolean,
  titleRef: RefObject<HTMLElement | null>,
  bodyRef: RefObject<HTMLElement | null>,
): Frame {
  const nav = useNav();
  const { go } = nav;
  const leaving = useRef(false);
  const [noteFocus, setNoteFocus] = useState(false);
  const [returning] = useState(readReturn);
  useRestoreReturn(returning, bodyRef, titleRef);
  useDismissOffer(full ? week : null);

  /** Before any push, R1 writes where it is into its own entry (kept state, e.g. reviewBase, stays). */
  const remember = (returnKey: string) =>
    go(paths.reviewWeek(week), {
      replace: true,
      state: { ...navState(), reviewScroll: scrollOffset(), reviewFocus: returnKey },
    });

  const open = (path: string, returnKey: string, state?: Record<string, unknown>) => {
    if (leaving.current) return;
    remember(returnKey);
    go(path, { state });
  };

  const back = () => {
    if (leaving.current) return;
    leaving.current = true;
    nav.back(paths.identities);
  };

  /** Xong: always records, even with every note empty (the offer then goes away). Notes still in a
   *  focused field are saved by that field as R1 unmounts. A refused save (R1 left open past the
   *  one-day grace of recordWeeklyReview) says so rather than leaving quietly. */
  const finish = () => {
    if (leaving.current) return;
    leaving.current = true;
    const saved = attempt(() => apply(recordWeeklyReview, { week })) !== undefined;
    showToast({ text: saved ? r.saved : r.notSaved, tone: saved ? 'success' : 'error' });
    nav.back(paths.identities);
  };

  /** "Kể lại ngày bình thường": counts as reviewed, then S1 over R1. S3's Xong later lands on
   *  rerunBase, where R1 was opened from, never on R1 itself. A deep-linked R1 has no opener: S1 then
   *  carries no base, so S3 takes R1's place and its Xong goes to Bản thân (rerun.useFinishRerun). */
  const startRerun = () => {
    if (leaving.current) return;
    leaving.current = true;
    attempt(() => apply(recordWeeklyReview, { week }));
    const base = navState().reviewBase;
    remember(RERUN_RETURN);
    go(paths.rerun, { state: typeof base === 'number' ? { rerunBase: base } : {} });
  };

  return { week, back, finish, open, startRerun, noteFocus, setNoteFocus, returning };
}

/** On a return from a screen R1 pushed: the scroll offset it wrote (after AppShell's reset to the top),
 *  and focus on the row that opened that screen, else on the title. */
function useRestoreReturn(
  returning: ReviewReturn,
  bodyRef: RefObject<HTMLElement | null>,
  titleRef: RefObject<HTMLElement | null>,
) {
  useLayoutEffect(() => {
    if (returning.scroll !== null) scrollToOffset(returning.scroll);
  }, [returning]);
  useEffect(() => {
    if (returning.focus === null) return;
    (findReturn(bodyRef.current, returning.focus) ?? titleRef.current)?.focus({ preventScroll: true });
  }, [returning, bodyRef, titleRef]);
}

/** R1 in full mode without a saved review hides the Ngày offer for that week: the user has looked
 *  (SPEC §14.2). It runs as R1 opens, since an app swiped away or killed with R1 on screen never
 *  unmounts it, and again as R1 leaves, in case another tab's newer save replaced the document under
 *  it. StrictMode runs the cleanup once right after mounting and mounts again at once, so only an
 *  unmount still standing a microtask later counts; by then the note fields have saved on their own
 *  unmount. */
function useDismissOffer(week: DateKey | null) {
  const mounted = useRef(false);
  useEffect(() => {
    if (week === null) return;
    mounted.current = true;
    dismissUnsaved(week);
    return () => {
      mounted.current = false;
      queueMicrotask(() => {
        if (!mounted.current) dismissUnsaved(week);
      });
    };
  }, [week]);
}

/** Through attempt(), so a DomainError in an effect never reaches the ErrorBoundary. A live undo
 *  snapshot is kept (a check-off toast's Hoàn tác from Ngày may still be on screen, also after R1 has
 *  gone), and the dismissal is made on it too: that Hoàn tác takes back the check-off, never the look. */
function dismissUnsaved(week: DateKey) {
  if (useAppStore.getState().data.weeklyReviews[week]) return;
  attempt(() => apply(dismissWeeklyReview, { week }, { keepOnUndo: true }));
}

interface ReviewFrameProps {
  frame: Frame;
  titleRef: RefObject<HTMLHeadingElement | null>;
  bodyRef: RefObject<HTMLDivElement | null>;
  title: string;
  lead: ReactNode;
  children: ReactNode;
}

/** The screen both modes share: title, lead, the content, "Vì sao nên nhìn lại?" and Xong. */
function ReviewFrame({ frame, titleRef, bodyRef, title, lead, children }: ReviewFrameProps) {
  // The card's own "Nhìn lại tuần" would push this week a second time over it: `fromReview` lets the
  // card go back to this R1 instead. A modified click still opens the card in a new tab.
  const openWhy = (e: MouseEvent<HTMLAnchorElement>) => {
    if (e.metaKey || e.ctrlKey || e.shiftKey || e.altKey || e.button !== 0) return;
    e.preventDefault();
    frame.open(paths.aboutCard('nhin-lai'), WHY_RETURN, { fromReview: frame.week });
  };
  return (
    <Screen
      title={title}
      titleSize="question"
      lead={lead}
      focusTitle={frame.returning.focus === null}
      titleRef={titleRef}
      // While a note has focus the keyboard is up: a pinned footer would cover the next field.
      footerSticky={!frame.noteFocus}
      header={<StepHeader onBack={frame.back} />}
      footer={<Button onClick={frame.finish}>{r.done}</Button>}
    >
      <div ref={bodyRef} className={styles.content}>
        {children}
        <p className={styles.whyRow} {...returnAttr(WHY_RETURN)}>
          <AppLink to={paths.aboutCard('nhin-lai')} className={styles.why} onClick={openWhy}>
            {r.why}
          </AppLink>
        </p>
      </div>
    </Screen>
  );
}
