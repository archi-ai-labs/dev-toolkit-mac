import { useRef, type Ref } from 'react';
import { vi } from '../../copy/vi';
import type { AwaySpan } from '../../domain/away';
import type { DateKey, HabitDraft, Id } from '../../domain/types';
import { switchProfile } from '../../store/persistence';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { Icon } from '../../ui/Icon';
import { AwayCard } from './AwayCard';
import { BackfillBlock } from './BackfillBlock';
import { DraftResume } from './DraftResume';
import { ReminderAskCard } from './ReminderAskCard';
import styles from './WaitingTray.module.css';

/** What waits above Ngày's timeline, one card each, 8px apart (SPEC §4 T1 "Waiting tray", 2026-10-25,
 *  design "ngay-top": four banners of a sentence and buttons took ~700px of a 375px screen). In this
 *  order: the storage warning, always first and in full; the unlogged days, as one away stretch or one
 *  day at a time; the reminder card, once; the habit
 *  being added; the demo, last, since it is where the user is, not something to do. Nothing at all,
 *  not even a gap, when none applies. The screen watches `ref` for the pill's "↑". `backfill.onLeave`
 *  and `onDraftLeave` run when that card is about to go with the button that had focus. */
export function WaitingTray({
  ref,
  storage,
  away,
  backfill,
  reminder,
  draft,
  onDraftLeave,
  demo,
}: {
  ref: Ref<HTMLDivElement>;
  storage: { text: string; onBackup: () => void } | undefined;
  /** In the backfill card's place: never both. */
  away: { span: AwaySpan; onLeave: () => void; onOneByOne: () => void } | undefined;
  backfill: { pending: readonly { habitId: Id; date: DateKey }[]; onLeave: () => void } | undefined;
  /** The one-time reminder card; its onLeave runs on "Không cần". */
  reminder: { onLeave: () => void } | undefined;
  draft: HabitDraft | null;
  onDraftLeave: () => void;
  demo: boolean;
}) {
  // One guard for the cards that answer in a tap: a card that moves up into an answered one's place
  // ignores the second tap of a double tap.
  const lastAnswer = useRef(Number.NEGATIVE_INFINITY);
  if (!storage && !away && !backfill && !reminder && !draft && !demo) return null;
  return (
    <div ref={ref} className={styles.tray}>
      {storage ? (
        <div className={cx(styles.card, styles.warning)}>
          <span className={styles.tile}>
            <Icon name="alert" size={18} />
          </span>
          <p className={styles.warningText}>{storage.text}</p>
          <Button variant="secondary" size="sm" onClick={storage.onBackup}>
            {vi.today.exportBackup}
          </Button>
        </div>
      ) : null}

      {away ? <AwayCard span={away.span} onLeave={away.onLeave} onOneByOne={away.onOneByOne} guard={lastAnswer} /> : null}

      {backfill ? <BackfillBlock mode="one" pending={backfill.pending} onLeave={backfill.onLeave} guard={lastAnswer} /> : null}

      {reminder ? <ReminderAskCard onLeave={reminder.onLeave} guard={lastAnswer} /> : null}

      {draft ? <DraftResume draft={draft} onLeave={onDraftLeave} /> : null}

      {demo ? (
        <div className={cx(styles.card, styles.demo)}>
          <span className={styles.tile}>
            <Icon name="eye" size={18} />
          </span>
          <p className={styles.name}>{vi.today.demoBanner}</p>
          <Button variant="secondary" size="sm" aria-label={vi.today.demoExit} onClick={() => void switchProfile('real')}>
            {vi.today.demoExitShort}
          </Button>
        </div>
      ) : null}
    </div>
  );
}
