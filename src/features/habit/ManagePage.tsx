import { useState } from 'react';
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
import { ActionRow, ActionRows } from '../../ui/SheetPages';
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
      <ActionRows>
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
      </ActionRows>
      <ActionRows apart>
        <ActionRow title={a.retire} sub={a.retireSub} onClick={onRetire} tone="danger" />
      </ActionRows>
      {dialog === 'schedule' ? <ScheduleDialog habit={habit} onClose={close} /> : null}
      {dialog === 'pause' ? <PauseDialog habit={habit} onClose={close} onPaused={onPaused} /> : null}
    </div>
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
