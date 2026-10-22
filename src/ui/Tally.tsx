import { useId, useLayoutEffect, useMemo, useRef, useState, type ReactNode, type Ref } from 'react';
import { strokeJitter, tallyLayout } from '../domain/votes';
import type { TallySize, TallyStroke, TodayState } from '../domain/types';
import { cx } from './cx';
import styles from './Tally.module.css';

const PER_GROUP = 5;
/** One minor ô-li cell between the last group and the count written after it (.count margin). */
const COUNT_GAP = 8;
/** Room under the last row for the round caps. */
const BOTTOM_PAD = 4;

/** Row 0's square top and the distance between rows. Every value lands on an ô-li line (.grid draws
 *  lines at y ≡ 4 mod 8, majors every 32px from y = 4). The strip follows SPEC §9 (y 4–20 of its
 *  24px line); block and field squares sit on the major lines, like letters in the notebook. */
const ROW: Record<TallySize, { top: number; pitch: number }> = {
  strip: { top: 4, pitch: 24 },
  block: { top: 20, pitch: 32 },
  field: { top: 12, pitch: 32 },
};

/** Unit-square segments in the order a hand draws them: left, top, right, bottom (sides top-down
 *  and left-right), then the diagonal from bottom-left to top-right. */
const SEGMENTS: readonly (readonly [number, number, number, number])[] = [
  [0, 0, 0, 1],
  [0, 0, 1, 0],
  [1, 0, 1, 1],
  [0, 1, 1, 1],
  [0, 1, 1, 0],
];

const round = (n: number) => Math.round(n * 100) / 100;

/** One stroke: the segment turned by its jitter about its midpoint, scaled, and bowed a hair in the
 *  direction it leans (a wrist moves in an arc). Deterministic per check-in key. */
function strokePath(x0: number, y0: number, side: number, segment: number, seed: string): string {
  const [ax, ay, bx, by] = SEGMENTS[segment % PER_GROUP] ?? [0, 0, 0, 1];
  const { angleDeg, lengthScale } = strokeJitter(seed);
  const mx = x0 + ((ax + bx) / 2) * side;
  const my = y0 + ((ay + by) / 2) * side;
  const hx = ((bx - ax) / 2) * side * lengthScale;
  const hy = ((by - ay) / 2) * side * lengthScale;
  const a = (angleDeg * Math.PI) / 180;
  const rx = hx * Math.cos(a) - hy * Math.sin(a);
  const ry = hx * Math.sin(a) + hy * Math.cos(a);
  const len = Math.hypot(rx, ry) || 1;
  const bow = (angleDeg / 4) * 0.6 * (side / 16);
  const cx0 = mx + (-ry / len) * bow;
  const cy0 = my + (rx / len) * bow;
  return `M${round(mx - rx)} ${round(my - ry)}Q${round(cx0)} ${round(cy0)} ${round(mx + rx)} ${round(my + ry)}`;
}

/** The one memorable element: hand-feeling Mực tím strokes on an ô-li grid, grouped as four sides of
 *  a square then a diagonal (SPEC §1, §8.6, §9 "Tally SVG"). Width is measured from the container
 *  (ResizeObserver) unless given. role="img" with `label`. The stroke whose key === `drawKey`
 *  animates stroke-dashoffset over --dur-stroke (a 100ms fade under reduced motion).
 *
 *  ink="pencil" draws the same strokes hollow in Chì with no grid: an outer 4px Chì group, then an
 *  inner 1.5px group in var(--tally-surface), the colour of the surface behind it (paper, or the
 *  sheet inside an overlay).
 *
 *  Groups count from the first stroke passed, so a finished square never changes; when the strokes
 *  do not fit, the oldest whole groups are left out (`hiddenLabel(hidden)` is then shown above). */
export interface TallyProps {
  strokes: readonly TallyStroke[];
  /** 'violet' (default): votes in Mực tím on the ô-li grid. 'pencil': avoidances of a break plan, hollow
   *  Chì strokes with no grid and a Chì count (SPEC §13.5 "Hollow strokes"). */
  ink?: 'violet' | 'pencil';
  size: TallySize;
  label: string;
  width?: number;
  drawKey?: string;
  /** Strip: written on the line right after the strokes ("23 phiếu", Nhỏ, in the ink's colour); the
   *  strip keeps room for it. Block and field: shown under the strokes. */
  count?: ReactNode;
  /** Text for the strokes left out, e.g. (n) => vi.identities.hiddenVotes(n). */
  hiddenLabel?: (hidden: number) => ReactNode;
}
export function Tally({ strokes, ink = 'violet', size, label, width, drawKey, count, hiddenLabel }: TallyProps) {
  const pencil = ink === 'pencil';
  const lineRef = useRef<HTMLDivElement>(null);
  const countRef = useRef<HTMLSpanElement>(null);
  const [measured, setMeasured] = useState<{ line: number; count: number } | null>(null);
  const hasCount = count !== undefined && count !== null && count !== false;
  const inlineCount = size === 'strip' && hasCount;

  useLayoutEffect(() => {
    const line = lineRef.current;
    if (!line) return;
    const measure = () => {
      const next = { line: line.clientWidth, count: countRef.current?.offsetWidth ?? 0 };
      setMeasured((prev) => (prev && prev.line === next.line && prev.count === next.count ? prev : next));
    };
    measure();
    if (typeof ResizeObserver === 'undefined') return;
    const observer = new ResizeObserver(measure);
    observer.observe(line);
    if (countRef.current) observer.observe(countRef.current);
    return () => observer.disconnect();
  }, [inlineCount]);

  const lineWidth = width ?? measured?.line;
  const available =
    lineWidth === undefined ? undefined : lineWidth - (inlineCount ? (measured?.count ?? 0) + COUNT_GAP : 0);

  const drawing = useMemo(() => {
    if (available === undefined) return null;
    const layout = tallyLayout(strokes.length, Math.max(0, available), size);
    const perRow = Math.max(1, layout.groupsPerRow);
    const groups = Math.ceil(strokes.length / PER_GROUP);
    const slots = layout.hidden > 0 ? perRow * Math.max(1, layout.rows) : groups;
    const firstGroup = Math.max(0, groups - slots);
    const shownGroups = groups - firstGroup;
    const rows = Math.max(1, Math.ceil(shownGroups / perRow));
    const { top, pitch: rowPitch } = ROW[size];
    const inset = layout.pitch - layout.side;

    const paths = strokes.slice(firstGroup * PER_GROUP).map((s, n) => {
      const g = Math.floor(n / PER_GROUP);
      const x0 = (g % perRow) * layout.pitch + inset;
      const y0 = top + Math.floor(g / perRow) * rowPitch;
      return { key: s.key, d: strokePath(x0, y0, layout.side, n, s.key) };
    });

    return {
      paths,
      hidden: firstGroup * PER_GROUP,
      svgWidth: (rows > 1 ? perRow : shownGroups) * layout.pitch,
      height: top + layout.side + (rows - 1) * rowPitch + BOTTOM_PAD,
    };
  }, [strokes, available, size]);

  const height = drawing?.height ?? ROW[size].top + (size === 'field' ? 24 : 16) + BOTTOM_PAD;
  const svgWidth = drawing?.svgWidth ?? 0;

  return (
    <div
      className={cx(styles.tally, styles[size], pencil && styles.pencil)}
      style={width === undefined ? undefined : { inlineSize: width }}
    >
      {drawing && drawing.hidden > 0 && hiddenLabel && <p className={styles.hidden}>{hiddenLabel(drawing.hidden)}</p>}
      <div ref={lineRef} className={styles.line} style={{ blockSize: height }}>
        {!pencil && <div className={cx(styles.grid, styles.fill)} aria-hidden="true" />}
        <svg
          className={styles.svg}
          role="img"
          aria-label={label}
          width={svgWidth}
          height={height}
          viewBox={`0 0 ${svgWidth} ${height}`}
          focusable="false"
        >
          {pencil ? (
            // Every outline before every core: where strokes cross, the cores cover the outlines
            // underneath, so overlapping strokes read as one continuous outline (SPEC §13.5).
            <>
              <g className={styles.hollowOuter} data-layer="outer">
                <HollowLayer paths={drawing?.paths} drawKey={drawKey} />
              </g>
              <g className={styles.hollowInner} data-layer="inner">
                <HollowLayer paths={drawing?.paths} drawKey={drawKey} />
              </g>
            </>
          ) : (
            drawing?.paths.map((p) =>
              p.key === drawKey ? (
                <path key={p.key} d={p.d} pathLength={1} className={cx(styles.stroke, styles.draw)} data-drawing="" />
              ) : (
                <path key={p.key} d={p.d} className={styles.stroke} />
              ),
            )
          )}
        </svg>
        {inlineCount && (
          <span ref={countRef} className={styles.count}>
            {count}
          </span>
        )}
      </div>
      {hasCount && !inlineCount && <div className={styles.countBelow}>{count}</div>}
    </div>
  );
}

/** One group of a hollow (pencil) tally: the same paths in both groups, colour and width come from the
 *  <g>. The newest stroke draws in both groups at once, so its outline and core grow together. */
function HollowLayer({ paths, drawKey }: { paths: readonly { key: string; d: string }[] | undefined; drawKey?: string }) {
  return paths?.map((p) =>
    p.key === drawKey ? (
      <path key={p.key} d={p.d} pathLength={1} className={styles.draw} data-drawing="" />
    ) : (
      <path key={p.key} d={p.d} />
    ),
  );
}

/** 28px visible shape per state centred in a 48×48 hit area (SPEC §4 T1 "Check control shapes").
 *  aria-pressed = state === 'done', except 'paused', whose tap opens the habit sheet (SPEC §4), so
 *  it is a plain button there. 'pendingAfterMiss' = pending with a missedOnce/missedTwice rhythm.
 *  Every state differs by shape: ring, ring + centre dot, filled disc + check, ring + slash,
 *  small dot, dotted ring, two bars. The shape is hidden from assistive tech, so `stateLabel`
 *  says the same thing in words (the button's description). */
export interface CheckControlProps {
  state: TodayState | 'pendingAfterMiss';
  label: string;
  /** The state in words, e.g. "hôm nay đã nghỉ"; read after the name as the description. */
  stateLabel?: string;
  onPress: () => void;
}

// Dotted ring: 16 dashes of ~2px around r = 13.
const RING_R = 13;
const DOT_PERIOD = (2 * Math.PI * RING_R) / 16;
const DOTTED = `2 ${round(DOT_PERIOD - 2)}`;

export function CheckControl({ state, label, stateLabel, onPress }: CheckControlProps) {
  const done = state === 'done';
  const stateId = useId();
  const hasStateLabel = stateLabel !== undefined && stateLabel.length > 0;
  return (
    <button
      type="button"
      className={cx(styles.check, styles[`check_${state}`])}
      aria-pressed={state === 'paused' ? undefined : done}
      aria-label={label}
      aria-describedby={hasStateLabel ? stateId : undefined}
      data-state={state}
      onClick={onPress}
    >
      {hasStateLabel && (
        <span id={stateId} className="visually-hidden">
          {stateLabel}
        </span>
      )}
      <span className={styles.shape}>
        <svg width="28" height="28" viewBox="0 0 28 28" aria-hidden="true" focusable="false">
          {/* Always present so the fill animates on the change to done, never on mount. */}
          <circle className={styles.disc} cx="14" cy="14" r="14" />
          <path className={styles.tick} d="M8.5 14.5l3.75 3.75L19.75 10" />
          {(state === 'pending' || state === 'pendingAfterMiss' || state === 'skipped') && (
            <circle className={styles.ring} cx="14" cy="14" r={RING_R} />
          )}
          {state === 'beforeStart' && (
            <circle className={styles.ring} cx="14" cy="14" r={RING_R} strokeDasharray={DOTTED} />
          )}
          {state === 'pendingAfterMiss' && <circle className={styles.centre} cx="14" cy="14" r="3" />}
          {state === 'skipped' && <path className={styles.slash} d="M23.2 4.8L4.8 23.2" />}
          {state === 'notScheduled' && <circle className={styles.small} cx="14" cy="14" r="4" />}
          {state === 'paused' && (
            <>
              <rect className={styles.bar} x="9.5" y="8" width="3" height="12" rx="1" />
              <rect className={styles.bar} x="15.5" y="8" width="3" height="12" rx="1" />
            </>
          )}
        </svg>
      </span>
    </button>
  );
}

/** The "+" control on a plan row (SPEC §13.4 "T1 row: avoidance control", §13.5): a constant Chì square
 *  with a plus, 28px visible in a 48×48 hit area like CheckControl, no aria-pressed (it adds, it does not
 *  toggle). `label` is the accessible name, `hint` the aria-describedby text. */
export interface AvoidControlProps {
  label: string;
  hint: string;
  onPress: () => void;
  ref?: Ref<HTMLButtonElement>;
}
export function AvoidControl({ label, hint, onPress, ref }: AvoidControlProps) {
  const hintId = useId();
  return (
    <button
      ref={ref}
      type="button"
      className={styles.check}
      aria-label={label}
      aria-describedby={hint ? hintId : undefined}
      data-avoid=""
      onClick={onPress}
    >
      {hint && (
        <span id={hintId} className="visually-hidden">
          {hint}
        </span>
      )}
      <span className={cx(styles.shape, styles.avoidShape)}>
        <svg width="28" height="28" viewBox="0 0 28 28" aria-hidden="true" focusable="false">
          {/* Outer edge 24×24 with a 6px corner: a 22px path under a 2px stroke. */}
          <rect className={styles.avoidSquare} x="3" y="3" width="22" height="22" rx="5" />
          {/* 10px across including the round caps. */}
          <path className={styles.avoidPlus} d="M10 14h8M14 10v8" />
        </svg>
      </span>
    </button>
  );
}
