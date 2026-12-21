import { useEffect, useId, useMemo, useRef, useState, type ReactNode, type RefObject } from 'react';
import { useRoute } from 'wouter';
import { depthNow, isPlanPage, navState, paths, useNav, type PlanPage } from '../../app/routes';
import { formatDateNumeric } from '../../copy/format';
import { capitalizeFirst, lowerFirst, planCueLine, statementLine } from '../../copy/sentences';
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
import { currentLevel } from '../../domain/schedule';
import { logicalToday } from '../../domain/time';
import type { AppData, BreakPlan, DateKey, ScorecardEntry } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useData, usePlan, useSettings, useToday } from '../../store/selectors';
import { setJustEndedPlan, showToast, useUIStore } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import type { IconName } from '../../ui/Icon';
import { Dialog, Sheet } from '../../ui/Overlay';
import { ActionRow, ActionRows, BigCount, PageBack, PageItem, PageItems } from '../../ui/SheetPages';
import { Tally } from '../../ui/Tally';
import { attempt, undoAction } from '../habit/actions';
import { useFocusWhenLost } from '../habit/useFocusWhenLost';
import { DependentsBlock } from './DependentsBlock';
import { LEVERS, leversInUse } from './levers';
import { PlanLevers } from './PlanLevers';
import { PlanToday } from './PlanToday';
import { ReplacementSection } from './ReplacementSection';
import styles from './sheet.module.css';
import { SlipCheck } from './SlipCheck';
import { useStartBreak } from './start';

const s = vi.breakPlan.sheet;
const ICONS: Record<PlanPage, IconName> = { 'tien-do': 'week', 'cach-bot': 'bulb', 'thay-the': 'swap', chinh: 'settings' };
const PAGES: readonly PlanPage[] = ['tien-do', 'cach-bot', 'thay-the', 'chinh'];

/** B1 plan sheet (#/break/:id) over Ngày; renders its own <Sheet>. SPEC §13.4 B1. An active plan's main
 *  page holds only today: the cue, any due block, the Hôm nay card, and four items that each open a page
 *  of the same sheet (#/break/:id/{tien-do|cach-bot|thay-the|chinh}). A page goes back to the main page
 *  with its own button, Esc or the system back. Ended plans open in read-only history mode, one page.
 *
 *  History state it reads and writes: `Nhìn lại` pushes B3 with `{ fromPlanSheet: true }`, and B3's
 *  "Kết thúc kế hoạch" lands back here with `{ planEnd: true }`, which opens the end dialog once.
 *  `Sửa việc này` and `Đánh giá lại việc này` push the entry sheet with `{ fromPlan: id, planBase }`, or
 *  go back to it when this sheet was opened from it (`{ fromEntry: entryId }`, written by the entry
 *  sheet). A page records `planBase`, the depth of the main page, and carries `fromEntry` over, so both
 *  links know how far back the entry sheet and the way out are from any page.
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
  const { go, back, unwind } = useNav();
  const [, params] = useRoute<{ id: string; page: string }>('/break/:id/:page');
  const data = useData();
  const { today } = useToday();
  const plan = usePlan(id);
  const entry = plan ? data.entries[plan.entryId] : undefined;
  const justEnded = useUIStore((st) => st.justEndedPlanId === id);
  const startBreak = useStartBreak();
  const todayHeading = useRef<HTMLHeadingElement>(null);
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
  // Only an active plan has pages; an ended one is a single history page.
  const page = active && params?.id === id && isPlanPage(params.page) ? params.page : undefined;
  const due = !plan || !active ? null : slipCheckDue(plan, entry, today) ? 'check' : reviewDue(plan, today) ? 'review' : null;
  // A due block that goes away (answered, snoozed) takes the pressed button with it: focus waits on
  // the Hôm nay heading, which comes next. Ending, or answering the dependents block, waits on the
  // "Đã kết thúc ngày …" line.
  const armDue = useFocusWhenLost(due, () => todayHeading.current);
  const armEnded = useFocusWhenLost(`${active}|${justEnded}`, () => endedLine.current);

  // Back on the main page, focus returns to the item whose page just closed, or to the "Đã kết thúc"
  // line when the plan was ended from Chỉnh kế hoạch. The Sheet has put it on the title first.
  const items = useRef<Partial<Record<PlanPage, HTMLAnchorElement | null>>>({});
  const shownPage = useRef(page);
  const afterEnd = useRef(false);
  useEffect(() => {
    const from = shownPage.current;
    shownPage.current = page;
    if (page !== undefined || from === undefined) return;
    const target = afterEnd.current ? endedLine.current : items.current[from];
    afterEnd.current = false;
    target?.focus();
  }, [page]);

  if (!plan || !entry || unknownAtOpen) return null;

  const entryLive = entry.archivedAt === undefined;
  const toMain = () => back(paths.breakPlan(plan.id));

  const end = () => {
    const text = s.ended;
    setEndOpen(false);
    if (attempt(() => apply(endBreakPlan, { id: plan.id }, { undoLabel: text })) === undefined) return;
    if (page !== undefined) {
      afterEnd.current = true;
      toMain();
    } else {
      armEnded();
    }
    setJustEndedPlan(plan.id);
    showToast({ text, actions: [undoAction()] });
  };

  const snooze = () => {
    if (attempt(() => apply(snoozePlanReview, { planId: plan.id })) === undefined) return;
    armDue();
    showToast({ text: s.reviewSnoozed });
  };

  // The depth of the main page; a page opened by a link has none recorded and stands in for it.
  const base = () => {
    const recorded = navState().planBase;
    return page !== undefined && typeof recorded === 'number' ? recorded : depthNow();
  };
  const openPage = (p: PlanPage) =>
    go(paths.breakPage(plan.id, p), { state: { planBase: depthNow(), fromEntry: navState().fromEntry } });

  // This sheet and the entry sheet link to each other: when the entry sheet is right under the main
  // page, go back to it instead of stacking another copy (as B2 and B4 do).
  const openEntry = () => {
    if (navState().fromEntry === entry.id) unwind(base() - 1, () => {});
    else go(paths.entry(entry.id), { state: { fromPlan: plan.id, planBase: base() } });
  };

  const title = active ? s.title(entry.label) : s.endedTitle(entry.label);

  return (
    <>
      <Sheet
        open
        onClose={page ? toMain : onClose}
        title={page ? s.pages[page] : title}
        page={page ?? 'main'}
        lead={page ? <PageBack title={title} label={s.backTo(title)} onClick={toMain} /> : undefined}
        returnFocus={returnFocus ? () => returnFocus(entry.id) : undefined}
      >
        {!active ? (
          <EndedPlan plan={plan} entry={entry} endedLine={endedLine}>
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
          </EndedPlan>
        ) : page === 'tien-do' ? (
          <div className={styles.page}>
            <BigCount value={avoidedTotal(plan)} unit={s.avoidedUnit} />
            <Recoveries plan={plan} entry={entry} />
          </div>
        ) : page === 'cach-bot' ? (
          <div className={styles.page}>
            <PlanLevers plan={plan} label={entry.label} />
            <WhyLink />
          </div>
        ) : page === 'thay-the' ? (
          <div className={styles.page}>
            <ReplacementSection plan={plan} />
          </div>
        ) : page === 'chinh' ? (
          <PlanManage plan={plan} onOpenEntry={openEntry} onEnd={() => setEndOpen(true)} />
        ) : (
          <div className={styles.content}>
            <CueLine plan={plan} />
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
            <PlanToday plan={plan} headingRef={todayHeading} />
            <PageItems>
              {PAGES.map((p) => {
                const unused = p === 'cach-bot' ? LEVERS.length - leversInUse(plan) : 0;
                return (
                  <PageItem
                    key={p}
                    href={paths.breakPage(plan.id, p)}
                    icon={ICONS[p]}
                    title={s.pages[p]}
                    sub={statusOf(p, data, plan, today)}
                    count={unused}
                    countLabel={s.status.leversPending(unused)}
                    itemRef={(el) => {
                      items.current[p] = el;
                    }}
                    onOpen={() => openPage(p)}
                  />
                );
              })}
            </PageItems>
          </div>
        )}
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

/** The one line under an item of the main page. */
function statusOf(p: PlanPage, data: AppData, plan: BreakPlan, today: DateKey): string {
  const st = s.status;
  switch (p) {
    case 'tien-do':
      return st.avoided(avoidedTotal(plan));
    case 'cach-bot': {
      // While a lever is unused the line invites more; then it names what is left, if anything.
      if (leversInUse(plan) < LEVERS.length) return st.leversMore;
      const open = [...plan.invisible, ...plan.difficult].filter((t) => t.doneAt === undefined).length;
      return open > 0 ? st.leversTasks(open) : st.leversAll;
    }
    case 'thay-the': {
      const habit = plan.replacementHabitId ? data.habits[plan.replacementHabitId] : undefined;
      return habit && habit.lifecycle !== 'retired' ? capitalizeFirst(currentLevel(habit, today).text) : st.replacementNone;
    }
    case 'chinh':
      return st.manage;
  }
}

/** "Ngay trước: Về đến nhà, 18:30", under the title; read from the entries, so it follows edits. */
function CueLine({ plan }: { plan: BreakPlan }) {
  const cue = cueEntry(useData(), plan);
  if (!cue) return null;
  return <p className={styles.cue}>{s.cueRow(planCueLine(cue.label, cue.timeMin, cue.location))}</p>;
}

function Recoveries({ plan, entry }: { plan: BreakPlan; entry: ScorecardEntry }) {
  const { today } = useToday();
  // Reads every event of the plan: not again on a minute tick or a render that changes neither.
  const n = useMemo(() => planRecoveries(plan, entry, today), [plan, entry, today]);
  return n > 0 ? <p className={styles.meta}>{s.recoveries(n)}</p> : null;
}

/** "Vì sao những cách này giúp bớt được?", under Cách bớt. */
function WhyLink() {
  const { go } = useNav();
  const whyHref = paths.aboutCard('bot');
  return (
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
  );
}

/** Ngay trước, cảm giác, nhu cầu, ai ở cạnh: what leads to the habit, as far as the plan knows it. The
 *  cue is read from the entries, so it follows edits and moves. */
function loopRows(data: AppData, plan: BreakPlan): string[] {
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
  return rows;
}

/** The plan's own statement ("Tôi không phải người …"), else "Tôi là người …" for a linked identity. */
function whoText(data: AppData, plan: BreakPlan): string | undefined {
  const text = plan.statement?.text.trim();
  if (text && plan.statement) return statementLine(plan.statement.kind, text);
  const identity = plan.identityId ? data.identities[plan.identityId] : undefined;
  return identity && !identity.archivedAt ? vi.breakPlan.review.whoOption(identity.statement) : undefined;
}

/** Chỉnh kế hoạch: what leads to the habit, who the user is becoming, the entry itself, each opening
 *  its edit, and `Kết thúc kế hoạch` apart at the bottom. */
function PlanManage({ plan, onOpenEntry, onEnd }: { plan: BreakPlan; onOpenEntry: () => void; onEnd: () => void }) {
  const { go } = useNav();
  const data = useData();
  const [first, ...more] = loopRows(data, plan);
  return (
    <div className={styles.page}>
      <ActionRows>
        <ActionRow title={s.loopHeading} sub={first ?? s.loopNone} onClick={() => go(paths.breakEdit(plan.id, 'cue'))}>
          {more.length > 0 ? (
            <div className={styles.rowExtra}>
              {more.map((row) => (
                <p key={row} className={styles.meta}>
                  {row}
                </p>
              ))}
            </div>
          ) : null}
        </ActionRow>
        <ActionRow title={s.whoRow} sub={whoText(data, plan) ?? s.whoNone} onClick={() => go(paths.breakEdit(plan.id, 'who'))} />
        <ActionRow title={s.editEntry} sub={s.editEntrySub} onClick={onOpenEntry} />
      </ActionRows>
      <ActionRows apart>
        <ActionRow title={s.end} sub={s.endSub} onClick={onEnd} tone="danger" />
      </ActionRows>
    </div>
  );
}

/** An ended plan, read only: the statement, the end date and total, the pile of avoided days, the levers
 *  it had (the sentence to say sits in its own) and what led to the habit. `children` are the ways on (re-rate, restart, dependents). */
function EndedPlan(props: {
  plan: BreakPlan;
  entry: ScorecardEntry;
  endedLine: RefObject<HTMLParagraphElement | null>;
  children: ReactNode;
}) {
  const { plan, entry, endedLine, children } = props;
  const { dayStartMin } = useSettings();
  const statement = plan.statement?.text.trim() ? statementLine(plan.statement.kind, plan.statement.text.trim()) : '';
  const endedOn = logicalToday(new Date(plan.endedAt ?? plan.updatedAt), dayStartMin);
  return (
    <div className={styles.content}>
      {statement ? <p className={styles.statement}>{statement}</p> : null}
      <p ref={endedLine} tabIndex={-1} className={styles.line}>
        {s.endedOn(formatDateNumeric(endedOn), avoidedTotal(plan))}
      </p>
      <Pile plan={plan} entry={entry} />
      <PlanLevers plan={plan} label={entry.label} readOnly />
      <LoopSection plan={plan} />
      {children}
    </div>
  );
}

/** Những lần đã tránh: hollow Chì strokes of the last 12 weeks with no ô-li grid, the total, and the
 *  recoveries after a slip. Never counts slips, never Mực tím. */
function Pile({ plan, entry }: { plan: BreakPlan; entry: ScorecardEntry }) {
  const { today } = useToday();
  const strokes = useMemo(() => avoidStrokes(plan, today, SHEET_WINDOW_DAYS), [plan, today]);
  const total = avoidedTotal(plan);
  return (
    <section className={styles.section}>
      <h3 className={styles.heading}>{s.pileHeading}</h3>
      {total === 0 ? (
        <p className={styles.meta}>{s.pileEmpty}</p>
      ) : (
        <>
          <Tally strokes={strokes} ink="pencil" size="block" label={s.pileLabel(total, strokes.length)} />
          <p className={styles.total}>{s.total(total)}</p>
          <Recoveries plan={plan} entry={entry} />
        </>
      )}
    </section>
  );
}

/** What led to the habit, and who the user was becoming, on an ended plan. */
function LoopSection({ plan }: { plan: BreakPlan }) {
  const data = useData();
  const headingId = useId();
  const rows = loopRows(data, plan);
  const identity = plan.identityId ? data.identities[plan.identityId] : undefined;
  const who = identity && !identity.archivedAt ? vi.breakPlan.review.whoOption(identity.statement) : undefined;
  if (rows.length === 0 && who === undefined) return null;
  return (
    <section className={styles.section} aria-labelledby={headingId}>
      <h3 id={headingId} className={styles.heading}>
        {s.loopHeading}
      </h3>
      {rows.map((row) => (
        <p key={row} className={styles.line}>
          {row}
        </p>
      ))}
      {who ? (
        <div className={styles.leverRow}>
          <span className={styles.leverName}>{s.whoRow}</span>
          <p className={styles.leverValue}>{who}</p>
        </div>
      ) : null}
    </section>
  );
}
