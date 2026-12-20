import type { RefObject } from 'react';
import { paths, useNav } from '../../app/routes';
import { formatMin } from '../../copy/format';
import { vi } from '../../copy/vi';
import { answerReminderAsk } from '../../domain/commands';
import { reminderMin } from '../../domain/reminder';
import { apply, useAppStore } from '../../store/appStore';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { Icon } from '../../ui/Icon';
import styles from './AwayCard.module.css';
import { countsAsTap } from './waiting';
import tray from './WaitingTray.module.css';

/** Ngày, asked once when the first habit is three days old (SPEC §4 T1 "Reminder card"). Either
 *  answer is kept: "Đặt giờ nhắc" opens Nhắc ghi lại, "Không cần" lets it go. */
export function ReminderAskCard({ onLeave, guard }: { onLeave: () => void; guard: RefObject<number> }) {
  const t = vi.today;
  const nav = useNav();
  const { min, beforeBed } = reminderMin(useAppStore((st) => st.data));
  const titleId = 'reminder-ask';

  const set = () => {
    if (!countsAsTap(guard)) return;
    apply(answerReminderAsk, {});
    nav.go(paths.reminder);
  };
  const no = () => {
    if (!countsAsTap(guard)) return;
    apply(answerReminderAsk, {});
    onLeave();
  };

  return (
    <section className={cx(tray.card, styles.card, styles.plain)} aria-labelledby={titleId}>
      <div className={styles.head}>
        <span className={cx(styles.tile, styles.violet)} aria-hidden="true">
          <Icon name="clock" size={18} />
        </span>
        <div className={styles.text}>
          <p id={titleId} className={styles.title}>
            {t.reminderAskTitle}
          </p>
          <p className={styles.range}>{t.reminderAskWhen(formatMin(min), beforeBed)}</p>
        </div>
      </div>
      <Button onClick={set}>{t.reminderAskYes}</Button>
      <div className={styles.foot}>
        <Button variant="text" className={styles.later} onClick={no}>
          {t.reminderAskNo}
        </Button>
      </div>
    </section>
  );
}
