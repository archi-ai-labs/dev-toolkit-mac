import { useId, useRef } from 'react';
import { vi } from '../../copy/vi';
import { draftStatement, validateStep } from '../../domain/draft';
import { DAILY } from '../../domain/schedule';
import { patchDraft } from '../../store/draftStore';
import { Button } from '../../ui/Button';
import { ChipRow, Field, ScheduleField, TextInput } from '../../ui/Field';
import { clause, cleanStatement, describedBy, missingText, useDeferredWarning } from './helpers';
import { PartsLine, Prompt, WizardScreen, type StepFrame } from './parts';
import { replacementFor } from './replacement';
import s from './Wizard.module.css';

/** W-behavior: the full version and how often. SPEC §4 W-behavior. A replacement habit (started
 *  from a break plan) also says what it replaces and suggests behaviors for the same need (§13.4). */
export function StepBehavior({ frame }: { frame: StepFrame }) {
  const { draft, data, today } = frame;
  const t = vi.wizard.behavior;
  const r = vi.wizard.replacement;
  const warningId = useId();
  const inputRef = useRef<HTMLInputElement>(null);
  const replacement = replacementFor(draft, data);
  const lead =
    replacement &&
    (replacement.need ? r.lead(replacement.label, replacement.need) : r.leadNoNeed(replacement.label));

  const statement = cleanStatement(draftStatement(draft, data) ?? '');
  const title = statement ? t.title(statement) : t.titleNoIdentity;
  const v = validateStep('behavior', draft, data, today);
  const warning = useDeferredWarning(v.warning?.code, inputRef);
  const missing = missingText(v.missing);

  const rewrite = () => {
    warning.hide();
    inputRef.current?.focus();
    inputRef.current?.select();
  };

  const onNext = () => {
    if (warning.pass()) frame.next();
  };

  const footer = (
    <Button missing={missing} onPointerDown={warning.press} onClick={onNext}>
      {vi.common.next}
    </Button>
  );

  return (
    <WizardScreen title={title} lead={lead} header={frame.header} footer={footer}>
      <PartsLine draft={draft} data={data} step="behavior" />
      <div className={s.stack}>
        <Field label={title} hideLabel hint={t.hint}>
          {(c) => (
            <TextInput
              {...c}
              ref={inputRef}
              aria-describedby={describedBy(c['aria-describedby'], warning.visible && warningId)}
              placeholder={t.placeholder}
              value={draft.behavior ?? ''}
              autoComplete="off"
              enterKeyHint="next"
              onChange={(e) => patchDraft({ behavior: e.target.value })}
              onBlur={warning.reveal}
              onKeyDown={(e) => {
                if (e.key === 'Enter' && !missing) {
                  e.preventDefault();
                  onNext();
                }
              }}
            />
          )}
        </Field>
        {replacement && replacement.chips.length > 0 && (
          <ChipRow
            label={r.suggestLabel}
            chips={replacement.chips.map((text) => ({
              key: text,
              label: text,
              selected: clause(draft.behavior ?? '') === text,
            }))}
            onPick={(text) => {
              warning.hide();
              patchDraft({ behavior: text });
            }}
          />
        )}
        <Prompt id={warningId} text={warning.visible ? t.outcomeWarning : null}>
          <Button variant="text" onClick={rewrite}>
            {vi.common.rewrite}
          </Button>
          <Button variant="text" onClick={warning.keep}>
            {vi.common.keep}
          </Button>
        </Prompt>
        <ScheduleField
          label={t.scheduleLabel}
          value={draft.schedule ?? DAILY}
          onChange={(schedule) => patchDraft({ schedule })}
        />
      </div>
    </WizardScreen>
  );
}
