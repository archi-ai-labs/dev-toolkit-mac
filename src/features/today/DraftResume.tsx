import { useState } from 'react';
import { vi } from '../../copy/vi';
import type { HabitDraft } from '../../domain/types';
import { clearDraft, useDraftStore } from '../../store/draftStore';
import { cx } from '../../ui/cx';
import { Icon } from '../../ui/Icon';
import { Dialog } from '../../ui/Overlay';
import { useResumeDraft } from '../wizard/start';
import styles from './WaitingTray.module.css';

/** The habit being added, as a card of the waiting tray (SPEC §4 T1 "Waiting tray"): the saved create
 *  draft (createDraftOf, mode 'create'; the screen passes it), named by what was typed or "Thói quen
 *  mới". The card resumes it; × asks before discarding. A re-anchor draft is never offered here: it
 *  edits an existing habit, and the create draft it set aside is the one the user was adding.
 *  `onLeave` runs as `Bỏ` discards: the card goes, the dialog with it, and the button that had focus
 *  (the dialog hands focus back to ×, which goes too), so the screen moves focus outside the card. */
export function DraftResume({ draft, onLeave }: { draft: HabitDraft; onLeave: () => void }) {
  // The wizard pushes every step up to where the draft stopped, so its back button walks them in order.
  const resume = useResumeDraft();
  const [discardOpen, setDiscardOpen] = useState(false);
  const name = draft.twoMinute?.trim() || draft.behavior?.trim() || vi.today.draftNameFallback;

  const discard = () => {
    // A re-anchor draft still in the slot while Ngày shows is left over from a closed session; dropping
    // it brings the create draft back into the slot, and the second call discards that one.
    if (useDraftStore.getState().draft?.mode === 'reanchor') clearDraft();
    clearDraft();
    setDiscardOpen(false);
    onLeave();
  };

  return (
    <div className={cx(styles.card, styles.draft)}>
      <button type="button" className={styles.resume} onClick={resume}>
        <span className={styles.tile}>
          <Icon name="pencil" size={18} />
        </span>
        {/* Read "Làm tiếp: Thói quen mới, Đang thêm dở". The space after the column's first line keeps
            the two lines apart in the name; a flex container drops it from layout. */}
        <span className={styles.text}>
          <span className={styles.name}>
            <span className="visually-hidden">{vi.today.draftContinue}:</span> {name}
            <span className="visually-hidden">,</span>
          </span>{' '}
          <span className={styles.status}>{vi.today.draftShort}</span>
        </span>
        <span className={styles.chevron}>
          <Icon name="chevron" size={20} />
        </span>
      </button>
      <span className={styles.rule} aria-hidden="true" />
      <button type="button" className={styles.discard} aria-label={vi.today.draftDiscard} onClick={() => setDiscardOpen(true)}>
        <Icon name="close" size={20} />
      </button>
      <Dialog
        open={discardOpen}
        title={vi.today.draftDiscardTitle}
        onClose={() => setDiscardOpen(false)}
        actions={[
          { label: vi.today.draftDiscardConfirm, onClick: discard },
          { label: vi.today.draftDiscardKeep, onClick: () => setDiscardOpen(false), variant: 'secondary' },
        ]}
      />
    </div>
  );
}
