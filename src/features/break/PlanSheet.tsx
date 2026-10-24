import { useEffect, useId, useMemo, useRef, useState, type RefObject } from 'react';
import { navState, paths, useNav } from '../../app/routes';
import { formatDateNumeric } from '../../copy/format';
import { lowerFirst, planCueLine, statementLine } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { endBreakPlan, snoozePlanReview } from '../../domain/breakCommands';
import {
  avoidedTotal,
  avoidStrokes,
  canStartPlan,
  cueEntry,
  isLive,
  planRecoveries,
  reviewDue,
  SHEET_WINDOW_DAYS,
  slipCheckDue,
} from '../../domain/breakPlan';
import { logicalToday } from '../../domain/time';
import type { BreakPlan, ScorecardEntry } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useActiveIdentities, useData, usePlan, useSettings, useToday } from '../../store/selectors';
import { setJustEndedPlan, showToast, useUIStore } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { Dialog, Sheet } from '../../ui/Overlay';
import { Tally } from '../../ui/Tally';
import { attempt, undoAction } from '../habit/actions';
import { useFocusWhenLost } from '../habit/useFocusWhenLost';
import { DependentsBlock } from './DependentsBlock';
import { PlanLevers } from './PlanLevers';
import { PlanToday } from './PlanToday';
import { ReplacementSection } from './ReplacementSection';
import styles from './sheet.module.css';
import { SlipCheck } from './SlipCheck';
import { useStartBreak } from './start';

const s = vi.breakPlan.sheet;

/** B1 plan sheet (#/break/:id) over Ngày; renders its own <Sheet>. Ended plans open in read-only
 *  history mode. SPEC §13.4 B1.
 *
 *  History state it reads and writes: `Nhìn lại` pushes B3 with `{ fromPlanSheet: true }`, and B3's
 *  "Kết thúc kế hoạch" lands back here with `{ planEnd: true }`, which opens the end dialog once.
 *  `Sửa việc này` and `Đánh giá lại việc này` push the entry sheet with `{ fromPlan: id }`, or go back
 *  to it when this sheet was opened from it (`{ fromEntry: entryId }`, written by the entry sheet).
 *
 *  `returnFocus(entryId)` gives the element that takes focus on close when the opener is gone: this
 *  sheet can rebuild the row it was opened from (ending swaps in the plain row, `Để sau` removes the
 *  Line Q button). */
export function PlanSheet(props: {
  id: string;
  onClose: () => void;
  returnFocus?: (entryId: string) => HTMLElement | null | undefined;
}) {
  const { id, onClose, returnFocus } = props;
  const { go, back } = useNav();
  const data = useData();
  const { today } = useToday();
  const { dayStartMin } = useSettings();
  const plan = usePlan(id);
  const entry = plan ? data.entries[plan.entryId] : undefined;
  const justEnded = useUIStore((st) => st.justEndedPlanId === id);
  const startBreak = useStartBreak();
  const [drawKey, setDrawKey] = useState<string | undefined>(undefined);
  const pileHeading = useRef<HTMLHeadingElement>(null);
  const endedLine = useRef<HTMLParagraphElement>(null);

  // Unknown id, or a plan whose entry was deleted -> '/'. Nothing reaches the plan of a deleted entry
  // except history (back from the entry sheet it was deleted on) or a deep link. Checked once, like
  // the entry sheet: a change made from this sheet must not navigate a second time.
  const [unknownAtOpen] = useState(() => plan === undefined || entry === undefined || entry.archivedAt !== undefined);
  useEffect(() => {
    if (unknownAtOpen) go(paths.today, { replace: true });
  }, [go, unknownAtOpen]);

  // B3 asked for the end dialog: it opens with the sheet. The dialog is rendered after the <Sheet>, not
  // inside it, so its showModal runs second and it sits on top.
  const [endRequested] = useState(() => navState().planEnd === true);
  const [endOpen, setEndOpen] = useState(() => endRequested && !unknownAtOpen && plan !== undefined && isLive(plan));
  useEffect(() => {
    // The request rides on this history entry: drop it, so coming back here later does not ask again.
    // The entry's other keys (`fromEntry`) stay.
    if (!endRequested || unknownAtOpen) return;
    const rest = { ...navState() };
    delete rest.planEnd;
    go(paths.breakPlan(id), { replace: true, state: rest });
  }, [endRequested, unknownAtOpen, go, id]);

  const active = plan !== undefined && isLive(plan);
  const due = !plan || !active ? null : slipCheckDue(plan, entry, today) ? 'check' : reviewDue(plan, today) ? 'review' : null;
  // A due block that goes away (answered, snoozed) takes the pressed button with it: focus waits on
  // the pile's heading, which comes next. Ending, or answering the dependents block, waits on the
  // "Đã kết thúc ngày …" line.
  const armDue = useFocusWhenLost(due, () => pileHeading.current);
  const armEnded = useFocusWhenLost(`${active}|${justEnded}`, () => endedLine.current);

  if (!plan || !entry || unknownAtOpen) return null;

  const statement = plan.statement?.text.trim() ? statementLine(plan.statement.kind, plan.statement.text.trim()) : '';
  const call = plan.unattractive?.pointAndCall?.trim();
  const entryLive = entry.archivedAt === undefined;

  const end = () => {
    const text = s.ended;
    setEndOpen(false);
    if (attempt(() => apply(endBreakPlan, { id: plan.id }, { undoLabel: text })) === undefined) return;
    armEnded();
    setJustEndedPlan(plan.id);
    showToast({ text, actions: [undoAction()] });
  };

  const snooze = () => {
    if (attempt(() => apply(snoozePlanReview, { planId: plan.id })) === undefined) return;
    armDue();
    showToast({ text: s.reviewSnoozed });
  };

  // This sheet and the entry sheet link to each other: when the entry sheet is right underneath, go
  // back to it instead of stacking another copy (as B2 and B4 do).
  const openEntry = () => {
    if (navState().fromEntry === entry.id) back();
    else go(paths.entry(entry.id), { state: { fromPlan: plan.id } });
  };

  const whyHref = paths.aboutCard('bot');
  const endedOn = logicalToday(new Date(plan.endedAt ?? plan.updatedAt), dayStartMin);

  return (
    <>
      <Sheet
        open
        onClose={onClose}
        title={active ? s.title(entry.label) : s.endedTitle(entry.label)}
        returnFocus={returnFocus ? () => returnFocus(entry.id) : undefined}
      >
        <div className={styles.content}>
          {statement || call ? (
            <div className={styles.stack}>
              {statement ? <p className={styles.statement}>{statement}</p> : null}
              {call ? <p className={styles.meta}>{s.call(call)}</p> : null}
            </div>
          ) : null}

          {active ? null : (
            <p ref={endedLine} tabIndex={-1} className={styles.line}>
              {s.endedOn(formatDateNumeric(endedOn), avoidedTotal(plan))}
            </p>
          )}

          {due === 'check' ? <SlipCheck plan={plan} entry={entry} onResolved={armDue} /> : null}
          {due === 'review' ? (
            <section className={styles.section}>
              <h3 className={styles.heading}>{s.reviewDue}</h3>
              <div className={styles.actions}>
                <Button variant="secondary" onClick={() => go(paths.breakReflect(plan.id), { state: { fromPlanSheet: true } })}>
                  {s.reviewOpen}
                </Button>
                <Button variant="text" onClick={snooze}>
                  {s.reviewLater}
                </Button>
              </div>
            </section>
          ) : null}

          <Pile plan={plan} entry={entry} drawKey={drawKey} headingRef={pileHeading} />

          {active ? <PlanToday plan={plan} onLogged={setDrawKey} /> : null}

          <PlanLevers plan={plan} label={entry.label} readOnly={!active} />

          {active ? <ReplacementSection plan={plan} /> : null}

          <LoopSection plan={plan} readOnly={!active} />

          {active ? (
            <div className={styles.footer}>
              <div className={styles.actions}>
                <Button variant="text" onClick={openEntry}>
                  {s.editEntry}
                </Button>
                <Button variant="text" onClick={() => setEndOpen(true)}>
                  {s.end}
                </Button>
              </div>
              <a
                className={styles.link}
                href={`#${whyHref}`}
                onClick={(e) => {
                  // A modified click keeps the browser's own behaviour (new tab or window).
                  if (e.metaKey || e.ctrlKey || e.shiftKey || e.altKey || e.button !== 0) return;
                  e.preventDefault();
                  go(whyHref);
                }}
              >
                {s.why}
              </a>
            </div>
          ) : (
            <>
              {entryLive ? (
                <div className={styles.actions}>
                  <Button variant="secondary" onClick={openEntry}>
                    {s.rerate}
                  </Button>
                  {canStartPlan(data, entry.id).ok ? (
                    <Button variant="text" onClick={() => startBreak(entry.id)}>
                      {s.restart}
                    </Button>
                  ) : null}
                </div>
              ) : null}
              {justEnded && entryLive ? <DependentsBlock entryId={entry.id} onDone={armEnded} /> : null}
            </>
          )}
        </div>
      </Sheet>

      {endOpen ? (
        <Dialog
          open
          title={s.endTitle(entry.label)}
          body={s.endBody}
          onClose={() => setEndOpen(false)}
          actions={[
            { label: s.endConfirm, onClick: end },
            { label: s.endKeep, onClick: () => setEndOpen(false), variant: 'secondary' },
          ]}
        />
      ) : null}
    </>
  );
}

/** Những lần đã tránh: hollow Chì strokes of the last 12 weeks with no ô-li grid, the total, and the
 *  recoveries after a slip. Never counts slips, never Mực tím. */
function Pile(props: {
  plan: BreakPlan;
  entry: ScorecardEntry;
  drawKey: string | undefined;
  headingRef: RefObject<HTMLHeadingElement | null>;
}) {
  const { plan, entry, drawKey, headingRef } = props;
  const { today } = useToday();
  const strokes = useMemo(() => avoidStrokes(plan, today, SHEET_WINDOW_DAYS), [plan, today]);
  const total = avoidedTotal(plan);
  const recoveries = planRecoveries(plan, entry, today);
  return (
    <section className={styles.section}>
      <h3 ref={headingRef} tabIndex={-1} className={styles.heading}>
        {s.pileHeading}
      </h3>
      {total === 0 ? (
        <p className={styles.meta}>{s.pileEmpty}</p>
      ) : (
        <>
          <Tally strokes={strokes} ink="pencil" size="block" label={s.pileLabel(total, strokes.length)} drawKey={drawKey} />
          <p className={styles.total}>{s.total(total)}</p>
          {recoveries > 0 ? <p className={styles.meta}>{s.recoveries(recoveries)}</p> : null}
        </>
      )}
    </section>
  );
}

/** Vòng thói quen: the cue (read from the entries, so it follows edits and moves), feelings, need and
 *  people, then "Người bạn đang trở thành". Each part opens its B2 edit while the plan is active. */
function LoopSection({ plan, readOnly }: { plan: BreakPlan; readOnly: boolean }) {
  const { go } = useNav();
  const data = useData();
  const identities = useActiveIdentities();
  const headingId = useId();
  const whoId = useId();
  const needs = vi.breakPlan.cue.needs;

  const rows: string[] = [];
  const cue = cueEntry(data, plan);
  if (cue) rows.push(s.cueRow(planCueLine(cue.label, cue.timeMin, cue.location)));
  if (plan.cue.feelings.length > 0) {
    rows.push(s.feelingsRow(plan.cue.feelings.map((f) => vi.breakPlan.cue.feelings[f].toLocaleLowerCase('vi')).join(', ')));
  }
  // "Khác" with nothing typed says nothing ("Nhu cầu: khác"), so the row is left out.
  const need =
    plan.need === undefined
      ? undefined
      : plan.need === 'other'
        ? plan.needNote?.trim() || undefined
        : lowerFirst(needs[plan.need]);
  if (need) rows.push(s.needRow(need));
  const people = plan.cue.people?.trim();
  if (people) rows.push(s.peopleRow(people));

  const identity = plan.identityId ? data.identities[plan.identityId] : undefined;
  const who = identity && !identity.archivedAt ? vi.breakPlan.review.whoOption(identity.statement) : undefined;
  const showWho = readOnly ? who !== undefined : who !== undefined || plan.statement !== undefined || identities.length > 0;

  if (readOnly && rows.length === 0 && !showWho) return null;

  return (
    <section className={styles.section}>
      <h3 id={headingId} className={styles.heading}>
        {s.loopHeading}
      </h3>
      {rows.map((row) => (
        <p key={row} className={styles.line}>
          {row}
        </p>
      ))}
      {readOnly ? null : (
        <div>
          <Button variant="text" aria-describedby={headingId} onClick={() => go(paths.breakEdit(plan.id, 'cue'))}>
            {s.edit}
          </Button>
        </div>
      )}
      {showWho ? (
        <div className={styles.leverRow}>
          <div className={styles.leverHead}>
            <span id={whoId} className={styles.leverName}>
              {s.whoRow}
            </span>
            {readOnly ? null : (
              <Button variant="text" aria-describedby={whoId} onClick={() => go(paths.breakEdit(plan.id, 'who'))}>
                {s.edit}
              </Button>
            )}
          </div>
          {who ? <p className={styles.leverValue}>{who}</p> : null}
        </div>
      ) : null}
    </section>
  );
}
