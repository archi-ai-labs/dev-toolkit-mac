import { useRef, useState } from 'react';
import { avoidLoggedLine } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { clearSlip, logAvoided, logSlip, unlogAvoided } from '../../domain/breakCommands';
import { AVOID_DAILY_CAP, avoidedOn, avoidedTotal, slipOn } from '../../domain/breakPlan';
import type { BreakPlan, DateKey } from '../../domain/types';
import { tap } from '../../platform/device';
import { apply } from '../../store/appStore';
import { useData, useSettings, useToday } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { attempt, undoAction } from '../habit/actions';
import { useFocusWhenLost } from '../habit/useFocusWhenLost';
import styles from './sheet.module.css';
import { SlipDialog } from './SlipDialog';

const s = vi.breakPlan.sheet;
const r = vi.breakPlan.row;

/** "Hôm nay" on the plan sheet (SPEC §13.4 B1 item 6): `Đã tránh được` (the row's command), today's count
 *  with `Ghi nhầm, bỏ 1 lần`, and `Hôm nay lỡ làm`, which logs the slip first and then asks for the cue.
 *  The dialog is bound to the date of its slip, so a note saved after the logical day rolled over still
 *  goes on that slip. `onLogged` hands the new stroke's key to the pile so it draws in. Active plans only. */
export function PlanToday({ plan, onLogged }: { plan: BreakPlan; onLogged: (strokeKey: string) => void }) {
  const data = useData();
  const { today } = useToday();
  const { haptics } = useSettings();
  const [dialog, setDialog] = useState<{ mode: 'new' | 'edit'; date: DateKey } | null>(null);
  const heading = useRef<HTMLHeadingElement>(null);
  const count = avoidedOn(plan, today);
  const slip = slipOn(plan, today);

  // Each answer swaps the controls under the finger (the count line goes at 0, the slip line replaces
  // "Hôm nay lỡ làm"); focus then waits on this section's heading unless the toast took it.
  const arm = useFocusWhenLost(`${count > 0}|${slip !== undefined}|${dialog?.mode ?? null}`, () => heading.current);

  const identity = plan.identityId ? data.identities[plan.identityId] : undefined;
  const statement = identity && !identity.archivedAt ? identity.statement : undefined;

  const avoid = () => {
    if (avoidedOn(plan, today) >= AVOID_DAILY_CAP) {
      showToast({ text: r.cap });
      return;
    }
    const total = avoidedTotal(plan) + 1;
    const text = avoidLoggedLine(total, statement);
    const next = attempt(() => apply(logAvoided, { planId: plan.id }, { undoLabel: text }));
    if (!next) return;
    tap(haptics);
    const before = new Set(plan.events.map((e) => e.at));
    const added = next.breakPlans[plan.id]?.events.find((e) => e.type === 'avoided' && !before.has(e.at));
    if (added) onLogged(`${plan.id}|${added.at}`);
    showToast({ text, actions: [undoAction()] });
  };

  const unlog = () => {
    const text = s.unlogged;
    if (!attempt(() => apply(unlogAvoided, { planId: plan.id }, { undoLabel: text }))) return;
    arm();
    showToast({ text, actions: [undoAction()] });
  };

  const recordSlip = () => {
    // No undo label: the dialog follows, and `Bỏ ghi lỡ` is the correction.
    const next = attempt(() => apply(logSlip, { planId: plan.id }));
    if (!next) return;
    // The date logSlip gave the slip, not `today`: this render's clock can lag behind at the day boundary.
    const before = new Set(plan.events.map((e) => e.at));
    const added = next.breakPlans[plan.id]?.events.find((e) => e.type === 'slip' && !before.has(e.at));
    arm();
    setDialog({ mode: 'new', date: added?.date ?? today });
  };

  const clear = () => {
    const text = s.slipCleared;
    if (!attempt(() => apply(clearSlip, { planId: plan.id }, { undoLabel: text }))) return;
    arm();
    showToast({ text, actions: [undoAction()] });
  };

  const closeDialog = () => {
    arm();
    setDialog(null);
  };

  return (
    <section className={styles.section}>
      <h3 ref={heading} tabIndex={-1} className={styles.heading}>
        {s.today}
      </h3>
      <div className={styles.actions}>
        <Button variant="secondary" onClick={avoid}>
          {s.avoid}
        </Button>
      </div>
      {count > 0 ? (
        <div className={styles.actions}>
          <p className={styles.line}>{s.todayCount(count)}</p>
          <Button variant="text" onClick={unlog}>
            {s.unlog}
          </Button>
        </div>
      ) : null}
      {slip ? (
        <div className={styles.stack}>
          <p className={styles.line}>{s.slipLogged}</p>
          {slip.cueNote ? <p className={styles.meta}>{s.slipNote(slip.cueNote)}</p> : null}
          <div className={styles.actions}>
            <Button variant="text" onClick={() => setDialog({ mode: 'edit', date: slip.date })}>
              {s.slipEdit}
            </Button>
            <Button variant="text" onClick={clear}>
              {s.slipClear}
            </Button>
          </div>
        </div>
      ) : (
        <div>
          <Button variant="text" onClick={recordSlip}>
            {s.slip}
          </Button>
        </div>
      )}
      {dialog ? <SlipDialog plan={plan} mode={dialog.mode} date={dialog.date} onClose={closeDialog} /> : null}
    </section>
  );
}
