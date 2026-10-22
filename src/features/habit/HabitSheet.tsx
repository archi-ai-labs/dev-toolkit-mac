import { useEffect, useMemo, useRef, useState } from 'react';
import { paths, useNav } from '../../app/routes';
import { capitalizeFirst, planSentence } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { retireHabit } from '../../domain/commands';
import { anchorKindOf, anchorLabel, childrenOf } from '../../domain/anchors';
import { checkInKey } from '../../domain/rhythm';
import { currentLevel } from '../../domain/schedule';
import { addDays } from '../../domain/time';
import type { AppData, DateKey, Habit, HabitStats } from '../../domain/types';
import { voteStrokes } from '../../domain/votes';
import { apply } from '../../store/appStore';
import { useData, useHabit, useHabitStats, useToday } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { Dialog, Sheet } from '../../ui/Overlay';
import { Tally } from '../../ui/Tally';
import { useStartReanchor } from '../wizard/start';
import { attempt, undoAction } from './actions';
import { DotCalendar } from './DotCalendar';
import { PauseDialog, ScheduleDialog } from './dialogs';
import common from './habit.module.css';
import styles from './HabitSheet.module.css';
import { LeversChecklist } from './LeversChecklist';
import { LevelSection } from './LevelSection';
import { LoopChain } from './LoopChain';
import { MissedTwiceBlock } from './MissedTwiceBlock';
import { TodayControls } from './TodayControls';
import { useFocusWhenLost } from './useFocusWhenLost';

/** The block shows 12 weeks of strokes; its label counts the last 4 weeks, like the timeline strip. */
const BLOCK_WINDOW_DAYS = 84;
const LABEL_WINDOW_DAYS = 28;

/** "Sau khi pha cà phê, tôi sẽ mở sách, đọc 1 trang ở bàn ăn." A habit whose anchor no longer
 *  resolves (corrupted import) is titled by its action alone. */
function sheetTitle(data: AppData, habit: Habit, today: DateKey): string {
  const action = currentLevel(habit, today).text;
  const label = anchorLabel(data, habit.anchor, today);
  if (!label) return capitalizeFirst(action);
  return planSentence({ kind: anchorKindOf(data, habit.anchor), anchorLabel: label, action, location: habit.location });
}

/** T1b Habit sheet (#/habit/:id). SPEC §4 T1b. */
export function HabitSheet({ id, onClose }: { id: string; onClose: () => void }) {
  const { go } = useNav();
  const data = useData();
  const { today } = useToday();
  const habit = useHabit(id);
  const stats = useHabitStats(id);
  const startReanchor = useStartReanchor();
  const [dialog, setDialog] = useState<'schedule' | 'pause' | 'retire' | null>(null);
  const [drawKey, setDrawKey] = useState<string | undefined>(undefined);
  const closeDialog = () => setDialog(null);
  // "Hôm nay" is where focus waits when the control that had it goes away: the amber block after
  // an answer, or "Tạm dừng" once the habit is paused.
  const todayHeading = useRef<HTMLHeadingElement | null>(null);
  const focusToday = () => todayHeading.current;
  const paused = useFocusWhenLost(habit?.lifecycle, focusToday);

  // A retired habit is history: its sheet has nothing left to adjust. Checked once, because retiring
  // from this sheet closes it with back() and must not navigate a second time.
  const [retiredAtOpen] = useState(() => habit?.lifecycle === 'retired');
  useEffect(() => {
    if (retiredAtOpen) go(paths.today, { replace: true });
  }, [retiredAtOpen, go]);

  if (!habit || !stats || habit.lifecycle === 'retired') return null;

  const statement = data.identities[habit.identityId]?.statement;
  const a = vi.habit.actions;

  const retire = () => {
    const toastText = retireToast(data, habit, today);
    if (attempt(() => apply(retireHabit, { id: habit.id }, { undoLabel: toastText })) === undefined) return;
    closeDialog();
    onClose();
    showToast({ text: toastText, actions: [undoAction()] });
  };

  const whyHref = paths.aboutCard('hai-phut');
  const retireDialog = vi.habit.retireDialog;

  return (
    <Sheet open onClose={onClose} title={sheetTitle(data, habit, today)} titleSize="sentence">
      <div className={styles.content}>
        <MissedTwiceBlock habit={habit} stats={stats} placement="sheet" focusAfter={focusToday} />

        <TallyBlock habit={habit} stats={stats} statement={statement} drawKey={drawKey} />

        <TodayControls
          habit={habit}
          stats={stats}
          headingRef={todayHeading}
          onLogged={() => setDrawKey(checkInKey(habit.id, today))}
        />

        <DotCalendar habit={habit} />

        <LevelSection habit={habit} stats={stats} />

        <LoopChain habit={habit} />

        <LeversChecklist habit={habit} />

        <div className={styles.footer}>
          <div className={common.actions}>
            <Button variant="text" onClick={() => startReanchor(habit.id)}>
              {a.reanchor}
            </Button>
            <Button variant="text" onClick={() => setDialog('schedule')}>
              {a.schedule}
            </Button>
            <Button variant="text" onClick={() => go(paths.habitEdit(habit.id))}>
              {a.edit}
            </Button>
          </div>
          <div className={common.actions}>
            {/* While paused, "Tiếp tục" sits in Hôm nay, next to the line that says since when. */}
            {habit.lifecycle === 'active' ? (
              <Button variant="text" onClick={() => setDialog('pause')}>
                {a.pause}
              </Button>
            ) : null}
            <Button variant="text" onClick={() => setDialog('retire')}>
              {a.retire}
            </Button>
          </div>
          <a
            className={common.link}
            href={`#${whyHref}`}
            onClick={(e) => {
              e.preventDefault();
              go(whyHref);
            }}
          >
            {a.whyTwoMinutes}
          </a>
        </div>
      </div>

      {dialog === 'schedule' ? <ScheduleDialog habit={habit} onClose={closeDialog} /> : null}
      {dialog === 'pause' ? <PauseDialog habit={habit} onClose={closeDialog} onPaused={paused} /> : null}
      {dialog === 'retire' ? (
        <Dialog
          open
          title={statement ? retireDialog.title(statement) : retireDialog.titleNoIdentity}
          onClose={closeDialog}
          actions={[
            { label: retireDialog.confirm, onClick: retire },
            { label: retireDialog.keep, onClick: closeDialog, variant: 'secondary' },
          ]}
        />
      ) : null}
    </Sheet>
  );
}

/** Retiring lifts the habits stacked on this one to its own anchor; the toast says where they went. */
function retireToast(data: AppData, habit: Habit, today: DateKey): string {
  const lifted = childrenOf(data, { type: 'habit', id: habit.id });
  const newAnchor = anchorLabel(data, habit.anchor, today);
  const first = lifted[0];
  if (!first || !newAnchor) return vi.habit.retired(currentLevel(habit, today).text);
  if (lifted.length === 1) return vi.habit.lifted(currentLevel(first, today).text, newAnchor);
  return vi.habit.liftedMany(lifted.length, newAnchor);
}

/** "Phiếu cho người đọc sách", the ô-li block of the last 12 weeks, then the counts. Never a streak. */
function TallyBlock(props: { habit: Habit; stats: HabitStats; statement: string | undefined; drawKey?: string }) {
  const { habit, stats, statement, drawKey } = props;
  const data = useData();
  const { today } = useToday();
  const strokes = useMemo(
    () => voteStrokes(data, { habitId: habit.id }, today, BLOCK_WINDOW_DAYS),
    [data, habit.id, today],
  );
  const windowCount = useMemo(
    () => strokes.filter((s) => s.date > addDays(today, -LABEL_WINDOW_DAYS)).length,
    [strokes, today],
  );
  const t = vi.habit.tally;
  const label = statement ? t.label(stats.totalReps, statement, windowCount) : t.labelNoIdentity(stats.totalReps, windowCount);

  return (
    <section className={common.section}>
      <h3 className={common.heading}>{statement ? t.heading(statement) : t.headingNoIdentity}</h3>
      <Tally strokes={strokes} size="block" label={label} drawKey={drawKey} />
      <p className={styles.total}>{t.total(stats.totalReps)}</p>
      {stats.recent.scheduled > 0 ? <p className={common.meta}>{t.recent(stats.recent.done, stats.recent.scheduled)}</p> : null}
      {stats.recoveries > 0 ? <p className={common.meta}>{t.recoveries(stats.recoveries)}</p> : null}
    </section>
  );
}
