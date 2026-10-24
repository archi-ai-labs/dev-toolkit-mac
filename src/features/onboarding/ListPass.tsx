import {
  useEffect,
  useId,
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
} from '../../domain/commands';
import { isDomainError } from '../../domain/errors';
import { beforeWake, outOfOrder, ratingCounts, sleepEntry, timeInversions, wakeEntry } from '../../domain/scorecard';
import { latestRun } from '../../domain/scorecardRuns';
import { lowerFirst, parseTimedLine, splitCompound } from '../../domain/text';
import type { AnchorRef, AppData, Id, Minute, ScorecardEntry } from '../../domain/types';
import { prefersReducedMotion } from '../../platform/env';
import { newId } from '../../platform/ids';
import { apply, revertUndo, useAppStore } from '../../store/appStore';
import { useSortedEntries } from '../../store/selectors';
import { dismissToast, showToast } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { ChipRow, Field, TextInput } from '../../ui/Field';
import { Screen, StepHeader } from '../../ui/Layout';
import { rerunBaseNow } from '../scorecard/rerun';
import { chipByKey, chipsFor } from './chips';
import { EntryEditor } from './EntryEditor';
import { markRateOpenedFromList, useStepTo } from './flow';
import { ReanchorDialog } from './ReanchorDialog';
import s from './ListPass.module.css';

const MIN_LISTED = 3;
const FEW_LISTED = 8;

/** Where the user was when the prompt appeared decides where focus goes once it is answered. */
type PromptSource = 'add' | 'edit';
type Prompt =
  | { kind: 'compound'; id: Id; first: string; second: string; source: PromptSource }
  | { kind: 'order'; id: Id; aboveId: Id; source: PromptSource }
  /** The time is earlier than the wake bookend, which nothing can move above: offer the wake time. */
  | { kind: 'wake'; id: Id; wakeId: Id; source: PromptSource };

type FocusTarget = { id: Id; action: 'panel' | 'row' | 'up' | 'down' };

const isPlainEnter = (e: KeyboardEvent) => e.key === 'Enter' && !e.nativeEvent.isComposing && e.keyCode !== 229;
const timeText = (min: Minute | undefined) => (min === undefined ? '' : formatMin(min));

function compoundPrompt(data: AppData, id: Id, source: PromptSource): Prompt | null {
  const entry = data.entries[id];
  const parts = entry ? splitCompound(entry.label) : null;
  return parts ? { kind: 'compound', id, first: parts[0], second: parts[1], source } : null;
}

function orderPrompt(data: AppData, id: Id, source: PromptSource): Prompt | null {
  const entry = data.entries[id];
  // Bookends never move, so asking would offer a no-op.
  if (!entry || entry.role || entry.timeMin === undefined) return null;
  const hit = outOfOrder(data.entries, id, data.settings.dayStartMin);
  return hit ? { kind: 'order', id, aboveId: hit.above, source } : wakePrompt(data, id, source);
}

function wakePrompt(data: AppData, id: Id, source: PromptSource): Prompt | null {
  const wake = beforeWake(data.entries, id, data.settings.dayStartMin);
  return wake ? { kind: 'wake', id, wakeId: wake.wakeId, source } : null;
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
  const [expandedId, setExpandedId] = useState<Id | null>(null);
  const [editingId, setEditingId] = useState<Id | null>(null);
  const [prompt, setPrompt] = useState<Prompt | null>(null);
  const [text, setText] = useState('');
  const [reanchorId, setReanchorId] = useState<Id | null>(null);

  const inputRef = useRef<HTMLInputElement>(null);
  const inputFocused = useRef(false);
  const items = useRef(new Map<Id, HTMLLIElement>());
  const footerRef = useRef<HTMLDivElement>(null);
  const footerHeight = useElementHeight(footerRef);
  const pendingFocus = useRef<FocusTarget | null>(null);
  const pendingScroll = useRef<Id | null>(null);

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
          ? li?.querySelector<HTMLElement>(`[data-action="${focus.action}"] button`)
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

  const caret = resolveCaret(entries, caretId);
  const listedCount = entries.filter((e) => !e.role).length;
  const chips = useMemo(() => chipsFor(entries, caret?.id, dayStartMin), [entries, caret?.id, dayStartMin]);
  // The re-run lead never carries the counts: S1 retells the day before anything is rated again.
  const counts = useMemo(() => (props.mode === 'editDay' ? ratingCounts(allEntries) : null), [props.mode, allEntries]);
  const inverted = useMemo(
    () => new Set(isEditDay ? timeInversions(allEntries, dayStartMin) : []),
    [isEditDay, allEntries, dayStartMin],
  );

  const moveCaretTo = (id: Id) => {
    setCaretId(id);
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

  // ----- adding -----

  const submit = () => {
    const raw = text.trim();
    if (!raw) return;
    const { label, timeMin } = parseTimedLine(raw);
    if (!label) return; // only a time was typed; keep it in the field
    const id = newId();
    const data = apply(addEntry, { id, label, timeMin, afterId: caret?.id });
    setText('');
    moveCaretTo(id);
    setPrompt(compoundPrompt(data, id, 'add') ?? orderPrompt(data, id, 'add'));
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
    setPrompt(compoundPrompt(data, secondId, p.source) ?? orderPrompt(data, p.id, p.source));
    focusAfterPrompt(p);
  };

  const keepWhole = (p: Extract<Prompt, { kind: 'compound' }>) => {
    setPrompt(orderPrompt(useAppStore.getState().data, p.id, p.source));
    focusAfterPrompt(p);
  };

  const placeByTime = (p: Extract<Prompt, { kind: 'order' }>) => {
    const data = apply(placeEntryByTime, { id: p.id });
    // Placed right after the wake bookend, the time can still be earlier than waking up.
    setPrompt(wakePrompt(data, p.id, p.source));
    pendingScroll.current = p.id;
    focusAfterPrompt(p);
  };

  const moveWake = (p: Extract<Prompt, { kind: 'wake' }>) => {
    const timeMin = useAppStore.getState().data.entries[p.id]?.timeMin;
    if (timeMin !== undefined) apply(updateEntry, { id: p.wakeId, patch: { timeMin } });
    setPrompt(null);
    focusAfterPrompt(p);
  };

  const keepOrder = (p: Extract<Prompt, { kind: 'order' | 'wake' }>) => {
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
    setPrompt(orderPrompt(useAppStore.getState().data, id, 'edit'));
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
    const time = timeText(allEntries[p.id]?.timeMin);
    if (p.kind === 'wake') {
      const wake = allEntries[p.wakeId];
      return t.beforeWake(time, wake?.label ?? '', timeText(wake?.timeMin));
    }
    return t.outOfOrder(time, timeText(allEntries[p.aboveId]?.timeMin));
  };

  // What the footer's live region says. A new row and its prompt mount in the same commit, and a live
  // region inserted together with its text is not announced, so the region lives next to the input.
  const announcement = prompt ? [promptText(prompt), prompt.kind === 'compound' ? t.compoundHelp : ''].join(' ').trim() : '';

  const renderPrompt = (p: Prompt) => (
    <div className={s.prompt} onMouseDown={keepKeyboard}>
      <div>
        <p className={s.promptText}>{promptText(p)}</p>
        {p.kind === 'compound' && <p className={s.promptHelp}>{t.compoundHelp}</p>}
      </div>
      <div className={s.actions}>
        {p.kind === 'compound' ? (
          <>
            <Button variant="text" onClick={() => split(p)}>
              {t.split}
            </Button>
            <Button variant="text" onClick={() => keepWhole(p)}>
              {vi.common.keep}
            </Button>
          </>
        ) : (
          <>
            <Button variant="text" onClick={() => (p.kind === 'order' ? placeByTime(p) : moveWake(p))}>
              {p.kind === 'order' ? t.move : t.moveWake}
            </Button>
            <Button variant="text" onClick={() => keepOrder(p)}>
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
    // Never across a bookend: the wake entry stays first, the sleep entry last.
    const canUp = entries[i - 1] !== undefined && entries[i - 1]?.role !== 'wake';
    const canDown = entries[i + 1] !== undefined && entries[i + 1]?.role !== 'sleep';
    return (
      <div className={s.actions}>
        <Button variant="text" onClick={() => startEdit(e)}>
          {vi.common.edit}
        </Button>
        {canUp && (
          <span data-action="up">
            <Button variant="text" onClick={() => move(e, 'up')}>
              {vi.common.up}
            </Button>
          </span>
        )}
        {canDown && (
          <span data-action="down">
            <Button variant="text" onClick={() => move(e, 'down')}>
              {vi.common.down}
            </Button>
          </span>
        )}
        <Button variant="text" onClick={() => addAfter(e)}>
          {t.addAfter}
        </Button>
        <Button variant="text" onClick={() => remove(e)}>
          {vi.common.remove}
        </Button>
      </div>
    );
  };

  const header = isRerun ? (
    <StepHeader step={1} total={2} onBack={() => nav.back(paths.identities)} />
  ) : isEditDay ? (
    <StepHeader onBack={() => nav.back()} />
  ) : (
    <StepHeader step={1} total={3} onBack={() => stepTo('welcome')} />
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

  const footer = (
    <div ref={footerRef} className={s.footer}>
      {chips.length > 0 && (
        <div onMouseDown={keepKeyboard}>
          <ChipRow label={t.chipsLabel} chips={chips.map((c) => ({ key: c.key, label: c.label }))} onPick={pickChip} />
        </div>
      )}
      <Field label={t.inputLabel} hideLabel hint={t.inputHint}>
        {(c) => (
          <TextInput
            {...c}
            ref={inputRef}
            aria-describedby={
              [c['aria-describedby'], caret ? caretLineId : undefined].filter(Boolean).join(' ') || undefined
            }
            value={text}
            placeholder={t.inputPlaceholder}
            enterKeyHint="next"
            autoComplete="off"
            autoCapitalize="sentences"
            onChange={(e) => setText(e.target.value)}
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
      lead={lead}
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

        <ol className={s.list} aria-label={t.listLabel}>
          {entries.map((e, i) => {
            const expanded = expandedId === e.id;
            const isCaret = caret?.id === e.id;
            const isInverted = inverted.has(e.id);
            const time = timeText(e.timeMin);
            const schedule = e.schedule.kind === 'daily' ? '' : scheduleLabel(e.schedule);
            const name = [time, e.label, schedule, isInverted ? vi.onboarding.editDay.inversionMark : '']
              .filter(Boolean)
              .join(', ');
            return (
              <li
                key={e.id}
                ref={(el) => {
                  if (el) items.current.set(e.id, el);
                  else items.current.delete(e.id);
                }}
                className={cx(s.item, isCaret && s.caretItem)}
              >
                <button
                  type="button"
                  data-row
                  className={s.row}
                  aria-expanded={expanded}
                  aria-label={name}
                  onClick={() => toggle(e)}
                >
                  <span className={cx(s.time, isInverted && s.inverted)}>{time}</span>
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
                {isCaret && (
                  <p id={caretLineId} className={s.caretLine}>
                    {t.caret(e.label)}
                  </p>
                )}
              </li>
            );
          })}
        </ol>

        <p className={s.count}>{t.count(listedCount)}</p>
        {listedCount < FEW_LISTED && <p className={s.hint}>{t.fewHint}</p>}

        <div className={s.primary}>
          {isRerun ? (
            <Button variant="primary" onClick={toRerunRate}>
              {sr.next}
            </Button>
          ) : isEditDay ? (
            <Button variant="primary" onClick={() => nav.back()}>
              {vi.common.done}
            </Button>
          ) : (
            <Button variant="primary" missing={listedCount < MIN_LISTED ? t.finishMissing : null} onClick={finish}>
              {t.finish}
            </Button>
          )}
        </div>
      </div>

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
