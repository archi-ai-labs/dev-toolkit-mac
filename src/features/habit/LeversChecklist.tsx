import { useId, useMemo, useRef, useState, type ReactNode } from 'react';
import { lowerFirst } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { completeTask, uncompleteTask, updateHabit } from '../../domain/commands';
import { chainRoot } from '../../domain/anchors';
import type { FourLaws, Habit, Id, OneTimeTask, ScorecardEntry } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useData, useSortedEntries } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { attempt } from './actions';
import common from './habit.module.css';
import { prepEntryOf } from '../wizard/laws';
import { InlineEditor } from './InlineEditor';
import styles from './LeversChecklist.module.css';
import { useReturnFocus } from './useReturnFocus';

const t = vi.habit.levers;

type Lever = 'obvious' | 'attractive' | 'easy' | 'satisfying';
type Row = Lever | 'motive';

/** Replaces one lever (undefined removes it). A laws patch replaces habit.laws wholesale, and the
 *  existing task links stay on the lever so an edited cue renames its task instead of adding one. */
function withLever<K extends Lever>(laws: FourLaws, key: K, value: FourLaws[K] | undefined): FourLaws {
  const next: FourLaws = { ...laws };
  if (value === undefined) delete next[key];
  else next[key] = value;
  return next;
}

/** Mẹo cho dễ làm, a page of the habit sheet: the four laws and the motive, each edited in place with
 *  the Flow B fields, then "Chuẩn bị một lần": the one-time setup tasks, where ticking one says what it
 *  buys. An empty row shows its question instead of a bare "Thêm". SPEC §4 T1b. */
export function LeversChecklist({ habit }: { habit: Habit }) {
  const data = useData();
  const sorted = useSortedEntries();
  const [editing, setEditing] = useState<Row | null>(null);
  const done = () => setEditing(null);
  const { laws } = habit;

  // A recurring prep line hangs under an entry earlier in the day than the habit's cue.
  const prepEntries = useMemo(() => {
    const root = chainRoot(data, habit.anchor);
    return root ? sorted.filter((e) => e.order < root.order && e.role !== 'sleep') : [];
  }, [data, habit.anchor, sorted]);

  // A prep whose entry was deleted since is saved as a one-time task: the commands refuse a laws value
  // that points at a deleted entry. Any other refusal is said, so Lưu is never a dead button.
  const save = (next: FourLaws): boolean => {
    if (attempt(() => apply(updateHabit, { id: habit.id, patch: { laws: next } })) === undefined) {
      showToast({ text: t.saveFailed });
      return false;
    }
    setEditing(null);
    return true;
  };

  const prepEntry = prepEntryOf(data, laws);
  const attractive = laws.attractive;

  return (
    <>
      <section className={common.section} aria-label={vi.habit.sheet.pages.meo}>
        <dl className={styles.list}>
          <LeverRow
            label={t.obvious}
            prompt={t.prompts.obvious}
            value={laws.obvious?.cue}
            editing={editing === 'obvious'}
            onEdit={() => setEditing('obvious')}
            editor={
              <TextLeverEditor
                label={t.obviousField}
                placeholder={t.obviousPlaceholder}
                initial={laws.obvious?.cue}
                onCancel={done}
                onSave={(cue) =>
                  save(withLever(laws, 'obvious', cue ? { cue, ...(laws.obvious?.taskId ? { taskId: laws.obvious.taskId } : {}) } : undefined))
                }
              />
            }
          />
          <LeverRow
            label={t.attractive}
            prompt={t.prompts.attractive}
            value={attractive ? (attractive.kind === 'bundle' ? t.bundleValue(lowerFirst(attractive.wanted)) : attractive.text) : undefined}
            editing={editing === 'attractive'}
            onEdit={() => setEditing('attractive')}
            editor={<AttractiveEditor laws={laws} onCancel={done} onSave={save} />}
          />
          <LeverRow
            label={t.easy}
            prompt={t.prompts.easy}
            value={laws.easy?.prep}
            sub={prepEntry ? t.prepAfter(prepEntry.label) : undefined}
            editing={editing === 'easy'}
            onEdit={() => setEditing('easy')}
            editor={<EasyEditor laws={laws} entries={prepEntries} onCancel={done} onSave={save} />}
          />
          <LeverRow
            label={t.satisfying}
            prompt={t.prompts.satisfying}
            value={laws.satisfying?.reward}
            editing={editing === 'satisfying'}
            onEdit={() => setEditing('satisfying')}
            editor={
              <TextLeverEditor
                label={t.satisfyingField}
                placeholder={t.satisfyingPlaceholder}
                hint={t.satisfyingNote}
                initial={laws.satisfying?.reward}
                onCancel={done}
                onSave={(reward) => save(withLever(laws, 'satisfying', reward ? { reward } : undefined))}
              />
            }
          />
          <LeverRow
            label={t.motive}
            prompt={t.prompts.motive}
            value={laws.motive}
            editing={editing === 'motive'}
            onEdit={() => setEditing('motive')}
            editor={
              <TextLeverEditor
                label={t.motiveField}
                placeholder={t.motivePlaceholder}
                initial={laws.motive}
                onCancel={done}
                onSave={(motive) => {
                  const next: FourLaws = { ...laws };
                  if (motive) next.motive = motive;
                  else delete next.motive;
                  return save(next);
                }}
              />
            }
          />
        </dl>
      </section>
      {habit.tasks.length > 0 ? <Tasks habitId={habit.id} tasks={habit.tasks} /> : null}
    </>
  );
}

/** "Dễ thấy" over its value (or, while empty, its question in Chì), with Sửa or Thêm on the right. */
function LeverRow(props: {
  label: string;
  prompt: string;
  value: string | undefined;
  sub?: string;
  editing: boolean;
  onEdit: () => void;
  editor: ReactNode;
}) {
  const { label, prompt, value, sub, editing, onEdit, editor } = props;
  const rowRef = useRef<HTMLDivElement>(null);
  useReturnFocus(editing, rowRef);
  const name = lowerFirst(label);
  return (
    <div ref={rowRef} className={cx(styles.row, editing && styles.editing)}>
      <dt className={styles.label}>{label}</dt>
      <dd className={styles.value}>
        {editing ? (
          editor
        ) : (
          <>
            <span className={styles.text}>
              {value ? <span className={styles.main}>{value}</span> : <span className={styles.prompt}>{prompt}</span>}
              {sub ? <span className={common.meta}>{sub}</span> : null}
            </span>
            <Button variant="text" className={styles.edit} aria-label={value ? t.editFor(name) : t.addFor(name)} onClick={onEdit}>
              {value ? t.edit : t.add}
            </Button>
          </>
        )}
      </dd>
    </div>
  );
}

/** Dễ thấy and Thỏa mãn: one text field. An emptied field removes the lever. */
function TextLeverEditor(props: {
  label: string;
  placeholder: string;
  hint?: string;
  initial: string | undefined;
  onSave: (text: string | undefined) => boolean;
  onCancel: () => void;
}) {
  const [text, setText] = useState(props.initial ?? '');
  return (
    <InlineEditor
      label={props.label}
      placeholder={props.placeholder}
      hint={props.hint}
      value={text}
      onChange={setText}
      onCancel={props.onCancel}
      onSave={() => props.onSave(text.trim() || undefined)}
    />
  );
}

/** Hấp dẫn: a bundle ("Sau đó được: …") or, through the link, a reframe ("Tôi được … vì …"). */
function AttractiveEditor({ laws, onSave, onCancel }: { laws: FourLaws; onSave: (l: FourLaws) => boolean; onCancel: () => void }) {
  const a = laws.attractive;
  const [mode, setMode] = useState<'bundle' | 'reframe'>(a?.kind ?? 'bundle');
  const [wanted, setWanted] = useState(a?.kind === 'bundle' ? a.wanted : '');
  const [reframe, setReframe] = useState(a?.kind === 'reframe' ? a.text : '');
  const bundle = mode === 'bundle';

  const submit = () => {
    const text = (bundle ? wanted : reframe).trim();
    const value: FourLaws['attractive'] = !text ? undefined : bundle ? { kind: 'bundle', wanted: text } : { kind: 'reframe', text };
    onSave(withLever(laws, 'attractive', value));
  };

  return (
    <InlineEditor
      // A new field for each mode, so focus moves into it when the link switches.
      key={mode}
      label={bundle ? t.attractiveField : t.reframeField}
      placeholder={bundle ? t.attractivePlaceholder : t.reframePlaceholder}
      value={bundle ? wanted : reframe}
      onChange={bundle ? setWanted : setReframe}
      onCancel={onCancel}
      onSave={submit}
    >
      <Button variant="text" onClick={() => setMode(bundle ? 'reframe' : 'bundle')}>
        {bundle ? t.reframeLink : t.bundleLink}
      </Button>
    </InlineEditor>
  );
}

/** Dễ làm: the prep, and optionally an earlier entry to do it after (a recurring prep line instead of
 *  a one-time task). */
function EasyEditor(props: {
  laws: FourLaws;
  entries: readonly ScorecardEntry[];
  onSave: (l: FourLaws) => boolean;
  onCancel: () => void;
}) {
  const { laws, entries, onSave, onCancel } = props;
  const selectId = useId();
  const [prep, setPrep] = useState(laws.easy?.prep ?? '');
  const current = laws.easy?.attachToEntryId;
  const [after, setAfter] = useState<Id | ''>(current && entries.some((e) => e.id === current) ? current : '');

  const submit = () => {
    const text = prep.trim();
    const taskId = laws.easy?.taskId;
    const value: FourLaws['easy'] = text
      ? { prep: text, ...(after ? { attachToEntryId: after } : {}), ...(taskId ? { taskId } : {}) }
      : undefined;
    onSave(withLever(laws, 'easy', value));
  };

  return (
    <InlineEditor
      label={t.easyField}
      placeholder={t.easyPlaceholder}
      value={prep}
      onChange={setPrep}
      onCancel={onCancel}
      onSave={submit}
    >
      {entries.length > 0 ? (
        <div className={styles.selectField}>
          <label htmlFor={selectId} className={styles.selectLabel}>
            {t.prepEntryField}
          </label>
          <select id={selectId} className={common.select} value={after} onChange={(e) => setAfter(e.currentTarget.value)}>
            <option value="">{t.prepEntryNone}</option>
            {entries.map((e) => (
              <option key={e.id} value={e.id}>
                {e.label}
              </option>
            ))}
          </select>
        </div>
      ) : null}
    </InlineEditor>
  );
}

function Tasks({ habitId, tasks }: { habitId: Id; tasks: readonly OneTimeTask[] }) {
  const toggle = (task: OneTimeTask, checked: boolean) => {
    if (!checked) {
      attempt(() => apply(uncompleteTask, { habitId, taskId: task.id }));
      return;
    }
    if (attempt(() => apply(completeTask, { habitId, taskId: task.id })) === undefined) return;
    showToast({ text: t.taskDone });
  };

  return (
    <section className={common.section}>
      <h3 className={common.heading}>{t.tasksHeading}</h3>
      <ul className={styles.tasks}>
        {tasks.map((task) => (
          <li key={task.id}>
            <label className={styles.task}>
              <input
                type="checkbox"
                className={styles.checkbox}
                checked={task.doneAt !== undefined}
                onChange={(e) => toggle(task, e.currentTarget.checked)}
              />
              <span>{task.text}</span>
            </label>
          </li>
        ))}
      </ul>
    </section>
  );
}
