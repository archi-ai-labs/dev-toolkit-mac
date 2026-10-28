import {
  useEffect,
  useId,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
  type CSSProperties,
  type KeyboardEvent,
  type MouseEvent,
  type RefObject,
} from 'react';
import { paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { formatDateNumeric, formatMin, scheduleLabel } from '../../copy/format';
import { childrenOf } from '../../domain/anchors';
import { livePlanFor } from '../../domain/breakPlan';
import {
  addEntry,
  archiveEntry,
  createBookends,
  finishListing,
  moveEntry,
  placeEntryByTime,
  updateEntry,
  updateSettings,
} from '../../domain/commands';
import { isDomainError } from '../../domain/errors';
import {
  afterSleep,
  beforeWake,
  outOfOrder,
  ratingCounts,
  sleepEntry,
  sortedEntries,
  timeInversions,
  wakeEntry,
} from '../../domain/scorecard';
import { latestRun } from '../../domain/scorecardRuns';
import {
  capitalizeFirst,
  foldVi,
  lowerFirst,
  normalizeVi,
  parseClock,
  parseTimedLine,
  sameText,
  splitCompound,
} from '../../domain/text';
import { shownIcon } from '../../domain/activityIcon';
import { dayRel } from '../../domain/time';
import type { AnchorRef, AppData, Id, Minute, ScorecardEntry } from '../../domain/types';
import { prefersReducedMotion } from '../../platform/env';
import { newId } from '../../platform/ids';
import { apply, revertUndo, useAppStore } from '../../store/appStore';
import { useSortedEntries } from '../../store/selectors';
import { dismissToast, showToast } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { ChipRow, Field, TextInput } from '../../ui/Field';
import { Icon, type IconName } from '../../ui/Icon';
import { Screen, StepHeader } from '../../ui/Layout';
import { Sheet } from '../../ui/Overlay';
import { IconGlyph } from '../scorecard/IconPicker';
import { rerunBaseNow } from '../scorecard/rerun';
import { DayStrip, RoomArt, type StripKey } from './art';
import { chipByKey, chipGroups, chipsFor } from './chips';
import { EntryEditor } from './EntryEditor';
import { markRateOpenedFromList, useStepTo } from './flow';
import { ReanchorDialog } from './ReanchorDialog';
import { SAMPLE_ICONS, SAMPLE_KEYS, sampleDayInputs, type SampleKey } from './sampleDays';
import s from './ListPass.module.css';

const MIN_LISTED = 3;
/** The hours marked under the day strip. */
const STRIP_HOURS = [12, 18];
const FEW_LISTED = 8;

type BookendRole = 'wake' | 'sleep';

/** The time chips of the two questions O2 opens with, every half hour around the usual times. */
const ASK_TIMES: Record<BookendRole, readonly Minute[]> = {
  wake: [5 * 60 + 30, 6 * 60, 6 * 60 + 30, 7 * 60, 7 * 60 + 30, 8 * 60],
  sleep: [22 * 60, 22 * 60 + 30, 23 * 60, 23 * 60 + 30, 0, 30],
};

/** A time chip tapped this soon after the last one is the end of a double tap: the bed time grid reuses
 *  the wake grid's buttons, so it would answer with the cell that took the tapped one's place. */
const DOUBLE_TAP_MS = 400;

/** A tap counts unless it comes within DOUBLE_TAP_MS of the last one that did (kept in `last`). */
function countsAsTap(last: RefObject<number>): boolean {
  const now = Date.now();
  if (now - last.current < DOUBLE_TAP_MS) return false;
  last.current = now;
  return true;
}

/** Typed with a time, these retime the wake bookend instead of adding a line ("6h15 thức dậy"). */
const WAKE_NAMES = ['Thức dậy', 'Dậy', 'Ngủ dậy', 'Thức giấc'];

/** Where the user was when the prompt appeared decides where focus goes once it is answered. */
type PromptSource = 'add' | 'edit';
type Prompt =
  | { kind: 'compound'; id: Id; first: string; second: string; source: PromptSource }
  | { kind: 'order'; id: Id; aboveId: Id; source: PromptSource }
  /** Earlier than the wake bookend, which nothing can move above: offer the line's time for waking up. */
  | { kind: 'wake'; id: Id; wakeId: Id; source: PromptSource }
  /** Later than the sleep bookend, which nothing can move below: offer it for going to bed. */
  | { kind: 'sleep'; id: Id; sleepId: Id; source: PromptSource };
type TimePrompt = Extract<Prompt, { kind: 'order' | 'wake' | 'sleep' }>;

type FocusTarget = { id: Id; action: 'panel' | 'row' | 'up' | 'down' };

const isPlainEnter = (e: KeyboardEvent) => e.key === 'Enter' && !e.nativeEvent.isComposing && e.keyCode !== 229;
const timeText = (min: Minute | undefined) => (min === undefined ? '' : formatMin(min));

function compoundPrompt(data: AppData, id: Id, source: PromptSource): Prompt | null {
  const entry = data.entries[id];
  const parts = entry ? splitCompound(entry.label) : null;
  return parts ? { kind: 'compound', id, first: parts[0], second: parts[1], source } : null;
}

/** At most one question about a line's time. The bookends come first: no move can fix those. */
function timePrompt(data: AppData, id: Id, source: PromptSource): Prompt | null {
  const entry = data.entries[id];
  // Bookends never move, so asking would offer a no-op.
  if (!entry || entry.role || entry.timeMin === undefined) return null;
  const { dayStartMin } = data.settings;
  const wake = beforeWake(data.entries, id, dayStartMin);
  if (wake) return { kind: 'wake', id, wakeId: wake.wakeId, source };
  const sleep = afterSleep(data.entries, id, dayStartMin);
  if (sleep) return { kind: 'sleep', id, sleepId: sleep.sleepId, source };
  const hit = outOfOrder(data.entries, id, dayStartMin);
  return hit ? { kind: 'order', id, aboveId: hit.above, source } : null;
}

/** Same name under the accent rule of domain/text.ts: "dạy" (teach) is not "dậy", while "day" typed
 *  without any diacritics is. */
function sameName(typed: string, name: string): boolean {
  return normalizeVi(typed) === foldVi(typed) ? foldVi(typed) === foldVi(name) : sameText(typed, name);
}

/** The bookend a typed label names: its current name, or for the wake entry a usual way to say it. */
function namedBookend(entries: readonly ScorecardEntry[], label: string): ScorecardEntry | undefined {
  return entries.find(
    (e) =>
      e.role !== undefined &&
      (sameName(label, e.label) || (e.role === 'wake' && WAKE_NAMES.some((n) => sameName(label, n)))),
  );
}

/** The caret entry, else the last entry before the sleep bookend (the wake entry on a fresh day). */
function resolveCaret(entries: readonly ScorecardEntry[], caretId: Id | null): ScorecardEntry | undefined {
  const chosen = caretId ? entries.find((e) => e.id === caretId && e.role !== 'sleep') : undefined;
  return chosen ?? [...entries].reverse().find((e) => e.role !== 'sleep');
}

function useElementHeight(ref: RefObject<HTMLElement | null>): number {
  const [height, setHeight] = useState(0);
  useEffect(() => {
    const el = ref.current;
    if (!el || typeof ResizeObserver === 'undefined') return;
    const ro = new ResizeObserver(() => setHeight(el.getBoundingClientRect().height));
    ro.observe(el);
    return () => ro.disconnect();
  }, [ref]);
  return height;
}

/** Types `example` into the empty field's placeholder, twice, to show the form of a line before the
 *  first one is typed; null once done, with nothing to show, or under reduced motion. */
function useTypedExample(example: string | null): string | null {
  const [shown, setShown] = useState<string | null>(null);
  useEffect(() => {
    if (!example || prefersReducedMotion()) return;
    let tick = 0;
    let round = 0;
    const timer = setInterval(() => {
      tick += 1;
      if (tick <= example.length) setShown(example.slice(0, tick));
      else if (tick > example.length + 12) {
        tick = 0;
        round += 1;
        if (round >= 2) {
          clearInterval(timer);
          setShown(null);
        }
      }
    }, 110);
    return () => clearInterval(timer);
  }, [example]);
  return example ? shown : null;
}

/** A button of an open row's bar: an icon over a short name. `off` dims it and ignores taps (still
 *  focusable, read as unavailable); `name` reads a fuller name than the one shown; `action` lets focus
 *  come back to it after a move. */
function Tool(props: {
  icon: IconName;
  label: string;
  onClick: () => void;
  off?: boolean;
  danger?: boolean;
  name?: string;
  action?: string;
}) {
  return (
    <button
      type="button"
      className={cx(s.tool, props.danger && s.toolDanger)}
      data-action={props.action}
      aria-label={props.name}
      aria-disabled={props.off || undefined}
      onClick={props.off ? undefined : props.onClick}
    >
      <Icon name={props.icon} size={20} />
      <span>{props.label}</span>
    </button>
  );
}

/** O2 Kể lại một ngày (#/onboarding/list); also #/edit-day with mode 'editDay' (title "Sửa ngày bình thường"),
 *  and S1 #/scorecard/again with mode 'rerun' (SPEC §14.4). SPEC §4 O2, T4. */
export function ListPass(props: { mode: 'onboarding' | 'editDay' | 'rerun' }) {
  const t = vi.onboarding.list;
  const sr = vi.scorecardRun;
  // S1 edits the live day exactly like Sửa ngày; only its header, title, lead and Tiếp differ.
  const isEditDay = props.mode !== 'onboarding';
  const isRerun = props.mode === 'rerun';
  const nav = useNav();
  const stepTo = useStepTo();
  const ids = useId();
  const caretLineId = `${ids}-caret`;

  const entries = useSortedEntries();
  const allEntries = useAppStore((st) => st.data.entries);
  const dayStartMin = useAppStore((st) => st.data.settings.dayStartMin);
  const lastRunOn = useAppStore((st) => (isRerun ? latestRun(st.data)?.on : undefined));

  const [caretId, setCaretId] = useState<Id | null>(null);
  /** The row just added: it slides in, and its dot pulses on the day strip. */
  const [addedId, setAddedId] = useState<Id | null>(null);
  const [moreChips, setMoreChips] = useState(false);
  const [expandedId, setExpandedId] = useState<Id | null>(null);
  const [editingId, setEditingId] = useState<Id | null>(null);
  const [prompt, setPrompt] = useState<Prompt | null>(null);
  const [text, setText] = useState('');
  const [clockUnread, setClockUnread] = useState(false);
  const [flashId, setFlashId] = useState<Id | null>(null);
  const [reanchorId, setReanchorId] = useState<Id | null>(null);

  const inputRef = useRef<HTMLInputElement>(null);
  const inputFocused = useRef(false);
  const items = useRef(new Map<Id, HTMLLIElement>());
  const footerRef = useRef<HTMLDivElement>(null);
  const footerHeight = useElementHeight(footerRef);
  const pendingFocus = useRef<FocusTarget | null>(null);
  const pendingScroll = useRef<Id | null>(null);
  const pendingKeep = useRef<{ id: Id; top: number } | null>(null);
  const lastPickAt = useRef(0);
  const samplesTitleRef = useRef<HTMLHeadingElement>(null);
  const focusSamples = useRef(false);
  // The bed-time answer that brings the sample days in hands focus to their title once it is drawn.
  useEffect(() => {
    if (!focusSamples.current || !samplesTitleRef.current) return;
    focusSamples.current = false;
    samplesTitleRef.current.focus({ preventScroll: true });
  });

  // Entering the list pass guarantees the bookends (idempotent; O1 normally made them already).
  useEffect(() => {
    const current = useAppStore.getState().data.entries;
    if (!wakeEntry(current) || !sleepEntry(current)) apply(createBookends, {});
  }, []);

  // Focus and scroll requests made by handlers run once the DOM reflects the new data.
  useEffect(() => {
    const focus = pendingFocus.current;
    if (focus) {
      pendingFocus.current = null;
      const li = items.current.get(focus.id);
      const target =
        (focus.action === 'up' || focus.action === 'down'
          ? li?.querySelector<HTMLElement>(`[data-action="${focus.action}"]`)
          : null) ??
        (focus.action === 'row' ? null : li?.querySelector<HTMLElement>('[data-panel] input, [data-panel] button')) ??
        li?.querySelector<HTMLElement>('[data-row]');
      target?.focus();
    }
    const scrollId = pendingScroll.current;
    if (scrollId) {
      pendingScroll.current = null;
      items.current
        .get(scrollId)
        ?.scrollIntoView?.({ block: 'nearest', behavior: prefersReducedMotion() ? 'auto' : 'smooth' });
    }
  });

  // A line moved up the day would take the page with it (the browser's scroll anchoring follows it): the
  // row being told stays where it was on screen instead. Before paint, so the jump is never drawn.
  useLayoutEffect(() => {
    const keep = pendingKeep.current;
    if (!keep) return;
    pendingKeep.current = null;
    const shift = (items.current.get(keep.id)?.getBoundingClientRect().top ?? keep.top) - keep.top;
    const root = document.scrollingElement;
    if (root && shift) root.scrollTop += shift;
  });

  const caret = resolveCaret(entries, caretId);
  const wake = entries.find((e) => e.role === 'wake');
  const sleep = entries.find((e) => e.role === 'sleep');
  // Before the day is told, O2 asks when the user wakes up, then when they go to bed. Read off the data,
  // so a reload half-way asks the next question. Only onboarding asks: elsewhere a bookend without a
  // time (an old backup) just shows the blank mark.
  const asking: BookendRole | null =
    props.mode !== 'onboarding'
      ? null
      : wake?.timeMin === undefined
        ? 'wake'
        : sleep?.timeMin === undefined
          ? 'sleep'
          : null;
  const listedCount = entries.filter((e) => !e.role).length;
  // While the day is nearly empty, onboarding offers sample days under it (SPEC §4 O2, Ngày mẫu).
  const offersSamples = props.mode === 'onboarding' && listedCount < MIN_LISTED;
  // The caret's part of the day leads; the rest of the day follows, so the row's "+n" counts what the sheet lists.
  const chips = useMemo(() => {
    const near = chipsFor(entries, caret?.id, dayStartMin);
    const rest = chipGroups(entries)
      .flatMap((g) => g.chips)
      .filter((c) => !near.some((n) => n.key === c.key));
    return [...near, ...rest];
  }, [entries, caret?.id, dayStartMin]);
  // The re-run lead never carries the counts: S1 retells the day before anything is rated again.
  const counts = useMemo(() => (props.mode === 'editDay' ? ratingCounts(allEntries) : null), [props.mode, allEntries]);
  const inverted = useMemo(
    () => new Set(isEditDay ? timeInversions(allEntries, dayStartMin) : []),
    [isEditDay, allEntries, dayStartMin],
  );

  const onboarding = props.mode === 'onboarding';
  // The day strip: each listed entry by its time between waking up and going to bed; one without a
  // time sits just after the entry above it.
  const { dayPoints, dayTicks } = useMemo(() => {
    const wakeMin = entries.find((e) => e.role === 'wake')?.timeMin;
    const sleepMin = entries.find((e) => e.role === 'sleep')?.timeMin;
    if (wakeMin === undefined || sleepMin === undefined) return { dayPoints: [], dayTicks: [] };
    const start = dayRel(wakeMin, dayStartMin);
    const span = Math.max(1, dayRel(sleepMin, dayStartMin) - start);
    // Noon and 18h, when they fall well inside the day (not on top of the sun or the moon).
    const ticks = STRIP_HOURS.map((h) => ({ at: (dayRel(h * 60, dayStartMin) - start) / span, label: t.stripHour(h) })).filter(
      (tick) => tick.at > 0.1 && tick.at < 0.9,
    );
    const points: { id: Id; at: number }[] = [];
    for (const e of entries) {
      if (e.role) continue;
      const last = points.at(-1)?.at ?? 0;
      const at = e.timeMin === undefined ? Math.min(1, last + 0.02) : (dayRel(e.timeMin, dayStartMin) - start) / span;
      points.push({ id: e.id, at });
    }
    return { dayPoints: points, dayTicks: ticks };
  }, [entries, dayStartMin, t]);
  const newestPoint = dayPoints.findIndex((d) => d.id === addedId);
  // The open row lights its mark on the strip, with its time and name over it.
  const openEntry = expandedId === null ? undefined : entries.find((e) => e.id === expandedId);
  const litIndex = openEntry ? dayPoints.findIndex((d) => d.id === openEntry.id) : -1;
  const litKey: StripKey | undefined = openEntry?.role ?? (litIndex >= 0 ? litIndex : undefined);
  const litLabel = openEntry ? [timeText(openEntry.timeMin), openEntry.label].filter(Boolean).join(' ') : undefined;
  const typedExample = useTypedExample(onboarding && !asking && listedCount === 0 && text === '' ? t.inputExample : null);

  const moveCaretTo = (id: Id) => {
    setCaretId(id);
    setAddedId(id);
    pendingScroll.current = id;
  };

  const collapse = () => {
    setExpandedId(null);
    setEditingId(null);
  };

  // Tapping a chip or a prompt button must not blur the input, or the phone keyboard closes.
  const keepKeyboard = (e: MouseEvent) => {
    if (inputFocused.current) e.preventDefault();
  };

  const focusAfterPrompt = (p: Prompt) => {
    if (p.source === 'add') inputRef.current?.focus();
    else pendingFocus.current = { id: p.id, action: 'row' };
  };

  const setBookendTime = (id: Id, timeMin: Minute) => {
    apply(updateEntry, { id, patch: { timeMin } });
    setFlashId(id);
  };

  // ----- the two opening questions -----

  /** Sets a bookend's time from O2's questions. Words typed after it ("6h35 tắt báo thức") become a line at
   *  that time, the first of the day for waking up, the last before going to bed for bed time, unless
   *  they name that bookend ("6h20 thức dậy"). */
  const answer = (role: BookendRole, timeMin: Minute, rest = '') => {
    const bookend = role === 'wake' ? wake : sleep;
    if (!bookend) return;
    // A line added for bed time must not pull the caret, and the next line, to the end of the day.
    if (role === 'sleep') setCaretId(caret?.id ?? null);
    setBookendTime(bookend.id, timeMin);
    // Waking up before the day starts would count as the end of the day before, and make every later
    // line "earlier than waking up": the day starts on the hour the user wakes instead.
    if (role === 'wake' && timeMin < dayStartMin) apply(updateSettings, { dayStartMin: timeMin - (timeMin % 60) });
    if (rest && namedBookend(entries, rest) !== bookend) {
      const id = newId();
      apply(addEntry, { id, label: capitalizeFirst(rest), timeMin, afterId: role === 'wake' ? bookend.id : undefined });
      if (role === 'wake') setCaretId(id);
    }
    setText('');
    setClockUnread(false);
    // With both times in, the day is told next: the keyboard opens for it, unless the sample days are
    // on offer, which an open keyboard would cover. Focus then goes to their title, and a tap on the
    // input opens the keyboard.
    if ((role === 'wake' ? sleep : wake)?.timeMin === undefined) return;
    if (offersSamples) focusSamples.current = true;
    else inputRef.current?.focus();
  };

  const pickTime = (key: string) => {
    if (!countsAsTap(lastPickAt)) return;
    const timeMin = asking ? ASK_TIMES[asking][Number(key)] : undefined;
    if (asking && timeMin !== undefined) answer(asking, timeMin);
  };

  // ----- adding -----

  const submit = () => {
    const raw = text.trim();
    if (!raw) return;
    if (asking) {
      const read = parseClock(raw, asking);
      // "11h đi ngủ" typed at the wake question answers the other one, read as a bed time.
      const role = (read?.rest ? namedBookend(entries, read.rest)?.role : undefined) ?? asking;
      const clock = role === asking ? read : parseClock(raw, role);
      if (clock) answer(role, clock.timeMin, clock.rest);
      else setClockUnread(true);
      return;
    }
    const { label, timeMin } = parseTimedLine(raw);
    if (!label) return; // only a time was typed; keep it in the field
    // "23h đi ngủ" retimes the bookend it names rather than adding a second one.
    const bookend = timeMin === undefined ? undefined : namedBookend(entries, label);
    if (bookend && timeMin !== undefined) {
      setBookendTime(bookend.id, timeMin);
      setText('');
      setPrompt(null);
      return;
    }
    const id = newId();
    const data = apply(addEntry, { id, label, timeMin, afterId: caret?.id });
    setText('');
    moveCaretTo(id);
    setPrompt(compoundPrompt(data, id, 'add') ?? timePrompt(data, id, 'add'));
  };

  // A sample day adds what the day lacks in one go, under one "Hoàn tác" (SPEC §4 O2, Ngày mẫu).
  const pickSample = (key: SampleKey) => {
    const inputs = sampleDayInputs(key, entries, dayStartMin, newId);
    const last = inputs.at(-1);
    if (!last?.id) return;
    const text = vi.onboarding.samples.added(inputs.length, vi.onboarding.samples.days[key]);
    inputs.forEach((input, i) => apply(addEntry, input, i === 0 ? { undoLabel: text } : { extendUndo: text }));
    moveCaretTo(last.id);
    setPrompt(null);
    collapse();
    const toastId = showToast({
      text,
      actions: [
        {
          label: vi.common.undo,
          onClick: () => {
            revertUndo();
            dismissToast(toastId);
          },
          undo: true,
        },
      ],
    });
  };

  const pickChip = (key: string) => {
    const chip = chipByKey(key);
    if (!chip) return;
    const id = newId();
    apply(addEntry, {
      id,
      label: chip.label,
      kind: chip.kind,
      location: chip.location,
      schedule: chip.schedule,
      afterId: caret?.id,
    });
    moveCaretTo(id);
    setPrompt(null);
  };

  // ----- prompts -----

  const split = (p: Extract<Prompt, { kind: 'compound' }>) => {
    apply(updateEntry, { id: p.id, patch: { label: p.first } });
    const secondId = newId();
    const data = apply(addEntry, { id: secondId, label: p.second, afterId: p.id });
    if (caret?.id === p.id) moveCaretTo(secondId);
    // "dậy, đánh răng và tắm" splits one piece at a time; the first part keeps the time.
    setPrompt(compoundPrompt(data, secondId, p.source) ?? timePrompt(data, p.id, p.source));
    focusAfterPrompt(p);
  };

  const keepWhole = (p: Extract<Prompt, { kind: 'compound' }>) => {
    setPrompt(timePrompt(useAppStore.getState().data, p.id, p.source));
    focusAfterPrompt(p);
  };

  /** placeByTime for the line a prompt was about. When the line just typed (the caret) really moves,
   *  the caret goes back to the row above where it was, so the next line still follows the part of the
   *  day being told, and a toast says where the line went. An edited line is followed instead. */
  const relocate = (p: TimePrompt) => {
    const before = sortedEntries(useAppStore.getState().data.entries);
    const from = before.findIndex((e) => e.id === p.id);
    const stay = before[from - 1];
    const stayTop = stay && items.current.get(stay.id)?.getBoundingClientRect().top;
    const after = sortedEntries(apply(placeEntryByTime, { id: p.id }).entries);
    const to = after.findIndex((e) => e.id === p.id);
    const above = after[to - 1];
    if (p.source === 'add' && caret?.id === p.id && above && stay?.id !== above.id) {
      setCaretId(stay?.id ?? null);
      if (stay && stayTop !== undefined) pendingKeep.current = { id: stay.id, top: stayTop };
      showToast({ text: t.moved(after[to]?.label ?? '', above.label) });
    } else {
      pendingScroll.current = p.id;
    }
  };

  const placeByTime = (p: Extract<Prompt, { kind: 'order' }>) => {
    relocate(p);
    setPrompt(null);
    focusAfterPrompt(p);
  };

  // The new bookend time alone can leave the line below later ones ("6h20" typed at the end of the day).
  const moveBookend = (p: Extract<Prompt, { kind: 'wake' | 'sleep' }>) => {
    const timeMin = useAppStore.getState().data.entries[p.id]?.timeMin;
    if (timeMin !== undefined) setBookendTime(p.kind === 'wake' ? p.wakeId : p.sleepId, timeMin);
    relocate(p);
    setPrompt(null);
    focusAfterPrompt(p);
  };

  const keepOrder = (p: TimePrompt) => {
    setPrompt(null);
    focusAfterPrompt(p);
  };

  // ----- row actions -----

  const toggle = (e: ScorecardEntry) => {
    if (expandedId === e.id) {
      collapse();
      return;
    }
    setExpandedId(e.id);
    // Bookends can only be renamed or retimed, so they open straight into the editor.
    setEditingId(e.role ? e.id : null);
    pendingFocus.current = { id: e.id, action: 'panel' };
  };

  // "Xong" removes the editor that holds it: focus goes back to the row it edited.
  const closeEditor = (e: ScorecardEntry) => {
    collapse();
    pendingFocus.current = { id: e.id, action: 'row' };
  };

  // A tap on the day strip opens the entry drawn nearest to it and brings its row into view.
  const pickFromStrip = (key: StripKey) => {
    const target =
      typeof key === 'number' ? entries.find((e) => e.id === dayPoints[key]?.id) : entries.find((e) => e.role === key);
    if (!target) return;
    if (expandedId === target.id) {
      items.current.get(target.id)?.scrollIntoView?.({ block: 'nearest', behavior: prefersReducedMotion() ? 'auto' : 'smooth' });
      return;
    }
    toggle(target);
    pendingScroll.current = target.id;
  };

  const startEdit = (e: ScorecardEntry) => {
    setEditingId(e.id);
    pendingFocus.current = { id: e.id, action: 'panel' };
  };

  const move = (e: ScorecardEntry, dir: 'up' | 'down') => {
    apply(moveEntry, { id: e.id, dir });
    // Reordering can detach the focused node; put focus back on the same button.
    pendingFocus.current = { id: e.id, action: dir };
    pendingScroll.current = e.id;
  };

  const addAfter = (e: ScorecardEntry) => {
    setCaretId(e.id);
    collapse();
    inputRef.current?.focus();
  };

  const archive = (id: Id, reanchorTo?: AnchorRef) => {
    const at = entries.findIndex((x) => x.id === id);
    const entry = entries[at];
    if (!entry) return;
    // archiveEntry ends a live plan in the same command; the toast says so (SPEC §13.2).
    const text = livePlanFor(useAppStore.getState().data, id) ? vi.breakPlan.deleted(entry.label) : t.deleted(entry.label);
    try {
      apply(archiveEntry, { id, reanchorTo }, { undoLabel: text });
    } catch (err) {
      if (isDomainError(err, 'ANCHOR_HAS_DEPENDENTS')) {
        setReanchorId(id);
        return;
      }
      throw err;
    }
    const previous = entries[at - 1];
    if (caret?.id === id) setCaretId(previous?.id ?? null);
    if (prompt?.id === id) setPrompt(null);
    setReanchorId(null);
    collapse();
    if (previous) pendingFocus.current = { id: previous.id, action: 'row' };
    const toastId = showToast({
      text,
      actions: [
        {
          label: vi.common.undo,
          onClick: () => {
            revertUndo();
            dismissToast(toastId);
          },
          undo: true,
        },
      ],
    });
  };

  const remove = (e: ScorecardEntry) => {
    // Only possible from Sửa ngày: habits hanging off this entry need a new place first.
    if (childrenOf(useAppStore.getState().data, { type: 'entry', id: e.id }).length > 0) setReanchorId(e.id);
    else archive(e.id);
  };

  const onTimeSaved = (id: Id) => {
    setPrompt(timePrompt(useAppStore.getState().data, id, 'edit'));
  };

  // ----- leaving -----

  const finish = () => {
    apply(finishListing, {});
    stepTo('identity');
  };

  const rerate = () => {
    markRateOpenedFromList();
    nav.go(paths.editDayRate);
  };

  // S2 needs the opener's depth for its hand-off to S3; a deep-linked S1 has none to pass on.
  const toRerunRate = () => nav.go(paths.rerunRate, { state: { rerunBase: rerunBaseNow() } });

  // ----- render -----

  const promptText = (p: Prompt): string => {
    if (p.kind === 'compound') return t.compound(p.first, lowerFirst(p.second));
    if (p.kind === 'wake') return t.beforeWake(timeText(allEntries[p.wakeId]?.timeMin));
    if (p.kind === 'sleep') return t.afterSleep(timeText(allEntries[p.sleepId]?.timeMin));
    return t.outOfOrder(timeText(allEntries[p.aboveId]?.timeMin));
  };

  /** The fix a time prompt offers; the bookend ones name the time they would set. */
  const fixLabel = (p: TimePrompt): string => {
    const time = timeText(allEntries[p.id]?.timeMin);
    return p.kind === 'wake' ? t.moveWake(time) : p.kind === 'sleep' ? t.moveSleep(time) : t.move;
  };

  // What the footer's live region says: a time it could not read (the Field's error line only describes
  // the input, and a focused input is not read out again), a line's prompt, or the bed time question once
  // the wake time is in. A new row and its prompt mount in the same commit, and a live region inserted
  // together with its text is not announced, so the region lives next to the input.
  const announcement =
    asking && clockUnread
      ? t.timeUnread(t.clockExample[asking])
      : prompt
        ? [promptText(prompt), prompt.kind === 'compound' ? t.compoundHelp : ''].join(' ').trim()
        : asking === 'sleep'
          ? t.askSleep
          : '';

  const renderPrompt = (p: Prompt) => (
    <div className={s.prompt} onMouseDown={keepKeyboard}>
      <div>
        <p className={s.promptText}>{promptText(p)}</p>
        {p.kind === 'compound' && <p className={s.promptHelp}>{t.compoundHelp}</p>}
      </div>
      <div className={s.actions}>
        {p.kind === 'compound' ? (
          <>
            <Button variant="text" className={s.suggest} onClick={() => split(p)}>
              {t.split}
            </Button>
            <Button variant="text" className={s.keep} onClick={() => keepWhole(p)}>
              {vi.common.keep}
            </Button>
          </>
        ) : (
          <>
            <Button
              variant="text"
              className={s.suggest}
              onClick={() => (p.kind === 'order' ? placeByTime(p) : moveBookend(p))}
            >
              {fixLabel(p)}
            </Button>
            <Button variant="text" className={s.keep} onClick={() => keepOrder(p)}>
              {t.keepOrder}
            </Button>
          </>
        )}
      </div>
    </div>
  );

  const renderPanel = (e: ScorecardEntry, i: number) => {
    if (editingId === e.id) {
      return (
        <EntryEditor key={e.id} entry={e} withSchedule={!e.role} onTimeSaved={onTimeSaved} onDone={() => closeEditor(e)}>
          {e.role === 'wake' && (
            <Button variant="text" onClick={() => addAfter(e)}>
              {t.addAfter}
            </Button>
          )}
        </EntryEditor>
      );
    }
    // Never across a bookend: the wake entry stays first, the sleep entry last. A move that cannot be
    // made keeps its place in the bar, dimmed, so the buttons never shift under the finger.
    const canUp = entries[i - 1] !== undefined && entries[i - 1]?.role !== 'wake';
    const canDown = entries[i + 1] !== undefined && entries[i + 1]?.role !== 'sleep';
    return (
      <div className={s.toolbar} role="group" aria-label={e.label}>
        <Tool icon="pencil" label={vi.common.edit} onClick={() => startEdit(e)} />
        <Tool icon="arrowUp" label={vi.common.up} off={!canUp} action="up" onClick={() => move(e, 'up')} />
        <Tool icon="arrowDown" label={vi.common.down} off={!canDown} action="down" onClick={() => move(e, 'down')} />
        <Tool icon="plus" label={t.addAfterShort} name={t.addAfter} onClick={() => addAfter(e)} />
        <Tool icon="trash" label={vi.common.remove} danger onClick={() => remove(e)} />
      </div>
    );
  };

  const header = isRerun ? (
    <StepHeader step={1} total={2} onBack={() => nav.back(paths.identities)} />
  ) : isEditDay ? (
    <StepHeader onBack={() => nav.back()} />
  ) : (
    <StepHeader step={1} total={3} numbered onBack={() => stepTo('welcome')} />
  );

  const title = isRerun ? sr.listTitle : isEditDay ? vi.onboarding.editDay.title : t.title;
  const lead = isRerun
    ? lastRunOn
      ? sr.listLead(formatDateNumeric(lastRunOn))
      : sr.listLeadFirst
    : counts
      ? vi.onboarding.counts(counts.plus, counts.minus, counts.neutral, counts.unrated)
      : t.lead;
  const showRerate = props.mode === 'editDay';
  // The caret line is left out while O2 asks for a time, and under a row whose prompt is open.
  const caretLineShown = !asking && caret !== undefined && prompt?.id !== caret.id;
  const ask = asking && {
    question: asking === 'wake' ? t.askWake : t.askSleep,
    inputLabel: asking === 'wake' ? t.askWakeInput : t.askSleepInput,
    example: t.clockExample[asking],
  };

  const footer = (
    <div ref={footerRef} className={s.footer}>
      {asking && ask ? (
        // Keyed by position: answering the wake question keeps focus on the same cell of the next grid.
        // A held Enter repeats its click there, so only the first press counts.
        <div
          onMouseDown={keepKeyboard}
          onKeyDown={(e) => {
            if (e.repeat) e.preventDefault();
          }}
        >
          <ChipRow
            layout="grid"
            label={ask.question}
            chips={ASK_TIMES[asking].map((min, i) => ({ key: String(i), label: formatMin(min) }))}
            onPick={pickTime}
          />
        </div>
      ) : (
        chips.length > 0 && (
          <div onMouseDown={keepKeyboard}>
            {/* One line above the input; "+n" opens every suggestion left. */}
            <ChipRow
              label={t.chipsLabel}
              chips={chips.map((c) => ({ key: c.key, label: c.label }))}
              onPick={pickChip}
              lines={1}
              onMore={() => setMoreChips(true)}
            />
          </div>
        )
      )}
      <Field
        label={ask ? ask.inputLabel : t.inputLabel}
        hideLabel
        hint={ask ? undefined : t.inputHint}
        error={ask && clockUnread ? t.timeUnread(ask.example) : null}
      >
        {(c) => (
          <TextInput
            {...c}
            ref={inputRef}
            aria-describedby={
              [c['aria-describedby'], caretLineShown ? caretLineId : undefined].filter(Boolean).join(' ') || undefined
            }
            value={text}
            placeholder={ask ? t.askOther(ask.example) : (typedExample ?? t.inputPlaceholder)}
            enterKeyHint="next"
            autoComplete="off"
            autoCapitalize="sentences"
            onChange={(e) => {
              setText(e.target.value);
              setClockUnread(false);
            }}
            onFocus={() => {
              inputFocused.current = true;
            }}
            onBlur={() => {
              inputFocused.current = false;
            }}
            onKeyDown={(e) => {
              if (!isPlainEnter(e)) return;
              // Enter adds and keeps focus here, so the keyboard stays open for the next line.
              e.preventDefault();
              submit();
            }}
          />
        )}
      </Field>
      <div aria-live="polite" className="visually-hidden">
        {announcement}
      </div>
    </div>
  );

  return (
    <Screen
      title={title}
      titleSize="question"
      focusTitle
      header={header}
      art={asking ? <RoomArt time={asking} /> : undefined}
      lead={asking ? undefined : lead}
      footer={footer}
    >
      <div className={s.content} style={{ '--list-footer-h': `${Math.round(footerHeight)}px` } as CSSProperties}>
        {(showRerate || inverted.size > 0) && (
          <div className={s.editDayTools}>
            {showRerate && (
              <Button variant="text" onClick={rerate}>
                {vi.onboarding.editDay.rerate}
              </Button>
            )}
            {inverted.size > 0 && <p className={s.hint}>{vi.onboarding.editDay.inversions(inverted.size)}</p>}
          </div>
        )}

        {onboarding && !asking && (
          <div className={s.strip}>
            <DayStrip
              points={dayPoints.map((d) => d.at)}
              newest={newestPoint >= 0 ? newestPoint : undefined}
              lit={litKey}
              litLabel={litLabel}
              ticks={dayTicks}
              onPick={pickFromStrip}
            />
          </div>
        )}

        <ol className={s.list} aria-label={t.listLabel}>
          {entries.map((e, i) => {
            const expanded = expandedId === e.id;
            // While O2 asks for a time, the bookend it asks about carries the caret's mark instead.
            const isCaret = !asking && caret?.id === e.id;
            const isAsked = asking !== null && e.role === asking;
            const isInverted = inverted.has(e.id);
            const noTime = e.role !== undefined && e.timeMin === undefined;
            const time = timeText(e.timeMin);
            const schedule = e.schedule.kind === 'daily' ? '' : scheduleLabel(e.schedule);
            const name = [
              time,
              e.label,
              noTime ? t.noTime : '',
              schedule,
              isInverted ? vi.onboarding.editDay.inversionMark : '',
            ]
              .filter(Boolean)
              .join(', ');
            return (
              <li
                key={e.id}
                ref={(el) => {
                  if (el) items.current.set(e.id, el);
                  else items.current.delete(e.id);
                }}
                className={cx(s.item, (isCaret || isAsked) && s.caretItem, isAsked && s.asked, addedId === e.id && s.added)}
              >
                <button
                  type="button"
                  data-row
                  className={s.row}
                  aria-expanded={expanded}
                  aria-label={name}
                  onClick={() => toggle(e)}
                >
                  <span
                    className={cx(s.time, isInverted && s.inverted, noTime && s.noTime, flashId === e.id && s.flash)}
                    onAnimationEnd={() => setFlashId(null)}
                  >
                    {noTime ? t.noTimeMark : time}
                  </span>
                  <span className={cx(s.icon, e.role && s.bookendIcon)} aria-hidden="true">
                    {e.role ? (
                      <Icon name={e.role === 'wake' ? 'sunrise' : 'moon'} size={14} />
                    ) : (
                      <IconGlyph icon={shownIcon(e)} plain="dot" size={14} />
                    )}
                  </span>
                  <span className={s.labelCol}>
                    <span className={s.label}>{e.label}</span>
                    {schedule && <span className={s.meta}>{schedule}</span>}
                  </span>
                </button>
                {expanded && (
                  <div data-panel className={s.panel}>
                    {renderPanel(e, i)}
                  </div>
                )}
                {prompt?.id === e.id && renderPrompt(prompt)}
                {isCaret && caretLineShown && (
                  <p id={caretLineId} className={s.caretLine}>
                    {t.caret(e.label)}
                  </p>
                )}
              </li>
            );
          })}
        </ol>

        {/* Nothing to count or finish before the day has its two times. */}
        {!asking && (
          <>
            {/* One row at the end of the list: the count and its hint, then a small way on. With nothing
                told yet, the sample days take its place: "0 việc" says nothing, and Xong cannot go on. */}
            {!(onboarding && listedCount === 0) && (
            <div className={s.end}>
              <div className={s.endText}>
                <p className={s.count}>
                  {t.count(listedCount)}
                  {onboarding && listedCount > 0 && (
                    <svg key={listedCount} className={s.spark} viewBox="0 0 20 20" aria-hidden="true" focusable="false">
                      <path d="M10 2v5M10 13v5M2 10h5M13 10h5" />
                    </svg>
                  )}
                </p>
                {listedCount < FEW_LISTED && <p className={s.hint}>{t.fewHint}</p>}
              </div>
              {isRerun ? (
                <Button size="sm" block={false} className={s.done} onClick={toRerunRate}>
                  {sr.next}
                </Button>
              ) : isEditDay ? (
                <Button size="sm" block={false} className={s.done} onClick={() => nav.back()}>
                  {vi.common.done}
                </Button>
              ) : (
                <Button
                  size="sm"
                  block={false}
                  className={s.done}
                  missing={listedCount < MIN_LISTED ? t.finishMissing(MIN_LISTED - listedCount) : null}
                  onClick={finish}
                >
                  {t.finish}
                </Button>
              )}
            </div>
            )}

            {/* Only while the day is nearly empty: once it has a few entries, the user is telling it. */}
            {offersSamples && (
              <section className={s.samples} aria-labelledby={`${ids}-samples`}>
                <h2 id={`${ids}-samples`} ref={samplesTitleRef} tabIndex={-1} className={s.samplesTitle}>
                  {vi.onboarding.samples.title}
                </h2>
                <p className={s.samplesLead}>{vi.onboarding.samples.lead}</p>
                <div className={s.sampleGrid}>
                  {SAMPLE_KEYS.map((key) => (
                    <button key={key} type="button" className={s.sample} onClick={() => pickSample(key)}>
                      <span className={s.sampleIcon} aria-hidden="true">
                        <IconGlyph icon={SAMPLE_ICONS[key]} plain="dot" size={20} />
                      </span>
                      <span className={s.sampleName}>{vi.onboarding.samples.days[key]}</span>
                    </button>
                  ))}
                </div>
              </section>
            )}
          </>
        )}
      </div>

      {moreChips && (
        // Stays open for several picks: each one goes after the caret and leaves the sheet.
        <Sheet open title={t.chipsSheet} onClose={() => setMoreChips(false)}>
          <div className={s.chipSheet}>
            {chipGroups(entries).map((g) => (
              <ChipRow
                key={g.part}
                label={t.chipParts[g.part]}
                chips={g.chips.map((c) => ({ key: c.key, label: c.label }))}
                onPick={pickChip}
                lines={Infinity}
              />
            ))}
            <Button onClick={() => setMoreChips(false)}>{vi.common.done}</Button>
          </div>
        </Sheet>
      )}

      {reanchorId && (
        <ReanchorDialog
          entryId={reanchorId}
          onConfirm={(to) => archive(reanchorId, to)}
          onClose={() => setReanchorId(null)}
        />
      )}
    </Screen>
  );
}
