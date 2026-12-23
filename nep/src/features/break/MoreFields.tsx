import { useEffect, useId, useRef, useState, type Ref } from 'react';
import { vi } from '../../copy/vi';
import type { BreakPlan } from '../../domain/types';
import { cx } from '../../ui/cx';
import { Field, TextInput } from '../../ui/Field';
import { Icon } from '../../ui/Icon';
import { SectionHeading } from '../../ui/Layout';
import shared from '../wizard/shared.module.css';
import s from './wizard.module.css';

// Text fields shared by the plan wizard (live: the draft follows every keystroke) and B2 (`commit`:
// saved when focus leaves the field, on Enter, and on unmount, like CommitFields in the entry sheet).

export interface PlanTextProps {
  label: string;
  hideLabel?: boolean;
  hint?: string;
  placeholder?: string;
  prefix?: string;
  value: string;
  onChange: (text: string) => void;
  commit?: boolean;
  inputRef?: Ref<HTMLInputElement>;
  autoCapitalize?: string;
  maxLength?: number;
}

export function PlanText(props: PlanTextProps) {
  return props.commit ? <CommitText {...props} /> : <LiveText {...props} />;
}

function LiveText({ label, hideLabel, hint, placeholder, prefix, value, onChange, inputRef, autoCapitalize, maxLength }: PlanTextProps) {
  return (
    <Field label={label} hideLabel={hideLabel} hint={hint}>
      {(c) => (
        <TextInput
          {...c}
          ref={inputRef}
          prefix={prefix}
          placeholder={placeholder}
          value={value}
          autoComplete="off"
          autoCapitalize={autoCapitalize}
          maxLength={maxLength}
          onChange={(e) => onChange(e.target.value)}
        />
      )}
    </Field>
  );
}

function CommitText({ label, hideLabel, hint, placeholder, prefix, value, onChange, inputRef, autoCapitalize, maxLength }: PlanTextProps) {
  const [draft, setDraft] = useState(value);
  // The stored value can change underneath (a save, undo, another tab): the field follows it.
  const [seen, setSeen] = useState(value);
  if (seen !== value) {
    setSeen(value);
    setDraft(value);
  }
  const latest = useRef({ draft, value, onChange });
  useEffect(() => {
    latest.current = { draft, value, onChange };
  });
  // Closing the screen can unmount a focused input before its blur reaches React.
  useEffect(
    () => () => {
      const l = latest.current;
      if (l.draft !== l.value) l.onChange(l.draft);
    },
    [],
  );
  const save = () => {
    if (draft !== value) onChange(draft);
  };
  return (
    <Field label={label} hideLabel={hideLabel} hint={hint}>
      {(c) => (
        <TextInput
          {...c}
          ref={inputRef}
          prefix={prefix}
          placeholder={placeholder}
          value={draft}
          autoComplete="off"
          autoCapitalize={autoCapitalize}
          maxLength={maxLength}
          onChange={(e) => setDraft(e.target.value)}
          onBlur={save}
          onKeyDown={(e) => {
            if (e.key === 'Enter') e.currentTarget.blur();
          }}
        />
      )}
    </Field>
  );
}

type Unattractive = NonNullable<BreakPlan['unattractive']>;
type Unsatisfying = NonNullable<BreakPlan['unsatisfying']>;

/** The draft (live): one text of an optional object, as typed; only '' removes the key, so a space
 *  can still be typed. Undefined once nothing is left. */
function withText<T extends Record<string, string | undefined>>(obj: T | undefined, key: keyof T & string, text: string): T | undefined {
  const next: Record<string, string | undefined> = { ...obj };
  if (text === '') delete next[key];
  else next[key] = text;
  for (const k of Object.keys(next)) if (next[k] === undefined) delete next[k];
  return Object.keys(next).length > 0 ? (next as T) : undefined;
}

/** Kém hấp dẫn hơn: the reframe and the sentence to say out loud. With `commit`, onChange gets only
 *  the edited key (updateBreakPlan merges by key; an empty text clears it). */
export function AttractFields(props: {
  value: Unattractive | undefined;
  onChange: (next: Unattractive | undefined) => void;
  commit?: boolean;
}) {
  const t = vi.breakPlan.review;
  const { value, onChange, commit = false } = props;
  return (
    <div className={s.stack}>
      <PlanText
        label={t.reframeLabel}
        placeholder={t.reframePlaceholder}
        value={value?.reframe ?? ''}
        commit={commit}
        onChange={(text) => onChange(commit ? { reframe: text } : withText(value, 'reframe', text))}
      />
      <PlanText
        label={t.callLabel}
        placeholder={t.callPlaceholder}
        hint={t.callHint}
        value={value?.pointAndCall ?? ''}
        commit={commit}
        onChange={(text) => onChange(commit ? { pointAndCall: text } : withText(value, 'pointAndCall', text))}
      />
    </div>
  );
}

/** Kém thỏa mãn hơn: the accountability partner and the consequence; `commit` as in AttractFields.
 *  `note` adds the contract-card hint, which only makes sense before the plan starts. */
export function ContractFields(props: {
  value: Unsatisfying | undefined;
  onChange: (next: Unsatisfying | undefined) => void;
  commit?: boolean;
  note?: boolean;
}) {
  const t = vi.breakPlan.review;
  const { value, onChange, commit = false } = props;
  return (
    <div className={s.stack}>
      <PlanText
        label={t.partnerLabel}
        placeholder={t.partnerPlaceholder}
        value={value?.partner ?? ''}
        commit={commit}
        onChange={(text) => onChange(commit ? { partner: text } : withText(value, 'partner', text))}
      />
      <PlanText
        label={t.consequenceLabel}
        placeholder={t.consequencePlaceholder}
        hint={props.note ? t.contractNote : undefined}
        value={value?.consequence ?? ''}
        commit={commit}
        autoCapitalize="none"
        onChange={(text) => onChange(commit ? { consequence: text } : withText(value, 'consequence', text))}
      />
    </div>
  );
}

const hasAny = (o: Record<string, string | undefined> | undefined) =>
  Object.values(o ?? {}).some((v) => (v ?? '').trim() !== '');

/** BW-review "Thêm cho chắc (không bắt buộc)": a collapsed disclosure with the two remaining levers. */
export function MoreFields(props: {
  unattractive: Unattractive | undefined;
  unsatisfying: Unsatisfying | undefined;
  onUnattractive: (next: Unattractive | undefined) => void;
  onUnsatisfying: (next: Unsatisfying | undefined) => void;
}) {
  const t = vi.breakPlan.review;
  const panelId = useId();
  // Open when something was filled on an earlier visit, so it is not hidden behind the disclosure.
  const [open, setOpen] = useState(() => hasAny(props.unattractive) || hasAny(props.unsatisfying));
  return (
    <>
      <button
        type="button"
        className={shared.disclosure}
        aria-expanded={open}
        aria-controls={panelId}
        onClick={() => setOpen((o) => !o)}
      >
        <span>{t.more}</span>
        <span className={cx(shared.chevron, open && shared.chevronOpen)}>
          <Icon name="chevron" size={20} />
        </span>
      </button>
      <div id={panelId} hidden={!open}>
        {open && (
          <div className={s.more}>
            <p className={shared.note}>{t.moreSub}</p>
            <section className={s.stack}>
              <SectionHeading>{vi.breakPlan.leverNames.attract}</SectionHeading>
              <AttractFields value={props.unattractive} onChange={props.onUnattractive} />
            </section>
            <section className={s.stack}>
              <SectionHeading>{vi.breakPlan.leverNames.contract}</SectionHeading>
              <ContractFields value={props.unsatisfying} onChange={props.onUnsatisfying} note />
            </section>
          </div>
        )}
      </div>
    </>
  );
}
