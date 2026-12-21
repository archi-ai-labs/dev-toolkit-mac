import {
  useEffect,
  useId,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
  type InputHTMLAttributes,
  type KeyboardEvent,
  type MouseEvent,
  type ReactNode,
  type Ref,
} from 'react';
import { vi } from '../copy/vi';
import { weekdayShort } from '../copy/format';
import { normalizeSchedule, scheduleDays } from '../domain/schedule';
import { MAX_TEXT } from '../domain/textLimit';
import type { Minute, Schedule, Weekday } from '../domain/types';
import { cx, mergeRefs } from './cx';
import styles from './Field.module.css';

/** Label + hint + error wiring. The render prop receives the ids to put on the control. */
export interface FieldProps {
  label: string;
  hint?: string;
  error?: string | null;
  /** Visually hide the label (it stays the accessible name). */
  hideLabel?: boolean;
  children: (control: { id: string; 'aria-describedby'?: string; 'aria-invalid'?: boolean }) => ReactNode;
}
export function Field({ label, hint, error, hideLabel, children }: FieldProps) {
  const id = useId();
  const hintId = `${id}-hint`;
  const errorId = `${id}-error`;
  const describedBy = [hint ? hintId : undefined, error ? errorId : undefined].filter(Boolean).join(' ') || undefined;
  return (
    <div className={styles.field}>
      <label htmlFor={id} className={hideLabel ? 'visually-hidden' : styles.label}>
        {label}
      </label>
      {children({ id, 'aria-describedby': describedBy, 'aria-invalid': error ? true : undefined })}
      {hint && (
        <p id={hintId} className={styles.hint}>
          {hint}
        </p>
      )}
      {error && (
        <p id={errorId} className={styles.error}>
          {error}
        </p>
      )}
    </div>
  );
}

/** 17px text input (no iOS zoom). `prefix` renders a fixed leading label, e.g. "Tôi là người", and
 *  `suffix` a small trailing mark (O3's dream). `className` and `style` size the box; every other prop
 *  goes to the <input>. Prefix and suffix are decoration: the accessible name comes from Field's label
 *  or `aria-label`. `maxLength` defaults to MAX_TEXT, the longest text a command stores, so a paste
 *  stops where the save would cut it; a field with a shorter cap passes its own. The browser counts
 *  UTF-16 units, and a text never has fewer of those than code points, so the field stops at or before
 *  the stored limit. */
export interface TextInputProps extends Omit<InputHTMLAttributes<HTMLInputElement>, 'prefix'> {
  prefix?: string;
  suffix?: ReactNode;
  ref?: Ref<HTMLInputElement>;
}
export function TextInput({
  prefix,
  suffix,
  ref,
  className,
  style,
  type = 'text',
  maxLength = MAX_TEXT,
  ...rest
}: TextInputProps) {
  const inputRef = useRef<HTMLInputElement | null>(null);
  const setRef = useMemo(() => mergeRefs(ref, inputRef), [ref]);
  // A tap on the prefix or the padding lands in the input, as if the whole box were the field.
  const focusInput = (e: MouseEvent<HTMLDivElement>) => {
    const input = inputRef.current;
    if (!input || e.target === input) return;
    e.preventDefault();
    input.focus();
  };
  return (
    <div className={cx(styles.box, className)} style={style} onMouseDown={focusInput}>
      {prefix && (
        <span className={styles.prefix} aria-hidden="true">
          {prefix}
        </span>
      )}
      <input {...rest} ref={setRef} type={type} maxLength={maxLength} className={styles.input} />
      {suffix && (
        <span className={styles.suffix} aria-hidden="true">
          {suffix}
        </span>
      )}
    </div>
  );
}

/** Native <input type="time">. Empty -> undefined. */
export interface TimeInputProps {
  value: Minute | undefined;
  onChange: (v: Minute | undefined) => void;
  id?: string;
  'aria-describedby'?: string;
  'aria-label'?: string;
  /** From Field's render prop; darkens the border like TextInput. */
  'aria-invalid'?: boolean;
}

// The <input type="time"> value is always 24-hour "HH:mm", whatever the display locale.
const toTimeValue = (m: Minute): string =>
  `${String(Math.floor(m / 60)).padStart(2, '0')}:${String(m % 60).padStart(2, '0')}`;
function fromTimeValue(s: string): Minute | undefined {
  const match = /^(\d{2}):(\d{2})/.exec(s);
  if (!match) return undefined;
  const h = Number(match[1]);
  const m = Number(match[2]);
  return h < 24 && m < 60 ? h * 60 + m : undefined;
}

export function TimeInput({ value, onChange, id, ...aria }: TimeInputProps) {
  return (
    <input
      type="time"
      id={id}
      className={styles.time}
      value={value === undefined ? '' : toTimeValue(value)}
      onChange={(e) => onChange(fromTimeValue(e.currentTarget.value))}
      aria-describedby={aria['aria-describedby']}
      aria-label={aria['aria-label']}
      aria-invalid={aria['aria-invalid']}
    />
  );
}

/** Radiogroup segmented control (each option >= 44px). Arrow keys move and select, Home/End jump;
 *  only the selected option (or the first, when none is) is in the tab order. `hint` shows under the
 *  options and describes the group. */
export interface SegmentedProps<T extends string> {
  /** Accessible name of the group. */
  label: string;
  options: readonly { value: T; label: string }[];
  value: T | null;
  onChange: (v: T) => void;
  hideLabel?: boolean;
  hint?: string;
}
export function Segmented<T extends string>({ label, options, value, onChange, hideLabel, hint }: SegmentedProps<T>) {
  const labelId = useId();
  const hintId = `${labelId}-hint`;
  const optionRefs = useRef<(HTMLButtonElement | null)[]>([]);
  const selected = options.findIndex((o) => o.value === value);
  const tabStop = selected >= 0 ? selected : 0;

  const select = (index: number) => {
    const n = options.length;
    const to = ((index % n) + n) % n;
    const option = options[to];
    if (!option) return;
    optionRefs.current[to]?.focus();
    if (option.value !== value) onChange(option.value);
  };

  const onKeyDown = (index: number) => (e: KeyboardEvent<HTMLButtonElement>) => {
    const step: Record<string, number | 'first' | 'last'> = {
      ArrowRight: 1,
      ArrowDown: 1,
      ArrowLeft: -1,
      ArrowUp: -1,
      Home: 'first',
      End: 'last',
    };
    const move = step[e.key];
    if (move === undefined) return;
    e.preventDefault();
    select(move === 'first' ? 0 : move === 'last' ? options.length - 1 : index + move);
  };

  return (
    <div className={styles.group}>
      <div id={labelId} className={hideLabel ? 'visually-hidden' : styles.label}>
        {label}
      </div>
      <div
        role="radiogroup"
        aria-labelledby={labelId}
        aria-describedby={hint ? hintId : undefined}
        className={styles.options}
      >
        {options.map((o, i) => {
          const checked = o.value === value;
          return (
            <button
              key={o.value}
              ref={(el) => {
                optionRefs.current[i] = el;
              }}
              type="button"
              role="radio"
              aria-checked={checked}
              tabIndex={i === tabStop ? 0 : -1}
              className={cx(styles.option, checked && styles.selected)}
              data-label={o.label}
              onClick={() => select(i)}
              onKeyDown={onKeyDown(i)}
            >
              {o.label}
            </button>
          );
        })}
      </div>
      {hint && (
        <p id={hintId} className={styles.hint}>
          {hint}
        </p>
      )}
    </div>
  );
}

/** "Hằng ngày | Ngày làm việc | Cuối tuần | Chọn ngày"; "Chọn ngày" reveals T2 … CN toggle chips.
 *  Emits normalised schedules (normalizeSchedule); never emits an empty custom schedule. */
export interface ScheduleFieldProps {
  label: string;
  value: Schedule;
  onChange: (s: Schedule) => void;
  hideLabel?: boolean;
}

type ScheduleKind = Schedule['kind'];
const KINDS: readonly ScheduleKind[] = ['daily', 'weekdays', 'weekends', 'custom'];
const MONDAY_FIRST: readonly Weekday[] = [1, 2, 3, 4, 5, 6, 0];

export function ScheduleField({ label, value, onChange, hideLabel }: ScheduleFieldProps) {
  // Picking days that happen to normalise to a named schedule (e.g. T2–T6) must not hide the
  // chips under the user's finger, so "Chọn ngày" stays open until another option is chosen.
  const [picking, setPicking] = useState(value.kind === 'custom');
  const showDays = picking || value.kind === 'custom';
  const days = scheduleDays(value);

  const pickKind = (kind: ScheduleKind) => {
    if (kind === 'custom') {
      setPicking(true);
      return;
    }
    setPicking(false);
    if (kind !== value.kind) onChange({ kind });
  };

  const toggleDay = (d: Weekday) => {
    const next = new Set(days);
    if (next.has(d)) next.delete(d);
    else next.add(d);
    const schedule = normalizeSchedule(next);
    // The last remaining day cannot be removed: an empty schedule is not a schedule.
    if (schedule) onChange(schedule);
  };

  return (
    <div className={styles.schedule}>
      <Segmented
        label={label}
        hideLabel={hideLabel}
        options={KINDS.map((k) => ({ value: k, label: vi.common.schedule[k] }))}
        value={showDays ? 'custom' : value.kind}
        onChange={pickKind}
      />
      {showDays && (
        <div role="group" aria-label={vi.common.schedule.custom} className={styles.days}>
          {MONDAY_FIRST.map((d) => {
            const on = days.has(d);
            return (
              <button
                key={d}
                type="button"
                aria-pressed={on}
                className={cx(styles.day, on && styles.selected)}
                data-label={weekdayShort(d)}
                onClick={() => toggleDay(d)}
              >
                {weekdayShort(d)}
              </button>
            );
          })}
        </div>
      )}
    </div>
  );
}

/** Chips that wrap over a few lines, or with `layout="grid"` three equal columns under a label set as
 *  the question the chips answer (O2's "Mấy giờ bạn thức dậy?"). `selected` (when given) becomes
 *  aria-pressed, and a selected chip is never folded away. */
export interface ChipRowProps {
  label?: string;
  /** `className` adds a screen's own touch to one chip (O3 lights them in turn with its drawing). */
  chips: readonly { key: string; label: string; selected?: boolean; className?: string }[];
  onPick: (key: string) => void;
  /** 'wrap' (default): chips run onto new lines, at most `lines` of them; what does not fit folds
   *  into a last "+n" chip. 'grid': short answers in three equal columns. Nothing scrolls sideways. */
  layout?: 'wrap' | 'grid';
  lines?: number;
  /** What "+n" does; by default it shows the rest in place. */
  onMore?: () => void;
}
export function ChipRow({ label, chips, onPick, layout = 'wrap', lines = 2, onMore }: ChipRowProps) {
  const labelId = useId();
  const grid = layout === 'grid';
  const boxRef = useRef<HTMLDivElement>(null);
  // How many chips show before "+n"; null while they are all laid out to be measured.
  const [shown, setShown] = useState<number | null>(null);
  const [open, setOpen] = useState(false);
  const [width, setWidth] = useState(0);
  const firstHiddenRef = useRef<number | null>(null);
  const keys = chips.map((c) => c.key).join('|');

  // A new set of chips, or a new width, is measured again from all of them.
  const [measuredFor, setMeasuredFor] = useState({ keys, width });
  if (measuredFor.keys !== keys || measuredFor.width !== width) {
    setMeasuredFor({ keys, width });
    setShown(null);
  }

  useEffect(() => {
    const box = boxRef.current;
    if (grid || !box || typeof ResizeObserver === 'undefined') return;
    const observer = new ResizeObserver(() => setWidth(Math.round(box.clientWidth)));
    observer.observe(box);
    return () => observer.disconnect();
  }, [grid]);

  // Before paint: find the first chip that starts past the last allowed line and fold from there,
  // one chip earlier each time "+n" itself would spill over.
  useLayoutEffect(() => {
    const box = boxRef.current;
    if (grid || open || !box) return;
    const kids = [...box.children].filter((el): el is HTMLElement => el instanceof HTMLElement);
    const tops = [...new Set(kids.map((el) => el.offsetTop))].sort((a, b) => a - b);
    const lineOf = (el: HTMLElement) => tops.indexOf(el.offsetTop);
    if (shown === null) {
      const over = kids.findIndex((el) => lineOf(el) >= lines);
      if (over > 0) setShown(over);
      return;
    }
    const more = kids.at(-1);
    if (more && lineOf(more) >= lines && shown > 1) setShown(shown - 1);
  }, [grid, open, shown, lines, keys, width]);

  // Opened in place, focus goes to the first chip that was folded away.
  useEffect(() => {
    const at = firstHiddenRef.current;
    if (!open || at === null) return;
    firstHiddenRef.current = null;
    boxRef.current?.querySelectorAll<HTMLButtonElement>('button')[at]?.focus();
  }, [open]);

  // A chosen chip must stay in sight, so a fold that would hide one shows them all instead.
  const folded =
    !grid && !open && shown !== null && shown < chips.length && !chips.slice(shown).some((c) => c.selected);
  const visible = folded ? chips.slice(0, shown) : chips;
  const more = () => {
    if (onMore) {
      onMore();
      return;
    }
    firstHiddenRef.current = shown;
    setOpen(true);
  };

  return (
    <div className={styles.chipRow}>
      {label && (
        <p id={labelId} className={grid ? styles.chipQuestion : styles.chipLabel}>
          {label}
        </p>
      )}
      <div
        role={label ? 'group' : undefined}
        aria-labelledby={label ? labelId : undefined}
        ref={boxRef}
        className={grid ? styles.chipGrid : styles.chips}
      >
        {visible.map((c) => (
          <button
            key={c.key}
            type="button"
            className={cx(styles.chip, c.selected && styles.selected, c.className)}
            aria-pressed={c.selected}
            data-label={c.label}
            onClick={() => onPick(c.key)}
          >
            {c.label}
          </button>
        ))}
        {folded && (
          <button
            type="button"
            className={cx(styles.chip, styles.moreChip)}
            aria-label={vi.common.moreChoices(chips.length - visible.length)}
            onClick={more}
          >
            +{chips.length - visible.length}
          </button>
        )}
      </div>
    </div>
  );
}

/** 44px switch (role="switch"). The whole row is the control; the hint describes it. */
export interface SwitchProps {
  label: string;
  hint?: string;
  checked: boolean;
  onChange: (v: boolean) => void;
}
export function Switch({ label, hint, checked, onChange }: SwitchProps) {
  const hintId = useId();
  return (
    <div className={styles.switchField}>
      <button
        type="button"
        role="switch"
        aria-checked={checked}
        aria-describedby={hint ? hintId : undefined}
        className={styles.switch}
        onClick={() => onChange(!checked)}
      >
        <span className={styles.switchLabel}>{label}</span>
        <span className={cx(styles.track, checked && styles.on)} aria-hidden="true">
          <span className={styles.knob} />
        </span>
      </button>
      {hint && (
        <p id={hintId} className={styles.hint}>
          {hint}
        </p>
      )}
    </div>
  );
}

