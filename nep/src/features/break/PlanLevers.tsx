import { useId, useState, type ReactNode } from 'react';
import { paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { completePlanTask, uncompletePlanTask } from '../../domain/breakCommands';
import type { BreakLever, BreakPlan, Id, PlanTask } from '../../domain/types';
import { apply } from '../../store/appStore';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { Icon } from '../../ui/Icon';
import { attempt } from '../habit/actions';
import { contractValue, LEVERS, leverFilled } from './levers';
import styles from './sheet.module.css';

const s = vi.breakPlan.sheet;

/** Cách bớt (SPEC §13.4 B1): the four inverted laws in law order, one card each. A lever in use is a
 *  filled card with a check; an unused one is dashed with a yellow dot and `Thêm cách`. Khó thấy hơn and
 *  Khó làm hơn list their one-time tasks as 44px Mực checkboxes, ticked without a toast (a line under the
 *  task says what it buys); Kém hấp dẫn hơn shows the reframe and the line to say aloud; Kém thỏa mãn hơn
 *  the contract row. Each card opens its B2 part. `readOnly` (an ended plan) shows the same content as
 *  plain text, with no controls. */
export function PlanLevers({ plan, label, readOnly }: { plan: BreakPlan; label: string; readOnly?: boolean }) {
  const { go } = useNav();
  const contract = contractValue(plan);
  const [justDone, setJustDone] = useState<Id | null>(null);

  const toggle = (task: PlanTask, checked: boolean) => {
    if (!checked) {
      if (attempt(() => apply(uncompletePlanTask, { planId: plan.id, taskId: task.id })) !== undefined && justDone === task.id) {
        setJustDone(null);
      }
      return;
    }
    if (attempt(() => apply(completePlanTask, { planId: plan.id, taskId: task.id })) === undefined) return;
    setJustDone(task.id);
  };

  const tasks = (list: readonly PlanTask[]): ReactNode => {
    if (list.length === 0) return null;
    if (readOnly) {
      return (
        <ul className={styles.plainTasks}>
          {list.map((t) => (
            <li key={t.id}>{t.text}</li>
          ))}
        </ul>
      );
    }
    return (
      <ul className={styles.tasks}>
        {list.map((t) => {
          const ticked = t.doneAt !== undefined;
          return (
            <li key={t.id}>
              <label className={cx(styles.task, ticked && styles.taskTicked)}>
                <input
                  type="checkbox"
                  className={styles.checkbox}
                  checked={ticked}
                  onChange={(e) => toggle(t, e.currentTarget.checked)}
                />
                <span className={styles.taskText}>{t.text}</span>
              </label>
              <p role="status" className={styles.taskNote}>
                {ticked && justDone === t.id ? vi.breakPlan.row.taskDone(label) : null}
              </p>
            </li>
          );
        })}
      </ul>
    );
  };

  const reframe = plan.unattractive?.reframe?.trim();
  const call = plan.unattractive?.pointAndCall?.trim();
  const body: Record<BreakLever, ReactNode> = {
    hide: tasks(plan.invisible),
    attract:
      reframe || call ? (
        <>
          {reframe ? <p className={styles.leverValue}>{reframe}</p> : null}
          {call ? <p className={styles.meta}>{s.call(call)}</p> : null}
        </>
      ) : null,
    block: tasks(plan.difficult),
    contract: contract ? <p className={styles.leverValue}>{contract}</p> : null,
  };
  // History lists only what the plan had; an active plan shows every lever, with Thêm cách on the empty ones.
  const shown = readOnly ? LEVERS.filter((l) => body[l] !== null) : LEVERS;

  return (
    <section className={styles.section} aria-label={s.leversHeading}>
      {readOnly ? <h3 className={styles.heading}>{s.leversHeading}</h3> : null}
      <div className={styles.leverList}>
        {shown.map((lever) => (
          <LeverCard
            key={lever}
            name={vi.breakPlan.leverNames[lever]}
            hint={vi.breakPlan.leverHints[lever]}
            filled={leverFilled(plan, lever)}
            readOnly={readOnly}
            onAction={() => go(paths.breakEdit(plan.id, lever))}
          >
            {body[lever]}
          </LeverCard>
        ))}
      </div>
      {!readOnly && contract ? (
        <div>
          <Button variant="text" onClick={() => go(paths.breakContract(plan.id))}>
            {s.contractMake}
          </Button>
        </div>
      ) : null}
    </section>
  );
}

/** One lever: its name over what it does, a check or a yellow dot, its content, then `Sửa` or
 *  `Thêm cách`, described by the lever's name. */
function LeverCard(props: { name: string; hint: string; filled: boolean; readOnly?: boolean; onAction: () => void; children: ReactNode }) {
  const { name, hint, filled, readOnly, onAction, children } = props;
  const nameId = useId();
  return (
    <div className={cx(styles.leverRow, !readOnly && (filled ? styles.leverUsed : styles.leverUnused))}>
      <div className={styles.leverHead}>
        <span className={styles.leverNames}>
          <span id={nameId} className={styles.leverName}>
            {name}
          </span>
          {readOnly ? null : <span className={styles.meta}>{hint}</span>}
        </span>
        {readOnly ? null : filled ? (
          <span className={styles.leverCheck}>
            <Icon name="check" size={18} />
          </span>
        ) : (
          <span className={styles.leverDot} />
        )}
      </div>
      {children}
      {readOnly ? null : (
        <div>
          <Button variant="text" aria-describedby={nameId} onClick={onAction}>
            {filled ? null : <Icon name="plus" size={18} />}
            {filled ? s.edit : s.add}
          </Button>
        </div>
      )}
    </div>
  );
}
