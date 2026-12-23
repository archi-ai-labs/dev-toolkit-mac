import { useId } from 'react';
import { lowerFirst } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import type { Id } from '../../domain/types';
import { useActiveIdentities } from '../../store/selectors';
import { Segmented } from '../../ui/Field';
import { PlanText } from './MoreFields';
import { cx } from '../../ui/cx';
import shared from '../wizard/shared.module.css';
import s from './wizard.module.css';

export type StatementKind = 'iAm' | 'iAmNot';
const KINDS: readonly StatementKind[] = ['iAmNot', 'iAm'];
const kinds = vi.breakPlan.review.statementKinds;

/** "Bớt việc này giúp bạn trở thành ai?" (radios, only with an active identity; "Chưa rõ, để sau" is the
 *  default and nothing is guessed) and the optional statement with its prefix. Shared by BW-review and
 *  B2 `who`. Kind changes are immediate; the text follows PlanText's live or `commit` mode. */
export function WhoFields(props: {
  identityId: Id | undefined;
  onIdentity: (id: Id | undefined) => void;
  kind: StatementKind;
  onKind: (kind: StatementKind) => void;
  text: string;
  onText: (text: string) => void;
  entryLabel: string;
  commit?: boolean;
}) {
  const t = vi.breakPlan.review;
  const name = useId();
  const legendId = `${name}-legend`;
  const hintId = `${name}-hint`;
  const identities = useActiveIdentities();
  // An identity archived since reads as "not decided yet".
  const selected = identities.some((i) => i.id === props.identityId) ? props.identityId : undefined;
  const placeholder =
    props.kind === 'iAm' ? t.statementPlaceholderIAm : t.statementPlaceholderIAmNot(lowerFirst(props.entryLabel));

  return (
    <div className={s.stack}>
      {identities.length > 0 && (
        <fieldset className={shared.group} aria-labelledby={legendId} aria-describedby={hintId}>
          <legend id={legendId} className={shared.legend}>
            {t.whoLabel}
          </legend>
          <ul className={shared.list}>
            <li>
              <RadioRow
                name={name}
                label={t.whoUnsure}
                checked={selected === undefined}
                onSelect={() => props.onIdentity(undefined)}
              />
            </li>
            {identities.map((i) => (
              <li key={i.id}>
                <RadioRow
                  name={name}
                  label={t.whoOption(i.statement)}
                  checked={selected === i.id}
                  onSelect={() => props.onIdentity(i.id)}
                />
              </li>
            ))}
          </ul>
          <p id={hintId} className={shared.note}>
            {t.whoHint}
          </p>
        </fieldset>
      )}
      <div className={s.stack}>
        <Segmented
          label={t.statementLabel}
          options={KINDS.map((k) => ({ value: k, label: kinds[k] }))}
          value={props.kind}
          onChange={props.onKind}
        />
        <PlanText
          label={kinds[props.kind]}
          hideLabel
          prefix={kinds[props.kind]}
          placeholder={placeholder}
          value={props.text}
          commit={props.commit}
          autoCapitalize="none"
          onChange={props.onText}
        />
      </div>
    </div>
  );
}

export function RadioRow(props: { name: string; label: string; meta?: string; checked: boolean; onSelect: () => void }) {
  return (
    <label className={cx(shared.row, s.radioRow)}>
      <input type="radio" className={shared.radio} name={props.name} checked={props.checked} onChange={props.onSelect} />
      <span className={shared.dot} aria-hidden="true" />
      {props.meta && <span className={s.radioMeta}>{props.meta}</span>}
      <span className={s.radioLabel}>{props.label}</span>
    </label>
  );
}
