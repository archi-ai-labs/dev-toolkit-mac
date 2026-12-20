// A pencil on paper (SPEC §9 "Sound"), made in the browser with Web Audio: nothing to download, and a
// no-op where Web Audio is missing. Each cue is short and quiet. On iOS the audio session is
// 'ambient', so the silent switch mutes the cues and music already playing keeps going.

export type Cue =
  /** One tally stroke: a habit logged. */
  | 'stroke'
  /** Four sides and the diagonal: the last habit still waiting today was logged. */
  | 'square'
  /** A short stroke down and a longer one up: an avoidance logged. */
  | 'check'
  /** An eraser rubbed back and forth: a log taken back, or "Hoàn tác". */
  | 'erase'
  /** A card landing in a jar, then a short stroke: higher, middle or lower by the jar. */
  | 'dropHigh'
  | 'dropMid'
  | 'dropLow';

/** An HB lead, picked on 2026-10-28 over a soft 2B and a hard 2H. `rough` is how much the paper's
 *  grain shakes the loudness; `crackle` how often a fibre snaps under the lead (per sample). */
const LEAD = { rough: 0.72, crackle: 0.0018, highpass: 1200, peak: 3500, lowpass: 8000 };
const VOLUME = 0.75;

interface Out {
  ctx: AudioContext;
  out: GainNode;
}

let audio: Out | null = null;
let grain: AudioBuffer | null = null;

type AudioCtor = typeof AudioContext;

function audioCtor(): AudioCtor | undefined {
  const g = globalThis as { AudioContext?: AudioCtor; webkitAudioContext?: AudioCtor };
  return g.AudioContext ?? g.webkitAudioContext;
}

export function canPlaySound(): boolean {
  return typeof audioCtor() === 'function';
}

/** Made on the first cue, which always follows a tap: browsers only start audio from a gesture. */
function output(): Out | null {
  if (audio) {
    if (audio.ctx.state === 'suspended') void audio.ctx.resume();
    return audio;
  }
  const Ctor = audioCtor();
  if (typeof Ctor !== 'function') return null;
  const session = typeof navigator === 'undefined' ? undefined : (navigator as { audioSession?: { type: string } }).audioSession;
  if (session) session.type = 'ambient';
  const ctx = new Ctor();
  const out = ctx.createGain();
  out.gain.value = VOLUME;
  out.connect(ctx.destination);
  audio = { ctx, out };
  return audio;
}

/** One second of paper: noise whose loudness jumps every 0.4–2.4 ms (the fibres passing under the lead),
 *  with a rare louder crackle. Every stroke plays a stretch of it. */
function paper(ctx: AudioContext): AudioBuffer {
  if (grain) return grain;
  const n = ctx.sampleRate;
  const buffer = ctx.createBuffer(1, n, n);
  const a = buffer.getChannelData(0);
  let level = 1;
  let next = 0;
  let peak = 0;
  for (let i = 0; i < n; i++) {
    if (i >= next) {
      level = 1 - LEAD.rough + Math.random() * LEAD.rough * 1.6;
      next = i + Math.floor(n * (0.0004 + Math.random() * 0.002));
    }
    let v = (Math.random() * 2 - 1) * level;
    if (Math.random() < LEAD.crackle) v += (Math.random() * 2 - 1) * 3;
    a[i] = v;
    peak = Math.max(peak, Math.abs(v));
  }
  for (let i = 0; i < n; i++) a[i] = (a[i] ?? 0) / peak;
  grain = buffer;
  return buffer;
}

function filter(ctx: AudioContext, type: BiquadFilterType, frequency: number): BiquadFilterNode {
  const f = ctx.createBiquadFilter();
  f.type = type;
  f.frequency.value = frequency;
  return f;
}

/** The paper through the lead's filters, silent until a cue shapes its gain. */
function lead({ ctx, out }: Out) {
  const src = ctx.createBufferSource();
  src.buffer = paper(ctx);
  src.loop = true;
  const highpass = filter(ctx, 'highpass', LEAD.highpass);
  const peak = filter(ctx, 'peaking', LEAD.peak);
  peak.Q.value = 0.9;
  peak.gain.value = 7;
  const lowpass = filter(ctx, 'lowpass', LEAD.lowpass);
  const gain = ctx.createGain();
  gain.gain.value = 0;
  src.connect(highpass);
  highpass.connect(peak);
  peak.connect(lowpass);
  lowpass.connect(gain);
  gain.connect(out);
  return { src, highpass, peak, lowpass, gain };
}

const curve = (n: number, f: (x: number) => number) => Float32Array.from({ length: n }, (_, i) => f(i / (n - 1)));

/** The lead touching down: a low knock of 35 ms. */
function touch({ ctx, out }: Out, t: number) {
  const osc = ctx.createOscillator();
  const gain = ctx.createGain();
  osc.frequency.setValueAtTime(260, t);
  osc.frequency.exponentialRampToValueAtTime(120, t + 0.03);
  gain.gain.setValueAtTime(0.0001, t);
  gain.gain.linearRampToValueAtTime(0.22, t + 0.002);
  gain.gain.exponentialRampToValueAtTime(0.0001, t + 0.035);
  osc.connect(gain);
  gain.connect(out);
  osc.start(t);
  osc.stop(t + 0.05);
}

/** A stroke of `d` seconds: loudest mid-stroke, where the hand is fastest, and brighter there too.
 *  `bright` scales the lead's peak (above 1 sounds lighter, below 1 heavier). */
function stroke(o: Out, t: number, d: number, bright = 1) {
  const l = lead(o);
  l.gain.gain.setValueCurveAtTime(curve(64, (x) => 0.9 * Math.sqrt(Math.sin(Math.PI * x)) * (0.85 + 0.15 * Math.random())), t, d);
  l.peak.frequency.setValueCurveAtTime(curve(32, (x) => LEAD.peak * bright * (0.8 + 0.4 * Math.sin(Math.PI * x))), t, d);
  l.src.start(t, Math.random() * 0.5);
  l.src.stop(t + d + 0.03);
  touch(o, t);
}

function erase(o: Out, t: number) {
  const l = lead(o);
  const d = 0.34;
  // Rubber is duller than graphite: the same paper, lower and narrower.
  l.highpass.frequency.value = 280;
  l.peak.frequency.value = 1100;
  l.peak.gain.value = 4;
  l.lowpass.frequency.value = 2600;
  // Four rubs back and forth.
  l.gain.gain.setValueCurveAtTime(
    curve(96, (x) => 0.95 * Math.sin(Math.PI * x) ** 0.6 * (0.3 + 0.7 * Math.abs(Math.sin(x * Math.PI * 4)))),
    t,
    d,
  );
  l.src.start(t, Math.random() * 0.5);
  l.src.stop(t + d + 0.03);
}

/** A card landing: a soft thud falling from 420 to 140 Hz in 90 ms. */
function thud({ ctx, out }: Out, t: number) {
  const osc = ctx.createOscillator();
  const gain = ctx.createGain();
  osc.frequency.setValueAtTime(420, t);
  osc.frequency.exponentialRampToValueAtTime(140, t + 0.09);
  gain.gain.setValueAtTime(0.0001, t);
  gain.gain.linearRampToValueAtTime(0.5, t + 0.005);
  gain.gain.exponentialRampToValueAtTime(0.0001, t + 0.09);
  osc.connect(gain);
  gain.connect(out);
  osc.start(t);
  osc.stop(t + 0.12);
}

/** Sides of 150 ms, 40 ms apart, then a diagonal of 220 ms: the tally square drawn at a writing pace. */
const SQUARE_SIDES = [0, 0.19, 0.38, 0.57];

const CUES: Record<Cue, (o: Out, t: number) => void> = {
  stroke: (o, t) => stroke(o, t, 0.15),
  square: (o, t) => {
    for (const at of SQUARE_SIDES) stroke(o, t + at, 0.15);
    stroke(o, t + 0.78, 0.22);
  },
  check: (o, t) => {
    stroke(o, t, 0.07, 0.9);
    stroke(o, t + 0.1, 0.14, 1.1);
  },
  erase,
  dropHigh: (o, t) => {
    thud(o, t);
    stroke(o, t + 0.06, 0.06, 1.3);
  },
  dropMid: (o, t) => {
    thud(o, t);
    stroke(o, t + 0.06, 0.06, 1);
  },
  dropLow: (o, t) => {
    thud(o, t);
    stroke(o, t + 0.06, 0.06, 0.75);
  },
};

/** Plays `cue` when sounds are on (`settings.sound`); `delayMs` lines it up with an animation that
 *  lands later. Never throws: a missed sound is harmless. */
export function playCue(cue: Cue, enabled: boolean, delayMs = 0): void {
  if (!enabled) return;
  try {
    const o = output();
    if (!o) return;
    CUES[cue](o, o.ctx.currentTime + 0.02 + delayMs / 1000);
  } catch {
    // A browser may refuse audio (policy, no output device); the tap still did its work.
  }
}
