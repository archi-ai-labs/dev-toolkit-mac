import { useEffect, useId, useMemo, useRef, useState, type KeyboardEvent, type PointerEvent } from 'react';
import { depthNow, paths, useNav, type Nav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { formatMin } from '../../copy/format';
import { peopleParts } from '../../copy/sentences';
import { shownIcon } from '../../domain/activityIcon';
import { finishRating, rateEntry, updateEntry } from '../../domain/commands';
import { dayRel } from '../../domain/time';
import type { Id, Minute, Rating, ScorecardEntry } from '../../domain/types';
import { prefersReducedMotion } from '../../platform/env';
import { playCue, type Cue } from '../../platform/sound';
import { apply, useAppStore } from '../../store/appStore';
import { useActiveIdentities, useSettings, useSortedEntries } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { Field, ScheduleField, TextInput } from '../../ui/Field';
import { Icon } from '../../ui/Icon';
import { PinnedFooter, StepHeader, VisuallyHidden } from '../../ui/Layout';
import { IconGlyph } from '../scorecard/IconPicker';
import { rerunBaseNow, useFinishRerun } from '../scorecard/rerun';
import { CardSky, Jar, type CardPeriod } from './art';
import { clearRateOpenedFromList, useStepTo, wasRateOpenedFromList } from './flow';
import s from './RatePass.module.css';

const RATINGS: readonly Rating[] = ['+', '=', '-'];
/** How far above a jar a dragged card still counts as over it, in px. */
const JAR_REACH = 32;
/** A drag shorter than this is a slip of the finger, not a throw. */
const DRAG_MIN = 8;

/** A card's part of the day by its time: morning before 11:00, noon to 14:00, afternoon to 18:00, then
 *  night (each against the day's own start, so 01:00 is still the night before). */
function periodAt(min: Minute, dayStartMin: Minute): CardPeriod {
  const at = dayRel(min, dayStartMin);
  const edge = (h: number) => dayRel(h * 60, dayStartMin);
  return at < edge(11) ? 'morning' : at < edge(14) ? 'noon' : at < edge(18) ? 'afternoon' : 'night';
}

/** The card leans with the finger, up to 14°. */
const turnOf = (dx: number) => Math.max(-14, Math.min(14, dx / 12));
const ADVANCE_MS = 200;
/** The first-run pass shows one card at a time; a rating sends it into its jar before the next. */
const FLY_MS = 420;
/** Each jar lands its card with its own pitch: Có giúp higher, Đi ngược lower. */
const DROP: Record<Rating, Cue> = { '+': 'dropHigh', '=': 'dropMid', '-': 'dropLow' };

type Panel = 'reason' | 'schedule' | null;

/** First unrated entry. With everything rated, the first-run pass resumes at its end (the summary
 *  button); "Đánh giá lại" starts over from the top. The re-run always starts at the top: every entry
 *  is asked again (SPEC §14.4 S2). */
function startIndex(entries: readonly ScorecardEntry[], mode: RatePassMode): number {
  if (mode === 'rerun') return 0;
  const firstUnrated = entries.findIndex((e) => e.rating === null);
  if (firstUnrated >= 0) return firstUnrated;
  return mode === 'editDay' ? 0 : entries.length;
}

type RatePassMode = 'onboarding' | 'editDay' | 'rerun';

/** S2 -> S1. Only S1 pushes S2, so a pushed S2 pops back to it rather than stacking a second S1; a
 *  deep-linked S2 is replaced by S1, which keeps whatever base this entry carries. */
function backToList(nav: Nav): void {
  if (depthNow() > 0) nav.back();
  else nav.go(paths.rerun, { replace: true, state: { rerunBase: rerunBaseNow() } });
}

const isPlainEnter = (e: KeyboardEvent) => e.key === 'Enter' && !e.nativeEvent.isComposing && e.keyCode !== 229;

/** O4 Đánh giá từng việc (#/onboarding/rate); also #/edit-day/rate with mode 'editDay', and S2
 *  #/scorecard/again/rate with mode 'rerun' (SPEC §14.4). SPEC §4 O4, T4. */
export function RatePass(props: { mode: RatePassMode }) {
  const t = vi.onboarding.rate;
  // S2 rates like Sửa ngày (the current rating checked, Bỏ qua keeps it); it differs in its header,
  // its finish label and what finishing does.
  const isEditDay = props.mode !== 'onboarding';
  const isRerun = props.mode === 'rerun';
  // The first run asks one card at a time and drops it into a jar; Sửa ngày and S2 keep the whole list,
  // where earlier answers stay in view.
  const cardMode = props.mode === 'onboarding';
  const { sound } = useSettings();
  const nav = useNav();
  const stepTo = useStepTo();
  const finishRerun = useFinishRerun();
  const ids = useId();
  const questionId = `${ids}-question`;
  const labelId = (i: number) => `${ids}-label-${i}`;

  const entries = useSortedEntries();
  const statements = useActiveIdentities().map((i) => i.statement);

  const [index, setIndex] = useState(() => startIndex(entries, props.mode));
  const [panel, setPanel] = useState<Panel>(null);
  const [reason, setReason] = useState('');
  const [openedFromList] = useState(wasRateOpenedFromList);
  /** The reason field has focus (the phone keyboard is up): nothing stays pinned over it. */
  const [typing, setTyping] = useState(false);
  const typingReason = typing && panel === 'reason';

  const titleRef = useRef<HTMLHeadingElement>(null);
  const screenRef = useRef<HTMLDivElement>(null);
  const cardRef = useRef<HTMLDivElement>(null);
  const footerRef = useRef<HTMLDivElement>(null);
  const items = useRef(new Map<Id, HTMLLIElement>());
  const radios = useRef<(HTMLButtonElement | null)[]>([]);
  const advanceTimer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const scrolledOnce = useRef(false);
  const focusPanel = useRef(false);
  const focusRadios = useRef(false);
  const wasAtEnd = useRef<boolean | null>(null);

  // S2 guard, checked once on mount: with no entry besides the bookends there is nothing to re-rate, so
  // the user returns to S1 (SPEC §14.2). The ref keeps StrictMode's second effect from popping twice.
  const [emptyAtOpen] = useState(() => isRerun && !entries.some((e) => !e.role));
  const redirected = useRef(false);
  useEffect(() => {
    if (!emptyAtOpen || redirected.current) return;
    redirected.current = true;
    backToList(nav);
  }, [emptyAtOpen, nav]);

  const total = entries.length;
  const dayStartMin = useAppStore((st) => st.data.settings.dayStartMin);
  // An entry without a time takes the part of the day of the last timed one above it.
  const periods = useMemo(() => {
    const out: CardPeriod[] = [];
    for (const e of entries) {
      out.push(e.timeMin !== undefined ? periodAt(e.timeMin, dayStartMin) : (out.at(-1) ?? 'morning'));
    }
    return out;
  }, [entries, dayStartMin]);

  // The first run's card can be dragged into a jar, as well as rated by tapping one.
  const [drag, setDrag] = useState<{ dx: number; dy: number } | null>(null);
  const [hot, setHot] = useState<Rating | null>(null);
  const dragStart = useRef<{ x: number; y: number; id: number } | null>(null);
  const dragAt = useRef<{ dx: number; dy: number } | null>(null);
  const endDrag = () => {
    dragAt.current = null;
    setDrag(null);
  };
  const atEnd = index >= total;
  const focused = atEnd ? undefined : entries[index];
  const anyRated = entries.some((e) => e.rating !== null);
  const checkedIndex = focused?.rating ? RATINGS.indexOf(focused.rating) : -1;
  const tabStop = checkedIndex >= 0 ? checkedIndex : 0;

  useEffect(() => {
    clearRateOpenedFromList();
    titleRef.current?.focus({ preventScroll: true });
    return () => clearTimeout(advanceTimer.current);
  }, []);

  // The focused row sits at 40% of the viewport (scroll-margin-top in the CSS does the offset).
  const focusedId = focused?.id;
  useEffect(() => {
    if (!focusedId) return;
    const smooth = scrolledOnce.current && !prefersReducedMotion();
    scrolledOnce.current = true;
    items.current.get(focusedId)?.scrollIntoView?.({ block: 'start', behavior: smooth ? 'smooth' : 'auto' });
  }, [focusedId]);

  // Reaching the end swaps the rating buttons for the finish button; focus follows instead of
  // dropping to the page.
  useEffect(() => {
    const before = wasAtEnd.current;
    wasAtEnd.current = atEnd;
    if (before === false && atEnd) footerRef.current?.querySelector<HTMLElement>('[data-finish]')?.focus();
  }, [atEnd]);

  // A control that hid itself (the bottom "Quay lại" on reaching the first entry) hands focus to the
  // answers for the entry now in focus.
  useEffect(() => {
    if (!focusRadios.current) return;
    focusRadios.current = false;
    radios.current[tabStop]?.focus();
  });

  useEffect(() => {
    if (!focusPanel.current || !panel || !focused) return;
    focusPanel.current = false;
    // One panel at a time: under the focused row, or under the card in the first run.
    const root = screenRef.current;
    const target =
      panel === 'reason'
        ? root?.querySelector<HTMLElement>('[data-panel] input')
        : root?.querySelector<HTMLElement>('[data-panel] [role="radio"][tabindex="0"]');
    target?.focus();
  }, [panel, focused]);

  const goTo = (i: number) => {
    clearTimeout(advanceTimer.current);
    setPanel(null);
    setIndex(Math.max(0, Math.min(i, total)));
  };

  const rate = (rating: Rating) => {
    if (!focused) return;
    // Keep a reason typed for this entry. A tap on a jar blurs the field and saves it first; a drag
    // keeps the focus in the field, so it is saved here.
    if (panel === 'reason') saveReason();
    const note = useAppStore.getState().data.entries[focused.id]?.ratingNote;
    apply(rateEntry, { id: focused.id, rating, note });
    clearTimeout(advanceTimer.current);
    const next = index + 1;
    // The pause lets the chosen button show as selected before the next entry takes over; in the first
    // run the card flies into the jar meanwhile, and lands with a sound just before it vanishes.
    const still = prefersReducedMotion();
    if (cardMode) playCue(DROP[rating], sound, still ? 0 : FLY_MS - 40);
    if (still) {
      endDrag();
      goTo(next);
      return;
    }
    if (cardMode) flyToJar(rating);
    advanceTimer.current = setTimeout(
      () => {
        endDrag();
        goTo(next);
      },
      cardMode ? FLY_MS : ADVANCE_MS,
    );
  };

  const flyToJar = (rating: Rating) => {
    const card = cardRef.current;
    const jar = radios.current[RATINGS.indexOf(rating)];
    if (!card || !jar || typeof card.animate !== 'function') return;
    // A dragged card starts from where the finger left it; its place in the layout is that minus the drag.
    const at = dragAt.current;
    const from = card.getBoundingClientRect();
    const to = jar.getBoundingClientRect();
    const dx = to.left + to.width / 2 - (from.left + from.width / 2 - (at?.dx ?? 0));
    const dy = to.top + to.height / 3 - (from.top + from.height / 2 - (at?.dy ?? 0));
    card.animate(
      [
        { transform: at ? `translate(${at.dx}px, ${at.dy}px) rotate(${turnOf(at.dx)}deg)` : 'none', opacity: 1 },
        { transform: `translate(${dx}px, ${dy}px) scale(0.2) rotate(-14deg)`, opacity: 0 },
      ],
      { duration: FLY_MS, easing: 'cubic-bezier(0.45, 0, 0.75, 1)', fill: 'forwards' },
    );
  };

  const jarAt = (x: number, y: number): Rating | null => {
    for (const [i, r] of RATINGS.entries()) {
      const b = radios.current[i]?.getBoundingClientRect();
      if (b && x >= b.left && x <= b.right && y >= b.top - JAR_REACH && y <= b.bottom) return r;
    }
    return null;
  };

  const onCardDown = (e: PointerEvent<HTMLDivElement>) => {
    if (!e.isPrimary || e.button !== 0) return;
    dragStart.current = { x: e.clientX, y: e.clientY, id: e.pointerId };
    e.currentTarget.setPointerCapture?.(e.pointerId);
  };

  const onCardMove = (e: PointerEvent<HTMLDivElement>) => {
    const start = dragStart.current;
    if (!start || start.id !== e.pointerId) return;
    const at = { dx: e.clientX - start.x, dy: e.clientY - start.y };
    dragAt.current = at;
    setDrag(at);
    setHot(jarAt(e.clientX, e.clientY));
  };

  // Let go over a jar, the card goes into it; anywhere else, it springs back onto the deck.
  const onCardUp = (e: PointerEvent<HTMLDivElement>) => {
    const start = dragStart.current;
    if (!start || start.id !== e.pointerId) return;
    dragStart.current = null;
    setHot(null);
    const at = dragAt.current;
    const target = e.type === 'pointerup' ? jarAt(e.clientX, e.clientY) : null;
    if (target && at && Math.hypot(at.dx, at.dy) > DRAG_MIN) rate(target);
    else endDrag();
  };

  const openPanel = (p: Exclude<Panel, null>) => {
    if (panel === p) {
      setPanel(null);
      return;
    }
    if (p === 'reason') setReason(focused?.ratingNote ?? '');
    focusPanel.current = true;
    setPanel(p);
  };

  const previous = () => {
    if (index - 1 <= 0) focusRadios.current = true;
    goTo(index - 1);
  };

  const saveReason = () => {
    if (!focused) return;
    const note = reason.trim() || undefined;
    if (note !== (useAppStore.getState().data.entries[focused.id]?.ratingNote ?? undefined)) {
      apply(updateEntry, { id: focused.id, patch: { ratingNote: note } });
    }
  };

  const returnToEditDay = () => {
    if (openedFromList) nav.back(paths.editDay);
    else nav.go(paths.editDay, { replace: true });
  };

  // Finishing and "Để sau" both record ratedAt; unrated entries simply stay null. The re-run's finish
  // and "Giữ phần còn lại" record a run instead, and never call finishRating.
  const finish = () => {
    clearTimeout(advanceTimer.current);
    if (isRerun) {
      finishRerun();
      return;
    }
    apply(finishRating, {});
    if (isEditDay) returnToEditDay();
    else stepTo('summary');
  };

  const back = () => {
    clearTimeout(advanceTimer.current);
    if (isRerun) backToList(nav);
    else if (isEditDay) returnToEditDay();
    else stepTo('identity');
  };

  // Roving focus inside the radiogroup. Arrows only move: selecting advances to the next entry, so it
  // stays on Space, Enter or a tap.
  const onRadioKey = (i: number) => (e: KeyboardEvent<HTMLButtonElement>) => {
    const step: Record<string, number> = { ArrowDown: 1, ArrowRight: 1, ArrowUp: -1, ArrowLeft: -1 };
    let to: number | undefined;
    if (e.key in step) to = (i + (step[e.key] ?? 0) + RATINGS.length) % RATINGS.length;
    else if (e.key === 'Home') to = 0;
    else if (e.key === 'End') to = RATINGS.length - 1;
    if (to === undefined) return;
    e.preventDefault();
    radios.current[to]?.focus();
  };

  const people = peopleParts(statements);
  const jarCounts: Record<Rating, number> = { '+': 0, '=': 0, '-': 0 };
  for (const e of entries) if (e.rating) jarCounts[e.rating] += 1;
  const counter = focused ? t.counter(index + 1, total) : '';

  if (emptyAtOpen) return null;

  const renderPanel = (e: ScorecardEntry) =>
    panel === 'reason' ? (
      <div data-panel className={cx(s.panel, cardMode && s.cardPanel)}>
        <Field label={t.reasonLabel}>
          {(c) => (
            <TextInput
              {...c}
              value={reason}
              autoComplete="off"
              autoCapitalize="sentences"
              enterKeyHint="done"
              onChange={(ev) => setReason(ev.target.value)}
              onFocus={() => setTyping(true)}
              onBlur={() => {
                setTyping(false);
                saveReason();
              }}
              onKeyDown={(ev) => {
                if (!isPlainEnter(ev)) return;
                ev.preventDefault();
                saveReason();
                // Done typing: the next step is the rating, and leaving the field closes the keyboard.
                radios.current[tabStop]?.focus();
              }}
            />
          )}
        </Field>
      </div>
    ) : panel === 'schedule' ? (
      <div data-panel className={cx(s.panel, s.panelWide)}>
        <ScheduleField
          label={t.scheduleLabel}
          value={e.schedule}
          onChange={(schedule) => apply(updateEntry, { id: e.id, patch: { schedule } })}
        />
      </div>
    ) : null;

  const left = total - index - 1;

  return (
    <div ref={screenRef} className={cx(s.screen, typingReason && s.typing)}>
      {/* Only the question part is sticky: with the header in it as well, the pinned layers left no room
          for the focused row on a short phone. */}
      <div className={s.header}>
        <StepHeader
          step={isRerun ? 2 : isEditDay ? undefined : 3}
          total={isRerun ? 2 : isEditDay ? undefined : 3}
          numbered={cardMode}
          onBack={back}
          right={{ label: isRerun ? vi.scorecardRun.keepRest : vi.common.later, onClick: finish }}
        />
      </div>
      <div className={s.top}>
        {/* The first run counts under its deck instead ("1/6"). */}
        {focused && !cardMode && <p className={s.counter}>{counter}</p>}
        <h1 ref={titleRef} id={questionId} tabIndex={-1} className={s.question}>
          {people.length > 0 ? (
            <>
              {t.questionLead}{' '}
              {people.map((p, i) => (p.own ? <span key={i} className={s.own}>{p.text}</span> : p.text))}?
            </>
          ) : (
            t.questionNoIdentity
          )}
        </h1>
      </div>

      {!anyRated && <p className={s.note}>{t.firstNote}</p>}

      {cardMode && focused ? (
        <div className={s.cardArea}>
          {/* A deck of playing cards: the next entries' skies peek out behind the one being asked. */}
          <div className={s.deck}>
            {[2, 1].map((k) =>
              left >= k ? (
                <div key={k} className={cx(s.playCard, k === 2 ? s.back2 : s.back1)} aria-hidden="true">
                  <CardSky period={periods[index + k] ?? 'morning'} className={s.sky} />
                </div>
              ) : null,
            )}
            <div
              key={focused.id}
              ref={cardRef}
              className={cx(s.playCard, s.front, drag && s.dragging)}
              style={drag ? { transform: `translate(${drag.dx}px, ${drag.dy}px) rotate(${turnOf(drag.dx)}deg)` } : undefined}
              onPointerDown={onCardDown}
              onPointerMove={onCardMove}
              onPointerUp={onCardUp}
              onPointerCancel={onCardUp}
            >
              <CardSky period={periods[index] ?? 'morning'} className={s.sky} />
              {focused.timeMin !== undefined && (
                <span className={cx(s.cardTime, periods[index] === 'night' && s.cardTimeNight)}>
                  {formatMin(focused.timeMin)}
                </span>
              )}
              <span className={s.cardIcon} aria-hidden="true">
                {focused.role ? (
                  <Icon name={focused.role === 'wake' ? 'sunrise' : 'moon'} size={24} />
                ) : (
                  <IconGlyph icon={shownIcon(focused)} plain="dot" size={24} />
                )}
              </span>
              <span id={labelId(index)} className={s.cardLabel}>
                {focused.label}
              </span>
            </div>
          </div>
          <p className={s.deckCount} aria-hidden="true">
            {index + 1}/{total}
          </p>
          {renderPanel(focused)}
        </div>
      ) : (
        <ol className={s.list} aria-label={t.listLabel}>
          {entries.map((e, i) => {
            const isFocused = i === index;
            const time = e.timeMin === undefined ? '' : formatMin(e.timeMin);
            const ratingText = e.rating ? t.rated(vi.common.ratingSpoken[e.rating]) : t.unrated;
            return (
              <li
                key={e.id}
                ref={(el) => {
                  if (el) items.current.set(e.id, el);
                  else items.current.delete(e.id);
                }}
                className={s.item}
              >
                <button
                  type="button"
                  className={cx(s.row, isFocused && s.focused)}
                  aria-current={isFocused || undefined}
                  aria-label={[time, e.label, ratingText].filter(Boolean).join(', ')}
                  onClick={() => goTo(i)}
                >
                  <span className={s.time}>{time}</span>
                  <span id={labelId(i)} className={s.label}>
                    {e.label}
                  </span>
                  <span className={s.glyph} aria-hidden="true">
                    {e.rating ? vi.common.ratingGlyph[e.rating] : ''}
                  </span>
                </button>

                {isFocused && renderPanel(e)}
              </li>
            );
          })}
        </ol>
      )}

      <VisuallyHidden>
        <span aria-live="polite">{focused ? `${counter}, ${focused.label}` : ''}</span>
      </VisuallyHidden>

      <PinnedFooter sticky={!typingReason}>
        <div ref={footerRef} className={s.zone}>
          {focused ? (
            <div
              role="radiogroup"
              aria-labelledby={questionId}
              aria-describedby={labelId(index)}
              className={cx(s.ratings, cardMode && !anyRated && s.invite)}
            >
              {RATINGS.map((r, i) => (
                <button
                  key={r}
                  ref={(el) => {
                    radios.current[i] = el;
                  }}
                  type="button"
                  role="radio"
                  aria-checked={focused.rating === r}
                  tabIndex={i === tabStop ? 0 : -1}
                  aria-describedby={`${ids}-jar-${i}`}
                  className={cx(s.rating, hot === r && s.hot)}
                  onClick={() => rate(r)}
                  onKeyDown={onRadioKey(i)}
                >
                  <span className={s.jar} aria-hidden="true">
                    <Jar count={jarCounts[r]} kind={r} />
                  </span>
                  <span className={s.jarLabel}>
                    <span aria-hidden="true">{vi.common.ratingGlyph[r]} </span>
                    {vi.common.ratingLabel[r]}
                  </span>
                </button>
              ))}
              {/* Outside the buttons so the count is their description, not part of their name. */}
              {RATINGS.map((r, i) => (
                <span key={r} id={`${ids}-jar-${i}`} hidden>
                  {t.jarCount(jarCounts[r])}
                </span>
              ))}
            </div>
          ) : (
            <Button variant="primary" data-finish onClick={finish}>
              {isRerun ? vi.scorecardRun.finish : isEditDay ? vi.common.done : t.finish}
            </Button>
          )}

          <div className={s.textActions}>
            {index > 0 && (
              <Button variant="text" onClick={previous}>
                {vi.common.back}
              </Button>
            )}
            {focused && (
              <>
                <Button variant="text" onClick={() => goTo(index + 1)}>
                  {t.skip}
                </Button>
                <Button variant="text" aria-expanded={panel === 'reason'} onClick={() => openPanel('reason')}>
                  {t.addReason}
                </Button>
              </>
            )}
          </div>
          {focused && (
            <Button variant="text" aria-expanded={panel === 'schedule'} onClick={() => openPanel('schedule')}>
              {t.notEveryDay}
            </Button>
          )}
        </div>
      </PinnedFooter>
    </div>
  );
}
