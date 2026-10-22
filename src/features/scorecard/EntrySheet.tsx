import { useEffect, useId, useMemo, useRef, useState } from 'react';
import { depthNow, navState, paths, useNav } from '../../app/routes';
import { formatMin } from '../../copy/format';
import { vi } from '../../copy/vi';
import { avoidedTotal, canStartPlan, isLive as isLivePlan, latestPlanFor } from '../../domain/breakPlan';
import {
  archiveEntry,
  moveEntry,
  placeEntryByTime,
  rateEntry,
  updateEntry,
  type EntryPatch,
} from '../../domain/commands';
import { isDomainError } from '../../domain/errors';
import { beforeWake, outOfOrder } from '../../domain/scorecard';
import type { AnchorRef, AppData, Id, Minute, Rating } from '../../domain/types';
import { apply, revertUndo, useAppStore } from '../../store/appStore';
import { useData, useLivePlan, useProgress, useSettings, useSortedEntries } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { ScheduleField, Switch } from '../../ui/Field';
import { Sheet } from '../../ui/Overlay';
import { useStartBreak } from '../break/start';
import { useStartHabit } from '../wizard/start';
import { TextCommitField, TimeCommitField } from './CommitFields';
import styles from './EntrySheet.module.css';
import { ReanchorDialog } from './ReanchorDialog';

const RATINGS: readonly Rating[] = ['+', '=', '-'];

/** Runs a store command; a DomainError leaves the document as it was. */
function run<T>(fn: () => T): T | undefined {
  try {
    return fn();
  } catch (e) {
    if (isDomainError(e)) return undefined;
    throw e;
  }
}

/** The time prompt under "Khoảng mấy giờ" (SPEC §4 O2 "Out-of-order time"): a timed entry above it is
 *  later (move it by time), or the wake bookend is later (nothing goes above it, so offer its time). */
type TimePrompt = { kind: 'order'; aboveId: Id } | { kind: 'wake'; wakeId: Id };

function timePrompt(data: AppData, id: Id, dayStartMin: Minute): TimePrompt | null {
  const ooo = outOfOrder(data.entries, id, dayStartMin);
  if (ooo) return { kind: 'order', aboveId: ooo.above };
  const wake = beforeWake(data.entries, id, dayStartMin);
  return wake ? { kind: 'wake', wakeId: wake.wakeId } : null;
}

/** The entry is still on the day (not deleted while its sheet closes). */
const isLive = (id: Id) => {
  const e = useAppStore.getState().data.entries[id];
  return e !== undefined && e.archivedAt === undefined;
};

/** T1a Entry sheet content (#/entry/:id), incl. the delete-with-dependents re-anchor dialog. SPEC §4 T1a,
 *  with the break-plan top block of §13.4 T1a.
 *
 *  History state it reads and writes: the plan links push B1 with `{ fromEntry: id }`, or go back to
 *  it when B1 pushed this sheet (`{ fromPlan: planId }`, written by B1). */
export function EntrySheet(props: { id: string; onClose: () => void }) {
  const { id, onClose } = props;
  const { go, back, unwind } = useNav();
  const entry = useAppStore((s) => s.data.entries[id]);
  const progress = useProgress();
  const { dayStartMin } = useSettings();
  const sorted = useSortedEntries();
  const data = useData();
  const livePlan = useLivePlan(id);
  const startHabit = useStartHabit();
  const startBreak = useStartBreak();
  const ratingName = useId();
  const startHintId = useId();
  const [prompt, setPrompt] = useState<TimePrompt | null>(null);
  const [reanchorOpen, setReanchorOpen] = useState(false);
  const timeRef = useRef<HTMLDivElement>(null);

  // Unknown or already deleted id -> '/'. Checked once: deleting from this sheet archives the entry
  // while the sheet is closing, and that must not trigger a second navigation.
  const [unknownAtOpen] = useState(() => entry === undefined || entry.archivedAt !== undefined);
  useEffect(() => {
    if (unknownAtOpen) go(paths.today, { replace: true });
  }, [go, unknownAtOpen]);

  // The entry's latest plan, when it has ended: the text button "Kế hoạch trước: …" (SPEC §13.4 T1a).
  const previousPlan = useMemo(() => {
    if (!entry || entry.archivedAt) return undefined;
    const latest = latestPlanFor(data, id);
    return latest && !isLivePlan(latest) ? latest : undefined;
  }, [data, entry, id]);
  const canStart = useMemo(() => entry !== undefined && canStartPlan(data, id).ok, [data, entry, id]);

  if (!entry || unknownAtOpen) return null;

  const isBookend = entry.role !== undefined;
  const index = sorted.findIndex((e) => e.id === id);
  const prev = sorted[index - 1];
  const next = sorted[index + 1];
  const canUp = !isBookend && index > 0 && prev !== undefined && prev.role !== 'wake';
  const canDown = !isBookend && index >= 0 && next !== undefined && next.role !== 'sleep';
  const promptEntry = prompt
    ? sorted.find((e) => e.id === (prompt.kind === 'order' ? prompt.aboveId : prompt.wakeId))
    : undefined;

  const save = (patch: EntryPatch) => {
    if (!isLive(id)) return undefined;
    return run(() => apply(updateEntry, { id, patch }));
  };

  const saveTime = (timeMin: Minute | undefined) => {
    const saved = save({ timeMin });
    setPrompt(saved && timeMin !== undefined ? timePrompt(saved, id, dayStartMin) : null);
  };

  // The prompt's buttons go away with it: focus returns to the time field the prompt was about.
  const answerPrompt = (then: TimePrompt | null) => {
    setPrompt(then);
    timeRef.current?.querySelector<HTMLElement>('input')?.focus();
  };

  const placeByTime = () => {
    const placed = run(() => apply(placeEntryByTime, { id }));
    // Placed right after the wake bookend, the time can still be earlier than waking up.
    const wake = placed ? beforeWake(placed.entries, id, dayStartMin) : null;
    answerPrompt(wake ? { kind: 'wake', wakeId: wake.wakeId } : null);
  };

  const moveWake = (wakeId: Id) => {
    if (entry.timeMin !== undefined) run(() => apply(updateEntry, { id: wakeId, patch: { timeMin: entry.timeMin } }));
    answerPrompt(null);
  };

  const move = (dir: 'up' | 'down') => {
    if (dir === 'up' ? !canUp : !canDown) return;
    run(() => apply(moveEntry, { id, dir }));
  };

  // B1 and this sheet link to each other: when that plan's B1 is right underneath, go back to it
  // instead of stacking another copy (as B2 and B4 do).
  const openPlan = (planId: Id) => {
    if (navState().fromPlan === planId) back();
    else go(paths.breakPlan(planId), { state: { fromEntry: id } });
  };

  // Opened from B1 ("Sửa việc này"), closing would land on the plan sheet of an entry that is gone:
  // close both, back to where B1 was opened from. A B1 at the bottom of history has nothing under it
  // to land on; its own guard then replaces it with Ngày.
  const leaveDeleted = () => {
    const fromPlan = navState().fromPlan;
    const depth = depthNow();
    const overPlan = typeof fromPlan === 'string' && useAppStore.getState().data.breakPlans[fromPlan]?.entryId === id;
    if (overPlan && depth >= 2) unwind(depth - 2, () => {});
    else onClose();
  };

  const remove = (reanchorTo?: AnchorRef) => {
    // archiveEntry ends a live plan in the same command, so one "Hoàn tác" restores both (SPEC §13.2).
    const text = livePlan ? vi.breakPlan.deleted(entry.label) : vi.today.entry.removed(entry.label);
    try {
      apply(archiveEntry, reanchorTo ? { id, reanchorTo } : { id }, { undoLabel: text });
    } catch (e) {
      if (isDomainError(e, 'ANCHOR_HAS_DEPENDENTS')) {
        setReanchorOpen(true);
        return;
      }
      if (isDomainError(e)) return;
      throw e;
    }
    setReanchorOpen(false);
    leaveDeleted();
    showToast({
      text,
      // The toast closes itself after the action.
      actions: [{ label: vi.common.undo, onClick: () => revertUndo(), undo: true }],
    });
  };

  return (
    <Sheet open onClose={onClose} title={entry.label}>
      <div className={styles.content}>
        {livePlan ? (
          // Not an anchor while it has a plan, so no "+ Thêm thói quen sau việc này".
          <div className={styles.plan}>
            <p className={styles.planText}>{vi.breakPlan.live(avoidedTotal(livePlan))}</p>
            <div>
              <Button variant="secondary" onClick={() => openPlan(livePlan.id)}>
                {vi.breakPlan.open}
              </Button>
            </div>
          </div>
        ) : canStart ? (
          // A '−' entry: a secondary start, never the primary, and the bad act is not offered as the
          // first cue for a new habit (the anchor picker still lists it).
          <div className={styles.plan}>
            <div>
              <Button variant="secondary" aria-describedby={startHintId} onClick={() => startBreak(id)}>
                {vi.breakPlan.start}
              </Button>
            </div>
            <p id={startHintId} className={styles.note}>
              {vi.breakPlan.startHint}
            </p>
          </div>
        ) : entry.role === 'sleep' ? null : progress.ratedAt ? (
          <Button onClick={() => startHabit({ anchor: { type: 'entry', id } })}>{vi.today.entry.addHabit}</Button>
        ) : (
          <div>
            <Button variant="text" onClick={() => go(paths.editDayRate)}>
              {vi.today.entry.rateFirst}
            </Button>
          </div>
        )}

        {!livePlan && previousPlan ? (
          <div>
            <Button variant="text" onClick={() => openPlan(previousPlan.id)}>
              {vi.breakPlan.previous(avoidedTotal(previousPlan))}
            </Button>
          </div>
        ) : null}

        <div className={styles.fields}>
          <TextCommitField
            label={vi.today.entry.labelField}
            value={entry.label}
            onCommit={(raw) => {
              const label = raw.trim().replace(/\s+/g, ' ');
              if (!label) return null; // an entry always has a name; revert
              if (label !== entry.label) save({ label });
              return label;
            }}
          />

          <Switch
            label={vi.today.entry.eventSwitch}
            hint={vi.today.entry.eventHint}
            checked={entry.kind === 'event'}
            onChange={(v) => save({ kind: v ? 'event' : 'action' })}
          />

          <div className={styles.prompt} ref={timeRef}>
            <TimeCommitField label={vi.today.entry.timeField} value={entry.timeMin} onCommit={saveTime} />
            <div role="status">
              {prompt && promptEntry?.timeMin !== undefined && entry.timeMin !== undefined ? (
                <div className={styles.prompt}>
                  <p className={styles.promptText}>
                    {prompt.kind === 'order'
                      ? vi.today.entry.outOfOrder(formatMin(entry.timeMin), formatMin(promptEntry.timeMin))
                      : vi.today.entry.beforeWake(formatMin(entry.timeMin), promptEntry.label, formatMin(promptEntry.timeMin))}
                  </p>
                  <div className={styles.promptActions}>
                    {prompt.kind === 'order' ? (
                      <Button variant="text" onClick={placeByTime}>
                        {vi.today.entry.outOfOrderMove}
                      </Button>
                    ) : (
                      <Button variant="text" onClick={() => moveWake(prompt.wakeId)}>
                        {vi.today.entry.beforeWakeMove}
                      </Button>
                    )}
                    <Button variant="text" onClick={() => answerPrompt(null)}>
                      {vi.today.entry.outOfOrderKeep}
                    </Button>
                  </div>
                </div>
              ) : null}
            </div>
          </div>

          <TextCommitField
            label={vi.today.entry.durationField}
            unit={vi.today.entry.durationUnit}
            inputMode="numeric"
            value={entry.durationMin === undefined ? '' : String(entry.durationMin)}
            onCommit={(raw) => {
              const t = raw.trim();
              if (!t) {
                if (entry.durationMin !== undefined) save({ durationMin: undefined });
                return '';
              }
              const n = Number(t);
              if (!Number.isInteger(n) || n <= 0 || n >= 1440) return null;
              if (n !== entry.durationMin) save({ durationMin: n });
              return String(n);
            }}
          />

          <TextCommitField
            label={vi.today.entry.locationField}
            value={entry.location ?? ''}
            onCommit={(raw) => {
              const location = raw.trim().replace(/\s+/g, ' ');
              if (location !== (entry.location ?? '')) save({ location: location || undefined });
              return location;
            }}
          />

          <ScheduleField
            label={vi.today.entry.scheduleField}
            value={entry.schedule}
            onChange={(schedule) => save({ schedule })}
          />

          <fieldset className={styles.rating}>
            <legend className={styles.legend}>{vi.today.entry.ratingField}</legend>
            {RATINGS.map((r) => (
              <label key={r} className={styles.option}>
                <input
                  type="radio"
                  name={ratingName}
                  checked={entry.rating === r}
                  onChange={() => {
                    if (isLive(id)) run(() => apply(rateEntry, { id, rating: r, note: entry.ratingNote }));
                  }}
                />
                <span className={styles.glyph} aria-hidden="true">
                  {vi.common.ratingGlyph[r]}
                </span>
                <span>{vi.common.ratingLabel[r]}</span>
              </label>
            ))}
          </fieldset>

          <TextCommitField
            label={vi.today.entry.ratingNote}
            value={entry.ratingNote ?? ''}
            onCommit={(raw) => {
              const note = raw.trim();
              if (note !== (entry.ratingNote ?? '')) save({ ratingNote: note || undefined });
              return note;
            }}
          />

          <Switch
            label={vi.today.entry.rushedSwitch}
            checked={entry.oftenRushed === true}
            onChange={(v) => save({ oftenRushed: v || undefined })}
          />
        </div>

        {/* Disabled, not hidden, for bookends: the wake entry stays first and sleep last. Plain buttons,
            because ui/Button owns aria-disabled for its "missing" message. */}
        <div role="group" aria-label={vi.today.entry.orderGroup} className={styles.actions}>
          <button type="button" className={styles.order} aria-disabled={canUp ? undefined : true} onClick={() => move('up')}>
            {vi.today.entry.up}
          </button>
          <button
            type="button"
            className={styles.order}
            aria-disabled={canDown ? undefined : true}
            onClick={() => move('down')}
          >
            {vi.today.entry.down}
          </button>
        </div>

        {isBookend ? null : (
          <div>
            <Button variant="text" onClick={() => remove()}>
              {vi.today.entry.remove}
            </Button>
          </div>
        )}

        <div>
          <Button variant="text" onClick={() => go(paths.aboutCard('nhin'))}>
            {vi.today.entry.whyLink}
          </Button>
        </div>
      </div>

      <ReanchorDialog
        entry={entry}
        open={reanchorOpen}
        onCancel={() => setReanchorOpen(false)}
        onConfirm={(to) => remove(to)}
      />
    </Sheet>
  );
}
