import { useId, useRef, type CSSProperties } from 'react';
import { paths, useNav } from '../../app/routes';
import { formatMin } from '../../copy/format';
import { lowerFirst } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { shownIcon, type EntryIcon } from '../../domain/activityIcon';
import { completePlanTask, logAvoided } from '../../domain/breakCommands';
import { isDomainError } from '../../domain/errors';
import type { AppData, Id, PlanRow, TimelineItem } from '../../domain/types';
import { tap } from '../../platform/device';
import { playCue } from '../../platform/sound';
import { apply, revertUndo } from '../../store/appStore';
import { useData, useSettings } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import { cx } from '../../ui/cx';
import { ActivityGlyph } from '../../ui/activityIcons';
import { Icon } from '../../ui/Icon';
import styles from './EntryRow.module.css';
import { atDailyCap, avoidHint, avoidToast, isDailyCapError, lineQ, statusLine } from './planLines';
import timeline from './Timeline.module.css';

export type EntryItem = Extract<TimelineItem, { kind: 'entry' }>;

/** One observed entry. Without a live break plan: a single button that opens /entry/:id, plus its prep
 *  lines (no control). The rating is in the button's name only: the + = − glyph read as noise
 *  (2026-10-24). `marked` adds the "+ Thói quen" pill of a day with no habit yet. With a live plan
 *  (item.plan): plan mode, SPEC §13.5, never marked. */
export function EntryRow(props: { item: EntryItem; past?: boolean; marked?: boolean; onMark?: (entryId: Id) => void }) {
  const { item, past = false, marked = false, onMark } = props;
  return item.plan ? (
    <PlanEntryRow item={item} row={item.plan} past={past} />
  ) : (
    <PlainEntryRow item={item} past={past} marked={marked} onMark={onMark} />
  );
}

/** Rows above the now line (`past`): the spine segment is drawn as time gone by, the node or icon in Mực
 *  tím and the label in Chì, so the rest of the day stands out. The bookends start and end the day: a
 *  larger sun or moon, a tag over the label, and the label in Mực whatever the hour. */
function PlainEntryRow(props: { item: EntryItem; past: boolean; marked: boolean; onMark?: (entryId: Id) => void }) {
  const { item, past, marked, onMark } = props;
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
    // Padding (not margin) carries the gap so the spine segment runs through it. data-time places the
    // sky (useSky).
    <li
      className={cx(
        timeline.item,
        entry.role && styles.bookend,
        entry.role === 'sleep' && styles.dayEnd,
        past && timeline.past,
        marked && styles.marked,
      )}
      data-entry-id={entry.id}
      data-time={entry.timeMin}
      data-past={past ? '' : undefined}
      style={gapBeforePx > 0 ? ({ paddingTop: gapBeforePx, '--row-top': `${gapBeforePx}px` } as CSSProperties) : undefined}
    >
      <button type="button" className={styles.row} aria-label={name} onClick={() => nav.go(paths.entry(entry.id))}>
        <span className={styles.time} aria-hidden="true">
          {time ? <time dateTime={time}>{time}</time> : null}
        </span>
        {entry.role ? (
          <>
            <span className={cx(styles.bookendIcon, styles[entry.role])} aria-hidden="true">
              {entry.role === 'wake' ? <Sunrise /> : <Moonset />}
            </span>
            <span className={styles.bookendText}>
              <span className={styles.bookendTag} aria-hidden="true">
                {vi.today.bookendTag[entry.role]}
              </span>
              <span className={cx(styles.label, styles.bookendLabel)}>{entry.label}</span>
            </span>
          </>
        ) : (
          <>
            <EntryMark icon={shownIcon(entry)} past={past} scheduledToday={scheduledToday} />
            <span className={cx(styles.label, (past || !scheduledToday) && styles.dim)}>{entry.label}</span>
          </>
        )}
      </button>
      {/* A sibling of the row's button, never inside it: findEntryEl(...).querySelector('button') still
          finds the row. It stays Mực tím in the day gone by. */}
      {marked ? (
        <button
          type="button"
          className={styles.mark}
          aria-label={vi.today.anchorMarkName(entry.label)}
          onClick={() => onMark?.(entry.id)}
        >
          {vi.today.anchorMark}
        </button>
      ) : null}
      <PrepLines item={item} />
    </li>
  );
}

/** What sits on the spine for an entry: its activity icon in a badge, or the plain node when it has none
 *  (activityIcon.ts). `plan` lines it up with a plan row's label, 2px lower. */
function EntryMark(props: { icon: EntryIcon; past: boolean; scheduledToday: boolean; plan?: boolean }) {
  const { icon, past, scheduledToday, plan = false } = props;
  if (icon === 'dot') {
    return (
      <span
        className={cx(styles.node, plan && styles.planNode, !scheduledToday && styles.hollow, past && styles.nodePast)}
        aria-hidden="true"
      />
    );
  }
  return (
    <span
      className={cx(styles.badge, plan && styles.planBadge, !scheduledToday && styles.badgeOff, past && styles.badgePast)}
      aria-hidden="true"
    >
      <ActivityGlyph name={icon} size={16} />
    </span>
  );
}

/** The sun coming up over the horizon, its rays brightening. It moves while the sky does (DaySky's
 *  --sky-play) and stays up under reduced motion. Same pen as Icon. */
function Sunrise() {
  return (
    <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round">
      {/* A nested viewport cuts the disc at the horizon. */}
      <svg width="24" height="17" viewBox="0 0 24 17" overflow="hidden">
        <circle className={styles.riseDisc} cx="12" cy="17" r="5" />
      </svg>
      <path className={styles.riseRays} d="M12 5v2.5M5.6 9.6l1.6 1.6M18.4 9.6l-1.6 1.6" />
      <path d="M3 17h18M8 20.5h8" />
    </svg>
  );
}

/** The moon rocking gently, a star twinkling beside it. */
function Moonset() {
  return (
    <>
      <span className={styles.moonRock}>
        <Icon name="moon" size={22} />
      </span>
      <span className={styles.moonStar} />
    </>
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

/** An observed '−' entry with a live plan: the label opens the plan sheet; under it, a card with a Chì
 *  edge holds the total, the "Vừa tránh được" button and Line Q, the plan's next step. Mực and Chì only:
 *  Mực tím stays for what the user adds to the day (SPEC §13.1 color rule). */
function PlanEntryRow({ item, row, past }: { item: EntryItem; row: PlanRow; past: boolean }) {
  const nav = useNav();
  const data = useData();
  const settings = useSettings();
  const hintId = useId();
  const { entry, scheduledToday, gapBeforePx } = item;
  const time = entry.timeMin === undefined ? undefined : formatMin(entry.timeMin);
  const name = vi.today.entryName(
    time,
    entry.label,
    entry.rating ? vi.common.ratingSpoken[entry.rating] : undefined,
    scheduledToday,
    t.entryActive,
  );
  const statement = activeStatement(data, row.planId);
  const q = lineQ(row.line);
  const avoidRef = useRef<HTMLButtonElement>(null);

  const onAvoid = () => {
    if (atDailyCap(row)) {
      showToast({ text: t.cap, tone: 'info' });
      return;
    }
    // logAvoided appends exactly one event, so the new total is known before it runs.
    const text = avoidToast(row.total + 1, statement);
    try {
      apply(logAvoided, { planId: row.planId }, { undoLabel: text });
    } catch (e) {
      if (isDailyCapError(e)) showToast({ text: t.cap, tone: 'info' });
      else if (!isDomainError(e)) throw e;
      // Any other refusal (the plan ended in another tab) leaves the row as it is.
      return;
    }
    tap(settings.haptics);
    playCue('check', settings.sound);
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
      className={cx(timeline.item, past && timeline.past)}
      data-entry-id={entry.id}
      data-plan-id={row.planId}
      data-time={entry.timeMin}
      data-past={past ? '' : undefined}
      style={gapBeforePx > 0 ? { paddingTop: gapBeforePx } : undefined}
    >
      <div className={styles.plan}>
        {time ? (
          <time className={styles.planTime} dateTime={time} aria-hidden="true">
            {time}
          </time>
        ) : null}
        <EntryMark icon={shownIcon(entry)} past={past} scheduledToday={scheduledToday} plan />

        <button
          type="button"
          className={styles.planLabel}
          aria-label={name}
          onClick={() => nav.go(paths.breakPlan(row.planId))}
        >
          <span className={cx(styles.label, (past || !scheduledToday) && styles.dim)}>{entry.label}</span>
        </button>

        <div className={styles.planCard}>
          <p className={styles.planStatus}>{statusLine(row)}</p>
          <span className={styles.avoidSlot} data-avoid-slot="">
            <button
              ref={avoidRef}
              type="button"
              className={styles.avoid}
              aria-label={t.avoidName(entry.label)}
              aria-describedby={hintId}
              onClick={onAvoid}
            >
              <Icon name="shield" size={16} />
              {t.avoid}
              <span id={hintId} className="visually-hidden">
                {avoidHint(row.today)}
              </span>
            </button>
          </span>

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
