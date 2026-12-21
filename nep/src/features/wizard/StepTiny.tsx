import { useId, useMemo, useRef } from 'react';
import { paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { validateStep } from '../../domain/draft';
import { suggestTwoMinute } from '../../domain/text';
import { patchDraft } from '../../store/draftStore';
import { Button } from '../../ui/Button';
import { ChipRow, Field, TextInput } from '../../ui/Field';
import { clause, describedBy, missingText, useDeferredWarning } from './helpers';
import { PartsLine, Prompt, WizardScreen, type StepFrame } from './parts';
import s from './Wizard.module.css';

/** W-tiny: the two-minute version, which is the bar logged every day. SPEC §4 W-tiny. */
export function StepTiny({ frame }: { frame: StepFrame }) {
  const { draft, data, today } = frame;
  const t = vi.wizard.tiny;
  const { go } = useNav();
  const warningId = useId();
  const inputRef = useRef<HTMLInputElement>(null);

  const behavior = clause(draft.behavior ?? '');
  const suggestions = useMemo(() => (behavior ? suggestTwoMinute(behavior) : []), [behavior]);
  const value = draft.twoMinute ?? '';
  const v = validateStep('tiny', draft, data, today);
  const warning = useDeferredWarning(v.warning?.code, inputRef);
  const missing = missingText(v.missing);

  const shrink = () => {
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
    <WizardScreen title={t.title} lead={t.sub} header={frame.header} footer={footer}>
      <PartsLine draft={draft} data={data} step="tiny" />
      <div className={s.stack}>
        <Field label={t.title} hideLabel>
          {(c) => (
            <TextInput
              {...c}
              ref={inputRef}
              aria-describedby={describedBy(c['aria-describedby'], warning.visible && warningId)}
              value={value}
              autoComplete="off"
              enterKeyHint="next"
              onChange={(e) => patchDraft({ twoMinute: e.target.value })}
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
        {suggestions.length > 0 && (
          <ChipRow
            chips={suggestions.map((text) => ({ key: text, label: text, selected: clause(value) === text }))}
            onPick={(text) => {
              warning.hide();
              patchDraft({ twoMinute: text });
            }}
          />
        )}
        <Prompt id={warningId} text={warning.visible ? t.warning : null}>
          <Button variant="text" onClick={shrink}>
            {t.shrink}
          </Button>
          <Button variant="text" onClick={warning.keep}>
            {vi.common.keep}
          </Button>
        </Prompt>
        {behavior && <p className={s.note}>{t.footnote(behavior)}</p>}
        <div>
          <Button variant="text" onClick={() => go(paths.aboutCard('hai-phut'))}>
            {t.why}
          </Button>
        </div>
      </div>
    </WizardScreen>
  );
}
