import { useRef, useState, type KeyboardEvent } from 'react';
import { weekdayList } from '../../copy/format';
import { vi } from '../../copy/vi';
import { changeSchedule, levelUpHabit, pauseHabit, shrinkHabit } from '../../domain/commands';
import { anchorScheduleOn } from '../../domain/anchors';
import { covers, scheduleOn } from '../../domain/schedule';
import type { Habit, Schedule } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useData, useToday } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import { Field, ScheduleField, TextInput } from '../../ui/Field';
import { Dialog } from '../../ui/Overlay';
import { attempt } from './actions';
import styles from './habit.module.css';

// Dialogs shared by the habit sheet and the amber block on the timeline row. Each is mounted only
// while open (`{open ? <XDialog … /> : null}`), so its fields start fresh every time.

interface LevelTextDialogProps {
  title: string;
  placeholder: string;
  hint?: string;
  missing: string;
  onSave: (text: string) => void;
  onClose: () => void;
}

/** A one-field dialog for the next two-minute bar. Lưu with an empty field says what is missing. */
function LevelTextDialog({ title, placeholder, hint, missing, onSave, onClose }: LevelTextDialogProps) {
  const [text, setText] = useState('');
  const [error, setError] = useState<string | null>(null);
  const inputRef = useRef<HTMLInputElement>(null);

  const save = () => {
    const value = text.trim();
    if (!value) {
      setError(missing);
      inputRef.current?.focus();
      return;
    }
    onSave(value);
  };

  const onKeyDown = (e: KeyboardEvent<HTMLInputElement>) => {
    if (e.key !== 'Enter') return;
    e.preventDefault();
    save();
  };

  return (
    <Dialog
      open
      title={title}
      onClose={onClose}
      initialFocus={inputRef}
      actions={[
        { label: vi.common.save, onClick: save },
        { label: vi.common.cancel, onClick: onClose, variant: 'text' },
      ]}
    >
      <Field label={title} hideLabel hint={hint} error={error}>
        {(control) => (
          <TextInput
            {...control}
            ref={inputRef}
            value={text}
            placeholder={placeholder}
            enterKeyHint="done"
            onChange={(e) => {
              setText(e.currentTarget.value);
              if (error) setError(null);
            }}
            onKeyDown={onKeyDown}
          />
        )}
      </Field>
    </Dialog>
  );
}

/** "Nhỏ hơn nữa là gì?": a new level from today. Always available, also from the amber block. */
export function ShrinkDialog({ habit, onClose }: { habit: Habit; onClose: () => void }) {
  const l = vi.habit.level;
  return (
    <LevelTextDialog
      title={l.shrinkTitle}
      placeholder={l.shrinkPlaceholder}
      missing={l.shrinkMissing}
      onClose={onClose}
      onSave={(text) => {
        if (!attempt(() => apply(shrinkHabit, { id: habit.id, text }))) return;
        onClose();
        showToast({ text: l.shrinkDone });
      }}
    />
  );
}

/** "Mức tiếp theo là gì?": offered only when upgradeEligibility says so. */
export function UpgradeDialog({ habit, onClose }: { habit: Habit; onClose: () => void }) {
  const l = vi.habit.level;
  return (
    <LevelTextDialog
      title={l.upgradeTitle}
      placeholder={habit.behavior}
      hint={l.upgradeNote}
      missing={l.upgradeMissing}
      onClose={onClose}
      onSave={(text) => {
        if (!attempt(() => apply(levelUpHabit, { id: habit.id, text }))) return;
        onClose();
      }}
    />
  );
}

/** `onPaused` runs once the habit is paused: the button that opened the dialog is gone by then. */
export function PauseDialog({ habit, onClose, onPaused }: { habit: Habit; onClose: () => void; onPaused?: () => void }) {
  const d = vi.habit.pauseDialog;
  return (
    <Dialog
      open
      title={d.title}
      onClose={onClose}
      actions={[
        {
          label: d.confirm,
          onClick: () => {
            if (attempt(() => apply(pauseHabit, { id: habit.id })) !== undefined) onPaused?.();
            onClose();
          },
        },
        { label: vi.common.cancel, onClick: onClose, variant: 'text' },
      ]}
    />
  );
}

/** "Đổi lịch": the schedule from today on. Past days keep the schedule they had. When the anchor does
 *  not happen on some of the chosen days, a quiet line names them (no cue on those days). */
export function ScheduleDialog({ habit, onClose }: { habit: Habit; onClose: () => void }) {
  const data = useData();
  const { today } = useToday();
  const [schedule, setSchedule] = useState<Schedule>(() => scheduleOn(habit, today));
  const { gap } = covers(anchorScheduleOn(data, habit.anchor, today), schedule);
  const title = vi.habit.scheduleDialog.title;

  return (
    <Dialog
      open
      title={title}
      onClose={onClose}
      actions={[
        {
          label: vi.common.save,
          onClick: () => {
            attempt(() => apply(changeSchedule, { id: habit.id, schedule }));
            onClose();
          },
        },
        { label: vi.common.cancel, onClick: onClose, variant: 'text' },
      ]}
    >
      <ScheduleField label={title} hideLabel value={schedule} onChange={setSchedule} />
      {gap.length > 0 ? <p className={styles.meta}>{vi.habit.loop.frequencyGap(weekdayList(gap))}</p> : null}
    </Dialog>
  );
}
