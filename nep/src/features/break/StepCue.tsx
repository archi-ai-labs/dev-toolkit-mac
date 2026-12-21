import { vi } from '../../copy/vi';
import { patchBreakDraft } from '../../store/breakDraftStore';
import { useSortedEntries } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { Screen } from '../../ui/Layout';
import type { BreakStepFrame } from './BreakWizard';
import { CueFields } from './CueFields';
import { validCueId } from './guards';
import s from './wizard.module.css';

/** BW-cue: what happens just before, the feeling, the need. `Tiếp` is always enabled. SPEC §13.4 BW-cue. */
export function StepCue({ frame }: { frame: BreakStepFrame }) {
  const { draft, entry } = frame;
  const t = vi.breakPlan.cue;
  const sorted = useSortedEntries();
  // A stored cue that was archived or moved below falls back to the entry just before, as the plan does.
  const precedingId = validCueId(sorted, entry.id, draft.precedingEntryId);

  return (
    <Screen
      title={t.title}
      titleSize="question"
      focusTitle
      header={frame.header}
      lead={vi.breakPlan.lead(entry.label)}
      footer={<Button onClick={frame.next}>{vi.breakPlan.next}</Button>}
    >
      <p className={s.sub}>{t.sub}</p>
      <CueFields
        entryId={entry.id}
        precedingId={precedingId}
        onPreceding={(id) => patchBreakDraft({ precedingEntryId: id })}
        feelings={draft.feelings}
        onFeelings={(feelings) => patchBreakDraft({ feelings })}
        need={draft.need}
        onNeed={(need) => patchBreakDraft({ need })}
        needNote={draft.needNote ?? ''}
        onNeedNote={(text) => patchBreakDraft({ needNote: text === '' ? undefined : text })}
        people={draft.people ?? ''}
        onPeople={(text) => patchBreakDraft({ people: text === '' ? undefined : text })}
      />
    </Screen>
  );
}
