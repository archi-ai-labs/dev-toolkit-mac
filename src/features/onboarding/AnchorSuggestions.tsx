import { useEffect, useRef, useState } from 'react';
import { paths, useNav } from '../../app/routes';
import { formatMin, scheduleLabel } from '../../copy/format';
import { capitalizeFirst, cueLead, lowerFirst } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { shownIcon } from '../../domain/activityIcon';
import type { AnchorRef, Candidate } from '../../domain/types';
import { useData } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { Icon } from '../../ui/Icon';
import { RowButton } from '../../ui/Layout';
import { IconGlyph } from '../scorecard/IconPicker';
import { useStartHabit } from '../wizard/start';
import { SproutArt } from './art';
import { useFirstHabitAnchors } from './flow';
import s from './AnchorSuggestions.module.css';

export interface AnchorSuggestionsProps {
  /** Called after the wizard has been started from a row. */
  onPicked?: () => void;
  /** Called first, before the wizard starts; O5 uses it to finish onboarding so the App guard lets
   *  the wizard route through. */
  onBeforeStart?: () => void;
  /** "Sửa ngày" with nothing to suggest; defaults to opening #/edit-day. O5 finishes onboarding first. */
  onEditDay?: () => void;
}

const refKey = (r: AnchorRef) => `${r.type}:${r.id}`;

/** "06:20"; an entry that is not on every day adds how often: "07:45, ngày làm việc". Nothing for a
 *  daily entry without a time. */
function cardSub(c: Candidate): string | undefined {
  const time = c.timeMin === undefined ? undefined : formatMin(c.timeMin);
  if (c.reasons.includes('daily')) return time;
  // A day list ("T2, T4") keeps its capitals mid-sentence; "Ngày làm việc" does not.
  const schedule = c.schedule.kind === 'custom' ? scheduleLabel(c.schedule) : lowerFirst(scheduleLabel(c.schedule));
  return capitalizeFirst(vi.today.entry.when(schedule, time));
}

/** The first-habit suggestions (spreadFirstHabitAnchors) on O5: one card per part of the day ("Sau khi
  uống cốc nước", its time), then "{n} việc khác", which lists the other usable entries as short rows
  (time, icon, name). Tapping a card or a row calls useStartHabit()({ anchor }) then onPicked?.(). With
  nothing eligible it shows one short line and "Sửa ngày" instead. */
export function AnchorSuggestions(props: AnchorSuggestionsProps) {
  const { top, rest } = useFirstHabitAnchors();
  const data = useData();
  const startHabit = useStartHabit();
  const { go } = useNav();
  const [showRest, setShowRest] = useState(false);
  const firstRestRef = useRef<HTMLButtonElement>(null);
  const t = vi.onboarding.summary;

  // "{n} việc khác" goes away once tapped, so focus moves to what it opened.
  useEffect(() => {
    if (showRest) firstRestRef.current?.focus();
  }, [showRest]);

  if (top.length === 0) {
    return (
      <div className={s.empty}>
        <p className={s.emptyText}>{t.noAnchors}</p>
        <Button variant="text" onClick={props.onEditDay ?? (() => go(paths.editDay))}>
          {t.editDay}
        </Button>
      </div>
    );
  }

  const pick = (anchor: AnchorRef) => {
    props.onBeforeStart?.();
    startHabit({ anchor });
    props.onPicked?.();
  };
  // Candidates here are entries; the icon is the one the timeline draws for it.
  const iconOf = (c: Candidate) => shownIcon(data.entries[c.ref.id] ?? c);

  return (
    <>
      <ul className={s.cards}>
        {top.map((c, i) => (
          <li key={refKey(c.ref)} className={i === 0 ? s.first : undefined}>
            {/* A sprout grows on the first card, which then nods once: a place to start. */}
            {i === 0 && <SproutArt className={s.sprout} />}
            <RowButton
              card
              icon={<IconGlyph icon={iconOf(c)} plain="dot" />}
              label={cueLead(c.kind, c.label)}
              sub={cardSub(c)}
              chevron
              onClick={() => pick(c.ref)}
            />
          </li>
        ))}
      </ul>
      {rest.length > 0 && !showRest && (
        <Button variant="text" className={s.restButton} onClick={() => setShowRest(true)}>
          {vi.today.collapsed(rest.length)}
        </Button>
      )}
      {showRest && (
        <ul className={s.rest}>
          {rest.map((c, i) => (
            <li key={refKey(c.ref)}>
              <button type="button" ref={i === 0 ? firstRestRef : undefined} className={s.line} onClick={() => pick(c.ref)}>
                <span className={s.time}>{c.timeMin === undefined ? '' : formatMin(c.timeMin)}</span>
                {/* Keeps the time and the name apart in the accessible name; a flex container drops it from layout. */}
                {' '}
                <span className={s.lineIcon}>
                  <IconGlyph icon={iconOf(c)} plain="dot" size={20} />
                </span>
                <span className={s.lineLabel}>{c.label}</span>
                <Icon name="chevron" size={18} />
              </button>
            </li>
          ))}
        </ul>
      )}
    </>
  );
}
