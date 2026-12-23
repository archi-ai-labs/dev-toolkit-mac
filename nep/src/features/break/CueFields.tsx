import { useEffect, useId, useMemo, useRef, useState } from 'react';
import { formatMin } from '../../copy/format';
import { vi } from '../../copy/vi';
import type { BreakFeeling, BreakNeed, Id } from '../../domain/types';
import { useSortedEntries } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { ChipRow } from '../../ui/Field';
import { SectionHeading } from '../../ui/Layout';
import { cueLineOf, earlierEntries } from './guards';
import { PlanText } from './MoreFields';
import { RadioRow } from './WhoFields';
import shared from '../wizard/shared.module.css';
import s from './wizard.module.css';

const FEELINGS: readonly BreakFeeling[] = ['tired', 'bored', 'stressed', 'anxious', 'lonely', 'neutral'];
const NEEDS: readonly BreakNeed[] = ['stress', 'rest', 'entertainment', 'connection', 'avoidance', 'other'];
const ARROWS = new Set(['ArrowDown', 'ArrowUp', 'ArrowLeft', 'ArrowRight']);
const isCheckedRadio = (el: EventTarget) => el instanceof HTMLInputElement && el.type === 'radio' && el.checked;

/** BW-cue and B2 `cue`: the entry just before, feelings, need (with "Khác" text) and, behind a link,
 *  the people around. Choices are immediate; the two texts follow PlanText's live or `commit` mode. */
export function CueFields(props: {
  entryId: Id;
  /** The chosen cue entry; undefined when there is no earlier entry. */
  precedingId: Id | undefined;
  onPreceding: (id: Id) => void;
  feelings: readonly BreakFeeling[];
  onFeelings: (next: BreakFeeling[]) => void;
  need: BreakNeed | undefined;
  onNeed: (next: BreakNeed | undefined) => void;
  needNote: string;
  onNeedNote: (text: string) => void;
  people: string;
  onPeople: (text: string) => void;
  commit?: boolean;
}) {
  const t = vi.breakPlan.cue;
  const ids = useId();
  const sorted = useSortedEntries();
  const earlier = useMemo(() => earlierEntries(sorted, props.entryId), [sorted, props.entryId]);
  const current = earlier.find((e) => e.id === props.precedingId);

  const [changing, setChanging] = useState(false);
  const changeRef = useRef<HTMLButtonElement>(null);
  const refocusChange = useRef(false);
  useEffect(() => {
    if (changing || !refocusChange.current) return;
    refocusChange.current = false;
    changeRef.current?.focus();
  }, [changing]);

  const [peopleOpen, setPeopleOpen] = useState(() => props.people.trim() !== '');
  const peopleRef = useRef<HTMLInputElement>(null);
  const focusPeople = useRef(false);
  useEffect(() => {
    if (!peopleOpen || !focusPeople.current) return;
    focusPeople.current = false;
    peopleRef.current?.focus();
  }, [peopleOpen]);

  // The list collapses under the chosen radio: focus returns to "Đổi", not to the page.
  const close = () => {
    refocusChange.current = true;
    setChanging(false);
  };
  // Arrow keys select as they move through a radio group, so a selection made between an arrow's
  // keydown and keyup keeps the list open (WCAG 3.2.2 On Input). Enter or Space chooses the focused one.
  const arrowing = useRef(false);
  const pick = (id: Id) => {
    props.onPreceding(id);
    if (!arrowing.current) close();
  };

  const toggleFeeling = (f: BreakFeeling) =>
    props.onFeelings(props.feelings.includes(f) ? props.feelings.filter((x) => x !== f) : [...props.feelings, f]);

  return (
    <div className={s.sections}>
      {earlier.length > 0 && (
        <div className={s.stack}>
          <div className={s.cueLine}>
            <p className={s.cueText}>{current ? t.before(cueLineOf(current)) : null}</p>
            <Button
              ref={changeRef}
              variant="text"
              aria-expanded={changing}
              // Only while the list is in the DOM: an idref to nothing is announced as broken.
              aria-controls={changing ? `${ids}-list` : undefined}
              onClick={() => setChanging((c) => !c)}
            >
              {t.change}
            </Button>
          </div>
          {changing && (
            <fieldset
              id={`${ids}-list`}
              className={shared.group}
              onKeyDown={(e) => {
                if (ARROWS.has(e.key)) arrowing.current = true;
                // Space on an unchecked radio selects it (and closes) on its own; on the checked one
                // it does nothing natively.
                else if ((e.key === 'Enter' || e.key === ' ') && isCheckedRadio(e.target)) {
                  e.preventDefault();
                  close();
                }
              }}
              onKeyUp={(e) => {
                if (ARROWS.has(e.key)) arrowing.current = false;
              }}
              // A keyup lost to another window must not leave taps unable to choose.
              onPointerDown={() => {
                arrowing.current = false;
              }}
            >
              <legend className={shared.legend}>{t.listLabel}</legend>
              <ul className={shared.list}>
                {earlier.map((e) => (
                  <li key={e.id}>
                    <RadioRow
                      name={`${ids}-cue`}
                      meta={e.timeMin === undefined ? undefined : formatMin(e.timeMin)}
                      label={e.label}
                      checked={e.id === current?.id}
                      onSelect={() => pick(e.id)}
                    />
                  </li>
                ))}
              </ul>
            </fieldset>
          )}
        </div>
      )}

      <div className={s.stack} role="group" aria-labelledby={`${ids}-feelings`}>
        <SectionHeading id={`${ids}-feelings`}>{t.feelingsLabel}</SectionHeading>
        <ChipRow
          chips={FEELINGS.map((f) => ({ key: f, label: t.feelings[f], selected: props.feelings.includes(f) }))}
          onPick={(k) => {
            const f = FEELINGS.find((x) => x === k);
            if (f) toggleFeeling(f);
          }}
        />
      </div>

      <div className={s.stack} role="group" aria-labelledby={`${ids}-need`}>
        <SectionHeading id={`${ids}-need`}>{t.needLabel}</SectionHeading>
        <ChipRow
          chips={NEEDS.map((n) => ({ key: n, label: t.needs[n], selected: props.need === n }))}
          onPick={(k) => {
            const n = NEEDS.find((x) => x === k);
            if (n) props.onNeed(props.need === n ? undefined : n);
          }}
        />
        {props.need === 'other' && (
          <PlanText
            label={t.needOther}
            placeholder={t.needOtherPlaceholder}
            value={props.needNote}
            commit={props.commit}
            autoCapitalize="none"
            onChange={props.onNeedNote}
          />
        )}
      </div>

      {peopleOpen ? (
        <PlanText
          label={t.peopleLabel}
          placeholder={t.peoplePlaceholder}
          value={props.people}
          commit={props.commit}
          inputRef={peopleRef}
          autoCapitalize="none"
          onChange={props.onPeople}
        />
      ) : (
        <div>
          <Button
            variant="text"
            onClick={() => {
              focusPeople.current = true;
              setPeopleOpen(true);
            }}
          >
            {t.peopleToggle}
          </Button>
        </div>
      )}
    </div>
  );
}
