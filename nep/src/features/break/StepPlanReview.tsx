import { vi } from '../../copy/vi';
import { validateBreakStep } from '../../domain/breakDraft';
import { isLive } from '../../domain/breakPlan';
import type { AppData, Id, ScorecardEntry } from '../../domain/types';
import { patchBreakDraft } from '../../store/breakDraftStore';
import { useSortedEntries } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { Screen } from '../../ui/Layout';
import type { BreakStepFrame } from './BreakWizard';
import { cueLineOf, validCueId } from './guards';
import { MoreFields } from './MoreFields';
import { WhoFields } from './WhoFields';
import shared from '../wizard/shared.module.css';
import s from './wizard.module.css';

/** The entry of the newest other live plan, for the pacing note ("one at a time"). */
function otherLivePlanEntry(data: AppData, entryId: Id): ScorecardEntry | undefined {
  let best: { at: string; entry: ScorecardEntry } | undefined;
  for (const p of Object.values(data.breakPlans)) {
    const e = data.entries[p.entryId];
    if (!isLive(p) || p.entryId === entryId || !e || e.archivedAt) continue;
    if (!best || p.createdAt > best.at) best = { at: p.createdAt, entry: e };
  }
  return best?.entry;
}

/** BW-review: the plan card, who this helps you become, the folded extras, Bắt đầu bớt. SPEC §13.4 BW-review. */
export function StepPlanReview({ frame }: { frame: BreakStepFrame }) {
  const { draft, data, entry } = frame;
  const t = vi.breakPlan.review;
  const sorted = useSortedEntries();
  const cueId = validCueId(sorted, entry.id, draft.precedingEntryId);
  const cue = sorted.find((e) => e.id === cueId);
  const tasks = [...draft.hide, ...draft.block].map((x) => x.trim()).filter((x) => x !== '');
  const other = otherLivePlanEntry(data, entry.id);
  const missing = validateBreakStep('review', draft).missing ? vi.breakPlan.levers.missing : null;

  const footer = (
    <div className={shared.actions}>
      <Button missing={missing} onClick={frame.next}>
        {t.start}
      </Button>
      <Button variant="text" onClick={frame.back}>
        {t.edit}
      </Button>
    </div>
  );

  return (
    <Screen title={t.title(entry.label)} titleSize="question" focusTitle header={frame.header} footer={footer}>
      <div className={shared.card}>
        {cue && <p className={s.cardLine}>{t.cue(cueLineOf(cue))}</p>}
        <h2 className={s.cardHeading}>{t.tasksHeading}</h2>
        <ul className={s.bullets}>
          {tasks.map((text) => (
            <li key={text}>{text}</li>
          ))}
        </ul>
      </div>
      <p className={s.track}>{t.howToTrack}</p>

      <div className={s.sections}>
        <WhoFields
          identityId={draft.identityId}
          onIdentity={(identityId) => patchBreakDraft({ identityId })}
          kind={draft.statementKind}
          onKind={(statementKind) => patchBreakDraft({ statementKind })}
          text={draft.statementText ?? ''}
          onText={(text) => patchBreakDraft({ statementText: text === '' ? undefined : text })}
          entryLabel={entry.label}
        />
      </div>

      <MoreFields
        unattractive={draft.unattractive}
        unsatisfying={draft.unsatisfying}
        onUnattractive={(unattractive) => patchBreakDraft({ unattractive })}
        onUnsatisfying={(unsatisfying) => patchBreakDraft({ unsatisfying })}
      />

      {other && <p className={shared.pacing}>{t.pacing(other.label)}</p>}
    </Screen>
  );
}
