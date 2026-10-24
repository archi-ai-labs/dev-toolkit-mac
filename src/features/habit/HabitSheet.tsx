import { useEffect, useId, useRef, useState } from 'react';
import { useRoute } from 'wouter';
import { depthNow, isHabitPage, navState, paths, useNav, type HabitPage } from '../../app/routes';
import { capitalizeFirst, cueLead } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { retireHabit } from '../../domain/commands';
import { anchorKindOf, anchorLabel, childrenOf, issuesFor } from '../../domain/anchors';
import { currentLevel } from '../../domain/schedule';
import type { AppData, DateKey, Habit, HabitStats } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useData, useHabit, useHabitStats, useToday } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import { Icon, type IconName } from '../../ui/Icon';
import { Dialog, Sheet } from '../../ui/Overlay';
import { attempt, undoAction } from './actions';
import styles from './HabitSheet.module.css';
import { LeversChecklist } from './LeversChecklist';
import { LevelSection } from './LevelSection';
import { ManagePage } from './ManagePage';
import { MissedTwiceBlock } from './MissedTwiceBlock';
import { ProgressPage } from './ProgressPage';
import { TodayControls } from './TodayControls';

const ICONS: Record<HabitPage, IconName> = { 'tien-do': 'week', muc: 'steps', meo: 'bulb', chinh: 'settings' };

/** "Sau khi pha cà phê, ở bàn ăn": when and where, under the title. A habit whose anchor no longer
 *  resolves (corrupted import) has only its place. */
function cueLine(data: AppData, habit: Habit, today: DateKey): string {
  const label = anchorLabel(data, habit.anchor, today);
  const t = vi.habit.loop;
  return label ? t.cueText(cueLead(anchorKindOf(data, habit.anchor), label), habit.location) : t.cuePlaceOnly(habit.location);
}

/** T1b Habit sheet (#/habit/:id and its pages #/habit/:id/:page). SPEC §4 T1b. The main page holds
 *  only today: the habit, its cue, the Hôm nay card, and four items that each open a page of the
 *  same sheet with one line on what is inside. A page goes back to the main page with its own button,
 *  Esc or the system back; retiring from Chỉnh thói quen closes the whole sheet. */
export function HabitSheet({ id, onClose }: { id: string; onClose: () => void }) {
  const { go, back, unwind } = useNav();
  const [, params] = useRoute<{ id: string; page: string }>('/habit/:id/:page');
  const page = params?.id === id && isHabitPage(params.page) ? params.page : undefined;
  const data = useData();
  const { today } = useToday();
  const habit = useHabit(id);
  const stats = useHabitStats(id);
  const [retiring, setRetiring] = useState(false);
  // "Hôm nay" is where focus waits when the control that had it goes away: the amber block after
  // an answer, or Chỉnh thói quen after "Tạm dừng".
  const todayHeading = useRef<HTMLHeadingElement | null>(null);
  const focusToday = () => todayHeading.current;

  // Back on the main page, focus returns to the item whose page just closed (or to Hôm nay after a
  // pause). The Sheet has put it on the title first; this effect runs after it.
  const items = useRef<Partial<Record<HabitPage, HTMLAnchorElement | null>>>({});
  const shownPage = useRef(page);
  const afterPause = useRef(false);
  useEffect(() => {
    const from = shownPage.current;
    shownPage.current = page;
    if (page !== undefined || from === undefined) return;
    const target = afterPause.current ? todayHeading.current : items.current[from];
    afterPause.current = false;
    target?.focus();
  }, [page]);

  // A retired habit is history: its sheet has nothing left to adjust. Checked once, because retiring
  // from this sheet closes it with back() and must not navigate a second time.
  const [retiredAtOpen] = useState(() => habit?.lifecycle === 'retired');
  useEffect(() => {
    if (retiredAtOpen) go(paths.today, { replace: true });
  }, [retiredAtOpen, go]);

  if (!habit || !stats || habit.lifecycle === 'retired') return null;

  const statement = data.identities[habit.identityId]?.statement;
  const title = capitalizeFirst(currentLevel(habit, today).text);
  const toMain = () => back(paths.habit(habit.id));
  // The main page's depth rides along, so retiring from a page can leave the whole sheet at once.
  const openPage = (p: HabitPage) => go(paths.habitPage(habit.id, p), { state: { habitBase: depthNow() } });

  const retire = () => {
    const toastText = retireToast(data, habit, today);
    if (attempt(() => apply(retireHabit, { id: habit.id }, { undoLabel: toastText })) === undefined) return;
    setRetiring(false);
    const finish = () => {
      onClose();
      showToast({ text: toastText, actions: [undoAction()] });
    };
    const base = navState().habitBase;
    if (page !== undefined && typeof base === 'number') unwind(base, finish);
    else finish();
  };

  const retireDialog = vi.habit.retireDialog;
  const s = vi.habit.sheet;

  return (
    <Sheet
      open
      onClose={page ? toMain : onClose}
      title={page ? s.pages[page] : title}
      page={page ?? 'main'}
      lead={
        page ? (
          <button type="button" className={styles.back} aria-label={s.backTo(title)} onClick={toMain}>
            <Icon name="back" size={18} />
            <span className={styles.backText}>{title}</span>
          </button>
        ) : undefined
      }
    >
      {page === 'tien-do' ? <ProgressPage habit={habit} stats={stats} /> : null}
      {page === 'muc' ? <LevelSection habit={habit} stats={stats} /> : null}
      {page === 'meo' ? <LeversChecklist habit={habit} /> : null}
      {page === 'chinh' ? (
        <ManagePage
          habit={habit}
          onPaused={() => {
            afterPause.current = true;
            toMain();
          }}
          onRetire={() => setRetiring(true)}
        />
      ) : null}
      {page === undefined ? (
        <div className={styles.content}>
          <p className={styles.cue}>{cueLine(data, habit, today)}</p>
          <MissedTwiceBlock habit={habit} stats={stats} placement="sheet" focusAfter={focusToday} />
          <TodayControls habit={habit} stats={stats} headingRef={todayHeading} />
          <ul className={styles.items}>
            {(['tien-do', 'muc', 'meo', 'chinh'] as const).map((p) => (
              <PageItem
                key={p}
                href={paths.habitPage(habit.id, p)}
                icon={ICONS[p]}
                title={s.pages[p]}
                sub={statusOf(p, data, habit, stats, today)}
                count={p === 'meo' ? tipsPending(habit) : 0}
                itemRef={(el) => {
                  items.current[p] = el;
                }}
                onOpen={() => openPage(p)}
              />
            ))}
          </ul>
        </div>
      ) : null}

      {retiring ? (
        <Dialog
          open
          title={statement ? retireDialog.title(statement) : retireDialog.titleNoIdentity}
          onClose={() => setRetiring(false)}
          actions={[
            { label: retireDialog.confirm, onClick: retire },
            { label: retireDialog.keep, onClick: () => setRetiring(false), variant: 'secondary' },
          ]}
        />
      ) : null}
    </Sheet>
  );
}

const tipsOf = ({ laws }: Habit) => [laws.obvious, laws.attractive, laws.easy, laws.satisfying, laws.motive];

/** The tips on Mẹo cho dễ làm not used yet: its empty rows. With the status line's "{n} mẹo" they add
 *  up to the five rows of that page. */
function tipsPending(habit: Habit): number {
  return tipsOf(habit).filter((v) => v === undefined).length;
}

/** The one line under an item of the main page. */
function statusOf(p: HabitPage, data: AppData, habit: Habit, stats: HabitStats, today: DateKey): string {
  const s = vi.habit.sheet.status;
  switch (p) {
    case 'tien-do':
      return s.reps(stats.totalReps);
    case 'muc':
      switch (stats.advice?.kind) {
        case 'upgrade':
          return s.upgrade;
        case 'shrink':
          return s.shrink;
        case 'cue':
          return s.cue;
        default:
          return s.later(habit.behavior);
      }
    case 'meo': {
      const tips = tipsOf(habit).filter((v) => v !== undefined).length;
      const open = habit.tasks.filter((task) => task.doneAt === undefined).length;
      if (open > 0) return s.tipsWithTasks(tips, open);
      return tips > 0 ? s.tips(tips) : s.tipsNone;
    }
    case 'chinh':
      return issuesFor(data, habit, today).length > 0 ? s.manageIssue : s.manage;
  }
}

/** A link to a page: icon, name, the status line (its description), chevron. A `count` above 0 shows
 *  as a yellow number before the chevron, to draw the eye to what can still help. */
function PageItem(props: {
  href: string;
  icon: IconName;
  title: string;
  sub: string;
  count: number;
  itemRef: (el: HTMLAnchorElement | null) => void;
  onOpen: () => void;
}) {
  const { href, icon, title, sub, count, itemRef, onOpen } = props;
  const subId = useId();
  const countId = useId();
  return (
    <li>
      <a
        ref={itemRef}
        className={styles.item}
        href={`#${href}`}
        aria-label={title}
        aria-describedby={count > 0 ? `${subId} ${countId}` : subId}
        onClick={(e) => {
          e.preventDefault();
          onOpen();
        }}
      >
        <span className={styles.itemIcon}>
          <Icon name={icon} size={18} />
        </span>
        <span className={styles.itemText}>
          <span className={styles.itemTitle}>{title}</span>
          <span id={subId} className={styles.itemSub}>
            {sub}
          </span>
        </span>
        {count > 0 ? (
          <span className={styles.badge}>
            <span aria-hidden="true">{count}</span>
            <span id={countId} className="visually-hidden">
              {vi.habit.sheet.status.tipsPending(count)}
            </span>
          </span>
        ) : null}
        <Icon name="chevron" size={18} />
      </a>
    </li>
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
