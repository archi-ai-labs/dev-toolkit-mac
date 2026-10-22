import { paths, useNav } from '../../app/routes';
import { capitalizeFirst, planSentence } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { anchorKindOf, anchorLabel } from '../../domain/anchors';
import { replacementAnchor } from '../../domain/breakPlan';
import { totalReps } from '../../domain/rhythm';
import { currentLevel } from '../../domain/schedule';
import type { AppData, BreakPlan, DateKey, Habit } from '../../domain/types';
import { useData, useToday } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { RowButton } from '../../ui/Layout';
import styles from './sheet.module.css';
import { useStartReplacement } from './start';

const s = vi.breakPlan.sheet;

/** The habit's plan sentence, as its own sheet titles it; its action alone when the anchor is gone. */
function habitSentence(data: AppData, habit: Habit, today: DateKey): string {
  const action = currentLevel(habit, today).text;
  const anchor = anchorLabel(data, habit.anchor, today);
  if (!anchor) return capitalizeFirst(action);
  return planSentence({ kind: anchorKindOf(data, habit.anchor), anchorLabel: anchor, action, location: habit.location });
}

/** Thói quen thay thế (SPEC §13.4 B1 item 8): the replacement habit as a normal habit row with its votes,
 *  or the ask to add one after the entry above the plan's entry (never after the '−' entry itself), or
 *  a line saying there is nothing above to anchor to. */
export function ReplacementSection({ plan }: { plan: BreakPlan }) {
  const { go } = useNav();
  const data = useData();
  const { today } = useToday();
  const startReplacement = useStartReplacement();
  const habit = plan.replacementHabitId ? data.habits[plan.replacementHabitId] : undefined;
  const live = habit !== undefined && habit.lifecycle !== 'retired' ? habit : undefined;
  const anchor = live ? undefined : replacementAnchor(data, plan);
  const anchorText = anchor ? anchorLabel(data, anchor, today) : '';

  return (
    <section className={styles.section}>
      <h3 className={styles.heading}>{s.replacementHeading}</h3>
      {live ? (
        <RowButton
          label={habitSentence(data, live, today)}
          sub={s.replacementVotes(totalReps(live.id, data.checkIns))}
          chevron
          onClick={() => go(paths.habit(live.id))}
        />
      ) : anchor && anchorText ? (
        <>
          <p className={styles.line}>{s.replacementAsk(anchorText)}</p>
          <div>
            <Button variant="secondary" onClick={() => startReplacement(plan.id)}>
              {s.replacementAdd}
            </Button>
          </div>
        </>
      ) : (
        <p className={styles.meta}>{s.replacementNone}</p>
      )}
    </section>
  );
}
