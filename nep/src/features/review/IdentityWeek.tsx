import { useId, useRef, useState } from 'react';
import { paths } from '../../app/routes';
import { habitWeekLine } from '../../copy/reviewLines';
import { weekStripLabel } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { currentLevel } from '../../domain/schedule';
import type { WeekHabitRow, WeekSummary } from '../../domain/types';
import { useToday } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { RowButton, SectionHeading } from '../../ui/Layout';
import { Tally } from '../../ui/Tally';
import { ShrinkDialog, UpgradeDialog } from '../habit/dialogs';
import { useFocusWhenLost } from '../habit/useFocusWhenLost';
import { returnAttr, type OpenFromReview } from './returnTo';
import styles from './review.module.css';

const r = vi.review;

/** R1 "Tuần qua" (SPEC §14.4 R1): one block per identity, then the one note that a "Tôi là người…"
 *  sentence can change. Only the cumulative count is "phiếu"; the week itself is the strip. */
export function IdentityWeek({ identities, onOpen }: { identities: WeekSummary['identities']; onOpen: OpenFromReview }) {
  const headingId = useId();
  return (
    <section className={styles.section} aria-labelledby={headingId}>
      <SectionHeading id={headingId}>{r.weekHeading}</SectionHeading>
      {identities.map((item) => (
        <IdentityBlock key={item.identity.id} item={item} onOpen={onOpen} />
      ))}
      <p className={styles.note}>{r.identityNote}</p>
    </section>
  );
}

function IdentityBlock({ item, onOpen }: { item: WeekSummary['identities'][number]; onOpen: OpenFromReview }) {
  const { identity, total, added, strokes, habits } = item;
  const key = `identity:${identity.id}`;
  return (
    <div className={styles.identity}>
      <div {...returnAttr(key)}>
        <RowButton
          label={r.identityRow(identity.statement)}
          ariaLabel={r.identityEditName(identity.statement)}
          chevron
          onClick={() => onOpen(paths.identity(identity.id), key)}
        />
      </div>
      {added > 0 ? (
        <>
          <Tally strokes={strokes} size="strip" label={weekStripLabel(total, added, identity.statement)} />
          <p className={styles.total}>{r.votesTotal(total)}</p>
        </>
      ) : (
        <p className={styles.total}>{total === 0 ? r.votesZero : r.votesKept(total)}</p>
      )}
      {habits.length > 0 ? (
        <ul className={cx(styles.list, styles.habits)}>
          {habits.map((row) => (
            <li key={row.habit.id}>
              <HabitWeekRow row={row} onOpen={onOpen} />
            </li>
          ))}
        </ul>
      ) : null}
    </div>
  );
}

type AdviceDialog = 'upgrade' | 'shrink';

/** A habit's week in at most two sentences. Upgrade and shrink advice are a button under the row that
 *  opens the habit sheet's dialog over R1, pushing nothing. The advice is recomputed after a save, so the
 *  button that opened the dialog may be gone by the time it closes: focus then goes to the row. */
function HabitWeekRow({ row, onOpen }: { row: WeekHabitRow; onOpen: OpenFromReview }) {
  const { today } = useToday();
  const { habit, advice } = row;
  const [dialog, setDialog] = useState<AdviceDialog | null>(null);
  const rowRef = useRef<HTMLDivElement>(null);
  const focusRowIfLost = useFocusWhenLost(dialog, () => rowRef.current?.querySelector('button'));
  const close = () => {
    focusRowIfLost();
    setDialog(null);
  };

  const text = currentLevel(habit, today).text;
  const action: AdviceDialog | null = advice?.kind === 'upgrade' || advice?.kind === 'shrink' ? advice.kind : null;
  const key = `habit:${habit.id}`;

  return (
    <div ref={rowRef} className={styles.habit} {...returnAttr(key)}>
      <RowButton label={text} sub={habitWeekLine(row)} chevron onClick={() => onOpen(paths.habit(habit.id), key)} />
      {action ? (
        <Button variant="text" aria-label={r.habit.adviceName(r.habit[action], text)} onClick={() => setDialog(action)}>
          {r.habit[action]}
        </Button>
      ) : null}
      {dialog === 'upgrade' ? <UpgradeDialog habit={habit} onClose={close} /> : null}
      {dialog === 'shrink' ? <ShrinkDialog habit={habit} onClose={close} /> : null}
    </div>
  );
}
