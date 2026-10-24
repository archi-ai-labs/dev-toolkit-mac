import { useId, useRef } from 'react';
import { paths, useNav } from '../../app/routes';
import { slipNotesLine } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { ackSlipCheck, completePlanTask } from '../../domain/breakCommands';
import { pendingTasks, slipRunNotes } from '../../domain/breakPlan';
import type { BreakLever, BreakPlan, ScorecardEntry } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useData, useToday } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { attempt } from '../habit/actions';
import { useFocusWhenLost } from '../habit/useFocusWhenLost';
import styles from './sheet.module.css';
import { useStartReplacement } from './start';

const c = vi.breakPlan.check;
const LEVERS: readonly BreakLever[] = ['hide', 'attract', 'block', 'contract'];

/** The two-slips check on the plan sheet (SPEC §13.4 B1 item 4). It blames a weak lever, never the
 *  person: the unfinished one-time tasks, the notes of the slips in the run, the four levers (each acks
 *  the check, then opens its edit screen), a replacement habit when there is none, and `Để sau`.
 *  No amber, no red. `onResolved` is called when an answer hides the block, for the sheet to keep focus. */
export function SlipCheck(props: { plan: BreakPlan; entry: ScorecardEntry | undefined; onResolved: () => void }) {
  const { plan, entry, onResolved } = props;
  const { go } = useNav();
  const data = useData();
  const { today } = useToday();
  const startReplacement = useStartReplacement();
  const heading = useRef<HTMLHeadingElement>(null);
  const list = useRef<HTMLUListElement>(null);
  const pending = pendingTasks(plan);
  // slipRunNotes is newest first; the line reads in the order the slips happened.
  const notes = slipNotesLine([...slipRunNotes(plan, entry, today)].reverse());
  const replacement = plan.replacementHabitId ? data.habits[plan.replacementHabitId] : undefined;
  const hasReplacement = replacement !== undefined && replacement.lifecycle !== 'retired';

  // A ticked task leaves the list: focus moves to the next one, else to the block's title.
  const arm = useFocusWhenLost(pending.length, () => list.current?.querySelector('input') ?? heading.current);

  const complete = (taskId: string) => {
    if (attempt(() => apply(completePlanTask, { planId: plan.id, taskId })) === undefined) return;
    arm();
    showToast({ text: vi.breakPlan.row.taskDone(entry?.label ?? '') });
  };

  const adjust = (lever: BreakLever) => {
    if (attempt(() => apply(ackSlipCheck, { planId: plan.id })) === undefined) return;
    go(paths.breakEdit(plan.id, lever));
  };

  const later = () => {
    if (attempt(() => apply(ackSlipCheck, { planId: plan.id })) === undefined) return;
    onResolved();
  };

  return (
    <section className={styles.section}>
      <h3 ref={heading} tabIndex={-1} className={styles.heading}>
        {c.title}
      </h3>
      <p className={styles.line}>{c.sub}</p>
      {pending.length > 0 ? (
        <div className={styles.stack}>
          <p className={styles.line}>{c.pending}</p>
          <ul ref={list} className={styles.tasks}>
            {pending.map(({ task }) => (
              <li key={task.id}>
                <label className={styles.task}>
                  <input type="checkbox" className={styles.checkbox} checked={false} onChange={() => complete(task.id)} />
                  <span>{task.text}</span>
                </label>
              </li>
            ))}
          </ul>
        </div>
      ) : null}
      {notes ? <p className={styles.meta}>{notes}</p> : null}
      <p className={styles.line}>{c.pick}</p>
      <LeverButtons onPick={adjust} />
      <div className={styles.stack}>
        {hasReplacement ? null : (
          <div>
            <Button variant="text" onClick={() => startReplacement(plan.id)}>
              {c.replacement}
            </Button>
          </div>
        )}
        <div>
          <Button variant="text" onClick={later}>
            {c.later}
          </Button>
        </div>
      </div>
    </section>
  );
}

/** The four lever buttons, 2×2 in law order, here and on B3. The lever name alone is the button's name,
 *  and a line under it, its description, says what the edit screen holds ("Kém hấp dẫn hơn" names a
 *  goal, not the reframe and the sentence to say that it opens). */
export function LeverButtons({ onPick }: { onPick: (lever: BreakLever) => void }) {
  const id = useId();
  return (
    <div className={styles.levers}>
      {LEVERS.map((lever) => (
        <Button
          key={lever}
          variant="secondary"
          size="sm"
          className={styles.leverButton}
          aria-labelledby={`${id}${lever}`}
          aria-describedby={`${id}${lever}-hint`}
          onClick={() => onPick(lever)}
        >
          <span id={`${id}${lever}`}>{vi.breakPlan.leverNames[lever]}</span>
          <span id={`${id}${lever}-hint`} className={styles.leverHint}>
            {vi.breakPlan.leverHints[lever]}
          </span>
        </Button>
      ))}
    </div>
  );
}
