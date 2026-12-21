import { useId, type CSSProperties, type MouseEvent, type ReactNode } from 'react';
import { cx } from '../../ui/cx';
import s from './art.module.css';

// Drawings for the onboarding steps (SPEC §4 O1–O5, "Drawings and motion"). All decorative: aria-hidden,
// no text a reader would need. Colours come from the --art-* tokens so both themes work.

const delay = (ms: number): CSSProperties => ({ animationDelay: `${ms}ms` });

function Svg(props: { viewBox: string; className?: string; fill?: boolean; children: ReactNode }) {
  return (
    <svg
      className={cx(s.art, props.className)}
      viewBox={props.viewBox}
      preserveAspectRatio={props.fill ? 'none' : undefined}
      aria-hidden="true"
      focusable="false"
    >
      {props.children}
    </svg>
  );
}

function Star(props: { x: number; y: number; size?: number; wait?: number; color?: string }) {
  const h = (props.size ?? 8) / 2;
  return (
    <path
      className={s.twinkle}
      style={delay(props.wait ?? 0)}
      d={`M${props.x} ${props.y - h}v${2 * h}M${props.x - h} ${props.y}h${2 * h}`}
      stroke={props.color ?? 'var(--art-star)'}
      strokeWidth="1.6"
      strokeLinecap="round"
    />
  );
}

/** O1: a day rising over a small house, four moments along the path, a sprout at the end. */
export function DawnArt() {
  return (
    <Svg viewBox="0 0 300 170" className={s.scene}>
      <Star x={34} y={30} />
      <Star x={120} y={19} size={6} wait={900} />
      <Star x={214} y={27} size={6} wait={1600} />
      <path className={s.moonFade} d="M262 16a14 14 0 1 0 11 24a11 11 0 1 1-11-24z" fill="var(--art-star)" />
      <g className={cx(s.sunRise, s.tb)}>
        <circle cx="160" cy="104" r="36" fill="var(--art-sun)" opacity=".16" />
        <circle cx="160" cy="104" r="24" fill="var(--art-sun)" />
        <circle cx="152" cy="97" r="7" fill="var(--art-sun-light)" opacity=".7" />
      </g>
      <path d="M0 118C50 96 110 92 165 108C205 120 250 98 300 102V170H0Z" fill="var(--art-hill-back)" />
      <path d="M0 140C60 122 120 126 172 136C222 146 262 128 300 132V170H0Z" fill="var(--art-hill-front)" />
      <path
        d="M14 142c2-5 4-5 6 0M196 146c2-5 4-5 6 0M280 138c2-5 4-5 6 0"
        stroke="var(--art-grass)"
        strokeWidth="2"
        strokeLinecap="round"
        fill="none"
      />
      <circle className={cx(s.smoke, s.tb)} cx="76" cy="82" r="3.5" fill="var(--art-lavender)" />
      <circle className={cx(s.smoke, s.tb)} style={delay(1600)} cx="78" cy="78" r="4.5" fill="var(--art-lavender)" />
      <rect x="71" y="88" width="7" height="12" rx="1.5" fill="var(--art-violet-deep)" />
      <rect x="44" y="103" width="38" height="28" rx="3" fill="var(--art-white)" />
      <rect x="44" y="103" width="38" height="5" fill="var(--art-lavender)" />
      <path d="M39 106L63 86L87 106Z" fill="var(--art-violet)" />
      <path d="M63 86L87 106H79Z" fill="var(--art-violet-deep)" />
      <rect x="50" y="112" width="11" height="10" rx="2" fill="var(--art-sun)" />
      <path d="M55.5 112v10M50 117h11" stroke="var(--art-sun-deep)" strokeWidth="1.2" />
      <rect x="67" y="114" width="10" height="17" rx="2.5" fill="var(--art-violet-deep)" />
      <circle cx="74.5" cy="123" r="1" fill="var(--art-sun)" />
      <path
        d="M76 132C106 142 118 118 156 122S218 140 248 128"
        fill="none"
        stroke="var(--art-lavender)"
        strokeOpacity=".7"
        strokeWidth="2.5"
        strokeDasharray="1 7"
        strokeLinecap="round"
      />
      <Moment x={104} y={133} wait={300}>
        <path d="M99 130h7v4a3 3 0 0 1-3 3h-1a3 3 0 0 1-3-3z" fill="var(--art-violet)" />
        <path d="M106 131.5a2 2 0 0 1 0 3.5" stroke="var(--art-violet)" strokeWidth="1.3" fill="none" />
      </Moment>
      <Moment x={142} y={121} wait={600}>
        <rect x="136.5" y="116" width="11" height="7.5" rx="1" fill="var(--art-violet)" />
        <path d="M134.5 125.5h15" stroke="var(--art-violet)" strokeWidth="1.6" strokeLinecap="round" />
      </Moment>
      <Moment x={186} y={128} wait={900}>
        <path d="M180 127h12a6 6 0 0 1-12 0z" fill="var(--art-violet)" />
        <path d="M183 125l6-6M186 125l5-5" stroke="var(--art-sun)" strokeWidth="1.3" strokeLinecap="round" />
      </Moment>
      <Moment x={224} y={132} wait={1200}>
        <path d="M218 128q3-1.5 6 0v8q-3-1.5-6 0zM224 128q3-1.5 6 0v8q-3-1.5-6 0z" fill="var(--art-violet)" />
      </Moment>
      <g className={cx(s.grow, s.bt)}>
        <path d="M262 132C262 120 263 112 265 101" stroke="var(--art-leaf-deep)" strokeWidth="3" strokeLinecap="round" fill="none" />
        <path d="M265 110C276 98 288 101 291 92C279 87 268 94 265 110Z" fill="var(--art-leaf)" />
        <path d="M263 119C253 110 242 113 238 105C250 99 260 105 263 119Z" fill="var(--art-leaf-deep)" />
        <circle cx="265.5" cy="100" r="3" fill="var(--art-leaf-light)" />
      </g>
    </Svg>
  );
}

function Moment(props: { x: number; y: number; wait: number; children: ReactNode }) {
  return (
    <g className={cx(s.popIn, s.tb)} style={delay(props.wait)}>
      <circle cx={props.x} cy={props.y} r="10" fill="var(--color-sheet)" stroke="var(--art-violet)" strokeWidth="1.6" />
      {props.children}
    </g>
  );
}

/** O2's opening questions: the bedroom window at dawn with a ringing clock (wake), or at night with
 *  the moon and a bedside lamp (sleep). */
export function RoomArt({ time }: { time: 'wake' | 'sleep' }) {
  const night = time === 'sleep';
  const id = night ? 'room-night' : 'room-dawn';
  return (
    <Svg viewBox="0 0 300 150" className={s.scene}>
      <defs>
        <linearGradient id={id} x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor={night ? 'var(--art-night-top)' : 'var(--art-dawn-top)'} />
          <stop offset="1" stopColor={night ? 'var(--art-night-bottom)' : 'var(--art-dawn-bottom)'} />
        </linearGradient>
        <clipPath id={`${id}-glass`}>
          <rect x="48" y="22" width="102" height="84" rx="6" />
        </clipPath>
      </defs>
      <path d="M26 12h148" stroke="var(--art-violet-deep)" strokeWidth="3" strokeLinecap="round" />
      <rect x="40" y="14" width="118" height="100" rx="10" fill="var(--art-frame)" />
      <rect x="48" y="22" width="102" height="84" rx="6" fill={`url(#${id})`} />
      <g clipPath={`url(#${id}-glass)`}>
        {night ? (
          <>
            <path d="M88 34a13 13 0 1 0 10 22a10 10 0 1 1-10-22z" fill="var(--art-white)" />
            <Star x={66} y={38} size={5} color="var(--art-sun)" />
            <Star x={130} y={50} size={5} wait={1000} color="var(--art-white)" />
          </>
        ) : (
          <g className={cx(s.peek, s.tb)}>
            <circle cx="99" cy="92" r="24" fill="var(--art-sun)" opacity=".25" />
            <circle cx="99" cy="92" r="15" fill="var(--art-sun)" />
          </g>
        )}
        <path
          d="M48 96C70 88 96 90 120 96S146 94 150 92V106H48Z"
          fill={night ? 'var(--art-far-hill-night)' : 'var(--art-far-hill)'}
        />
      </g>
      <rect x="97" y="22" width="4" height="84" fill="var(--art-frame)" />
      <rect x="48" y="62" width="102" height="4" fill="var(--art-frame)" />
      <rect x="34" y="112" width="130" height="7" rx="3" fill="var(--art-wood)" />
      <path d="M28 12h28C51 42 58 72 46 120H26C34 82 24 42 28 12Z" fill="var(--art-violet)" />
      <path d="M40 16C38 46 44 80 36 116" stroke="var(--art-violet-deep)" strokeWidth="2" fill="none" strokeLinecap="round" />
      <path d="M170 12h-28c5 30-2 60 10 108h20c-8-38 2-78-2-108z" fill="var(--art-violet)" />
      <path d="M158 16c2 30-4 64 4 100" stroke="var(--art-violet-deep)" strokeWidth="2" fill="none" strokeLinecap="round" />
      <rect x="190" y="104" width="94" height="8" rx="3" fill="var(--art-wood)" />
      <rect x="196" y="112" width="82" height="18" rx="2" fill="var(--art-wood-deep)" />
      <circle cx="237" cy="121" r="2" fill="var(--color-pencil)" />
      <rect x="200" y="130" width="6" height="16" rx="1.5" fill="var(--art-leg)" />
      <rect x="268" y="130" width="6" height="16" rx="1.5" fill="var(--art-leg)" />
      {night ? (
        <>
          <path d="M248 82h38l-10 26h-18z" fill="var(--art-sun)" opacity=".14" />
          <path d="M258 72h18l-4 10h-10z" fill="var(--art-sun)" />
          <path d="M267 82v22" stroke="var(--color-pencil)" strokeWidth="2.5" />
          <path d="M259 104h16" stroke="var(--color-pencil)" strokeWidth="3" strokeLinecap="round" />
          <Clock tone="var(--art-violet)" deep="var(--art-violet-deep)" hands="M226 84v-10M226 84l-4-5" />
          <text className={s.zz} x="246" y="52" fontSize="13" fontWeight="700" fill="var(--art-lavender)">
            z
          </text>
          <text className={s.zz} style={delay(1200)} x="252" y="42" fontSize="10" fontWeight="700" fill="var(--art-lavender)">
            z
          </text>
        </>
      ) : (
        <>
          <path d="M258 90h20l-3 14h-14z" fill="var(--art-violet-deep)" />
          <path d="M268 90C266 82 262 78 256 77C258 83 262 87 268 90ZM268 90C270 81 275 77 281 77C279 84 274 88 268 90Z" fill="var(--art-leaf)" />
          <g className={s.wiggle}>
            <Clock tone="var(--art-sun)" deep="var(--art-sun-deep)" hands="M226 84v-9M226 84l6 4" />
          </g>
          <g className={s.ring}>
            <path d="M198 70a30 30 0 0 0 0 28M254 70a30 30 0 0 1 0 28" stroke="var(--art-sun)" strokeWidth="2.4" strokeLinecap="round" fill="none" />
            <path
              d="M190 64a40 40 0 0 0 0 40M262 64a40 40 0 0 1 0 40"
              stroke="var(--art-sun)"
              strokeWidth="1.8"
              strokeLinecap="round"
              fill="none"
              opacity=".55"
            />
          </g>
        </>
      )}
    </Svg>
  );
}

function Clock(props: { tone: string; deep: string; hands: string }) {
  return (
    <>
      <path d="M216 102l-5 4M236 102l5 4" stroke={props.deep} strokeWidth="3" strokeLinecap="round" />
      <circle cx="211" cy="65" r="7.5" fill={props.tone} />
      <circle cx="241" cy="65" r="7.5" fill={props.tone} />
      <path d="M219 59l7-5 7 5" stroke={props.deep} strokeWidth="2.4" strokeLinecap="round" fill="none" />
      <circle cx="226" cy="84" r="20" fill={props.tone} />
      <circle cx="226" cy="84" r="15" fill="var(--art-clock-face)" />
      <path d={props.hands} stroke="var(--art-ink)" strokeWidth="2.4" strokeLinecap="round" />
      <circle cx="226" cy="84" r="2" fill="var(--art-ink)" />
    </>
  );
}

/** The dreams in DreamArt's bubble, in the order of vi.onboarding.identity.chips. */
const DREAMS: readonly ReactNode[] = [
  // đọc sách
  <>
    <path d="M186 32C193 28 200 29 204 34V56C200 51 193 50 186 54Z" fill="var(--art-white)" />
    <path d="M222 32C215 28 208 29 204 34V56C208 51 215 50 222 54Z" fill="var(--art-lavender)" />
    <path
      d="M190 38q6-2 10 1M190 44q6-2 10 1M208 39q4-3 10-1M208 45q4-3 10-1"
      stroke="var(--art-violet)"
      strokeWidth="1.3"
      strokeLinecap="round"
      fill="none"
    />
  </>,
  // giữ sức khỏe
  <>
    <path d="M184 52C184 45 189 41 195 39L203 46C210 48 220 47 224 52C226 56 222 58 218 58H188C185 58 184 56 184 52Z" fill="var(--art-sun)" />
    <rect x="184" y="56" width="41" height="5" rx="2.5" fill="var(--art-white)" />
    <path d="M196 44l3 3M200 42l3 3" stroke="var(--art-ink)" strokeWidth="1.4" strokeLinecap="round" />
    <path d="M206 52q6 2 12-1" stroke="var(--art-white)" strokeWidth="1.6" strokeLinecap="round" fill="none" />
  </>,
  // ngủ đủ giấc
  <>
    <path d="M204 26a14 14 0 1 0 10 25a11 11 0 1 1-10-25z" fill="var(--art-white)" />
    <path d="M222 28v6M219 31h6M190 50v4M188 52h4" stroke="var(--art-sun)" strokeWidth="1.6" strokeLinecap="round" />
  </>,
  // viết code cẩn thận
  <>
    <rect x="186" y="28" width="36" height="24" rx="3" fill="var(--art-ink)" stroke="var(--art-lavender)" strokeWidth="2" />
    <path
      d="M196 36l-4 4 4 4M212 36l4 4-4 4M206 34l-4 12"
      stroke="var(--art-leaf)"
      strokeWidth="1.8"
      strokeLinecap="round"
      strokeLinejoin="round"
      fill="none"
    />
    <path d="M181 55h46" stroke="var(--color-pencil)" strokeWidth="3" strokeLinecap="round" />
  </>,
  // học điều mới mỗi ngày
  <>
    <circle cx="204" cy="38" r="11" fill="var(--art-sun)" />
    <rect x="199" y="48" width="10" height="5" rx="1.5" fill="var(--color-pencil)" />
    <rect x="200" y="54" width="8" height="3" rx="1.5" fill="var(--color-pencil)" />
    <path d="M204 21v-4M190 28l-3-3M218 28l3-3M187 38h-4M221 38h4" stroke="var(--art-sun)" strokeWidth="1.6" strokeLinecap="round" />
  </>,
  // dành thời gian cho gia đình
  <>
    <rect x="190" y="38" width="28" height="20" rx="2" fill="var(--art-white)" />
    <path d="M186 40L204 25L222 40Z" fill="var(--art-violet)" />
    <path d="M204 54c-6-4-8-7-6-9.5 1.5-2 4-1.5 6 .8 2-2.3 4.5-2.8 6-.8 2 2.5 0 5.5-6 9.5z" fill="var(--art-cheek)" />
  </>,
];

/** A sparkle for a statement of the user's own. */
const OWN_DREAM = (
  <path
    d="M204 22l4 12 12 4-12 4-4 12-4-12-12-4 12-4z"
    fill="var(--art-sun)"
  />
);

/** The grain's outline, filled first and stroked last so its shaded side does not cover the edge. */
const GRAIN = 'M100 44C121 44 131 70 129 98C127 124 115 142 100 142S73 124 71 98C69 70 79 44 100 44Z';

/** One dream's turn; IdentityStep.module.css lights the chips on the same clock. */
const DREAM_MS = 1500;

/** A statement's dream: the index of the chip it matches, or 'own' for words of the user's own. */
export type Dream = number | 'own';

const dreamOf = (d: Dream) => (d === 'own' ? OWN_DREAM : DREAMS[d]);

/** Every dream is drawn in a 48-unit box centred here. */
const DREAM_CX = 204;
const DREAM_CY = 39;

/** Where each of n dreams sits in the bubble: one at full size, two side by side, three in a row, each
 *  smaller so the row stays inside the bubble's 90-unit waist. */
const DREAM_SLOTS: Record<number, readonly { dx: number; dy: number; k: number }[]> = {
  1: [{ dx: 0, dy: 0, k: 1 }],
  2: [
    { dx: -22, dy: 4, k: 0.78 },
    { dx: 22, dy: 4, k: 0.78 },
  ],
  3: [
    { dx: -30, dy: 4, k: 0.62 },
    { dx: 0, dy: 4, k: 0.62 },
    { dx: 30, dy: 4, k: 0.62 },
  ],
};

/** O3: Hạt nếp waving, dreaming of who they want to be. With no statement the bubble cycles through every
 *  chip's dream; otherwise it holds one dream per statement (up to three), which slide aside as another
 *  joins. `className` lets the step shrink the scene to make room for more fields. */
export function DreamArt({ dreams, className }: { dreams: readonly { key: number; dream: Dream }[]; className?: string }) {
  const slots = DREAM_SLOTS[Math.min(dreams.length, 3)] ?? [];
  return (
    <Svg viewBox="0 0 300 160" className={cx(s.scene, className)}>
      {/* Hạt nếp, a grain of sticky rice with a sprout on its head: the app's name, and no one's gender. */}
      <ellipse cx="100" cy="148" rx="34" ry="5" fill="var(--art-shadow)" />
      <path d="M73 104C64 110 62 118 64 124" stroke="var(--art-grain-edge)" strokeWidth="9" strokeLinecap="round" fill="none" />
      <path d="M73 104C64 110 62 118 64 124" stroke="var(--art-grain-shade)" strokeWidth="6" strokeLinecap="round" fill="none" />
      <g className={s.wave}>
        <path d="M127 98C136 92 140 84 140 74" stroke="var(--art-grain-edge)" strokeWidth="9" strokeLinecap="round" fill="none" />
        <path d="M127 98C136 92 140 84 140 74" stroke="var(--art-grain-shade)" strokeWidth="6" strokeLinecap="round" fill="none" />
        <circle cx="140" cy="71" r="4.5" fill="var(--art-grain)" stroke="var(--art-grain-edge)" strokeWidth="1.5" />
      </g>
      <ellipse cx="90" cy="143" rx="8" ry="4" fill="var(--art-grain-shade)" stroke="var(--art-grain-edge)" strokeWidth="1.5" />
      <ellipse cx="110" cy="143" rx="8" ry="4" fill="var(--art-grain-shade)" stroke="var(--art-grain-edge)" strokeWidth="1.5" />
      <path d={GRAIN} fill="var(--art-grain)" />
      <path d="M112 50C124 60 130 80 129 100C127 124 116 140 102 142C116 128 122 108 121 88C120 72 117 58 112 50Z" fill="var(--art-grain-shade)" />
      <path d={GRAIN} fill="none" stroke="var(--art-grain-edge)" strokeWidth="1.5" />
      <path d="M100 45V34" stroke="var(--art-leaf-deep)" strokeWidth="2.2" strokeLinecap="round" />
      <path d="M100 36C100 30 104 26 111 26C111 33 107 36 100 36Z" fill="var(--art-leaf)" />
      <path d="M100 38C100 33 96 30 90 30C90 35 94 38 100 38Z" fill="var(--art-leaf-deep)" />
      <path d="M88 86q3.5-4 7 0M105 86q3.5-4 7 0" stroke="var(--art-ink)" strokeWidth="2" strokeLinecap="round" fill="none" />
      <circle cx="86" cy="93" r="3.2" fill="var(--art-cheek)" />
      <circle cx="114" cy="93" r="3.2" fill="var(--art-cheek)" />
      <path d="M95 95q5 4.5 10 0" stroke="var(--art-ink)" strokeWidth="1.8" strokeLinecap="round" fill="none" />
      <circle cx="128" cy="48" r="3.5" fill="var(--art-lavender)" opacity=".35" />
      <circle cx="139" cy="37" r="5" fill="var(--art-lavender)" opacity=".35" />
      <path
        d="M162 46C150 30 166 14 182 20C190 6 214 6 222 18C238 14 254 26 248 40C260 48 252 68 236 66C230 78 204 80 196 70C182 78 160 72 162 60C150 58 152 48 162 46Z"
        fill="var(--art-lavender)"
        fillOpacity=".14"
        stroke="var(--art-lavender)"
        strokeOpacity=".5"
        strokeWidth="1.5"
      />
      {dreams.length === 0
        ? DREAMS.map((d, i) => (
            <g key={i} className={cx(s.cue, i === 0 && s.cueFirst)} style={delay(i * DREAM_MS)}>
              {d}
            </g>
          ))
        : dreams.slice(0, 3).map(({ key, dream }, i) => {
            const slot = slots[i] ?? { dx: 0, dy: 0, k: 1 };
            // The slot moves with a CSS transform, so a dream slides when another joins or leaves; the
            // pop-in sits on the inner group, keyed by the dream, so a changed statement pops again.
            return (
              <g
                key={key}
                className={s.dreamSlot}
                style={{
                  transformOrigin: `${DREAM_CX}px ${DREAM_CY}px`,
                  transform: `translate(${slot.dx}px, ${slot.dy}px) scale(${slot.k})`,
                }}
              >
                <g key={String(dream)} className={cx(s.popIn, s.tb)}>
                  {dreamOf(dream)}
                </g>
              </g>
            );
          })}
      <Star x={256} y={27} size={6} />
    </Svg>
  );
}

/** A statement's dream on its own, as in the bubble: the small mark at the end of its field. */
export function DreamMark({ dream, className }: { dream: Dream; className?: string }) {
  return (
    <Svg viewBox={`${DREAM_CX - 24} ${DREAM_CY - 24} 48 48`} className={className}>
      {dreamOf(dream)}
    </Svg>
  );
}

/** Where the small cards sit inside a jar, bottom row first: three to a row, each a little askew. The
 *  jar's own outline clips the ones near its walls. */
const JAR_SLOTS = Array.from({ length: 15 }, (_, i) => {
  const row = Math.floor(i / 3);
  const col = i % 3;
  const shift = row % 2 ? 3 : 0;
  return { x: 17 + col * 15 + shift, y: 80 - row * 9, turn: [-8, 6, -4, 10, -6, 4][(i + row) % 6] ?? 0 };
});

/** The three jars of the rating step, told apart by shape and colour, none of them a warning: '+' a tall
 *  violet jar with a sprout on its cork, '=' a low screw-top jar in Chì, '−' a round pot in sand with a
 *  cloth tied over its mouth. */
const JARS = {
  '+': {
    color: 'var(--art-violet)',
    body: 'M27 21C15 26 13 34 13 44V78C13 87 19 93 28 93H52C61 93 67 87 67 78V44C67 34 65 26 53 21Z',
    top: (
      <>
        <path d="M40 10V4" stroke="var(--art-leaf-deep)" strokeWidth="2" strokeLinecap="round" />
        <path d="M40 6C40 2 43 0 48 0C48 4 45 6 40 6Z" fill="var(--art-leaf)" />
        <path d="M40 7C40 4 37 2 33 2C33 5 36 7 40 7Z" fill="var(--art-leaf-deep)" />
        <rect x="27" y="10" width="26" height="11" rx="3" fill="var(--art-violet-deep)" />
      </>
    ),
    label: { x: 24, y: 40, w: 32, h: 20, r: 5 },
  },
  '=': {
    color: 'var(--color-pencil)',
    body: 'M15 34C10 37 8 41 8 47V80C8 88 14 93 22 93H58C66 93 72 88 72 80V47C72 41 70 37 65 34Z',
    top: (
      <>
        <rect x="13" y="22" width="54" height="12" rx="3" fill="var(--art-lid)" />
        <path d="M19 25v6M25 25v6M31 25v6M37 25v6M43 25v6M49 25v6M55 25v6M61 25v6" stroke="var(--art-lid-deep)" strokeWidth="1.4" />
      </>
    ),
    label: { x: 28, y: 48, w: 24, h: 22, r: 11 },
  },
  '-': {
    color: 'var(--art-sand)',
    body: 'M18 31C6 39 5 53 7 65C9 83 21 93 40 93S71 83 73 65C75 53 74 39 62 31Z',
    top: (
      <>
        <path d="M20 31C18 22 26 16 40 16S62 22 60 31C55 34 48 35 40 35S25 34 20 31Z" fill="var(--art-sand)" />
        <path d="M22 30C26 32 33 33 40 33S54 32 58 30" stroke="var(--art-sand-deep)" strokeWidth="2.4" strokeLinecap="round" fill="none" />
        <path d="M24 31l-3 7M56 31l3 7" stroke="var(--art-sand-deep)" strokeWidth="1.6" strokeLinecap="round" />
      </>
    ),
    label: { x: 25, y: 49, w: 30, h: 20, r: 10 },
  },
} as const;

/** A glass jar holding one small card per entry (up to 15 drawn), the count on its label. The newest
 *  card drops in when the count grows; `pour` drops them all in one after another (the summary). */
export function Jar({ count, kind, pour }: { count: number; kind: '+' | '=' | '-'; pour?: boolean }) {
  const jar = JARS[kind];
  const clipId = useId();
  const shown = JAR_SLOTS.slice(0, Math.min(count, JAR_SLOTS.length));
  const { label } = jar;
  return (
    <Svg viewBox="0 0 80 96">
      <defs>
        <clipPath id={clipId}>
          <path d={jar.body} />
        </clipPath>
      </defs>
      {jar.top}
      <path d={jar.body} fill="var(--art-glass)" stroke={jar.color} strokeWidth="2" />
      <g clipPath={`url(#${clipId})`}>
        {shown.map((slot, i) => (
          <g key={i} transform={`rotate(${slot.turn} ${slot.x + 6.5} ${slot.y + 4})`}>
            <rect
              className={pour || i === shown.length - 1 ? s.drop : undefined}
              style={pour ? delay(400 + i * 90) : undefined}
              key={i === shown.length - 1 ? count : undefined}
              x={slot.x}
              y={slot.y}
              width="13"
              height="8"
              rx="2"
              fill={jar.color}
            />
          </g>
        ))}
      </g>
      <path d="M17 48V72" stroke="var(--art-white)" strokeOpacity=".25" strokeWidth="3" strokeLinecap="round" />
      <rect x={label.x} y={label.y} width={label.w} height={label.h} rx={label.r} fill="var(--art-label)" />
      <text
        x={label.x + label.w / 2}
        y={label.y + label.h / 2 + 5}
        textAnchor="middle"
        fontSize="14"
        fontWeight="700"
        fill="var(--art-ink)"
      >
        {count}
      </text>
    </Svg>
  );
}

/** One of the strip's marks: a listed entry by its index, or the sun or the moon of a bookend. */
export type StripKey = number | 'wake' | 'sleep';
const STRIP_W = 300;
const SUN_X = 12;
const MOON_X = 286;
const LINE_START = 26;
const LINE_END = 274;

/** O2's day so far: the sun at waking up, the moon at bed time, one dot per entry placed by its time
 *  (0..1 along the day), with marks for the hours in `ticks`. The newest dot pulses; the `lit` one (the
 *  row open below) grows, rings twice and carries `litLabel` over it. Decorative to a screen reader: the
 *  list says the same. With `onPick`, a tap picks the nearest mark. */
export function DayStrip(props: {
  points: readonly number[];
  newest?: number;
  lit?: StripKey;
  litLabel?: string;
  ticks?: readonly { at: number; label: string }[];
  onPick?: (key: StripKey) => void;
}) {
  const { points, newest, lit, litLabel, ticks = [], onPick } = props;
  const x = (p: number) => LINE_START + Math.max(0, Math.min(1, p)) * (LINE_END - LINE_START);
  const xOf = (key: StripKey) => (key === 'wake' ? SUN_X : key === 'sleep' ? MOON_X : x(points[key] ?? 0));
  const litX = lit === undefined ? undefined : xOf(lit);

  // A tap anywhere on the strip picks what is drawn nearest to it: dots crowd in the morning, so
  // hitting one exactly is not asked for.
  const pick = (e: MouseEvent<HTMLDivElement>) => {
    const box = e.currentTarget.getBoundingClientRect();
    if (!onPick || box.width === 0) return;
    const at = ((e.clientX - box.left) / box.width) * STRIP_W;
    const keys: StripKey[] = ['wake', ...points.map((_, i) => i), 'sleep'];
    let best: StripKey = 'wake';
    for (const key of keys) if (Math.abs(xOf(key) - at) < Math.abs(xOf(best) - at)) best = key;
    onPick(best);
  };

  return (
    <div className={cx(s.strip, onPick && s.stripPick)} onClick={pick}>
      <Svg viewBox={`0 0 ${STRIP_W} 40`}>
        <circle cx={SUN_X} cy="20" r="6" fill="var(--art-sun)" />
        <path d="M12 9V5M4 13l-3-3M20 13l3-3" stroke="var(--art-sun)" strokeWidth="1.8" strokeLinecap="round" />
        <path d="M286 12a8 8 0 1 0 6 13a6 6 0 1 1-6-13z" fill="var(--art-star)" />
        <path
          d={`M${LINE_START} 20H${LINE_END}`}
          stroke="var(--color-pencil)"
          strokeWidth="1.4"
          strokeLinecap="round"
          strokeDasharray="2 5"
        />
        {ticks.map((t) => (
          <g key={t.label}>
            <path d={`M${x(t.at)} 25v3.5`} stroke="var(--color-spine)" strokeWidth="1.4" strokeLinecap="round" />
            <text x={x(t.at)} y="38" textAnchor="middle" fontSize="8.5" fill="var(--color-pencil)">
              {t.label}
            </text>
          </g>
        ))}
        {points.map((p, i) =>
          i === lit ? null : <circle key={i} cx={x(p)} cy="20" r={i === newest ? 4 : 3.2} fill="var(--art-violet)" />,
        )}
        {newest !== undefined && newest !== lit && points[newest] !== undefined && (
          <circle
            key={`pulse-${points.length}`}
            className={cx(s.pulse, s.tb)}
            cx={x(points[newest] ?? 0)}
            cy="20"
            r="5"
            fill="none"
            stroke="var(--art-violet)"
            strokeWidth="2"
          />
        )}
        {litX !== undefined && (
          <g key={`lit-${String(lit)}`}>
            <circle
              className={cx(s.litRing, s.tb)}
              cx={litX}
              cy="20"
              r={typeof lit === 'number' ? 6 : 10}
              fill="none"
              stroke="var(--art-lavender)"
              strokeWidth="2"
            />
            {typeof lit === 'number' && (
              <circle cx={litX} cy="20" r="5.5" fill="var(--art-lavender)" stroke="var(--color-paper)" strokeWidth="2" />
            )}
            <path d={`M${litX - 4} 8.5h8l-4 4.5z`} fill="var(--color-violet)" />
          </g>
        )}
      </Svg>
      {litX !== undefined && litLabel && (
        <span
          key={`label-${String(lit)}`}
          className={cx(s.stripLabel, litX < 80 ? s.labelStart : litX > STRIP_W - 80 ? s.labelEnd : undefined)}
          style={{ left: `${(litX / STRIP_W) * 100}%` }}
          aria-hidden="true"
        >
          {litLabel}
        </span>
      )}
    </div>
  );
}

/** A small sprout, for the first suggestion on the summary. */
export function SproutArt({ className }: { className?: string }) {
  return (
    <Svg viewBox="0 0 24 24" className={cx(s.grow, s.bt, className)}>
      <path d="M12 23V12" stroke="var(--art-leaf-deep)" strokeWidth="2.2" strokeLinecap="round" />
      <path d="M12 12C12 6 16 2.5 22.5 2.5C22.5 9 18.5 12 12 12Z" fill="var(--art-leaf)" />
      <path d="M12 15.5C12 10.5 8.5 7.5 2 7.5C2 12.5 5.5 15.5 12 15.5Z" fill="var(--art-leaf-deep)" />
      <path d="M13.5 10.5L19 5.5M10.5 14L5.5 10" stroke="var(--art-leaf-light)" strokeWidth="1" strokeLinecap="round" />
    </Svg>
  );
}

const PIECES = [
  { x: 40, c: 'var(--art-violet)', w: 0 },
  { x: 96, c: 'var(--art-sun)', w: 300 },
  { x: 150, c: 'var(--art-leaf)', w: 600 },
  { x: 210, c: 'var(--art-lavender)', w: 150 },
  { x: 262, c: 'var(--art-violet)', w: 450 },
  { x: 70, c: 'var(--art-lavender)', w: 750 },
  { x: 182, c: 'var(--art-sun)', w: 900 },
  { x: 236, c: 'var(--art-leaf)', w: 1050 },
];

/** O5: a few paper pieces falling once over the top of the screen. */
export function Confetti() {
  return (
    <svg className={s.confetti} viewBox="0 0 300 180" preserveAspectRatio="none" aria-hidden="true" focusable="false">
      {PIECES.map((p) => (
        <rect key={p.x} className={cx(s.piece, s.tb)} style={delay(p.w)} x={p.x} y="0" width="6" height="10" rx="2" fill={p.c} />
      ))}
    </svg>
  );
}

/** The part of the day a rating card belongs to, which paints its sky. */
export type CardPeriod = 'morning' | 'noon' | 'afternoon' | 'night';

const HILLS = 'M0 76C30 64 70 66 112 74V98H0Z';
const HILLS_FRONT = 'M0 88C40 80 80 82 112 86V98H0Z';

/** The sky on the top of a rating card (O4): a pink dawn with the sun low, a blue noon with it high, an
 *  orange afternoon with it sinking, a night with the moon. Fills its box, whatever its shape. The
 *  card keeps these colours in both themes. */
export function CardSky({ period, className }: { period: CardPeriod; className?: string }) {
  return (
    <Svg viewBox="0 0 112 98" className={className} fill>
      {period === 'morning' && (
        <>
          <rect width="112" height="98" fill="var(--art-sky-morning)" />
          <rect width="112" height="40" fill="var(--art-sky-morning-top)" />
          <circle cx="30" cy="70" r="14" fill="var(--art-sun)" />
          <path d={HILLS} fill="var(--art-hill-morning)" />
          <path d={HILLS_FRONT} fill="var(--art-hill-morning-deep)" />
        </>
      )}
      {period === 'noon' && (
        <>
          <rect width="112" height="98" fill="var(--art-sky-noon)" />
          <circle cx="58" cy="26" r="13" fill="var(--art-sun-noon)" />
          <path d="M58 6v-4M58 46v4M38 26h-4M78 26h4" stroke="var(--art-sun-noon)" strokeWidth="2" strokeLinecap="round" />
          <path d={HILLS} fill="var(--art-hill-noon)" />
          <path d={HILLS_FRONT} fill="var(--art-hill-noon-deep)" />
        </>
      )}
      {period === 'afternoon' && (
        <>
          <rect width="112" height="98" fill="var(--art-sky-afternoon)" />
          <rect width="112" height="34" fill="var(--art-sky-afternoon-top)" />
          <circle cx="82" cy="58" r="14" fill="var(--art-sun-afternoon)" />
          <path d={HILLS} fill="var(--art-hill-afternoon)" />
          <path d={HILLS_FRONT} fill="var(--art-hill-afternoon-deep)" />
        </>
      )}
      {period === 'night' && (
        <>
          <rect width="112" height="98" fill="var(--art-sky-night)" />
          <path d="M84 18a10 10 0 1 0 8 16a8 8 0 1 1-8-16z" fill="var(--art-moon)" />
          <circle cx="24" cy="20" r="1.4" fill="var(--art-moon)" />
          <circle cx="44" cy="34" r="1" fill="var(--art-moon)" />
          <circle cx="62" cy="14" r="1.2" fill="var(--art-moon)" />
          <path d={HILLS} fill="var(--art-hill-night)" />
          <path d={HILLS_FRONT} fill="var(--art-hill-night-deep)" />
        </>
      )}
    </Svg>
  );
}
