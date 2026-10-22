import { useEffect, useId, useRef, useState } from 'react';
import { depthNow, navState, paths, useNav } from '../../app/routes';
import { slipNotesLine } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { completePlanTask, recordPlanReview, uncompletePlanTask } from '../../domain/breakCommands';
import { afterReview, avoidedBetween, isLive, reviewDue, usedLevers } from '../../domain/breakPlan';
import type { BreakLever, PlanReview, PlanTask } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useData, usePlan, useToday } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { Screen, SectionHeading, StepHeader } from '../../ui/Layout';
import { attempt } from '../habit/actions';
import styles from './sheet.module.css';
import { useStartReplacement } from './start';

const rf = vi.breakPlan.reflect;
const LEVERS: readonly BreakLever[] = ['hide', 'attract', 'block', 'contract'];
type Helped = BreakLever | 'unsure';
type CueAnswer = NonNullable<PlanReview['cue']>;
const HELPED: readonly Helped[] = [...LEVERS, 'unsure'];
const CUE_ANSWERS: readonly CueAnswer[] = ['present', 'less', 'gone'];

/** The answers this screen wrote into its history entry before handing off to the habit wizard, so a
 *  return from the wizard finds them again. Anything else there reads as no answer. */
function savedAnswers(): { helped: Helped | undefined; cue: CueAnswer | undefined } {
  const saved: unknown = navState().reflectAnswers;
  const answers = (saved && typeof saved === 'object' ? saved : {}) as Record<string, unknown>;
  return { helped: HELPED.find((v) => v === answers.helped), cue: CUE_ANSWERS.find((v) => v === answers.cue) };
}

/** B3 Nhìn lại (#/break/:id/reflect), full screen. SPEC §13.4 B3: the count since the start or the last
 *  review, live task checkboxes, which lever helped (only the levers the plan uses, plus Chưa rõ),
 *  whether the cue is still there, and the four levers to adjust. Every answer is optional.
 *
 *  Guard, checked once on mount: an unknown plan -> '/'; a plan that is not active or not due ->
 *  /break/:id (replace). Every way out sets `leaving`, so recording the review (which moves reviewOn)
 *  can neither redirect nor run twice. */
export function PlanReflect({ id }: { id: string }) {
  const { go, back, unwind } = useNav();
  const data = useData();
  const { today } = useToday();
  const plan = usePlan(id);
  const entry = plan ? data.entries[plan.entryId] : undefined;
  const startReplacement = useStartReplacement();
  const helpedName = useId();
  const cueName = useId();
  const leaving = useRef(false);
  const [helped, setHelped] = useState(() => savedAnswers().helped);
  const [cue, setCue] = useState(() => savedAnswers().cue);

  const [redirect] = useState<string | null>(() => {
    if (!plan || !entry) return paths.today;
    return isLive(plan) && reviewDue(plan, today) ? null : paths.breakPlan(id);
  });
  // What the screen is about is fixed when it opens: recording the review on the way out must not
  // flip the title or the count under the user's finger. Counts and notes start after the last review
  // (afterReview), so what was logged later on that review's day is not lost between two reviews.
  const [since] = useState(() => ({ first: (plan?.reviews.length ?? 0) === 0, review: plan?.reviews.at(-1) }));
  useEffect(() => {
    if (redirect !== null) go(redirect, { replace: true });
  }, [redirect, go]);

  if (redirect !== null || !plan || !entry) return null;

  const tasks: PlanTask[] = [...plan.invisible, ...plan.difficult];
  const levers = usedLevers(plan);
  const fresh = afterReview(since.review);
  const notes = slipNotesLine(
    plan.events.filter((e) => e.type === 'slip' && e.date <= today && fresh(e)).map((e) => e.cueNote ?? ''),
  );
  const replacement = plan.replacementHabitId ? data.habits[plan.replacementHabitId] : undefined;
  const hasReplacement = replacement !== undefined && replacement.lifecycle !== 'retired';
  const avoided = avoidedBetween(plan, since.review, today);

  const record = (): boolean =>
    attempt(() =>
      apply(recordPlanReview, {
        planId: plan.id,
        ...(helped !== undefined && (helped === 'unsure' || levers.includes(helped)) ? { helped } : {}),
        ...(cue !== undefined ? { cue } : {}),
      }),
    ) !== undefined;

  const toggle = (task: PlanTask, checked: boolean) => {
    if (!checked) {
      attempt(() => apply(uncompletePlanTask, { planId: plan.id, taskId: task.id }));
      return;
    }
    if (attempt(() => apply(completePlanTask, { planId: plan.id, taskId: task.id })) === undefined) return;
    showToast({ text: vi.breakPlan.row.taskDone(entry.label) });
  };

  const keep = () => {
    if (leaving.current) return;
    leaving.current = true;
    if (record()) showToast({ text: rf.saved });
    back(paths.breakPlan(plan.id));
  };

  const adjust = (lever: BreakLever) => {
    if (leaving.current) return;
    leaving.current = true;
    record();
    go(paths.breakEdit(plan.id, lever), { replace: true });
  };

  /** "Kết thúc kế hoạch": record, then the end dialog on B1. Opened from B1, this screen pops back to
   *  it, and B1's entry keeps its own state (`fromEntry`); opened from the row, B1 takes its place.
   *  Either way B1's entry carries the request. */
  const end = () => {
    if (leaving.current) return;
    leaving.current = true;
    record();
    const land = (keep: Record<string, unknown>) =>
      go(paths.breakPlan(plan.id), { replace: true, state: { ...keep, planEnd: true } });
    const depth = depthNow();
    if (navState().fromPlanSheet === true && depth > 0) unwind(depth - 1, () => land(navState()));
    else land({});
  };

  // The habit wizard opens over this screen and may ask about a draft first, so this is not a way out and
  // records nothing: the review stays due. The answers so far go into this screen's history entry, so
  // backing out of the wizard returns to them.
  const addReplacement = () => {
    if (leaving.current) return;
    go(paths.breakReflect(plan.id), { replace: true, state: { ...navState(), reflectAnswers: { helped, cue } } });
    startReplacement(plan.id);
  };

  return (
    <Screen
      title={since.first ? rf.titleFirst : rf.titleLater}
      titleSize="question"
      focusTitle
      header={<StepHeader onBack={() => back(paths.breakPlan(plan.id))} />}
      footer={<Button onClick={keep}>{rf.keep}</Button>}
    >
      <div className={styles.screenBody}>
        <p className={styles.line}>{since.first ? rf.sinceStart(avoided) : rf.sinceLast(avoided)}</p>

        <section className={styles.section}>
          <SectionHeading>{rf.tasksAsk}</SectionHeading>
          <ul className={styles.tasks}>
            {tasks.map((t) => (
              <li key={t.id}>
                <label className={styles.task}>
                  <input
                    type="checkbox"
                    className={styles.checkbox}
                    checked={t.doneAt !== undefined}
                    onChange={(e) => toggle(t, e.currentTarget.checked)}
                  />
                  <span>{t.text}</span>
                </label>
              </li>
            ))}
          </ul>
        </section>

        <fieldset className={styles.fieldset}>
          <legend className={styles.legend}>{rf.helpedAsk}</legend>
          {[...levers, 'unsure' as const].map((value) => (
            <label key={value} className={styles.option}>
              <input type="radio" name={helpedName} checked={helped === value} onChange={() => setHelped(value)} />
              <span>{value === 'unsure' ? rf.unsure : vi.breakPlan.leverNames[value]}</span>
            </label>
          ))}
        </fieldset>

        <div className={styles.section}>
          <fieldset className={styles.fieldset}>
            <legend className={styles.legend}>{rf.cueAsk}</legend>
            {CUE_ANSWERS.map((value) => (
              <label key={value} className={styles.option}>
                <input type="radio" name={cueName} checked={cue === value} onChange={() => setCue(value)} />
                <span>{rf.cueAnswers[value]}</span>
              </label>
            ))}
          </fieldset>
          {notes ? <p className={styles.meta}>{notes}</p> : null}
          {cue === 'gone' ? (
            <div className={styles.stack}>
              <p className={styles.meta}>{rf.goneNote}</p>
              <div>
                <Button variant="text" onClick={end}>
                  {vi.breakPlan.sheet.end}
                </Button>
              </div>
            </div>
          ) : null}
        </div>

        <section className={styles.section}>
          <SectionHeading>{rf.adjustAsk}</SectionHeading>
          <div className={styles.levers}>
            {LEVERS.map((lever) => (
              <Button key={lever} variant="secondary" size="sm" className={styles.leverButton} onClick={() => adjust(lever)}>
                {vi.breakPlan.leverNames[lever]}
              </Button>
            ))}
          </div>
        </section>

        {hasReplacement ? null : (
          <section className={styles.section}>
            <p className={styles.meta}>{rf.noReplacement}</p>
            <div>
              <Button variant="text" onClick={addReplacement}>
                {vi.breakPlan.sheet.replacementAdd}
              </Button>
            </div>
          </section>
        )}
      </div>
    </Screen>
  );
}
