import { useEffect, useId, useRef, useState } from 'react';
import { cleanStatement } from '../../copy/format';
import { vi } from '../../copy/vi';
import { validateStep } from '../../domain/draft';
import { looksLikeOutcome } from '../../domain/text';
import type { Id, Identity } from '../../domain/types';
import { patchDraft } from '../../store/draftStore';
import { useActiveIdentities } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { ChipRow, TextInput } from '../../ui/Field';
import { describedBy, missingText, useDeferredWarning } from './helpers';
import { Prompt, WizardScreen, type StepFrame } from './parts';
import shared from './shared.module.css';
import s from './Wizard.module.css';

/** Its own code: the behavior step's outcome warning uses 'outcome', and keeping one must not
 *  silence the other. */
const IDENTITY_OUTCOME = 'identityOutcome';
const OTHER = 'other';

const newestFirst = (list: readonly Identity[]): Identity | undefined =>
  [...list].sort((a, b) => (a.createdAt < b.createdAt ? 1 : a.createdAt > b.createdAt ? -1 : 0))[0];

/** W-identity: shown when the active identity count is not 1. SPEC §4 W-identity. */
export function StepIdentity({ frame }: { frame: StepFrame }) {
  const { draft, data, today } = frame;
  const t = vi.wizard.identity;
  const baseId = useId();
  const warningId = `${baseId}-warning`;
  const identities = useActiveIdentities();
  const inputRef = useRef<HTMLInputElement>(null);
  const focusInput = useRef(false);

  const current = draft.identity;
  const [typedText, setTypedText] = useState(current && 'statement' in current ? current.statement : '');
  const selected: Id | typeof OTHER | null = current ? ('existingId' in current ? current.existingId : OTHER) : null;
  const typing = identities.length === 0 || selected === OTHER;

  // The most recently created identity is preselected.
  const newest = newestFirst(identities);
  useEffect(() => {
    if (!draft.identity && newest) patchDraft({ identity: { existingId: newest.id } });
  }, [draft.identity, newest]);

  useEffect(() => {
    if (!focusInput.current || !typing) return;
    focusInput.current = false;
    inputRef.current?.focus();
  }, [typing]);

  const statement = typing ? cleanStatement(typedText) : '';
  const outcome =
    statement !== '' && looksLikeOutcome(statement) && !draft.dismissed.includes(IDENTITY_OUTCOME)
      ? IDENTITY_OUTCOME
      : undefined;
  const warning = useDeferredWarning(outcome, inputRef);

  const type = (text: string) => {
    setTypedText(text);
    patchDraft({ identity: { statement: text } });
    warning.hide();
  };

  const tidy = () => {
    const clean = cleanStatement(typedText);
    if (clean !== typedText) type(clean);
  };

  const pickOther = () => {
    focusInput.current = true;
    patchDraft({ identity: { statement: typedText } });
  };

  const onNext = () => {
    if (typing) tidy();
    if (!warning.pass()) return;
    frame.next();
  };

  const missing = missingText(validateStep('identity', draft, data, today).missing);

  const input = (
    <TextInput
      ref={inputRef}
      prefix={vi.common.identityPrefix}
      aria-label={vi.common.identityPrefix}
      aria-describedby={describedBy(warning.visible && warningId)}
      placeholder={t.placeholder}
      value={typedText}
      autoComplete="off"
      autoCapitalize="none"
      enterKeyHint="next"
      onChange={(e) => type(e.target.value)}
      onBlur={() => {
        tidy();
        warning.reveal();
      }}
      onKeyDown={(e) => {
        if (e.key === 'Enter' && !missing) {
          e.preventDefault();
          onNext();
        }
      }}
    />
  );

  const prompt = (
    <Prompt id={warningId} text={warning.visible ? t.outcomeWarning : null}>
      <Button variant="text" onClick={warning.rewrite}>
        {vi.common.rewrite}
      </Button>
      <Button variant="text" onClick={warning.keep}>
        {t.keepStatement}
      </Button>
    </Prompt>
  );

  const footer = (
    <Button missing={missing} onPointerDown={warning.press} onClick={onNext}>
      {vi.common.next}
    </Button>
  );

  return (
    <WizardScreen title={t.title} lead={t.sub} header={frame.header} footer={footer}>
      {identities.length === 0 ? (
        <div className={s.stack}>
          {input}
          {prompt}
          <ChipRow
            chips={t.chips.map((chip) => ({ key: chip, label: chip, selected: chip === statement }))}
            onPick={type}
          />
        </div>
      ) : (
        <fieldset className={shared.group}>
          <legend className="visually-hidden">{t.title}</legend>
          <ul className={shared.list}>
            {identities.map((i) => (
              <li key={i.id}>
                <RadioRow
                  name={baseId}
                  label={t.option(i.statement)}
                  checked={selected === i.id}
                  onSelect={() => patchDraft({ identity: { existingId: i.id } })}
                />
              </li>
            ))}
            <li>
              <RadioRow name={baseId} label={t.other} checked={selected === OTHER} onSelect={pickOther} />
              {selected === OTHER && (
                <div className={`${s.under} ${s.underIdentity}`}>
                  {input}
                  {prompt}
                </div>
              )}
            </li>
          </ul>
        </fieldset>
      )}
    </WizardScreen>
  );
}

function RadioRow(props: { name: string; label: string; checked: boolean; onSelect: () => void }) {
  return (
    <label className={cx(shared.row, s.row)}>
      <input type="radio" className={shared.radio} name={props.name} checked={props.checked} onChange={props.onSelect} />
      <span className={shared.dot} aria-hidden="true" />
      <span className={s.rowText}>
        <span className={s.rowLabel}>{props.label}</span>
      </span>
    </label>
  );
}
