import { useEffect, useId, useRef, useState, type SubmitEvent } from 'react';
import { vi } from '../../copy/vi';
import { looksLikeOutcome, sameText } from '../../domain/text';
import { Button } from '../../ui/Button';
import { Field, TextInput } from '../../ui/Field';
import s from './StatementEditor.module.css';

// People often type the whole sentence; the prefix is already on screen.
const prefixPattern = new RegExp(`^${vi.common.identityPrefix}\\s+`, 'iu');
const cleanStatement = (raw: string) => raw.normalize('NFC').trim().replace(prefixPattern, '').trim();

export interface StatementValue {
  statement: string;
  /** undefined leaves the saved outcome alone; '' clears it (upsertIdentity contract). */
  desiredOutcome?: string;
}

export interface StatementEditorProps {
  initialStatement?: string;
  /** Show the collapsed "Kết quả mong muốn (không bắt buộc)" field (T2a), starting from this value. */
  outcome?: string;
  submitLabel: string;
  onSubmit: (value: StatementValue) => void;
  onCancel?: () => void;
  /** Focus the statement input on mount (the inline add form). */
  autoFocus?: boolean;
}

/** "Tôi là người [ … ]" with the O3 outcome warning: a statement that reads like a result is
 *  questioned once, with `Viết lại` and `Giữ câu này` (which saves as written). */
export function StatementEditor({
  initialStatement = '',
  outcome,
  submitLabel,
  onSubmit,
  onCancel,
  autoFocus,
}: StatementEditorProps) {
  const t = vi.identities;
  const warningId = useId();
  const inputRef = useRef<HTMLInputElement>(null);
  const outcomeRef = useRef<HTMLInputElement>(null);
  const [text, setText] = useState(initialStatement);
  const [warning, setWarning] = useState(false);
  const withOutcome = outcome !== undefined;
  const [outcomeText, setOutcomeText] = useState(outcome ?? '');
  const [outcomeOpen, setOutcomeOpen] = useState(Boolean(outcome?.trim()));
  const focusOutcome = useRef(false);

  useEffect(() => {
    if (autoFocus) inputRef.current?.focus();
  }, [autoFocus]);

  // The disclosure button unmounts when it opens; hand focus to the field that replaces it.
  useEffect(() => {
    if (!outcomeOpen || !focusOutcome.current) return;
    focusOutcome.current = false;
    outcomeRef.current?.focus();
  }, [outcomeOpen]);

  const statement = cleanStatement(text);

  const submitValue = () =>
    onSubmit({ statement, desiredOutcome: withOutcome && outcomeOpen ? outcomeText.trim() : undefined });

  const submit = (e: SubmitEvent<HTMLFormElement>) => {
    e.preventDefault();
    if (!statement) return;
    // A statement the user already saved is never questioned again.
    if (!sameText(statement, cleanStatement(initialStatement)) && looksLikeOutcome(statement)) {
      setWarning(true);
      inputRef.current?.focus();
      return;
    }
    submitValue();
  };

  const rewrite = () => {
    setWarning(false);
    inputRef.current?.focus();
    inputRef.current?.select();
  };

  const keep = () => {
    setWarning(false);
    submitValue();
  };

  return (
    <form className={s.form} onSubmit={submit} noValidate>
      <div>
        <Field label={vi.common.identityPrefix} hideLabel>
          {(c) => (
            <TextInput
              {...c}
              ref={inputRef}
              aria-describedby={
                [c['aria-describedby'], warning ? warningId : undefined].filter(Boolean).join(' ') || undefined
              }
              prefix={vi.common.identityPrefix}
              placeholder={t.statementPlaceholder}
              value={text}
              autoComplete="off"
              autoCapitalize="none"
              enterKeyHint="done"
              onChange={(e) => {
                setText(e.target.value);
                setWarning(false);
              }}
            />
          )}
        </Field>
        {/* Always mounted, so the warning is announced when it appears. */}
        <div aria-live="polite">
          {warning && (
            <p id={warningId} className={s.warning}>
              {t.outcomeWarning}
            </p>
          )}
        </div>
      </div>

      {warning && (
        <div className={s.inline}>
          <Button variant="text" onClick={rewrite}>
            {vi.common.rewrite}
          </Button>
          <Button variant="text" onClick={keep}>
            {t.keepStatement}
          </Button>
        </div>
      )}

      {withOutcome &&
        (outcomeOpen ? (
          <Field label={t.detail.outcomeLabel}>
            {(c) => (
              <TextInput
                {...c}
                ref={outcomeRef}
                placeholder={t.detail.outcomePlaceholder}
                value={outcomeText}
                autoComplete="off"
                autoCapitalize="none"
                onChange={(e) => setOutcomeText(e.target.value)}
              />
            )}
          </Field>
        ) : (
          <Button
            variant="text"
            aria-expanded={false}
            onClick={() => {
              focusOutcome.current = true;
              setOutcomeOpen(true);
            }}
          >
            {t.detail.outcomeToggle}
          </Button>
        ))}

      {!warning && (
        <div className={s.inline}>
          <Button type="submit" variant="secondary" size="sm" missing={statement ? null : t.statementMissing}>
            {submitLabel}
          </Button>
          {onCancel && (
            <Button variant="text" onClick={onCancel}>
              {vi.common.cancel}
            </Button>
          )}
        </div>
      )}
    </form>
  );
}
