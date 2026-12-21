import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { INSERTION_CAP_MS, INSERTION_STEPS, playInsertion, REDUCED_FADE_MS } from './insertion';

interface FakeAnimation {
  el: Element;
  keyframes: Keyframe[];
  timing: KeyframeAnimationOptions;
  cancel: ReturnType<typeof vi.fn>;
}

let animations: FakeAnimation[] = [];
const realAnimate = Element.prototype.animate;

function list(): { row: HTMLElement; anchor: HTMLElement; below: HTMLElement[] } {
  document.body.innerHTML = `
    <ol>
      <li id="anchor"></li>
      <li id="row"><span data-insert-part="branch"></span><div data-insert-part="body"></div></li>
      <li id="b1"></li>
      <li id="b2"></li>
    </ol>`;
  const get = (id: string) => document.getElementById(id) as HTMLElement;
  return { row: get('row'), anchor: get('anchor'), below: [get('b1'), get('b2')] };
}

beforeEach(() => {
  vi.useFakeTimers();
  animations = [];
  Element.prototype.animate = function animate(this: Element, keyframes, timing) {
    const a: FakeAnimation = {
      el: this,
      keyframes: keyframes as Keyframe[],
      timing: timing as KeyframeAnimationOptions,
      cancel: vi.fn(),
    };
    animations.push(a);
    return a as unknown as Animation;
  } as Element['animate'];
});

afterEach(() => {
  vi.useRealTimers();
  Element.prototype.animate = realAnimate;
  document.body.innerHTML = '';
});

describe('insertion moment', () => {
  it('fits every step inside the 800 ms cap', () => {
    const ends = Object.values(INSERTION_STEPS).map((s) => s.delay + s.duration);
    expect(Math.max(...ends)).toBeLessThanOrEqual(INSERTION_CAP_MS);
    // Order: scroll, open, branch, fade.
    expect(INSERTION_STEPS.open.delay).toBeLessThan(INSERTION_STEPS.branch.delay);
    expect(INSERTION_STEPS.branch.delay).toBeLessThan(INSERTION_STEPS.fade.delay);
  });

  it('opens the rows below, draws the branch, then fades the row in', () => {
    const { row, anchor, below } = list();
    const onDone = vi.fn();
    playInsertion({ row, anchor, reducedMotion: false, onDone });

    const targets = animations.map((a) => a.el);
    expect(targets).toEqual(expect.arrayContaining([...below, row.querySelector('[data-insert-part="branch"]')]));
    expect(targets).toContain(row.querySelector('[data-insert-part="body"]'));
    // Nothing above the new row moves.
    expect(targets).not.toContain(anchor);

    vi.advanceTimersByTime(INSERTION_CAP_MS);
    expect(onDone).toHaveBeenCalledTimes(1);
    expect(animations.every((a) => a.cancel.mock.calls.length === 1)).toBe(true);
  });

  it.each(['pointerdown', 'keydown', 'wheel'])('finishes instantly on %s and never blocks input', (type) => {
    const { row } = list();
    const onDone = vi.fn();
    playInsertion({ row, reducedMotion: false, onDone });
    const event = new Event(type, { bubbles: true, cancelable: true });
    document.body.dispatchEvent(event);
    expect(event.defaultPrevented).toBe(false);
    expect(onDone).toHaveBeenCalledTimes(1);
    expect(animations.every((a) => a.cancel.mock.calls.length === 1)).toBe(true);
    // Later input or the cap timer does not report twice.
    document.body.dispatchEvent(new Event(type, { bubbles: true }));
    vi.advanceTimersByTime(INSERTION_CAP_MS);
    expect(onDone).toHaveBeenCalledTimes(1);
  });

  it('is only a short fade under reduced motion', () => {
    const { row, below } = list();
    const onDone = vi.fn();
    playInsertion({ row, reducedMotion: true, onDone });
    expect(animations).toHaveLength(1);
    expect(animations[0]?.el).toBe(row);
    expect(animations[0]?.keyframes).toEqual([{ opacity: 0 }, { opacity: 1 }]);
    expect(animations.some((a) => below.includes(a.el as HTMLElement))).toBe(false);
    vi.advanceTimersByTime(REDUCED_FADE_MS);
    expect(onDone).toHaveBeenCalledTimes(1);
  });

  it('cancel removes the effects without reporting completion', () => {
    const { row } = list();
    const onDone = vi.fn();
    const handle = playInsertion({ row, reducedMotion: false, onDone });
    handle.cancel();
    vi.advanceTimersByTime(INSERTION_CAP_MS);
    document.body.dispatchEvent(new Event('pointerdown', { bubbles: true }));
    expect(onDone).not.toHaveBeenCalled();
    expect(animations.every((a) => a.cancel.mock.calls.length === 1)).toBe(true);
  });
});
