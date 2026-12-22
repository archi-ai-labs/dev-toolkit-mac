import { useEffect, useMemo, useRef, type RefObject } from 'react';
import { paths, useNav } from '../../app/routes';
import { formatDateLong } from '../../copy/format';
import { vi } from '../../copy/vi';
import { sleepEntry, wakeEntry } from '../../domain/scorecard';
import { nextUp } from '../../domain/timeline';
import type { DateKey, Id, Minute, TimelineItem } from '../../domain/types';
import { prefersReducedMotion } from '../../platform/env';
import {
  useActiveIdentities,
  useData,
  useSettings,
  useTimeline,
  useToday,
} from '../../store/selectors';
import { setPlanStarted, useUIStore } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { IdentityText } from '../../ui/IdentityText';
import { useFirstHabitAnchors } from '../onboarding/flow';
import { useStartHabit } from '../wizard/start';
import { useInsertionMoment } from './insertion';
import { NowChip } from './NowMarker';
import { avoidButtonOf, checkButtonOf, findEntryEl, findHabitEl, findNowEl, scrollToFraction } from './scroll';
import { SkyCard } from './SkyCard';
import { Timeline } from './Timeline';
import styles from './TodayScreen.module.css';
import { DaySheets, type TodaySheet } from './DaySheets';
import { useWhere, WATCH_NOW } from './waiting';
import { WaitingCards } from './WaitingCards';

/** The row the screen opens on sits at 40% of the viewport height (SPEC §4 T1). */
const FOCUS_FRACTION = 0.4;

const NO_MARKS: ReadonlySet<Id> = new Set();

/** T1 Ngày của bạn, on the Cả ngày tab (#/day). Also renders the sheets opened from it (DaySheets). SPEC §4 T1, Flow C, §13.2. With no habit yet, the entries suggested for a first
  habit carry "+ Thói quen", which starts the wizard after that entry. Plays the insertion moment when
  useUIStore().insertion is set, and focuses a just-started plan's AvoidControl when
  useUIStore().planStarted is set. Two columns: the day, and beside it a side that stays in view with the
  sky, "Thêm thói quen mới", what waits and the weekly review offer (SPEC §14.2). Moving around the day:
  "Bây giờ" on the sky, and Ngày's tab tapped again (useUIStore().todayJump) go to the now line or back
  to the top. */
export function TodayScreen(props: { sheet?: TodaySheet }) {
  const { go } = useNav();
  const items = useTimeline();
  const data = useData();
  const { today, nowMin: clockMin } = useToday();
  const settings = useSettings();
  const identities = useActiveIdentities();
  const startHabit = useStartHabit();
  const { top } = useFirstHabitAnchors();

  const listRef = useRef<HTMLOListElement>(null);
  const hintRef = useRef<HTMLParagraphElement>(null);
  const addHabitRef = useRef<HTMLButtonElement>(null);
  const titleRef = useRef<HTMLHeadingElement>(null);

  const hasHabits = Object.values(data.habits).some((h) => h.lifecycle !== 'retired');
  const marked = useMemo(
    () => (hasHabits ? NO_MARKS : new Set(top.filter((c) => c.ref.type === 'entry').map((c) => c.ref.id))),
    [hasHabits, top],
  );
  const next = useMemo(() => nextUp(items), [items]);
  const { sheet } = props;
  // The suggestion sheet is gone (the day carries the marks now); an old '/suggest' link lands on the day.
  const staleSuggest = sheet?.kind === 'suggest';
  useEffect(() => {
    if (staleSuggest) go(paths.today, { replace: true });
  }, [staleSuggest, go]);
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

  const nowWhere = useWhere(listRef, items, WATCH_NOW);

  const jumpToNow = () => {
    const line = listRef.current ? findNowEl(listRef.current) : null;
    if (!line) return;
    const smooth = !prefersReducedMotion();
    scrollToFraction(line, FOCUS_FRACTION, smooth);
    line.focus({ preventScroll: true });
  };
  const jumpToTop = () => {
    const smooth = !prefersReducedMotion();
    document.scrollingElement?.scrollTo?.({ top: 0, behavior: smooth ? 'smooth' : 'auto' });
    titleRef.current?.focus({ preventScroll: true });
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
      <div className={styles.day}>
        {/* Focused on open (useScrollOnOpen), so a screen reader starts here and not at the first mark. */}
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
      </div>

      {/* Beside the day, always in view: the sky of this hour, adding a habit, and what waits. */}
      <aside className={styles.side} aria-label={vi.today.sideLabel}>
        <SkyCard
          nowMin={clockMin}
          wake={wakeEntry(data.entries)?.timeMin}
          sleep={sleepEntry(data.entries)?.timeMin}
          items={items}
          motion={settings.skyMotion}
        >
          {/* Focused after a jump to the top, or once the draft card is discarded, so a screen reader
              starts from the title. */}
          <h1 ref={titleRef} tabIndex={-1} className="visually-hidden">
            {vi.today.title}
          </h1>
          <p className={styles.date}>{formatDateLong(today)}</p>
          {nowMin !== undefined ? (
            <NowChip nowMin={nowMin} direction={nowWhere === 'above' ? 'up' : 'down'} onClick={jumpToNow} />
          ) : null}
        </SkyCard>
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
        <Button ref={addHabitRef} variant="primary" block onClick={() => startHabit({})}>
          {vi.today.addHabit}
        </Button>

        <WaitingCards
          nowMin={clockMin}
          onAnswered={() => {
            const list = listRef.current;
            if (next && list && findHabitEl(list, next)) jumpTo(next);
            else list?.querySelector<HTMLElement>('button')?.focus();
          }}
          onDraftLeave={() => titleRef.current?.focus({ preventScroll: true })}
          onReviewLater={() => addHabitRef.current?.focus()}
        />
      </aside>

      <DaySheets sheet={sheet} returnFocus={rowFocus} />
    </div>
  );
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
