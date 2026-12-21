import { vi } from '../../copy/vi';
import { anchorLabel, childrenOf } from '../../domain/anchors';
import { anchorAbove } from '../../domain/breakPlan';
import { moveChildren } from '../../domain/commands';
import { currentLevel } from '../../domain/schedule';
import type { Id } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useData, useToday } from '../../store/selectors';
import { setJustEndedPlan, showToast } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { attempt, undoAction } from '../habit/actions';
import styles from './sheet.module.css';

const s = vi.breakPlan.sheet;

/** Shown once on the ended sheet, right after `Kết thúc` (SPEC §13.4 B1 "Dependents block"): habits
 *  anchored to the entry may lose their cue as it fades, so it offers to move them after the entry above
 *  (`anchorAbove`). Renders nothing when the entry anchors no habit or nothing above can take them.
 *  Either answer hides it for the session; `onDone` lets the sheet keep focus. */
export function DependentsBlock({ entryId, onDone }: { entryId: Id; onDone: () => void }) {
  const data = useData();
  const { today } = useToday();
  const children = childrenOf(data, { type: 'entry', id: entryId });
  const target = anchorAbove(data, entryId);
  const targetLabel = target ? anchorLabel(data, target, today) : '';
  const first = children[0];
  if (!first || !target || !targetLabel) return null;

  const text =
    children.length === 1
      ? s.dependentsOne(currentLevel(first, today).text, targetLabel)
      : s.dependentsMany(children.length, targetLabel);

  const move = () => {
    const done = s.dependentsMoved(children.length, targetLabel);
    if (attempt(() => apply(moveChildren, { entryId, to: target }, { undoLabel: done })) === undefined) return;
    setJustEndedPlan(null);
    onDone();
    showToast({ text: done, actions: [undoAction()] });
  };

  const keep = () => {
    setJustEndedPlan(null);
    onDone();
  };

  return (
    <section className={styles.section}>
      <p className={styles.line}>{text}</p>
      <div className={styles.actions}>
        <Button variant="secondary" size="sm" onClick={move}>
          {s.dependentsMove}
        </Button>
        <Button variant="text" onClick={keep}>
          {s.dependentsKeep}
        </Button>
      </div>
    </section>
  );
}
