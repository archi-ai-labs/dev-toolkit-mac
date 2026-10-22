import { useId, type ReactNode } from 'react';
import { paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { completePlanTask, uncompletePlanTask } from '../../domain/breakCommands';
import type { BreakLever, BreakPlan, PlanTask } from '../../domain/types';
import { apply } from '../../store/appStore';
import { showToast } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { attempt } from '../habit/actions';
import styles from './sheet.module.css';

const s = vi.breakPlan.sheet;
const LEVERS: readonly BreakLever[] = ['hide', 'attract', 'block', 'contract'];

/** "Lan cùng giữ. Nếu không giữ được: rửa bát cả tuần", or the half that is set. This row and the
 *  contract card are the only places the partner's name appears. */
function contractValue(plan: BreakPlan): string | undefined {
  const partner = plan.unsatisfying?.partner?.trim();
  const consequence = plan.unsatisfying?.consequence?.trim();
  if (partner && consequence) return s.contractRow(partner, consequence);
  if (partner) return s.contractPartnerOnly(partner);
  if (consequence) return s.contractConsequenceOnly(consequence);
  return undefined;
}

const hasText = (...texts: (string | undefined)[]) => texts.some((t) => !!t?.trim());

/** Cách bớt (SPEC §13.4 B1 item 7): the four inverted laws in law order. Khó thấy hơn and Khó làm hơn list
 *  their one-time tasks as 44px Mực checkboxes; Kém hấp dẫn hơn shows the reframe; Kém thỏa mãn hơn the
 *  contract row. Each row opens its B2 part with `Thêm` (empty) or `Sửa`. `readOnly` (an ended plan)
 *  shows the same content as plain text, with no controls. */
export function PlanLevers({ plan, label, readOnly }: { plan: BreakPlan; label: string; readOnly?: boolean }) {
  const { go } = useNav();
  const contract = contractValue(plan);

  const toggle = (task: PlanTask, checked: boolean) => {
    if (!checked) {
      attempt(() => apply(uncompletePlanTask, { planId: plan.id, taskId: task.id }));
      return;
    }
    if (attempt(() => apply(completePlanTask, { planId: plan.id, taskId: task.id })) === undefined) return;
    showToast({ text: vi.breakPlan.row.taskDone(label) });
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
        {list.map((t) => (
          <li key={t.id}>
            <label className={styles.task}>
              <input
                type="checkbox"
                className={styles.checkbox}
                checked={t.doneAt !== undefined}
                onChange={(e) => toggle(t, e.currentTarget.checked)}
              />
              <span>{t.text}</span>
            </label>
          </li>
        ))}
      </ul>
    );
  };

  const reframe = plan.unattractive?.reframe?.trim();
  const content: Record<BreakLever, { filled: boolean; body: ReactNode }> = {
    hide: { filled: plan.invisible.length > 0, body: tasks(plan.invisible) },
    attract: {
      filled: hasText(reframe, plan.unattractive?.pointAndCall),
      body: reframe ? <p className={styles.leverValue}>{reframe}</p> : null,
    },
    block: { filled: plan.difficult.length > 0, body: tasks(plan.difficult) },
    contract: { filled: contract !== undefined, body: contract ? <p className={styles.leverValue}>{contract}</p> : null },
  };
  // History lists only what the plan had; an active plan shows every lever, with Thêm on the empty ones.
  const shown = readOnly ? LEVERS.filter((l) => content[l].body !== null) : LEVERS;

  return (
    <section className={styles.section}>
      <h3 className={styles.heading}>{s.leversHeading}</h3>
      <div className={styles.leverList}>
        {shown.map((lever) => (
          <LeverRow
            key={lever}
            name={vi.breakPlan.leverNames[lever]}
            action={readOnly ? undefined : content[lever].filled ? s.edit : s.add}
            onAction={() => go(paths.breakEdit(plan.id, lever))}
          >
            {content[lever].body}
          </LeverRow>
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

function LeverRow(props: { name: string; action?: string; onAction: () => void; children: ReactNode }) {
  const nameId = useId();
  return (
    <div className={styles.leverRow}>
      <div className={styles.leverHead}>
        <span id={nameId} className={styles.leverName}>
          {props.name}
        </span>
        {props.action ? (
          // "Thêm, Khó thấy hơn": the lever's name describes which row the button edits.
          <Button variant="text" aria-describedby={nameId} onClick={props.onAction}>
            {props.action}
          </Button>
        ) : null}
      </div>
      {props.children}
    </div>
  );
}
