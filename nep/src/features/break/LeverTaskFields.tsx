import { useEffect, useId, useRef } from 'react';
import { vi } from '../../copy/vi';
import { looksRecurring } from '../../domain/breakPlan';
import type { PlanTaskLever } from '../../domain/types';
import { Button } from '../../ui/Button';
import { TextInput } from '../../ui/Field';
import { Icon } from '../../ui/Icon';
import { SectionHeading } from '../../ui/Layout';
import { focusLost } from '../habit/useFocusWhenLost';
import shared from '../wizard/shared.module.css';
import s from './wizard.module.css';

export interface TaskRowModel {
  key: string;
  text: string;
  checked: boolean;
  onToggle: (checked: boolean) => void;
  /** B2: an undone task of the plan can be removed. */
  onRemove?: () => void;
  /** An inline line under the row (B2: the last task cannot go). */
  note?: string | null;
}

/** A button that takes itself away when pressed (Bỏ, a suggestion's add), and where it was. */
interface Pressed {
  el: HTMLElement;
  list: 'rows' | 'suggestions';
  index: number;
}

/** The item at `index` in `list` (the one that moved up into the pressed one's place), else the last. */
function itemAt(list: HTMLElement | null, selector: string, index: number): HTMLElement | undefined {
  const all = list ? Array.from(list.querySelectorAll<HTMLElement>(selector)) : [];
  return all[Math.min(index, all.length - 1)];
}

/** One lever's one-time tasks as 44px checkbox rows (Mực accent), then "Viết cách khác" -> input + Thêm,
 *  with the non-blocking looksRecurring note. The open input is owned by the caller (`writing`, null
 *  while closed), so a primary button can add what was typed but not yet added.
 *
 *  In the wizard a row's checkbox means "chosen". In B2 it means "done", so B2's suggestions that are
 *  not in the plan yet come as `suggestions`: add buttons under the rows, never checkboxes. */
export function LeverTaskFields(props: {
  lever: PlanTaskLever;
  /** The lever name as a heading (wizard); B2's title already names it. */
  heading?: boolean;
  rows: readonly TaskRowModel[];
  /** B2: suggestions not in the plan yet; a tap adds one through `onAdd`. */
  suggestions?: readonly string[];
  writing: string | null;
  onWriting: (text: string | null) => void;
  onAdd: (text: string) => void;
  note?: string;
}) {
  const t = vi.breakPlan.levers;
  const ids = useId();
  const headingId = `${ids}-heading`;
  const askId = `${ids}-ask`;
  const recurringId = `${ids}-recurring`;
  const suggestId = `${ids}-suggest`;
  const inputRef = useRef<HTMLInputElement>(null);
  const rowsRef = useRef<HTMLUListElement>(null);
  const suggestRef = useRef<HTMLUListElement>(null);
  const writeRef = useRef<HTMLButtonElement>(null);
  const open = props.writing !== null;
  const suggestions = props.suggestions ?? [];

  // Opening the input moves focus into it.
  const wasOpen = useRef(open);
  useEffect(() => {
    if (open && !wasOpen.current) inputRef.current?.focus();
    wasOpen.current = open;
  }, [open]);

  // After the render a press caused: when the pressed button is gone and took focus with it, focus
  // stays at its place in the list. A refused press (the last task) keeps its button, so nothing moves.
  const pressed = useRef<Pressed | null>(null);
  useEffect(() => {
    const p = pressed.current;
    if (!p) return;
    pressed.current = null;
    if (p.el.isConnected || !focusLost()) return;
    const target =
      p.list === 'rows'
        ? (itemAt(rowsRef.current, 'input', p.index) ?? itemAt(suggestRef.current, 'button', 0))
        : itemAt(suggestRef.current, 'button', p.index);
    (target ?? writeRef.current ?? inputRef.current)?.focus();
  });

  const typed = props.writing ?? '';
  const recurring = typed.trim() !== '' && looksRecurring(typed);

  const add = () => {
    if (typed.trim() === '') {
      inputRef.current?.focus();
      return;
    }
    props.onAdd(typed);
    props.onWriting('');
    inputRef.current?.focus();
  };

  return (
    <section className={s.lever} aria-labelledby={props.heading ? headingId : undefined} aria-describedby={askId}>
      {props.heading && <SectionHeading id={headingId}>{vi.breakPlan.leverNames[props.lever]}</SectionHeading>}
      <p id={askId} className={shared.note}>
        {props.lever === 'hide' ? t.hideAsk : t.blockAsk}
      </p>
      {props.rows.length > 0 && (
        <ul ref={rowsRef} className={shared.list}>
          {props.rows.map((r, i) => (
            <li key={r.key} className={s.taskItem}>
              <div className={s.taskRow}>
                <label className={s.check}>
                  <input
                    type="checkbox"
                    className={s.checkbox}
                    checked={r.checked}
                    onChange={(e) => r.onToggle(e.currentTarget.checked)}
                  />
                  <span className={s.checkText}>{r.text}</span>
                </label>
                {r.onRemove && (
                  <Button
                    variant="text"
                    aria-label={t.removeName(r.text)}
                    onClick={(e) => {
                      pressed.current = { el: e.currentTarget, list: 'rows', index: i };
                      r.onRemove?.();
                    }}
                  >
                    {t.remove}
                  </Button>
                )}
              </div>
              <div aria-live="polite">{r.note && <p className={s.inlineNote}>{r.note}</p>}</div>
            </li>
          ))}
        </ul>
      )}
      {suggestions.length > 0 && (
        <div className={s.suggestList}>
          <p id={suggestId} className={shared.note}>
            {vi.breakPlan.edit.suggestions}
          </p>
          <ul ref={suggestRef} className={shared.list} aria-labelledby={suggestId}>
            {suggestions.map((text, i) => (
              <li key={text}>
                <Button
                  variant="text"
                  className={s.suggestion}
                  aria-label={vi.breakPlan.edit.addName(text)}
                  onClick={(e) => {
                    pressed.current = { el: e.currentTarget, list: 'suggestions', index: i };
                    props.onAdd(text);
                  }}
                >
                  <span className={s.suggestionIcon}>
                    <Icon name="plus" size={20} />
                  </span>
                  <span className={s.suggestionText}>{text}</span>
                </Button>
              </li>
            ))}
          </ul>
        </div>
      )}
      {open ? (
        <div className={s.write}>
          <div className={s.writeRow}>
            <TextInput
              ref={inputRef}
              className={s.writeInput}
              aria-label={t.write}
              aria-describedby={recurring ? recurringId : undefined}
              placeholder={props.lever === 'hide' ? t.hidePlaceholder : t.blockPlaceholder}
              value={typed}
              autoComplete="off"
              enterKeyHint="done"
              onChange={(e) => props.onWriting(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === 'Enter') {
                  e.preventDefault();
                  add();
                }
              }}
            />
            <Button variant="secondary" size="sm" onClick={add}>
              {t.add}
            </Button>
          </div>
          <div aria-live="polite">
            {recurring && (
              <p id={recurringId} className={shared.note}>
                {t.recurring}
              </p>
            )}
          </div>
        </div>
      ) : (
        <div>
          <Button ref={writeRef} variant="text" onClick={() => props.onWriting('')}>
            {t.write}
          </Button>
        </div>
      )}
      {props.note && <p className={shared.note}>{props.note}</p>}
    </section>
  );
}
