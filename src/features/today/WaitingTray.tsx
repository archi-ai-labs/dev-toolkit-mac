import type { Ref } from 'react';
import { vi } from '../../copy/vi';
import type { DateKey, HabitDraft, Id } from '../../domain/types';
import { switchProfile } from '../../store/persistence';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { Icon } from '../../ui/Icon';
import { BackfillBlock } from './BackfillBlock';
import { DraftResume } from './DraftResume';
import styles from './WaitingTray.module.css';

/** What waits above Ngày's timeline, one card each, 8px apart (SPEC §4 T1 "Waiting tray", 2026-10-25,
 *  design "ngay-top": four banners of a sentence and buttons took ~700px of a 375px screen). In this
 *  order: the storage warning, always first and in full; the unlogged days, one at a time; the habit
 *  being added; the demo, last, since it is where the user is, not something to do. Nothing at all,
 *  not even a gap, when none applies. The screen watches `ref` for the pill's "↑". `backfill.onLeave`
 *  and `onDraftLeave` run when that card is about to go with the button that had focus. */
export function WaitingTray({
  ref,
  storage,
  backfill,
  draft,
  onDraftLeave,
  demo,
}: {
  ref: Ref<HTMLDivElement>;
  storage: { text: string; onBackup: () => void } | undefined;
  backfill: { pending: readonly { habitId: Id; date: DateKey }[]; onLeave: () => void } | undefined;
  draft: HabitDraft | null;
  onDraftLeave: () => void;
  demo: boolean;
}) {
  if (!storage && !backfill && !draft && !demo) return null;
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

      {backfill ? <BackfillBlock mode="one" pending={backfill.pending} onLeave={backfill.onLeave} /> : null}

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
