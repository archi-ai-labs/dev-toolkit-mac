import { useEffect, useId, useRef, useState, type FocusEvent, type HTMLAttributes } from 'react';
import type { Minute } from '../../domain/types';
import { Field, TextInput, TimeInput } from '../../ui/Field';
import styles from './EntrySheet.module.css';

// Fields that keep a local draft and save it when focus leaves them (SPEC §4 T1a "each saved on blur").
// They also save on unmount, because closing a sheet with Esc or back can unmount a focused input
// before its blur reaches React.

/** Keeps the latest value of `v` readable from cleanup functions. */
function useLatest<T>(v: T) {
  const ref = useRef(v);
  useEffect(() => {
    ref.current = v;
  });
  return ref;
}

function useCommitOnUnmount(dirty: () => boolean, commit: () => void) {
  const latest = useLatest({ dirty, commit });
  useEffect(
    () => () => {
      if (latest.current.dirty()) latest.current.commit();
    },
    [latest],
  );
}

/** The stored value can change underneath (a save, undo, another tab): the draft follows it.
 *  Adjusting state during render, not in an effect, avoids a stale frame. */
function useResetOnChange<T>(value: T, setDraft: (v: T) => void) {
  const [seen, setSeen] = useState(value);
  if (!Object.is(seen, value)) {
    setSeen(value);
    setDraft(value);
  }
}

export interface TextCommitFieldProps {
  label: string;
  value: string;
  /** Saves `raw` and returns the text the field should now show, or null to reject it (the field reverts). */
  onCommit: (raw: string) => string | null;
  hint?: string;
  unit?: string;
  inputMode?: HTMLAttributes<HTMLInputElement>['inputMode'];
  autoComplete?: string;
}

export function TextCommitField({ label, value, onCommit, hint, unit, inputMode, autoComplete }: TextCommitFieldProps) {
  const [draft, setDraft] = useState(value);
  useResetOnChange(value, setDraft);
  const unitId = useId();

  const commit = () => {
    if (draft === value) return;
    setDraft(onCommit(draft) ?? value);
  };
  useCommitOnUnmount(() => draft !== value, () => onCommit(draft));

  return (
    <Field label={label} hint={hint}>
      {(control) => (
        <span className={styles.inputRow}>
          <TextInput
            {...control}
            // The unit is part of what the number means ("phút"), so it is read as the description.
            aria-describedby={[unit ? unitId : undefined, control['aria-describedby']].filter(Boolean).join(' ') || undefined}
            value={draft}
            inputMode={inputMode}
            autoComplete={autoComplete ?? 'off'}
            onChange={(e) => setDraft(e.target.value)}
            onBlur={commit}
            onKeyDown={(e) => {
              if (e.key === 'Enter') e.currentTarget.blur();
            }}
          />
          {unit ? (
            <span id={unitId} className={styles.unit}>
              {unit}
            </span>
          ) : null}
        </span>
      )}
    </Field>
  );
}

export interface TimeCommitFieldProps {
  label: string;
  value: Minute | undefined;
  onCommit: (v: Minute | undefined) => void;
}

/** Native time input; the value is saved once focus leaves the whole control (hours and minutes). */
export function TimeCommitField({ label, value, onCommit }: TimeCommitFieldProps) {
  const [draft, setDraft] = useState(value);
  useResetOnChange(value, setDraft);

  const onBlur = (e: FocusEvent<HTMLSpanElement>) => {
    if (e.relatedTarget instanceof Node && e.currentTarget.contains(e.relatedTarget)) return;
    if (draft !== value) onCommit(draft);
  };
  useCommitOnUnmount(() => draft !== value, () => onCommit(draft));

  return (
    <Field label={label}>
      {(control) => (
        <span className={styles.inputRow} onBlur={onBlur}>
          <TimeInput
            id={control.id}
            aria-describedby={control['aria-describedby']}
            value={draft}
            onChange={setDraft}
          />
        </span>
      )}
    </Field>
  );
}
