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
import { Icon, type IconName } from '../../ui/Icon';
import { prepEntryOf } from '../wizard/laws';
import { attempt } from './actions';
import common from './habit.module.css';
import { InlineEditor } from './InlineEditor';
import { TIP_COUNT, tipsInUse } from './tips';
import styles from './LeversChecklist.module.css';
import { useReturnFocus } from './useReturnFocus';

const t = vi.habit.levers;

type Lever = 'obvious' | 'attractive' | 'easy' | 'satisfying';
type Tip = Lever | 'motive';
const ICONS: Record<Tip, IconName> = { obvious: 'eye', attractive: 'heart', easy: 'bolt', satisfying: 'gift', motive: 'target' };

/** Replaces one lever (undefined removes it). A laws patch replaces habit.laws wholesale, and the
 *  existing task links stay on the lever so an edited cue renames its task instead of adding one. */
function withLever<K extends Lever>(laws: FourLaws, key: K, value: FourLaws[K] | undefined): FourLaws {
  const next: FourLaws = { ...laws };
  if (value === undefined) delete next[key];
  else next[key] = value;
  return next;
}

/** Mẹo cho dễ làm, a page of the habit sheet (SPEC §4 T1b): a five-step bar of the tips in use, then
 *  one card per tip (the motive first). A card in use is filled with a violet check; an unused one is
 *  dashed with a yellow dot. Each card edits in place with quick suggestions, opens "Vì sao?" (the
 *  study behind it), and holds its own one-time setup tasks, ticked without a toast. */
export function LeversChecklist({ habit }: { habit: Habit }) {
  const data = useData();
  const sorted = useSortedEntries();
  const [editing, setEditing] = useState<Tip | null>(null);
  const done = () => setEditing(null);
  const { laws } = habit;
  const used = tipsInUse(laws);

  // A recurring prep line hangs under an entry earlier in the day than the habit's cue.
  const prepEntries = useMemo(() => {
    const root = chainRoot(data, habit.anchor);
    return root ? sorted.filter((e) => e.order < root.order && e.role !== 'sleep') : [];
  }, [data, habit.anchor, sorted]);

  // A prep whose entry was deleted since is saved as a one-time task: the commands refuse a laws value
  // that points at a deleted entry. Any other refusal is said, so Lưu is never a dead button.
  const save = (next: FourLaws): boolean => {
    if (attempt(() => apply(updateHabit, { id: habit.id, patch: { laws: next } })) === undefined) {
      showToast({ text: t.saveFailed, tone: 'error' });
      return false;
    }
    setEditing(null);
    return true;
  };

  const prepEntry = prepEntryOf(data, laws);
  const attractive = laws.attractive;
  const card = (tip: Tip, value: string | undefined, editor: ReactNode, sub?: string) => (
    <TipCard
      key={tip}
      tip={tip}
      value={value}
      sub={sub}
      tasks={habit.tasks.filter((task) => task.lever === tip)}
      habitId={habit.id}
      editing={editing === tip}
      onEdit={() => setEditing(tip)}
      editor={editor}
    />
  );

  return (
    <div className={styles.tips}>
      <div className={styles.progress}>
        <div className={styles.bar} aria-hidden="true">
          {Array.from({ length: TIP_COUNT }, (_, i) => (
            <span key={i} className={cx(styles.segment, i < used && styles.segmentOn)} />
          ))}
        </div>
        <p className={common.meta}>{t.progress(used)}</p>
      </div>
      {card(
        'motive',
        laws.motive,
        <TextLeverEditor
          label={t.motiveField}
          placeholder={t.motivePlaceholder}
          suggestions={t.suggestions.motive}
          initial={laws.motive}
          onCancel={done}
          onSave={(motive) => {
            const next: FourLaws = { ...laws };
            if (motive) next.motive = motive;
            else delete next.motive;
            return save(next);
          }}
        />,
      )}
      {card(
        'obvious',
        laws.obvious?.cue,
        <TextLeverEditor
          label={t.obviousField}
          placeholder={t.obviousPlaceholder}
          suggestions={t.suggestions.obvious}
          initial={laws.obvious?.cue}
          onCancel={done}
          onSave={(cue) =>
            save(withLever(laws, 'obvious', cue ? { cue, ...(laws.obvious?.taskId ? { taskId: laws.obvious.taskId } : {}) } : undefined))
          }
        />,
      )}
      {card(
        'attractive',
        attractive ? (attractive.kind === 'bundle' ? t.bundleValue(lowerFirst(attractive.wanted)) : attractive.text) : undefined,
        <AttractiveEditor laws={laws} onCancel={done} onSave={save} />,
      )}
      {card(
        'easy',
        laws.easy?.prep,
        <EasyEditor laws={laws} entries={prepEntries} onCancel={done} onSave={save} />,
        prepEntry ? t.prepAfter(prepEntry.label) : undefined,
      )}
      {card(
        'satisfying',
        laws.satisfying?.reward,
        <TextLeverEditor
          label={t.satisfyingField}
          placeholder={t.satisfyingPlaceholder}
          hint={t.satisfyingNote}
          suggestions={t.suggestions.satisfying}
          initial={laws.satisfying?.reward}
          onCancel={done}
          onSave={(reward) => save(withLever(laws, 'satisfying', reward ? { reward } : undefined))}
        />,
      )}
    </div>
  );
}

/** One tip: icon, name over why it helps, the value or "Thêm mẹo", "Vì sao?", and its setup tasks. */
function TipCard(props: {
  tip: Tip;
  value: string | undefined;
  sub?: string;
  tasks: readonly OneTimeTask[];
  habitId: Id;
  editing: boolean;
  onEdit: () => void;
  editor: ReactNode;
}) {
  const { tip, value, sub, tasks, habitId, editing, onEdit, editor } = props;
  const nameId = useId();
  const factId = useId();
  const [showFact, setShowFact] = useState(false);
  const cardRef = useRef<HTMLElement>(null);
  // Sửa or Thêm mẹo, the card's first button, takes focus back when the editor closes.
  useReturnFocus(editing, cardRef);
  const name = t[tip];
  const label = lowerFirst(name);
  const used = value !== undefined;
  const fact = tip === 'motive' ? undefined : vi.about.facts[tip];

  let action: ReactNode;
  if (used) {
    action = (
      <Button variant="text" aria-label={t.editFor(label)} onClick={onEdit}>
        {t.edit}
      </Button>
    );
  } else {
    action = (
      <Button variant="text" aria-label={tip === 'motive' ? undefined : t.addFor(label)} onClick={onEdit}>
        <Icon name="plus" size={18} />
        {tip === 'motive' ? t.addMotive : t.addTip}
      </Button>
    );
  }

  return (
    <section
      ref={cardRef}
      className={cx(styles.card, used ? styles.used : styles.unused, tip === 'motive' && styles.motive)}
      aria-labelledby={nameId}
    >
      <div className={styles.head}>
        <span className={styles.icon}>
          <Icon name={ICONS[tip]} size={18} />
        </span>
        <span className={styles.names}>
          <h3 id={nameId} className={styles.name}>
            {name}
          </h3>
          <span className={styles.why}>{t.why[tip]}</span>
        </span>
        {used ? (
          <span className={styles.check}>
            <Icon name="check" size={18} />
          </span>
        ) : (
          <span className={styles.dot} />
        )}
        <span className="visually-hidden">{used ? t.used : t.unused}</span>
      </div>
      {editing ? (
        editor
      ) : (
        <>
          {used ? <p className={styles.value}>{value}</p> : null}
          {used && sub ? <p className={common.meta}>{sub}</p> : null}
          <div className={styles.actions}>
            {action}
            {fact ? (
              <Button
                variant="text"
                className={styles.whyButton}
                aria-expanded={showFact}
                aria-controls={factId}
                aria-describedby={nameId}
                onClick={() => setShowFact((s) => !s)}
              >
                <Icon name="info" size={16} />
                {t.whyButton}
              </Button>
            ) : null}
          </div>
          {fact ? (
            <div id={factId} hidden={!showFact} className={styles.fact}>
              {'number' in fact ? <p className={styles.factNumber}>{fact.number}</p> : null}
              <p className={styles.factText}>{fact.text}</p>
              <p className={styles.factSource}>{fact.source}</p>
            </div>
          ) : null}
        </>
      )}
      {tasks.length > 0 ? <Tasks habitId={habitId} tasks={tasks} /> : null}
    </section>
  );
}

/** "Chọn nhanh": a tap puts the words in the field, to keep or change before Lưu. */
function Suggestions({ items, onPick }: { items: readonly string[]; onPick: (text: string) => void }) {
  const labelId = useId();
  return (
    <div className={styles.suggest}>
      <p id={labelId} className={common.meta}>
        {t.suggest}
      </p>
      <div role="group" aria-labelledby={labelId} className={styles.suggestChips}>
        {items.map((s) => (
          <button key={s} type="button" className={styles.suggestChip} onClick={() => onPick(s)}>
            {s}
          </button>
        ))}
      </div>
    </div>
  );
}

/** Dễ thấy, Thỏa mãn and the motive: one text field. An emptied field removes the tip. */
function TextLeverEditor(props: {
  label: string;
  placeholder: string;
  hint?: string;
  suggestions: readonly string[];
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
    >
      <Suggestions items={props.suggestions} onPick={setText} />
    </InlineEditor>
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
      {bundle ? <Suggestions items={t.suggestions.attractive} onPick={setWanted} /> : null}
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
      <Suggestions items={t.suggestions.easy} onPick={setPrep} />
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

/** The card's one-time setup tasks. Ticking one strikes it through and says what it buys right under
 *  it (a live line), where a toast would have covered the card. */
function Tasks({ habitId, tasks }: { habitId: Id; tasks: readonly OneTimeTask[] }) {
  const [justDone, setJustDone] = useState<Id | null>(null);
  const toggle = (task: OneTimeTask, checked: boolean) => {
    if (!checked) {
      if (attempt(() => apply(uncompleteTask, { habitId, taskId: task.id })) !== undefined && justDone === task.id) setJustDone(null);
      return;
    }
    if (attempt(() => apply(completeTask, { habitId, taskId: task.id })) === undefined) return;
    setJustDone(task.id);
  };

  return (
    <ul className={styles.tasks}>
      {tasks.map((task) => {
        const ticked = task.doneAt !== undefined;
        return (
          <li key={task.id}>
            <label className={cx(styles.task, ticked && styles.taskTicked)}>
              <input
                type="checkbox"
                className={styles.checkbox}
                checked={ticked}
                onChange={(e) => toggle(task, e.currentTarget.checked)}
              />
              <span className={styles.taskText}>{t.taskLabel(task.text)}</span>
            </label>
            <p role="status" className={styles.taskNote}>
              {ticked && justDone === task.id ? t.taskDone : null}
            </p>
          </li>
        );
      })}
    </ul>
  );
}
