import { useEffect, useState } from 'react';
import { basePath, paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { editCurrentLevel, updateHabit, type HabitPatch } from '../../domain/commands';
import { anchorEnd, chainRoot } from '../../domain/anchors';
import { own } from '../../domain/records';
import type { Command, FourLaws, Habit, Id, Identity, Minute } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useActiveIdentities, useData, useHabit } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { Field, TextInput, TimeInput } from '../../ui/Field';
import { Screen, SectionHeading, StepHeader } from '../../ui/Layout';
import { LeversFields } from '../wizard/LeversFields';
import { attempt } from './actions';
import styles from './HabitEdit.module.css';

const t = vi.habit.edit;

/** Every T1c field in one revision: updateHabit for the habit's own fields, then editCurrentLevel for
 *  the two-minute text (which renames the current level rather than starting a new one). Either both
 *  land or neither does. */
const saveHabitEdit: Command<{ id: Id; patch: HabitPatch; levelText?: string }> = (data, input, ctx) => {
  let next = Object.keys(input.patch).length > 0 ? updateHabit(data, { id: input.id, patch: input.patch }, ctx) : data;
  if (input.levelText !== undefined) next = editCurrentLevel(next, { id: input.id, text: input.levelText }, ctx);
  return next;
};

/** T1c Edit habit (#/habit/:id/edit), full screen. SPEC §4 T1c. */
export function HabitEdit({ id }: { id: string }) {
  const { go } = useNav();
  const habit = useHabit(id);
  // Unknown or retired at open -> '/'. Checked once, so saving cannot trigger a second navigation.
  const [missingAtOpen] = useState(() => habit === undefined || habit.lifecycle === 'retired');
  useEffect(() => {
    if (missingAtOpen) go(basePath(), { replace: true });
  }, [missingAtOpen, go]);

  if (!habit || missingAtOpen) return null;
  return <EditForm key={habit.id} habit={habit} />;
}

interface FormState {
  identityId: Id;
  behavior: string;
  twoMinute: string;
  location: string;
  /** undefined = follow the anchor ("Theo việc gắn vào"). */
  timeMin: Minute | undefined;
  laws: FourLaws;
}

const levelTextOf = (h: Habit): string => h.levels.at(-1)?.text ?? '';

function EditForm({ habit }: { habit: Habit }) {
  const { back } = useNav();
  const data = useData();
  const identities = useActiveIdentities();
  const [form, setForm] = useState<FormState>(() => ({
    identityId: habit.identityId,
    behavior: habit.behavior,
    twoMinute: levelTextOf(habit),
    location: habit.location,
    timeMin: habit.timeMin,
    laws: habit.laws,
  }));
  const set = <K extends keyof FormState>(key: K, value: FormState[K]) => setForm((f) => ({ ...f, [key]: value }));

  const inherited = anchorEnd(data, habit.anchor);
  const statement = own(data.identities, form.identityId)?.statement;
  const anchorEntryId = chainRoot(data, habit.anchor)?.id;
  const missing = !form.behavior.trim()
    ? t.missingBehavior
    : !form.twoMinute.trim()
      ? t.missingTwoMinute
      : !form.location.trim()
        ? t.missingLocation
        : null;

  const leave = () => back(paths.habit(habit.id));

  const save = () => {
    const patch = changedFields(habit, form);
    const levelText = form.twoMinute.trim() !== levelTextOf(habit) ? form.twoMinute.trim() : undefined;
    if (Object.keys(patch).length > 0 || levelText !== undefined) {
      const saved = attempt(() => apply(saveHabitEdit, { id: habit.id, patch, ...(levelText === undefined ? {} : { levelText }) }));
      if (saved === undefined) {
        // The habit changed meanwhile (another tab); the form stays, and Lưu says it did not save.
        showToast({ text: vi.habit.levers.saveFailed, tone: 'error' });
        return;
      }
    }
    leave();
  };

  // The habit's own identity stays listed even if it is not among the active ones.
  const current = own(data.identities, habit.identityId);
  const options: Identity[] =
    current && !identities.some((i) => i.id === current.id) ? [...identities, current] : identities;

  return (
    <Screen
      title={t.title}
      focusTitle
      header={<StepHeader onBack={leave} />}
      footer={
        <>
          <Button missing={missing} onClick={save}>
            {vi.common.save}
          </Button>
          <Button variant="text" onClick={leave}>
            {vi.common.cancel}
          </Button>
        </>
      }
    >
      <div className={styles.fields}>
        {options.length > 1 ? (
          <fieldset className={styles.radios}>
            <legend className={styles.legend}>
              {t.identity}
            </legend>
            {options.map((i) => (
              <label key={i.id} className={styles.radio}>
                <input
                  type="radio"
                  name="identity"
                  value={i.id}
                  checked={form.identityId === i.id}
                  onChange={() => set('identityId', i.id)}
                />
                <span>{t.identityOption(i.statement)}</span>
              </label>
            ))}
          </fieldset>
        ) : null}

        <Field label={t.behavior}>
          {(c) => <TextInput {...c} value={form.behavior} onChange={(e) => set('behavior', e.currentTarget.value)} />}
        </Field>

        <Field label={t.twoMinute}>
          {(c) => <TextInput {...c} value={form.twoMinute} onChange={(e) => set('twoMinute', e.currentTarget.value)} />}
        </Field>

        <Field label={t.location}>
          {(c) => <TextInput {...c} value={form.location} onChange={(e) => set('location', e.currentTarget.value)} />}
        </Field>

        <Field label={t.time}>
          {(c) => (
            <div className={styles.timeRow}>
              <TimeInput
                id={c.id}
                aria-describedby={c['aria-describedby']}
                value={form.timeMin ?? inherited}
                onChange={(v) => set('timeMin', v)}
              />
              {form.timeMin !== undefined ? (
                <Button variant="text" onClick={() => set('timeMin', undefined)}>
                  {t.timeReset}
                </Button>
              ) : null}
            </div>
          )}
        </Field>
      </div>

      <SectionHeading>{t.levers}</SectionHeading>
      <LeversFields
        value={form.laws}
        onChange={(laws) => set('laws', laws)}
        anchorEntryId={anchorEntryId}
        statement={statement}
      />
    </Screen>
  );
}

/** Only what the user changed goes into the patch, so an untouched form saves nothing. */
function changedFields(habit: Habit, form: FormState): HabitPatch {
  const patch: HabitPatch = {};
  if (form.identityId !== habit.identityId) patch.identityId = form.identityId;
  if (form.behavior.trim() !== habit.behavior) patch.behavior = form.behavior.trim();
  if (form.location.trim() !== habit.location) patch.location = form.location.trim();
  if (form.timeMin !== habit.timeMin) patch.timeMin = form.timeMin;
  if (form.laws !== habit.laws) patch.laws = form.laws;
  return patch;
}
