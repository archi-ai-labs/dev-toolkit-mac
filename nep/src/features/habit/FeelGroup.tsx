import { useId, useState } from 'react';
import { vi } from '../../copy/vi';
import { setFeel } from '../../domain/commands';
import { FEELS } from '../../domain/feel';
import { getCheckIn } from '../../domain/rhythm';
import type { DateKey, Feel, Habit } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useData } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { Icon } from '../../ui/Icon';
import { attempt } from './actions';
import styles from './FeelGroup.module.css';
import common from './habit.module.css';

const f = vi.habit.feel;

export interface FeelGroupProps {
  habit: Habit;
  /** The day the check-in belongs to (the sheet's today). */
  date: DateKey;
  /** Start expanded: the sheet's own Đã làm just asked (askFeel). The group also opens expanded by
   *  itself when that day's check-in already has feel or feelAsked. */
  defaultOpen?: boolean;
}

/** Hôm nay (done state) on the habit sheet (SPEC §14.4 T1b, §14.5): the reveal button
 *  vi.habit.feel.reveal (aria-expanded), then a group named vi.habit.feel.ask with three aria-pressed
 *  toggles in FEELS order. A tap is a plain unlabelled setFeel (no toast); tapping the pressed one
 *  clears it. Violet secondary buttons: they concern a built habit. Renders nothing unless that day's
 *  check-in is done. */
export function FeelGroup({ habit, date, defaultOpen = false }: FeelGroupProps) {
  const data = useData();
  const groupId = useId();
  const nameId = useId();
  const checkIn = getCheckIn(data.checkIns, habit.id, date);
  const done = checkIn?.status === 'done' ? checkIn : undefined;
  const feel = done?.feel;

  // Already answered or asked today (the toast, or the sheet's own Đã làm): no tap needed to see it.
  // Read once: the group mounts with the done state, in the same render as the Đã làm that asked.
  const [open, setOpen] = useState(() => defaultOpen || feel !== undefined || done?.feelAsked === true);

  if (!done) return null;

  const pick = (choice: Feel) => {
    attempt(() => apply(setFeel, { habitId: habit.id, date, feel: choice === feel ? null : choice }));
  };

  return (
    <div className={styles.feel}>
      <Button variant="text" aria-expanded={open} aria-controls={groupId} onClick={() => setOpen((o) => !o)}>
        {f.reveal}
      </Button>
      <div id={groupId} hidden={!open} className={styles.panel}>
        {open ? (
          <>
            <p id={nameId} className={common.meta}>
              {f.ask}
            </p>
            <div role="group" aria-labelledby={nameId} className={styles.choices}>
              {FEELS.map((choice) => {
                const pressed = choice === feel;
                return (
                  <Button
                    key={choice}
                    variant="secondary"
                    size="sm"
                    aria-pressed={pressed}
                    className={pressed ? styles.pressed : styles.choice}
                    onClick={() => pick(choice)}
                  >
                    {pressed ? <Icon name="check" size={20} /> : null}
                    {f.options[choice]}
                  </Button>
                );
              })}
            </div>
          </>
        ) : null}
      </div>
    </div>
  );
}
