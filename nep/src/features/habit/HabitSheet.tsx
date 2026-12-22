import { useEffect, useRef, useState } from 'react';
import { useRoute } from 'wouter';
import { basePath, depthNow, HABIT_PAGES, isHabitPage, navState, paths, useNav, type HabitPage } from '../../app/routes';
import { capitalizeFirst, cueLead } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { autoIcon } from '../../domain/activityIcon';
import { retireHabit, updateHabit } from '../../domain/commands';
import { anchorKindOf, anchorLabel, childrenOf, issuesFor } from '../../domain/anchors';
import { currentLevel } from '../../domain/schedule';
import type { AppData, DateKey, Habit, HabitStats } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useData, useHabit, useHabitStats, useToday } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import type { IconName } from '../../ui/Icon';
import { Dialog, Sheet } from '../../ui/Overlay';
import { PageBack, PageItem, PageItems } from '../../ui/SheetPages';
import { IconGlyph, IconPicker, IconTitleTile } from '../scorecard/IconPicker';
import { attempt, undoAction } from './actions';
import styles from './HabitSheet.module.css';
import { LeversChecklist } from './LeversChecklist';
import { LevelSection } from './LevelSection';
import { ManagePage } from './ManagePage';
import { MissedTwiceBlock } from './MissedTwiceBlock';
import { ProgressPage } from './ProgressPage';
import { TIP_COUNT, tipsInUse } from './tips';
import { TodayControls } from './TodayControls';

type ItemPage = Exclude<HabitPage, 'bieu-tuong'>;
const ICONS: Record<ItemPage, IconName> = { 'tien-do': 'week', muc: 'steps', meo: 'bulb', chinh: 'settings' };
/** The main page's items; Biểu tượng opens from the icon beside the title. */
const ITEM_PAGES = HABIT_PAGES.filter((p): p is ItemPage => p !== 'bieu-tuong');

/** "Sau khi pha cà phê, ở bàn ăn": when and where, under the title. A habit whose anchor no longer
 *  resolves (corrupted import) has only its place. */
function cueLine(data: AppData, habit: Habit, today: DateKey): string {
  const label = anchorLabel(data, habit.anchor, today);
  const t = vi.habit.loop;
  return label ? t.cueText(cueLead(anchorKindOf(data, habit.anchor), label), habit.location) : t.cuePlaceOnly(habit.location);
}

/** T1b Habit sheet (#/habit/:id and its pages #/habit/:id/:page). SPEC §4 T1b. The main page holds
 *  only today: the habit, its cue, the Hôm nay card, and five items that each open a page of the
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
    if (retiredAtOpen) go(basePath(), { replace: true });
  }, [retiredAtOpen, go]);

  if (!habit || !stats || habit.lifecycle === 'retired') return null;

  const statement = data.identities[habit.identityId]?.statement;
  const text = currentLevel(habit, today).text;
  const title = capitalizeFirst(text);
  // The icon follows the two-minute text, then the full behavior, until the user picks one.
  const auto = autoIcon(text, habit.behavior);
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
      titleSub={page ? undefined : cueLine(data, habit, today)}
      titleAside={
        page ? undefined : (
          <IconTitleTile
            glyph={<IconGlyph icon={habit.icon ?? auto ?? 'dot'} plain="square" size={22} />}
            plain="square"
            line={vi.icons.line(habit.icon, auto, 'square')}
            href={paths.habitPage(habit.id, 'bieu-tuong')}
            linkRef={(el) => {
              items.current['bieu-tuong'] = el;
            }}
            onOpen={() => openPage('bieu-tuong')}
          />
        )
      }
      lead={
        page ? <PageBack title={title} label={s.backTo(title)} onClick={toMain} /> : undefined
      }
    >
      {page === 'tien-do' ? <ProgressPage habit={habit} stats={stats} /> : null}
      {page === 'muc' ? <LevelSection habit={habit} stats={stats} /> : null}
      {page === 'meo' ? <LeversChecklist habit={habit} /> : null}
      {page === 'bieu-tuong' ? (
        <IconPicker
          legend={s.pages['bieu-tuong']}
          icon={habit.icon}
          auto={auto}
          plain="square"
          onPick={(icon) => attempt(() => apply(updateHabit, { id: habit.id, patch: { icon } }))}
        />
      ) : null}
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
          <MissedTwiceBlock habit={habit} stats={stats} placement="sheet" focusAfter={focusToday} />
          <TodayControls habit={habit} stats={stats} headingRef={todayHeading} />
          <PageItems>
            {ITEM_PAGES.map((p) => {
              const unused = p === 'meo' ? TIP_COUNT - tipsInUse(habit.laws) : 0;
              return (
                <PageItem
                  key={p}
                  href={paths.habitPage(habit.id, p)}
                  icon={ICONS[p]}
                  title={s.pages[p]}
                  sub={statusOf(p, data, habit, stats, today)}
                  count={unused}
                  countLabel={s.status.tipsPending(unused)}
                  itemRef={(el) => {
                    items.current[p] = el;
                  }}
                  onOpen={() => openPage(p)}
                />
              );
            })}
          </PageItems>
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


/** The one line under an item of the main page. */
function statusOf(p: ItemPage, data: AppData, habit: Habit, stats: HabitStats, today: DateKey): string {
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
      // While a tip is unused the line invites more; then it names what is left, if anything.
      if (tipsInUse(habit.laws) < TIP_COUNT) return s.tipsMore;
      const open = habit.tasks.filter((task) => task.doneAt === undefined).length;
      return open > 0 ? s.tipsTasks(open) : s.tipsAll;
    }
    case 'chinh':
      return issuesFor(data, habit, today).length > 0 ? s.manageIssue : s.manage;
  }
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
