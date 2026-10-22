import { useEffect, useId, useMemo, useRef, useState, type ReactNode } from 'react';
import { formatMin } from '../../copy/format';
import { vi } from '../../copy/vi';
import { rewardMayConflict } from '../../domain/text';
import type { FourLaws, Id } from '../../domain/types';
import { useSortedEntries } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { TextInput } from '../../ui/Field';
import { withoutStalePrep } from './laws';
import styles from './LeversFields.module.css';

/** The five optional fields of "Làm cho dễ thành công": Dễ thấy, Hấp dẫn (bundle or reframe), Dễ làm (+ optional
 *  "Làm việc chuẩn bị này sau" entry select), Thỏa mãn, Mong muốn. SPEC §4 W-review. Used by the wizard review
 *  step and by HabitEdit. Emits the whole FourLaws object; an emptied field removes that lever. */
export interface LeversFieldsProps {
  value: FourLaws;
  onChange: (laws: FourLaws) => void;
  /** Entries before this id (in day order) are offered for attachToEntryId. */
  anchorEntryId?: Id;
  /** Identity statement, for the reward-conflict hint. */
  statement?: string;
}

type AttractiveMode = 'bundle' | 'reframe';

// Texts are emitted as typed (trailing spaces included, or the next word could not be typed);
// commands trim them on save. Only a blank field removes its lever.
const blank = (s: string) => s.trim() === '';

export function LeversFields({ value, onChange, anchorEntryId, statement }: LeversFieldsProps) {
  const t = vi.wizard.levers;
  const ids = useId();
  const entries = useSortedEntries();
  const rewardRef = useRef<HTMLInputElement>(null);
  const bundleRef = useRef<HTMLInputElement>(null);
  const reframeRef = useRef<HTMLInputElement>(null);

  // A prep attached to an entry deleted since (the draft waited, or the habit's entry went) is not
  // offered and not kept: the next change drops it, so the prep becomes a one-time task.
  const isLive = (id: Id) => entries.some((e) => e.id === id);
  const attached = value.easy?.attachToEntryId;
  const liveAttached = attached && isLive(attached) ? attached : undefined;

  const emit = (patch: Partial<FourLaws>) => {
    const next: FourLaws = withoutStalePrep({ ...value, ...patch }, isLive);
    for (const k of Object.keys(patch) as (keyof FourLaws)[]) if (patch[k] === undefined) delete next[k];
    onChange(next);
  };

  // ----- Hấp dẫn: one of two forms; the other form's text is kept while switching back and forth.
  const kind = value.attractive?.kind;
  const [mode, setMode] = useState<AttractiveMode>(kind ?? 'bundle');
  if (kind && kind !== mode) setMode(kind);
  const otherText = useRef<Record<AttractiveMode, string>>({ bundle: '', reframe: '' });
  const attractive = value.attractive;
  const attractiveText = attractive ? (attractive.kind === 'bundle' ? attractive.wanted : attractive.text) : '';
  const focusMode = useRef<AttractiveMode | null>(null);
  useEffect(() => {
    if (focusMode.current !== mode) return;
    focusMode.current = null;
    (mode === 'bundle' ? bundleRef : reframeRef).current?.focus();
  }, [mode]);

  const setAttractive = (m: AttractiveMode, text: string) => {
    if (blank(text)) emit({ attractive: undefined });
    else emit({ attractive: m === 'bundle' ? { kind: 'bundle', wanted: text } : { kind: 'reframe', text } });
  };

  const switchTo = (m: AttractiveMode) => {
    otherText.current[mode] = attractiveText;
    focusMode.current = m;
    setMode(m);
    setAttractive(m, otherText.current[m]);
  };

  // ----- Dễ làm: entries earlier than the anchor can carry the prep as a daily line.
  const prepOptions = useMemo(() => {
    const i = entries.findIndex((e) => e.id === anchorEntryId);
    const earlier = i > 0 ? entries.slice(0, i) : [];
    // An entry attached before a re-anchor stays listed, so the select shows what is saved. Only
    // entries still in the day are listed at all (`entries` holds no archived one).
    const extra =
      liveAttached && !earlier.some((e) => e.id === liveAttached) ? entries.filter((e) => e.id === liveAttached) : [];
    return [...earlier, ...extra];
  }, [entries, anchorEntryId, liveAttached]);

  const setPrep = (prep: string, attachToEntryId: Id | undefined) => {
    if (blank(prep)) {
      emit({ easy: undefined });
      return;
    }
    const taskId = value.easy?.taskId;
    emit({ easy: { prep, ...(attachToEntryId ? { attachToEntryId } : {}), ...(taskId ? { taskId } : {}) } });
  };
  const prep = value.easy?.prep ?? '';

  // ----- Thỏa mãn: the reward-conflict question is asked once, about a reward typed here. A reward
  // that was already saved when the fields opened has been seen before.
  const reward = value.satisfying?.reward ?? '';
  const [conflictAnswered, setConflictAnswered] = useState(() => !blank(reward));
  const [conflictOpen, setConflictOpen] = useState(false);
  const conflict =
    conflictOpen && !conflictAnswered && !!statement && !blank(reward) && rewardMayConflict(reward, statement);
  // Either answer removes the question and its buttons, so focus goes back to the reward it was about.
  const answerConflict = (change: boolean) => {
    setConflictAnswered(true);
    setConflictOpen(false);
    rewardRef.current?.focus();
    if (change) rewardRef.current?.select();
  };

  const obviousTaskId = value.obvious?.taskId;

  return (
    <div className={styles.fields}>
      <Lever id={`${ids}-obvious`} name={t.obvious.name} prompt={t.obvious.prompt}>
        {(a) => (
          <TextInput
            {...a}
            placeholder={t.obvious.placeholder}
            value={value.obvious?.cue ?? ''}
            autoComplete="off"
            onChange={(e) => {
              const cue = e.target.value;
              emit({ obvious: blank(cue) ? undefined : { cue, ...(obviousTaskId ? { taskId: obviousTaskId } : {}) } });
            }}
          />
        )}
      </Lever>

      {mode === 'bundle' ? (
        <Lever
          id={`${ids}-bundle`}
          name={t.attractive.name}
          prompt={t.attractive.prompt}
          after={
            <Button variant="text" onClick={() => switchTo('reframe')}>
              {t.attractive.toReframe}
            </Button>
          }
        >
          {(a) => (
            <TextInput
              {...a}
              ref={bundleRef}
              placeholder={t.attractive.placeholder}
              value={attractiveText}
              autoComplete="off"
              onChange={(e) => setAttractive('bundle', e.target.value)}
            />
          )}
        </Lever>
      ) : (
        <Lever
          id={`${ids}-reframe`}
          name={t.attractive.name}
          prompt={t.attractive.reframePrompt}
          after={
            <Button variant="text" onClick={() => switchTo('bundle')}>
              {t.attractive.toBundle}
            </Button>
          }
        >
          {(a) => (
            <TextInput
              {...a}
              ref={reframeRef}
              placeholder={t.attractive.reframePlaceholder}
              value={attractiveText}
              autoComplete="off"
              onChange={(e) => setAttractive('reframe', e.target.value)}
            />
          )}
        </Lever>
      )}

      <Lever
        id={`${ids}-easy`}
        name={t.easy.name}
        prompt={t.easy.prompt}
        after={
          !blank(prep) && prepOptions.length > 0 ? (
            <div className={styles.attach}>
              <label htmlFor={`${ids}-attach`} className={styles.attachLabel}>
                {t.easy.attachLabel}
              </label>
              <select
                id={`${ids}-attach`}
                className={styles.select}
                value={liveAttached ?? ''}
                onChange={(e) => setPrep(prep, e.target.value || undefined)}
              >
                <option value="">{t.easy.attachNone}</option>
                {prepOptions.map((e) => (
                  <option key={e.id} value={e.id}>
                    {t.easy.entryOption(e.label, e.timeMin === undefined ? undefined : formatMin(e.timeMin))}
                  </option>
                ))}
              </select>
            </div>
          ) : null
        }
      >
        {(a) => (
          <TextInput
            {...a}
            placeholder={t.easy.placeholder}
            value={prep}
            autoComplete="off"
            onChange={(e) => setPrep(e.target.value, liveAttached)}
          />
        )}
      </Lever>

      <Lever
        id={`${ids}-satisfying`}
        name={t.satisfying.name}
        prompt={t.satisfying.prompt}
        note={t.satisfying.note}
        after={
          // Always mounted, so the question is announced when it appears.
          <div aria-live="polite" className={conflict ? styles.conflict : undefined}>
            {conflict && statement && (
              <>
                <p className={styles.conflictText}>{t.rewardConflict(statement)}</p>
                <div className={styles.conflictActions}>
                  <Button variant="text" onClick={() => answerConflict(true)}>
                    {t.changeReward}
                  </Button>
                  <Button variant="text" onClick={() => answerConflict(false)}>
                    {t.keepReward}
                  </Button>
                </div>
              </>
            )}
          </div>
        }
      >
        {(a) => (
          <TextInput
            {...a}
            ref={rewardRef}
            placeholder={t.satisfying.placeholder}
            value={reward}
            autoComplete="off"
            onChange={(e) => {
              const text = e.target.value;
              // Asked when the field is left, not while a word is half typed.
              setConflictOpen(false);
              emit({ satisfying: blank(text) ? undefined : { reward: text } });
            }}
            onBlur={() => setConflictOpen(true)}
          />
        )}
      </Lever>

      <Lever id={`${ids}-motive`} name={t.motive.name} prompt={t.motive.prompt}>
        {(a) => (
          <TextInput
            {...a}
            placeholder={t.motive.placeholder}
            value={value.motive ?? ''}
            autoComplete="off"
            onChange={(e) => {
              const motive = e.target.value;
              emit({ motive: blank(motive) ? undefined : motive });
            }}
          />
        )}
      </Lever>
    </div>
  );
}

/** One lever: its name is the field's label, the question describes it, an optional fixed note
 *  follows the input, and `after` holds the field's own extra control. */
function Lever(props: {
  id: string;
  name: string;
  prompt: string;
  note?: string;
  after?: ReactNode;
  children: (attrs: { id: string; 'aria-describedby': string }) => ReactNode;
}) {
  const promptId = `${props.id}-prompt`;
  const noteId = `${props.id}-note`;
  return (
    <div className={styles.lever}>
      <label htmlFor={props.id} className={styles.name}>
        {props.name}
      </label>
      <p id={promptId} className={styles.prompt}>
        {props.prompt}
      </p>
      {props.children({ id: props.id, 'aria-describedby': props.note ? `${promptId} ${noteId}` : promptId })}
      {props.note && (
        <p id={noteId} className={styles.note}>
          {props.note}
        </p>
      )}
      {props.after}
    </div>
  );
}
