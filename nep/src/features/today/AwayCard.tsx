import type { RefObject } from 'react';
import { formatDayMonth } from '../../copy/format';
import { vi } from '../../copy/vi';
import type { AwaySpan } from '../../domain/away';
import { declineAway, dismissBackfill, markAway } from '../../domain/commands';
import { addDays } from '../../domain/time';
import { apply } from '../../store/appStore';
import { showToast } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { Icon } from '../../ui/Icon';
import { attempt, undoAction } from '../habit/actions';
import styles from './AwayCard.module.css';
import { countsAsTap } from './waiting';
import tray from './WaitingTray.module.css';

/** Ngày, in the backfill card's place once three or more days in a row have nothing logged (SPEC §4
 *  T1 "Away"). "Tôi đi vắng" pauses the whole stretch in one tap, with Hoàn tác; "Ghi từng ngày" gives
 *  the per-day card back for today; "Để sau" hides both for today, as on the backfill card. `onLeave`
 *  runs when the card is about to go with the button that had focus. */
export function AwayCard(props: {
  span: AwaySpan;
  onLeave: () => void;
  /** After "Ghi từng ngày": the per-day card takes this place and should get the focus. */
  onOneByOne: () => void;
  guard: RefObject<number>;
}) {
  const { span, onLeave, onOneByOne, guard } = props;
  const t = vi.today;
  const titleId = `away-${span.from}`;

  const away = () => {
    if (!countsAsTap(guard)) return;
    const text = t.awayDone(span.days);
    if (!attempt(() => apply(markAway, { from: span.from, to: span.to }, { undoLabel: text }))) return;
    onLeave();
    showToast({ text, actions: [undoAction()] });
  };
  const oneByOne = () => {
    if (!countsAsTap(guard)) return;
    apply(declineAway, {});
    onOneByOne();
  };
  const later = () => {
    if (!countsAsTap(guard)) return;
    apply(dismissBackfill, {});
    onLeave();
  };

  return (
    <section className={cx(tray.card, styles.card)} aria-labelledby={titleId}>
      <div className={styles.head}>
        <span className={styles.tile} aria-hidden="true">
          <Icon name="suitcase" size={18} />
        </span>
        <div className={styles.text}>
          <p id={titleId} className={styles.title}>
            {t.awayTitle(span.days)}
          </p>
          <p className={styles.range}>{t.awayRange(formatDayMonth(span.from), formatDayMonth(addDays(span.to, -1)))}</p>
        </div>
      </div>
      <Button onClick={away}>{t.awayYes}</Button>
      <div className={styles.foot}>
        <Button variant="text" onClick={oneByOne}>
          {t.awayOneByOne}
        </Button>
        <Button variant="text" className={styles.later} onClick={later}>
          {t.backfillLater}
        </Button>
      </div>
    </section>
  );
}
