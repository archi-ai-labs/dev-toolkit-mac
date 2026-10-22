import { useEffect, useId, useMemo, useRef, useState } from 'react';
import { vi } from '../../copy/vi';
import { formatMin } from '../../copy/format';
import { childrenOf, suggestReanchor } from '../../domain/anchors';
import { livePlanFor } from '../../domain/breakPlan';
import type { AnchorRef, Id } from '../../domain/types';
import { useData, useSortedEntries } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { Dialog } from '../../ui/Overlay';
import s from './ListPass.module.css';

/** Deleting an entry that carries habits (edit-day only): pick where they go first. Same rules as the
 *  entry sheet (SPEC §4 T1a): the suggestReanchor default is preselected, "Chọn việc khác" lists the
 *  rest of the day, leaving out the sleep bookend and entries with a live break plan (SPEC §13.6). */
export function ReanchorDialog(props: { entryId: Id; onConfirm: (to: AnchorRef) => void; onClose: () => void }) {
  const t = vi.onboarding.list;
  const name = useId();
  const data = useData();
  const entries = useSortedEntries();
  const entry = data.entries[props.entryId];
  const dependents = useMemo(
    () => childrenOf(data, { type: 'entry', id: props.entryId }).length,
    [data, props.entryId],
  );
  const options = entries.filter(
    (e) => e.id !== props.entryId && e.role !== 'sleep' && livePlanFor(data, e.id) === undefined,
  );
  const [target, setTarget] = useState<Id | undefined>(() => {
    const ref = suggestReanchor(data, props.entryId);
    // suggestReanchor already walks past live plans; never preselect a row the list leaves out.
    return ref.type === 'entry' && options.some((e) => e.id === ref.id) ? ref.id : options[0]?.id;
  });
  const [showAll, setShowAll] = useState(false);
  const groupRef = useRef<HTMLDivElement>(null);
  const focusChecked = useRef(false);

  // "Chọn việc khác" removes itself: focus moves to the selected row of the list it opened.
  useEffect(() => {
    if (!showAll || !focusChecked.current) return;
    focusChecked.current = false;
    const group = groupRef.current;
    (group?.querySelector<HTMLInputElement>('input:checked') ?? group?.querySelector<HTMLInputElement>('input'))?.focus();
  }, [showAll]);

  if (!entry) return null;
  const shown = showAll ? options : options.filter((e) => e.id === target);

  return (
    <Dialog
      open
      title={t.reanchorTitle(dependents, entry.label)}
      onClose={props.onClose}
      actions={[
        {
          label: t.reanchorConfirm,
          onClick: () => {
            if (target) props.onConfirm({ type: 'entry', id: target });
          },
        },
        { label: vi.common.cancel, onClick: props.onClose, variant: 'text' },
      ]}
    >
      <div ref={groupRef} role="radiogroup" aria-label={t.reanchorGroup} className={s.options}>
        {shown.map((e) => (
          <label key={e.id} className={s.option}>
            <input
              type="radio"
              name={name}
              className={s.radio}
              checked={target === e.id}
              onChange={() => setTarget(e.id)}
            />
            <span className={s.time}>{e.timeMin !== undefined ? formatMin(e.timeMin) : ''}</span>
            <span className={s.optionLabel}>{e.label}</span>
          </label>
        ))}
      </div>
      {!showAll && options.length > shown.length && (
        <Button
          variant="text"
          onClick={() => {
            focusChecked.current = true;
            setShowAll(true);
          }}
        >
          {t.reanchorOther}
        </Button>
      )}
    </Dialog>
  );
}
