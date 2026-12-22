import { useEffect, useLayoutEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { paths, useNav } from '../../app/routes';
import { formatMin } from '../../copy/format';
import { afterLine } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { shownIcon } from '../../domain/activityIcon';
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
import { homeDay, lastSeven, type HomeHabit, type HomeKind, type WeekMark } from './homeDay';
import { HomeSky } from './HomeSky';
import s from './HomeScreen.module.css';

const t = vi.home;
/** A row just ticked stays where it is this long, so its ✓ is seen there and a second tap does not land on the row
 *  that would move up into its place. */
export const HOLD_MS = 900;

/** Hôm nay (#/), where the page opens: the day as a sky with today's habits on it, what waits for an answer, the
 *  habits as rows with the late ones first, then what can wait. With no habit yet: the same sky and one question.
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
  const any = day.late.length + day.upcoming.length + day.done.length + day.off.length > 0;
  useInsertedRow(listRef);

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
  const row = (h: HomeHabit, big = false) => (
    <HabitLine key={h.habit.id} item={h} big={big} onToggle={() => toggle(h)} />
  );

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
      <HomeSky
        day={day}
        nowMin={nowMin}
        wake={wakeEntry(data.entries)?.timeMin}
        sleep={sleepEntry(data.entries)?.timeMin}
        motion={settings.skyMotion}
        onPress={toggle}
      />
      {waiting('first')}
      {any ? null : <EmptyDay />}
      <div ref={listRef} className={s.list}>
        {any ? <WeekHead item={day.late[0] ?? day.upcoming[0] ?? day.done[0] ?? day.off[0]} /> : null}
        <Group kind="late" title={t.group.late} mark="!">
          {rows.late.map((h) => row(h, true))}
        </Group>
        <Group title={t.group.upcoming}>{rows.upcoming.map((h) => row(h, h.habit.id === day.next))}</Group>
        <Group title={t.group.done} mark="✓">
          {rows.done.map((h) => row(h))}
        </Group>
        <Group title={t.group.off}>{rows.off.map((h) => row(h))}</Group>
        <Group title={t.group.plans}>
          {plans.map((p) => (
            <PlanLine key={p.plan.id} item={p} />
          ))}
        </Group>
        {any ? (
          <Button variant="text" className={s.yourself} onClick={addYourself}>
            {t.addYourself}
          </Button>
        ) : null}
      </div>
      {waiting('last')}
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
    if (id && (document.activeElement === null || document.activeElement === document.body)) tickOf(listRef.current, id)?.focus({ preventScroll: true });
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

/** The habit just added by hand: its row comes into view, takes focus and shows itself once (data-fresh, which
 *  nothing else reads). */
function useInsertedRow(listRef: { readonly current: HTMLElement | null }) {
  const insertion = useUIStore((st) => st.insertion);
  useEffect(() => {
    if (!insertion) return;
    const name = listRef.current?.querySelector<HTMLElement>(`[data-name="${CSS.escape(insertion.habitId)}"]`);
    name?.scrollIntoView?.({ block: 'center', behavior: prefersReducedMotion() ? 'auto' : 'smooth' });
    name?.focus({ preventScroll: true });
    name?.closest('li')?.setAttribute('data-fresh', '');
    setInsertion(null);
  }, [insertion, listRef]);
}

function Group(props: { title: string; kind?: 'late'; mark?: string; children: ReactNode[] }) {
  if (props.children.length === 0) return null;
  return (
    <section className={s.group}>
      <h2 className={cx(s.groupName, props.kind === 'late' && s.lateName)}>
        {props.mark ? <span aria-hidden="true">{props.mark} </span> : null}
        {props.title}
      </h2>
      <ul className={s.rows}>{props.children}</ul>
    </section>
  );
}

/** The weekdays over the squares, once for the whole list. */
function WeekHead({ item }: { item: HomeHabit | undefined }) {
  const data = useData();
  const { today } = useToday();
  if (!item) return null;
  return (
    <div className={s.weekHead} aria-hidden="true">
      {lastSeven(data, item, today).map((d) => (
        <span key={d.date}>{t.weekDay[d.weekday]}</span>
      ))}
    </div>
  );
}

const SIGN: Partial<Record<WeekMark, string>> = { done: '✓', missed: '!' };

function HabitLine(props: { item: HomeHabit; big: boolean; onToggle: () => void }) {
  const { item, big, onToggle } = props;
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
  const sub = off ?? (item.anchor ? afterLine(item.anchor.kind, item.anchor.label) : undefined);
  const twice = state === 'pending' && item.stats.rhythm.state === 'missedTwice' && !acked;
  const open = () => nav.go(paths.habit(habit.id));

  return (
    <li className={cx(s.row, big && s.big, late && s.late, done && s.done)}>
      <span className={s.time}>{time}</span>
      <span className={s.icon} aria-hidden="true">
        <HabitGlyph name={shownIcon({ label: action, icon: habit.icon }, habit.behavior)} />
      </span>
      <span className={s.what}>
        <button type="button" className={s.name} data-name={habit.id} onClick={open}>
          {action}
        </button>
        {twice ? (
          <button type="button" className={s.twice} onClick={open}>
            {t.missedTwice}
          </button>
        ) : sub ? (
          <span className={s.sub}>{sub}</span>
        ) : null}
      </span>
      <span
        role="img"
        aria-label={t.weekName(week.map((d) => `${t.weekDay[d.weekday]} ${t.weekState[d.mark]}`).join(', '))}
        className={s.week}
      >
        {week.map((d, i) => (
          <span key={d.date} className={cx(s.square, s[d.mark], i === week.length - 1 && s.isToday)}>
            {SIGN[d.mark]}
          </span>
        ))}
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
      <span className={s.icon} aria-hidden="true">
        <HabitGlyph name={shownIcon(entry)} />
      </span>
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
