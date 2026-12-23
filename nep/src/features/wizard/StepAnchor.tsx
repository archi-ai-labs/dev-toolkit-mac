import { useEffect, useId, useMemo, useRef, useState, type ReactNode } from 'react';
import { paths, useNav } from '../../app/routes';
import { formatMin, scheduleLabel, weekdayList } from '../../copy/format';
import { clause, lowerFirst, reasonLine } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { anchorEnd, anchorLocation, dayStacks, sameRef, stackTail } from '../../domain/anchors';
import { updateEntry } from '../../domain/commands';
import { validateStep } from '../../domain/draft';
import { currentLevel, DAILY, intersectSchedules } from '../../domain/schedule';
import { samePlace } from '../../domain/text';
import type { AnchorRef, AppData, Candidate, DraftWarning, HabitDraft, Id, Schedule } from '../../domain/types';
import { apply } from '../../store/appStore';
import { dismissWarning, patchDraft } from '../../store/draftStore';
import { useAnchorCandidates } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { Field, Segmented, TextInput, TimeInput } from '../../ui/Field';
import { describedBy, missingText } from './helpers';
import { Prompt, SentenceCard, WizardScreen, type StepFrame } from './parts';
import shared from './shared.module.css';
import s from './Wizard.module.css';

type RowKind = 'ranked' | 'override' | 'unavailable';
interface Row {
  c: Candidate;
  kind: RowKind;
  key: string;
}
interface Action {
  label: string;
  onClick: () => void;
}

const BEST_COUNT = 3;
/** Warnings about the chosen anchor; choosing another anchor asks them afresh. */
const ANCHOR_WARNINGS: readonly string[] = ['vagueAnchor', 'frequencyGap', 'chaining'];

const refKey = (r: AnchorRef) => `${r.type}:${r.id}`;

/** "Phù hợp nhất" = top 3 by score; everything else in day order, unavailable rows included. */
function buildRows(c: { ranked: Candidate[]; needsOverride: Candidate[]; unavailable: Candidate[] }, data: AppData) {
  const order = new Map<string, number>();
  for (const { entry, habits } of dayStacks(data)) {
    order.set(refKey({ type: 'entry', id: entry.id }), order.size);
    for (const h of habits) order.set(refKey({ type: 'habit', id: h.id }), order.size);
  }
  const at = (r: Row) => order.get(r.key) ?? Number.MAX_SAFE_INTEGER;
  const as = (kind: RowKind) => (cand: Candidate): Row => ({ c: cand, kind, key: refKey(cand.ref) });
  const best = c.ranked.slice(0, BEST_COUNT).map(as('ranked'));
  const others = [
    ...c.ranked.slice(BEST_COUNT).map(as('ranked')),
    ...c.needsOverride.map(as('override')),
    ...c.unavailable.map(as('unavailable')),
  ].sort((a, b) => at(a) - at(b));
  return { best, others };
}

/** "ngày làm việc", "cuối tuần"; day lists ("T2, T4") keep their capitals. */
const scheduleWord = (sch: Schedule) => (sch.kind === 'custom' ? scheduleLabel(sch) : lowerFirst(scheduleLabel(sch)));

const timeText = (c: Candidate) => (c.timeMin === undefined ? undefined : formatMin(c.timeMin));

const rowLabel = (c: Candidate) => (c.kind === 'habit' ? vi.wizard.anchor.habitLabel(c.label) : c.label);

/** W-anchor: picker, collapsed prefill, interruptions, place and time. Re-anchor mode is this step
 *  alone. SPEC §4 W-anchor. */
export function StepAnchor({ frame }: { frame: StepFrame }) {
  const { draft, data, today } = frame;
  const t = vi.wizard.anchor;
  const { go } = useNav();
  const baseId = useId();
  const reanchor = draft.mode === 'reanchor';
  const moving = reanchor && draft.reanchorHabitId ? data.habits[draft.reanchorHabitId] : undefined;

  // Ranking inputs stay as they were when the step opened, so rows never jump under the finger:
  // choosing a row or typing the place changes draft.location, which is worth +2. Only "Thường vội"
  // and a schedule change re-rank. The rushed mark stays on the anchor it was given to.
  const [rankLocation] = useState(draft.location);
  const [rushedRef, setRushedRef] = useState<AnchorRef | null>(() =>
    draft.anchorRushed && draft.anchor ? draft.anchor : null,
  );
  const rankDraft = useMemo<HabitDraft>(
    () => ({
      mode: draft.mode,
      reanchorHabitId: draft.reanchorHabitId,
      behavior: draft.behavior,
      schedule: draft.schedule,
      location: rankLocation,
      anchor: rushedRef ?? undefined,
      anchorRushed: rushedRef !== null,
      laws: {},
      dismissed: [],
      startedAt: draft.startedAt,
    }),
    [draft.mode, draft.reanchorHabitId, draft.behavior, draft.schedule, draft.startedAt, rankLocation, rushedRef],
  );
  const candidates = useAnchorCandidates(rankDraft);
  const rows = useMemo(() => (candidates ? buildRows(candidates, data) : { best: [], others: [] }), [candidates, data]);

  const selectedKey = draft.anchor ? refKey(draft.anchor) : undefined;
  const selected = [...rows.best, ...rows.others].find((r) => r.key === selectedKey);
  const usable = !!selected && selected.kind !== 'unavailable';
  const anchor = usable ? draft.anchor : undefined;

  // Prefilled anchors start collapsed; re-anchoring is about choosing again, so it starts open.
  const [expanded, setExpanded] = useState(() => !usable || reanchor);
  const [editing, setEditing] = useState<Id | null>(null);
  const [whyOpen, setWhyOpen] = useState<string | null>(null);
  const pickerRef = useRef<HTMLDivElement>(null);
  const collapsedRef = useRef<HTMLDivElement>(null);
  const [focusRequest, setFocusRequest] = useState(0);

  // Focus goes to the choice once the next render is on screen: the checked radio in the picker, or
  // "Đổi" while the choice is collapsed. Only when the control that had it is gone: a Tab out of the
  // label editor has already put focus where the user wanted it.
  useEffect(() => {
    if (focusRequest === 0) return;
    const active = document.activeElement;
    if (active && active !== document.body && active.isConnected) return;
    const picker = pickerRef.current;
    const target =
      picker?.querySelector<HTMLInputElement>('input[type="radio"]:checked') ??
      picker?.querySelector<HTMLInputElement>('input[type="radio"]') ??
      collapsedRef.current?.querySelector<HTMLButtonElement>('button');
    target?.focus();
  }, [focusRequest]);
  const focusPicker = () => setFocusRequest((n) => n + 1);

  const v = validateStep('anchor', draft, data, today);
  const missing = missingText(draft.anchor && !usable ? 'anchor' : v.missing);
  const warning = anchor ? v.warning : undefined;

  const select = (ref: AnchorRef) => {
    if (sameRef(ref, draft.anchor)) return;
    const prevLocation = draft.anchor ? anchorLocation(data, draft.anchor) : undefined;
    const untouched = !draft.location?.trim() || samePlace(draft.location, prevLocation);
    patchDraft({
      anchor: ref,
      anchorRushed: undefined,
      // A time set for the previous anchor would not fit the new one; back on the habit's own anchor,
      // its own time returns.
      timeMin: moving && sameRef(ref, moving.anchor) ? moving.timeMin : undefined,
      dismissed: draft.dismissed.filter((code) => !ANCHOR_WARNINGS.includes(code)),
      ...(untouched ? { location: anchorLocation(data, ref) } : {}),
    });
    setEditing(null);
  };

  const clearChoice = () => {
    patchDraft({ anchor: undefined, anchorRushed: undefined });
    setEditing(null);
    setExpanded(true);
    focusPicker();
  };

  const onNext = () => {
    // Tiếp with an interruption on screen is the keep answer.
    if (warning) dismissWarning(warning.code);
    frame.next();
  };

  const interruption = warning ? describeWarning(warning) : null;

  function describeWarning(w: DraftWarning): { text: string; actions: Action[] } | null {
    // An answer removes the prompt and the button that had focus; focus returns to the choice.
    const answer = (fn: () => void) => () => {
      fn();
      focusPicker();
    };
    const keep = answer(() => dismissWarning(w.code));
    switch (w.code) {
      case 'vagueAnchor': {
        const entryId = anchor?.type === 'entry' ? anchor.id : undefined;
        return {
          text: t.vague(w.label),
          actions: [
            ...(entryId ? [{ label: t.editEntry, onClick: () => setEditing(entryId) }] : []),
            { label: t.keepChoice, onClick: keep },
          ],
        };
      }
      case 'frequencyGap': {
        const only = intersectSchedules(w.anchorSchedule, draft.schedule ?? DAILY);
        return {
          text: t.frequencyGap(weekdayList(w.days)),
          actions: [
            ...(only ? [{ label: t.onlyOn(scheduleWord(only)), onClick: answer(() => patchDraft({ schedule: only })) }] : []),
            { label: t.pickOther, onClick: clearChoice },
            { label: t.keepChoice, onClick: keep },
          ],
        };
      }
      case 'chaining': {
        const tail = currentLevel(w.tail, today).text;
        return {
          text: t.chaining(w.anchorLabel, tail),
          actions: [
            { label: t.chainAfterTail(tail), onClick: answer(() => select({ type: 'habit', id: w.tail.id })) },
            { label: t.keepAnchor(w.anchorLabel), onClick: keep },
          ],
        };
      }
      default:
        return null;
    }
  }

  // Where the new habit will stand when it goes after an existing stack (no prompt for it, or kept).
  const tail = anchor ? stackTail(data, anchor, draft.reanchorHabitId) : undefined;
  const unchanged = !!moving && sameRef(anchor, moving.anchor);
  const chainNote =
    tail && warning?.code !== 'chaining' && !unchanged ? t.standsAfter(currentLevel(tail, today).text) : null;

  const warningId = `${baseId}-warning`;
  const under = (
    <>
      {editing && selected && (
        <LabelEditor
          entryId={editing}
          label={selected.c.label}
          onDone={() => {
            setEditing(null);
            focusPicker();
          }}
        />
      )}
      {interruption && (
        <Prompt id={warningId} text={interruption.text} live={false}>
          {interruption.actions.map((a) => (
            <Button key={a.label} variant="text" onClick={a.onClick}>
              {a.label}
            </Button>
          ))}
        </Prompt>
      )}
      {chainNote && <p className={shared.note}>{chainNote}</p>}
    </>
  );
  const hasUnder = !!(editing || interruption || chainNote);

  const name = `${baseId}-anchor`;
  const renderRow = (row: Row) => (
    <CandidateRow
      key={row.key}
      id={`${baseId}-${row.key}`}
      row={row}
      name={name}
      checked={row.key === selectedKey}
      whyOpen={whyOpen === row.key}
      onSelect={() => select(row.c.ref)}
      onToggleWhy={() => setWhyOpen((k) => (k === row.key ? null : row.key))}
      describedBy={row.key === selectedKey && interruption ? warningId : undefined}
    >
      {row.key === selectedKey && usable && hasUnder ? under : null}
    </CandidateRow>
  );

  const picker = (
    <div ref={pickerRef}>
      {rows.best.length > 0 ? (
        <fieldset className={cx(shared.group, s.group)}>
          <legend className={shared.legend}>{rushedRef ? t.bestRushed : t.best}</legend>
          <ul className={shared.list}>{rows.best.map(renderRow)}</ul>
        </fieldset>
      ) : (
        <div className={s.noEligible}>
          <p className={s.noEligibleText}>{t.noEligible}</p>
          <Button variant="secondary" size="sm" onClick={() => go(paths.editDay)}>
            {t.addEntry}
          </Button>
        </div>
      )}
      {rows.others.length > 0 && (
        <fieldset className={cx(shared.group, s.group)}>
          <legend className={shared.legend}>{t.others}</legend>
          <ul className={shared.list}>{rows.others.map(renderRow)}</ul>
        </fieldset>
      )}
    </div>
  );

  const collapsedId = `${baseId}-collapsed`;
  const collapsed = selected && (
    <div>
      <div ref={collapsedRef} className={s.collapsed}>
        <p id={collapsedId} className={s.collapsedText}>
          {t.attachedTo(rowLabel(selected.c), timeText(selected.c))}
        </p>
        <Button
          variant="text"
          aria-describedby={collapsedId}
          onClick={() => {
            setExpanded(true);
            focusPicker();
          }}
        >
          {t.change}
        </Button>
      </div>
      {hasUnder && <div className={s.collapsedUnder}>{under}</div>}
    </div>
  );

  // "Thường vội" re-ranks and opens the picker on the alternatives; focus stays on the answer.
  const onRushed = (rushed: boolean) => {
    if (rushed) {
      setRushedRef(draft.anchor ?? null);
      setExpanded(true);
    } else if (rushedRef && sameRef(rushedRef, draft.anchor)) {
      setRushedRef(null);
    }
  };

  const footer = (
    <AnchorFooter draft={draft} data={data} anchor={anchor} missing={missing} onNext={onNext} onRushed={onRushed} />
  );

  return (
    <WizardScreen title={t.title} header={frame.header} footer={footer}>
      <SentenceCard draft={draft} data={data} today={today} />
      <p role="status" className="visually-hidden">
        {interruption?.text ?? ''}
      </p>
      {!expanded && usable ? collapsed : picker}
    </WizardScreen>
  );
}

/** Ở đâu, Lúc, the spare-time question and Tiếp, pinned above the keyboard. */
function AnchorFooter(props: {
  draft: HabitDraft;
  data: AppData;
  anchor: AnchorRef | undefined;
  missing: string | null;
  onNext: () => void;
  onRushed: (rushed: boolean) => void;
}) {
  const { draft, data, anchor } = props;
  const t = vi.wizard.anchor;
  const baseId = useId();
  const locationId = `${baseId}-location`;
  const differsId = `${baseId}-differs`;
  const timeId = `${baseId}-time`;

  const location = draft.location ?? '';
  const anchorPlace = anchor ? anchorLocation(data, anchor) : undefined;
  const differs = !!anchorPlace && clause(location) !== '' && !samePlace(location, anchorPlace);
  const anchorTime = anchor ? anchorEnd(data, anchor) : undefined;
  const rushed = draft.anchorRushed === true ? 'rushed' : draft.anchorRushed === false ? 'spare' : null;

  return (
    <>
      <div className={s.inline}>
        <label htmlFor={locationId} className={s.inlineLabel}>
          {t.locationLabel}
        </label>
        <TextInput
          id={locationId}
          value={location}
          autoComplete="off"
          enterKeyHint="done"
          aria-describedby={describedBy(differs && differsId)}
          onChange={(e) => patchDraft({ location: e.target.value })}
        />
      </div>
      {differs && anchorPlace && (
        <div className={s.footerNote}>
          <p id={differsId} className={shared.note}>
            {t.locationDiffers(clause(location), anchorPlace)}
          </p>
          <Button variant="text" onClick={() => patchDraft({ location: anchorPlace })}>
            {t.useAnchorLocation(anchorPlace)}
          </Button>
        </div>
      )}
      {anchor && (
        <>
          <div className={s.inline}>
            <label htmlFor={timeId} className={s.inlineLabel}>
              {t.timeLabel}
            </label>
            <div className={s.timeRow}>
              <TimeInput
                id={timeId}
                value={draft.timeMin ?? anchorTime}
                // Typing the anchor's own time is the same as following it.
                onChange={(m) => patchDraft({ timeMin: m === undefined || m === anchorTime ? undefined : m })}
              />
              {draft.timeMin !== undefined ? (
                <Button variant="text" onClick={() => patchDraft({ timeMin: undefined })}>
                  {t.followAnchor}
                </Button>
              ) : anchorTime !== undefined ? (
                <span className={s.follow}>{t.followAnchor}</span>
              ) : null}
            </div>
          </div>
          <Segmented
            label={t.spareQuestion}
            options={[
              { value: 'spare', label: t.spareYes },
              { value: 'rushed', label: t.spareRushed },
            ]}
            value={rushed}
            onChange={(value) => {
              patchDraft({ anchorRushed: value === 'rushed' });
              props.onRushed(value === 'rushed');
            }}
          />
        </>
      )}
      <Button missing={props.missing} onClick={props.onNext}>
        {vi.common.next}
      </Button>
    </>
  );
}

/** Why an unavailable row cannot carry a habit: after sleep, an entry being cut down (a live break
 *  plan, SPEC §13.6), or a habit not yet consistent (described by its age while it is young). */
function unavailableWhy(c: Candidate): string {
  const t = vi.wizard.anchor;
  const k = c.consistency;
  if (c.reasons.includes('sleep')) return t.afterSleep;
  if (c.reasons.includes('breakPlan')) return t.unavailableBreak(c.label);
  if (k && !k.full) return t.notConsistentYoung(c.label, k.window, k.needed);
  return t.notConsistent(c.label, k?.done ?? 0, k?.window ?? 0, k?.needed ?? 0);
}

/** A radio row (ranked, or selectable despite a frequency gap) or a greyed unavailable row whose tap
 *  reveals why it cannot carry a habit yet. */
function CandidateRow(props: {
  id: string;
  row: Row;
  name: string;
  checked: boolean;
  whyOpen: boolean;
  onSelect: () => void;
  onToggleWhy: () => void;
  describedBy?: string;
  children?: ReactNode;
}) {
  const t = vi.wizard.anchor;
  const { row, id } = props;
  const { c } = row;
  const time = timeText(c) ?? '';
  const timeEl = (
    <span id={`${id}-time`} className={cx('time-box', s.time)}>
      {time}
    </span>
  );
  const labelEl = (
    <span id={`${id}-label`} className={s.rowLabel}>
      {rowLabel(c)}
    </span>
  );

  if (row.kind === 'unavailable') {
    const why = unavailableWhy(c);
    return (
      <li>
        <button
          type="button"
          className={cx(shared.row, s.row, s.dim)}
          aria-expanded={props.whyOpen}
          aria-controls={`${id}-why`}
          onClick={props.onToggleWhy}
        >
          <span className={s.blank} aria-hidden="true" />
          {timeEl}
          <span className={s.rowText}>
            {labelEl}
            <span id={`${id}-why`} className={s.rowWhy} hidden={!props.whyOpen}>
              {why}
            </span>
          </span>
        </button>
      </li>
    );
  }

  const reason = row.kind === 'override' ? t.notOn(weekdayList(c.gap)) : reasonLine(c);
  return (
    <li>
      <label className={cx(shared.row, s.row, row.kind === 'override' && s.dim)}>
        <input
          type="radio"
          className={shared.radio}
          name={props.name}
          checked={props.checked}
          onChange={props.onSelect}
          aria-labelledby={time ? `${id}-time ${id}-label` : `${id}-label`}
          aria-describedby={describedBy(reason && `${id}-reason`, props.describedBy)}
        />
        <span className={shared.dot} aria-hidden="true" />
        {timeEl}
        <span className={s.rowText}>
          {labelEl}
          {reason && (
            <span id={`${id}-reason`} className={s.rowReason}>
              {reason}
            </span>
          )}
        </span>
      </label>
      {props.children && <div className={s.under}>{props.children}</div>}
    </li>
  );
}

/** "Sửa việc này" for a vague anchor: the entry's label, edited in place and saved on blur or Enter. */
function LabelEditor(props: { entryId: Id; label: string; onDone: () => void }) {
  const [value, setValue] = useState(props.label);
  const inputRef = useRef<HTMLInputElement>(null);
  const cancelled = useRef(false);

  useEffect(() => {
    inputRef.current?.focus();
    inputRef.current?.select();
  }, []);

  const finish = () => {
    const label = value.trim();
    if (!cancelled.current && label && label !== props.label) {
      apply(updateEntry, { id: props.entryId, patch: { label } });
    }
    props.onDone();
  };

  return (
    <Field label={vi.wizard.anchor.entryLabelField}>
      {(c) => (
        <TextInput
          {...c}
          ref={inputRef}
          value={value}
          autoComplete="off"
          enterKeyHint="done"
          onChange={(e) => setValue(e.target.value)}
          onBlur={finish}
          onKeyDown={(e) => {
            if (e.key === 'Enter' || e.key === 'Escape') {
              e.preventDefault();
              cancelled.current = e.key === 'Escape';
              e.currentTarget.blur();
            }
          }}
        />
      )}
    </Field>
  );
}
