import type { ReactNode } from 'react';
import { cleanStatement } from '../../copy/format';
import { capitalizeFirst, clause, identityLine } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { draftStatement } from '../../domain/draft';
import type { AppData, DateKey, HabitDraft, Minute } from '../../domain/types';
import { Screen } from '../../ui/Layout';
import { draftAction, planFor } from './helpers';
import s from './Wizard.module.css';

/** What the frame hands every step. `next` finishes the step: the following step, or the commit. */
export interface StepFrame {
  draft: HabitDraft;
  data: AppData;
  today: DateKey;
  nowMin: Minute;
  header: ReactNode;
  next: () => void;
  back: () => void;
}

/** Full-screen step: 28/38 title that takes focus on every step change, pinned footer. */
export function WizardScreen(props: {
  title: string;
  lead?: ReactNode;
  header: ReactNode;
  footer: ReactNode;
  children: ReactNode;
}) {
  return (
    <Screen
      title={props.title}
      titleSize="question"
      focusTitle
      lead={props.lead}
      header={props.header}
      footer={props.footer}
    >
      {props.children}
    </Screen>
  );
}

/** Before the anchor step: "Tôi là người đọc sách. Mở sách, đọc 1 trang." On the behavior step the
 *  action part follows what is being typed there, even when a two-minute version exists already. */
export function PartsLine({ draft, data, step }: { draft: HabitDraft; data: AppData; step: 'behavior' | 'tiny' }) {
  const statement = cleanStatement(draftStatement(draft, data) ?? '');
  const action = step === 'behavior' ? clause(draft.behavior ?? '') : draftAction(draft);
  const text = [statement ? identityLine([statement]) : '', action ? vi.wizard.part(capitalizeFirst(action)) : '']
    .filter(Boolean)
    .join(' ');
  return text ? <p className={s.parts}>{text}</p> : null;
}

/** From the anchor step on: the implementation intention, live. */
export function SentenceCard({ draft, data, today }: { draft: HabitDraft; data: AppData; today: DateKey }) {
  const text = planFor(draft, data, today);
  return text ? <p className={s.sentence}>{text}</p> : null;
}

/** One interruption: its text plus answers, under the field it is about. The text sits in an
 *  always-mounted polite region so it is announced when it appears; `live={false}` when the prompt
 *  itself mounts with its text and the caller announces it elsewhere. */
export function Prompt(props: { id: string; text: string | null; live?: boolean; children?: ReactNode }) {
  return (
    <div className={props.text ? s.prompt : undefined}>
      <div aria-live={props.live === false ? undefined : 'polite'}>
        {props.text && (
          <p id={props.id} className={s.promptText}>
            {props.text}
          </p>
        )}
      </div>
      {props.text && props.children && <div className={s.promptActions}>{props.children}</div>}
    </div>
  );
}
