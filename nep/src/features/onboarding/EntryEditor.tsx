import { useState, type KeyboardEvent, type ReactNode } from 'react';
import { vi } from '../../copy/vi';
import { updateEntry } from '../../domain/commands';
import { capitalizeFirst } from '../../domain/text';
import type { Id, Minute, ScorecardEntry } from '../../domain/types';
import { apply, useAppStore } from '../../store/appStore';
import { useCommitOnUnmount } from '../scorecard/commitOnUnmount';
import { Button } from '../../ui/Button';
import { Field, ScheduleField, TextInput, TimeInput } from '../../ui/Field';
import s from './ListPass.module.css';

export interface EntryEditorProps {
  entry: ScorecardEntry;
  /** Bookends edit only their label and time. */
  withSchedule: boolean;
  /** After a saved time change, so the caller can check the order. */
  onTimeSaved: (id: Id) => void;
  onDone: () => void;
  /** Extra actions shown before "Xong". */
  children?: ReactNode;
}

const isPlainEnter = (e: KeyboardEvent) => e.key === 'Enter' && !e.nativeEvent.isComposing && e.keyCode !== 229;

/** In-place editing of one list row ("Sửa"): label, time and schedule, each saved on blur or change. */
export function EntryEditor(props: EntryEditorProps) {
  const t = vi.onboarding.list;
  const { entry } = props;
  const [label, setLabel] = useState(entry.label);
  const [time, setTime] = useState<Minute | undefined>(entry.timeMin);

  // Compare against the store, not the props: a blur and the "Xong" tap that caused it run back to back.
  const stored = () => useAppStore.getState().data.entries[entry.id];

  const saveLabel = () => {
    const cur = stored();
    if (!cur) return;
    const next = capitalizeFirst(label.trim());
    if (!next) {
      setLabel(cur.label);
      return;
    }
    if (next !== cur.label) apply(updateEntry, { id: entry.id, patch: { label: next } });
  };

  const saveTime = () => {
    const cur = stored();
    if (!cur || cur.timeMin === time) return;
    apply(updateEntry, { id: entry.id, patch: { timeMin: time } });
    props.onTimeSaved(entry.id);
  };

  // Android back while a field is focused unmounts it before its blur: what was typed is saved then,
  // without the order check, since the list is leaving with it.
  useCommitOnUnmount(
    () => {
      const cur = stored();
      const next = capitalizeFirst(label.trim());
      return cur !== undefined && ((next !== '' && next !== cur.label) || cur.timeMin !== time);
    },
    () => {
      const cur = stored();
      if (!cur) return;
      const next = capitalizeFirst(label.trim());
      const patch = { ...(next !== '' && next !== cur.label ? { label: next } : {}), ...(cur.timeMin !== time ? { timeMin: time } : {}) };
      apply(updateEntry, { id: entry.id, patch });
    },
  );

  return (
    <div className={s.editor}>
      <Field label={t.labelField}>
        {(c) => (
          <TextInput
            {...c}
            value={label}
            autoComplete="off"
            autoCapitalize="sentences"
            enterKeyHint="done"
            onChange={(e) => setLabel(e.target.value)}
            onBlur={saveLabel}
            onKeyDown={(e) => {
              if (!isPlainEnter(e)) return;
              e.preventDefault();
              saveLabel();
            }}
          />
        )}
      </Field>

      {/* Native time pickers fire change while the wheel spins; the order check waits for blur. */}
      <div onBlur={saveTime}>
        <Field label={t.timeField}>
          {(c) => <TimeInput id={c.id} aria-describedby={c['aria-describedby']} value={time} onChange={setTime} />}
        </Field>
      </div>

      {props.withSchedule && (
        <ScheduleField
          label={t.scheduleField}
          value={entry.schedule}
          onChange={(schedule) => apply(updateEntry, { id: entry.id, patch: { schedule } })}
        />
      )}

      <div className={s.actions}>
        {props.children}
        <Button
          variant="text"
          onClick={() => {
            saveLabel();
            saveTime();
            props.onDone();
          }}
        >
          {vi.common.done}
        </Button>
      </div>
    </div>
  );
}
