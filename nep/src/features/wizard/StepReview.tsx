import { useId, useState } from 'react';
import { paths, useNav } from '../../app/routes';
import { cleanStatement, scheduleLabel } from '../../copy/format';
import { clause, lowerFirst } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { anchorLabel, chainRoot } from '../../domain/anchors';
import { cleanLaws, draftStartDate, draftStatement, oneAtATimeNudge, validateStep } from '../../domain/draft';
import { DAILY } from '../../domain/schedule';
import { patchDraft } from '../../store/draftStore';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { Icon } from '../../ui/Icon';
import { LeversFields } from './LeversFields';
import { missingText, planFor } from './helpers';
import { WizardScreen, type StepFrame } from './parts';
import { replacementFor } from './replacement';
import rs from './replacement.module.css';
import shared from './shared.module.css';
import s from './Wizard.module.css';

/** The newest habit is "last week" from this many days on, "a few days ago" before. */
const LAST_WEEK_DAYS = 7;

/** W-review: summary, start day, the optional levers, pacing note, Bắt đầu. SPEC §4 W-review. A
 *  replacement habit says under the card which habit it replaces (§13.4 hand-off). */
export function StepReview({ frame }: { frame: StepFrame }) {
  const { draft, data, today, nowMin } = frame;
  const t = vi.wizard.review;
  const { go } = useNav();
  const leversId = useId();

  const statement = cleanStatement(draftStatement(draft, data) ?? '');
  const behavior = clause(draft.behavior ?? '');
  const schedule = scheduleLabel(draft.schedule ?? DAILY);
  const anchorText = draft.anchor ? clause(anchorLabel(data, draft.anchor, today)) : '';
  const startsTomorrow = draftStartDate(draft, data, today, nowMin) > today;
  const startLine =
    startsTomorrow && anchorText ? t.startTomorrow(schedule, lowerFirst(anchorText)) : t.startToday(schedule);
  const nudge = oneAtATimeNudge(data, today);
  const replacement = replacementFor(draft, data);
  const missing = missingText(validateStep('review', draft, data, today).missing);
  // Prep lines can hang off entries earlier than the stack's root entry.
  const anchorEntryId = draft.anchor ? chainRoot(data, draft.anchor)?.id : undefined;

  // Open when levers were filled on an earlier visit, so they are not hidden behind the disclosure.
  const [open, setOpen] = useState(() => Object.keys(cleanLaws(draft.laws)).length > 0);

  const footer = (
    <div className={shared.actions}>
      <Button missing={missing} onClick={frame.next}>
        {t.start}
      </Button>
      <Button variant="text" onClick={frame.back}>
        {t.backToEdit}
      </Button>
    </div>
  );

  return (
    <WizardScreen title={t.title} header={frame.header} footer={footer}>
      <div className={shared.card}>
        {statement && <p className={s.cardMeta}>{t.votesFor(statement)}</p>}
        <p className={s.cardSentence}>{planFor(draft, data, today)}</p>
        {behavior && <p className={s.cardLine}>{t.later(behavior)}</p>}
        <p className={s.cardLine}>{startLine}</p>
      </div>
      {replacement && <p className={rs.reviewLine}>{vi.wizard.replacement.reviewLine(replacement.label)}</p>}
      <p className={s.tinyCounts}>{t.tinyCounts}</p>

      <button
        type="button"
        className={shared.disclosure}
        aria-expanded={open}
        aria-controls={leversId}
        onClick={() => setOpen((o) => !o)}
      >
        <span>{t.levers}</span>
        <span className={cx(shared.chevron, open && shared.chevronOpen)}>
          <Icon name="chevron" size={20} />
        </span>
      </button>
      <div id={leversId} hidden={!open}>
        {open && (
          <div className={s.levers}>
            <div className={s.leversHead}>
              <p className={shared.note}>{t.leversSub}</p>
              <Button variant="text" onClick={() => go(paths.aboutCard('don-bay'))}>
                {vi.common.why}
              </Button>
            </div>
            <LeversFields
              value={draft.laws}
              onChange={(laws) => patchDraft({ laws })}
              anchorEntryId={anchorEntryId}
              statement={statement || undefined}
            />
          </div>
        )}
      </div>

      {nudge.show && (
        <p className={shared.pacing}>{nudge.daysAgo >= LAST_WEEK_DAYS ? t.pacingLastWeek : t.pacingDaysAgo}</p>
      )}
    </WizardScreen>
  );
}
