import { useEffect, type RefObject } from 'react';
import { prefersReducedMotion } from '../../platform/env';
import { useAppStore } from '../../store/appStore';
import { setInsertion, useUIStore } from '../../store/uiStore';
import { findEntryEl, findHabitEl, scrollToFraction } from './scroll';

// The one orchestrated moment (SPEC §9 Motion), played once after "Bắt đầu" creates a habit:
//   1. scroll the anchor to 35% height, 2. rows below translate open by the new row's height,
//   3. the branch path draws, 4. the new row fades in with "mới".
// Steps overlap slightly so the whole moment ends inside --dur-orchestrated-max (800 ms).
// Input is never blocked: any pointerdown, keydown or wheel jumps to the final state.

export const INSERTION_STEPS = {
  scroll: { delay: 0, duration: 240 }, // --dur-open
  open: { delay: 200, duration: 240 }, // --dur-open
  branch: { delay: 440, duration: 180 },
  fade: { delay: 620, duration: 160 },
} as const;
export const INSERTION_CAP_MS = 800;
export const REDUCED_FADE_MS = 100;
const EASE_OUT = 'cubic-bezier(.2, .8, .2, 1)';
const INTERRUPTS = ['pointerdown', 'keydown', 'wheel'] as const;

export interface InsertionHandle {
  /** Jump to the final state and report completion (onDone). Idempotent. */
  finish: () => void;
  /** Remove every effect without reporting completion (unmount, StrictMode re-run). */
  cancel: () => void;
}

export interface InsertionOptions {
  /** The new habit row (<li>). Its children marked data-insert-part="branch" | "body" are animated. */
  row: HTMLElement;
  /** The row the new habit hangs off; falls back to the new row itself. */
  anchor?: HTMLElement | null;
  reducedMotion: boolean;
  onDone: () => void;
}

export function playInsertion(opts: InsertionOptions): InsertionHandle {
  const { row, reducedMotion, onDone } = opts;
  const animations: Animation[] = [];
  let settled = false;

  const animate = (el: Element, keyframes: Keyframe[], timing: KeyframeAnimationOptions) => {
    // Without the Web Animations API the row simply appears in place.
    if (typeof el.animate !== 'function') return;
    animations.push(el.animate(keyframes, { easing: EASE_OUT, fill: 'backwards', ...timing }));
  };

  scrollToFraction(opts.anchor ?? row, 0.35, !reducedMotion);

  if (reducedMotion) {
    animate(row, [{ opacity: 0 }, { opacity: 1 }], { duration: REDUCED_FADE_MS, easing: 'linear' });
  } else {
    const height = row.getBoundingClientRect().height;
    for (let sib = row.nextElementSibling; sib; sib = sib.nextElementSibling) {
      animate(sib, [{ transform: `translateY(${-height}px)` }, { transform: 'none' }], INSERTION_STEPS.open);
    }
    const branch = row.querySelector('[data-insert-part="branch"]');
    if (branch) {
      // Reveal from the spine outwards, which reads as the branch being drawn.
      animate(branch, [{ clipPath: 'inset(0 100% 100% 0)' }, { clipPath: 'inset(0 0 0 0)' }], INSERTION_STEPS.branch);
    }
    const body = row.querySelector('[data-insert-part="body"]') ?? row;
    animate(body, [{ opacity: 0 }, { opacity: 1 }], INSERTION_STEPS.fade);
  }

  const removeEffects = () => {
    clearTimeout(timer);
    for (const type of INTERRUPTS) document.removeEventListener(type, onInput, true);
    // fill: 'backwards' means a cancelled animation leaves the element at its natural, final style.
    for (const a of animations) a.cancel();
  };
  const finish = () => {
    if (settled) return;
    settled = true;
    removeEffects();
    onDone();
  };
  const cancel = () => {
    if (settled) return;
    settled = true;
    removeEffects();
  };
  function onInput() {
    finish();
  }

  const timer = setTimeout(finish, reducedMotion ? REDUCED_FADE_MS : INSERTION_CAP_MS);
  for (const type of INTERRUPTS) document.addEventListener(type, onInput, { capture: true, passive: true });
  return { finish, cancel };
}

/** Plays useUIStore().insertion once over the rendered timeline, then clears it (setInsertion(null)). */
export function useInsertionMoment(listRef: RefObject<HTMLElement | null>): void {
  const insertion = useUIStore((s) => s.insertion);

  useEffect(() => {
    if (!insertion) return;
    const list = listRef.current;
    const row = list ? findHabitEl(list, insertion.habitId) : null;
    if (!list || !row) {
      // Nothing to show (e.g. the habit is not on today's timeline): never leave the flag dangling.
      setInsertion(null);
      return;
    }
    const habit = useAppStore.getState().data.habits[insertion.habitId];
    const anchor = habit
      ? habit.anchor.type === 'entry'
        ? findEntryEl(list, habit.anchor.id)
        : findHabitEl(list, habit.anchor.id)
      : null;
    const handle = playInsertion({
      row,
      anchor,
      reducedMotion: prefersReducedMotion(),
      onDone: () => setInsertion(null),
    });
    // Cancel (not finish) on cleanup: under StrictMode the effect re-runs and must replay from the start.
    return handle.cancel;
  }, [insertion, listRef]);
}
