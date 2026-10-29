import { useRef, useState, type RefObject } from 'react';
import { lowerFirst, planSentence } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { anchorKindOf, anchorLabel } from '../../domain/anchors';
import type { AppData, DateKey, DraftMissing, HabitDraft } from '../../domain/types';
import { dismissWarning } from '../../store/draftStore';

/** Space-joined ids for aria-describedby; undefined when there are none. */
export const describedBy = (...ids: (string | false | undefined)[]): string | undefined =>
  ids.filter(Boolean).join(' ') || undefined;

export function missingText(m: DraftMissing | undefined): string | null {
  return m ? vi.wizard.missing[m] : null;
}

// People often type the whole sentence; the prefix is already on screen.
const PREFIX = new RegExp(`^${vi.common.identityPrefix}\\s+`, 'iu');
export const cleanStatement = (raw: string): string => raw.normalize('NFC').trim().replace(PREFIX, '').trim();

/** Trailing punctuation goes: the pieces are spliced into sentences that add their own. The lookbehind
 *  starts the match only where the run of marks starts, so a long run inside the text stays linear. */
export const clause = (text: string): string => text.trim().replace(/(?<![.!?…;,:])[.!?…;,:]+$/u, '').trim();

/** The two-minute version once written, else the full behavior. */
export function draftAction(draft: HabitDraft): string {
  return clause(draft.twoMinute ?? '') || clause(draft.behavior ?? '');
}

/** "Sau khi pha cà phê, tôi sẽ mở sách, đọc 1 trang ở bàn ăn." Without an anchor yet: "Tôi sẽ …". */
export function planFor(draft: HabitDraft, data: AppData, today: DateKey): string {
  const action = draftAction(draft);
  if (!action) return '';
  const location = clause(draft.location ?? '') || undefined;
  const label = draft.anchor ? clause(anchorLabel(data, draft.anchor, today)) : '';
  if (!draft.anchor || !label) return vi.wizard.sentenceNoAnchor(lowerFirst(action), location);
  return planSentence({ kind: anchorKindOf(data, draft.anchor), anchorLabel: label, action, location });
}

/** A warning that appears on blur or on the first Tiếp. Tiếp while it shows counts as keeping the
 *  text, so the user is interrupted at most once and never blocked. `field` is the input the warning
 *  is about: the keep answer removes the prompt and its buttons, and focus goes back there. */
export function useDeferredWarning(code: string | undefined, field?: RefObject<HTMLElement | null>) {
  const [shown, setShown] = useState(false);
  const visible = shown && code !== undefined;
  // Whether the warning was on screen when the Tiếp tap began. Leaving the field on the way to Tiếp
  // reveals it before the click lands, and that same tap must not count as having seen it.
  const seenAtPress = useRef<boolean | null>(null);
  return {
    visible,
    reveal: () => {
      if (code !== undefined) setShown(true);
    },
    hide: () => setShown(false),
    /** The keep answer ("Giữ nguyên", "Giữ câu này"): never shown again in this draft. */
    keep: () => {
      if (code !== undefined) dismissWarning(code);
      setShown(false);
      field?.current?.focus({ preventScroll: true });
    },
    /** onPointerDown of the Tiếp button. */
    press: () => {
      seenAtPress.current = visible;
    },
    /** For Tiếp: true when the step may advance. */
    pass: (): boolean => {
      const seen = seenAtPress.current ?? visible;
      seenAtPress.current = null;
      if (code === undefined) return true;
      if (!seen) {
        setShown(true);
        return false;
      }
      dismissWarning(code);
      return true;
    },
  };
}
