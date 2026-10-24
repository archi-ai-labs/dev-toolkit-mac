import { useState } from 'react';
import { paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { ackRhythm } from '../../domain/commands';
import type { Habit, HabitStats } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useProgress, useToday } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { Banner } from '../../ui/Layout';
import { useStartReanchor } from '../wizard/start';
import { attempt } from './actions';
import { PauseDialog, ShrinkDialog } from './dialogs';
import common from './habit.module.css';
import styles from './MissedTwiceBlock.module.css';
import { useFocusWhenLost } from './useFocusWhenLost';

/** The amber missed-twice block (SPEC §4 T1 wireframe + Flow C "Amber block actions"): cause wording,
 *  `Giảm cường độ` (shrink dialog), `Đổi việc gắn vào` (re-anchor), `Tạm dừng` (pause dialog),
 *  text button `Giữ nguyên, hôm nay tôi làm` (ackRhythm), link "Vì sao?" -> #/about/khong-lo-hai-lan.
 *  Renders nothing unless stats.rhythm.state === 'missedTwice' and progress.rhythmAck[habit.id] !== today.
 *  Used on the timeline row (placement 'row') and at the top of the habit sheet ('sheet').
 *  `focusAfter` names where focus goes when an answer removes the block (and the button pressed). */
export function MissedTwiceBlock({
  habit,
  stats,
  placement,
  focusAfter,
}: {
  habit: Habit;
  stats: HabitStats;
  placement: 'row' | 'sheet';
  focusAfter?: () => HTMLElement | null | undefined;
}) {
  const { go } = useNav();
  const { today } = useToday();
  const acked = useProgress().rhythmAck[habit.id] === today;
  const startReanchor = useStartReanchor();
  const [dialog, setDialog] = useState<'shrink' | 'pause' | null>(null);
  const close = () => setDialog(null);

  // A paused habit has no rhythm to repair; the block would only offer what is already done.
  const applies = stats.rhythm.state === 'missedTwice' && !acked && habit.lifecycle === 'active' && stats.today !== 'paused';
  const resolved = useFocusWhenLost(applies, () => focusAfter?.());
  if (!applies) return null;

  const keep = () => {
    if (attempt(() => apply(ackRhythm, { habitId: habit.id })) !== undefined) resolved();
  };

  const m = vi.habit.missedTwice;
  const whyHref = paths.aboutCard('khong-lo-hai-lan');

  return (
    <div className={cx(styles.block, placement === 'row' ? styles.row : styles.sheet)}>
      <Banner
        tone="amber"
        text={
          <div className={styles.content}>
            <p className={styles.text}>{m.text}</p>
            <div className={styles.buttons}>
              <Button variant="secondary" size="sm" onClick={() => setDialog('shrink')}>
                {m.shrink}
              </Button>
              <Button variant="secondary" size="sm" onClick={() => startReanchor(habit.id)}>
                {m.reanchor}
              </Button>
              <Button variant="secondary" size="sm" onClick={() => setDialog('pause')}>
                {m.pause}
              </Button>
            </div>
            <div className={common.actions}>
              <Button variant="text" onClick={keep}>
                {m.keep}
              </Button>
              <a
                className={common.link}
                href={`#${whyHref}`}
                onClick={(e) => {
                  e.preventDefault();
                  go(whyHref);
                }}
              >
                {m.why}
              </a>
            </div>
          </div>
        }
      />
      {dialog === 'shrink' ? <ShrinkDialog habit={habit} onClose={close} /> : null}
      {dialog === 'pause' ? <PauseDialog habit={habit} onClose={close} onPaused={resolved} /> : null}
    </div>
  );
}
