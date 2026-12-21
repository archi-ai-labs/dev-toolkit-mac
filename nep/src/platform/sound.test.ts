import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

// A Web Audio stand-in that counts what each cue starts. jsdom has no AudioContext of its own.
const param = () => ({
  value: 0,
  setValueAtTime: vi.fn(),
  linearRampToValueAtTime: vi.fn(),
  exponentialRampToValueAtTime: vi.fn(),
  setValueCurveAtTime: vi.fn(),
});
const node = () => ({ connect: vi.fn() });

let made = 0;
let sources = 0;
class FakeContext {
  currentTime = 0;
  sampleRate = 800;
  state = 'running';
  destination = {};
  constructor() {
    made++;
  }
  createGain = () => ({ ...node(), gain: param() });
  createBiquadFilter = () => ({ ...node(), type: '', frequency: param(), Q: param(), gain: param() });
  createOscillator = () => ({ ...node(), frequency: param(), start: vi.fn(), stop: vi.fn() });
  createBufferSource = () => ({
    ...node(),
    buffer: null,
    loop: false,
    start: () => void sources++,
    stop: vi.fn(),
  });
  createBuffer = (_channels: number, length: number) => {
    const data = new Float32Array(length);
    return { getChannelData: () => data };
  };
  resume = vi.fn();
}

const load = async () => {
  vi.resetModules();
  return import('./sound');
};

beforeEach(() => {
  made = 0;
  sources = 0;
});

afterEach(() => {
  vi.unstubAllGlobals();
  delete (navigator as unknown as Record<string, unknown>).audioSession;
});

describe('playCue', () => {
  it('does nothing without Web Audio, and says so', async () => {
    const { playCue, canPlaySound } = await load();
    expect(canPlaySound()).toBe(false);
    expect(() => playCue('stroke', true)).not.toThrow();
  });

  it('starts no audio while sounds are off', async () => {
    vi.stubGlobal('AudioContext', FakeContext);
    const { playCue } = await load();
    playCue('square', false);
    expect(made).toBe(0);
  });

  it('opens one ambient session and draws one stroke per tally line', async () => {
    vi.stubGlobal('AudioContext', FakeContext);
    const session = { type: 'auto' };
    Object.defineProperty(navigator, 'audioSession', { configurable: true, value: session });
    const { playCue, canPlaySound } = await load();
    expect(canPlaySound()).toBe(true);
    playCue('stroke', true);
    expect(sources).toBe(1);
    playCue('square', true);
    expect(sources).toBe(6);
    playCue('check', true);
    playCue('erase', true);
    playCue('dropLow', true, 380);
    expect(sources).toBe(10);
    expect(made).toBe(1);
    expect(session.type).toBe('ambient');
  });

  it('swallows a browser that refuses audio', async () => {
    vi.stubGlobal(
      'AudioContext',
      class {
        constructor() {
          throw new Error('NotAllowedError');
        }
      },
    );
    const { playCue } = await load();
    expect(() => playCue('stroke', true)).not.toThrow();
  });
});
