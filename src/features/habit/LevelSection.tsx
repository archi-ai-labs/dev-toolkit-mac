import { useState } from 'react';
import { vi } from '../../copy/vi';
import { currentLevel } from '../../domain/schedule';
import type { Habit, HabitStats } from '../../domain/types';
import { useToday } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { ShrinkDialog, UpgradeDialog } from './dialogs';
import common from './habit.module.css';

/** Mức: the bar in force today and the full version. "Thu nhỏ lại" is always offered; "Nâng mức" only
 *  after 12 of the last 14 counted days and 21 days on this level (upgradeEligibility). SPEC §4 T1b. */
export function LevelSection({ habit, stats }: { habit: Habit; stats: HabitStats }) {
  const { today } = useToday();
  const [dialog, setDialog] = useState<'shrink' | 'upgrade' | null>(null);
  const close = () => setDialog(null);
  const l = vi.habit.level;

  return (
    <section className={common.section}>
      <h3 className={common.heading}>{l.heading}</h3>
      <p className={common.line}>{l.daily(currentLevel(habit, today).text)}</p>
      <p className={common.line}>{l.whenUsed(habit.behavior)}</p>
      {stats.upgrade.eligible ? <p className={common.meta}>{l.upgradeLine(stats.upgrade.done, stats.upgrade.window)}</p> : null}
      <div className={common.actions}>
        <Button variant="secondary" size="sm" onClick={() => setDialog('shrink')}>
          {l.shrink}
        </Button>
        {stats.upgrade.eligible ? (
          <Button variant="secondary" size="sm" onClick={() => setDialog('upgrade')}>
            {l.upgrade}
          </Button>
        ) : null}
      </div>
      {dialog === 'shrink' ? <ShrinkDialog habit={habit} onClose={close} /> : null}
      {dialog === 'upgrade' ? <UpgradeDialog habit={habit} onClose={close} /> : null}
    </section>
  );
}
