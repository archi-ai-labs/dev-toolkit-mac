import { useCallback, useEffect, useId, useLayoutEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { paths, useNav } from '../../app/routes';
import { formatMin } from '../../copy/format';
import { afterLine } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { planRow } from '../../domain/breakPlan';
import { isLastPending } from '../../domain/rhythm';
import { sleepEntry, wakeEntry } from '../../domain/scorecard';
import { dayRel } from '../../domain/time';
import type { Id } from '../../domain/types';
import { tap } from '../../platform/device';
import { prefersReducedMotion } from '../../platform/env';
import { playCue } from '../../platform/sound';
import { useData, usePlanSummaries, useProgress, useSettings, useTimeline, useToday, type PlanSummary } from '../../store/selectors';
import { setInsertion, useUIStore } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { Icon } from '../../ui/Icon';
import { checkOff, uncheck } from '../today/checkOff';
import { DaySheets, type TodaySheet } from '../today/DaySheets';
import { logAvoid } from '../today/logAvoid';
import { statusLine } from '../today/planLines';
import { WaitingCards } from '../today/WaitingCards';
import { useAddYourself, useAskBuddy } from './add';
import { HabitGlyph } from './HabitGlyph';
import { homeDay, lastSeven, SHORT_OVER, shorten, type HomeHabit, type HomeKind, type WeekMark } from './homeDay';
import { HomeDial } from './HomeDial';
import s from './HomeScreen.module.css';

const t = vi.home;
/** A row just ticked stays where it is this long, so its ✓ is seen there and a second tap does not land on the row
 *  that would move up into its place. */
export const HOLD_MS = 900;

/** Hôm nay (#/), where the page opens: beside the day as a dial with today's habits on it, what waits for an answer, the
 *  habits as rows with the late ones first, then what can wait. With no habit yet: the same dial and one question.
 *  Also renders the sheets opened from it (DaySheets). */
export function HomeScreen({ sheet }: { sheet?: TodaySheet }) {
  const data = useData();
  const items = useTimeline();
  const { today, nowMin } = useToday();
  const settings = useSettings();
  const plans = usePlanSummaries();
  const addYourself = useAddYourself();
  const titleRef = useRef<HTMLHeadingElement>(null);
  const listRef = useRef<HTMLDivElement>(null);

  const day = useMemo(() => homeDay(items, today, nowMin, settings.dayStartMin), [items, today, nowMin, settings.dayStartMin]);
  const { held, hold } = useHeldRows(listRef);
  const rows = useMemo(() => {
    const all = [...day.late, ...day.upcoming, ...day.done, ...day.off];
    const of = (kind: HomeKind) => all.filter((h) => (held.get(h.habit.id) ?? h.kind) === kind);
    // A held row goes back among its group by the clock, where it was.
    const at = (h: HomeHabit) => (h.timeMin === undefined ? 9999 : dayRel(h.timeMin, settings.dayStartMin));
    const byTime = (a: HomeHabit, b: HomeHabit) => at(a) - at(b);
    const group = (kind: HomeKind) => (held.size > 0 ? of(kind).sort(byTime) : of(kind));
    return { late: group('late'), upcoming: group('upcoming'), done: group('done'), off: group('off') };
  }, [day, held, settings.dayStartMin]);
  const todo = rows.late.length + rows.upcoming.length;
  const total = todo + rows.done.length + rows.off.length;
  const any = total > 0;
  const short = total > SHORT_OVER;
  const parts = short ? shorten(rows.late, rows.upcoming) : { early: [], late: rows.late, upcoming: rows.upcoming, later: [] };
  const [unfolded, setUnfolded] = useState<ReadonlySet<FoldName>>(new Set());
  const unfold = useCallback((name: FoldName, open: boolean) => {
    setUnfolded((was) => {
      const now = new Set(was);
      if (open) now.add(name);
      else now.delete(name);
      return now;
    });
  }, []);
  useInsertedRow(listRef, unfolded, unfold);

  // The shell keeps the scroll of the page before this one (AppShell), for the sheets.
  useEffect(() => {
    document.scrollingElement?.scrollTo?.({ top: 0 });
  }, []);

  const toggle = (h: HomeHabit) => {
    // Asked before the check-off, which takes this habit off the pending ones too.
    const last = isLastPending(data, h.habit.id, today);
    const done = h.state === 'done';
    if (!(done ? uncheck(h.habit.id, today) : checkOff(data, h.habit, h.action, today))) return;
    hold(h.habit.id, h.kind);
    tap(settings.haptics);
    playCue(done ? 'erase' : last ? 'square' : 'stroke', settings.sound);
  };

  const focusFirst = () => (listRef.current?.querySelector<HTMLElement>('button') ?? titleRef.current)?.focus({ preventScroll: true });
  const line = (h: HomeHabit) => {
    const next = h.habit.id === day.next;
    return <HabitLine key={h.habit.id} item={h} next={next} oneLine={short && !next} onToggle={() => toggle(h)} />;
  };
  const fold = (name: FoldName) => ({ name, open: unfolded.has(name), onOpen: (open: boolean) => unfold(name, open) });
  const count = (n: number) => (short ? n : undefined);

  const waiting = (part: 'first' | 'last') => (
    <div className={s.waiting}>
      <WaitingCards
        part={part}
        nowMin={nowMin}
        onAnswered={focusFirst}
        onDraftLeave={() => titleRef.current?.focus({ preventScroll: true })}
        onReviewLater={focusFirst}
      />
    </div>
  );

  return (
    <div className={s.screen}>
      <h1 ref={titleRef} tabIndex={-1} className="visually-hidden">
        {t.title}
      </h1>
      <HomeDial
        day={day}
        nowMin={nowMin}
        wake={wakeEntry(data.entries)?.timeMin}
        sleep={sleepEntry(data.entries)?.timeMin}
        motion={settings.skyMotion}
        dayStart={settings.dayStartMin}
        onPress={toggle}
      />
      <div className={s.side}>
        {waiting('first')}
        {any ? null : <EmptyDay />}
        <div ref={listRef} className={s.list}>
          <Group show={rows.late.length > 0} kind="late" title={t.group.late} mark="!" count={count(rows.late.length)}>
            {parts.early.length > 0 ? (
              <Fold {...fold('early')} late label={t.early(parts.early.length, formatMin(parts.early[0]?.timeMin ?? 0))}>
                {parts.early.map(line)}
              </Fold>
            ) : null}
            <Rows>{parts.late.map(line)}</Rows>
          </Group>
          <Group show={rows.upcoming.length > 0} title={t.group.upcoming} count={count(rows.upcoming.length)}>
            <Rows>{parts.upcoming.map(line)}</Rows>
            {parts.later.length > 0 ? (
              <Fold {...fold('later')} label={t.later(parts.later.length, lastHour(parts.later))}>
                {parts.later.map(line)}
              </Fold>
            ) : null}
          </Group>
          {/* With nothing left to do, what was done is the page. */}
          <Group show={rows.done.length > 0} title={t.group.done} mark="✓" count={count(rows.done.length)} fold={short && todo > 0 ? fold('done') : undefined}>
            <Rows>{rows.done.map(line)}</Rows>
          </Group>
          <Group show={rows.off.length > 0} title={t.group.off} count={count(rows.off.length)} fold={short ? fold('off') : undefined}>
            <Rows>{rows.off.map(line)}</Rows>
          </Group>
          <Group show={plans.length > 0} title={t.group.plans}>
            <Rows>
              {plans.map((p) => (
                <PlanLine key={p.plan.id} item={p} />
              ))}
            </Rows>
          </Group>
          {any ? (
            <Button variant="text" className={s.yourself} onClick={addYourself}>
              {t.addYourself}
            </Button>
          ) : null}
        </div>
        {waiting('last')}
      </div>
      <DaySheets
        sheet={sheet}
        returnFocus={(entryId) => listRef.current?.querySelector<HTMLElement>(`[data-plan-entry="${CSS.escape(entryId)}"]`) ?? null}
      />
    </div>
  );
}

/** Rows just pressed, each in the group it was in, until HOLD_MS after the press. Moving one takes the focus off its
 *  tick, so it is given back. */
function useHeldRows(listRef: { readonly current: HTMLElement | null }) {
  const [held, setHeld] = useState<ReadonlyMap<Id, HomeKind>>(new Map());
  const timers = useRef(new Map<Id, ReturnType<typeof setTimeout>>());
  const refocus = useRef<Id | null>(null);
  useEffect(() => {
    const running = timers.current;
    return () => running.forEach((x) => clearTimeout(x));
  }, []);
  useLayoutEffect(() => {
    const id = refocus.current;
    refocus.current = null;
    if (id && (document.activeElement === null || document.activeElement === document.body)) reachable(tickOf(listRef.current, id))?.focus({ preventScroll: true });
  });
  const hold = (id: Id, kind: HomeKind) => {
    clearTimeout(timers.current.get(id));
    // A second press inside the hold keeps the first group: the row has not moved yet.
    setHeld((m) => (m.has(id) ? m : new Map(m).set(id, kind)));
    timers.current.set(
      id,
      setTimeout(() => {
        timers.current.delete(id);
        if (document.activeElement === tickOf(listRef.current, id)) refocus.current = id;
        setHeld((m) => {
          const next = new Map(m);
          next.delete(id);
          return next;
        });
      }, HOLD_MS),
    );
  };
  return { held, hold };
}

const tickOf = (list: HTMLElement | null, id: Id) => list?.querySelector<HTMLElement>(`[data-tick="${CSS.escape(id)}"]`) ?? null;

/** The element, or the button of the closed fold it is in. */
const reachable = (el: HTMLElement | null) => {
  const closed = el?.closest<HTMLElement>('[data-fold][hidden]');
  return closed ? document.getElementById(closed.getAttribute('aria-labelledby') ?? '') : el;
};

const lastHour = (list: readonly HomeHabit[]) => {
  const min = list.findLast((h) => h.timeMin !== undefined)?.timeMin;
  return min === undefined ? undefined : formatMin(min);
};

/** The habit just added by hand: its fold opens, its row comes into view, takes focus and shows itself once
 *  (data-fresh, which nothing else reads). */
function useInsertedRow(
  listRef: { readonly current: HTMLElement | null },
  unfolded: ReadonlySet<FoldName>,
  unfold: (name: FoldName, open: boolean) => void,
) {
  const insertion = useUIStore((st) => st.insertion);
  useEffect(() => {
    if (!insertion) return;
    const name = listRef.current?.querySelector<HTMLElement>(`[data-name="${CSS.escape(insertion.habitId)}"]`);
    const closed = name?.closest<HTMLElement>('[data-fold][hidden]');
    if (closed) {
      unfold(closed.dataset.fold as FoldName, true);
      return; // and again once it is open
    }
    name?.scrollIntoView?.({ block: 'center', behavior: prefersReducedMotion() ? 'auto' : 'smooth' });
    name?.focus({ preventScroll: true });
    name?.closest('li')?.setAttribute('data-fresh', '');
    setInsertion(null);
  }, [insertion, listRef, unfolded, unfold]);
}

type FoldName = 'early' | 'later' | 'done' | 'off';
interface FoldState {
  name: FoldName;
  open: boolean;
  onOpen: (open: boolean) => void;
}

function Rows({ children }: { children: ReactNode[] | ReactNode }) {
  return <ul className={s.rows}>{children}</ul>;
}

/** A group under its name. `fold`: the name is a button that opens it. */
function Group(props: { show: boolean; title: string; kind?: 'late'; mark?: string; count?: number; fold?: FoldState; children: ReactNode }) {
  const { fold } = props;
  const id = useId();
  if (!props.show) return null;
  const name = (
    <span>
      {props.mark ? <span aria-hidden="true">{props.mark} </span> : null}
      {props.title}
      {props.count === undefined ? null : ' '}
      {props.count === undefined ? null : <span className={s.count}>{props.count}</span>}
    </span>
  );
  return (
    <section className={cx(s.group, fold && s.folded)}>
      <h2 className={cx(s.groupName, props.kind === 'late' && s.lateName)}>
        {fold ? <FoldButton id={id} fold={fold}>{name}</FoldButton> : name}
      </h2>
      {fold ? <FoldBody id={id} fold={fold}>{props.children}</FoldBody> : props.children}
    </section>
  );
}

/** Rows of a long list behind one line that says how many. */
function Fold(props: FoldState & { label: string; late?: boolean; children: ReactNode }) {
  const id = useId();
  return (
    <>
      <div className={cx(s.fold, props.late && s.lateName)}>
        <FoldButton id={id} fold={props}>
          {props.label}
        </FoldButton>
      </div>
      <FoldBody id={id} fold={props}>
        <Rows>{props.children}</Rows>
      </FoldBody>
    </>
  );
}

function FoldButton({ id, fold, children }: { id: string; fold: FoldState; children: ReactNode }) {
  return (
    <button type="button" id={id} className={s.foldButton} aria-expanded={fold.open} aria-controls={`${id}-rows`} onClick={() => fold.onOpen(!fold.open)}>
      {children}
      <span className={cx(s.caret, fold.open && s.caretOpen)}>
        <Icon name="chevron" size={16} />
      </span>
    </button>
  );
}

function FoldBody({ id, fold, children }: { id: string; fold: FoldState; children: ReactNode }) {
  return (
    <div id={`${id}-rows`} role="group" aria-labelledby={id} data-fold={fold.name} hidden={!fold.open}>
      {children}
    </div>
  );
}

/** `next`: the first still to come, stronger than the rest. `oneLine`: a long list's row; its seven days show when it is
 *  pointed at or holds the focus. */
function HabitLine(props: { item: HomeHabit; next: boolean; oneLine: boolean; onToggle: () => void }) {
  const { item, next, oneLine, onToggle } = props;
  const { habit, action, state } = item;
  const nav = useNav();
  const data = useData();
  const { today } = useToday();
  const acked = useProgress().rhythmAck[habit.id] === today;
  const week = useMemo(() => lastSeven(data, item, today), [data, item, today]);
  const done = state === 'done';
  const late = item.kind === 'late';
  const time = item.timeMin === undefined ? undefined : formatMin(item.timeMin);
  const off = state === 'done' || state === 'pending' ? undefined : t.offWhy[state];
  const weekSays = t.weekName(week.map((d) => `${t.weekDay[d.weekday]} ${t.weekState[d.mark]}`).join(', '));
  const twice = state === 'pending' && item.stats.rhythm.state === 'missedTwice' && !acked;
  const open = () => nav.go(paths.habit(habit.id));

  return (
    <li className={cx(s.row, late && s.late, done && s.done, item.kind === 'off' && s.off, next && s.next, oneLine && s.one)}>
      <span className={s.time}>{time}</span>
      <span className={s.what}>
        <button type="button" className={s.name} data-name={habit.id} title={item.anchor ? afterLine(item.anchor.kind, item.anchor.label) : undefined} onClick={open}>
          {action}
        </button>
        {twice ? (
          <button type="button" className={s.twice} title={oneLine ? t.missedTwice : undefined} onClick={open}>
            {oneLine ? t.missedTwiceShort : t.missedTwice}
          </button>
        ) : off ? (
          <span className={s.sub}>{off}</span>
        ) : null}
        <span role="img" aria-label={weekSays} title={weekSays} className={s.week}>
          {week.map((d) => (
            <WeekSign key={d.date} mark={d.mark} />
          ))}
        </span>
      </span>
      {state === 'paused' ? (
        <span />
      ) : (
        <button type="button" className={s.tick} data-tick={habit.id} aria-pressed={done} aria-label={vi.today.checkLabel(action)} onClick={onToggle}>
          <span className={s.ring}>
            <Icon name="check" size={16} />
          </span>
        </button>
      )}
    </li>
  );
}

/** One day of the seven, drawn small: ✓ done, ! missed, a ring still open (dashed: not logged), a dash rested, a dot
 *  not due. */
function WeekSign({ mark }: { mark: WeekMark }) {
  return (
    <svg className={cx(s.sign, s[mark])} width="12" height="12" viewBox="0 0 12 12" aria-hidden="true" focusable="false">
      {mark === 'done' ? (
        <path d="M2.5 6.5L5 9l4.5-5.5" />
      ) : mark === 'missed' ? (
        <path d="M6 2v5M6 10v.01" />
      ) : mark === 'rest' ? (
        <path d="M3.5 6h5" />
      ) : (
        <circle cx="6" cy="6" r={mark === 'off' ? 0.5 : 3.5} />
      )}
    </svg>
  );
}

/** Something being cut down: how often it was avoided so far, and one more. */
function PlanLine({ item }: { item: PlanSummary }) {
  const { plan, entry } = item;
  const nav = useNav();
  const data = useData();
  const settings = useSettings();
  const { today } = useToday();
  const row = planRow(data, plan, today);
  return (
    <li className={cx(s.row, s.plan)}>
      <span className={s.time}>{entry.timeMin === undefined ? undefined : formatMin(entry.timeMin)}</span>
      <span className={s.what}>
        <button type="button" className={s.name} data-plan-entry={entry.id} onClick={() => nav.go(paths.breakPlan(plan.id))}>
          {entry.label}
        </button>
        <span className={s.sub}>{statusLine(row)}</span>
      </span>
      <Button variant="secondary" size="sm" aria-label={vi.breakPlan.row.avoidName(entry.label)} onClick={() => logAvoid(row, data, settings)}>
        <Icon name="shield" size={16} />
        {vi.breakPlan.row.avoid}
      </Button>
    </li>
  );
}

/** No habit yet: one question, three small answers, and the two ways to give another. Each leads to the buddy. */
function EmptyDay() {
  const ask = useAskBuddy();
  const addYourself = useAddYourself();
  return (
    <div className={s.empty}>
      <h2 className={s.question}>{t.emptyTitle}</h2>
      <ul className={s.starters}>
        {t.starters.map((x) => (
          <li key={x.icon}>
            <button type="button" className={s.starter} onClick={() => ask(x.words)}>
              <span className={s.icon} aria-hidden="true">
                <HabitGlyph name={x.icon} />
              </span>
              <span className={s.starterName}>{x.action}</span>
              <span className={s.sub}>{x.when}</span>
            </button>
          </li>
        ))}
      </ul>
      <Button onClick={() => ask(t.askWords)}>{t.tellBuddy}</Button>
      <Button variant="text" onClick={addYourself}>
        {t.addYourself}
      </Button>
    </div>
  );
}
