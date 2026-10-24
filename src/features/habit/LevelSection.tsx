import { useRef, useState } from 'react';
import { paths, useNav } from '../../app/routes';
import { recentFeelsText } from '../../copy/reviewLines';
import { vi } from '../../copy/vi';
import { currentLevel } from '../../domain/schedule';
import type { Habit, HabitLevel, HabitStats, LevelAdvice } from '../../domain/types';
import { useToday } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { useStartReanchor } from '../wizard/start';
import { ShrinkDialog, UpgradeDialog } from './dialogs';
import common from './habit.module.css';
import styles from './HabitSheet.module.css';
import { useFocusWhenLost } from './useFocusWhenLost';

const l = vi.habit.level;
const f = vi.habit.feel;

/** Cường độ, a page of the habit sheet: the bar in force today over the full version, at most one
 *  advice line from stats.advice (SPEC §14.4 T1b table), and why the bar is this small. "Giảm cường độ" is always offered; "Tăng cường độ" only with upgrade advice, which
 *  still needs 12 of the last 14 counted days and 21 days on the level, and is never given while the
 *  habit is missed twice (the amber block is then the only advice). A feel never changes a level by
 *  itself: it only picks the line and the buttons. */
export function LevelSection({ habit, stats }: { habit: Habit; stats: HabitStats }) {
  const { go } = useNav();
  const { today } = useToday();
  const startReanchor = useStartReanchor();
  const [dialog, setDialog] = useState<'shrink' | 'upgrade' | null>(null);
  const close = () => setDialog(null);
  const level = currentLevel(habit, today);
  const { advice, feel } = stats;

  // A saved upgrade takes "Tăng cường độ" away with the dialog that returns focus to it: focus then waits
  // on the new bar, not on <body>.
  const now = useRef<HTMLDivElement>(null);
  const arm = useFocusWhenLost(dialog, () => now.current);

  const line = adviceLine(advice, level.reason);
  // A plain fact, also next to the amber block; it only shows while no advice line does.
  const recent = advice === null && feel.recent.length > 0 ? f.recent(recentFeelsText(feel.recent)) : undefined;
  const link = (href: string, text: string) => (
    <a
      className={common.link}
      href={`#${href}`}
      onClick={(e) => {
        e.preventDefault();
        go(href);
      }}
    >
      {text}
    </a>
  );

  return (
    <div className={styles.page}>
      <dl className={styles.steps}>
        <div ref={now} tabIndex={-1} className={styles.stepNow}>
          <dt className={styles.stepLabel}>{l.now}</dt>
          <dd className={styles.stepValue}>{level.text}</dd>
        </div>
        <div className={styles.stepLater}>
          <dt className={styles.stepLabel}>{l.later}</dt>
          <dd className={styles.stepValue}>{habit.behavior}</dd>
        </div>
      </dl>
      {line ? <p className={common.meta}>{line}</p> : null}
      {recent ? <p className={common.meta}>{recent}</p> : null}
      <div className={common.actions}>
        <Button variant="secondary" size="sm" onClick={() => setDialog('shrink')}>
          {l.shrink}
        </Button>
        {advice?.kind === 'upgrade' ? (
          <Button variant="secondary" size="sm" onClick={() => setDialog('upgrade')}>
            {l.upgrade}
          </Button>
        ) : null}
        {advice?.kind === 'cue' ? (
          <Button variant="secondary" size="sm" onClick={() => startReanchor(habit.id)}>
            {vi.habit.missedTwice.reanchor}
          </Button>
        ) : null}
      </div>
      <div className={styles.links}>
        {link(paths.aboutCard('hai-phut'), vi.habit.actions.whyTwoMinutes)}
        {feel.recent.length > 0 ? link(paths.aboutCard('vua-suc'), f.why) : null}
      </div>
      {dialog === 'shrink' ? <ShrinkDialog habit={habit} onClose={close} /> : null}
      {dialog === 'upgrade' ? (
        <UpgradeDialog
          habit={habit}
          onClose={() => {
            arm();
            close();
          }}
        />
      ) : null}
    </div>
  );
}

/** The one advice line of the §14.4 T1b table; undefined when there is no advice. "Nhẹ quá" on the
 *  first, two-minute level is the point of that level, and the wording says so. */
function adviceLine(advice: LevelAdvice | null, reason: HabitLevel['reason']): string | undefined {
  switch (advice?.kind) {
    case 'upgrade':
      if (advice.reason === 'steady') return l.upgradeLine(advice.done, advice.window);
      return reason === 'start' ? f.adviceLightStart(advice.done, advice.window) : f.adviceLight(advice.done, advice.window);
    case 'shrink':
      return f.adviceHeavy;
    case 'cue':
      return f.adviceCue;
    default:
      return undefined;
  }
}
