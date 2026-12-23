import { useEffect, useId, useMemo, useRef, useState } from 'react';
import { formatMin } from '../../copy/format';
import { vi } from '../../copy/vi';
import { anchorLabel, childrenOf, resolveEntry, sameRef, suggestReanchor } from '../../domain/anchors';
import { livePlanFor } from '../../domain/breakPlan';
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
  /** Sửa ngày gives the rows the look of its own list. */
  classes?: { group?: string; option?: string; radio?: string; time?: string; label?: string; more?: string };
}

/** "Có {n} thói quen đang gắn sau “{label}”. Chuyển sang gắn sau việc nào?" (SPEC §4 T1a).
 *  Shows suggestReanchor() as the selected row; "Chọn việc khác" expands every other entry that can
 *  carry habits: not the sleep bookend, and not an entry with a live break plan (SPEC §13.6). */
export function ReanchorDialog({ entry, open, onCancel, onConfirm, classes = styles }: ReanchorDialogProps) {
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
  // Habits cannot follow the sleep bookend or an entry being cut down, and an entry cannot carry habits
  // onto itself.
  const allowed = useMemo<AnchorRef[]>(
    () =>
      sorted
        .filter((e) => e.id !== entry.id && e.role !== 'sleep' && livePlanFor(data, e.id) === undefined)
        .map((e) => ({ type: 'entry', id: e.id })),
    [sorted, data, entry.id],
  );
  const suggested = useMemo(() => {
    const s = suggestReanchor(data, entry.id);
    // suggestReanchor already walks past live plans; never preselect a row the list leaves out.
    return s.type !== 'entry' || allowed.some((r) => sameRef(r, s)) ? s : (allowed[0] ?? s);
  }, [data, entry.id, allowed]);
  const selected = picked ?? suggested;

  const options: AnchorRef[] = expanded ? allowed : [selected];
  const hasOther = allowed.some((r) => !sameRef(r, selected));

  const row = (ref: AnchorRef) => {
    const target = ref.type === 'entry' ? resolveEntry(data, ref) : undefined;
    const time = target?.timeMin === undefined ? undefined : formatMin(target.timeMin);
    return (
      <label key={`${ref.type}:${ref.id}`} className={classes.option}>
        <input type="radio" className={classes.radio} name={name} checked={sameRef(ref, selected)} onChange={() => setPicked(ref)} />
        <span className={classes.time}>{time}</span>
        <span className={classes.label}>{target?.label ?? anchorLabel(data, ref, today)}</span>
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
      <div ref={groupRef} role="radiogroup" aria-label={vi.today.reanchor.listLabel} className={classes.group}>
        {options.map(row)}
      </div>
      {expanded || !hasOther ? null : (
        <div className={classes.more}>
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
