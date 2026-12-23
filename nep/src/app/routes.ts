import { useCallback } from 'react';
import { useLocation } from 'wouter';
import { useUIStore } from '../store/uiStore';
import type { BreakLever, BreakStep, DateKey, Id, WizardStep } from '../domain/types';

/** B2 edit parts: the four levers plus the identity and the cue. */
export type BreakEditPart = BreakLever | 'who' | 'cue';

/** The pages inside the habit sheet, one per item of its main page (SPEC §4 T1b). */
export const HABIT_PAGES = ['tien-do', 'muc', 'meo', 'bieu-tuong', 'chinh'] as const;
export type HabitPage = (typeof HABIT_PAGES)[number];
export const isHabitPage = (s: string): s is HabitPage => (HABIT_PAGES as readonly string[]).includes(s);

/** The pages inside the entry sheet, one per item of its main page (SPEC §4 T1a). */
export const ENTRY_PAGES = ['bieu-tuong', 'gio', 'ten', 'thu-tu'] as const;
export type EntryPage = (typeof ENTRY_PAGES)[number];
export const isEntryPage = (s: string): s is EntryPage => (ENTRY_PAGES as readonly string[]).includes(s);

/** The pages inside an active plan's sheet, one per item of its main page (SPEC §13.4 B1). */
export const PLAN_PAGES = ['tien-do', 'cach-bot', 'thay-the', 'chinh'] as const;
export type PlanPage = (typeof PLAN_PAGES)[number];
export const isPlanPage = (s: string): s is PlanPage => (PLAN_PAGES as readonly string[]).includes(s);

// Path constants and navigation helpers. Hash routing (#/…), no query strings.

export const paths = {
  /** Hôm nay: what to do today, where the page opens. */
  home: '/',
  /** Cả ngày: the whole day as a timeline. */
  today: '/day',
  entry: (id: Id) => `/entry/${id}`,
  entryPage: (id: Id, page: EntryPage) => `/entry/${id}/${page}`,
  habit: (id: Id) => `/habit/${id}`,
  habitPage: (id: Id, page: HabitPage) => `/habit/${id}/${page}`,
  habitEdit: (id: Id) => `/habit/${id}/edit`,
  /** Once the first-habit suggestion sheet over Ngày. Kept so an old link still opens Cả ngày (it is replaced
   *  by its path), now that the suggestions are marks on the day itself. */
  suggest: '/suggest',
  wizard: (step: WizardStep) => `/new/${step}`,
  breakPick: '/break/pick',
  breakNew: (entryId: Id, step: BreakStep) => `/break/new/${entryId}/${step}`,
  breakPlan: (id: Id) => `/break/${id}`,
  breakPage: (id: Id, page: PlanPage) => `/break/${id}/${page}`,
  breakEdit: (id: Id, part: BreakEditPart) => `/break/${id}/edit/${part}`,
  breakReflect: (id: Id) => `/break/${id}/reflect`,
  breakContract: (id: Id) => `/break/${id}/contract`,
  identities: '/identities',
  identity: (id: Id) => `/identities/${id}`,
  settings: '/settings',
  importFlow: '/settings/import',
  reminder: '/settings/reminder',
  editDay: '/edit-day',
  editDayRate: '/edit-day/rate',
  about: '/about',
  aboutCard: (slug: string) => `/about/${slug}`,
  /** v1.2 (SPEC §14.2). '/review' only redirects: to the current review week, or to Bản thân. */
  review: '/review',
  /** R1 for the week starting on that Monday. */
  reviewWeek: (week: DateKey) => `/review/${week}`,
  /** S1 and S2 of the Scorecard re-run; S3 shows one stored run. */
  rerun: '/scorecard/again',
  rerunRate: '/scorecard/again/rate',
  scorecardRun: (id: Id) => `/scorecard/runs/${id}`,
  onboarding: {
    welcome: '/onboarding',
    list: '/onboarding/list',
    identity: '/onboarding/identity',
    rate: '/onboarding/rate',
    summary: '/onboarding/summary',
  },
} as const;

// Each in-app push records its depth in history.state, so a sheet opened from a deep link
// (depth 0) closes with a replace instead of leaving the app. Callers may carry extra keys in the
// state (e.g. the wizard's `wizardBase`, the depth it was opened from).
export type NavState = { nepDepth?: number } & Record<string, unknown>;

/** The path of Hôm nay or Cả ngày, whichever was last on screen: where a flow opened from it returns to. */
export const basePath = (): string => paths[useUIStore.getState().dayBase];

export const navState = (): NavState => {
  const s: unknown = window.history.state;
  return s && typeof s === 'object' ? (s as NavState) : {};
};
export const depthNow = (): number => navState().nepDepth ?? 0;

export interface Nav {
  /** Push (or replace) `path`. `state` is merged into the history entry; nepDepth is managed here. */
  go: (path: string, opts?: { replace?: boolean; state?: Record<string, unknown> }) => void;
  /** history.back() when there is in-app history, else replace with `fallback` (default '/'). */
  back: (fallback?: string) => void;
  /** Pop history back to `depth` (an earlier depthNow()), then run `then` once the pop has landed.
   *  With no history to pop, `then` runs right away. Used to leave multi-step flows in one move. */
  unwind: (depth: number, then: () => void) => void;
}

export function useNav(): Nav {
  const [, navigate] = useLocation();
  const go = useCallback<Nav['go']>(
    (path, opts) => {
      const replace = opts?.replace === true;
      const nepDepth = replace ? depthNow() : depthNow() + 1;
      navigate(path, { replace, state: { ...opts?.state, nepDepth } });
    },
    [navigate],
  );
  const back = useCallback<Nav['back']>(
    (fallback = paths.home) => {
      if (depthNow() > 0) window.history.back();
      else navigate(fallback, { replace: true, state: { nepDepth: 0 } });
    },
    [navigate],
  );
  const unwind = useCallback<Nav['unwind']>((depth, then) => {
    const n = depthNow() - depth;
    if (n <= 0) {
      then();
      return;
    }
    const onPop = () => {
      window.removeEventListener('popstate', onPop);
      then();
    };
    window.addEventListener('popstate', onPop);
    window.history.go(-n);
  }, []);
  return { go, back, unwind };
}
