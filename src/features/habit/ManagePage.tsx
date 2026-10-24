import { useId, useState, type ReactNode } from 'react';
import { paths, useNav } from '../../app/routes';
import { scheduleLabel, weekdayList } from '../../copy/format';
import { vi } from '../../copy/vi';
import { updateHabit } from '../../domain/commands';
import { anchorLabel, issuesFor } from '../../domain/anchors';
import { scheduleOn } from '../../domain/schedule';
import type { AnchorIssue, Habit } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useData, useToday } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { Icon } from '../../ui/Icon';
import { useStartReanchor } from '../wizard/start';
import { attempt } from './actions';
import { PauseDialog, ScheduleDialog } from './dialogs';
import common from './habit.module.css';
import styles from './HabitSheet.module.css';

/** Chỉnh thói quen, a page of the habit sheet: each change with one line on what it does, and
 *  "Thôi thói quen này" apart at the bottom. Why the cue may not work (no anchor on some days, a
 *  paused anchor habit, another place) is said under "Gắn sau việc khác". `onPaused` takes the reader
 *  back to Hôm nay, where "Tiếp tục" now sits; `onRetire` opens the confirm the sheet owns. */
export function ManagePage({ habit, onPaused, onRetire }: { habit: Habit; onPaused: () => void; onRetire: () => void }) {
  const { go } = useNav();
  const data = useData();
  const { today } = useToday();
  const startReanchor = useStartReanchor();
  const [dialog, setDialog] = useState<'schedule' | 'pause' | null>(null);
  const close = () => setDialog(null);
  const a = vi.habit.actions;
  const anchor = anchorLabel(data, habit.anchor, today);
  const issues = issuesFor(data, habit, today);

  return (
    <div className={styles.page}>
      <ul className={styles.rows}>
        <ActionRow title={a.edit} sub={a.editSub} onClick={() => go(paths.habitEdit(habit.id))} />
        <ActionRow title={a.schedule} sub={scheduleLabel(scheduleOn(habit, today))} onClick={() => setDialog('schedule')} />
        <ActionRow
          title={a.reanchor}
          sub={anchor ? a.reanchorSub(anchor) : undefined}
          onClick={() => startReanchor(habit.id)}
        >
          {issues.map((issue) => (
            <IssueLine key={issue.code} issue={issue} habit={habit} anchor={anchor} />
          ))}
        </ActionRow>
        {habit.lifecycle === 'active' ? (
          <ActionRow title={a.pause} sub={a.pauseSub} onClick={() => setDialog('pause')} />
        ) : null}
      </ul>
      <ul className={cx(styles.rows, styles.rowsApart)}>
        <ActionRow title={a.retire} sub={a.retireSub} onClick={onRetire} tone="danger" />
      </ul>
      {dialog === 'schedule' ? <ScheduleDialog habit={habit} onClose={close} /> : null}
      {dialog === 'pause' ? <PauseDialog habit={habit} onClose={close} onPaused={onPaused} /> : null}
    </div>
  );
}

/** One full-width button named by its action, with its line in Chì as the description, and a chevron.
 *  `children` render under the button. */
function ActionRow(props: {
  title: string;
  sub?: string;
  onClick: () => void;
  tone?: 'danger';
  children?: ReactNode;
}) {
  const { title, sub, onClick, tone, children } = props;
  const subId = useId();
  return (
    <li className={styles.rowItem}>
      <button
        type="button"
        className={cx(styles.row, tone === 'danger' && styles.danger)}
        aria-label={title}
        aria-describedby={sub ? subId : undefined}
        onClick={onClick}
      >
        <span className={styles.rowText}>
          <span className={styles.rowTitle}>{title}</span>
          {sub ? (
            <span id={subId} className={styles.rowSub}>
              {sub}
            </span>
          ) : null}
        </span>
        <Icon name="chevron" size={18} />
      </button>
      {children}
    </li>
  );
}

/** `anchor` is the anchor's label; anchorPaused only arises for a habit anchor, so it is that habit's level. */
function IssueLine({ issue, habit, anchor }: { issue: AnchorIssue; habit: Habit; anchor: string }) {
  const t = vi.habit.loop;
  switch (issue.code) {
    case 'frequencyGap':
      return <p className={cx(common.meta, styles.issue)}>{t.frequencyGap(weekdayList(issue.days))}</p>;
    case 'anchorPaused':
      return <p className={cx(common.meta, styles.issue)}>{t.anchorPaused(anchor)}</p>;
    case 'locationDiffers':
      return (
        <div className={styles.issue}>
          <p className={common.meta}>{t.locationDiffers(habit.location, issue.anchorLocation)}</p>
          <Button
            variant="text"
            onClick={() =>
              attempt(() => apply(updateHabit, { id: habit.id, patch: { location: issue.anchorLocation } }))
            }
          >
            {t.moveTo(issue.anchorLocation)}
          </Button>
        </div>
      );
  }
}
