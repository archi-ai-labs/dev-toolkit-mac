import { useEffect, useId, useMemo, useRef, useState } from 'react';
import { formatMin } from '../../copy/format';
import { vi } from '../../copy/vi';
import { anchorLabel, childrenOf, resolveEntry, sameRef, suggestReanchor } from '../../domain/anchors';
import type { AnchorRef, ScorecardEntry } from '../../domain/types';
import { useData, useSortedEntries, useToday } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { Dialog } from '../../ui/Overlay';
import styles from './ReanchorDialog.module.css';

export interface ReanchorDialogProps {
  /** The entry being deleted; it carries habits (ANCHOR_HAS_DEPENDENTS). */
  entry: ScorecardEntry;
  open: boolean;
  onCancel: () => void;
  /** "Chuyển và xóa": the caller archives the entry with this reanchorTo. */
  onConfirm: (reanchorTo: AnchorRef) => void;
}

/** "Có {n} thói quen đang gắn sau “{label}”. Chuyển sang gắn sau việc nào?" (SPEC §4 T1a).
 *  Shows suggestReanchor() as the selected row; "Chọn việc khác" expands every other entry. */
export function ReanchorDialog({ entry, open, onCancel, onConfirm }: ReanchorDialogProps) {
  const data = useData();
  const { today } = useToday();
  const sorted = useSortedEntries();
  const name = useId();
  const [picked, setPicked] = useState<AnchorRef | null>(null);
  const [expanded, setExpanded] = useState(false);
  const groupRef = useRef<HTMLDivElement>(null);
  const focusChecked = useRef(false);

  // "Chọn việc khác" removes itself: focus moves to the selected row of the list it opened.
  useEffect(() => {
    if (!expanded || !focusChecked.current) return;
    focusChecked.current = false;
    const group = groupRef.current;
    (group?.querySelector<HTMLInputElement>('input:checked') ?? group?.querySelector<HTMLInputElement>('input'))?.focus();
  }, [expanded]);

  // Each opening starts again from the suggestion.
  const [wasOpen, setWasOpen] = useState(open);
  if (open !== wasOpen) {
    setWasOpen(open);
    if (open) {
      setPicked(null);
      setExpanded(false);
    }
  }

  const entryRef: AnchorRef = { type: 'entry', id: entry.id };
  const dependents = childrenOf(data, entryRef).length;
  const suggested = useMemo(() => suggestReanchor(data, entry.id), [data, entry.id]);
  const selected = picked ?? suggested;

  // Habits cannot follow the sleep bookend, and an entry cannot carry habits onto itself.
  const options: AnchorRef[] = expanded
    ? sorted.filter((e) => e.id !== entry.id && e.role !== 'sleep').map((e) => ({ type: 'entry', id: e.id }))
    : [selected];

  const row = (ref: AnchorRef) => {
    const target = ref.type === 'entry' ? resolveEntry(data, ref) : undefined;
    const time = target?.timeMin === undefined ? undefined : formatMin(target.timeMin);
    return (
      <label key={`${ref.type}:${ref.id}`} className={styles.option}>
        <input type="radio" name={name} checked={sameRef(ref, selected)} onChange={() => setPicked(ref)} />
        <span className={styles.time}>{time}</span>
        <span className={styles.label}>{target?.label ?? anchorLabel(data, ref, today)}</span>
      </label>
    );
  };

  return (
    <Dialog
      open={open}
      title={vi.today.reanchor.title(dependents, entry.label)}
      onClose={onCancel}
      actions={[
        { label: vi.today.reanchor.confirm, onClick: () => onConfirm(selected) },
        { label: vi.today.reanchor.cancel, onClick: onCancel, variant: 'text' },
      ]}
    >
      <div ref={groupRef} role="radiogroup" aria-label={vi.today.reanchor.listLabel} className={styles.group}>
        {options.map(row)}
      </div>
      {expanded ? null : (
        <div className={styles.more}>
          <Button
            variant="text"
            onClick={() => {
              focusChecked.current = true;
              setExpanded(true);
            }}
          >
            {vi.today.reanchor.other}
          </Button>
        </div>
      )}
    </Dialog>
  );
}
