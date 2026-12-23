import { create } from 'zustand';
import type { DateKey, Feel, Id } from '../domain/types';

// Transient UI state that survives route changes but is never persisted.

export interface ToastAction {
  label: string;
  onClick: () => void;
  /** Marks a "Hoàn tác" action bound to appStore's undo snapshot. It is dropped from the toast as
   *  soon as that snapshot is gone (an unlabelled change cleared it), so it never does nothing. */
  undo?: true;
}
/** The check-off toast's feel choices (SPEC §14.4 T1). ToastView reads the pressed choice from the
 *  check-in (feelOn) and hides the group once that check-in is no longer done. A choice never
 *  dismisses the toast; tapping the pressed one calls onPick(null). */
export interface ToastChoices {
  habitId: Id;
  date: DateKey;
  onPick: (f: Feel | null) => void;
}
/** What a toast reports, by colour and icon (2026-10-24: one neutral colour did not say whether
 *  something worked). 'success' is the default; 'error' for what failed; 'info' for a notice that is
 *  neither (a limit reached, a redirect, an update). */
export type ToastTone = 'success' | 'error' | 'info';

export interface Toast {
  id: number;
  text: string;
  tone: ToastTone;
  actions?: ToastAction[]; // at most 2
  choices?: ToastChoices;
  durationMs: number; // 5000 for plain toasts, 10000 when there are actions or choices
}

/** A confirm dialog requested from code that has no screen of its own (e.g. a hook).
 *  Rendered once by ConfirmHost in AppShell. Actions close it before running. */
export interface ConfirmRequest {
  id: number;
  title: string;
  body?: string;
  actions: { label: string; onClick: () => void; variant?: 'primary' | 'secondary' | 'text' }[];
}

/** The two screens a sheet opens over: Hôm nay (paths.home) and Cả ngày (paths.today). */
export type DayBase = 'home' | 'today';

interface UIState {
  /** The one of the two last on screen: a sheet's route does not say which one it was opened from. */
  dayBase: DayBase;
  /** One toast at a time; a new one replaces the current. */
  toast: Toast | null;
  confirm: ConfirmRequest | null;
  /** Collapsed-run keys the user expanded this session. */
  expandedRuns: ReadonlySet<string>;
  /** Habit just created by the wizard; TodayScreen plays the insertion moment once, then clears it. */
  insertion: { habitId: Id } | null;
  /** Entry whose break plan was just started: TodayScreen scrolls its row to 40% and focuses its
   *  AvoidControl once, then clears it (SPEC §13.2 History). */
  planStarted: { entryId: Id } | null;
  /** Plan ended in this session: its sheet shows the dependents block right after ending. */
  justEndedPlanId: Id | null;
  /** Set when a new service worker is waiting; calling it reloads into the new version. */
  updateReady: (() => void) | null;
  /** Bumped by a tap on Cả ngày's tab while on it: TodayScreen moves between the now line and the top
   *  (SPEC §3). A count, so two taps in a row are two requests. */
  todayJump: number;
}

export const useUIStore = create<UIState>(() => ({
  dayBase: 'home',
  toast: null,
  confirm: null,
  expandedRuns: new Set<string>(),
  insertion: null,
  planStarted: null,
  justEndedPlanId: null,
  updateReady: null,
  todayJump: 0,
}));

let nextId = 1;

export function showToast(t: {
  text: string;
  tone?: ToastTone;
  actions?: ToastAction[];
  choices?: ToastChoices;
  durationMs?: number;
}): number {
  const id = nextId++;
  // Actionable toasts stay longer so an undo, or a feel choice, is still reachable by keyboard and
  // screen reader.
  const durationMs = t.durationMs ?? (t.actions?.length || t.choices ? 10_000 : 5000);
  useUIStore.setState({
    toast: { id, text: t.text, tone: t.tone ?? 'success', actions: t.actions, choices: t.choices, durationMs },
  });
  return id;
}

export function dismissToast(id?: number): void {
  const cur = useUIStore.getState().toast;
  if (cur && (id === undefined || cur.id === id)) useUIStore.setState({ toast: null });
}

/** Removes undo-bound actions from the current toast; dismisses it when nothing is left. A toast with
 *  feel choices stays: the check-in they rate is still there, only its undo is gone (SPEC §14.4). */
export function dropUndoActions(): void {
  const cur = useUIStore.getState().toast;
  if (!cur?.actions?.some((a) => a.undo)) return;
  const rest = cur.actions.filter((a) => !a.undo);
  useUIStore.setState({ toast: rest.length || cur.choices ? { ...cur, actions: rest } : null });
}

export function askConfirm(req: Omit<ConfirmRequest, 'id'>): number {
  const id = nextId++;
  useUIStore.setState({ confirm: { ...req, id } });
  return id;
}

export function closeConfirm(id?: number): void {
  const cur = useUIStore.getState().confirm;
  if (cur && (id === undefined || cur.id === id)) useUIStore.setState({ confirm: null });
}

export function expandRun(key: string): void {
  const next = new Set(useUIStore.getState().expandedRuns);
  next.add(key);
  useUIStore.setState({ expandedRuns: next });
}

export function setInsertion(habitId: Id | null): void {
  useUIStore.setState({ insertion: habitId ? { habitId } : null });
}

export function setPlanStarted(entryId: Id | null): void {
  useUIStore.setState({ planStarted: entryId ? { entryId } : null });
}

export function setJustEndedPlan(planId: Id | null): void {
  useUIStore.setState({ justEndedPlanId: planId });
}

export function setUpdateReady(reload: (() => void) | null): void {
  useUIStore.setState({ updateReady: reload });
}

export function requestTodayJump(): void {
  useUIStore.setState((s) => ({ todayJump: s.todayJump + 1 }));
}

export function setDayBase(dayBase: DayBase): void {
  if (useUIStore.getState().dayBase !== dayBase) useUIStore.setState({ dayBase });
}
