import { useRef, useState, type RefObject } from 'react';
import { avoidLoggedLine } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { clearSlip, logAvoided, logSlip, unlogAvoided } from '../../domain/breakCommands';
import { AVOID_DAILY_CAP, avoidedOn, avoidedTotal, slipOn } from '../../domain/breakPlan';
import type { BreakPlan, DateKey } from '../../domain/types';
import { tap } from '../../platform/device';
import { playCue } from '../../platform/sound';
import { apply } from '../../store/appStore';
import { useData, useSettings, useToday } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { Icon } from '../../ui/Icon';
import { attempt, undoAction } from '../habit/actions';
import { useFocusWhenLost } from '../habit/useFocusWhenLost';
import styles from './sheet.module.css';
import { SlipDialog } from './SlipDialog';

const s = vi.breakPlan.sheet;
const r = vi.breakPlan.row;

/** "Hôm nay", the card at the top of the plan sheet's main page (SPEC §13.4 B1): a wide `Vừa tránh được`
 *  (the row's command), today's count with `Ghi nhầm, bỏ 1 lần`, and `Hôm nay lỡ làm` centred under it,
 *  which logs the slip first and then asks for the cue. The dialog is bound to the date of its slip, so
 *  a note saved after the logical day rolled over still goes on that slip. Active plans only.
 *  `headingRef` is the "Hôm nay" heading, where the sheet sends focus when a block above it goes. */
export function PlanToday({ plan, headingRef }: { plan: BreakPlan; headingRef?: RefObject<HTMLHeadingElement | null> }) {
  const data = useData();
  const { today } = useToday();
  const { haptics, sound } = useSettings();
  const [dialog, setDialog] = useState<{ mode: 'new' | 'edit'; date: DateKey } | null>(null);
  const ownHeading = useRef<HTMLHeadingElement | null>(null);
  const heading = headingRef ?? ownHeading;
  const count = avoidedOn(plan, today);
  const slip = slipOn(plan, today);

  // Each answer swaps the controls under the finger (the count line goes at 0, the slip line replaces
  // "Hôm nay lỡ làm"); focus then waits on this section's heading unless the toast took it.
  const arm = useFocusWhenLost(`${count > 0}|${slip !== undefined}|${dialog?.mode ?? null}`, () => heading.current);

  const identity = plan.identityId ? data.identities[plan.identityId] : undefined;
  const statement = identity && !identity.archivedAt ? identity.statement : undefined;

  const avoid = () => {
    if (avoidedOn(plan, today) >= AVOID_DAILY_CAP) {
      showToast({ text: r.cap, tone: 'info' });
      return;
    }
    const total = avoidedTotal(plan) + 1;
    const text = avoidLoggedLine(total, statement);
    if (!attempt(() => apply(logAvoided, { planId: plan.id }, { undoLabel: text }))) return;
    tap(haptics);
    playCue('check', sound);
    showToast({ text, actions: [undoAction()] });
  };

  const unlog = () => {
    const text = s.unlogged;
    if (!attempt(() => apply(unlogAvoided, { planId: plan.id }, { undoLabel: text }))) return;
    arm();
    playCue('erase', sound);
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
    <section className={cx(styles.section, styles.todayCard)}>
      <h3 ref={heading} tabIndex={-1} className={styles.heading}>
        {s.today}
      </h3>
      <Button variant="primary" onClick={avoid}>
        <Icon name="shield" size={20} />
        {s.avoid}
      </Button>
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
        <Button variant="text" className={styles.centered} onClick={recordSlip}>
          {s.slip}
        </Button>
      )}
      {dialog ? <SlipDialog plan={plan} mode={dialog.mode} date={dialog.date} onClose={closeDialog} /> : null}
    </section>
  );
}
