import { useEffect, useId, useRef, useState, type KeyboardEvent } from 'react';
import { depthNow, paths, useNav, type Nav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { formatMin } from '../../copy/format';
import { identityLine } from '../../copy/sentences';
import { finishRating, rateEntry, updateEntry } from '../../domain/commands';
import type { Id, Rating, ScorecardEntry } from '../../domain/types';
import { prefersReducedMotion } from '../../platform/env';
import { apply, useAppStore } from '../../store/appStore';
import { useActiveIdentities, useSortedEntries } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { Field, ScheduleField, TextInput } from '../../ui/Field';
import { PinnedFooter, StepHeader, VisuallyHidden } from '../../ui/Layout';
import { rerunBaseNow, useFinishRerun } from '../scorecard/rerun';
import { clearRateOpenedFromList, useStepTo, wasRateOpenedFromList } from './flow';
import s from './RatePass.module.css';

const RATINGS: readonly Rating[] = ['+', '=', '-'];
const ADVANCE_MS = 200;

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
    const li = items.current.get(focused.id);
    const target =
      panel === 'reason'
        ? li?.querySelector<HTMLElement>('[data-panel] input')
        : li?.querySelector<HTMLElement>('[data-panel] [role="radio"][tabindex="0"]');
    target?.focus();
  }, [panel, focused]);

  const goTo = (i: number) => {
    clearTimeout(advanceTimer.current);
    setPanel(null);
    setIndex(Math.max(0, Math.min(i, total)));
  };

  const rate = (rating: Rating) => {
    if (!focused) return;
    // Keep a reason typed for this entry (it was saved on blur, just before this tap).
    const note = useAppStore.getState().data.entries[focused.id]?.ratingNote;
    apply(rateEntry, { id: focused.id, rating, note });
    clearTimeout(advanceTimer.current);
    const next = index + 1;
    // The pause lets the chosen button show as selected before the next entry takes over.
    if (prefersReducedMotion()) goTo(next);
    else advanceTimer.current = setTimeout(() => goTo(next), ADVANCE_MS);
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

  const question = statements.length > 0 ? t.question : t.questionNoIdentity;
  const counter = focused ? t.counter(index + 1, total) : '';

  if (emptyAtOpen) return null;

  return (
    <div className={cx(s.screen, typingReason && s.typing)}>
      {/* Only the question part is sticky: with the header in it as well, the pinned layers left no room
          for the focused row on a short phone. */}
      <div className={s.header}>
        <StepHeader
          step={isRerun ? 2 : isEditDay ? undefined : 3}
          total={isRerun ? 2 : isEditDay ? undefined : 3}
          onBack={back}
          right={{ label: isRerun ? vi.scorecardRun.keepRest : vi.common.later, onClick: finish }}
        />
      </div>
      <div className={s.top}>
        {focused && <p className={s.counter}>{counter}</p>}
        <h1 ref={titleRef} id={questionId} tabIndex={-1} className={s.question}>
          {question}
        </h1>
        {statements.length > 0 && <p className={s.identity}>{identityLine(statements)}</p>}
      </div>

      {!anyRated && <p className={s.note}>{t.firstNote}</p>}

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

              {isFocused && panel === 'reason' && (
                <div data-panel className={s.panel}>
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
              )}
              {isFocused && panel === 'schedule' && (
                <div data-panel className={cx(s.panel, s.panelWide)}>
                  <ScheduleField
                    label={t.scheduleLabel}
                    value={e.schedule}
                    onChange={(schedule) => apply(updateEntry, { id: e.id, patch: { schedule } })}
                  />
                </div>
              )}
            </li>
          );
        })}
      </ol>

      <VisuallyHidden>
        <span aria-live="polite">{focused ? `${counter}, ${focused.label}` : ''}</span>
      </VisuallyHidden>

      <PinnedFooter sticky={!typingReason}>
        <div ref={footerRef} className={s.zone}>
          {focused ? (
            <div role="radiogroup" aria-labelledby={questionId} aria-describedby={labelId(index)} className={s.ratings}>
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
                  className={s.rating}
                  onClick={() => rate(r)}
                  onKeyDown={onRadioKey(i)}
                >
                  <span className={s.ratingGlyph} aria-hidden="true">
                    {vi.common.ratingGlyph[r]}
                  </span>
                  <span>{vi.common.ratingLabel[r]}</span>
                </button>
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
