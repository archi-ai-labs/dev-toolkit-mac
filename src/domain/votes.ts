import { sortedEntries } from './scorecard';
import { addDays } from './time';
import type {
  AppData,
  CheckIn,
  CheckInKey,
  DateKey,
  Habit,
  Id,
  IdentitySummary,
  TallyLayout,
  TallySize,
  VoteStroke,
} from './types';

// Every repetition is a vote for an identity. SPEC §8.6. Votes only ever add up.

type DoneCheckIn = Extract<CheckIn, { status: 'done' }>;

function doneCheckIns(data: AppData): [CheckInKey, DoneCheckIn][] {
  const out: [CheckInKey, DoneCheckIn][] = [];
  for (const [key, c] of Object.entries(data.checkIns) as [CheckInKey, CheckIn][]) {
    if (c.status === 'done') out.push([key, c]);
  }
  return out;
}

const identityOf = (data: AppData, c: CheckIn): Id | undefined => data.habits[c.habitId]?.identityId;

/** (today − days, today] */
const inWindow = (date: DateKey, today: DateKey, days: number) => date > addDays(today, -days) && date <= today;

const compare = (a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0);

/** The stroke order: by (date, loggedAt), then by key, so it never depends on the order of the store. */
const chronological = ([ka, a]: [CheckInKey, DoneCheckIn], [kb, b]: [CheckInKey, DoneCheckIn]) =>
  compare(a.date, b.date) || compare(a.loggedAt, b.loggedAt) || compare(ka, kb);

/** Cumulative done check-ins whose habit.identityId === identityId (retired habits and
 *  archived identities included). The headline number everywhere. */
export function votes(data: AppData, identityId: Id): number {
  return doneCheckIns(data).filter(([, c]) => identityOf(data, c) === identityId).length;
}

/** Done check-ins with date in (today − days, today]. Labelled "Nhịp gần đây", never "phiếu". */
export function pace(data: AppData, identityId: Id, today: DateKey, days: 7 | 30): number {
  return doneCheckIns(data).filter(([, c]) => identityOf(data, c) === identityId && inWindow(c.date, today, days))
    .length;
}

/** Done check-ins as strokes, chronological by (date, loggedAt). windowDays limits to (today − windowDays, today]. */
export function voteStrokes(
  data: AppData,
  filter: { identityId: Id } | { habitId: Id },
  today: DateKey,
  windowDays?: number,
): VoteStroke[] {
  const matches = (c: CheckIn) =>
    'habitId' in filter ? c.habitId === filter.habitId : identityOf(data, c) === filter.identityId;
  return doneCheckIns(data)
    .filter(([, c]) => matches(c) && (windowDays === undefined || inWindow(c.date, today, windowDays)))
    .sort(chronological)
    .map(([key, c]) => ({ key, date: c.date }));
}

/** votes(data, id) and voteStrokes(data, { identityId: id }, today, windowDays) for every identity at
 *  once, from one pass over the check-ins instead of two per identity. An identity with no done
 *  check-in has no entry. */
export function votesByIdentity(
  data: AppData,
  today: DateKey,
  windowDays: number,
): Map<Id, { total: number; strokes: VoteStroke[] }> {
  const groups = new Map<Id, { total: number; recent: [CheckInKey, DoneCheckIn][] }>();
  const after = addDays(today, -windowDays);
  for (const pair of doneCheckIns(data)) {
    const { date } = pair[1];
    const id = identityOf(data, pair[1]);
    if (id === undefined) continue;
    let g = groups.get(id);
    if (!g) groups.set(id, (g = { total: 0, recent: [] }));
    g.total++;
    // inWindow, with the window start worked out once.
    if (date > after && date <= today) g.recent.push(pair);
  }
  const out = new Map<Id, { total: number; strokes: VoteStroke[] }>();
  for (const [id, { total, recent }] of groups) {
    out.set(id, { total, strokes: recent.sort(chronological).map(([key, c]) => ({ key, date: c.date })) });
  }
  return out;
}

const TALLY: Record<TallySize, { side: number; pitch: number; maxRows: number }> = {
  strip: { side: 16, pitch: 24, maxRows: 1 },
  block: { side: 16, pitch: 24, maxRows: 3 },
  field: { side: 24, pitch: 32, maxRows: 8 },
};
const STROKES_PER_GROUP = 5;

/** side/pitch: strip 16/24, block 16/24, field 24/32; groupsPerRow = max(1, floor(width / pitch));
 *  maxRows: strip 1, block 3, field 8; capacity = groupsPerRow * 5 * maxRows;
 *  visible = min(count, capacity) (the newest strokes); rows = ceil(visible / (5 * groupsPerRow)). */
export function tallyLayout(count: number, widthPx: number, size: TallySize): TallyLayout {
  const { side, pitch, maxRows } = TALLY[size];
  const n = Number.isFinite(count) ? Math.max(0, Math.floor(count)) : 0;
  const groupsPerRow = Math.max(1, Math.floor((Number.isFinite(widthPx) ? widthPx : 0) / pitch));
  const perRow = groupsPerRow * STROKES_PER_GROUP;
  const visible = Math.min(n, perRow * maxRows);
  return { side, pitch, groupsPerRow, rows: Math.ceil(visible / perRow), visible, hidden: n - visible };
}

/** FNV-1a over the UTF-8 bytes of `s`, as an unsigned 32-bit integer. */
function fnv1a32(s: string): number {
  let h = 0x811c9dc5;
  for (const byte of new TextEncoder().encode(s)) {
    h ^= byte;
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h >>> 0;
}

const clamp = (x: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, x));

/** FNV-1a 32-bit hash of seed -> angle in [−4, 4] degrees, scale in [0.92, 1.08]. Deterministic.
 *  The low 16 bits drive the angle and the high 16 bits the length, so the two do not correlate. */
export function strokeJitter(seed: string): { angleDeg: number; lengthScale: number } {
  const h = fnv1a32(seed);
  const lo = (h & 0xffff) / 0xffff;
  const hi = (h >>> 16) / 0xffff;
  return { angleDeg: clamp(-4 + 8 * lo, -4, 4), lengthScale: clamp(0.92 + 0.16 * hi, 0.92, 1.08) };
}

/** Non-retired habits in the order the day shows them: each active entry, then its chain
 *  depth-first by (stackOrder, createdAt). Habits whose chain does not reach an active entry
 *  come last, by createdAt. */
export function habitsInDayOrder(data: AppData): Habit[] {
  const live = Object.values(data.habits)
    .filter((h) => h.lifecycle !== 'retired')
    .sort((a, b) => a.stackOrder - b.stackOrder || compare(a.createdAt, b.createdAt) || compare(a.id, b.id));
  const children = new Map<string, Habit[]>();
  for (const h of live) {
    const k = `${h.anchor.type}:${h.anchor.id}`;
    const kids = children.get(k);
    if (kids) kids.push(h);
    else children.set(k, [h]);
  }

  const out: Habit[] = [];
  const seen = new Set<Id>();
  for (const e of sortedEntries(data.entries)) {
    // Depth-first with an explicit stack of sibling lists, like anchors.dayStacks: a chain thousands
    // deep must not overflow the call stack.
    const stack: { kids: readonly Habit[]; next: number }[] = [{ kids: children.get(`entry:${e.id}`) ?? [], next: 0 }];
    for (let top = stack.at(-1); top; top = stack.at(-1)) {
      const h = top.kids[top.next++];
      if (!h) {
        stack.pop();
        continue;
      }
      if (seen.has(h.id)) continue;
      seen.add(h.id);
      out.push(h);
      stack.push({ kids: children.get(`habit:${h.id}`) ?? [], next: 0 });
    }
  }
  for (const h of live.filter((x) => !seen.has(x.id)).sort((a, b) => compare(a.createdAt, b.createdAt))) out.push(h);
  return out;
}

/** All identities (archived too) by order, with their non-retired habits in timeline order. One pass
 *  over the check-ins for every identity's numbers, not three per identity. */
export function identitySummaries(data: AppData, today: DateKey): IdentitySummary[] {
  const habitsOf = new Map<Id, Habit[]>();
  for (const h of habitsInDayOrder(data)) {
    const list = habitsOf.get(h.identityId);
    if (list) list.push(h);
    else habitsOf.set(h.identityId, [h]);
  }
  const counts = new Map<Id, { total: number; p7: number; p30: number }>();
  const after7 = addDays(today, -7);
  const after30 = addDays(today, -30);
  for (const [, c] of doneCheckIns(data)) {
    const id = identityOf(data, c);
    if (id === undefined) continue;
    let n = counts.get(id);
    if (!n) counts.set(id, (n = { total: 0, p7: 0, p30: 0 }));
    n.total++;
    // inWindow, with the window starts worked out once.
    if (c.date <= today && c.date > after7) n.p7++;
    if (c.date <= today && c.date > after30) n.p30++;
  }
  return Object.values(data.identities)
    .sort((a, b) => a.order - b.order || compare(a.createdAt, b.createdAt) || compare(a.id, b.id))
    .map((identity) => ({
      identity,
      habits: habitsOf.get(identity.id) ?? [],
      ...(counts.get(identity.id) ?? { total: 0, p7: 0, p30: 0 }),
    }));
}
