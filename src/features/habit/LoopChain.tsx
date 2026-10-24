import { useRef, useState, type ReactNode } from 'react';
import { weekdayList } from '../../copy/format';
import { cueLead, lowerFirst } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { updateHabit } from '../../domain/commands';
import { anchorKindOf, anchorLabel, issuesFor } from '../../domain/anchors';
import { currentLevel } from '../../domain/schedule';
import type { AnchorIssue, FourLaws, Habit } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useData, useToday } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { attempt } from './actions';
import common from './habit.module.css';
import { InlineEditor } from './InlineEditor';
import styles from './LoopChain.module.css';
import { useReturnFocus } from './useReturnFocus';

const t = vi.habit.loop;

/** Vòng thói quen: cue, craving (the motive), response (the current level), reward. Missing parts get
 *  a "Thêm" text button that opens the field in place. Anchor issues (no cue on some days, a paused
 *  anchor habit, a different place) are named under the list. SPEC §4 T1b, architecture §7 anchors. */
export function LoopChain({ habit }: { habit: Habit }) {
  const data = useData();
  const { today } = useToday();
  const label = anchorLabel(data, habit.anchor, today);
  const lead = label ? lowerFirst(cueLead(anchorKindOf(data, habit.anchor), label)) : '';
  // The cue is when and where. What the user puts out to see ("Dễ thấy") is a setup instruction,
  // not a thing to splice after "thấy"; it has its own row in Bốn đòn bẩy.
  const cue = lead ? t.cueText(lead, habit.location) : t.cuePlaceOnly(habit.location);
  const issues = issuesFor(data, habit, today);

  // As in Bốn đòn bẩy: a refusal is said. (A prep left on a deleted entry is handled by updateHabit.)
  const saveLaws = (laws: FourLaws): boolean => {
    if (attempt(() => apply(updateHabit, { id: habit.id, patch: { laws } })) !== undefined) return true;
    showToast({ text: vi.habit.levers.saveFailed });
    return false;
  };

  return (
    <section className={common.section}>
      <h3 className={common.heading}>{t.heading}</h3>
      <dl className={styles.list}>
        <Item term={t.cue}>{cue}</Item>
        <EditableItem
          term={t.motive}
          value={habit.laws.motive}
          field={t.motiveField}
          placeholder={t.motivePlaceholder}
          onSave={(motive) => saveLaws({ ...habit.laws, motive })}
        />
        <Item term={t.action}>{lowerFirst(currentLevel(habit, today).text)}</Item>
        <EditableItem
          term={t.reward}
          value={habit.laws.satisfying?.reward}
          field={t.rewardField}
          placeholder={t.rewardPlaceholder}
          onSave={(reward) => saveLaws({ ...habit.laws, satisfying: { reward } })}
        />
      </dl>
      {issues.map((issue) => (
        <IssueLine key={issue.code} issue={issue} habit={habit} anchor={label} />
      ))}
    </section>
  );
}

function Item({ term, children }: { term: string; children: ReactNode }) {
  return (
    <div className={styles.item}>
      <dt className={styles.term}>{t.term(term)}</dt> <dd className={styles.value}>{children}</dd>
    </div>
  );
}

/** A part that may be empty: its value, or "Thêm" which opens the field in place. */
function EditableItem(props: {
  term: string;
  value: string | undefined;
  field: string;
  placeholder: string;
  onSave: (text: string) => boolean;
}) {
  const { term, value, field, placeholder, onSave } = props;
  const [editing, setEditing] = useState(false);
  const [text, setText] = useState('');
  const itemRef = useRef<HTMLDivElement>(null);
  // "Thêm" is gone once the part is filled, so focus lands on the part itself.
  useReturnFocus(editing, itemRef);

  const save = () => {
    const v = text.trim();
    if (v && !onSave(v)) return;
    setEditing(false);
  };

  return (
    <div ref={itemRef} tabIndex={-1} className={cx(styles.item, editing && styles.editing)}>
      <dt className={styles.term}>{t.term(term)}</dt>{' '}
      <dd className={styles.value}>
        {editing ? (
          <InlineEditor
            label={field}
            placeholder={placeholder}
            value={text}
            onChange={setText}
            onSave={save}
            onCancel={() => setEditing(false)}
          />
        ) : value ? (
          lowerFirst(value)
        ) : (
          <Button
            variant="text"
            className={styles.add}
            aria-label={t.addFor(lowerFirst(term))}
            onClick={() => {
              setText('');
              setEditing(true);
            }}
          >
            {t.add}
          </Button>
        )}
      </dd>
    </div>
  );
}

/** `anchor` is the anchor's label; anchorPaused only arises for a habit anchor, so it is that habit's level. */
function IssueLine({ issue, habit, anchor }: { issue: AnchorIssue; habit: Habit; anchor: string }) {
  switch (issue.code) {
    case 'frequencyGap':
      return <p className={common.meta}>{t.frequencyGap(weekdayList(issue.days))}</p>;
    case 'anchorPaused':
      return <p className={common.meta}>{t.anchorPaused(anchor)}</p>;
    case 'locationDiffers':
      return (
        <div>
          <p className={common.meta}>{t.locationDiffers(habit.location, issue.anchorLocation)}</p>
          <Button
            variant="text"
            onClick={() =>
              attempt(() => apply(updateHabit, { id: habit.id, patch: { location: issue.anchorLocation } }))
            }
          >
            {t.moveTo(issue.anchorLocation)}
          </Button>
        </div>
      );
  }
}
