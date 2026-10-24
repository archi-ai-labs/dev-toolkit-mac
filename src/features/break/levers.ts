// The four inverted laws of a break plan, in law order, and what counts as one being in use.
import { vi } from '../../copy/vi';
import type { BreakLever, BreakPlan } from '../../domain/types';

const s = vi.breakPlan.sheet;
export const LEVERS: readonly BreakLever[] = ['hide', 'attract', 'block', 'contract'];

/** "Lan cùng giữ. Nếu không giữ được: rửa bát cả tuần", or the half that is set. This row and the
 *  contract card are the only places the partner's name appears. */
export function contractValue(plan: BreakPlan): string | undefined {
  const partner = plan.unsatisfying?.partner?.trim();
  const consequence = plan.unsatisfying?.consequence?.trim();
  if (partner && consequence) return s.contractRow(partner, consequence);
  if (partner) return s.contractPartnerOnly(partner);
  if (consequence) return s.contractConsequenceOnly(consequence);
  return undefined;
}

const hasText = (...texts: (string | undefined)[]) => texts.some((t) => !!t?.trim());

/** The levers with something set, as Cách bớt's item on the main page counts them. */
export function leversInUse(plan: BreakPlan): number {
  return LEVERS.filter((l) => leverFilled(plan, l)).length;
}

/** Whether a lever has anything set: a task, a reframe or line to say, a partner or consequence. */
export function leverFilled(plan: BreakPlan, lever: BreakLever): boolean {
  switch (lever) {
    case 'hide':
      return plan.invisible.length > 0;
    case 'attract':
      return hasText(plan.unattractive?.reframe, plan.unattractive?.pointAndCall);
    case 'block':
      return plan.difficult.length > 0;
    case 'contract':
      return contractValue(plan) !== undefined;
  }
}

