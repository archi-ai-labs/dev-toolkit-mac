import { paths, type BreakEditPart } from '../../app/routes';
import { planCueLine } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { BREAK_STEPS } from '../../domain/breakDraft';
import { canStartPlan, isLive, livePlanFor, planTopic, reviewDue } from '../../domain/breakPlan';
import { own } from '../../domain/records';
import { sameText } from '../../domain/text';
import type { AppData, BreakDraft, BreakPlan, BreakStep, DateKey, Id, PlanTaskLever, ScorecardEntry } from '../../domain/types';

// Mount-time guards for the break routes (SPEC §13.2 route table). Pure: each returns where to go
// instead, or null when the screen may show.

export const isBreakStep = (s: string): s is BreakStep => (BREAK_STEPS as readonly string[]).includes(s);

const EDIT_PARTS: readonly BreakEditPart[] = ['who', 'cue', 'hide', 'attract', 'block', 'contract'];
export const isEditPart = (s: string): s is BreakEditPart => (EDIT_PARTS as readonly string[]).includes(s);

export type WizardGuard =
  /** Replace the current history entry. `withinWizard`: another step, so it keeps its wizardBase. */
  | { kind: 'replace'; to: string; withinWizard?: boolean }
  /** No draft for this entry (a reload, a deep link): return to where the wizard was opened. */
  | { kind: 'noDraft' };

/** BW, in the route table's order: entry gone, canStartPlan refusals, the draft, the step. */
export function wizardGuard(data: AppData, draft: BreakDraft | null, entryId: Id, step: string): WizardGuard | null {
  const entry = own(data.entries, entryId);
  if (!entry || entry.archivedAt) return { kind: 'replace', to: paths.today };
  const can = canStartPlan(data, entryId);
  if (!can.ok) {
    if (can.reason === 'notFound') return { kind: 'replace', to: paths.today };
    if (can.reason === 'hasPlan') {
      const planId = can.planId ?? livePlanFor(data, entryId)?.id;
      if (planId) return { kind: 'replace', to: paths.breakPlan(planId) };
    }
    return { kind: 'replace', to: paths.entry(entryId) };
  }
  if (!draft || draft.entryId !== entryId) return { kind: 'noDraft' };
  if (!isBreakStep(step)) return { kind: 'replace', to: paths.breakNew(entryId, 'cue'), withinWizard: true };
  return null;
}

/** B2: unknown plan -> '/'; ended plan or unknown part -> the plan sheet. */
export function planEditGuard(data: AppData, id: Id, part: string): string | null {
  const plan = own(data.breakPlans, id);
  if (!plan) return paths.today;
  if (!isLive(plan) || !isEditPart(part)) return paths.breakPlan(id);
  return null;
}

/** B3: unknown plan -> '/'; not active, or no review due -> the plan sheet. */
export function planReflectGuard(data: AppData, id: Id, today: DateKey): string | null {
  const plan = own(data.breakPlans, id);
  if (!plan) return paths.today;
  if (!isLive(plan) || !reviewDue(plan, today)) return paths.breakPlan(id);
  return null;
}

/** B4: unknown plan -> '/'; ended -> the plan sheet; neither partner nor consequence -> its edit part. */
export function planContractGuard(data: AppData, id: Id): string | null {
  const plan = own(data.breakPlans, id);
  if (!plan) return paths.today;
  if (!isLive(plan)) return paths.breakPlan(id);
  if (!hasContract(plan)) return paths.breakEdit(id, 'contract');
  return null;
}

// ---------- pure helpers shared by the wizard steps and B2 ----------

/** Active entries earlier than `entryId`, nearest first (the "Đổi" list). */
export function earlierEntries(sorted: readonly ScorecardEntry[], entryId: Id): ScorecardEntry[] {
  const i = sorted.findIndex((e) => e.id === entryId);
  return i > 0 ? sorted.slice(0, i).reverse() : [];
}

/** The stored cue when it is still an earlier active entry, else the entry just before (precedingEntry). */
export function validCueId(sorted: readonly ScorecardEntry[], entryId: Id, preferred: Id | undefined): Id | undefined {
  const earlier = earlierEntries(sorted, entryId);
  return (earlier.find((e) => e.id === preferred) ?? earlier[0])?.id;
}

export const cueLineOf = (e: ScorecardEntry): string => planCueLine(e.label, e.timeMin, e.location);

/** The suggestions for one lever, from the entry label's topic (SPEC §13.4 BW-levers). */
export const suggestionsFor = (lever: PlanTaskLever, label: string): readonly string[] =>
  vi.breakPlan.suggest[lever][planTopic(label)];

/** True when `text` is already one of `texts` (sameText). */
export const hasText = (texts: readonly string[], text: string): boolean => texts.some((x) => sameText(x, text));

/** True when the plan has a partner or a consequence, so B4 has a card to show. */
export const hasContract = (plan: BreakPlan): boolean =>
  !!plan.unsatisfying?.partner?.trim() || !!plan.unsatisfying?.consequence?.trim();

type StatementKind = BreakDraft['statementKind'];
const escape = (t: string) => t.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const kinds = vi.breakPlan.review.statementKinds;
const PREFIXES = (['iAmNot', 'iAm'] as const).map(
  (kind) => [kind, new RegExp(`^${escape(kinds[kind])}(?:\\s+|$)`, 'iu')] as const,
);

/** People often type the whole sentence: the prefix is already on screen, and the sentence adds its
 *  own full stop. A typed prefix wins over the segment, so "Tôi là người …" under the default
 *  "Tôi không phải người" keeps the meaning the user wrote. `kind` is set only when a prefix was typed. */
export function parseStatement(raw: string): { kind?: StatementKind; text: string } {
  let text = raw.normalize('NFC').trim();
  const typed = PREFIXES.find(([, re]) => re.test(text));
  if (typed) text = text.replace(typed[1], '');
  // The lookbehind starts the match only where the run of marks starts: linear on a long inner run.
  return { kind: typed?.[0], text: text.trim().replace(/(?<![.!?…;,:])[.!?…;,:]+$/u, '').trim() };
}

export const cleanStatementText = (raw: string): string => parseStatement(raw).text;
