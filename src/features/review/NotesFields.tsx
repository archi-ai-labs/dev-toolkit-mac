import { useId, type FocusEvent } from 'react';
import { vi } from '../../copy/vi';
import { recordWeeklyReview, type RecordWeeklyReviewInput } from '../../domain/commands';
import { REVIEW_TEXT_MAX } from '../../domain/review';
import type { DateKey } from '../../domain/types';
import { apply, useAppStore } from '../../store/appStore';
import { showToast } from '../../store/uiStore';
import { SectionHeading } from '../../ui/Layout';
import { PlanText } from '../break/MoreFields';
import { attempt } from '../habit/actions';
import styles from './review.module.css';

const r = vi.review;

type Note = 'helped' | 'hard' | 'next';
const NOTES: readonly { note: Note; label: string; placeholder: string }[] = [
  { note: 'helped', label: r.helpedLabel, placeholder: r.helpedPlaceholder },
  { note: 'hard', label: r.hardLabel, placeholder: r.hardPlaceholder },
  { note: 'next', label: r.nextLabel, placeholder: r.nextPlaceholder },
];

/** R1 "Vài dòng ghi lại (không bắt buộc)" (SPEC §14.4 R1): three optional one-line notes, each saved
 *  through recordWeeklyReview when focus leaves it, on Enter, or when R1 unmounts (the commit fields of
 *  B2). The first non-empty save creates the week's record; clearing a field clears that note. The
 *  domain trims and caps each note, and the field then shows what was stored.
 *
 *  `onFocusChange` tells R1 whether a note has focus, so it can unpin its footer while the keyboard
 *  is up. */
export function NotesFields({ week, onFocusChange }: { week: DateKey; onFocusChange: (focused: boolean) => void }) {
  const headingId = useId();
  const saved = useAppStore((s) => s.data.weeklyReviews[week]);

  const save = (note: Note, text: string) => {
    // A blank field never creates the record: the week would count as reviewed with nothing in it.
    if (!useAppStore.getState().data.weeklyReviews[week] && text.trim() === '') return;
    const input: RecordWeeklyReviewInput = { week };
    input[note] = text;
    // Refused once the week is past its one-day grace (R1 left open from Saturday into Monday): say
    // so, or the typed note would vanish without a word.
    const stored = attempt(() => apply(recordWeeklyReview, input)) !== undefined;
    if (!stored && text.trim() !== '') showToast({ text: r.notSaved, tone: 'error' });
  };

  const onBlur = (e: FocusEvent<HTMLElement>) => {
    const next = e.relatedTarget;
    if (!(next instanceof Node && e.currentTarget.contains(next))) onFocusChange(false);
  };

  return (
    <section className={styles.notes} aria-labelledby={headingId} onFocus={() => onFocusChange(true)} onBlur={onBlur}>
      <SectionHeading id={headingId}>{r.notesHeading}</SectionHeading>
      {NOTES.map(({ note, label, placeholder }) => (
        <PlanText
          key={note}
          commit
          label={label}
          placeholder={placeholder}
          autoCapitalize="sentences"
          maxLength={REVIEW_TEXT_MAX}
          value={saved?.[note] ?? ''}
          onChange={(text) => save(note, text)}
        />
      ))}
    </section>
  );
}
