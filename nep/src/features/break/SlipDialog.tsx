import { useState, type KeyboardEvent } from 'react';
import { noteWithChip } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { logSlip } from '../../domain/breakCommands';
import { slipOn } from '../../domain/breakPlan';
import type { BreakFeeling, BreakPlan, DateKey } from '../../domain/types';
import { apply } from '../../store/appStore';
import { ChipRow, Field, TextInput } from '../../ui/Field';
import { Dialog } from '../../ui/Overlay';
import { attempt } from '../habit/actions';
import styles from './sheet.module.css';

const ALL_FEELINGS: readonly BreakFeeling[] = ['tired', 'bored', 'stressed', 'anxious', 'lonely', 'neutral'];

/** The slip dialog (SPEC §13.4 B1 "Dialogs"). `new`: the slip is already logged; this only asks for the
 *  cue. `edit` ("Sửa ghi chú"): the same dialog for the slip's note. Bound to the slip's `date`, so saving
 *  after the logical day rolled over edits that slip and never logs another. Focus starts on the title,
 *  so the keyboard stays closed. The partner and the consequence never appear here. Mounted only while open. */
export function SlipDialog(props: { plan: BreakPlan; mode: 'new' | 'edit'; date: DateKey; onClose: () => void }) {
  const { plan, mode, date, onClose } = props;
  const [note, setNote] = useState(() => slipOn(plan, date)?.cueNote ?? '');
  const d = vi.breakPlan.slipDialog;
  const feelings = plan.cue.feelings.length > 0 ? plan.cue.feelings : ALL_FEELINGS;
  const call = plan.unattractive?.pointAndCall;

  const save = () => {
    const cueNote = note.trim();
    // A new slip with nothing written has nothing to save; an emptied note on edit clears it.
    if (mode === 'edit' || cueNote) attempt(() => apply(logSlip, { planId: plan.id, date, cueNote }));
    onClose();
  };

  const pick = (key: string) => {
    const feeling = feelings.find((f) => f === key);
    if (!feeling) return;
    setNote((cur) => noteWithChip(cur, vi.breakPlan.cue.feelings[feeling]));
  };

  const onKeyDown = (e: KeyboardEvent<HTMLInputElement>) => {
    if (e.key !== 'Enter') return;
    e.preventDefault();
    save();
  };

  return (
    <Dialog
      open
      title={mode === 'new' ? d.title : d.editTitle}
      body={d.body}
      onClose={onClose}
      actions={[
        { label: d.save, onClick: save },
        { label: d.skip, onClick: onClose, variant: 'text' },
      ]}
    >
      <div className={styles.stack}>
        <Field label={d.editTitle} hideLabel>
          {(control) => (
            <TextInput
              {...control}
              value={note}
              placeholder={d.placeholder}
              autoComplete="off"
              autoCapitalize="none"
              enterKeyHint="done"
              onChange={(e) => setNote(e.currentTarget.value)}
              onKeyDown={onKeyDown}
            />
          )}
        </Field>
        <ChipRow
          label={d.suggestLabel}
          chips={feelings.map((f) => ({ key: f, label: vi.breakPlan.cue.feelings[f] }))}
          onPick={pick}
        />
        {call ? <p className={styles.meta}>{d.callHint(call)}</p> : null}
      </div>
    </Dialog>
  );
}
