import { useRef, useState, type CSSProperties } from 'react';
import { paths, useNav } from '../../app/routes';
import { formatMin } from '../../copy/format';
import { lowerFirst } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { avoidStrokes, ROW_WINDOW_DAYS } from '../../domain/breakPlan';
import { completePlanTask, logAvoided } from '../../domain/breakCommands';
import { isDomainError } from '../../domain/errors';
import type { AppData, Id, PlanRow, TimelineItem } from '../../domain/types';
import { tap } from '../../platform/device';
import { apply, currentCtx, revertUndo } from '../../store/appStore';
import { useData, useSettings } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import { cx } from '../../ui/cx';
import { AvoidControl, Tally } from '../../ui/Tally';
import styles from './EntryRow.module.css';
import { atDailyCap, avoidHint, avoidToast, isDailyCapError, lineQ, pileLine } from './planLines';
import timeline from './Timeline.module.css';

export type EntryItem = Extract<TimelineItem, { kind: 'entry' }>;

/** One observed entry. Without a live break plan: a single button that opens /entry/:id, plus its prep
 *  lines (no control). With one (item.plan): plan mode, SPEC §13.5. */
export function EntryRow({ item }: { item: EntryItem }) {
  return item.plan ? <PlanEntryRow item={item} row={item.plan} /> : <PlainEntryRow item={item} />;
}

function PlainEntryRow({ item }: { item: EntryItem }) {
  const nav = useNav();
  const { entry, scheduledToday, gapBeforePx } = item;
  const time = entry.timeMin === undefined ? undefined : formatMin(entry.timeMin);
  const name = vi.today.entryName(
    time,
    entry.label,
    entry.rating ? vi.common.ratingSpoken[entry.rating] : undefined,
    scheduledToday,
  );

  return (
    // Padding (not margin) carries the gap so the spine segment runs through it.
    <li className={timeline.item} data-entry-id={entry.id} style={gapBeforePx > 0 ? { paddingTop: gapBeforePx } : undefined}>
      <button type="button" className={styles.row} aria-label={name} onClick={() => nav.go(paths.entry(entry.id))}>
        <span className={styles.time} aria-hidden="true">
          {time ? <time dateTime={time}>{time}</time> : null}
        </span>
        <span className={`${styles.node} ${scheduledToday ? '' : styles.hollow}`} aria-hidden="true" />
        <span className={`${styles.label} ${scheduledToday ? '' : styles.dim}`}>{entry.label}</span>
        <span className={styles.glyph} aria-hidden="true">
          {entry.rating ? vi.common.ratingGlyph[entry.rating] : null}
        </span>
      </button>
      <PrepLines item={item} />
    </li>
  );
}

function PrepLines({ item }: { item: EntryItem }) {
  return item.prepLines.map((p) => (
    <p key={p.habitId} className={styles.prep}>
      {vi.today.prepLine(lowerFirst(p.text))}
    </p>
  ));
}

const t = vi.breakPlan.row;

/** An observed '−' entry with a live plan: the label opens the plan sheet, the AvoidControl takes the
 *  rating column, Line P is the hollow Chì pile, Line Q the plan's next step. Mực and Chì only: Mực tím
 *  stays for what the user adds to the day (SPEC §13.1 color rule). DOM order: label, control, P, Q. */
function PlanEntryRow({ item, row }: { item: EntryItem; row: PlanRow }) {
  const nav = useNav();
  const data = useData();
  const settings = useSettings();
  const { entry, scheduledToday, gapBeforePx } = item;
  const left = settings.handedness === 'left';
  const time = entry.timeMin === undefined ? undefined : formatMin(entry.timeMin);
  const name = vi.today.entryName(
    time,
    entry.label,
    entry.rating ? vi.common.ratingSpoken[entry.rating] : undefined,
    scheduledToday,
    t.entryActive,
  );
  const statement = activeStatement(data, row.planId);
  const pile = pileLine(row, entry.label);
  const q = lineQ(row.line);

  const avoidRef = useRef<HTMLButtonElement>(null);
  const pileRef = useRef<HTMLDivElement>(null);
  // The stroke a tap just added draws in; strokes already there never animate again.
  const [drawKey, setDrawKey] = useState<string | undefined>(undefined);
  // The first avoidance swaps the hint text for the 24px strip. The line keeps the hint's height so a
  // tap never changes the row height (SPEC §13.5 "Row height budget").
  const [pileHold, setPileHold] = useState<number | null>(null);

  const onAvoid = () => {
    if (atDailyCap(row)) {
      showToast({ text: t.cap });
      return;
    }
    const hold = pile.kind === 'empty' ? (pileRef.current?.getBoundingClientRect().height ?? null) : null;
    // logAvoided appends exactly one event, so the new total is known before it runs.
    const text = avoidToast(row.total + 1, statement);
    let next: AppData;
    try {
      next = apply(logAvoided, { planId: row.planId }, { undoLabel: text });
    } catch (e) {
      if (isDailyCapError(e)) showToast({ text: t.cap });
      else if (!isDomainError(e)) throw e;
      // Any other refusal (the plan ended in another tab) leaves the row as it is.
      return;
    }
    // The logical day the command wrote to, even if it rolled over since this row rendered.
    const plan = next.breakPlans[row.planId];
    setDrawKey(plan ? avoidStrokes(plan, currentCtx().today, ROW_WINDOW_DAYS).at(-1)?.key : undefined);
    if (hold !== null && hold > 0) setPileHold(hold);
    tap(settings.haptics);
    // The toast is the announcement: no extra live region (SPEC §13.5).
    showToast({ text, actions: [{ label: vi.common.undo, onClick: () => revertUndo(), undo: true }] });
  };

  const onTask = (taskId: Id) => {
    try {
      apply(completePlanTask, { planId: row.planId, taskId });
    } catch (e) {
      if (isDomainError(e)) return;
      throw e;
    }
    showToast({ text: t.taskDone(entry.label) });
    // Line Q moves on to the next step or goes away with the checkbox that had focus.
    avoidRef.current?.focus({ preventScroll: true });
  };

  return (
    <li
      className={cx(timeline.item, left && styles.left)}
      data-entry-id={entry.id}
      data-plan-id={row.planId}
      style={gapBeforePx > 0 ? { paddingTop: gapBeforePx } : undefined}
    >
      <div className={styles.plan}>
        {/* Left-handed, the control takes the time column, so the time is left out as on habit rows. */}
        {!left && time ? (
          <time className={styles.planTime} dateTime={time} aria-hidden="true">
            {time}
          </time>
        ) : null}
        <span className={cx(styles.node, styles.planNode, !scheduledToday && styles.hollow)} aria-hidden="true" />

        <button
          type="button"
          className={styles.planLabel}
          aria-label={name}
          onClick={() => nav.go(paths.breakPlan(row.planId))}
        >
          <span className={cx(styles.label, !scheduledToday && styles.dim)}>{entry.label}</span>
        </button>

        <span className={styles.avoid} data-avoid-slot="">
          <AvoidControl
            ref={avoidRef}
            label={t.avoidName(entry.label)}
            hint={avoidHint(row.today)}
            onPress={onAvoid}
          />
        </span>

        <div className={styles.planLines}>
          <div
            ref={pileRef}
            className={styles.pile}
            style={pileHold ? ({ minBlockSize: `${Math.round(pileHold)}px` } as CSSProperties) : undefined}
          >
            {pile.kind === 'strip' ? (
              <Tally
                strokes={row.strokes}
                size="strip"
                ink="pencil"
                label={pile.name}
                drawKey={drawKey}
                count={
                  <span className={styles.pileCount} aria-hidden="true">
                    {pile.count}
                  </span>
                }
              />
            ) : (
              <p className={styles.pileEmpty}>{pile.text}</p>
            )}
          </div>

          {q?.kind === 'task' ? (
            <label className={styles.planTask}>
              <input type="checkbox" checked={false} onChange={() => onTask(q.taskId)} />
              <span>{q.text}</span>
            </label>
          ) : q ? (
            <button
              type="button"
              className={styles.planLine}
              onClick={() => nav.go(q.kind === 'check' ? paths.breakPlan(row.planId) : paths.breakReflect(row.planId))}
            >
              {q.text}
            </button>
          ) : null}
        </div>
      </div>
      <PrepLines item={item} />
    </li>
  );
}

/** The plan's identity statement when it names an active identity, for the "đúng với người …" toast. */
function activeStatement(data: AppData, planId: Id): string | undefined {
  const plan = data.breakPlans[planId];
  const identity = plan?.identityId ? data.identities[plan.identityId] : undefined;
  return identity && !identity.archivedAt ? identity.statement : undefined;
}
