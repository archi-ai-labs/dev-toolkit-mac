import { useEffect, useRef, type KeyboardEvent, type ReactNode } from 'react';
import { vi } from '../../copy/vi';
import { Button } from '../../ui/Button';
import { Field, TextInput } from '../../ui/Field';
import styles from './habit.module.css';

/** One text field opened in place of a value (Vòng thói quen, Bốn đòn bẩy). Enter saves; Esc cancels
 *  without closing the sheet around it. Focus moves into the field on open. `children` renders extra
 *  controls under the field (mode link, entry select, fixed note). */
export interface InlineEditorProps {
  label: string;
  placeholder?: string;
  hint?: string;
  value: string;
  onChange: (text: string) => void;
  onSave: () => void;
  onCancel: () => void;
  children?: ReactNode;
}

export function InlineEditor({ label, placeholder, hint, value, onChange, onSave, onCancel, children }: InlineEditorProps) {
  const inputRef = useRef<HTMLInputElement>(null);
  useEffect(() => {
    inputRef.current?.focus();
  }, []);

  const onKeyDown = (e: KeyboardEvent<HTMLInputElement>) => {
    if (e.key === 'Enter') {
      e.preventDefault();
      onSave();
    } else if (e.key === 'Escape') {
      // The sheet is a modal <dialog>: Esc would otherwise close the whole sheet.
      e.preventDefault();
      e.stopPropagation();
      onCancel();
    }
  };

  return (
    <div className={styles.editor}>
      <Field label={label} hint={hint}>
        {(control) => (
          <TextInput
            {...control}
            ref={inputRef}
            value={value}
            placeholder={placeholder}
            enterKeyHint="done"
            onChange={(e) => onChange(e.currentTarget.value)}
            onKeyDown={onKeyDown}
          />
        )}
      </Field>
      {children}
      <div className={styles.actions}>
        <Button variant="secondary" size="sm" onClick={onSave}>
          {vi.common.save}
        </Button>
        <Button variant="text" onClick={onCancel}>
          {vi.common.cancel}
        </Button>
      </div>
    </div>
  );
}
