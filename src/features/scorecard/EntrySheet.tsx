import { useEffect, useId, useRef, useState } from 'react';
import { paths, useNav } from '../../app/routes';
import { formatMin } from '../../copy/format';
import { vi } from '../../copy/vi';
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
import { useProgress, useSettings, useSortedEntries } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { ScheduleField, Switch } from '../../ui/Field';
import { Sheet } from '../../ui/Overlay';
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

/** T1a Entry sheet content (#/entry/:id), incl. the delete-with-dependents re-anchor dialog. SPEC §4 T1a. */
export function EntrySheet(props: { id: string; onClose: () => void }) {
  const { id, onClose } = props;
  const { go } = useNav();
  const entry = useAppStore((s) => s.data.entries[id]);
  const progress = useProgress();
  const { dayStartMin } = useSettings();
  const sorted = useSortedEntries();
  const startHabit = useStartHabit();
  const ratingName = useId();
  const [prompt, setPrompt] = useState<TimePrompt | null>(null);
  const [reanchorOpen, setReanchorOpen] = useState(false);
  const timeRef = useRef<HTMLDivElement>(null);

  // Unknown or already deleted id -> '/'. Checked once: deleting from this sheet archives the entry
  // while the sheet is closing, and that must not trigger a second navigation.
  const [unknownAtOpen] = useState(() => entry === undefined || entry.archivedAt !== undefined);
  useEffect(() => {
    if (unknownAtOpen) go(paths.today, { replace: true });
  }, [go, unknownAtOpen]);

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

  const remove = (reanchorTo?: AnchorRef) => {
    const text = vi.today.entry.removed(entry.label);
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
    onClose();
    showToast({
      text,
      // The toast closes itself after the action.
      actions: [{ label: vi.common.undo, onClick: () => revertUndo(), undo: true }],
    });
  };

  return (
    <Sheet open onClose={onClose} title={entry.label}>
      <div className={styles.content}>
        {entry.role === 'sleep' ? null : progress.ratedAt ? (
          <Button onClick={() => startHabit({ anchor: { type: 'entry', id } })}>{vi.today.entry.addHabit}</Button>
        ) : (
          <div>
            <Button variant="text" onClick={() => go(paths.editDayRate)}>
              {vi.today.entry.rateFirst}
            </Button>
          </div>
        )}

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
