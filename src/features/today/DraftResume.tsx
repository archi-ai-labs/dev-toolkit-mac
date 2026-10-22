import { useState } from 'react';
import { vi } from '../../copy/vi';
import type { HabitDraft } from '../../domain/types';
import { clearDraft, createDraftOf, useDraftStore } from '../../store/draftStore';
import { Banner } from '../../ui/Layout';
import { Dialog } from '../../ui/Overlay';
import { useResumeDraft } from '../wizard/start';

/** Block 3 above the timeline (SPEC §4 T1 "Draft resume"): the saved create draft with `Làm tiếp` and
 *  `Bỏ nháp`. A re-anchor draft is never offered here: it edits an existing habit, and the create draft
 *  it set aside (createDraftOf) is the one the user was adding. */
export function DraftResume() {
  const draft = useDraftStore(createDraftOf);
  const [discardOpen, setDiscardOpen] = useState(false);
  const shown = draft?.mode === 'create' ? draft : null;

  const discard = () => {
    // A re-anchor draft still in the slot while Ngày shows is left over from a closed session; dropping
    // it brings the create draft back into the slot, and the second call discards that one.
    if (useDraftStore.getState().draft?.mode === 'reanchor') clearDraft();
    clearDraft();
    setDiscardOpen(false);
  };

  return (
    <>
      {shown ? <ResumeBanner draft={shown} onDiscard={() => setDiscardOpen(true)} /> : null}
      <Dialog
        open={discardOpen}
        title={vi.today.draftDiscardTitle}
        onClose={() => setDiscardOpen(false)}
        actions={[
          { label: vi.today.draftDiscardConfirm, onClick: discard },
          { label: vi.today.draftDiscardKeep, onClick: () => setDiscardOpen(false), variant: 'secondary' },
        ]}
      />
    </>
  );
}

function ResumeBanner({ draft, onDiscard }: { draft: HabitDraft; onDiscard: () => void }) {
  // The wizard pushes every step up to where the draft stopped, so its back button walks them in order.
  const resume = useResumeDraft();
  return (
    <Banner
      text={vi.today.draftResume(draft.twoMinute?.trim() || draft.behavior?.trim() || vi.today.draftFallback)}
      actions={[
        { label: vi.today.draftContinue, onClick: resume },
        { label: vi.today.draftDiscard, onClick: onDiscard },
      ]}
    />
  );
}
