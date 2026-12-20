import { useEffect, useRef, useState } from 'react';
import { navState, paths, useNav, type BreakEditPart } from '../../app/routes';
import { vi } from '../../copy/vi';
import {
  addPlanTask,
  completePlanTask,
  removePlanTask,
  uncompletePlanTask,
  updateBreakPlan,
  type BreakPlanPatch,
} from '../../domain/breakCommands';
import { isDomainError } from '../../domain/errors';
import { sameText } from '../../domain/text';
import type { BreakPlan, Command, Id, PlanTaskLever } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useData, usePlan, useSortedEntries } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { Screen, StepHeader } from '../../ui/Layout';
import { CueFields } from './CueFields';
import { hasContract, hasText, isEditPart, parseStatement, planEditGuard, suggestionsFor, validCueId } from './guards';
import { LeverTaskFields, type TaskRowModel } from './LeverTaskFields';
import { AttractFields, ContractFields } from './MoreFields';
import { WhoFields, type StatementKind } from './WhoFields';
import s from './wizard.module.css';

/** Runs a plan command; a refusal (the plan ended in another tab, say) is said out loud, never silent. */
function run<I>(cmd: Command<I>, input: I): boolean {
  try {
    apply(cmd, input);
    return true;
  } catch (e) {
    if (!isDomainError(e)) throw e;
    showToast({ text: vi.breakPlan.review.failed, tone: 'error' });
    return false;
  }
}

/** B2 edit one part (#/break/:id/edit/:part), full screen. SPEC §13.4 B2. Keyed by route, so the
 *  mount-time guard runs again for another part or plan. */
export function PlanEdit(props: { id: string; part: string }) {
  return <PlanEditScreen key={`${props.id}/${props.part}`} id={props.id} part={props.part} />;
}

function PlanEditScreen({ id, part }: { id: Id; part: string }) {
  const data = useData();
  const plan = usePlan(id);
  const { go, back } = useNav();
  const leaving = useRef(false);
  // Checked once, on mount (SPEC §13.2): an edit that changes the plan never redirects mid-action.
  const [redirect] = useState(() => planEditGuard(data, id, part));
  useEffect(() => {
    if (redirect) go(redirect, { replace: true });
  }, [go, redirect]);

  // Text written in "Viết cách khác" but not added yet goes in with Xong, as the wizard's Tiếp does.
  const [writing, setWriting] = useState<string | null>(null);

  if (redirect || !plan || !isEditPart(part)) return null;
  const entry = data.entries[plan.entryId];
  if (!entry) return null;

  const lever: PlanTaskLever | null = part === 'hide' || part === 'block' ? part : null;

  const done = () => {
    if (leaving.current) return;
    if (lever && writing !== null && writing.trim() !== '') addTask(plan, lever, writing, entry.label);
    leaving.current = true;
    back(paths.breakPlan(id));
  };

  return (
    <Screen
      title={vi.breakPlan.edit.titles[part]}
      focusTitle
      header={<StepHeader onBack={done} />}
      footer={<Button onClick={done}>{vi.breakPlan.edit.done}</Button>}
    >
      <PartBody
        part={part}
        plan={plan}
        entryLabel={entry.label}
        writing={writing}
        onWriting={setWriting}
        onContract={() => {
          leaving.current = true;
          // Opened from the card's Sửa: return to that card instead of stacking another one.
          if (navState().fromContract === true) back(paths.breakContract(id));
          else go(paths.breakContract(id), { state: { fromContractEdit: true } });
        }}
      />
    </Screen>
  );
}

const update = (plan: BreakPlan, patch: BreakPlanPatch) => run(updateBreakPlan, { id: plan.id, patch });

/** A suggestion typed by hand is added as that suggestion; anything already in either list is ignored. */
function addTask(plan: BreakPlan, lever: PlanTaskLever, typed: string, label?: string): boolean {
  const all = [...plan.invisible, ...plan.difficult].map((t) => t.text);
  const fromList = label ? suggestionsFor(lever, label).find((x) => sameText(x, typed)) : undefined;
  const text = (fromList ?? typed).trim();
  if (text === '' || hasText(all, text)) return false;
  return run(addPlanTask, { planId: plan.id, lever, text });
}

function PartBody(props: {
  part: BreakEditPart;
  plan: BreakPlan;
  entryLabel: string;
  writing: string | null;
  onWriting: (text: string | null) => void;
  onContract: () => void;
}) {
  const { part, plan } = props;
  switch (part) {
    case 'who':
      return <WhoPart plan={plan} entryLabel={props.entryLabel} />;
    case 'cue':
      return <CuePart plan={plan} />;
    case 'hide':
    case 'block':
      return (
        <TasksPart
          lever={part}
          plan={plan}
          entryLabel={props.entryLabel}
          writing={props.writing}
          onWriting={props.onWriting}
        />
      );
    case 'attract':
      return (
        <AttractFields value={plan.unattractive} commit onChange={(unattractive) => update(plan, { unattractive })} />
      );
    case 'contract':
      return (
        <div className={s.sections}>
          <ContractFields value={plan.unsatisfying} commit onChange={(unsatisfying) => update(plan, { unsatisfying })} />
          {hasContract(plan) && (
            <div>
              <Button variant="text" onClick={props.onContract}>
                {vi.breakPlan.sheet.contractMake}
              </Button>
            </div>
          )}
        </div>
      );
  }
}

function WhoPart({ plan, entryLabel }: { plan: BreakPlan; entryLabel: string }) {
  // The kind is kept here while there is no text: an empty statement is no statement.
  const [kind, setKind] = useState<StatementKind>(plan.statement?.kind ?? 'iAmNot');
  const text = plan.statement?.text ?? '';
  return (
    <WhoFields
      identityId={plan.identityId}
      onIdentity={(identityId) => update(plan, { identityId })}
      kind={kind}
      onKind={(k) => {
        setKind(k);
        if (text) update(plan, { statement: { kind: k, text } });
      }}
      text={text}
      commit
      onText={(raw) => {
        // Saved on blur, so the segment follows a typed "Tôi là người …" only once the user is done.
        const typed = parseStatement(raw);
        const k = (typed.text && typed.kind) || kind;
        setKind(k);
        update(plan, { statement: typed.text ? { kind: k, text: typed.text } : undefined });
      }}
      entryLabel={entryLabel}
    />
  );
}

function CuePart({ plan }: { plan: BreakPlan }) {
  const sorted = useSortedEntries();
  const cue = plan.cue;
  // updateBreakPlan merges the cue by key: the edited key goes in, an empty text clears it.
  const setCue = (patch: Partial<BreakPlan['cue']>) => update(plan, { cue: { ...cue, ...patch } });
  return (
    <CueFields
      entryId={plan.entryId}
      precedingId={validCueId(sorted, plan.entryId, cue.precedingEntryId)}
      onPreceding={(precedingEntryId) => setCue({ precedingEntryId })}
      feelings={cue.feelings}
      onFeelings={(feelings) => setCue({ feelings })}
      need={plan.need}
      // A note belongs to "Khác" only, and goes when another need is chosen.
      onNeed={(need) => update(plan, need === 'other' ? { need } : { need, needNote: undefined })}
      needNote={plan.needNote ?? ''}
      onNeedNote={(needNote) => update(plan, { needNote })}
      people={cue.people ?? ''}
      onPeople={(people) => setCue({ people })}
      commit
    />
  );
}

function TasksPart(props: {
  lever: PlanTaskLever;
  plan: BreakPlan;
  entryLabel: string;
  writing: string | null;
  onWriting: (text: string | null) => void;
}) {
  const { lever, plan } = props;
  const t = vi.breakPlan.levers;
  const [lastTaskOf, setLastTaskOf] = useState<Id | null>(null);
  const tasks = lever === 'hide' ? plan.invisible : plan.difficult;
  const all = [...plan.invisible, ...plan.difficult];
  const unchosen = suggestionsFor(lever, props.entryLabel).filter((x) => !hasText(all.map((k) => k.text), x));

  const remove = (taskId: Id) => {
    // At least one one-time task must stay, across both lists: say so, remove nothing.
    if (all.length <= 1) {
      setLastTaskOf(taskId);
      return;
    }
    try {
      apply(removePlanTask, { planId: plan.id, taskId });
      setLastTaskOf(null);
    } catch (e) {
      if (isDomainError(e, 'INVALID_INPUT')) setLastTaskOf(taskId);
      else if (isDomainError(e)) showToast({ text: vi.breakPlan.review.failed, tone: 'error' });
      else throw e;
    }
  };

  // Here a checkbox only ever means "done": the suggestions not in the plan yet are add buttons.
  const rows: TaskRowModel[] = tasks.map((task) => ({
    key: task.id,
    text: task.text,
    checked: task.doneAt !== undefined,
    onToggle: (on: boolean) => run(on ? completePlanTask : uncompletePlanTask, { planId: plan.id, taskId: task.id }),
    onRemove: task.doneAt === undefined ? () => remove(task.id) : undefined,
    note: lastTaskOf === task.id ? t.lastTask : null,
  }));

  return (
    <LeverTaskFields
      lever={lever}
      rows={rows}
      suggestions={unchosen}
      writing={props.writing}
      onWriting={props.onWriting}
      onAdd={(text) => addTask(plan, lever, text, props.entryLabel)}
      note={lever === 'block' ? t.blockNote : undefined}
    />
  );
}
